import Foundation

extension AppModel {
    /// Changes between windows synchronize the book, not another window's
    /// transient selection, panel, tool, or in-progress resize gesture.
    static let deskDidChange = Notification.Name("Animuse.EditorDesk.changed")

    var currentDeskLayout: EditorDesk.Layout {
        var live = deskLayout
        live.panel = EditorDesk.Command(rawValue:panel.rawValue) ?? .ai
        live.tool = EditorDesk.Command(rawValue:tool.rawValue) ?? .rotate
        live.bones = showBones; live.onion = onionSkin
        live.height = max(168,min(600,Int(exactly:panelHeight.rounded()) ?? live.height))
        return live
    }

    func loadDesk(restoreLayout: Bool) {
        do {
            let value = try deskStore.load()
            if deskBook != value { deskBook = value }
            if restoreLayout && value.generation > 0 { installDeskLayout(value.current.active.layout) }
        } catch { showToast(error.localizedDescription,error:true) }
    }

    private func installDeskLayout(_ layout: EditorDesk.Layout) {
        deskLayout = layout
        panelHeight = Double(layout.height)
        if let next = Panel(rawValue:layout.panel.rawValue) { panel = next }
        if let next = Tool(rawValue:layout.tool.rawValue), next != tool {
            tool = next
            if next == .points { pointMode = .move }
        }
        showBones = layout.bones; onionSkin = layout.onion
    }

    func commitDesk(_ proposal: EditorDesk.Proposal) throws {
        guard !inputActive, !isRecording, !baking else { throw EditorDesk.Problem.stale }
        let value = try deskStore.commit(proposal,live:currentDeskLayout)
        deskBook = value
        installDeskLayout(value.current.active.layout)
        NotificationCenter.default.post(name:Self.deskDidChange,object:nil)
    }

    /// Use the current mapping again at activation time; a stale button or
    /// stale window must not replay the previous command after a rebind.
    func runDeskChord(_ chord: EditorDesk.Chord, expecting expected: EditorDesk.Command,
                      typing: Bool = false) {
        let blocked = !showAdvanced || deskOpen || pendingStudioHandoff != nil || pendingStudioReview != nil
            || chatBusy || isPlanning || inputActive || baking || isRecording
        guard let command = deskBook.current.active.resolve(chord,typing:typing,blocked:blocked),
              command == expected else { return }
        dispatchDesk(command)
    }

    func dispatchDesk(_ command: EditorDesk.Command) {
        switch command {
        case .undo: undo()
        case .redo: redo()
        case .copy: copySelected(includeBones:true)
        case .copyArt:
            guard selection.layerID != nil else { showToast("请先选择图层",error:true); return }
            copySelected(includeBones:false)
        case .paste: paste()
        case .duplicate: duplicateSelected()
        case .flip: flipSelected()
        case .save: _ = saveCurrentDocument()
        case .fit: fitView()
        case .play: togglePlay()
        case .first: pause(); scrub(to:0)
        case .back,.forward: pause(); stepFrames(command == .forward ? 1 : -1)
        case .prevKey,.nextKey,.prevColor,.nextColor:
            let colored = command == .prevColor || command == .nextColor
            let forward = command == .nextColor || command == .nextKey
            let rows = TimelineEditing.channels(in:project)
            if colored { jumpDeskColor(rows:rows,forward:forward) }
            else { jumpTimeline(rows:rows,forward:forward) }
        case .mark: pause(); addMarkerAtPlayhead()
        case .onion: onionSkin.toggle()
        case .skeleton: showBones.toggle()
        case .hidePanel: deskLayout.showPanel.toggle()
        case .hideTools: deskLayout.showTools.toggle()
        case .settings: loadDesk(restoreLayout:false); deskOpen = true
        case .rotate,.ik,.move,.draw,.points,.weight,.scatter,.pan:
            guard let next = Tool(rawValue:command.rawValue) else { return }
            tool = next
            deskStore.defaults.set(next.rawValue,forKey:"tool")
            if next == .points { pointMode = .move }
        case .ai,.layers,.bones,.props,.timeline,.export:
            guard let next = Panel(rawValue:command.rawValue) else { return }
            panel = next; deskLayout.showPanel = true
        }
    }

    /// Color navigation respects exact subframe key times. Timeline menu
    /// actions pass visible rows; global shortcuts span the entire project.
    func jumpDeskColor(rows: [TimelineChannel], forward: Bool) {
        let color = deskLayout.colorJump
        pause()
        var target: Double?
        for row in rows {
            guard let track = row.track(in:project) else { continue }
            for key in track.keys {
                guard let label = key.editorialLabel,
                      color == .any || label.rawValue == color.rawValue,
                      key.time >= 0, key.time <= project.duration else { continue }
                if forward && key.time > currentTime + TimelineEditing.epsilon {
                    target = min(target ?? key.time,key.time)
                } else if !forward && key.time < currentTime - TimelineEditing.epsilon {
                    target = max(target ?? key.time,key.time)
                }
            }
        }
        guard let target else { showToast("该方向没有匹配的色标键"); return }
        scrub(to:target)
        selectedKeys = []
    }
}
