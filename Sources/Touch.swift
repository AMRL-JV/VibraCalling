import Foundation

/// Leitura dos toques no trackpad via MultitouchSupport (mesma API do mactic).
/// O callback roda numa thread do framework; só grava em variáveis globais e o
/// resto do programa consulta essas variáveis.
enum TouchState {
    nonisolated(unsafe) static var fingers: Int32 = 0
    nonisolated(unsafe) static var size: Float = 0       // tamanho do contato do 1º dedo
    nonisolated(unsafe) static var pressure: Float = 0   // zPressure do 1º dedo
    nonisolated(unsafe) static var frames: Int = 0
    /// Chamado na fila principal quando o trackpad passa de 0 para ≥1 dedo.
    nonisolated(unsafe) static var onTouchDown: (@Sendable () -> Void)?
}

private typealias CreateListFn = @convention(c) () -> Unmanaged<CFMutableArray>?
private typealias ContactCallback = @convention(c) (UnsafeMutableRawPointer?, UnsafeMutableRawPointer?, Int32, Double, Int32) -> Void
private typealias RegisterFn = @convention(c) (UnsafeMutableRawPointer, ContactCallback) -> Void
private typealias StartFn = @convention(c) (UnsafeMutableRawPointer, Int32) -> Void

private let contactCallback: ContactCallback = { _, touches, n, _, _ in
    if TouchState.fingers == 0, n > 0, let h = TouchState.onTouchDown {
        DispatchQueue.main.async(execute: h)
    }
    TouchState.fingers = n
    TouchState.frames &+= 1
    if n > 0, let t = touches {
        // Estrutura MTTouch de 96 bytes: size em +48, zPressure em +92 (layout do mactic).
        TouchState.size = t.load(fromByteOffset: 48, as: Float.self)
        TouchState.pressure = t.load(fromByteOffset: 92, as: Float.self)
    }
}

/// Liga a leitura de toques em todos os dispositivos multitouch.
func startTouchMonitor() throws {
    let path = "/System/Library/PrivateFrameworks/MultitouchSupport.framework/MultitouchSupport"
    guard let lib = dlopen(path, RTLD_NOW),
          let pList = dlsym(lib, "MTDeviceCreateList"),
          let pReg = dlsym(lib, "MTRegisterContactFrameCallback"),
          let pStart = dlsym(lib, "MTDeviceStart") else { throw Err("API de toque indisponível") }
    let createList = unsafeBitCast(pList, to: CreateListFn.self)
    let register = unsafeBitCast(pReg, to: RegisterFn.self)
    let start = unsafeBitCast(pStart, to: StartFn.self)

    guard let list = createList()?.takeRetainedValue() as? [AnyObject], !list.isEmpty else {
        throw Err("nenhum dispositivo multitouch")
    }
    for dev in list {
        let p = Unmanaged.passUnretained(dev).toOpaque()
        register(p, contactCallback)
        start(p, 0)
    }
    // Segura a lista viva enquanto o processo roda.
    _keepDevices = list
}
nonisolated(unsafe) private var _keepDevices: [AnyObject] = []

/// Espera o dedo sair (se já estiver encostado), depois espera encostar, e aí chama `fire`.
/// Retorna false se estourar o tempo.
func fireOnNextTouch(timeout: Double, delay: Double, fire: () -> Void) -> Bool {
    let deadline = Date().addingTimeInterval(timeout)
    if TouchState.fingers > 0 {
        print("dedo já encostado, esperando levantar…"); fflush(stdout)
        while TouchState.fingers > 0 { if Date() > deadline { return false }; pausa(0.005) }
    }
    print("pronto, esperando o toque…"); fflush(stdout)
    while TouchState.fingers == 0 { if Date() > deadline { return false }; pausa(0.002) }
    let touchedAt = Date()
    if delay > 0 { pausa(delay) }
    let before = (TouchState.fingers, TouchState.size, TouchState.pressure)
    let ms = Int(Date().timeIntervalSince(touchedAt) * 1000)
    fire()
    print(String(format: "vibrou %d ms depois do toque · dedos antes=%d depois=%d · tamanho=%.2f pressão=%.2f",
                 ms, before.0, TouchState.fingers, before.1, before.2))
    fflush(stdout)
    return true
}
