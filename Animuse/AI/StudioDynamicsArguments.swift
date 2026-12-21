import Foundation

extension StudioDynamics {
    static func gripOffsets(_ text:String,count:Int) -> [Vec2]? {
        guard (2...4).contains(count),text.utf8.count <= 180 else { return nil }
        let pairs = text.components(separatedBy:" ")
        guard pairs.count == count else { return nil }
        var result:[Vec2] = []
        for pair in pairs {
            let fields = pair.components(separatedBy:",")
            guard fields.count == 2,fields.allSatisfy({ field in
                !field.isEmpty && field.utf8.count <= 20 &&
                field.utf8.allSatisfy({ $0 == 43 || $0 == 45 || $0 == 46 || (48...57).contains($0) })
            }),let x = Double(fields[0]),let y = Double(fields[1]),abs(x) <= 1e6,abs(y) <= 1e6 else { return nil }
            let v = Vec2(x,y)
            guard !result.contains(v) else { return nil }
            result.append(v)
        }
        return result
    }

    /// A model may not default a missing index to 0, drop a malformed list
    /// entry or add an unrelated transform. Required numbers are decoded
    /// strictly in ActionSpec; this projection also covers offline commands.
    struct Arguments {
        struct Matte {
            let name: String
            let operation: MaskStencil.Operation
            let inverted: Bool
            let opacity: Double
            let excludeStrokes: Bool
            let expandPixel: Bool
            let composited: Bool
        }
        var mattes: [Matte] = []
        struct Collider {
            let proxy: RigidStage.Proxy
            let mass: Double
            let velocity: Vec2
            let spin: Double
            let explicitSpin: Bool
            let followsKeys: Bool

            init?(_ token: Substring) {
                let fields = token.split(separator:":",omittingEmptySubsequences:false)
                guard (4...5).contains(fields.count) else { return nil }
                let kind = fields[0]
                let keyPrefix = "keyed-"
                let follows = kind.hasPrefix(keyPrefix)
                let geometry = follows ? kind.dropFirst(keyPrefix.count) : kind
                guard let proxy = RigidStage.Proxy(rawValue:String(geometry)),
                      !follows || (fields.count == 4 && proxy != .rotatingBox) else { return nil }
                followsKeys = follows
                var values = [Double]()
                for f in fields.dropFirst() {
                    guard f.utf8.count <= 20, f.utf8.allSatisfy({ $0 == 45 || $0 == 46 || (48...57).contains($0) }),
                          let v = Double(f), abs(v) <= 4096 else { return nil }
                    values.append(v)
                }
                self.proxy = proxy; mass = values[0]; velocity = Vec2(values[1],values[2])
                explicitSpin = values.count == 4
                spin = explicitSpin ? values[3] : 0
                guard !followsKeys || mass == 0,
                      (mass == 0 ? velocity == .zero : (0.1...100).contains(mass)),
                      abs(spin) <= 3600,
                      !explicitSpin || (mass > 0 && proxy.allowsSpin) else { return nil }
            }
        }
        var colliders = [Collider]()
        var rigidBoundary: RigidStage.Boundary = .closed
        var rigidLink: RigidStage.Link = .free
        var clothSettings: ClothStage.Settings?
        var springMode: SpringFollow.Mode?
        var springGusts: [SpringFollow.Gust] = []

        private static func parseGusts(_ text: String) -> [SpringFollow.Gust]? {
            if text.isEmpty { return [] }
            let tokens = text.split(separator:" ",omittingEmptySubsequences:false)
            guard tokens.count <= 8 else { return nil }
            var result = [SpringFollow.Gust]()
            for token in tokens {
                let fields = token.split(separator:":",omittingEmptySubsequences:false)
                guard fields.count == 3,
                      let start = Int(fields[0]), String(start) == fields[0],
                      let stop = Int(fields[1]), String(stop) == fields[1],
                      fields[2].utf8.count <= 20,
                      fields[2].utf8.allSatisfy({ $0 == 45 || $0 == 46 || (48...57).contains($0) }),
                      let extra = Double(fields[2]) else { return nil }
                result.append(.init(start:start,stop:stop,extra:extra))
            }
            return result
        }
        var names: [String] = []
        var ease: Easing = .easeInOut
        var segmentEdit: CurveStudio.Edit?
        var side: TraceAppearance.Side?
        var mode: ActionInstance.CycleMode?
        var reflection: PoseReflectEdit.Mode?
        var colors: [Int] = []
        var scale: CurveDeck.Scale?

