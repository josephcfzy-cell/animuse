import Foundation

extension AppModel {
    func setActionCycle(_ edit:ActionCycleEdit.Edit)throws {
        var draft=project
        try ActionCycleEdit.apply(edit,in:&draft)
        if draft != project { pause();mutate(label:"动作循环时钟",coalesce:0) {$0=draft} }
    }

    func setTraceTint(_ edit:TraceTintEdit.Edit)throws {
        var draft=project
        try TraceTintEdit.apply(edit,in:&draft)
        if draft != project { pause();mutate(label:"洋葱皮颜色",coalesce:0) {$0=draft} }
    }
}
