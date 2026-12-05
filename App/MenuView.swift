import SwiftUI

/// Barra de potência: 5 barrinhas crescentes, clicáveis. As cheias ficam na cor do texto
/// e a da ponta fica verde (o segmento herói da marca); as vazias ficam no filete.
struct PowerBar: View {
    @Binding var level: Int
    var compact = false

    var body: some View {
        HStack(alignment: .bottom, spacing: compact ? 2 : 3) {
            ForEach(1...5, id: \.self) { i in
                RoundedRectangle(cornerRadius: 2)
                    .fill(i == level ? Z.green : i < level ? Z.text : Z.border)
                    .frame(width: compact ? 5 : 12, height: CGFloat(compact ? 3 + i * 2 : 6 + i * 4))
                    .contentShape(Rectangle())
                    .onTapGesture { level = i }
            }
        }
        .animation(Z.press, value: level)
        .help("Potência \(level) de 5")
    }
}

/// Seletor de padrão de vibração, com moldura de contorno.
struct PatternPicker: View {
    @Binding var selection: String
    var allowDefault = true

    private var title: String {
        switch selection {
        case "padrao": "Padrão"
        case "nada": "Não vibrar"
        default: Pattern(rawValue: selection)?.title ?? selection
        }
    }

    var body: some View {
        Menu {
            Picker("", selection: $selection) {
                if allowDefault { Text("Padrão").tag("padrao") }
                ForEach(Pattern.allCases) { Text($0.title).tag($0.rawValue) }
                Divider()
                Text("Não vibrar").tag("nada")
            }
            .pickerStyle(.inline)
            .labelsHidden()
        } label: {
            Text(title)
        }
        .menuStyle(.borderlessButton)
        .tint(Z.text)
        .zOutlined(width: 116)
    }
}

/// Uma linha de regra: nome, padrão, potência própria e botão de testar.
struct RuleRow<Icon: View>: View {
    let title: String
    @Binding var rule: Rule
    @ViewBuilder var icon: () -> Icon
    let test: () -> Void

    var body: some View {
        HStack(spacing: 8) {
            icon().frame(width: 18).foregroundStyle(Z.secondary)
            Text(title).lineLimit(1).truncationMode(.tail)
            Spacer(minLength: 4)
            PatternPicker(selection: $rule.pattern)
            Menu {
                Picker("", selection: $rule.power) {
                    Text("Geral").tag(0)
                    ForEach(1...5, id: \.self) { i in Text("Potência \(i)").tag(i) }
                }
                .pickerStyle(.inline)
                .labelsHidden()
            } label: {
                Text(rule.power == 0 ? "Geral" : "\(rule.power)/5").monospacedDigit()
            }
            .menuStyle(.borderlessButton)
            .tint(Z.text)
            .zOutlined(width: 68)
            Button(action: test) { Image(systemName: "play.fill").font(.system(size: 9)) }
                .buttonStyle(ZOutlineButton(square: true))
                .help("Testar")
        }
    }
}

struct MenuView: View {
    @ObservedObject var store = Store.shared

    var body: some View {
        VStack(spacing: 0) {
            header
            Filete()
            VStack(spacing: 12) {
                // Estrutura "agrupada": uma superfície só, seções separadas por filete.
                VStack(alignment: .leading, spacing: 0) {
                    general.padding(12)
                    Filete()
                    claudeSection.padding(12)
                    Filete()
                    appsSection.padding(12)
                    Filete()
                    recentSection.padding(12)
                }
                .background(RoundedRectangle(cornerRadius: Z.radiusM).fill(Z.surface))
                .overlay(RoundedRectangle(cornerRadius: Z.radiusM).stroke(Z.border, lineWidth: 1))
                footer
            }
            .padding(14)
        }
        .frame(width: 470)
        .font(Z.body(13))
        .foregroundStyle(Z.text)
        .tint(Z.green)
        .background(Z.bg)
    }