        static func unique(_ names: [String]) -> Bool {
            names.allSatisfy(StudioSuite.validName) && Set(names.map(TargetResolver.normalize)).count == names.count
        }

        private static func channel(_ ref: String) -> Bool {
            let parts = ref.components(separatedBy:":")
            if parts.count == 2, parts[0] == "camera" {
                return CameraProperty(rawValue:parts[1]) != nil
            }
            guard parts.count == 3, ["layer","bone"].contains(parts[0]), StudioSuite.validName(parts[1]) else { return false }
            if parts[0] == "bone" { return BoneProperty(rawValue:parts[2]) != nil }
            return parts[2] == "switch" || LayerProperty(rawValue:parts[2]) != nil
        }

        init?(_ kind: StudioDynamics, _ a: ActionSpec) {
            guard a.preset == kind.rawValue, StudioSuite.validName(a.target),
                  a.switchTo.utf8.count <= 4096, a.text.utf8.count <= 512 else { return nil }
            var c = ActionSpec()
            c.preset = a.preset; c.target = a.target
            let time = 0.0...86_400.0
            if [.follow,.progress,.cage].contains(kind) {
                guard let e = Easing(rawValue:a.ease), [.linear,.easeIn,.easeOut,.easeInOut].contains(e) else { return nil }
                ease = e; c.ease = a.ease
            }
            if [.curves,.removeGroup,.handles,.transform,.easeGroup,.values,.view,.holdFrames].contains(kind), !CurveDeck.validName(a.target) { return nil }
            switch kind {
            case .transition:
                guard [a.from,a.to,a.value].allSatisfy({ StudioSuite.integer($0,1...(Int(Int32.max)-1)) }),
                      a.to-a.from >= 2,a.to-a.from <= 120,a.value > a.from,a.value < a.to,
                      (0...1e8).contains(a.x),(0...1e10).contains(a.y),(0.001...10000).contains(a.size) else { return nil }
                c.from = a.from; c.to = a.to; c.value = a.value; c.x = a.x; c.y = a.y; c.size = a.size
                if a.shape == "rotationGroup" {
                    let rest = a.switchTo.components(separatedBy:",")
                    guard (1...15).contains(rest.count),Self.unique([a.target]+rest),
                          (0...3600).contains(a.x),(0...1e6).contains(a.y),(0.001...3600).contains(a.size) else { return nil }
                    c.shape = a.shape; c.switchTo = a.switchTo
                } else if a.shape == "plantedRoot" {
                    guard Self.unique([a.target,a.text,a.switchTo]),(0.001...10000).contains(a.moveX) else { return nil }
                    c.shape = a.shape; c.text = a.text; c.switchTo = a.switchTo; c.moveX = a.moveX
                }
            case .support:
                guard Self.unique([a.target,a.text,a.switchTo]),
                      [a.from,a.to,a.x,a.y].allSatisfy({ StudioSuite.integer($0,0...Int(Int32.max)) }),
                      a.from <= a.to,a.x <= a.y,
                      CurveStudio.SupportSchedule(left:Int(a.from)...Int(a.to),right:Int(a.x)...Int(a.y)).valid,
                      abs(a.floorY) <= 1e8,(0...10000).contains(a.size),
                      (0.001...10000).contains(a.value),(0.001...10000).contains(a.moveX) else { return nil }
                c.from = a.from; c.to = a.to; c.x = a.x; c.y = a.y; c.floorY = a.floorY
                c.size = a.size; c.value = a.value; c.moveX = a.moveX; c.text = a.text; c.switchTo = a.switchTo
                if a.shape == "contactSupport" {
                    guard (0.001...10000).contains(a.moveY) else { return nil }
                    c.shape = a.shape; c.moveY = a.moveY
                }
            case .handoff:
                guard Self.unique([a.target,a.text,a.switchTo]),
                      StudioSuite.integer(a.from,0...Int(Int32.max)),(0.001...10000).contains(a.value) else { return nil }
                c.from = a.from; c.value = a.value; c.text = a.text; c.switchTo = a.switchTo
            case .plant:
                guard StudioSuite.integer(a.from,0...Int(Int32.max)),StudioSuite.integer(a.to,0...Int(Int32.max)),
                      a.to > a.from,a.to-a.from <= 120,(0.001...10000).contains(a.value),
                      a.switchTo.isEmpty || StudioSuite.validName(a.switchTo) else { return nil }
                c.from = a.from; c.to = a.to; c.value = a.value; c.switchTo = a.switchTo
                if a.shape == "gaitDrift" {
                    guard Self.unique([a.target,a.switchTo]),abs(a.floorY) <= 1e8,
                          (0.001...10000).contains(a.size),(0...1e6).contains(a.x),
                          StudioSuite.integer(a.hold,2...30),(0.001...10000).contains(a.moveX) else { return nil }
                    c.shape = a.shape; c.floorY = a.floorY; c.size = a.size; c.x = a.x; c.hold = a.hold; c.moveX = a.moveX
                } else if a.shape == "mutualContact" {
                    guard Self.unique([a.target,a.switchTo]),(0.001...10000).contains(a.x) else { return nil }
                    c.shape = a.shape; c.x = a.x
                } else if a.shape == "boneContact" {
                    guard Self.unique([a.target,a.switchTo]) else { return nil }
                    c.shape = a.shape
                } else if a.shape == "plantGroup" {
                    let names = [a.target]+a.text.components(separatedBy:",")
                    guard (2...4).contains(names.count),Self.unique(names),a.switchTo.isEmpty else { return nil }
                    c.shape = a.shape; c.text = a.text
                } else if a.shape == "gripGroup" {
                    let names = [a.target]+a.text.components(separatedBy:",")
                    guard Self.unique(names),!a.switchTo.isEmpty,
                          StudioDynamics.gripOffsets(a.hint,count:names.count) != nil else { return nil }
                    c.shape = a.shape; c.text = a.text; c.hint = a.hint
                } else if a.shape == "dualGrip" {
                    guard !a.switchTo.isEmpty,Self.unique([a.target,a.text]),
                          [a.x,a.y,a.moveX,a.moveY].allSatisfy({ $0.isFinite && abs($0) <= 1e6 }),
                          Vec2(a.x,a.y) != Vec2(a.moveX,a.moveY) else { return nil }
                    c.shape = a.shape; c.text = a.text
                    c.x = a.x; c.y = a.y; c.moveX = a.moveX; c.moveY = a.moveY
                }
            case .cloth:
                guard let first = Int(exactly:a.from), let last = Int(exactly:a.to),
                      let columns = Int(exactly:a.x), let rows = Int(exactly:a.y), let seam = Int(exactly:a.size),
                      let depth = Int(exactly:a.hold), let trigger = ClothStage.Trigger(rawValue:a.shape),
                      a.switchTo.isEmpty || Self.unique([a.target,a.switchTo]) else { return nil }
                var pins = [Int]()
                for token in a.text.split(separator:",",omittingEmptySubsequences:false) {
                    guard let pin = Int(token), String(pin) == token else { return nil }
                    pins.append(pin)
                }
                let delay = Int(a.hint) ?? 0
                guard a.hint.isEmpty || (delay > 0 && String(delay) == a.hint) else { return nil }
                c.hint = a.hint
                let settings = ClothStage.Settings(first:first,last:last,columns:columns,rows:rows,seam:seam,pins:pins,
                    wind:a.wind,gravity:a.moveY,pull:a.moveX,stiffness:a.stiffness,damping:a.intensity,
                    floorY:a.floorY,trigger:trigger,threshold:a.value,depth:depth,releaseInterval:delay)
                guard settings.valid else { return nil }
                clothSettings = settings
                c.from = a.from; c.to = a.to; c.x = a.x; c.y = a.y; c.size = a.size
                c.switchTo = a.switchTo; c.shape = a.shape; c.text = a.text; c.hold = a.hold; c.value = a.value
                c.wind = a.wind; c.moveY = a.moveY; c.moveX = a.moveX; c.stiffness = a.stiffness
                c.intensity = a.intensity; c.floorY = a.floorY
            case .spring:
                guard let mode = SpringFollow.Mode(rawValue:a.shape), Self.unique([a.target,a.switchTo]),
                      StudioSuite.integer(a.from,0...20_736_000), StudioSuite.integer(a.to,0...20_736_000),
                      a.to > a.from, a.to-a.from <= 600, let delay = Int(exactly:a.rotate),
                      SpringFollow.Settings.valid(mode:mode,delay:delay,gain:a.intensity,mass:a.value,
                                                  stiffness:a.stiffness,damping:a.moveY,wind:a.x,gravity:a.y) else { return nil }
                guard let gusts = Self.parseGusts(a.text),
                      SpringFollow.Gust.valid(gusts,first:Int(a.from),last:Int(a.to),mode:mode,
                                              stiffness:a.stiffness,wind:a.x) else { return nil }
                springMode = mode; springGusts = gusts; c.text = a.text
                c.switchTo = a.switchTo; c.shape = a.shape; c.from = a.from; c.to = a.to
                c.rotate = a.rotate; c.intensity = a.intensity; c.value = a.value; c.stiffness = a.stiffness
                c.moveY = a.moveY; c.x = a.x; c.y = a.y
            case .rigid:
                guard let link = RigidStage.Link(rawValue:a.shape),
                      ["","roll"].contains(a.hint),
                      ["","floor","open"].contains(a.side) else { return nil }
                rigidBoundary = RigidStage.Boundary(rawValue:a.side) ?? .closed
                c.hint = a.hint; c.side = a.side
                names = [a.target] + (a.switchTo.isEmpty ? [] : StudioSuite.names(a.switchTo))
                let parts = a.text.split(separator:" ",omittingEmptySubsequences:false)
                guard (1...12).contains(names.count), names.count == parts.count,
                      StudioSuite.names(a.target).count == 1, Self.unique(names),
                      StudioSuite.integer(a.from,0...20_736_000), StudioSuite.integer(a.to,0...20_736_000),
                      a.to > a.from, a.to-a.from <= 600, abs(a.x) <= 4096, abs(a.y) <= 4096,
                      (0...1).contains(a.value), (0...1).contains(a.moveX) else { return nil }
                for part in parts {
                    guard let item = Collider(part), !item.explicitSpin || a.hint == "roll" else { return nil }
                    colliders.append(item)
                }
                guard colliders.contains(where:{ $0.mass > 0 }),colliders.filter(\.followsKeys).count <= 1,
                      link == .free || (colliders.count >= 2 && colliders.prefix(2).contains(where:{ $0.mass > 0 }) &&
                                        !colliders.contains(where:\.followsKeys))
                else { return nil }
                rigidLink = link; c.shape = a.shape
                c.switchTo = a.switchTo; c.text = a.text; c.from = a.from; c.to = a.to
                c.x = a.x; c.y = a.y; c.value = a.value; c.moveX = a.moveX
            case .follow,.editFollow:
                guard StudioSuite.validName(a.switchTo), a.switchTo != a.target, StudioSuite.integer(a.value,0...16383),
                      time.contains(a.from),
                      ["fixed","tangent","bend"].contains(a.shape), abs(a.rotate) <= 360, a.shape != "fixed" || a.rotate == 0,
                      abs(a.moveY) <= 16384 else { return nil }
                c.switchTo = a.switchTo; c.value = a.value; c.from = a.from
                c.shape = a.shape; c.rotate = a.rotate; c.moveY = a.moveY
                if kind == .follow {
                    guard time.contains(a.to), a.from < a.to, abs(a.x) <= 100, abs(a.y) <= 100 else { return nil }
                    c.to = a.to; c.x = a.x; c.y = a.y
                }
            case .progress,.dropProgress,.dropCageKey:
                guard time.contains(a.from) else { return nil }
                c.from = a.from
                if kind == .progress {
                    guard abs(a.value) <= 100 else { return nil }
                    c.value = a.value
                }
            case .unfollow,.unmask,.removeCage,.removeGroup,.stopCycle: break
            case .mask:
                if StudioDynamics.isMaskRevision(a) {
                    var local = [a.target,a.switchTo]
                    if a.shape == "plate" {
                        guard let angle = Int(exactly:a.rotate),
                              MaskStackEdit.PupilPlateRegistration.rotations.contains(angle),
                              MaskStackEdit.PupilPlateRegistration.Reflection(rawValue:a.hint) != nil else { return nil }
                        c.rotate = a.rotate; c.hint = a.hint
                    } else if a.shape == "plate_offset" {
                        guard MaskStackEdit.validPupilPlateOffset(Vec2(a.moveX,a.moveY)) else { return nil }
                        c.moveX = a.moveX; c.moveY = a.moveY
                    } else if a.shape == "strength" {
                        guard (0...1).contains(a.opacity) else { return nil }
                        c.opacity = a.opacity
                    } else {
                        local.append(a.text)
                        c.text = a.text
                    }
                    guard Self.unique(local), local.allSatisfy({ StudioSuite.names($0) == [$0] }) else { return nil }
                    c.shape = a.shape; c.switchTo = a.switchTo
                    break
                }
                let sources = StudioSuite.names(a.switchTo)
                let tokens = a.text.split(separator:" ",omittingEmptySubsequences:false)
                guard (1...MaskStencil.limit).contains(sources.count), tokens.count == sources.count,
                      Self.unique([a.target] + sources) else { return nil }
                for (name,word) in zip(sources,tokens) {
                    let v = word.split(separator:":",omittingEmptySubsequences:false)
                    let options = v.dropFirst(3).map(String.init)
                    let validOptions = [[],["fill"],["expand"],["fill","expand"],["composite"],["composite","expand"]]
                    guard v.count >= 3, validOptions.contains(options),
                          let op = MaskStencil.Operation(rawValue:String(v[0])),
                          v[1] == "normal" || v[1] == "invert", v[2].utf8.count <= 20,
                          v[2].utf8.allSatisfy({ $0 == 46 || (48...57).contains($0) }),
                          let opacity = Double(v[2]), (0...1).contains(opacity) else { return nil }
                    mattes.append(Matte(name:name,operation:op,inverted:v[1] == "invert",opacity:opacity,
                                        excludeStrokes:options.contains("fill"),expandPixel:options.contains("expand"),
                                        composited:options.contains("composite")))
                }
                c.switchTo = a.switchTo; c.text = a.text
            case .cage:
                guard time.contains(a.from), StudioSuite.integer(a.x,1...16), StudioSuite.integer(a.y,1...16),
                      StudioSuite.integer(a.value,0...511), abs(a.moveX) <= 100_000, abs(a.moveY) <= 100_000,
                      a.hold == 0 || a.hold == 1, ["keep","bind","unbind"].contains(a.shape) else { return nil }
                if a.shape == "bind" {
                    guard StudioSuite.validName(a.switchTo) else { return nil }
                    c.switchTo = a.switchTo
                }
                c.shape = a.shape; c.from = a.from; c.x = a.x; c.y = a.y
                c.value = a.value; c.moveX = a.moveX; c.moveY = a.moveY; c.hold = a.hold
            case .split:
                guard StudioSuite.integer(a.from,0...1023), (0.01...0.98).contains(a.x),
                      (0.01...0.98).contains(a.y), a.x + a.y <= 0.99 else { return nil }
                c.from = a.from; c.x = a.x; c.y = a.y
            case .rebind:
                guard StudioSuite.integer(a.from,0...511), abs(a.x) <= 1e6, abs(a.y) <= 1e6 else { return nil }
                c.from = a.from; c.x = a.x; c.y = a.y
            case .flip:
                guard StudioSuite.integer(a.from,0...511), StudioSuite.integer(a.to,0...511), a.from != a.to else { return nil }
                c.from = a.from; c.to = a.to
            case .curves:
                names = StudioSuite.names(a.switchTo)
                guard (1...16).contains(names.count), Set(names).count == names.count, names.allSatisfy(Self.channel) else { return nil }
                c.switchTo = a.switchTo
            case .transform,.handles:
                guard time.contains(a.from), time.contains(a.to), a.from <= a.to else { return nil }
                if kind == .transform {
                    if ["snapFrames","removeRedundant"].contains(a.shape) {
                        guard a.x == 0,a.y == 1,a.moveX == 1,a.moveY == 0 else { return nil }
                        c.shape = a.shape
                    } else if a.shape == "smoothValues" {
                        guard a.x == 0,a.y == 1,a.moveX > 0,a.moveX <= 1,a.moveY == 0 else { return nil }
                        c.shape = a.shape
                    } else {
                        guard a.shape.isEmpty, abs(a.x) <= 86400, (0.01...100).contains(a.y), abs(a.moveX) <= 100, abs(a.moveY) <= 1e6,
                              a.x != 0 || a.y != 1 || a.moveX != 1 || a.moveY != 0 else { return nil }
                    }
                } else {
                    guard (0...1).contains(a.x), (0...1).contains(a.moveX), (-1...2).contains(a.y),
                          (-1...2).contains(a.moveY) else { return nil }
                }
                c.from = a.from; c.to = a.to; c.x = a.x; c.y = a.y; c.moveX = a.moveX; c.moveY = a.moveY
            case .holdFrames:
                let limit = CurveStudio.holdFrameLimit
                guard StudioSuite.integer(a.from,0...limit), StudioSuite.integer(a.to,1...limit),
                      a.from < a.to, StudioSuite.integer(a.value,1...limit),
                      StudioSuite.integer(a.x,0...limit), a.x < a.value else { return nil }
                c.from = a.from; c.to = a.to; c.value = a.value; c.x = a.x
            case .easeGroup,.values,.view:
                guard time.contains(a.from), time.contains(a.to), a.from <= a.to else { return nil }
                c.from = a.from; c.to = a.to
                if kind == .easeGroup {
                    c.shape = a.shape
                    switch SegmentMotion.Mode(rawValue:a.shape) {
                    case .neighborSmooth: segmentEdit = .neighborSmooth
                    case .customBounce:
                        guard let count = Int(exactly:a.value) else { return nil }
                        let effect = SegmentMotion.bounce(count:count,height:a.x)
                        guard effect.valid else { return nil }
                        segmentEdit = .rebound(effect); c.value = a.value; c.x = a.x
                    case .customElastic:
                        guard ["forward","reverse"].contains(a.hint) else { return nil }
                        let effect = SegmentMotion.elastic(amplitude:a.value,reverse:a.hint == "reverse")
                        guard effect.valid else { return nil }
                        segmentEdit = .rebound(effect); c.value = a.value; c.hint = a.hint
                    case .stagger:
                        guard let steps = Int(exactly:a.value),
                              steps == 1 || SegmentMotion.staggerSteps.contains(steps) else { return nil }
                        segmentEdit = .stagger(steps:steps); c.value = a.value
                    case .rangeCycle:
                        guard a.x >= 0, a.y-a.x >= 0.000001, a.y <= a.from else { return nil }
                        segmentEdit = .rangeCycle(from:a.x,to:a.y); c.x = a.x; c.y = a.y
                    case .customNoise:
                        guard let seed = Int(exactly:a.value),
                              SegmentMotion.noise(amplitude:a.x,frequency:a.y,seed:seed).valid else { return nil }
                        segmentEdit = .customNoise(amplitude:a.x,frequency:a.y,seed:seed)
                        c.x = a.x; c.y = a.y; c.value = a.value
                    case nil where a.shape == "clearRebound": segmentEdit = .rebound(nil)
                    case nil:
                        guard let mode = Easing(rawValue:a.shape) else { return nil }
                        ease = mode
                    }
                } else if kind == .values {
                    guard a.value.isFinite else { return nil }
                    c.value = a.value
                } else {
                    guard let mode = CurveDeck.Scale(rawValue:a.shape) else { return nil }
                    let list = StudioSuite.names(a.switchTo)
                    guard (1...16).contains(list.count) else { return nil }
                    for entry in list {
                        guard let n = Int(entry), String(n) == entry, CurveStudio.palette.indices.contains(n) else { return nil }
                        colors.append(n)
                    }
                    scale = mode; c.shape = a.shape; c.switchTo = a.switchTo
                }
            case .cycle:
                guard let m = ActionInstance.CycleMode(rawValue:a.shape), ["forward","reverse"].contains(a.hint),
                      (0.125...8).contains(a.value), (0...1).contains(a.from) else { return nil }
                mode = m; c.shape = a.shape; c.hint = a.hint; c.value = a.value; c.from = a.from
            case .reflect:
                names = StudioSuite.names(a.switchTo)
                let validTime = a.hint == "singleFrame"
                    ? (0...999_999).contains(a.from) && Int(exactly:a.from) != nil
                    : a.hint.isEmpty && time.contains(a.from)
                if a.hint == "singleFrame" {
                    guard ["","localX","localY"].contains(a.text) else { return nil }
                    c.text = a.text
                }
                c.hint = a.hint
                guard validTime, let m = PoseReflectEdit.Mode(rawValue:a.shape),
                      (2...64).contains(names.count), names.count.isMultiple(of:2),
                      Self.unique([a.target] + names) else { return nil }
                reflection = m; c.shape = a.shape; c.from = a.from; c.switchTo = a.switchTo
            case .tint,.resetTint:
                guard let s = TraceAppearance.Side(rawValue:a.target) else { return nil }
                side = s
                if kind == .tint {
                    guard StudioSuite.color(a.color), (0...1).contains(a.value) else { return nil }
                    c.color = a.color; c.value = a.value
                }
            }
            guard a == c else { return nil }
        }
    }
    func valid(_ a: ActionSpec) -> Bool { Arguments(self,a) != nil }
}
