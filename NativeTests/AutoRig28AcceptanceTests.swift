import XCTest
@testable import Animuse

/// The controller host cannot catch accidentally moving installation back into
/// a menu command. Use a real transparent PNG and a fresh iOS model here.
final class AutoRig28AcceptanceTests: XCTestCase {
    @MainActor func testChatCanSplitTwoActorsBeforeAnyInspectorAction() async throws {
        let oldMulti = ActionApplier.multiRigHandler, oldSingle = ActionApplier.maskProvider
        defer { ActionApplier.multiRigHandler = oldMulti; ActionApplier.maskProvider = oldSingle }
        ActionApplier.multiRigHandler = nil
        ActionApplier.maskProvider = nil
        let vm = AppModel()
        try XCTSkipIf(vm.autoSyncCloud,"Use an isolated local test library with sync off")
        XCTAssertNotNil(ActionApplier.multiRigHandler)
        XCTAssertNotNil(ActionApplier.maskProvider)
        vm.plannerKind = .builtin
        var pixels: [UInt8] = []
        for y in 0..<96 {
            for x in 0..<128 {
                let on = (12..<84).contains(y) && ((12..<44).contains(x) || (76..<108).contains(x))
                pixels += on ? [30,100,240,255] : [0,0,0,0]
            }
        }
        let png = APNGEncoder.encode(frames:[.init(rgba:pixels,width:128,height:96,delayNum:1,delayDen:24)])
        let asset = Asset(name:"photo",pngBase64:png.base64EncodedString())
        let layer = Layer(name:"photo",kind:.image,order:1,assetID:asset.id,pivot:Vec2(64,48),
                          bounds:Rect(minX:0,minY:0,maxX:128,maxY:96))
        var base = Project(name:"Two actors")
        base.assets = [asset]; base.layers = [layer]
        vm.project = base
        await vm.sendChat("对 photo 单图自动绑骨")
        let preview = try XCTUnwrap(vm.pendingStudioReview)
        XCTAssertEqual(vm.project,base)
        let after = preview.proposed
        XCTAssertEqual(after.layers.count,3)
        XCTAssertEqual(after.layers.filter { !$0.boundBoneIDs.isEmpty }.count,2)
        XCTAssertTrue(preview.summary.joined().contains("2 个角色 · \(after.bones.count) 根骨骼"))
        XCTAssertEqual(after.layer(layer.id)?.visible,false)
        XCTAssertEqual(after.assets.first,asset)
        XCTAssertEqual(try ProjectFile.decode(JSONEncoder().encode(after)),after)
        vm.finishStudioReview(preview,apply:false)
        XCTAssertEqual(vm.project,base)
    }
}
