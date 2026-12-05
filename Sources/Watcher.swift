import Foundation

/// Uma notificação entregue pelo usernoted, extraída do log unificado.
struct Delivery {
    let app: String            // bundle id, ex.: net.whatsapp.WhatsApp
    let destinations: [String] // ex.: [".alert", ".lockScreen", ".notificationCenter"]
    let updatedExisting: Bool

    /// Faz o parse da linha "Delivering <NotificationRecord app:"X" ...> to [ .alert ... ]: updatedExisting: false"
    init?(message m: String) {
        guard m.hasPrefix("Delivering "),
              let a = m.range(of: "app:\""),
              let aEnd = m[a.upperBound...].firstIndex(of: "\"") else { return nil }
        app = String(m[a.upperBound..<aEnd])
        if let t = m.range(of: " to [", options: .backwards),
           let tEnd = m[t.upperBound...].firstIndex(of: "]") {
            destinations = m[t.upperBound..<tEnd].split(separator: " ").map(String.init)
        } else {
            destinations = []
        }
        updatedExisting = m.contains("updatedExisting: true")
    }

    /// Só conta como "chegou notificação" se aparece banner/alerta na tela.
    var showsBanner: Bool { destinations.contains(".alert") && !updatedExisting }
}

/// Regras por app, lidas de ~/.config/vibra/apps.conf. Formato, uma por linha:
///   *                      = duplo     (padrão pra qualquer app)
///   net.whatsapp.WhatsApp  = triplo
///   com.apple.mail         = nada      (ignora)
struct Rules {
    static let path = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent(".config/vibra/apps.conf")

    var byApp: [String: String] = [:]
    var fallback = "triplo"

    static func load() -> Rules {
        var r = Rules()
        guard let text = try? String(contentsOf: path, encoding: .utf8) else { return r }
        for raw in text.split(whereSeparator: \.isNewline) {
            let line = raw.split(separator: "#", maxSplits: 1).first.map(String.init) ?? ""
            let parts = line.split(separator: "=", maxSplits: 1).map { $0.trimmingCharacters(in: .whitespaces) }
            guard parts.count == 2, !parts[0].isEmpty else { continue }
            if parts[0] == "*" { r.fallback = parts[1] } else { r.byApp[parts[0]] = parts[1] }
        }
        return r
    }

    func pattern(for app: String) -> Pattern? {
        Pattern(rawValue: byApp[app] ?? fallback) // "nada" (ou qualquer nome inválido) = não vibra
    }
}

/// Fica escutando `log stream` e vibra a cada notificação nova.
func listen() async throws {
    let proc = Process()
    proc.executableURL = URL(fileURLWithPath: "/usr/bin/log")
    proc.arguments = [
        "stream", "--style", "ndjson", "--predicate",
        #"process == "usernoted" AND subsystem == "com.apple.unc" AND category == "application" AND eventMessage BEGINSWITH "Delivering""#,
    ]
    let pipe = Pipe()
    proc.standardOutput = pipe
    proc.standardError = FileHandle.nullDevice
    try proc.run()

    // Ao sair, o pipe fecha e o `log stream` morre sozinho no próximo write (SIGPIPE).
    signal(SIGINT) { _ in exit(0) }
    signal(SIGTERM) { _ in exit(0) }

    var rules = Rules.load()
    var rulesStamp = (try? FileManager.default.attributesOfItem(atPath: Rules.path.path)[.modificationDate]) as? Date
    var lastBuzz = Date.distantPast
    print("vibra: escutando notificações… (Ctrl-C pra sair)")
    fflush(stdout)

    for try await line in pipe.fileHandleForReading.bytes.lines {
        guard let data = line.data(using: .utf8),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let msg = obj["eventMessage"] as? String,
              let d = Delivery(message: msg) else { continue }

        // Recarrega as regras se o arquivo mudou (dá pra editar sem reiniciar).
        let stamp = (try? FileManager.default.attributesOfItem(atPath: Rules.path.path)[.modificationDate]) as? Date
        if stamp != rulesStamp { rules = Rules.load(); rulesStamp = stamp }

        let ts = ISO8601DateFormatter().string(from: Date())
        guard d.showsBanner else {
            print("\(ts)  \(d.app)  (sem banner, ignorada)"); fflush(stdout); continue
        }
        guard let p = rules.pattern(for: d.app) else {
            print("\(ts)  \(d.app)  (regra: não vibrar)"); fflush(stdout); continue
        }
        // Evita metralhadora quando chegam várias juntas.
        guard Date().timeIntervalSince(lastBuzz) > 1.5 else {
            print("\(ts)  \(d.app)  (agrupada)"); fflush(stdout); continue
        }
        lastBuzz = Date()
        print("\(ts)  \(d.app)  → \(p.rawValue)"); fflush(stdout)
        do {
            // Abre e fecha o atuador a cada vez pra não atrapalhar o Force Click do sistema.
            let act = try TrackpadActuator()
            p.play(on: act)
            pausa(0.05)
        } catch {
            print("  erro no atuador: \(error)"); fflush(stdout)
        }
    }
    proc.terminate()
}
