import Foundation

/// An explicit local user command, not a provider-callable media capability.
/// The provider can explain the feature but cannot initiate face analysis or
/// synthesize a 'success' by returning a video_face preset in JSON.
struct StudioVideoFace {
    typealias FP = FacePerformance
    static let usage = "请先在对话里导入单人正面视频，再单独发送「视频面捕 序列名」。可加「｜头=骨名｜眼=切换层｜嘴=切换层｜拨杆=骨名」或「｜网格=居中正面头像层」。首帧须自然睁眼闭嘴。支持「｜镜像｜隐藏参考」。"
    static func claims(_ text:String) -> Bool {
        text.hasPrefix("视频面捕") || text.hasPrefix("视频转面捕") || text.hasPrefix("视频表情迁移")
    }
    enum Problem: LocalizedError {
        case syntax, ambiguous
        var errorDescription:String? {
            switch self {
            case .syntax: return StudioVideoFace.usage
            case .ambiguous: return "需要唯一的头骨或眼、口切换层。可明确指定绑定，或用「｜网格=头像层」为独立正面头像建绑定。"
            }
        }
    }
    let source:UUID
    let sourceName:String
    let route:FP.Route
    let portrait:UUID?
    let hide:Bool
    let name:String

    init(_ text:String, in p:Project, at time:Double, selected:UUID? = nil) throws {
        guard let prefix = ["视频面捕","视频转面捕","视频表情迁移"].first(where:text.hasPrefix),
              text.utf8.count <= 1024,
              text.rangeOfCharacter(from:.controlCharacters.union(.init(charactersIn:"；;/\\"))) == nil
        else { throw Problem.syntax }
        var tail = String(text.dropFirst(prefix.count))
        if tail.first?.isWhitespace == true || tail.hasPrefix("：") || tail.hasPrefix(":") {
            tail = String(tail.dropFirst())
        } else if !tail.isEmpty && !tail.hasPrefix("｜") && !tail.hasPrefix("|") { throw Problem.syntax }
        let parts = tail.replacingOccurrences(of:"｜",with:"|")
            .components(separatedBy:"|").map { $0.trimmingCharacters(in:.whitespacesAndNewlines) }
        guard !parts.isEmpty, parts.count <= 10, parts[0].count <= 96,
              parts.dropFirst().allSatisfy({ !$0.isEmpty && $0.count <= 96 }) else { throw Problem.syntax }
        // An attachment that was just imported can be addressed without
        // retyping its name. Never guess a source if nothing was selected.
        let selectedLayer = parts[0].isEmpty ? p.layer(selected) : StudioActions.exactLayer(parts[0],in:p)
        guard let video = selectedLayer, MotionTracking.isSequence(video) else { throw VideoFace.Issue.source }
        source = video.id
        sourceName = video.name
        var options = [String:String]()
        for field in parts.dropFirst() {
            let item = field.components(separatedBy:"=").map { $0.trimmingCharacters(in:.whitespacesAndNewlines) }
            let key = item[0]
            guard options[key] == nil else { throw Problem.syntax }
            if ["镜像","隐藏参考"].contains(key), item.count == 1 { options[key] = "true" }
            else if ["头","眼","嘴","拨杆","网格","名称","灵敏","平滑"].contains(key),
                    item.count == 2, !item[1].isEmpty { options[key] = item[1] }
            else { throw Problem.syntax }
        }
        let names = p.actionList.map(\.name) + p.actionInstanceList.map(\.name)
        var index = 1
        while names.contains("视频表演 \(index)") || p.bones.contains(where:{ $0.name.hasPrefix("视频表演 \(index) · ") }) { index += 1 }
        name = options["名称"] ?? "视频表演 \(index)"
        hide = options["隐藏参考"] != nil
        let manual = ["头","眼","嘴","拨杆"].contains { options[$0] != nil }
        var assignment = manual ? FP.Route(source:.face) : FP.Route.suggested(p,source:.face)
        if let key = options["网格"] {
            guard !manual, let l = StudioActions.exactLayer(key,in:p), l.id != video.id else { throw VideoFace.Issue.rig }
            portrait = l.id
            assignment = FP.Route(source:.face)
        } else {
            portrait = nil
            if let n = options["头"] {
                guard let bone = StudioActions.exactBone(n,in:p) else { throw Problem.ambiguous }
                assignment.head = bone.id
            }
            if let n = options["眼"] {
                guard let l = StudioActions.exactLayer(n,in:p), l.id != video.id, !MotionTracking.isSequence(l) else { throw Problem.ambiguous }
                assignment.mapEyes(l,project:p)
            }
            if let n = options["嘴"] {
                guard let l = StudioActions.exactLayer(n,in:p), l.id != video.id, !MotionTracking.isSequence(l) else { throw Problem.ambiguous }
                assignment.mapMouth(l,project:p)
            }
            if let n = options["拨杆"] {
                guard let b = StudioActions.exactBone(n,in:p) else { throw Problem.ambiguous }
                assignment.dial = b.id
            }
            guard assignment.hasControl, assignment.eyes != source, assignment.mouth != source,
                  [assignment.eyes,assignment.mouth].compactMap({p.layer($0)}).allSatisfy({!MotionTracking.isSequence($0)})
            else { throw Problem.ambiguous }
        }
        assignment.mirror = options["镜像"] != nil
        if let s = options["灵敏"] {
            guard let v = Double(s), (0.25...3).contains(v) else { throw Problem.syntax }
            assignment.gain = v
        }
        if let s = options["平滑"] {
            guard let v = Double(s), (0...0.3).contains(v) else { throw Problem.syntax }
            assignment.smoothing = v
        }
        route = assignment
        if portrait == nil { try FP.preflight(in:p,route:route,start:time,name:name) }
    }

