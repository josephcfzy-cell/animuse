import Foundation

extension AppModel {
    func setCurver(layerID: UUID, index: Int, start: Vec2, end: Vec2,
                   controls: [Vec2], widths: [Double], compress: Bool, time: Double,
                   easing: Easing = .easeInOut, hold: Bool = false,
                   bones: [UUID?] = [], radius: Double = 0,
                   restPath: [Vec2]? = nil, straightRest: Bool = false) throws {
        var draft = project
        try draft.setCurver(layerID: layerID, index: index, start: start, end: end,
                            controls: controls, widths: widths, compress: compress, time: time,
                            easing: easing, hold: hold, bones: bones, radius: radius,
                            restPath: restPath, straightRest: straightRest)
        guard draft != project else { return }
        pause()
        mutate(label: "写入曲线变形", coalesce: 0) { $0 = draft }
    }

    func editCurverDial(layerID:UUID,index:Int,driver:UUID,angle:Double,offsets:[Vec2]? = nil,
                        factors:[Double]? = nil,easing:Easing = .linear) throws {
        var draft = project
        try draft.editCurverDial(layerID:layerID,index:index,driver:driver,angle:angle,
                                 offsets:offsets,factors:factors,easing:easing,time:currentTime)
        guard draft != project else { return }
        pause()
        mutate(label:offsets == nil ? "删除曲线拨杆角度" : "写入曲线拨杆",coalesce:0) { $0 = draft }
    }

    func editCurverAxis(layerID:UUID,index:Int,time:Double,points:[Vec2]? = nil,tensions:[Double]? = nil,
                        easing:Easing = .linear,hold:Bool = false) throws {
        var draft = project
        try draft.editCurverAxis(layerID:layerID,index:index,time:time,points:points,tensions:tensions,easing:easing,hold:hold)
        guard draft != project else { return }
        pause()
        mutate(label:points == nil ? "删除曲线原轴帧" : "写入曲线原轴帧",coalesce:0) { $0 = draft }
    }

    func shareCurver(layerID:UUID,index:Int,with target:UUID) throws {
        var draft = project
        try draft.shareCurver(layerID:layerID,index:index,with:target,time:currentTime)
        pause()
        mutate(label:"共享曲线变形",coalesce:0) { $0 = draft }
    }

    func releaseCurver(layerID:UUID,index:Int,eraseGroup:Bool = false) throws {
        var draft = project
        try draft.releaseCurver(layerID:layerID,index:index,eraseGroup:eraseGroup,time:currentTime)
        pause()
        mutate(label:eraseGroup ? "移除整组曲线" : "解除曲线共享",coalesce:0) { $0 = draft }
    }

    func removeCurver(layerID: UUID, index: Int, time: Double? = nil) throws {
        var draft = project
        try draft.removeCurver(layerID: layerID, index: index, time: time)
        pause()
        mutate(label: time == nil ? "移除曲线变形" : "删除变形帧", coalesce: 0) { $0 = draft }
    }
}

extension AppModel {
    func installWarpCage(layerID:UUID, mesh:WarpCage, at time:Double) throws {
        var draft = project
        try draft.installWarpCage(layerID:layerID,mesh:mesh,at:time)
        guard draft != project else { return }
        pause()
        mutate(label:"编辑变形网格",coalesce:0) { $0 = draft }
    }
    func removeWarpCage(layerID:UUID, time:Double? = nil) throws {
        var draft = project
        try draft.removeWarpCage(layerID:layerID,time:time)
        pause()
        mutate(label:time == nil ? "移除变形网格" : "删除网格帧",coalesce:0) { $0 = draft }
    }
}
