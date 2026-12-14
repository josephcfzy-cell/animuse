import Foundation

extension MohoReader {
    func readProduction(_ source: Obj, into layer: inout Layer) {
        if (source["label_col"] as? Int ?? 0) != 0 {
            notes.insert("未核实源工程的图层色板编号，不会猜测标签颜色。")
        }
        let note = LayerProduction.cleanedNote(source["layer_user_comments"] as? String ?? "")
        let raw = source["layer_user_tags"] as? String ?? ""
        let tags = raw.utf8.count <= 8192 ? LayerProduction.cleanedTags(raw.split(separator: ",").map(String.init)) : nil
        if note == nil || tags == nil { notes.insert("部分图层注释或标签过长、格式无效，已跳过。") }
        let info = LayerProduction(tags: tags ?? [], note: note ?? "", color: nil)
        if info.valid {
            layer.production = info
            notes.insert("已保留制作注释或标签；另存为 .moho 默认不携带这些内容。")
        }
    }

    /// Guides may occur after followers. Collect only native UUIDs, never
    /// layer_ref_path, and keep unpainted rails as transparent editable art.
    func collectGuides(_ list: [Obj], depth: Int) throws {
        guard depth < 32, list.count <= 1024 else { throw Problem.limit }
        for l in list {
            if let raw = l["follow_layer_uuid"] as? String, let id = UUID(uuidString: raw),
               let curve = l["follow_curve"] as? Int, curve >= 0 {
                pathRequests[id, default: []].insert(curve)
            }
            if let children = l["layers"] as? [Obj], !children.isEmpty { try collectGuides(children, depth: depth+1) }
        }
    }

    func restorePathLinks() throws {
        guard pendingPaths.count <= 256 else { throw Problem.limit }
        for i in project.layers.indices {
            guard let (guide, curve, obj) = pendingPaths[project.layers[i].id] else { continue }
            guard let shape = guideShapes[guide]?[curve] else {
                notes.insert("路径引用未找到可转换的导线轮廓，未关联。"); continue
            }
            let transforms = obj["transforms"] as? Obj
            let source = try Series(transforms?["following"], limit: 100)
            var times: Set<Int> = [first]
            source.addFrames(&times, first, last)
            keysLeft -= times.count
            guard times.count <= 8192, keysLeft >= 0 else { throw Problem.limit }
            let progress = Track(defaultValue:source.at(first),keys:times.sorted().map {
                Keyframe(time: seconds($0), value:source.at($0), easing:.linear)
            })
            let bend = obj["follow_bending"] as? Bool ?? false
            let rotate = (obj["rotate_to_follow"] as? Bool ?? false) || bend
            // Moho follows the layer's upward axis. Animuse follows local +X.
            project.layers[i].pathFollow = PathFollow(guide:guide, shape:shape, progress:progress,
                                  orientation:rotate, offset:rotate ? 90 : 0, normal:0, bend:bend)
            notes.insert("已将跟随路径转为可编辑弧长约束。曲线、弯曲和切线方向按本地坐标求解，请复核。")
        }
        // All edges must be present before checking indirect cycles.
        try project.validatePathFollows()
    }
}

extension MohoWriter {
    /// Assign native curve numbers only after the whole scene has been built.
    /// A shape index is not a curve number when previous shapes contain holes.
    func writePathLinks(_ list: inout [Obj]) throws {
        for i in list.indices {
            if var children = list[i]["layers"] as? [Obj] {
                try writePathLinks(&children)
                list[i]["layers"] = children
            }
            guard let raw = list[i]["uuid"] as? String, let id = UUID(uuidString:raw),
                  let f = p.layer(id)?.pathFollow else { continue }
            guard let curve = guideCurves[f.guide]?[f.shape],
                  var transforms = list[i]["transforms"] as? Obj else {
                notes.insert("缺少可交换的单轮廓导线，部分路径跟随未写入。"); continue
            }
            let progress = try animated("Val",[f.progress]) { f.progress.value(at:$0) }
            transforms["following"] = progress
            if f.orientation && abs(f.offset - 90) > 1e-8 {
                let correction = (90 - f.offset) * Angle.deg2rad
                guard var angle = transforms["rotation_z"] as? Obj,
                      let values = angle["val"] as? [Double] else { throw Problem.malformed }
                angle["val"] = values.map { $0 + correction }
                transforms["rotation_z"] = angle
                notes.insert("跟随路径的局部前向偏角已并入图层旋转；请复核关联的动作。")
            }
            if abs(f.normal) > 1e-8 { notes.insert("沿路径的侧向偏移无法可靠互换，已省略。") }
            list[i]["transforms"] = transforms
            list[i]["follow_layer_uuid"] = f.guide.uuidString.lowercased()
            list[i]["follow_curve"] = curve
            list[i]["rotate_to_follow"] = f.orientation
            list[i]["follow_bending"] = f.bend
        }
    }
}