    func prepare(_ original:Project, at time:Double, detector:@escaping VideoFace.Detector) async throws -> PreparedPlan {
        let process = Task.detached(priority:.userInitiated) {
            let recording = try VideoFace.recording(original,source:source,route:route,detector:detector)
            let draft: FP.Draft
            let detail:String
            if let portrait {
                draft = try VideoFace.portrait(in:original,target:portrait,recording:recording,start:time,name:name)
                detail = "居中头像模板「" + (original.layer(portrait)?.name ?? "") + "」· 8 针骨 · 5 智能拨杆 · 96 三角形"
            } else {
                draft = try FP.prepare(in:original,recording:recording,start:time,name:name)
                let controls = [original.bone(route.head)?.name,original.layer(route.eyes)?.name,
                                original.layer(route.mouth)?.name,original.bone(route.dial)?.name]
                detail = "绑定 " + controls.compactMap { $0 }.joined(separator:"、")
            }
            try Task.checkCancellation()
            var candidate = draft.project
            if hide {
                guard let index = candidate.layerIndex(source),
                      !candidate.linkedSceneList.contains(where:{ $0.layers.values.contains(source) })
                else { throw VideoFace.Issue.source }
                candidate.layers[index].visible = false
            }
            let summary = detail + " · \(recording.samples.count) 张 · \(draft.keyCount) 键 · 本地分析 · 新动作「\(name)」" +
                (hide ? " · 隐藏参考层" : " · 保留参考层显隐") + " · 重叠处新引用优先"
            try ProjectFile.validate(candidate)
            return PreparedPlan(localVideoFace:candidate,source:sourceName,at:draft.start,end:draft.start+draft.duration,summary:summary)
        }
        return try await withTaskCancellationHandler(operation:{ try await process.value },onCancel:{ process.cancel() })
    }
}

private extension PreparedPlan {
    init(localVideoFace candidate:Project, source:String, at:Double, end:Double, summary:String) {
        var a = ActionSpec()
        a.preset = "video_face"; a.target = source; a.duration = end-at
        var plan = PlanSpec(); plan.actions = [a]
        scene = plan
        effects = []
        editedProject = candidate
        report = ApplyReport(items:[AppliedAction(action:a,status:summary,endTime:end)],end:end)
    }
}
