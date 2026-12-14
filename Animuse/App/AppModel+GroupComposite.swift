import Foundation

extension AppModel {
    func setGroupComposite(id:UUID, isolated:Bool, blend:BlendMode, opacity:Double? = nil) {
        var next = project
        do {
            try GroupCompositeEdit.apply(target:id, isolate:isolated, blend:blend,
                                         opacity:opacity, at:currentTime, in:&next)
            guard next != project else { return }
            pause()
            mutate(label:opacity == nil ? "组混合" : "组不透明度",coalesce:opacity == nil ? 0 : 0.25) { $0 = next }
        } catch { showToast(error.localizedDescription,error:true) }
    }

    func createComposite(name:String, members:[UUID]) throws {
        var next = project
        let group = try GroupCompositeEdit.create(name:name,members:members,in:&next)
        pause()
        mutate(label:"创建隔离组",coalesce:0) { $0 = next }
        selectLayer(group)
    }
}
