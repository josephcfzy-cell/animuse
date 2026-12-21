import Foundation

/// Reviewed, document-only editing of live constraints. The same identifiers
/// feed the catalog, bounded device brief, offline grammar and cloud parser.
enum StudioDynamics: String, CaseIterable, StudioOperation {
    case follow = "live_follow", editFollow = "follow_edit", progress = "follow_key", dropProgress = "follow_key_remove", unfollow = "follow_clear"
    case mask = "mask_stack", unmask = "mask_clear"
    case cage = "cage_key", dropCageKey = "cage_key_remove", removeCage = "cage_clear"
    case split = "cage_split", flip = "cage_flip", rebind = "cage_rebind"
    case curves = "curve_group", removeGroup = "curve_remove", transform = "curve_transform", handles = "curve_handles"
    case cycle = "action_cycle", stopCycle = "action_cycle_clear"
    case easeGroup = "curve_ease", values = "curve_value", view = "curve_view", holdFrames = "curve_hold_frames"
    case plant = "ik_plant_repair"
    case handoff = "prop_handoff"
    case support = "support_repair"
    case transition = "transition_repair"
    case reflect = "pose_reflect"
    case tint = "trace_tint", resetTint = "trace_reset"
    case rigid = "rigid_bake"
    case spring = "spring_bake"
    case cloth = "cloth_bake"

    var title: String {
        switch self {
        case .follow: return "实时沿径"
        case .editFollow: return "调整实时沿径"
        case .progress: return "沿径进度键"
        case .dropProgress: return "删除沿径进度键"
        case .unfollow: return "解除实时沿径"
        case .mask: return "蒙版堆栈"
        case .unmask: return "清除蒙版堆栈"
        case .cage: return "变形网格键"
        case .dropCageKey: return "删除变形网格键"
        case .removeCage: return "解除变形网格"
        case .rebind: return "重定位网格钉"
        case .split: return "细分网格面"
        case .flip: return "翻转网格边"
        case .curves: return "曲线组"
        case .removeGroup: return "解散曲线组"
        case .transform: return "曲线组变换"
        case .handles: return "曲线组手柄"
        case .easeGroup: return "曲线组缓动"
        case .holdFrames: return "曲线组留格"
        case .values: return "曲线组赋值"
        case .view: return "曲线组视图"
        case .cycle: return "动作循环"
        case .stopCycle: return "解除动作循环"
        case .handoff: return "道具骨交接"
        case .support: return "支撑参照修正"
        case .transition: return "根骨衔接修正"
        case .plant: return "IK锁地修正"
        case .reflect: return "姿态镜像"
        case .tint: return "洋葱皮着色"
        case .resetTint: return "重置洋葱皮着色"
        case .rigid: return "刚体碰撞"
        case .spring: return "骨骼弹性"
        case .cloth: return "布面烘焙"
        }
    }

