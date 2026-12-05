import Foundation

// vibra [padrão] [--id N] [--espera S]
//   padrão: toque | duplo | triplo | zumbido | pulsar | batida | alerta   (padrão: duplo)
//   --id N       força a forma de onda N em todos os pulsos (teste)
//   --espera S   espera S segundos antes de vibrar (pra dar tempo de pôr o dedo)
// vibra --seq "3:150 3:150 16"   sequência livre: forma[:pausa em ms]
// vibra --varrer   toca as formas de onda 1..16, uma por segundo, anunciando no terminal
// vibra escutar    fica rodando e vibra a cada notificação (regras em ~/.config/vibra/apps.conf)
// vibra ao-tocar [padrão] [--atraso ms] [--timeout s]   espera o dedo encostar e só então vibra

var args = Array(CommandLine.arguments.dropFirst())
func take(_ flag: String) -> String? {
    guard let i = args.firstIndex(of: flag), i + 1 < args.count else { return nil }
    let v = args[i + 1]; args.removeSubrange(i...i + 1); return v
}
func fail(_ msg: String, code: Int32 = 1) -> Never {
    FileHandle.standardError.write("vibra: \(msg)\n".data(using: .utf8)!)
    exit(code)
}

let forcedID = take("--id").flatMap { Int32($0) }
let wait = take("--espera").flatMap { Double($0) } ?? 0
let sweep = args.contains("--varrer"); args.removeAll { $0 == "--varrer" }
let seq = take("--seq")
let scaleArg = take("--forca").flatMap { Float32($0) }
let flagsArg = take("--flags").flatMap { UInt32($0) }
let extraArg = take("--extra").flatMap { Float32($0) }
let touchTimeout = take("--timeout").flatMap { Double($0) } ?? 20
let touchDelay = (take("--atraso").flatMap { Double($0) } ?? 0) / 1000

if args.first == "escutar" {
    do { try await listen() } catch { fail("\(error)") }
    exit(0)
}

do {
    let act = try TrackpadActuator()
    if let scaleArg { act.scale = scaleArg }
    if let flagsArg { act.flags = flagsArg }
    if let extraArg { act.extra = extraArg }
    if wait > 0 { pausa(wait) }

    if sweep {
        for id in Int32(1)...36 {
            let r = act.pulse(id: id)
            print("forma \(id)\(r == 0 ? "" : String(format: "  (não suportada, 0x%08x)", r))")
            fflush(stdout)
            pausa(0.3)
        }
        exit(0)
    }

    // "ao-tocar": arma a vibração e só dispara quando o dedo encostar no trackpad.
    let onTouch = args.first == "ao-tocar"
    if onTouch { args.removeFirst() }

    let playIt: () -> Void
    if let seq {
        guard let steps = parseSequence(seq) else { fail("sequência inválida: \(seq)", code: 2) }
        playIt = { act.play(steps) }
    } else {
        let name = args.first ?? "triplo"
        guard let p = Pattern(rawValue: name) else {
            fail("padrão desconhecido: \(name). Use: \(Pattern.allCases.map(\.rawValue).joined(separator: ", "))", code: 2)
        }
        playIt = { p.play(on: act, id: forcedID) }
    }

    if onTouch {
        try startTouchMonitor()
        pausa(0.1) // primeiros frames chegarem
        let ok = fireOnNextTouch(timeout: touchTimeout, delay: touchDelay, fire: playIt)
        if !ok { fail("ninguém encostou no trackpad a tempo", code: 3) }
    } else {
        playIt()
    }
    pausa(0.05) // deixa o último pulso terminar antes de fechar o atuador
} catch {
    fail("\(error)")
}
