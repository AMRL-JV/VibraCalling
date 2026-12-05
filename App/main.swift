import AppKit
import Combine
import SwiftUI

// O mesmo executável serve de app (sem argumentos) e de linha de comando:
//   Vibra hook               lê o JSON de um gancho do Claude Code no stdin e avisa o app
//   Vibra evento <chave>     avisa o app de um evento (ex.: claude.permissao)
//   Vibra testar [padrão] [potência]   vibra direto, sem precisar do app aberto

struct VibraApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var delegate

    // O ícone da barra é um NSStatusItem montado no AppDelegate: assim o desenho colorido
    // acompanha a aparência real da barra (clara ou escura), coisa que o MenuBarExtra não faz.
    var body: some Scene {
        Settings { EmptyView() }
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var window: NSWindow?
    private var launchedAtLogin = false
    private var statusItem: NSStatusItem?
    private let popover = NSPopover()
    private var bag = Set<AnyCancellable>()
    private var appearanceWatch: NSKeyValueObservation?

    func applicationWillFinishLaunching(_ notification: Notification) {
        // Aberto pelo "Abrir junto com o Mac"? Aí não mostra janela, só o ícone.
        let ev = NSAppleEventManager.shared().currentAppleEvent
        launchedAtLogin = ev?.eventID == AEEventID(kAEOpenApplication)
            && ev?.paramDescriptor(forKeyword: AEKeyword(keyAEPropData))?.enumCodeValue == OSType(keyAELaunchedAsLogInItem)
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        // Se já tem outro Vibra rodando, sai (evita vibrar em dobro).
        let mine = ProcessInfo.processInfo.processIdentifier
        let others = NSRunningApplication.runningApplications(withBundleIdentifier: Bundle.main.bundleIdentifier ?? "")
            .filter { $0.processIdentifier != mine }
        if !others.isEmpty {
            others.first?.activate()
            NSApp.terminate(nil)
            return
        }
        Engine.shared.start()
        setupStatusItem()
        if !launchedAtLogin { showWindow() }
    }

    private func setupStatusItem() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        statusItem = item
        guard let button = item.button else { return }
        button.target = self
        button.action = #selector(togglePopover(_:))
        button.toolTip = "Vibra"

        let host = NSHostingController(rootView: MenuView())
        host.sizingOptions = [.preferredContentSize]
        popover.contentViewController = host
        popover.behavior = .transient

        // Troca o desenho quando liga/desliga e quando a barra muda de clara pra escura.
        Store.shared.$config.map(\.enabled).removeDuplicates()
            .sink { [weak self] on in self?.statusItem?.button?.image = Brand.menuBarImage(enabled: on) }
            .store(in: &bag)
        appearanceWatch = button.observe(\.effectiveAppearance) { b, _ in
            MainActor.assumeIsolated { b.image = Brand.menuBarImage(enabled: Store.shared.config.enabled) }
        }
    }

    @objc private func togglePopover(_ sender: Any?) {
        guard let button = statusItem?.button else { return }
        if popover.isShown {
            popover.performClose(sender)
        } else {
            NSApp.activate(ignoringOtherApps: true)
            popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
            popover.contentViewController?.view.window?.makeKey()
        }
    }

    /// Clicar no app (Finder, Launchpad, Spotlight) com ele já aberto cai aqui.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        showWindow()
        return true
    }

    /// Janela com os mesmos ajustes do menu — útil quando o ícone some atrás do notch.
    func showWindow() {
        if window == nil {
            let host = NSHostingController(rootView: MenuView())
            let w = NSWindow(contentViewController: host)
            w.title = "Vibra"
            w.styleMask = [.titled, .closable, .miniaturizable, .fullSizeContentView]
            // Barra de título some no fundo da marca.
            w.titlebarAppearsTransparent = true
            w.titleVisibility = .hidden
            w.backgroundColor = Z.bgNS
            w.isReleasedWhenClosed = false
            w.center()
            window = w
        }
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }

    func applicationWillTerminate(_ notification: Notification) {
        Engine.shared.stop()
    }
}

func postEvent(_ key: String) {
    DistributedNotificationCenter.default().postNotificationName(
        vibraEventName, object: key, userInfo: nil, deliverImmediately: true)
}

/// Traduz o JSON de um gancho do Claude Code num evento do Vibra. Não imprime nada:
/// no PermissionRequest, saída vazia significa "não decidi", e a tela de aprovação segue normal.
func runHook() {
    if ProcessInfo.processInfo.environment["CLAUDE_CODE_REMOTE"] == "true" { return }
    let data = FileHandle.standardInput.readDataToEndOfFile()
    let obj = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] ?? [:]
    let event = obj["hook_event_name"] as? String ?? ""
    var type = obj["notification_type"] as? String ?? ""
    let msg = (obj["message"] as? String ?? "").lowercased()

    var key: ClaudeEvent?
    switch event {
    case "PermissionRequest":
        key = .permissao
    case "Stop":
        key = .terminou
    case "Notification":
        if type.isEmpty {
            if msg.contains("permission") { type = "permission_prompt" }
            else if msg.contains("waiting") || msg.contains("idle") { type = "idle_prompt" }
        }
        switch type {
        case "permission_prompt": key = .permissao
        case "idle_prompt": key = .esperando
        case "elicitation_dialog", "elicitation_url_dialog", "agent_needs_input": key = .pergunta
        default: key = nil
        }
    default:
        key = nil
    }
    if let key { postEvent(key.rawValue) }
}

let argv = Array(CommandLine.arguments.dropFirst())
switch argv.first {
case "hook":
    runHook()
    exit(0)
case "evento":
    postEvent(argv.count > 1 ? argv[1] : "")
    exit(0)
case "testar":
    let p = Pattern(rawValue: argv.count > 1 ? argv[1] : "triplo") ?? .triplo
    let power = argv.count > 2 ? Int(argv[2]) ?? 5 : 5
    do {
        let act = try TrackpadActuator()
        act.scale = powerScale(power)
        act.extra = 1.0
        p.play(on: act)
        pausa(0.05)
    } catch {
        FileHandle.standardError.write("Vibra: \(error)\n".data(using: .utf8)!)
        exit(1)
    }
    exit(0)
case "retrato":
    // Desenha a janela do menu num PNG (pra conferir o layout sem abrir o menu).
    registerBrandFonts()
    let out = argv.count > 1 ? argv[1] : "/tmp/vibra-menu.png"
    MainActor.assumeIsolated {
        _ = NSApplication.shared
        NSApp.setActivationPolicy(.prohibited)
        let host = NSHostingView(rootView: MenuView())
        let size = host.fittingSize
        host.frame = NSRect(origin: .zero, size: size)
        let win = NSWindow(contentRect: host.frame, styleMask: [.borderless], backing: .buffered, defer: false)
        win.contentView = host
        win.appearance = NSAppearance(named: argv.count > 2 && argv[2] == "escuro" ? .darkAqua : .aqua)
        host.layoutSubtreeIfNeeded()
        host.display()
        if let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds) {
            host.cacheDisplay(in: host.bounds, to: rep)
            try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: out))
        }
    }
    exit(0)
default:
    registerBrandFonts()
    VibraApp.main()
}