    var spec: String {
        switch self {
        case .follow: return "Create live constraint, NOT baked follow_path. target layer, switchTo other local vector guide, value zero-based shape index. from/to absolute seconds; x/y start/end path progress 0..1 (closed ±100 laps); shape fixed|tangent|bend (bend vector, image or single-line text only), rotate offset ±360 degrees (0 if fixed), moveY normal offset ±16384 px. ease linear|easeIn|easeOut|easeInOut. Existing XY tracks remain offsets."
        case .editFollow: return "Retarget live follower without discarding progress. target follower, switchTo local guide, value zero-based shape, from preview seconds, shape fixed|tangent|bend, rotate degrees ±360 (0 if fixed), moveY normal offset ±16384 px."
        case .progress: return "target follower, from absolute seconds, value progress 0..1 (closed ±100 laps), ease linear|easeIn|easeOut|easeInOut."
        case .dropProgress: return "target follower, from absolute seconds. Only on 删除沿径进度键; remove one progress key."
        case .unfollow: return "target follower. Only on 解除实时沿径; clear live constraint and progress, keep source and regular XY."
        case .mask: return "Replace target layer's ordered alpha stack. switchTo = comma-separated 1..8 distinct local source names, text = matching space-separated operation:polarity:opacity. Raw sources are vector or embedded PNG, never raw text. Only on explicit 组合成, append :composite for an isolated group's resolved alpha, including child masks, child effects and group opacity but never the backdrop. In flat 2D this can include unbound, unwarped single-line editable text with no text box or wrapping. Take the group as source, not the text layer. Ordinary particles and members of a complete editable curve-particle bank can receive full group alpha or carry raw clips inside an already referenced isolated group; preserve the guide and the stored slots. Finish that reference before editing raw particle masks. Cycles are rejected. In multiplane projects, composed group alpha is evaluated after projection. Legacy Gaussian (multiplane shape aperture, 0..36) clips to sharp detached alpha before blurring the receiving plane, independently per eye in stereo. Raster outputs may use shutter_set: reevaluate projection and clipping per eye and exposure sample. Do not use groups containing text in multiplane, even with aperture 0. A valid finite aperture uses per-pupil projected raster. Only in that mode, use explicit :composite:expand or :expand on free top-level unbound vector art in the SAME stack as :composite. Max 4 composed groups total, 8 ordered rows. Read verify_with_inspect_mask_stack AND verify_with_inspect_mask_stack_page_2 if present. Apply 3x3 alpha max after projection before inversion. Parallel finite pupil also supports a local hidden unbound RGBA8 PNG up to 128×128 with untouched size, no :fill, and same-stack composite; never pinhole or other bitmap types. No growth in photographic Gaussian, scoped particles, or true meshes. Append :fill only for a raw vector source; never combine :fill and :composite. Append :expand last only on explicit 外扩一像素. add|subtract|intersect, normal|invert, opacity 0..1. Example 蒙版堆栈 画面 叶组 添加:反相:0.8:组合成. Source visibility unchanged. For precise existing-stack edits only: 蒙版权重 RECEIVER SOURCE 0.42 -> shape strength, named switchTo SOURCE, opacity 0..1 (required); 蒙版顺序 RECEIVER SOURCE 移到 ANCHOR 之前/之后 -> shape before/after, named switchTo SOURCE, text ANCHOR. Keep all other rows/options. PNG orientation: 蒙版胶片 RECEIVER SOURCE 旋转37度 正常 -> shape plate, switchTo SOURCE, rotate required integer 0...359, hint normal (required) or mirror for source-local X before rotation, vertical for Y, both for X and Y. No angle keys. One exclusively used parallel RGBA plate. Keep the entire existing mask stack, XY, pivot, clock and embedded bytes unchanged. Compare both returned inspect_mask_stack pages if present. Never rebuild the stack for either command. 蒙版胶片偏移 RECEIVER SOURCE X 0.5 Y -0.75: shape plate_offset, named switchTo SOURCE, require moveX and moveY, quarter-pixel steps within ±64 along stage axes. Move bounds and pivot together; preserve size, keys, orientation and original bytes. Read the same scoped plate_anchor again."
        case .unmask: return "target layer. Only on 清除蒙版堆栈; remove all mask entries, keep source art."
        case .cage: return "target layer. from absolute seconds, x columns and y rows in 1..16 cells (fixed after creation), value zero-based vertex 0..511 (initially row-major), moveX/moveY rest offsets in local px ±100000, ease linear|easeIn|easeOut|easeInOut, hold 0|1. shape keep existing binding, bind with switchTo exact bone, or unbind on explicit 解绑. No inverted triangles. An unsplit 1x1 cage is a perspective quad; splitting switches to affine triangles."
        case .dropCageKey: return "target layer, from absolute seconds. Only on 删除变形网格键; removes the full cage pose at one time. Keep at least one key."
        case .removeCage: return "target layer. Only on 解除变形网格; drop topology, bindings and all cage keys."
        case .rebind: return "target cage layer, from zero-based interior vertex index, x,y absolute local rest coordinates. Moves the bind pin for all keys while preserving each offset."
        case .split: return "target cage layer, from zero-based triangle index 0..1023. x,y barycentric u,v with u,v,1-u-v each >=0.01. Insert vertex in all poses."
        case .flip: return "target cage layer, from/to two distinct zero-based vertex indices of an internal edge; replace diagonal in all poses."
        case .curves: return "Create or replace target group (1..64 chars). switchTo comma-separated 1..16 keyed channels e.g. layer:云:x,bone:手:rotation,camera:zoom. Bone/layer x|y|rotation|scaleX|scaleY; layer also opacity|switch (compare only); camera x|y|zoom|focus|yaw|pitch|roll|orbitYaw|orbitPitch|dolly|fov."
        case .removeGroup: return "target group. Only on 解散曲线组; remove grouping without deleting keys."
        case .transform: return "target curve group, from/to inclusive absolute seconds. x shift seconds ±86400; y time stretch around from 0.01..100. New value=old * moveX (gain ±100) + moveY (offset ±1000000). Supply all six. No collisions or switches. Only on exact 曲线组吸附整帧 GROUP FROM到TO秒, set shape=snapFrames, x=0,y=1,moveX=1,moveY=0, from/to inclusive. Move authored scalar keys to nearest project frame, preserve values, key IDs and handles, reject collision or procedural tracks atomically. Only on exact 曲线组数值平滑 GROUP FROM到TO秒 强度 S, use shape=smoothValues, x=0,y=1,moveX=S (0<S<=1),moveY=0. Relax selected interior scalar values toward time-weighted neighbor chords, keep key times and endpoints. Exact 曲线组清理冗余键 GROUP FROM到TO秒: shape=removeRedundant,x=0,y=1,moveX=1,moveY=0; removes selected unlabelled linear plateau interior keys only; no curve change. Requires review."
        case .handles: return "target curve group. from/to inclusive absolute seconds for outgoing keys. x,y first normalized Bezier handle, moveX,moveY second (X 0..1, Y -1..2). No switches."
        case .easeGroup: return "target curve group, from/to inclusive absolute seconds. shape outgoing interpolation linear|easeIn|easeOut|easeInOut|easeInBack|easeOutBack|easeInOutBack|easeInElastic|easeOutElastic|easeInBounce|easeOutBounce|bezier|segmentNoise|segmentOscillate|segmentSmooth|segmentStep|neighborSmooth|rangeCycle|customNoise|stagger|customBounce|customElastic|clearRebound. Exact requests for last 7. customBounce value integer count 1..12, x height ratio 0.1..1. customElastic value overshoot fraction 0.01..1, hint forward|reverse. clearRebound removes those two only. One rebound edit, verify with inspect_curve_rebound. stagger value integer 2..128 steps on base curve, 1 removes stagger only. rangeCycle x,y earlier source seconds, 0<=x<y<=from. customNoise x amplitude 1e-6..100000, y Hz 0.01..240, value integer seed 0..2147483647. Outgoing only; no switches."
        case .holdFrames: return "Exact command 曲线组留格 only, target saved curve group. from inclusive and to exclusive zero-based project frames (both already keyed on every channel), value positive integer frame step, x phase 0 (default) through step−1. At most 20000 keys total. Editable camera, free layer and independent FK tracks only, no overlapping action driving the selected channel, live constraints or sound. Show preview before commit."
        case .values: return "target curve group, from/to inclusive absolute seconds. value replaces all selected key values within each channel range; no switches."
        case .view: return "target curve group. from/to inclusive absolute seconds to select keys; shape shared|normalized|stacked. switchTo comma-separated palette indices 0..15, one per track in order. Stores graph view only."
        case .cycle: return "target existing action placement name, NOT clip. shape loop|pingPong|hold, value speed 0.125..8, from phase 0..1, hint forward|reverse. Preserves source, placement length and legacy repeat count."
        case .stopCycle: return "target placement. Only on 解除动作循环; restore repeat count without deleting the instance."
        case .transition: return "Exact 根骨衔接修正 ROOT FIRST到LAST帧 接缝F 位移D 速度差V 限移M. target unconstrained FK root; from/to inclusive bridge endpoints (2..120 intervals), value interior cut frame, x max frame crossing px, y max velocity delta px/s, size max allowed displacement from original. Preserve endpoint positions and exterior linear tracks; reject if any affected interval fails. Only root XY tracks change; descendants may move; not a planted-contact or pixel repair. Alternatively exact 多骨衔接修正 FIRST 其他 BONE2,BONE3 FIRSTFRAME到LASTFRAME帧 接缝F 角步D 角速差V 限角M: shape=rotationGroup, target first bone, switchTo comma-separated remaining exact bones (total 2..16), same frame fields; x=max angle step degrees, y=max angular velocity change degrees/s, size=max authored angle correction degrees. Unwrapped evaluated local FK rotation only, all tracks atomic, no IK/contact guarantee. Exact 双脚衔接修正 ROOT 左脚 LEFT 右脚 RIGHT FIRST到LAST帧 接缝F 位移D 速度差V 限移M 锁地T: shape=plantedRoot, text=left tip, switchTo=right tip, moveX=contact tolerance px. Two independent full-weight IK chains under root with world handles, both feet already planted throughout interval. Only root XY changes; verify original contact anchors, sampled feet and guards."
        case .support: return "Exact 支撑参照修正 CENTER 左脚 LEFT LF到LT帧 右脚 RIGHT RF到RT帧 地面F 半宽W 容差T 限移M. target center root bone, text left foot, switchTo right foot; from/to left inclusive frames, x/y right inclusive frames, floorY ground Y, size foot half-width, value tolerance, moveX maximum allowed correction. Union 2..121 frames no gaps. Only center linear X track changes; existing foot contact must pass, both foot endpoints and center height preserved and verified. No physical mass or stance inference. Exact same request with suffix 脚限移N uses shape=contactSupport, moveY=max foot displacement (0.001..10000 stage px). Both feet must be independent full-weight IK chains under center, original first stance anchors already on floor. Repair sliding stance intervals, then center X, in one transaction; preserve original anchors, swing endpoints, height, adjacent frames and both movement limits. No automatic stance inference or physical balance."
        case .handoff: return "Exact 道具骨交接 PROP 从 GIVER 到 RECEIVER 第FRAME帧 容差N. target prop controller bone, text current parent/giver bone, switchTo receiver bone, from zero-based frame, value distance tolerance in pixels. Prop head is explicit grip; both hand tails must be near it. No existing or later prop cut at that frame. Native parent cut preserves the full world matrix and previous frame; only prop parentCuts may change. No automatic binding or inferred grip."
        case .plant: return "Only exact IK锁地修正 TIP FIRST到LAST帧 容差N or IK握持修正 TIP 跟随 PROP FIRST到LAST帧 容差N. target existing IK tip, from/to inclusive zero-based frames (2..121), value tolerance pixels 0.001..10000. switchTo empty for stationary contact, exact independent root vector/image layer name for moving affine pivot. Single dedicated full-weight handle, linear XY tracks only. Preserve adjacent frames and verify all frames or reject atomically. No new rig, inferred grip, or deformed reference. Exact IK双手握持 FIRST SECOND 跟随 PROP 接触 X1,Y1 X2,Y2 FIRSTFRAME到LASTFRAME帧 容差N uses shape dualGrip, target first tip, text second tip, switchTo prop, x/y first offset and moveX/moveY second offset relative to original pivot (local pixels, distinct). Both chains verified atomically. Exact IK锁地修正 FIRST 其他 SECOND,THIRD FIRSTFRAME到LASTFRAME帧 容差N uses shape=plantGroup, target first tip, text comma-separated remaining tips (2–4 total), empty switchTo. Each retains its own original first-frame anchor; independent full-weight single-handle chains only. All tips and adjacent frames are checked atomically. Exact IK握持修正 FIRST 其他 SECOND,THIRD 跟随 PROP 接触 -20,0 20,0 0,10 FIRSTFRAME到LASTFRAME帧 容差N uses shape=gripGroup, target first tip, text comma-separated remaining tips, switchTo exact independent prop, hint space-separated distinct local x,y offsets in tip order. All 2–4 endpoints must follow their declared original prop anchors; no inferred contact. Exact IK握持修正 TIP 跟随骨端 REFERENCE FIRST到LAST帧 容差N uses shape=boneContact, target editable IK tip, switchTo independent reference bone tail. Only the target handle XY may change; reference tail trajectory and adjacent frames must remain unchanged. Not a coupled solver. Exact IK握持修正 FIRST 双向 SECOND FIRSTFRAME到LASTFRAME帧 容差N 限移M uses shape=mutualContact, target first tip, switchTo second tip, x=max displacement per tail (0.001..10000 stage px). Both independent full-weight IK chains move toward their original per-frame midpoint, preserve adjacent frames and change only their dedicated handle XY. No inferred contact or shared-joint solving. Exact IK步态漂移修正 LEFT 右脚 RIGHT FIRST到LAST帧 地面F 地差E 速限S 最短R帧 容差T 限移M uses shape=gaitDrift, target left tip, switchTo right, from/to frames, floorY=F, size=E (0.001..10000), x=S (0..1e6 px/s), hold=R (2..30), value=T, moveX=M (0.001..10000). Explicitly authorizes geometric candidate drift repair only. Both independent full-weight IK chains, original candidates and states frozen; no candidate inference as physical stance, no swing/root edit."
        case .reflect: return "target common root, shape swap|firstToSecond|secondToFirst, switchTo alternating distinct FK names (1..32 pairs), never guess. hint singleFrame ONLY for exact 单帧姿态镜像 胸 第12帧 互换 左腕,右腕: from zero-based frame, reflect endpoints across parents, preserve adjacent frames. Default bind vertical; text localX/localY only if 根骨X轴/根骨Y轴 follows 帧. Otherwise omit hint: from seconds, relative pose, also pair distinct parents."
        case .tint: return "target past|future onion skin, color #RRGGBB, value opacity 0..1. Stored in project for editor only; not rendered in output."
        case .resetTint: return "target past|future. Only on 重置洋葱皮着色; reset only that viewer tint to default."
        case .cloth: return "Only on explicit 布面烘焙. Subdivide target unrigged root vector into editable cloth point keys (axis-aligned rectangle first, optional convex solid insets, no strokes or existing point animation). from/to inclusive 0-based frames 2..241. x,y columns,rows 2..10, size interior seam column 1..<x, text comma-separated 1..32 pin indices, 0-based row-major width x+1. shape none (value=hold=0), frame (value release frame from..<to), strain (value 0.0001..2 stretch fraction); hold how many stitches to release from bottom 1..y+1, unpinned. wind and moveY gravity ±4096, moveX outward pull 0..4096, stiffness .05..1, intensity damping 0..20, floorY 0 disabled or positive up to 65536. switchTo optional static layer as disk obstacle. Optional hint string 1..60 = frame interval between successive stitches only for explicit 逐针N帧. Inspect with inspect_stage shape cloth."
        case .spring: return "Bake follower bone target from another FK bone switchTo. shape position|rotation|scale|all. from/to inclusive zero-based frames, 2..601 frames. rotate signed delay frames -48..96, intensity gain .01..3. value mass .1..100, stiffness 1..1600, moveY damping ratio 0..2. x wind and y gravity ±4096 px/s², zero unless position/all. For exact offset without spring use stiffness=0, value=moveY=1, x=y=0. Relative to first sample. Empty follower tail only, never a live constraint. Only on explicit 骨骼弹性 … 阵风 6:12:360 16:20:-180, copy suffix tokens verbatim to text (without 阵风). 1..8 ordered nonoverlapping start:stop:extra, from<=start<stop<=to absolute frames [start,stop); extra adds local X acceleration, nonzero, extra and x+extra within ±4096. position/all, positive stiffness only."
        case .rigid: return "Bake XY collision keys. Only for literal suffix 定长杆 set shape=rod (fixed centre distance), 限长绳 shape=rope (maximum). Join first two listed bodies at starting distance, one or both movable. No line drawn. Otherwise omit shape. Optional hint roll only on explicit 滚动 adds rotation keys on centered moving disks and explicitly selected rotatingBox rectangles. With roll, a moving circle or rotatingBox token may include a fifth signed angular velocity (degrees/sec ±3600, positive clockwise); never for box, orientedBox or fixed bodies. Omit spin for old zero-spin behavior. target first root layer, switchTo comma-separated other root layers (1..12 total). text one space-separated circle:mass:vx:vy, box:mass:vx:vy (legacy axis-aligned bounds), or orientedBox:mass:vx:vy (fixed initial angle, Chinese 斜), or rotatingBox:mass:vx:vy (Chinese 转; angular contact only with roll) token per layer in that order. Fixed-angle boxes translate but do not rotate. Transformed bounds, 0.1..100 mass, 0:0:0 fixed, at least one moving. from/to inclusive zero-based project frames, 2..601 frames. x wind, y gravity, ±4096 px/s² (Y down); vx,vy ±4096 px/s. value bounce and moveX friction 0..1. No overlaps, rigs or live drivers; later transform keys are disallowed except existing linear frame-aligned XY on one explicitly keyed obstacle. Only for literal 动方:0:0:0, 动圆:0:0:0 or 动斜:0:0:0 use keyed-box:0:0:0, keyed-circle:0:0:0 or keyed-orientedBox:0:0:0 respectively. Copy the ordered literal tokens; require at least one ordinary dynamic body and no rod/rope together with this mode. Treat the existing keyed obstacle as an infinite-mass moving collider; only other movable layers are baked. Canvas walls default to closed (side empty). Only on explicit 边界仅地面 use side=floor, or 边界开放舞台 use side=open; object-to-object collision is unchanged. Holds final pose."
        }
    }

