import Foundation

@main struct RecipeChecks {
    static func main() throws {
        let old = Project(name:"Reel 01")
        let legacy = try JSONEncoder().encode(old)
        precondition(!String(decoding:legacy,as:UTF8.self).contains("renderCheckpointSeconds"))
        var scene = try ProjectFile.decode(legacy)
        scene.fps = 29
        scene.markers = [Marker(time:0,name:"Start"),Marker(time:1.5,name:"Cut")]
        scene.camera.x.setKey(time:1.5,value:8)
        scene.audio = AudioTrack(fileName:"unread.wav",displayName:"Master",duration:2)
        let before = scene
        try scene.setRenderCheckpoint(seconds:5)
        try scene.extendProduction(frames:29 * 3600)
        precondition(scene.duration == 3600 && scene.markers == before.markers &&
                     scene.audio == before.audio && scene.camera == before.camera)
        precondition(scene.renderCheckpointSummary.contains("720 段") && !scene.renderCheckpointSummary.contains("unread.wav"))
        let saved = try JSONEncoder().encode(scene)
        let result = try ProjectFile.decode(saved)
        precondition(result == scene)
        for invalid in [0,-1,601,Int.max] {
            do { try scene.setRenderCheckpoint(seconds:invalid); preconditionFailure("accepted bad seconds") } catch {}
            precondition(scene == result)
        }
        for invalid in [0,29*3600-1,29*3600,29*3600+1,Int.max] {
            do { try scene.extendProduction(frames:invalid); preconditionFailure("trimmed the shot") } catch {}
            precondition(scene == result)
        }
        var invalid = try JSONSerialization.jsonObject(with:saved) as! [String:Any]
        invalid["renderCheckpointSeconds"] = 601
        let test = try JSONSerialization.data(withJSONObject:invalid)
        do { _ = try ProjectFile.decode(test); preconditionFailure("invalid file preference accepted") } catch {}
        try scene.setRenderCheckpoint(seconds:nil)
        precondition(scene.renderCheckpointSeconds == nil)
        var locked = before
        locked.audioArrangement = AudioArrangement(clips:[.init(source:before.audio!)])
        let original = locked
        do { try locked.extendProduction(frames:29*300); preconditionFailure("modified duration-bound mix") } catch {}
        precondition(locked == original)
        print("PASS project-owned recipe: legacy, 29fps exact extension to 104400 frames, unchanged camera/markers/audio, file validation, 720 spans, atomic refusal")
    }
}
