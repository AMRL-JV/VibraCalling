import AppKit
import ServiceManagement
import SwiftUI

/// Regra de vibração de uma fonte (um app ou um evento do Claude Code).
struct Rule: Codable, Equatable {
    /// "padrao" = usa o padrão geral, "nada" = não vibra, ou o nome de um Pattern.
    var pattern: String = "padrao"
    /// 0 = usa a potência geral; 1…5 = potência própria.
    var power: Int = 0
}

/// Eventos do Claude Code que chegam pelos ganchos (hooks).
enum ClaudeEvent: String, CaseIterable, Identifiable {
    case permissao = "claude.permissao"
    case pergunta = "claude.pergunta"
    case esperando = "claude.esperando"
    case terminou = "claude.terminou"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .permissao: "Precisa de permissão"
        case .pergunta: "Fez uma pergunta"
        case .esperando: "Esperando você"
        case .terminou: "Terminou a resposta"
        }
    }

    var symbol: String {
        switch self {
        case .permissao: "lock.open"
        case .pergunta: "questionmark.bubble"
        case .esperando: "hourglass"
        case .terminou: "checkmark.circle"
        }
    }

    var defaultRule: Rule {
        switch self {
        case .permissao: Rule(pattern: Pattern.insistente.rawValue)
        case .pergunta: Rule(pattern: Pattern.triplo.rawValue)
        case .esperando: Rule(pattern: Pattern.duplo.rawValue)
        case .terminou: Rule(pattern: Pattern.toque.rawValue)
        }
    }
}

struct VibraConfig: Codable {
    var enabled = true
    var power = 5
    var defaultPattern = Pattern.triplo.rawValue
    var remindOnTouch = true
    var remindMinutes = 30
    var claude: [String: Rule] = [:]
    var apps: [String: Rule] = [:]
    var appNames: [String: String] = [:]
    var loginItemAsked = false

    init() {}

    // Decodifica campo a campo, pra config antiga não quebrar quando surgir campo novo.
    init(from d: Decoder) throws {
        let c = try d.container(keyedBy: CodingKeys.self)
        let def = VibraConfig()
        enabled = try c.decodeIfPresent(Bool.self, forKey: .enabled) ?? def.enabled
        power = try c.decodeIfPresent(Int.self, forKey: .power) ?? def.power
        defaultPattern = try c.decodeIfPresent(String.self, forKey: .defaultPattern) ?? def.defaultPattern
        remindOnTouch = try c.decodeIfPresent(Bool.self, forKey: .remindOnTouch) ?? def.remindOnTouch
        remindMinutes = try c.decodeIfPresent(Int.self, forKey: .remindMinutes) ?? def.remindMinutes
        claude = try c.decodeIfPresent([String: Rule].self, forKey: .claude) ?? [:]
        apps = try c.decodeIfPresent([String: Rule].self, forKey: .apps) ?? [:]
        appNames = try c.decodeIfPresent([String: String].self, forKey: .appNames) ?? [:]
        loginItemAsked = try c.decodeIfPresent(Bool.self, forKey: .loginItemAsked) ?? false
    }
}

struct RecentEvent: Identifiable {
    let id = UUID()
    let date: Date
    let source: String
    let detail: String
}

/// Potência 1…5 → escala do atuador. Na forma 6 isso vai de amplitude 14 a 50.
func powerScale(_ p: Int) -> Float { 0.25 + Float(min(5, max(1, p)) - 1) * 0.1875 }

@MainActor
final class Store: ObservableObject {
    static let shared = Store()

    @Published var config: VibraConfig { didSet { save() } }
    @Published var recent: [RecentEvent] = []
    @Published var loginItemEnabled = false
    @Published var loginItemError: String?
    @Published var actuatorOK = true
    @Published var touchOK = false

    static let dir = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent("Library/Application Support/Vibra")
    static let file = dir.appendingPathComponent("config.json")