    var requiredNumbers: [ActionSpec.CodingKeys] {
        switch self {
        case .follow: return [.from,.to,.x,.y,.value,.rotate,.moveY]
        case .editFollow: return [.from,.value,.rotate,.moveY]
        case .easeGroup,.view: return [.from,.to]
        case .values,.plant: return [.from,.to,.value]
        case .handoff: return [.from,.value]
        case .support: return [.from,.to,.x,.y,.floorY,.size,.value,.moveX]
        case .transition: return [.from,.to,.value,.x,.y,.size]
        case .progress,.cycle: return [.from,.value]
        case .dropProgress,.dropCageKey,.reflect: return [.from]
        case .cage: return [.from,.x,.y,.value,.moveX,.moveY,.hold]
        case .split,.rebind: return [.from,.x,.y]
        case .flip: return [.from,.to]
        case .transform,.handles: return [.from,.to,.x,.y,.moveX,.moveY]
        case .holdFrames: return [.from,.to,.value,.x]
        case .tint: return [.value]
        case .cloth: return [.from,.to,.x,.y,.size,.value,.hold,.wind,.moveY,.moveX,.stiffness,.intensity,.floorY]
        case .rigid: return [.from,.to,.x,.y,.value,.moveX]
        case .spring: return [.from,.to,.rotate,.intensity,.value,.stiffness,.moveY,.x,.y]
        default: return []
        }
    }

