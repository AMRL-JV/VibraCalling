import AppKit

/// Nome da notificação distribuída que o `Vibra hook` (chamado pelo Claude Code) envia.
let vibraEventName = Notification.Name("local.vibra.evento")

/// O motor: escuta notificações do macOS e eventos do Claude Code, e vibra.
@MainActor
final class Engine {
    static let shared = Engine()

    private let store = Store.shared
    private let hapticQueue = DispatchQueue(label: "vibra.haptic")
    private var actuator: TrackpadActuator?
    private var logProc: Process?
    private var buffer = Data()

    private var lastBuzz = Date.distantPast
    private var lastClaudeEvent = Date.distantPast
    private var lastByKey: [String: Date] = [:]
    /// Lembrete armado: vibra de novo no próximo toque no trackpad.
    private var pending: (pattern: Pattern, power: Int, at: Date, source: String)?

    func start() {
        vibraLog("iniciando")
        do {
            actuator = try TrackpadActuator()
        } catch {
            store.actuatorOK = false
            vibraLog("atuador: \(error)")
        }

        do {
            TouchState.onTouchDown = { MainActor.assumeIsolated { Engine.shared.touchDown() } }
            try startTouchMonitor()
        } catch {
            vibraLog("monitor de toque: \(error)")
        }

        startLogStream()

        DistributedNotificationCenter.default().addObserver(forName: vibraEventName, object: nil, queue: .main) { n in
            let key = n.object as? String ?? ""
            MainActor.assumeIsolated { Engine.shared.claude(key) }
        }

        if !store.config.loginItemAsked {
            store.config.loginItemAsked = true
            store.setLoginItem(true)
            vibraLog("abrir com o Mac: \(store.loginItemEnabled ? "ligado" : "falhou: \(store.loginItemError ?? "?")")")
        }
    }

    func stop() {
        logProc?.terminate()
    }

    // MARK: Fontes de eventos

    /// Notificação do macOS entregue com banner.
    func appNotification(_ bundle: String) {
        store.registerApp(bundle)
        // O app do Claude também manda notificação do sistema; se o gancho já avisou, não repete.
        if bundle == "com.anthropic.claudefordesktop", Date().timeIntervalSince(lastClaudeEvent) < 8 {
            store.addRecent(store.appName(bundle), "notificação · já avisada pelo gancho")
            return
        }
        fire(store.rule(forApp: bundle), source: store.appName(bundle), detail: "notificação")
    }

    /// Evento vindo dos ganchos do Claude Code.
    func claude(_ key: String) {
        guard let ev = ClaudeEvent(rawValue: key) else { return }
        // O mesmo pedido de permissão chega por dois ganchos (Notification e PermissionRequest).
        if let last = lastByKey[key], Date().timeIntervalSince(last) < 10 { return }
        lastByKey[key] = Date()
        lastClaudeEvent = Date()
        fire(store.rule(for: ev), source: "Claude Code", detail: ev.title)
    }

    private func fire(_ rule: Rule, source: String, detail: String) {
        guard store.config.enabled else { return }
        guard let (p, power) = store.resolve(rule) else {
            store.addRecent(source, "\(detail) · sem vibração")
            return
        }
        guard Date().timeIntervalSince(lastBuzz) > 1.5 else {
            store.addRecent(source, "\(detail) · agrupada")
            return
        }
        lastBuzz = Date()
        play(p, power: power)
        store.addRecent(source, "\(detail) · \(p.title) \(power)/5")
        // Se o dedo não estava no trackpad, vibra de novo quando encostar.
        if store.config.remindOnTouch && TouchState.fingers == 0 {
            pending = (p, power, Date(), source)
        }
    }

    private func touchDown() {
        if !store.touchOK { store.touchOK = true; vibraLog("primeiro toque detectado") }
        guard let pd = pending else { return }
        let age = Date().timeIntervalSince(pd.at)
        if age > Double(store.config.remindMinutes) * 60 { pending = nil; return }
        guard age > 0.8 else { return }
        pending = nil
        play(pd.pattern, power: pd.power)
        store.addRecent(pd.source, "lembrete ao encostar")
    }

    // MARK: Vibração

    func play(_ p: Pattern, power: Int) {
        guard let act = actuator else { return }
        let s = powerScale(power)
        hapticQueue.async {
            act.scale = s
            act.extra = 1.0
            p.play(on: act)
        }
    }

    /// Botão "testar" do app: ignora agrupamento e não arma lembrete.
    func test(_ rule: Rule) {
        guard let (p, power) = store.resolve(rule) else { return }
        play(p, power: power)
    }

    // MARK: Log do sistema (notificações)

    private func startLogStream() {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/log")
        p.arguments = [
            "stream", "--style", "ndjson", "--predicate",
            #"process == "usernoted" AND subsystem == "com.apple.unc" AND category == "application" AND eventMessage BEGINSWITH "Delivering""#,
        ]
        let pipe = Pipe()
        p.standardOutput = pipe
        p.standardError = FileHandle.nullDevice
        pipe.fileHandleForReading.readabilityHandler = { h in
            let d = h.availableData
            guard !d.isEmpty else { return }
            DispatchQueue.main.async { MainActor.assumeIsolated { Engine.shared.consume(d) } }
        }
        p.terminationHandler = { _ in
            // Se o `log stream` cair, reinicia em 5 s.
            DispatchQueue.main.asyncAfter(deadline: .now() + 5) {
                MainActor.assumeIsolated { Engine.shared.startLogStream() }
            }
        }
        do {
            try p.run()
            logProc = p
        } catch {
            vibraLog("log stream: \(error)")
        }
    }

    private func consume(_ d: Data) {
        buffer.append(d)
        while let nl = buffer.firstIndex(of: 0x0a) {
            let line = buffer.subdata(in: buffer.startIndex..<nl)
            buffer.removeSubrange(buffer.startIndex...nl)
            guard let obj = try? JSONSerialization.jsonObject(with: line) as? [String: Any],
                  let msg = obj["eventMessage"] as? String,
                  let dlv = Delivery(message: msg), dlv.showsBanner else { continue }
            appNotification(dlv.app)
        }
    }
}
