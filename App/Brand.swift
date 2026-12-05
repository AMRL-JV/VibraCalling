import AppKit

/// Identidade visual do Vibra: trackpad com o toque verde no meio e marcas de vibração
/// em V dos lados, nas cores da Zyion — tinta preta/branca, verde só no núcleo.
enum Brand {
    static let ink = NSColor(srgbRed: 0x0A / 255, green: 0x0A / 255, blue: 0x0B / 255, alpha: 1)
    /// Verde sobre fundo claro.
    static let greenOnLight = NSColor(srgbRed: 0x00 / 255, green: 0xB8 / 255, blue: 0x4F / 255, alpha: 1)
    /// Verde sobre fundo escuro.
    static let greenOnDark = NSColor(srgbRed: 0x00 / 255, green: 0xE5 / 255, blue: 0x61 / 255, alpha: 1)

    /// Como as marcas de vibração aparecem dos lados do toque.
    enum Mark: String, CaseIterable {
        /// Zigue-zague em pé dentro do trackpad, um de cada lado do ponto.
        case dentro
        /// Linha de pulso em V deitada, saindo do ponto pros dois lados.
        case linha
        /// Zigue-zague em pé do lado de fora do trackpad.
        case fora
    }

    /// Variante em uso no app.
    static let mark: Mark = .dentro

    /// Geometria numa caixa de `width`×24 unidades (eixo y pra cima, centro em y = 12).
    struct Geometry {
        var width: CGFloat
        var pad: CGRect
        var radius: CGFloat
        var dot: CGFloat
        /// Marca do lado esquerdo; a do direito é o espelho.
        var left: [CGPoint]
    }

    static func geometry(_ m: Mark) -> Geometry {
        func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x, y: y) }
        switch m {
        case .dentro:
            return Geometry(width: 24, pad: CGRect(x: 2, y: 5, width: 20, height: 14), radius: 3.6, dot: 2.1,
                            left: [p(7.0, 16.0), p(5.6, 14.0), p(7.4, 12.0), p(5.6, 10.0), p(7.0, 8.0)])
        case .linha:
            return Geometry(width: 24, pad: CGRect(x: 2, y: 5, width: 20, height: 14), radius: 3.6, dot: 2.1,
                            left: [p(4.0, 12), p(5.2, 12), p(6.3, 14.6), p(7.6, 9.4), p(8.7, 12)])
        case .fora:
            return Geometry(width: 28, pad: CGRect(x: 6.2, y: 5.5, width: 15.6, height: 13), radius: 3.2, dot: 2.1,
                            left: [p(2.9, 16.0), p(1.4, 14.0), p(3.3, 12.0), p(1.4, 10.0), p(2.9, 8.0)])
        }
    }

    /// Desenha o glifo na caixa da variante. `lineWidth` é o traço do trackpad;
    /// as marcas de vibração usam um traço um pouco mais fino pra não embolar.
    static func drawGlyph(in ctx: CGContext, mark m: Mark = mark, ink: CGColor, core: CGColor, lineWidth: CGFloat = 2.0) {
        let g = geometry(m)
        ctx.saveGState()
        ctx.setLineCap(.round)
        ctx.setLineJoin(.round)
        ctx.setStrokeColor(ink)
        ctx.setLineWidth(lineWidth)
        ctx.addPath(CGPath(roundedRect: g.pad, cornerWidth: g.radius, cornerHeight: g.radius, transform: nil))
        ctx.strokePath()
        ctx.setLineWidth(lineWidth * 0.85)
        ctx.setLineJoin(.miter)
        ctx.setMiterLimit(6)
        for mirror in [false, true] {
            let pts = g.left.map { mirror ? CGPoint(x: g.width - $0.x, y: $0.y) : $0 }
            ctx.addLines(between: pts)
            ctx.strokePath()
        }
        let c = CGPoint(x: g.width / 2, y: 12)
        ctx.setFillColor(core)
        ctx.fillEllipse(in: CGRect(x: c.x - g.dot, y: c.y - g.dot, width: g.dot * 2, height: g.dot * 2))
        ctx.restoreGState()
    }

    /// Ícone do app num quadro S×S, seguindo a grade do macOS (corpo de 824 em 1024).
    static func drawAppIcon(in ctx: CGContext, size s: CGFloat, mark m: Mark = mark) {
        let body = s * 824 / 1024
        let k = body / 112
        ctx.saveGState()
        ctx.translateBy(x: (s - body) / 2, y: (s - body) / 2)

        // Fundo preto com sombra leve, como os ícones do sistema.
        ctx.saveGState()
        ctx.setShadow(offset: CGSize(width: 0, height: -s * 0.010), blur: s * 0.022,
                      color: NSColor.black.withAlphaComponent(0.35).cgColor)
        ctx.setFillColor(ink.cgColor)
        ctx.addPath(CGPath(roundedRect: CGRect(x: 0, y: 0, width: body, height: body),
                           cornerWidth: 26 * k, cornerHeight: 26 * k, transform: nil))
        ctx.fillPath()
        ctx.restoreGState()

        // O mesmo glifo da barra, ampliado pra ocupar ~80% da largura do corpo.
        let g = geometry(m)
        let f = 90 / g.width
        ctx.scaleBy(x: k, y: k)
        ctx.translateBy(x: (112 - g.width * f) / 2, y: (112 - 24 * f) / 2)
        ctx.scaleBy(x: f, y: f)
        drawGlyph(in: ctx, mark: m, ink: NSColor.white.cgColor, core: greenOnDark.cgColor, lineWidth: 2.3)
        ctx.restoreGState()
    }

    /// Escala do glifo na barra de menus (pontos por unidade).
    static let menuScale: CGFloat = 0.92

    /// Ícone da barra de menus. Desenhado na hora de exibir, então a tinta acompanha
    /// a aparência da barra (preta na clara, branca na escura) e o verde troca de tom.
    static func menuBarImage(enabled: Bool, mark m: Mark = mark) -> NSImage {
        let g = geometry(m)
        let size = NSSize(width: ceil(g.width * menuScale), height: 16)
        let img = NSImage(size: size, flipped: false) { _ in
            guard let ctx = NSGraphicsContext.current?.cgContext else { return false }
            let dark = NSAppearance.currentDrawing().bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
            let inkColor = dark ? NSColor.white : ink
            let core = enabled ? (dark ? greenOnDark : greenOnLight) : inkColor.withAlphaComponent(0.3)
            ctx.translateBy(x: (size.width - g.width * menuScale) / 2, y: (size.height - 24 * menuScale) / 2)
            ctx.scaleBy(x: menuScale, y: menuScale)
            drawGlyph(in: ctx, mark: m, ink: inkColor.withAlphaComponent(enabled ? 1 : 0.5).cgColor, core: core.cgColor)
            return true
        }
        img.isTemplate = false
        return img
    }
}
