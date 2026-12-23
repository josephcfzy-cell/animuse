import Foundation

/// The focused harness extracts the real touch dispatcher, point editing,
/// snap gates and view transform. Only unrelated tools/Apple UI are replaced.
final class AppModel {
    var project = Project()
    var selection = Selection.none
    var tool = Tool.points, pointMode = PointMode.move
    var canvasSnap = CanvasSnap.Preset.grid32
    var activeCanvasSnap = CanvasSnap.Preset.off
    var pointSnapDrag: CanvasSnap.PointDrag?
    var pointSnapAxis = CanvasSnap.Axis.xy
    var pointGrabOffset = Vec2.zero, selectedPoint: PointRef?
    var revision = 0, documentEpoch = UUID(), currentTime = 1.0
    var inputActive = false, isPlaying = false, useVectorBrush = false
    var selectedLayer: Layer? { project.layer(selection.layerID) }
    var pose: Pose { Pose(project:project,time:currentTime) }
    var viewCenter: Vec2?, viewZoom = 1.2, viewRotation = 0.34
    var selectedCelTrack: UUID?, forceAtStart = 1.0
    var correctPointPoseLayer: UUID?
    var drawingGuide = DrawingGuide.freehand, activeDrawingGuide = DrawingGuide.freehand
    var strokePoints = [Vec2](), strokeForces = [Double]()
    var history = History()
    var errors = [String]()
    func showToast(_ s:String,error:Bool) { if error { errors.append(s) } }
    func pause() { isPlaying = false }
    func mutate(label:String = "editing",coalesce:Double = 0.6,_ edit:(inout Project)->Void) {
        history.record(current:project,time:currentTime,label:label,coalesce:coalesce)
        edit(&project); revision += 1
    }
    func paintWeights(at:Vec2) { fatalError() }
    func scatterAt(_ v:Vec2) { fatalError() }
    func dragBegan(at:Vec2,size:CGSize) { fatalError() }
    func dragChanged(at:Vec2) { fatalError() }
    func dragEnded() { fatalError() }
    func finishStroke() { fatalError() }
    func startVectorStroke() { fatalError() }
    func reduceVectorStrokeIfNeeded() { fatalError() }
}
