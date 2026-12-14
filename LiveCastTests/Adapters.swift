// Host-only boundaries; no ARKit, device, UIKit, Metal or permission claims.
import Foundation

@propertyWrapper struct Published<T> {
    var wrappedValue: T
}
protocol ObservableObject: AnyObject {}
struct UIImage {
    init?(data: Data) { if data.isEmpty { return nil } }
}
#if os(Linux)
extension URL {
    func startAccessingSecurityScopedResource() -> Bool { false }
    func stopAccessingSecurityScopedResource() {}
}
#endif
actor PerformancePainter {
    func frame(_ p: Project, at time: Double) -> Data? { Data([1]) }
}

@MainActor
final class PerformanceInputs {
    typealias FP = FacePerformance
    enum Failure: Error { case camera, pad }
    static var faceCapacity = 3
    static var controllerRoster: [AnyObject] = [NSObject(), NSObject()]
    static var padCount: Int { controllerRoster.count }
    static var openedPads: [ObjectIdentifier] = []
    private var pad: AnyObject?
    static var opened: [FP.Source] = []
    static var activeCount = 0
    static var refuseMic = false
    static var signal = FP.Signal()
    var controllerID: ObjectIdentifier? { pad.map(ObjectIdentifier.init) }
    private var faceCount = 1
    private var running = false
    func open(_ source: FP.Source, faces: Int = 1, padIndex: Int = 0) async throws {
        Self.opened.append(source)
        if source == .pad {
            guard Self.controllerRoster.indices.contains(padIndex) else { throw Failure.pad }
            pad = Self.controllerRoster[padIndex]
            Self.openedPads.append(ObjectIdentifier(Self.controllerRoster[padIndex]))
        }
        if source == .microphone && Self.refuseMic { throw Failure.camera }
        running = true
        Self.activeCount += 1
        faceCount = faces
    }
    func close() {
        guard running else { return }
        running = false; Self.activeCount -= 1
    }
    func next(touch: FP.Signal) throws -> FP.Signal? { Self.signal }
    func nextFaces() throws -> [FP.Signal?] { Array(repeating:Self.signal,count:faceCount) }
}