    func timed(_ mode: String) -> Bool { false } // absolute document times, never relative offsets
    static func isMaskRevision(_ a:ActionSpec) -> Bool {
        a.preset == Self.mask.rawValue && ["strength","before","after","plate","plate_offset"].contains(a.shape)
    }

    static func claimsMaskRevision(_ prompt:String) -> Bool {
        let t = prompt.trimmingCharacters(in:.whitespacesAndNewlines)
        return t.hasPrefix("蒙版权重") || t.hasPrefix("蒙版顺序") || t.hasPrefix("蒙版胶片")
    }

    /// Resolve all addresses in the same document, with the same exact name
    /// semantics as the editor. Neither an ordinal nor an unmentioned row
    /// in the provider response can change the caller's intended operand.
    static func reviseMask(_ a:ActionSpec,in p:inout Project) throws -> UUID {
        guard isMaskRevision(a), Arguments(.mask,a) != nil,
              let target = StudioActions.exactLayer(a.target,in:p),
              let source = StudioActions.exactLayer(a.switchTo,in:p) else { throw MaskStackEdit.Problem.settings }
        if a.shape == "plate" {
            guard let rotate = Int(exactly:a.rotate),
                  let reflection = MaskStackEdit.PupilPlateRegistration.Reflection(rawValue:a.hint),
                  let setting = MaskStackEdit.PupilPlateRegistration(degrees:rotate,mirrored:reflection.xReversed,
                                                                    mirroredY:reflection.yReversed)
            else { throw MaskStackEdit.Problem.plateRegistration }
            return try MaskStackEdit.registerPupilPlate(target:target.id,source:source.id,setting,in:&p)
        }
        if a.shape == "plate_offset" {
            return try MaskStackEdit.offsetPupilPlate(target:target.id,source:source.id,Vec2(a.moveX,a.moveY),in:&p)
        }
        let edit:MaskStackEdit.Revision
        if a.shape == "strength" { edit = .strength(a.opacity) }
        else {
            guard let reference = StudioActions.exactLayer(a.text,in:p)
            else { throw MaskStackEdit.Problem.settings }
            edit = a.shape == "after" ? .after(reference.id) : .before(reference.id)
        }
        return try MaskStackEdit.revise(target:target.id,source:source.id,edit,in:&p)
    }

