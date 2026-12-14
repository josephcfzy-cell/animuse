import Foundation

@main enum DeskChecks {
    @MainActor static func main() throws {
        var count = 0
        func verify(_ flag: Bool, _ label: String) {
            guard flag else { fatalError("FAIL: " + label) }; count += 1
        }
        func refuse(_ body: () throws -> Void) {
            do { try body(); fatalError("FAIL: action should be rejected") }
            catch { count += 1 }
        }
        let domain = "Animuse.EditorDeskTests." + UUID().uuidString
        let defaults = UserDefaults(suiteName:domain)!
        defer { defaults.removePersistentDomain(forName:domain) }
        let store = EditorDesk.Store(defaults)
        var book = try store.load()
        try book.validate()
        var layout = book.current.active.layout
        var candidate = book.current.active
        var valid = 0
        for key in EditorDesk.Chord.keys {
            for bits in 0..<8 {
                let chord = EditorDesk.Chord(key,shift:bits & 1 != 0,option:bits & 2 != 0,control:bits & 4 != 0)
                if chord.valid {
                    valid += 1
                    verify(EditorDesk.Chord(wire:chord.wire) == chord,"wire roundtrip " + chord.wire)
                } else {
                    verify(EditorDesk.Chord(wire:chord.wire) == nil,"reserved wire failed")
                    refuse { try candidate.set(.undo,to:chord) }
                }
            }
        }
        for name in ["cmd+a","cmd+space","cmd+shift+4","cmd+shift+shift+s","cmd+opt+ctrl+k","cmd+q","cmd+键","cmd+","cmd+shift+R","x","cmd+\n"] {
            verify(EditorDesk.Chord(wire:name) == nil, "reject " + name)
        }
        for command in EditorDesk.Command.allCases {
            var c = EditorDesk.Profile()
            let key = EditorDesk.Chord("r",shift:true)
            try c.set(command,to:key)
            verify(c.resolve(key,typing:false,blocked:false) == command,"dispatch " + command.title)
            verify(c.resolve(key,typing:true,blocked:false) == nil && c.resolve(key,typing:false,blocked:true) == nil,"guarded")
            let other: EditorDesk.Command = command == .undo ? .play : .undo
            let before = c
            refuse { try c.set(other,to:key) }
            verify(c == before,"collision must be atomic")
            try c.set(other,to:key,swap:true)
            verify(c.owner(of:key) == other && c.shortcuts[command.rawValue] == before.shortcuts[other.rawValue],"exchange both keys")
            try c.set(other,to:nil)
            verify(c.owner(of:key) == nil,"unbind")
            try c.validate()
        }
        for dock in EditorDesk.Dock.allCases {
            for panel in EditorDesk.panels {
                layout.dock = dock; layout.panel = panel
                try layout.validate()
                for width in [280.0,375,558,560,820,1024,1366] {
                    for height in [120.0,300,700,920] {
                        let got = layout.resolved(width:width,height:height)
                        let narrow = width < 560 || height < 180 || panel == .timeline
                        let expected: EditorDesk.Dock = narrow ? .bottom : (dock == .auto ? (width > height * 1.18 ? .right : .bottom) : dock)
                        verify(got == expected,"dock fallback")
                        verify(layout.dock == dock && layout.width == 350 && layout.height == 300,"preferred sizes retained")
                    }
                }
            }
        }
        for preset in EditorDesk.factory {
            try preset.profile.validate()
            var test = EditorDesk.Snapshot()
            try test.recall(preset.name)
            verify(test.active == preset.profile,"factory recall")
            refuse { try test.remove(preset.name) }
            refuse { try test.save(preset.name) }
        }
        var manifest = EditorDesk.Snapshot()
        try manifest.save("Café")
        refuse { try manifest.save("CAFE\u{0301}") }
        refuse { try manifest.save("ＣＡＦÉ") }
        for invalid in [""," "," 选项","/root","x\ny","a;b","x:123","../name",String(repeating:"字",count:33)] {
            refuse { try manifest.save(invalid) }
        }
        for n in 1...15 {
            manifest.active.layout.width = 316 + n
            try manifest.save("场景_\(n)")
        }
        try manifest.validate()
        refuse { try manifest.save("第十七套") }
        try manifest.recall("场景_2")
        verify(manifest.active.layout.width == 318,"recall clone")
        manifest.active.layout.height = 460
        try manifest.save("场景_2",update:true)
        for n in 1...15 {
            try manifest.recall("场景_\(n)")
            verify(manifest.active.layout.width == 316 + n && manifest.active.layout.height == (n == 2 ? 460 : 300),"independent named dimensions")
        }
        let changed = try EditorDesk.prepare(.draft(manifest),in:book,live:layout)
        refuse { _ = try store.commit(changed,live:.init()) }
        book = try store.commit(changed,live:layout)
        let reloaded = try EditorDesk.Store(UserDefaults(suiteName:domain)!).load()
        verify(book == reloaded && book.current == manifest,"persisted active and all profiles")
        refuse { _ = try store.commit(changed,live:layout) }
        let back = try EditorDesk.prepare(.undo,in:book,live:book.current.active.layout)
        let reverted = try store.commit(back,live:book.current.active.layout)
        verify(reverted.current.active.layout == layout && reverted.current.presets.isEmpty,"undo current live")
        let forward = try EditorDesk.prepare(.redo,in:reverted,live:layout)
        let redone = try store.commit(forward,live:layout)
        verify(redone.current == manifest && redone.generation > book.generation,"redo settings")
        for change: EditorDesk.Change in [
            .order([.bones,.layers,.bones,.timeline,.ai,.props],true),.order(EditorDesk.tools,true),
            .layout(.bottom,.layers,.layers,350,240),.layout(.left,.layers,.draw,600,240),
            .layout(.right,.layers,.pan,570,2),.flag("selector",true)] {
            refuse { _ = try EditorDesk.prepare(change,in:redone,live:layout) }
        }
        for kind in 0...5 {
            var corrupt = redone
            switch kind {
            case 0: corrupt.version = 999
            case 1: corrupt.current.active.shortcuts["fake"] = .init("p")
            case 2: corrupt.current.active.shortcuts["undo"] = .init("p")
            case 3: corrupt.current.active.layout.tabs.removeLast()
            case 4: corrupt.generation = Int.max
            default: corrupt.current.presets[0].profile.layout.width = Int.min
            }
            let data = try JSONEncoder().encode(corrupt)
            defaults.set(data,forKey:EditorDesk.Store.key)
            refuse { _ = try store.load() }
            refuse { _ = try store.commit(changed,live:layout) }
            verify(defaults.data(forKey:EditorDesk.Store.key) == data,"bad profile never overwritten")
        }
        print("PASS \(count) EditorDesk checks · \(EditorDesk.Command.allCases.count) commands · \(valid) accepted chord combinations · 4 built-ins and 16 saved layouts · isolated defaults")
    }
}
