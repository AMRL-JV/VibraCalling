import AppKit
import CoreText
import SwiftUI

/// Tokens de produto da Zyion (brand book v2.7) aplicados ao Vibra.
/// Cada cor tem a versão do tema claro e a do escuro e troca sozinha com a aparência.
/// Regra da marca: verde com parcimônia — só no botão principal e em estados ativos.
enum Z {
    static func hex(_ v: UInt32, _ a: CGFloat = 1) -> NSColor {
        NSColor(srgbRed: CGFloat((v >> 16) & 0xFF) / 255, green: CGFloat((v >> 8) & 0xFF) / 255,
                blue: CGFloat(v & 0xFF) / 255, alpha: a)
    }

    static func dynamic(_ light: UInt32, _ dark: UInt32) -> NSColor {
        NSColor(name: nil) { ap in
            hex(ap.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? dark : light)
        }
    }

    // Superfícies
    static let bgNS = dynamic(0xF5F6F4, 0x0A0A0B)
    static let bg = Color(nsColor: bgNS)
    static let surface = Color(nsColor: dynamic(0xFFFFFF, 0x131316))
    static let elevated = Color(nsColor: dynamic(0xECEEEA, 0x1B1D1F))
    /// Filete de base.
    static let border = Color(nsColor: dynamic(0xD8DADC, 0x2A2C2E))

    // Texto
    static let text = Color(nsColor: dynamic(0x1A1B1C, 0xFFFFFF))
    static let secondary = Color(nsColor: dynamic(0x5A5D60, 0xA6A8AB))
    static let muted = Color(nsColor: dynamic(0x8A8D90, 0x5A5D60))

    // Verde da marca: superfície e texto
    static let green = Color(nsColor: dynamic(0x00B84F, 0x00E561))
    static let greenText = Color(nsColor: dynamic(0x007A37, 0x00E561))
    static let onGreen = Color(nsColor: hex(0x0A0A0B))

    // Status (paleta dessaturada, não compete com o verde)
    static let emRota = Color(nsColor: dynamic(0x2E7D4F, 0x53C281))
    static let aguardando = Color(nsColor: dynamic(0x8A6D00, 0xD2A93B))
    static let cancelado = Color(nsColor: dynamic(0xA94442, 0xD07070))

    /// Curva única da marca: rápida e seca, sem quique.
    static let press = Animation.timingCurve(0.2, 0, 0, 1, duration: 0.15)

    static let radiusS: CGFloat = 8
    static let radiusM: CGFloat = 12

    // Tipografia da marca: Space Grotesk só em título; Inter no resto (números em tabular-nums).
    // Pesos na escala do NSFontManager: 5 regular, 6 medium, 8 semibold, 9 bold.

    /// Space Grotesk — título da tela e títulos de seção.
    static func display(_ size: CGFloat, _ weight: Int = 9) -> Font {
        brandFont("Space Grotesk", size, weight)
    }

    /// Inter — corpo, controles, nomes e valores.
    static func body(_ size: CGFloat, _ weight: Int = 5) -> Font {
        brandFont("Inter", size, weight)
    }

    private static func brandFont(_ family: String, _ size: CGFloat, _ weight: Int) -> Font {
        if let f = NSFontManager.shared.font(withFamily: family, traits: [], weight: weight, size: size) {
            return Font(f)
        }
        let w: Font.Weight = weight >= 9 ? .bold : weight >= 8 ? .semibold : weight >= 6 ? .medium : .regular
        return .system(size: size, weight: w)
    }
}

/// Registra as fontes que vão dentro do app (Contents/Resources/Fonts), só pra este processo.
func registerBrandFonts() {
    guard let dir = Bundle.main.resourceURL?.appendingPathComponent("Fonts"),
          let files = try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)
    else { return }
    for f in files where f.pathExtension.lowercased() == "ttf" {
        CTFontManagerRegisterFontsForURL(f as CFURL, .process, nil)
    }
}

/// O único botão preenchido da tela: a ação principal.
struct ZPrimaryButton: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(Z.body(12, 8))
            .foregroundStyle(Z.onGreen)
            .padding(.horizontal, 12)
            .frame(height: 24)
            .background(RoundedRectangle(cornerRadius: Z.radiusS).fill(Z.green.opacity(configuration.isPressed ? 0.85 : 1)))
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .animation(Z.press, value: configuration.isPressed)
    }
}

/// Todo o resto: contorno silencioso.
struct ZOutlineButton: ButtonStyle {
    var square = false
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(Z.body(12, 6))
            .foregroundStyle(Z.text)
            .padding(.horizontal, square ? 0 : 12)
            .frame(width: square ? 26 : nil, height: 22)
            .background(RoundedRectangle(cornerRadius: Z.radiusS).fill(configuration.isPressed ? Z.elevated : .clear))
            .overlay(RoundedRectangle(cornerRadius: Z.radiusS).stroke(Z.border, lineWidth: 1))
            .contentShape(Rectangle())
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .animation(Z.press, value: configuration.isPressed)
    }
}

extension View {
    /// Moldura de contorno pros menus de escolha.
    func zOutlined(width: CGFloat? = nil) -> some View {
        self
            .padding(.horizontal, 8)
            .frame(width: width, height: 22, alignment: .leading)
            .overlay(RoundedRectangle(cornerRadius: Z.radiusS).stroke(Z.border, lineWidth: 1))
    }
}

/// Filete interno entre seções.
struct Filete: View {
    var body: some View { Rectangle().fill(Z.border).frame(height: 1) }
}

/// Rótulo de seção: caixa alta, espaçado, cinza.
struct SectionLabel: View {
    let text: String
    var body: some View {
        Text(text.uppercased())
            .font(Z.display(11.5, 9))
            .tracking(0.9)
            .foregroundStyle(Z.secondary)
    }
}
