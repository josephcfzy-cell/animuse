import Foundation

@main struct ReviewChecks {
    struct Failed: Error { let label: String }
    static var passed = 0
    static func check(_ ok: @autoclosure () throws -> Bool, _ label: String) throws {
        guard try ok() else { throw Failed(label: label) }
        passed += 1
    }
    static func reject<T>(_ label: String, _ operation: () throws -> T) throws {
        do { _ = try operation() }
        catch { passed += 1; return }
        throw Failed(label: label)
    }

    static func main() throws {
        let root = URL(fileURLWithPath: CommandLine.arguments[2], isDirectory: true)
        func url(_ name: String) -> URL { root.appendingPathComponent(name) }
        if CommandLine.arguments[1] == "create" {
            var p = Project(name: "潮汐 · 镜头 07")
            p.fps = 24; p.duration = 2; p.canvasWidth = 640; p.canvasHeight = 360
            p.markers = [Marker(time: 0.5, name: "镜头 07 入点")]
            p.layers = [Layer(name: "光源", kind: .vector, pivot: Vec2(0,0),
                              bounds: Rect(center: Vec2(0,0), size: Vec2(100,100)))]
            try ReviewDraftNote.add(to: &p, frame: 12, text: "保留这一条")
            try ReviewReceipt.source(p).write(to: url("cut1.animuse"))
            p.backgroundHex = "#0C948F"
            try ReviewReceipt.source(p).write(to: url("cut2.animuse"))
            for i in 1...12 {
                p.layers.append(Layer(name: "层 \(i)", kind: .vector, pivot: Vec2(0,0),
                                      bounds: Rect(center: Vec2(0,0), size: Vec2(10,10))))
            }
            p.layerComps = [LayerComp(id: UUID(), name: "嵌套", visibility:
                Dictionary(uniqueKeysWithValues: p.layers.enumerated().map { ($0.element.id, $0.offset.isMultiple(of:2)) }))]
            try ReviewReceipt.source(p).write(to:url("nested.animuse"))
            try p.setFrameRate(numerator: 24000, denominator: 1001)
            p.duration = p.frameClock.seconds(1001)
            try ReviewReceipt.source(p).write(to: url("rational.animuse"))

            return
        }
        if CommandLine.arguments[1] == "maps" {
            let raw = try Data(contentsOf: url("nested.animuse"))
            let shuffled = try Data(contentsOf: url("nested-reordered.animuse"))
            let sheet = try Data(contentsOf: url("nested.json"))
            let project = try ProjectFile.decode(raw)
            try check(try ProjectFile.decode(shuffled) == project, "nested semantic equality")
            try check(raw != shuffled, "different serialized order")
            try reject("reject same model but wrong original hash") {
                try ReviewReceipt.inspect(sheet,project:project,epoch:UUID(),edit:1,original:shuffled)
            }
            var different = 0
            for _ in 0..<16 {
                let reopened = try ProjectFile.decode(shuffled)
                let encoded = try ReviewReceipt.source(reopened)
                if encoded != raw { different += 1 }
                let draft = try ReviewReceipt.inspect(sheet,project:reopened,epoch:UUID(),edit:1,original:raw)
                try check(draft.added == 1, "original file verifies despite reordered map")
            }
            print("PASS UUID map: \(different)/16 re-encodings differed, 16/16 pair checks, wrong original rejected")
            return
        }
        let original = try Data(contentsOf: url("cut1.animuse"))
        let p = try ProjectFile.decode(original)
        let p2 = try ProjectFile.decode(Data(contentsOf: url("cut2.animuse")))
        let epoch = UUID()
        let sheet = try Data(contentsOf: url("review1.json"))
        func draft(_ name: String, _ project: Project, _ source: String) throws -> ReviewReceipt.Draft {
            try ReviewReceipt.load([url(source), url(name)], project: project, epoch: epoch, edit: 4)
        }
        let preview = try draft("review1.json", p, "cut1.animuse")
        try check(preview.status == "已退修" && preview.notes.count == 2 && preview.added == 1, "changes")
        try check(preview.notes[0].resolved && !preview.notes[1].resolved, "resolved filter")
        try check(try ReviewReceipt.inspect(sheet, project:p, epoch:epoch, edit:4).added == 1, "single JSON")
        try check(p.markersList.count == 2, "no writes before confirm")
        try reject("edit stale") { try preview.confirmed(current:p, epoch:epoch, edit:5) }
        try reject("doc stale") { try preview.confirmed(current:p, epoch:UUID(), edit:4) }
        try reject("project stale") { try preview.confirmed(current:p2, epoch:epoch, edit:4) }
        let q = try preview.confirmed(current:p, epoch:epoch, edit:4)
        try check(q.markersList.count == 3 && q.markersList.allSatisfy { $0.time == 0.5 }, "same-frame retention")
        try check(Array(q.markersList.prefix(2)) == p.markersList, "existing markers retained")
        try check(q.markersList.last?.name == "[审片] 右脚着地时滑动", "Unicode comment verbatim")
        var history = History()
        history.record(current:p, time:0.5, label:"导入审片意见", coalesce:0)
        try check(history.undo(current:q, time:0.5)?.0 == p, "undo")
        try check(history.redo(current:p, time:0.5)?.0 == q, "redo")
        let library = DocumentLibrary(directory: url("library"))
        let handle = DocumentLibrary.draft(name:q.name)
        try library.save(q, to:handle)
        try check(try library.open(id:handle.id).0 == q, "save and reopen")
        let approved = try draft("review2.json", p2, "cut2.animuse")
        try check(approved.status == "已通过" && approved.added == 0, "approval does not mutate")
        let restored = try draft("review3.json", p, "restored.animuse")
        try check(restored.revision == 3 && restored.notes.isEmpty, "restore without votes")
        try reject("different source") { try draft("review1.json", p, "cut2.animuse") }
        try reject("current changed") { try draft("review1.json", q, "cut1.animuse") }
        try reject("duplicate input") { try ReviewReceipt.load([url("review1.json"),url("review1.json")], project:p, epoch:epoch, edit:4) }
        try FileManager.default.createSymbolicLink(at:url("link.json"), withDestinationURL:url("review1.json"))
        try reject("symbolic link") { try ReviewReceipt.load([url("link.json")], project:p, epoch:epoch, edit:4) }
        try reject("oversized sheet") { try ReviewReceipt.inspect(Data(count:1_048_577),project:p,epoch:epoch,edit:4) }
        typealias Row = [String:Any]
        func tamper(_ label: String, _ edit: (inout Row, inout [Row]) -> Void) throws {
            var obj = try JSONSerialization.jsonObject(with:sheet) as! Row
            var events = obj["events"] as! [Row]
            edit(&obj, &events)
            obj["events"] = events
            let changed = try JSONSerialization.data(withJSONObject:obj)
            try reject(label) { try ReviewReceipt.inspect(changed, project:p,epoch:epoch,edit:4,original:original) }
        }
        try tamper("mismatched sha") { o,_ in o["sha256"] = String(repeating:"0",count:64) }
        try tamper("outside frame") { _,e in e[0]["frame"] = 48 }
        try tamper("duplicated seq") { _,e in e[1]["seq"] = 1 }
        try tamper("forged resolution") { _,e in e[1]["actor"] = "other" }
        try tamper("forged status") { o,_ in o["status"] = "approve" }
        try tamper("self-decision") { o,e in e[3]["actor"] = o["actor"] }
        try tamper("fake action") { _,e in e[0]["kind"] = "send" }
        try tamper("mixed direction") { _,e in e[0]["message"] = "abc\u{202E}xyz" }
        var edits = p
        try reject("negative frame") { try ReviewDraftNote.add(to:&edits, frame:-1, text:"no") }
        try reject("end frame") { try ReviewDraftNote.add(to:&edits, frame:48, text:"no") }
        try reject("oversized text") { try ReviewDraftNote.add(to:&edits, frame:0, text:String(repeating:"改", count:171)) }
        try reject("controls") { try ReviewDraftNote.add(to:&edits, frame:0, text:"x\ny") }
        try reject("duplicate") { try ReviewDraftNote.add(to:&edits, frame:12, text:" 保留这一条 ") }
        try check(edits == p, "invalid requests do not mutate")
        try ReviewDraftNote.add(to:&edits, frame:47, text:"末帧")
        try check(edits.markersList.last?.time == Double(47)/24, "last frame")
        try ReviewReceipt.source(q).write(to:url("annotated.animuse"))
        let preciseBytes = try Data(contentsOf: url("rational.animuse"))
        let precise = try ProjectFile.decode(preciseBytes)
        let preciseReport = try Data(contentsOf: url("rational.json"))
        let preciseReview = try ReviewReceipt.inspect(preciseReport, project:precise, epoch:epoch,
            edit:4, original:preciseBytes)
        let edited = try preciseReview.confirmed(current:precise, epoch:epoch, edit:4)
        try check(preciseReview.added == 1 && edited.markersList.last?.time == precise.frameClock.seconds(1000),
                  "review frame maps to exact rational clock after reopen")
        var downcast = try JSONSerialization.jsonObject(with:preciseReport) as! [String:Any]
        downcast["format"] = "animuse.review.v1"
        downcast["rateNumerator"] = nil; downcast["rateDenominator"] = nil
        try reject("mixed-clock receipt") {
            try ReviewReceipt.inspect(JSONSerialization.data(withJSONObject:downcast), project:precise,
                                      epoch:epoch, edit:4, original:preciseBytes)
        }
        print("PASS rational review frame 1000 imports at 1000*1001/24000 seconds.")

        print("PASS Swift: \(passed) checks, app project → real service → guarded import → undo / redo → save / reopen")
    }
}