    static let reboundHelp = "请一次指定一个曲线组、出发键及回弹参数，例如「曲线组缓动 水青 1到1秒 自定义弹跳 4次 高度比0.75」或「曲线组缓动 水青 1到1秒 自定义弹性 幅度0.25 正向」。恢复时写「取消自定义回弹」。没有改动。"

    static func isRebound(_ a:ActionSpec) -> Bool {
        a.preset == Self.easeGroup.rawValue && ["customBounce","customElastic","clearRebound"].contains(a.shape)
    }

    static func claimsRebound(_ prompt:String) -> Bool {
        prompt.contains("曲线组缓动") && ["自定义弹跳","自定义弹性","取消自定义回弹"].contains(where:prompt.contains)
    }

    static func claimsKeyedObstacle(_ prompt:String) -> Bool {
        let value = prompt.trimmingCharacters(in:.whitespacesAndNewlines)
        return value.hasPrefix("刚体碰撞") &&
            (value.contains("随键障碍") ||
             value.range(of:#"\s动[方圆斜转](?=[\s:：]|$)"#,options:.regularExpression) != nil)
    }

    static func keyedObstacle(_ a:ActionSpec) -> Bool {
        a.preset == Self.rigid.rawValue && a.text.split(separator:" ").contains { $0.hasPrefix("keyed-") }
    }

    func requiresExactRequest(_ a: ActionSpec) -> Bool {
        switch self {
        case .dropProgress,.unfollow,.unmask,.dropCageKey,.removeCage,.removeGroup,.stopCycle,.resetTint: return true
        case .cloth,.holdFrames,.plant,.handoff,.support,.transition: return true
        case .mask: return Self.isMaskRevision(a) || a.text.contains(":expand") || a.text.contains(":composite")
        case .spring: return !a.text.isEmpty
        case .rigid: return a.hint == "roll" || !a.side.isEmpty || !a.shape.isEmpty || Self.keyedObstacle(a)
        case .transform: return ["snapFrames","smoothValues","removeRedundant"].contains(a.shape)
        case .easeGroup: return SegmentMotion.Mode(rawValue:a.shape) != nil || a.shape == "clearRebound"
        case .cage: return a.shape == "unbind"
        case .reflect: return a.hint == "singleFrame"
        default: return false
        }
    }
    func prerequisite(in p: Project) -> String? {
        switch self {
        case .follow:
            return p.layers.count >= 2 && p.layers.contains { $0.kind == .vector && $0.art?.isEmpty == false } ? nil : "needs_guide_and_target"
        case .editFollow,.progress,.dropProgress,.unfollow: return p.layers.contains { $0.pathFollow != nil } ? nil : "needs_live_follow"
        case .mask:
            switch MaskStackEdit.sourceAvailability(in:p) {
            case .candidate: return nil
            case .projectedText: return "projected_text_matte_unsupported_use_2d_or_vector"
            case .none: return "needs_mask_source"
            }
        case .unmask: return p.layers.contains { !$0.maskStencils.isEmpty } ? nil : "needs_mask"
        case .cage: return p.layers.contains { $0.kind == .vector || $0.kind == .image } ? nil : "needs_art"
        case .dropCageKey,.removeCage,.split,.flip,.rebind: return p.layers.contains { $0.warpCage != nil } ? nil : "needs_cage"
        case .handoff: return p.bones.count >= 3 ? nil : "needs_prop_and_two_hand_bones"
        case .support: return p.bones.count >= 3 ? nil : "needs_center_and_two_foot_bones"
        case .transition: return p.bones.contains(where:{ $0.parentID == nil && !$0.isIKTarget }) ? nil : "needs_fk_root"
        case .plant: return p.bones.contains(where:{ $0.ikChain != nil }) ? nil : "needs_ik_chain"
        case .reflect: return p.bones.count < 3 ? "needs_bone_pair" : nil
        case .curves,.tint: return nil
        case .removeGroup,.transform,.handles,.easeGroup,.view,.values,.holdFrames: return p.curveGroups?.isEmpty == false ? nil : "needs_curve_group"
        case .cycle: return p.actionInstanceList.isEmpty ? "needs_placement" : nil
        case .stopCycle: return p.actionInstanceList.contains { $0.cycle != nil } ? nil : "needs_action_cycle"
        case .resetTint: return p.traceAppearance == nil ? "needs_trace_tint" : nil
        case .spring: return p.bones.lazy.filter(SpringFollow.candidate).prefix(2).count == 2 ? nil : "needs_fk_pair"
        case .cloth: return p.layers.contains(where:ClothStage.candidate) ? nil : "needs_free_vector_cloth"
        case .rigid: return p.layers.contains(where:RigidStage.candidate) ? nil : "needs_free_root_art"
        }
    }
}