    private var header: some View {
        HStack(spacing: 8) {
            Image(nsImage: Brand.menuBarImage(enabled: store.config.enabled))
            Text("Vibra").font(Z.display(19, 9))
            Spacer()
            Text(store.config.enabled ? "ligado" : "desligado")
                .font(Z.body(12, 6))
                .foregroundStyle(Z.secondary)
            Toggle("", isOn: $store.config.enabled).toggleStyle(.switch).labelsHidden()
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
    }

    private var general: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Potência geral")
                Spacer()
                PowerBar(level: $store.config.power)
                    .padding(.trailing, 6)
                Button("Testar") {
                    Engine.shared.test(Rule(pattern: "padrao", power: 0))
                }
                .buttonStyle(ZPrimaryButton())
            }
            HStack {
                Text("Padrão para apps")
                Spacer()
                PatternPicker(selection: $store.config.defaultPattern, allowDefault: false)
            }
            Toggle("Vibrar de novo quando eu encostar no trackpad", isOn: $store.config.remindOnTouch)
            if store.config.remindOnTouch {
                Stepper(value: $store.config.remindMinutes, in: 5...240, step: 5) {
                    Text("…se encostar em até \(store.config.remindMinutes) min").monospacedDigit()
                }
                .font(Z.body(12))
                .foregroundStyle(Z.secondary)
                .padding(.leading, 20)
            }
            if !store.actuatorOK {
                Label("Não achei o motor do trackpad.", systemImage: "exclamationmark.triangle")
                    .font(Z.body(12)).foregroundStyle(Z.aguardando)
            }
        }
    }

    private var claudeSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                SectionLabel(text: "Claude Code")
                Spacer()
                if store.claudeHooksInstalled {
                    Label("ganchos ligados", systemImage: "checkmark.circle.fill")
                        .font(Z.body(12)).foregroundStyle(Z.emRota)
                } else {
                    Label("ganchos não instalados", systemImage: "xmark.circle")
                        .font(Z.body(12)).foregroundStyle(Z.secondary)
                }
            }
            ForEach(ClaudeEvent.allCases) { ev in
                RuleRow(title: ev.title, rule: store.claudeBinding(ev)) {
                    Image(systemName: ev.symbol)
                } test: {
                    Engine.shared.test(store.rule(for: ev))
                }
            }
        }
    }

    private var appsSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionLabel(text: "Apps")
            if store.sortedApps.isEmpty {
                Text("Cada app aparece aqui quando mandar a primeira notificação.")
                    .font(Z.body(12)).foregroundStyle(Z.secondary)
            } else {
                ScrollView {
                    VStack(spacing: 8) {
                        ForEach(store.sortedApps, id: \.self) { id in
                            RuleRow(title: store.appName(id), rule: store.appBinding(id)) {
                                if let img = store.icon(forApp: id) { Image(nsImage: img) } else { Image(systemName: "app") }
                            } test: {
                                Engine.shared.test(store.rule(forApp: id))
                            }
                            .contextMenu { Button("Remover da lista") { store.forgetApp(id) } }
                        }
                    }
                    .padding(.vertical, 1)
                }
                // Altura fixa: com altura flexível a janela espreme a lista até sumir.
                .frame(height: min(CGFloat(store.sortedApps.count) * 30 - 6, 200))
            }
        }
    }

    private var recentSection: some View {
        VStack(alignment: .leading, spacing: 4) {
            SectionLabel(text: "Últimos avisos")
            if store.recent.isEmpty {
                Text("Nenhum ainda.").font(Z.body(12)).foregroundStyle(Z.secondary)
            }
            ForEach(store.recent) { e in
                HStack(spacing: 6) {
                    Text(e.date, format: .dateTime.hour().minute().second())
                        .monospacedDigit().foregroundStyle(Z.secondary)
                    Text(e.source).font(Z.body(12, 8))
                    Text(e.detail).foregroundStyle(Z.secondary)
                }
                .font(Z.body(12))
                .lineLimit(1)
            }
        }
    }

    private var footer: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Toggle("Abrir junto com o Mac", isOn: Binding(
                    get: { store.loginItemEnabled },
                    set: { store.setLoginItem($0) }
                ))
                Spacer()
                Button("Sair") { NSApp.terminate(nil) }
                    .buttonStyle(ZOutlineButton())
            }
            if let err = store.loginItemError {
                Text(err).font(Z.body(12)).foregroundStyle(Z.cancelado)
            }
        }
        .padding(.horizontal, 2)
    }
}
