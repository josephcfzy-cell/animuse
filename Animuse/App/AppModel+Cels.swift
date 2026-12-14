import Foundation

extension AppModel {
    var selectedCelTrack: UUID? { CelExposure.parent(for: selection.layerID, in: project) }

    @discardableResult func runCelEdit(_ label: String, _ edit: (inout Project) throws -> UUID?) -> Bool {
        pause()
        var draft = project
        do {
            let root = try edit(&draft)
            if draft != project { mutate(label: label, coalesce: 0) { $0 = draft } }
            if let root { selectLayer(root) }
            return true
        } catch {
            showToast(error.localizedDescription, error: true)
            return false
        }
    }

    func createCelTrack(_ name: String) {
        if runCelEdit("新建画格轨", { candidate in try CelExposure.create(name: name, in: &candidate) }) {
            tool = .draw
        }
    }

    func exposeCel(root: UUID, mode: CelExposure.Mode) {
        let t = currentTime
        if runCelEdit("新增画格曝光", { candidate in
            try CelExposure.stamp(rootID: root, at: t, mode: mode, in: &candidate)
            return root
        }), let snapped = try? CelExposure.frameTime(t, in: project) {
            scrub(to: snapped)
        }
    }

    func removeCelExposure(root: UUID, at time: Double) {
        _ = runCelEdit("移除画格曝光", { candidate in
            try CelExposure.eraseKey(rootID: root, at: time, in: &candidate)
            return root
        })
    }

    func shiftCelExposure(root: UUID, from: Double, by offset: Int) {
        let to = from + Double(offset) / max(1,project.frameRate)
        if runCelEdit("移动画格曝光", { candidate in
            try CelExposure.moveKey(rootID: root, from: from, to: to, in: &candidate)
            return root
        }), let snapped = try? CelExposure.frameTime(to, in: project) {
            scrub(to: snapped)
        }
    }

    func drawInCel(_ shape: VectorShape, root: UUID) {
        let t = currentTime
        if runCelEdit("绘制画格", { candidate in
            try CelExposure.append(shape, rootID: root, at: t, in: &candidate)
            return root
        }), let snapped = try? CelExposure.frameTime(t, in: project) {
            scrub(to: snapped)
        }
    }
}

extension AppModel {
    @discardableResult
    func editCelSheet(roots: [UUID], startFrame: Int, count: Int, mode: CelExposure.SheetMode) -> Bool {
        runSheetMutation("曝光表：" + mode.title, roots: roots, frame: startFrame) { p in
            try CelExposure.editSheet(rootIDs: roots, startFrame: startFrame, count: count, mode: mode, in: &p)
        }
    }

    @discardableResult
    func placeCelDrawing(root: UUID, drawing: UUID, startFrame: Int, count: Int) -> Bool {
        runSheetMutation("曝光表：使用画稿", roots: [root], frame: startFrame) { p in
            try CelExposure.exposeDrawing(rootID: root, drawingID: drawing, startFrame: startFrame, count: count, in: &p)
        }
    }

    @discardableResult
    func pasteCelSheet(_ copy: CelExposure.SheetCopy, startFrame: Int) -> Bool {
        runSheetMutation("曝光表：粘贴画格", roots: copy.rootIDs, frame: startFrame) { p in
            try CelExposure.pasteSheet(copy, startFrame: startFrame, in: &p)
        }
    }

    private func runSheetMutation(_ label: String, roots: [UUID], frame: Int,
                                  mutate: (inout Project) throws -> Void) -> Bool {
        let selected = selectedCelTrack
        let success = runCelEdit(label) { draft in
            try mutate(&draft)
            if let selected, roots.contains(selected) { return selected }
            return roots.first
        }
        if success { scrub(to: Double(frame) / max(1,project.frameRate)) }
        return success
    }
}
