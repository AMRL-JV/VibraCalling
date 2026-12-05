import AppKit

// Gera o AppIcon.iconset (todos os tamanhos do macOS), uma prova da variante em uso
// e uma folha comparando as variantes das marcas de vibração.
// Uso: gera-icone <pasta-de-saida>
let out = URL(fileURLWithPath: CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "build/icone")
let iconset = out.appendingPathComponent("AppIcon.iconset")
try? FileManager.default.createDirectory(at: iconset, withIntermediateDirectories: true)

func render(_ w: Int, _ h: Int, _ draw: (CGContext) -> Void) -> Data {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: w, pixelsHigh: h, bitsPerSample: 8,
                               samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                               colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    let g = NSGraphicsContext(bitmapImageRep: rep)!
    NSGraphicsContext.current = g
    draw(g.cgContext)
    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])!
}

for (base, scales) in [(16, [1, 2]), (32, [1, 2]), (128, [1, 2]), (256, [1, 2]), (512, [1, 2])] {
    for sc in scales {
        let px = base * sc
        let name = sc == 1 ? "icon_\(base)x\(base).png" : "icon_\(base)x\(base)@2x.png"
        let data = render(px, px) { Brand.drawAppIcon(in: $0, size: CGFloat(px)) }
        try data.write(to: iconset.appendingPathComponent(name))
    }
}

let barLight = NSColor(srgbRed: 0.91, green: 0.91, blue: 0.90, alpha: 1)
let barDark = NSColor(srgbRed: 0.11, green: 0.11, blue: 0.12, alpha: 1)

/// Faixa de barra de menus com o glifo a `px` pixels por ponto.
func menuStrip(_ ctx: CGContext, _ m: Brand.Mark, x: CGFloat, y: CGFloat, w: CGFloat, px: CGFloat, dark: Bool) {
    let h = 24 * px
    ctx.setFillColor((dark ? barDark : barLight).cgColor)
    ctx.fill(CGRect(x: x, y: y, width: w, height: h))
    let g = Brand.geometry(m)
    let u = Brand.menuScale * px
    ctx.saveGState()
    ctx.translateBy(x: x + (w - g.width * u) / 2, y: y + (h - 24 * u) / 2)
    ctx.scaleBy(x: u, y: u)
    Brand.drawGlyph(in: ctx, mark: m, ink: (dark ? NSColor.white : Brand.ink).cgColor,
                    core: (dark ? Brand.greenOnDark : Brand.greenOnLight).cgColor)
    ctx.restoreGState()
}

func label(_ s: String, x: CGFloat, y: CGFloat, size: CGFloat = 22) {
    let attrs: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: size, weight: .semibold),
                                                .foregroundColor: NSColor(white: 0.15, alpha: 1)]
    (s as NSString).draw(at: NSPoint(x: x, y: y), withAttributes: attrs)
}

// Prova da variante em uso: ícone em 256 + barra clara e escura em 4x.
let prova = render(760, 300) { ctx in
    ctx.setFillColor(NSColor(white: 0.96, alpha: 1).cgColor)
    ctx.fill(CGRect(x: 0, y: 0, width: 760, height: 300))
    ctx.saveGState(); ctx.translateBy(x: 22, y: 22); Brand.drawAppIcon(in: ctx, size: 256); ctx.restoreGState()
    menuStrip(ctx, Brand.mark, x: 310, y: 160, w: 420, px: 4, dark: false)
    menuStrip(ctx, Brand.mark, x: 310, y: 40, w: 420, px: 4, dark: true)
}
try prova.write(to: out.appendingPathComponent("prova.png"))

// Folha de variantes: ícone grande, ícone pequeno no tamanho real, barra em 2x (Retina real) e em 5x.
let marks = Brand.Mark.allCases
let names: [Brand.Mark: String] = [.dentro: "1 · zigue-zague dentro", .linha: "2 · pulso em V deitado", .fora: "3 · zigue-zague fora"]
let colW: CGFloat = 330
let folha = render(Int(colW) * marks.count, 640) { ctx in
    ctx.setFillColor(NSColor(white: 0.97, alpha: 1).cgColor)
    ctx.fill(CGRect(x: 0, y: 0, width: colW * CGFloat(marks.count), height: 640))
    for (i, m) in marks.enumerated() {
        let x0 = CGFloat(i) * colW
        label(names[m]!, x: x0 + 24, y: 600)
        ctx.saveGState(); ctx.translateBy(x: x0 + 55, y: 360); Brand.drawAppIcon(in: ctx, size: 220, mark: m); ctx.restoreGState()
        // ícone pequeno: 32 e 64 px, como no Finder/Dock
        ctx.saveGState(); ctx.translateBy(x: x0 + 100, y: 300); Brand.drawAppIcon(in: ctx, size: 32, mark: m); ctx.restoreGState()
        ctx.saveGState(); ctx.translateBy(x: x0 + 150, y: 284); Brand.drawAppIcon(in: ctx, size: 64, mark: m); ctx.restoreGState()
        // barra no tamanho real de tela Retina (2 px por ponto)
        menuStrip(ctx, m, x: x0 + 24, y: 220, w: 135, px: 2, dark: false)
        menuStrip(ctx, m, x: x0 + 171, y: 220, w: 135, px: 2, dark: true)
        // barra ampliada
        menuStrip(ctx, m, x: x0 + 24, y: 106, w: colW - 48, px: 4.5, dark: false)
        menuStrip(ctx, m, x: x0 + 24, y: -2 + 0, w: colW - 48, px: 4.5, dark: true)
    }
}
try folha.write(to: out.appendingPathComponent("variantes.png"))
print("ok: \(iconset.path)")
