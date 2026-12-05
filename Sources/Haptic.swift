import Foundation
import IOKit

/// Acesso direto ao atuador do Force Touch trackpad via framework privado
/// MultitouchSupport. Funciona mesmo com o app em segundo plano (ao contrário
/// do NSHapticFeedbackManager, que só vibra pro app em foco).
///
/// Formas de onda conhecidas (mactic, engenharia reversa):
///   1 clique fraco · 2 clique forte (Force Click) · 3 zumbido/notificação
///   4 toque leve · 5 toque médio · 6 toque forte · 15 baque suave · 16 baque forte
final class TrackpadActuator: @unchecked Sendable {
    private typealias CreateFn = @convention(c) (UInt64) -> Unmanaged<CFTypeRef>?
    private typealias OpenFn = @convention(c) (CFTypeRef, UInt32) -> Int32
    private typealias CloseFn = @convention(c) (CFTypeRef) -> Int32
    /// Assinatura real (desmontada no macOS 27): (atuador, id 0…36, flags, escala, extra).
    /// A forma 3 vira um relatório HID de 3 bytes [01, B1, B2]:
    ///   B1 = escala (0 conta como 1; limitada a 0…2): 0.5→0x0e, 1→0x14, 2→0x28.
    ///        Na prática, escala 2 foi sentida como MAIS FRACA.
    ///   B2 = extra, em três níveis: <1 → 0x60, 0 ou 1 → 0x90, ≥1.5 → 0xc0 (o mais forte,
    ///        faz até barulho). Esse é o parâmetro que manda na força sentida.
    /// Flags bit 3 inverte o id; bits 0–2 multiplicam a escala por fatores (≤1) da forma.
    private typealias ActuateFn = @convention(c) (CFTypeRef, Int32, UInt32, Float32, Float32) -> Int32

    private let create: CreateFn
    private let open: OpenFn
    private let close: CloseFn
    private let actuate: ActuateFn
    private let deviceID: UInt64

    init() throws {
        let path = "/System/Library/PrivateFrameworks/MultitouchSupport.framework/MultitouchSupport"
        guard let lib = dlopen(path, RTLD_NOW) else { throw Err("não consegui abrir o MultitouchSupport") }
        func sym<T>(_ name: String, _: T.Type) throws -> T {
            guard let p = dlsym(lib, name) else { throw Err("símbolo \(name) não existe nessa versão do macOS") }
            return unsafeBitCast(p, to: T.self)
        }
        create = try sym("MTActuatorCreateFromDeviceID", CreateFn.self)
        open = try sym("MTActuatorOpen", OpenFn.self)
        close = try sym("MTActuatorClose", CloseFn.self)
        actuate = try sym("MTActuatorActuate", ActuateFn.self)
        guard let id = Self.findDeviceID() else { throw Err("nenhum trackpad com atuador encontrado") }
        deviceID = id

        // Confere já na largada que o atuador abre, pra erro aparecer cedo.
        guard let ref = create(deviceID)?.takeRetainedValue() else { throw Err("MTActuatorCreateFromDeviceID falhou") }
        let r = open(ref, 0)
        guard r == 0 else { throw Err(String(format: "MTActuatorOpen falhou (0x%08x)", r)) }
        _ = close(ref)
    }

    /// Um pulso com a forma de onda `id`.
    ///
    /// O handle do atuador é de um tiro só: depois do primeiro MTActuatorActuate, as
    /// chamadas seguintes retornam 0 mas não vibram. Por isso cada pulso cria, abre,
    /// dispara e fecha um handle novo.
    /// Padrões: escala 1 e extra 1 (B2 = 0x90). Nos testes de uso, o 0x90 foi sentido melhor
    /// que o 0xc0 (mais agudo e barulhento) e que o 0x60 (grave demais).
    /// Dá pra mudar com --forca e --extra.
    var scale: Float32 = 1.0
    var flags: UInt32 = 0
    var extra: Float32 = 1.0