    private init() {
        if let data = try? Data(contentsOf: Self.file),
           let c = try? JSONDecoder().decode(VibraConfig.self, from: data) {
            config = c
        } else {
            config = VibraConfig()
        }
        refreshLoginItem()
    }

    private func save() {
        try? FileManager.default.createDirectory(at: Self.dir, withIntermediateDirectories: true)
        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        if let data = try? enc.encode(config) { try? data.write(to: Self.file, options: .atomic) }
    }

    // MARK: Regras

    func rule(for ev: ClaudeEvent) -> Rule { config.claude[ev.rawValue] ?? ev.defaultRule }
    func rule(forApp id: String) -> Rule { config.apps[id] ?? Rule() }

    func claudeBinding(_ ev: ClaudeEvent) -> Binding<Rule> {
        Binding(get: { self.rule(for: ev) }, set: { self.config.claude[ev.rawValue] = $0 })
    }

    func appBinding(_ id: String) -> Binding<Rule> {
        Binding(get: { self.rule(forApp: id) }, set: { self.config.apps[id] = $0 })
    }

    /// Padrão e potência efetivos de uma regra, ou nil se for pra não vibrar.
    func resolve(_ r: Rule) -> (Pattern, Int)? {
        let name = r.pattern == "padrao" ? config.defaultPattern : r.pattern
        guard let p = Pattern(rawValue: name) else { return nil }
        return (p, r.power == 0 ? config.power : r.power)
    }

    // MARK: Apps conhecidos

    var sortedApps: [String] {
        config.appNames.keys.sorted { appName($0).localizedCaseInsensitiveCompare(appName($1)) == .orderedAscending }
    }

    func appName(_ id: String) -> String { config.appNames[id] ?? id }

    func registerApp(_ id: String) {
        guard config.appNames[id] == nil else { return }
        // Sem .app achado (agentes do sistema), usa o último pedaço do identificador.
        var name = id.split(separator: ".").last.map(String.init) ?? id
        if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) {
            name = FileManager.default.displayName(atPath: url.path)
            if name.hasSuffix(".app") { name = String(name.dropLast(4)) }
        }
        config.appNames[id] = name
    }

    func forgetApp(_ id: String) {
        config.appNames[id] = nil
        config.apps[id] = nil
    }

    func icon(forApp id: String) -> NSImage? {
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) else { return nil }
        let img = NSWorkspace.shared.icon(forFile: url.path)
        img.size = NSSize(width: 16, height: 16)
        return img
    }

    // MARK: Histórico

    func addRecent(_ source: String, _ detail: String) {
        recent.insert(RecentEvent(date: Date(), source: source, detail: detail), at: 0)
        if recent.count > 6 { recent.removeLast(recent.count - 6) }
        vibraLog("\(source) · \(detail)")
    }

    // MARK: Abrir junto com o Mac

    func refreshLoginItem() {
        loginItemEnabled = SMAppService.mainApp.status == .enabled
    }

    func setLoginItem(_ on: Bool) {
        do {
            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
            loginItemError = nil
        } catch {
            loginItemError = error.localizedDescription
        }
        refreshLoginItem()
    }

    /// Os ganchos do Claude Code apontam pra este app?
    var claudeHooksInstalled: Bool {
        let p = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".claude/settings.json")
        guard let s = try? String(contentsOf: p, encoding: .utf8) else { return false }
        return s.contains("Vibra.app/Contents/MacOS/Vibra")
    }
}

/// Log simples em ~/Library/Logs/Vibra.log, pra diagnóstico.
func vibraLog(_ msg: String) {
    let url = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Logs/Vibra.log")
    let line = "\(ISO8601DateFormatter().string(from: Date()))  \(msg)\n"
    if let h = try? FileHandle(forWritingTo: url) {
        h.seekToEndOfFile(); h.write(line.data(using: .utf8)!); try? h.close()
    } else {
        try? line.data(using: .utf8)!.write(to: url)
    }
}
