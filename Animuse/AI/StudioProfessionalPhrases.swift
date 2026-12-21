import Foundation

extension StudioPhrases {
    static func professionalCommand(_ t: String, name: String, time: String) -> ActionSpec? {
        var a = ActionSpec()
        let n = #"([+-]?[0-9]{1,7}(?:\.[0-9]{1,7})?)"#
        let pair = n + #"\s*[,，]\s*"# + n
        let line = #"辅助线\s*"# + name + #"\s+(直线|15度|45度|网格16|网格32|网格45|straight|angle15|angle45|grid16|grid32|gridAngle45)\s+"#
        if let m = match(line + pair + #"\s*(?:到|至)\s*"# + pair + #"\s+(#[0-9A-Fa-f]{6})\s+(?:宽度?)?"# + n, t) {
            let shapes = ["直线":"straight", "15度":"angle15", "45度":"angle45", "网格16":"grid16", "网格32":"grid32", "网格45":"gridAngle45"]
            a.preset = "guide_line"; a.text = m[1]; a.shape = shapes[m[2]] ?? m[2]
            a.from = Double(m[3]) ?? .nan; a.to = Double(m[4]) ?? .nan; a.moveX = Double(m[5]) ?? .nan
            a.moveY = Double(m[6]) ?? .nan; a.color = m[7]; a.value = Double(m[8]) ?? .nan; return a
        }
        let lens = #"(?:3D|三维)\s*(?:镜头|相机)"#
        if let m = match(#"(打开|开启|关闭|重置)\s*"# + lens, t) {
            a.preset = "camera3d"; a.shape = m[1] == "重置" ? "reset" : m[1] == "关闭" ? "off" : "on"; return a
        }
        let channel = #"\s*(偏航|俯仰|滚转|水平环绕|垂直环绕|轴向位移|推轨|视场角|水平视角|yaw|pitch|roll|orbitYaw|orbitPitch|dolly|fov)"#
        func camera(_ m: [String]) {
            a.preset = "camera3d"; a.start = Double(m[1]) ?? 0
            let c = Camera3DEdit.Channel.allCases.first { $0.title == m[2] || $0.rawValue.lowercased() == m[2].lowercased() }
            a.switchTo = c?.rawValue ?? (m[2] == "视场角" ? "fov" : "dolly")
        }
        if let m = match(time + lens + channel + #"\s*(?:为|到)?\s*"# + n + #"\s*(度|°|米|m)?"#, t) {
            camera(m); a.shape = "key"; a.value = Double(m[3]) ?? .nan
            if !m[4].isEmpty && (a.switchTo == "dolly") != ["米","m"].contains(m[4].lowercased()) { return nil }
            return a
        }
        if let m = match(time + lens + channel + #"\s*(?:缓动|插值)\s*(线性|缓入|缓出|缓入缓出|[A-Za-z]{1,32})"#, t) {
            camera(m); a.shape = "easing"
            a.ease = ["线性":"linear", "缓入":"easeIn", "缓出":"easeOut", "缓入缓出":"easeInOut"][m[3]] ?? m[3]
            return a
        }
        if let m = match(time + #"删除\s*"# + lens + channel + #"\s*关键帧"#, t) {
            camera(m); a.shape = "remove"; return a
        }
        let chain = #"(?:长链IK|多节IK|IK链)\s*"# + name
        if let m = match(#"(?:建立|配置|设置)?"# + chain + #"\s+([0-9]{1,2})\s*节(?:\s*手柄\s*"# + name + ")?" , t) {
            a.preset = "ik_chain"; a.target = m[1]; a.value = Double(m[2]) ?? -1; a.switchTo = m[3]; return a
        }
        if let m = match(#"烘焙"# + chain, t) {
            a.preset = "ik_chain"; a.target = m[1]; a.shape = "bake"; return a
        }
        if let m = match(#"解除"# + chain, t) {
            a.preset = "ik_chain"; a.target = m[1]; a.shape = "clear"; return a
        }
        if let m = match(time + chain + #"\s+实时牵引\s+([^;；\r\n]{3,1536}?)(?:\s+过渡\s*"# + n + #"\s*秒\s*(线性|平滑)?)?"#,t) {
            a.start = Double(m[1]) ?? 0; a.preset = "ik_retarget"; a.target = m[2]; a.shape = "mix"
            a.text = m[3].replacingOccurrences(of:"，",with:",").replacingOccurrences(of:"：",with:":")
            a.value = Double(m[4]) ?? 0; a.ease = m[5] == "线性" ? "linear" : "easeInOut"
            if !m[4].isEmpty && a.value <= 0 { return nil }
            return StudioProfessional.valid(a) ? a : nil
        }
        if let m = match(time + chain + #"\s+手柄\s*"# + name + #"\s+位置\s*"# + pair + #"(?:\s*权重\s*"# + n + ")?",t) {
            a.start = Double(m[1]) ?? 0; a.preset = "ik_key"; a.target = m[2]; a.switchTo = m[3]
            a.shape = m[6].isEmpty ? "position" : "both"
            a.x = Double(m[4]) ?? .nan; a.y = Double(m[5]) ?? .nan; a.value = Double(m[6]) ?? 0
            return a
        }
        if let m = match(time + #"删除"# + chain + #"\s+手柄\s*"# + name + #"\s+位置关键帧"#,t) {
            a.start = Double(m[1]) ?? 0; a.preset = "ik_remove"; a.target = m[2]; a.switchTo = m[3]; a.shape = "position"
            return a
        }
        if let m = match(time + chain + #"\s*(?:位置|移动到|目标位置)\s*"# + pair + #"(?:\s*权重\s*"# + n + ")?", t) {
            a.start = Double(m[1]) ?? 0; a.preset = "ik_key"; a.target = m[2]
            a.shape = m[5].isEmpty ? "position" : "both"
            a.x = Double(m[3]) ?? .nan; a.y = Double(m[4]) ?? .nan; a.value = Double(m[5]) ?? 0; return a
        }
        if let m = match(time + chain + #"\s*权重\s*"# + n, t) {
            a.start = Double(m[1]) ?? 0; a.preset = "ik_key"; a.target = m[2]; a.shape = "influence"
            a.value = Double(m[3]) ?? .nan; return a
        }
        if let m = match(time + chain + #"\s*(?:切到|切换到)\s*手柄\s*"# + name, t) {
            a.start = Double(m[1]) ?? 0; a.preset = "ik_retarget"; a.target = m[2]; a.switchTo = m[3]; return a
        }
        if let m = match(time + #"删除"# + chain + #"\s*(位置|权重|手柄切换)关键帧"#, t) {
            a.start = Double(m[1]) ?? 0; a.preset = "ik_remove"; a.target = m[2]
            a.shape = ["位置":"position", "权重":"influence", "手柄切换":"target"][m[3]] ?? ""; return a
        }
        if let m = match(time + chain + #"\s*新建手柄"#, t) {
            a.start = Double(m[1]) ?? 0; a.preset = "ik_retarget"; a.target = m[2]; a.shape = "new"; return a
        }
        if let m = match(time + #"(?:预演|生成|创建)?(?:面捕校准|面捕测试动作|合成面捕动作)(?:\s+"# + name + ")?", t) {
            a.preset = "face_demo"; a.start = Double(m[1]) ?? 0; a.target = m[2].isEmpty ? "面捕校准" : m[2]; return a
        }
        let group = time + #"(基准|原稿)?(?:矢量点群|点群|点组)\s*"# + name +
            #"\s+(全部形状|[0-9]{1,5})(?:\s*[:：]\s*([0-9,，、]{1,1024})|\s+框选\s*"# + pair + #"\s*(?:到|至)\s*"# + pair + #")?\s*"#
        func points(_ m: [String]) {
            a.start = Double(m[1]) ?? 0; a.shape = m[2].isEmpty ? "key" : "base"
            a.target = m[3]; a.from = m[4] == "全部形状" ? -1 : (Double(m[4]) ?? -2)
            a.switchTo = m[6].isEmpty ? m[5] : "rect:\(m[6]),\(m[7]) \(m[8]),\(m[9])"
        }
        let origin = #"(?:绕\s*"# + pair + #"\s*)?"#
        func pivot(_ m:[String]) {
            if !m[10].isEmpty { a.text = "pivot:\(m[10]),\(m[11])" }
        }
        if let m = match(group + origin + #"缩放\s*"# + pair + #"\s+旋转\s*"# + n + #"°?\s+(?:斜切|错切)\s*"# + pair + #"\s+偏移\s*"# + pair,t) {
            points(m); pivot(m); a.preset = "point_group"
            a.scaleX = Double(m[12]) ?? .nan; a.scaleY = Double(m[13]) ?? .nan
            a.rotate = Double(m[14]) ?? .nan; a.x = Double(m[15]) ?? .nan; a.y = Double(m[16]) ?? .nan
            a.moveX = Double(m[17]) ?? .nan; a.moveY = Double(m[18]) ?? .nan
            return a
        }
        if let m = match(group + origin + #"(移动|偏移|缩放|错切|斜切|倾斜)\s*"# + pair, t) {
            points(m); pivot(m); a.preset = "point_group"
            let x = Double(m[13]) ?? .nan, y = Double(m[14]) ?? .nan
            switch m[12] {
            case "缩放": a.scaleX = x; a.scaleY = y
            case "错切","斜切","倾斜": a.x = x; a.y = y
            default: a.moveX = x; a.moveY = y
            }
            return a
        }
        if let m = match(group + origin + #"旋转\s*"# + n + #"\s*(?:度|°)?"#, t) {
            points(m); pivot(m); a.preset = "point_group"; a.rotate = Double(m[12]) ?? .nan; return a
        }
        if let m = match(group + #"透视\s*([0-9.,，+\- ]{5,512})"#, t) {
            points(m); a.preset = "point_perspective"; a.text = m[10]; return a
        }
        if let m = match(group + #"(?:还原|恢复)\s*"# + pair + #"\s*半径\s*"# + n + #"\s*强度\s*"# + n, t) {
            points(m); a.preset = "point_restore"; a.x = Double(m[10]) ?? .nan; a.y = Double(m[11]) ?? .nan
            a.size = Double(m[12]) ?? .nan; a.value = Double(m[13]) ?? .nan; return a
        }
        return nil
    }
}