    @discardableResult
    func pulse(id: Int32) -> Int32 {
        guard let ref = create(deviceID)?.takeRetainedValue() else { return -1 }
        let r = open(ref, 0)
        guard r == 0 else { return r }
        defer { _ = close(ref) }
        return actuate(ref, id, flags, scale, extra)
    }

    /// Toca uma sequência de (forma de onda, pausa depois em segundos).
    func play(_ steps: [(Int32, Double)]) {
        for (id, pause) in steps {
            pulse(id: id)
            if pause > 0 { pausa(pause) }
        }
    }

    /// Procura no IORegistry o trackpad (interno de preferência) que aceita atuação.
    private static func findDeviceID() -> UInt64? {
        var iter: io_iterator_t = 0
        guard IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("AppleMultitouchDevice"), &iter) == KERN_SUCCESS else { return nil }
        defer { IOObjectRelease(iter) }
        var external: UInt64?
        while true {
            let svc = IOIteratorNext(iter)
            if svc == 0 { break }
            defer { IOObjectRelease(svc) }
            func prop(_ k: String) -> Any? {
                IORegistryEntryCreateCFProperty(svc, k as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue()
            }
            guard (prop("ActuationSupported") as? Bool) == true,
                  let id = (prop("Multitouch ID") as? NSNumber)?.uint64Value else { continue }
            if (prop("MT Built-In") as? Bool) == true { return id }
            external = external ?? id
        }
        return external
    }
}

struct Err: Error, CustomStringConvertible {
    let description: String
    init(_ s: String) { description = s }
}

/// Converte "3:150 3:150 16" em passos (forma de onda, pausa depois). Pausa padrão: 150 ms.
func parseSequence(_ s: String) -> [(Int32, Double)]? {
    var out: [(Int32, Double)] = []
    for tok in s.split(separator: " ") {
        let p = tok.split(separator: ":")
        guard let id = Int32(p[0]) else { return nil }
        let ms = p.count > 1 ? Double(p[1]) : 150
        guard let ms else { return nil }
        out.append((id, ms / 1000))
    }
    return out.isEmpty ? nil : out
}

/// Padrões de vibração com nome, pra usar na linha de comando e no daemon.
enum Pattern: String, CaseIterable, Identifiable {
    case toque, duplo, triplo, insistente, zumbido, grupinhos, pulsar, batida, alerta

    var id: String { rawValue }

    /// Nome pra mostrar no app.
    var title: String {
        switch self {
        case .toque: "Toque"
        case .duplo: "Duplo"
        case .triplo: "Triplo"
        case .insistente: "Insistente"
        case .zumbido: "Zumbido"
        case .grupinhos: "Grupinhos"
        case .pulsar: "Pulsar"
        case .batida: "Batida"
        case .alerta: "Alerta"
        }
    }

    var steps: [(Int32, Double)] {
        switch self {
        case .toque:   return [(6, 0)]
        case .duplo:   return [(6, 0.15), (6, 0)]
        case .triplo:  return [(6, 0.15), (6, 0.15), (6, 0)]
        case .insistente: return [(6, 0.15), (6, 0.15), (6, 0.45), (6, 0.15), (6, 0.15), (6, 0)]
        case .zumbido: return [(3, 0.12), (3, 0.12), (3, 0)]
        case .grupinhos: return [(3, 0.06), (3, 0.06), (3, 0.3), (3, 0.06), (3, 0.06), (3, 0)]
        case .pulsar:  return Array(repeating: (6, 0.06), count: 10)
        case .batida:  return [(16, 0.14), (16, 0.6), (16, 0.14), (16, 0)]
        case .alerta:  return [(2, 0.1), (2, 0.1), (2, 0.35), (2, 0.1), (2, 0.1), (2, 0)]
        }
    }

    func play(on a: TrackpadActuator, id override: Int32? = nil) {
        a.play(steps.map { (override ?? $0.0, $0.1) })
    }
}

/// Pausa bloqueante simples (o vibra é single-thread, não precisa de Task.sleep).
func pausa(_ s: Double) { usleep(UInt32(s * 1_000_000)) }
