import Foundation

/// A drawing vocabulary for the text director. Expand once into normal editable
/// paths so saved takes do not depend on a seed, future brush changes or a model.
enum DirectorSetDrawing {
    typealias Piece = DirectorScenery.Piece
    // Stage units per unit of height for the parallel light on level paving.
    static let groundSlope=Vec2(0.74,0.25)
    static let instructions = """

    OPTIONAL PERSPECTIVE PAINT for original sets. For architecture or landscapes prefer a shared layout and compose individual planes with paint. Keep bespoke story silhouettes in paths. Choose only elements actually in this location. Example top-level field:
    "layout":{"vanish":1350,"horizon":600,"shadow":"101A38","air":"568BC4","light":"FFF4D2","accent":"FF914C","seed":28}
    Match the palette to this beat. Vanish x 0..1920, horizon y 380..680, optional integer seed. Set layout.lightX (integer -100..2020) to the horizontal position of the distant light. If omitted, the largest far glow sets the light, otherwise the sky is lit from the centre. Set layout.wetness (0 matte to 100 rain-slick) to control paving reflections. The engine casts character shadows on paving in directional light and reflects boots on wet paving. Leave actors, their shadows and shoe reflections out of the background. Without it rain or a reflected arcade implies wet stone. For dry ground omit reflection and shimmer. On any named piece replace paths with e.g. "paint":{"kind":"arcade","x":2020,"y":800,"size":720}. May add paths over it (lights index your paths). Painter order, exact landmark and depths still apply. With layout use 3–16 pieces, max 40 contours per piece and 320 total after expansion. Approximate costs:
    far: sky (21, clear costs 5), ridge (8, y crest baseline, size relief), town (35, y base, size building height, roofs "gables" for receding tiled streets or "towers" for a tall skyline).
    Choose paint.clouds on sky for the story, e.g. "paint":{"kind":"sky","clouds":"veil","rise":24}. Use "cumulus" for sunlit billows, "storm" for a dark ceiling, "veil" for high thin streaks or "clear" for open sky. Omit clouds to infer storm with rain or cumulus otherwise. Use layout.accent for the horizon hue. Optional size controls cloud height, rise for wind shear (negative drifts left, positive right, 0 holds still, omit to follow rain).
    Landscape brushes for any depth: pine (33, x,y root, size height, rise signed sideways lean), pagoda (up to 39, x,y base, size height, tiers 2..7), lake (35, y waterline, reflects the last ridge by default or name a previous ridge in source). Mid and near pines of size 160+ sway with rain drift or, in dry weather, cloud drift. Set rise on the pine for its resting lean. A wash, sun or other custom shape can be its own paths piece. Set field:"vertical" on a light to span the exact contour height.
    mid: paving (37, horizon<y<840), arcade (36, x,y near outside foot, y>horizon, x at least 320 from vanish on either side, size height), rail (y base, size height, metal by default, use stone:true for a stone balustrade, size 48..240), eave (26, y from top to lower edge at left, usually 90..275, rise signed change at right), clock (22, x,y centre, size radius, minute 0..719 since twelve), lamp (14–18, x,y lit centre, size half-width 20..34 for an ordinary background pendant, 62..84 for a landmark), beacon (5, distant light point near horizon, x,y centre, size 8..24 diameter, independent of landmark, optional watch and ignite), glow (1, x,y centre, size radius, own layer opacity 20–65).
    For a view into an indoor theatre use a single far auditorium (40 paths, x aisle, tint seat upholstery, trim brass details, no sky or town). Its balcony already includes a curved brass rail. For lit wall sconces set "sconces":true inside auditorium.paint. Keep this rail above the seats. A separate rail crosses the stalls. A lamp hangs from a long overhead cord, use it only for a real pendant. For actual stages, halls and prosceniums use curtain (mid or near, 38 paths, two gathered wings and a valance, x opening centre, y hem height, size 420–840 half opening, tint the cloth, trim the cord). Open-air stages can show distant scenery between the wings. For a wooden deck use boards:true on paving and tint the wood. Use neither for ordinary stone.
    For railway platforms, place mid tracks (rails and overhead line, optional x for first pole) before paving. Only for an actual visible car add mid train after tracks and before paving. For a visible ferry add mid ferry after lake and before paving. train and ferry take x (centre at rest), size (560..1100, half the length of a train car or full length of a ferry), tint (body colour), optional trim (train stripe or ferry funnel colour), optional travel with action arrive, depart or pass, direction left or right, first and optional last (one-based local shot numbers). Omit travel if stationary.
    near: shimmer (20, moving glints, x aligned to light, y start on paving or water, size width), rain (32, one animated curtain, opacity 25–50, rise horizontal drift per 100 down, optional y first wet ground for splashes), or custom framing paths. For wet surfaces add {"name":"wet stone","depth":"mid","opacity":45,"paint":{"kind":"reflection","source":"exact earlier arcade name"}} (13 paths) after the arcade. Rain breaks the window reflections into moving ripples. glow and shimmer can take source naming an earlier lamp to align automatically. Integers x -100..2020, y 0..1080, size 8..1100, rise -500..500. Optional paint.tint overrides local colour. Only train, ferry, curtain and auditorium use trim. Omit it on all other brushes. Only town takes roofs ("gables" or "towers"). Omit layout for fully freehand sets.
    """

    // A brush commission gives the model one composition task. Sending
    // both the full contour grammar and every brush rule made GLM spend
    // its entire drawing budget before it could return a scene.
    static let brushCommission = """
    PERSPECTIVE PAINT. 为当前地点设计原创动画背景。只返回一个短 JSON，用画笔参数交给本机作画。无需计算轮廓、节点数、采样格或阴影，勿输出 paths、人物、文字或解释。只设计地点，角色、表演和镜头由别的步骤负责。优先组合下列笔刷。仅当必需的主要物件外形无法用笔刷表达时，才回 {"custom":true} 申请自由绘制。
    从此地点的剧情和镜头决定构图。角色注视、认出、等待的固定景物优先当主景，放在角色视线前方的留白里。其余形体退后，降低反差，给表情近景留干净背景。不要照搬笔刷清单，不添加与事件无关的醒目物件。本机按 paint 参数绘制山体与雾、风、玻璃反光、灯光和投影。
    顶层只填 background（底色）、layout、pieces。颜色均为六位十六进制，沿用分镜色板时可保留开头的 #。layout 含 vanish（消失点 x 0–1920）、horizon（地平线 y 380–680）、shadow、air、light、accent（天际色）、lightX（远光 x，-100–2020）、可选 wetness（地面湿度 0–100，雨后可用 65–90）、seed（整数）。已经入夜时在 layout 写 "night":true，air 取夜空环境色，light 只给灯火与窗光。日落、晚霞或黄昏省略 night。
    pieces 按远中近顺序，三种深度都要清楚可见，宜用 6–9 件。展开后总计最多 320 条轮廓，town、pine、arcade、paving、rail、train、rain 每件按 40 条预留。画面合成后远、中景各至少占画幅约 6%，近景约 2% 以上。透明碎光、雨丝或小光点单独作为一层景深常常太弱。水边有大块中景 lake 时，优先把演员脚下的 paving 放在 near，排在 lake、水上交通及 mid 栏杆之后，地面上缘和水线之间留出能看清的水域。薄栏杆、窄树梢、雨丝、shimmer 或 glow 都不能单独构成 near。广场或廊下同一层石地只用一次 paving，放在有足够面积的 mid 建筑之后，可作 near。已有一整片地面时不要再叠第二块，也不要为补足面积添加屋檐。每件格式 {"name":"独立名称","depth":"far","paint":{"kind":"笔刷名"}}。从中景中选一件有辨识度的地标，只在该件上加 "landmark":true，与 name、depth 和 paint 并列，depth 必须是 "mid"。每件都有 depth，名称不可重复。画面 1920×1080，向下为正，用整数。地标在合成后应露出多块明暗面，避开演员头脸和近景遮挡。地面要覆盖所给站位的 y=880。按剧情选笔刷，省略无关参数。paint 中 x 为 -100 至 2020，y 为 0 至 1080，size 为 8 至 1100，rise 为 -500 至 500。可用 paint.tint 指定局部色。trim 只给 train、ferry、curtain、auditorium、entrance 或 workshop，其余笔刷省略 trim。可选参数不适用就省略。
    画面宽度由引擎决定。lake、paving、tracks、eave、auditorium、rain 覆盖画幅，省略 size。所有笔刷都不填画布宽 1920 作为 size。
    far 远景 sky（paint.clouds 选 cumulus 积云、storm 雨云、veil 薄云、clear 无云，rise 正数右漂负数左漂，size 云高 16–150），ridge 山脉（y 山脚，size 山高）、town 城镇（y 底线，size 高度，仅在 town 的 paint 中按需要写 "roofs":"gables" 表示坡屋顶，或 "roofs":"towers" 表示高楼群，普通屋顶省略此项）。
    mid 中景 paving 地面（y 在地平线和 840 之间）、arcade 拱廊（x 可省略由引擎选远离消失点的画边，指定时距消失点至少 320，y 为地平线下的近端地面，size 高）、rail 栏杆（y 底杆，size 高，设在站台远端时 y 取 paving.y 减 14。石栏、石栏杆在 paint 内选 \"stone\":true，size 48–240。金属栏杆省略 stone，焊痕和刻痕只用金属栏杆）、clock 钟（仅剧情涉及时使用，x,y 中心，主景半径 size 96–140，minute 为从上一个十二点起算的分钟数 0–719）、lamp 吊灯（x,y 发光中心，size 半宽，做主景时用 62–84，普通中景吊灯用 20–34，挂在屋檐下，高于头顶，避开人物轮廓，paint.tint 指灯光颜色，默认用 layout.light，自带散光，无需另加 glow）、lake 水面（y 水线）。
    建筑门口用独立 mid 中景 entrance（玻璃双门、雨篷、扶手、台阶，球馆门口、校舍或公共建筑入口，size 高 440–780），成排工房或厂房窗户用 mid 中景 workshop（锯齿屋顶及四组窗格，河对岸 size 高 140–300）。二者 x 为中心，y 是建筑底边，放在 paving 或 lake 前面，地点标志可作 landmark。entrance 的宽约为高度的 2.3 倍，作地标时宜用 440–600，留出远景与地面。建筑自带门窗，省略 arcade，tint 墙面、trim 饰带。建筑的窗户逐扇亮起时，在该建筑 paint 内写 ignite 为第一组玻璃亮起的本场镜号，从右向左可加 reverse:true。不要用 beacon 代替能看清的窗户。
    室内剧场可选独立 far 远景 auditorium 观众厅（40 条，楼座、壁灯、空座椅和过道，不画观众，x 过道中心，tint 座椅，trim 饰带）。楼座自带黄铜栏板。若壁灯亮着，在观众厅的 paint 里写 "sconces":true，照明贴着墙柱。另画 rail 会拦在观众席前，lamp 代表有长吊线的悬灯，仅在确有该物件时用。远景跟随剧情，室内不要叠 sky、town 或 ridge。在室内剧院看向观众席时按远景 auditorium、中景台口和近景舞台地板构图。剧场、戏台等演出空间可选 curtain 台口帷幕（mid 或 near，x 为台口中心，y 下摆，size 开口半宽 420–840，tint 布色，trim 绳色，左右侧幕和顶幔共用一层）。露天演出场地的远景可从台口看出去。地面按材质设计，木舞台或木栈道用 paving 并在 paint 内写 boards:true、tint 木色，石地省略 boards。地点特有的形状优先。
    先从原文判断地点。铁路站台在中景单独画 tracks（铁轨、接触网，x 可定第一根电杆），听到火车但看不见时保留空轨道。只有看得见列车才另画 train。按 tracks、可选 train、paving 的顺序，paving.y 选 740–836，作为安全线边缘。rail 只代表栏杆。站台边缘有安全线，除非原文明确有栏杆，不要再放 rail 挡住上下车的位置。码头、渡口若看得见船，依次画 lake、ferry 渡轮、paving。水面和地面之间留至少 100 像素。交通工具和轨道各占一个 mid 层。停靠的车船或 tracks 可当主景。运动的车船另配固定地标。别用灯、拱窗代替剧情物件。
    train 和 ferry 的 paint 用 x 指定停靠时的车船中心，size 取 560–1100（train 表示建议的半节车长，近站台按车门高度放大，ferry 表示整船长度），tint 是车身或船壳的主色，trim 是车身色带或船上烟囱的颜色，都用六位十六进制。按原文分别保留主色与局部颜色。y 自动对准铁轨或水面。若本场看得到运动，再在 paint 内写 travel 对象。action 选 arrive 进站或靠岸、depart 驶离、pass 从画外驶过全幅。direction 选 left 或 right 表示行驶方向。first、last 两个整数分别写运动开始、结束的本场镜号，从 1 起，可相同，横跨切镜也只写一次。判断运动从哪一句开始。若开篇已经是车船离开后的情景，即使分镜提到刚走的末班车，也只画空的轨道或水面。回忆里或只有声音的车船不画。静止停靠省略 travel。
    原文明写人物正看成排窗户，在该 entrance 或 workshop 的 paint 内用 watch 指定注视镜号数组。还可注视主钟、吊灯或远处的光点。其余注视直接画出原文对象，省略 watch。不要用额外的灯暗示声源、方向或车船。看不清灯具的遥远光点用 beacon，能看清悬吊灯具才用 lamp。beacon 用单独一层 far 或 mid，在绘制列表中排在远山之后，x,y 是光心，靠近地平线且避开遮挡，水面远灯要在水线上方留出光心的半径，size 为亮芯直径 8–24，tint 为灯色。光点很小，不能当 landmark，请另选有大块明暗面的中景地标，例如 lake 水面。人物注视远灯时可在 beacon 内写 watch。
    仅当剧情中有独立灯具从暗到亮，在一件 lamp 或 beacon 的 paint 内写 ignite，值为亮起时的“本场第几镜”整数，从 1 起。一直亮着的灯省略 ignite。湿地上若画灯的倒影，用 shimmer 指向这盏灯，亮度会同步。
    near 近景 eave 屋檐（y 是左下沿距画面顶端的高度，宜 90 至 275，不能填画布高，rise 右侧高差）、rain 雨幕（rise 风向）、shimmer 水面或湿地碎光（x,y 起点，size 取碎光宽 60–520，映照灯具时写 paint.source 为前面那件 lamp 或 beacon 的完整名称，本机跟随灯位）。pine 松树（x,y 根部，size 高，rise 为树梢相对树根的水平偏移，中近景高度 160 以上随雨幕风向摆动，无雨时随云）、pagoda 塔（x,y 根部，size 高，tiers 层数 2–7）、glow 光晕（x,y 中心，size 半径）可选任意深度。雨幕、碎光和光晕可在该件用 opacity 25–60。
    """

    static func brushBrief(system:String,input:String) -> String? {
        // Preserve focus instructions, correction requests and unstyled art.
        guard system==DirectorScenery.instructions+"\n"+DirectorScenery.productionInstructions,
              input.hasSuffix(instructions) else { return nil }
        return String(input.dropLast(instructions.count))
    }

    // The board passes #RRGGBB swatches to the painter, while paths
    // carry RRGGBB tokens. Only a single leading hash on a valid RGB
    // swatch is notation. Leave every malformed value for validation.
    private static func brushRGB(_ text:String) -> String {
        guard text.utf8.count==7,text.first=="#",DirectorCelPaint.rgb(text) != nil else { return text }
        return String(text.dropFirst())
    }

    private enum Keys:String,CodingKey { case layout, pieces, landmark }
    /// Available only while expanding a new native set requested by
    /// the director. Saved art has no layout and never passes through it.
    struct FixtureSpace:Sendable {
        static let key=CodingUserInfoKey(rawValue:"animuse.fixtureSpace")!
        fileprivate let marks:[Int]
        fileprivate let lamp,clock:Bool

        init?(board:DirectorBoard,places:[String],location:String,marks:[Int]?) {
            guard (1...2).contains(board.cast.count),board.originalLook?.style != nil,
                  places.count==board.shots.count,let marks,!marks.isEmpty,
                  marks.allSatisfy({ (0...100).contains($0) }) else { return nil }
            let lenses=places.indices.filter { places[$0]==location }.compactMap {
                DirectorBoard.DetailLens(rawValue:board.shots[$0].lens)
            }
            lamp=lenses.contains(.lamp) || lenses.contains(.fixture)
            clock=lenses.contains(.dial) || lenses.contains(.fixture)
            self.marks=marks.map { Int((Double($0)*19.2).rounded()) }
        }

        func fittedX(_ x:Int,radius:Int,isClock:Bool) -> Int {
            guard isClock ? clock : lamp else { return x }
            // Leave a 16:9 field around the pane/dial at the widest
            // exposure of the push. The final camera measures actual
            // sleeves, glass and head after the actor has been posed.
            let height=Double(radius)*(isClock ? 1.62 : 1.78)
            let zoom=min(14,(isClock ? 645 : 485)/height)
            let half=Int(ceil(960/(0.96*zoom)))
            let margin=Int(ceil(132/zoom))
            let edge=half-margin
            let clearance=half+132-margin
            // Do not flip the recorded eyeline. Intersect the intervals
            // on the chosen side of every actor mark, including travel.
            var lower=edge,upper=1920-edge
            for centre in marks {
                if x<centre { upper=min(upper,centre-clearance) }
                else { lower=max(lower,centre+clearance) }
            }
            guard lower<=upper else { return x }
            return max(lower,min(upper,x))
        }
    }

    // Preserve the side of a secondary pendant and the link to wet
    // pavement. The station canopy sets the lowest visible attachment.
    // The model can still choose a prominent fixture, foreground object
    // or an insert, all of which retain their own projection rules.
    private static func hangPendant(_ b:inout Brush,at marks:[Int],under roof:Brush?) -> Bool {
        let x=b.x ?? 1400,y=b.y ?? 320
        guard (40...1880).contains(x),!marks.isEmpty else { return false }
        let r=b.size ?? 28
        // Compress only the large end of a background fitting's range.
        let radius=r<=32 ? r : min(37,32+(r-32)/10)
        guard radius>=16 else { return false }
        let extent=radius*14/10+2,margin=extent+119
        let span=marks.reduce((extent,1920-extent)) { range,point in
            x<point ? (range.0,min(range.1,point-margin)) : (max(range.0,point+margin),range.1)
        }
        let horizontal=span.0<=span.1 ? min(span.1,max(span.0,x)) : x
        // Keep the story's initial place. If the fitting cannot clear a
        // moving silhouette there, a short cord can pass over it instead.
        let mount=abs(horizontal-x)<=200 ? horizontal : x
        var cap=0
        if let roof {
            let rise=roof.rise ?? -130
            let end=mount+(rise<0 ? -extent : extent)
            cap=max(0,(roof.y ?? 240)+end*rise/1920)
        }
        let bottom=marks.contains(where:{ abs(mount-$0)<margin }) ? 311 : 440
        let minimum=cap+radius*8/5+10
        let centre=max(minimum,min(bottom-extent,y))
        guard centre+extent<840 else { return false }
        b.x=mount;b.y=centre;b.size=radius
        return true
    }

    private struct Layout:Decodable {
        let vanish,horizon:Int
        var shadow,air,light,accent:String
        var seed,lightX,wetness:Int?
        var night:Bool?
    }
    private struct Mark:Decodable {
        let kind:Piece.Surface.Kind
        let x:Int
        let y:Int?
        let trace:[Int]
        let branches:[[Int]]?
    }
    private struct Brush:Decodable {
        enum Kind:String,Decodable,CaseIterable { case sky,ridge,pine,pagoda,lake,town,paving,arcade,entrance,workshop,reflection,rail,eave,curtain,auditorium,clock,lamp,beacon,glow,shimmer,rain,tracks,train,ferry }
        let kind:Kind
        var x,y,size,rise,minute,tiers,opacity,ignite:Int?
        var watch:[Int]?
        var ticks:[Piece.Tick]?
        var overhead:Bool?
        var mark:Mark?
        var tint,trim,source:String?
        var stone,boards,sconces,reverse:Bool?
        var travel:Piece.Transit.Travel?
        var clouds:Clouds?
        enum Roofs:String,Decodable { case gables,towers }
        var roofs:Roofs?
    }
    /// Keep only constraints for the rejected field. Never quote the
    /// previous reply, the name of the piece or its old array position
    /// in a later correction. The artist may reorder or replace planes.
    struct BrushCorrections {
        private var rules=[String]()
        private static let trim="paint.trim 只用于 train、ferry、curtain、auditorium、entrance 或 workshop，其余笔刷省略 trim，局部颜色用 tint。"

        private static let dimensions="paint.size 仅适用于有宽度、半径或高度的笔刷，取 8 至 1100 的整数。lake、paving、tracks 和 eave 省略 size。"
        fileprivate static func rule(_ field:String) -> String? {
            switch field {
            case "kind": return "paint.kind 只用 "+Brush.Kind.allCases.map(\.rawValue).joined(separator:"、")+"。"
            case "clouds": return "只有 sky 使用 paint.clouds，取字符串 cumulus、storm、veil 或 clear。"
            case "roofs": return "只有 town 使用 paint.roofs，取字符串 gables 或 towers。"
            case "trim": return trim
            case "tint": return "paint.tint 只填六位十六进制色值，可带一个前缀 #。"
            case "watch": return "paint.watch 只用于角色看建筑窗户、主钟、吊灯或远光点，填镜号整数数组，其余注视省略。"
            case "ticks": return "只有主钟使用 paint.ticks，填由 shot、minutes 及可选 peak 整数组成的对象数组。"
            case "mark": return "paint.mark 是对象，kind 仅选 crack、weld 或 scratch，含 x 和 trace 整数数组。"
            case "source": return "paint.source 填前面一件景物的完整名称。"
            case "travel": return "paint.travel 用对象，action 取 arrive、depart 或 pass，direction 取 left 或 right，first 和可选 last 是正整数。"
            case "boards","stone","overhead","sconces","reverse": return "paint."+field+" 是布尔值，使用 true 或省略。"
            case "size": return dimensions
            case "x","y","rise","minute","tiers","opacity","ignite": return "paint."+field+" 只用整数。"
            default: return nil
            }
        }

        fileprivate static func field(_ error:DecodingError) -> String? {
            let path:[CodingKey]
            switch error {
            case .typeMismatch(_,let c),.valueNotFound(_,let c),.dataCorrupted(let c): path=c.codingPath
            case .keyNotFound(let key,let c): path=c.codingPath+[key]
            @unknown default: return nil
            }
            guard let i=path.firstIndex(where:{ $0.stringValue=="paint" }),i+1<path.count else { return nil }
            return path[i+1].stringValue
        }

        mutating func note(_ message:String) -> String {
            if message.contains("paint.size"),!rules.contains(Self.dimensions) { rules.append(Self.dimensions) }
            if message.contains("paint.trim"),!rules.contains(Self.trim) { rules.append(Self.trim) }
            let fields=["kind","clouds","roofs","tint","watch","ticks","mark","source","travel",
                        "boards","stone","overhead","sconces","reverse","x","y","size","rise","minute","tiers","opacity","ignite"]
            for field in fields where message.contains("paint."+field) {
                if let advice=Self.rule(field),message.hasSuffix(advice),!rules.contains(advice) {
                    rules.append(advice)
                }
            }
            // Every correction is a fresh request. Keep valid constraints
            // across retries without feeding an untrusted reply back into
            // the prompt. Numeric advice applies only to the failed pass.
            let mark="保留一件中景地标，在该件与 paint 并列写 \"depth\":\"mid\",\"landmark\":true。顶层及其余各件均省略 landmark。"
            let area="近景须有足够面积。已有宽阔中景建筑或水面时，可把角色脚下原有的一层 paving 放在 near，勿复制地面或添加无关道具。"
            if message.contains("中景标志") || message.contains("地标") || message.contains("实际可见远/中/近景格数") {
                if !rules.contains(mark) { rules.append(mark) }
            }
            var current=""
            if message.contains("中景标志"),let range=message.range(of:"当前约 "),
               let count=Int(message[range.upperBound...].prefix(while:{ $0.isNumber })) {
                if count>180 {
                    let scale=Int((100*sqrt(143.0/Double(count))).rounded())
                    current="当前地标过大。若笔刷有尺寸，在合法范围内将高度缩到本次约 \(scale)% 并保持底边。固定尺寸的笔刷调整布局及可见面积。"
                } else if count<12 {
                    current="当前地标被遮住或过小，优先让出周围空间，露出完整明暗面。保留剧情中物件的真实比例。"
                }
            }
            if let range=message.range(of:"实际可见远/中/近景格数 ") {
                let raw=message[range.upperBound...].prefix { $0.isNumber || $0=="/" }
                let values=raw.split(separator:"/").compactMap { Int($0) }
                if values.count==3,values[2]<8,!rules.contains(area) { rules.append(area) }
            }
            let previous=(rules+[current]).filter { !$0.isEmpty && !message.contains($0) }
            return previous.isEmpty ? "" : "\n保留已校正的笔刷约束。"+previous.joined()
        }
    }
    private struct Plane:Decodable {
        let piece:Piece
        var paint:Brush?
        let landmark:Bool
        private enum BrushName:String,CodingKey { case kind }
        private enum Keys:String,CodingKey { case paint,landmark }
        init(from decoder:Decoder) throws {
            piece=try Piece(from:decoder)
            let box=try decoder.container(keyedBy:Keys.self)
            var brush:Brush?
            do { brush=try box.decodeIfPresent(Brush.self,forKey:.paint) }
            catch let error as DecodingError {
                guard let name=BrushCorrections.field(error),let rule=BrushCorrections.rule(name) else { throw error }
                let index=(decoder.codingPath.last?.intValue).map { "第 \($0+1) 件" } ?? ""
                let kind=(try? box.nestedContainer(keyedBy:BrushName.self,forKey:.paint).decode(Brush.Kind.self,forKey:.kind))
                throw DirectionFailure("布景\(index) \(kind?.rawValue ?? "") 的 paint.\(name) 格式错误。"+rule)
            }
            if let tint=brush?.tint { brush?.tint=brushRGB(tint) }
            if let trim=brush?.trim { brush?.trim=brushRGB(trim) }
            paint=brush
            landmark=try box.decodeIfPresent(Bool.self,forKey:.landmark) ?? false
        }
    }
    // Both staging and ink use the same integer projection. A flat
    // screen-space offset would break the vanishing point, the rail
    // joint and the common sill of the reflected panes.
    private struct Facade {
        let v,h,x,y,height:Int
        func project(_ u:Int,_ elevation:Int) -> (x:Int,y:Int) {
            let scale=1000+u*5
            return (v+(x-v)*1000/scale,h+((y-h)*1000-height*elevation)/scale)
        }

        // Score segments across the whole head width. Include the
        // temples and the space in front of a turned nose. Farther
        // away than the outer margin the cost is exactly zero.
        func interference(at centre:Int,clear:inout Set<Int>) -> Int {
            var darkest=0,detail=0
            func overlap(_ u:Int,_ a:Int,_ w:Int,_ b:Int) -> Int {
                let p=project(u,a),q=project(w,b)
                let left=max(centre-92,min(p.x,q.x)),right=min(centre+92,max(p.x,q.x))
                guard left<=right else { return 0 }
                func ordinate(_ x:Int) -> Int { p.y+(q.y-p.y)*(x-p.x)/(q.x-p.x) }
                let y0=p.x==q.x ? p.y : ordinate(left)
                let y1=p.x==q.x ? q.y : ordinate(right)
                let dx=max(0,left-centre,centre-right)
                let dy=max(0,min(y0,y1)-413,413-max(y0,y1))
                return max(0,min(36,92-dx,98-dy))
            }
            func line(_ u:Int,_ a:Int,_ w:Int,_ b:Int,_ weight:Int) {
                let hit=overlap(u,a,w,b)*weight
                guard hit>0 else { return }
                darkest=max(darkest,hit)
                detail+=hit
            }
            line(0,0,0,1000,10)
            line(1050,0,1050,1000,10)
            for z in [1000,900,853,765,0] { line(0,z,1050,z,z==1000 ? 14 : 8) }
            for i in 0..<4 {
                let u=i*260
                line(u+24,88,u+24,490,9)
                line(u+24,490,u+56,663,9)
                line(u+56,663,u+130,722,9)
                line(u+130,722,u+204,663,9)
                line(u+204,663,u+236,490,9)
                line(u+236,490,u+236,88,9)
                line(u+32,88,u+228,88,7)
                // If the post, fan or transom runs into a head, a single
                // pane with a bevel on each jamb can carry the same arch.
                // Reserve it across all shots, including reverse turns.
                let fork=max(overlap(u+33,574,u+78,558),overlap(u+78,558,u+128,494),
                             overlap(u+128,494,u+176,558),overlap(u+176,558,u+227,574))
                if max(fork,overlap(u+128,88,u+128,702),
                       overlap(u+32,231,u+228,231),overlap(u+32,460,u+228,460))>0 {
                    clear.insert(i)
                }
            }
            return darkest+detail/6
        }
    }

    // The tracks cross the full canvas. A deep, receding station
    // hall cannot occupy the strip between the rails. Place a free
    // gallery on the opposite platform before fitting its openings.
    // A linked reflection or custom masonry already owns its footing.
    private static func oppositePlatform(_ planes:inout [Plane],horizon:Int) -> String? {
        let halls=planes.indices.filter { planes[$0].paint?.kind == .arcade }
        guard halls.count==1,let i=halls.first,var hall=planes[i].paint,
              let track=planes.firstIndex(where:{ $0.paint?.kind == .tracks }),
              planes[track].piece.depth == .mid,
              let paving=planes.first(where:{ $0.paint?.kind == .paving && $0.piece.foreground != true })?.paint else { return nil }
        let piece=planes[i].piece
        guard piece.depth == .mid,piece.foreground != true,piece.paths.isEmpty,
              piece.lights?.isEmpty != false,piece.cutouts?.isEmpty != false,
              !planes.contains(where:{ $0.paint?.source==piece.name }) else { return nil }
        let rail=(paving.y ?? horizon+114)-21
        let back=rail-min(62,max(36,(rail-horizon)/3))
        let floor=max(horizon+8,back-100)
        hall.y=min(hall.y ?? 805,floor)
        planes[i].paint=hall
        if i>track {
            let row=planes.remove(at:i)
            planes.insert(row,at:track)
        }
        return piece.name
    }

    private static func stageFacade(_ planes:inout [Plane],layout:Layout,space:FixtureSpace) -> (name:String,bays:Set<Int>)? {
        let galleries=planes.indices.filter { planes[$0].paint?.kind == .arcade }
        guard galleries.count==1,let i=galleries.first,var b=planes[i].paint else { return nil }
        let piece=planes[i].piece
        guard piece.depth == .mid,piece.foreground != true,piece.paths.isEmpty,
              piece.lights?.isEmpty != false,piece.cutouts?.isEmpty != false else { return nil }
        let v=layout.vanish,h=layout.horizon
        let x=b.x ?? (v>960 ? 0 : 1920),y=b.y ?? 805,height=b.size ?? 620
        // A narrow arcade near the vanishing point still specifies
        // which bank to use. Give it a drawable span on that same
        // bank, then try the ordinary tangent adjustments. Leave the
        // ambiguous centre and any custom paint to the director.
        guard (-300...2220).contains(x),abs(x-v)>=48,y>h,height>=240 else { return nil }
        let fit=abs(x-v)<320 ? v+(x<v ? -320 : 320) : x
        guard fit==x || (-100...2020).contains(fit) else { return nil }
        func cost(_ near:Int,_ size:Int) -> (penalty:Int,clear:Set<Int>) {
            let wall=Facade(v:v,h:h,x:near,y:y,height:size)
            var peak=0,sum=0,clear=Set<Int>()
            for mark in space.marks {
                let value=wall.interference(at:mark,clear:&clear)
                peak=max(peak,value)
                sum+=value
            }
            // Preserve the drawing when there is no tangent. Prefer
            // small changes and a readable opening over a squat wall.
            let change=abs(near-x)/3+abs(size-height)*(size<height ? 360 : 235)/height
            return (peak+sum/space.marks.count+change+clear.count*62,clear)
        }
        var best=cost(fit,height)
        if fit != x { b.x=fit }
        guard fit != x || best.penalty>0 else { return nil }
        for dx in stride(from:-168,through:168,by:24) {
            let near=fit+dx
            guard (-100...2020).contains(near),abs(near-v)>=320,(near<v)==(x<v) else { continue }
            for percent in stride(from:56,through:152,by:4) {
                let size=height*percent/100
                guard size>=min(360,height),size<=1100,y-size >= min(-300,y-height) else { continue }
                let option=cost(near,size)
                if option.penalty<best.penalty { best=option; b.x=near; b.size=size }
            }
        }
        planes[i].paint=b
        #if ANIMUSE_FILM_HOST
        if GLM54LiveTest.enabled,fit != x {
            print("Online arcade · same bank · \(abs(x-v)) to \(abs((b.x ?? fit)-v)) px")
        }
        #endif
        return (piece.name,best.clear)
    }

    // Resolve the ceiling and the suspended object together, before
    // painting the sky, the lamp spill or the dial's bevels. Moving the
    // finished drawing would strand every dependent reflection.
    private static let overheadLimit=869-500-72
    /// Keep fascia, rivets and trim above the actor's crown in both
    /// a wide and the subsequent singles. Use the same fitted line for
    /// the sky and every linked lamp. Leave explicitly drawn panels,
    /// attached surface work and hero fixtures in their own projection.
    private static func clearFascia(_ planes:inout [Plane],layout:Layout,landmark:String?,space:FixtureSpace) {
        guard !space.marks.isEmpty else { return }
        for i in planes.indices {
            let item=planes[i].piece
            guard var b=planes[i].paint,b.kind == .eave,item.depth != .far,
                  item.foreground != true || (b.y ?? 240)>=layout.horizon,
                  item.name != landmark,item.paths.isEmpty,
                  item.cutouts?.isEmpty != false,item.lights?.isEmpty != false,
                  (item.opacity ?? 100)>=90,b.mark==nil else { continue }
            let intercept=b.y ?? 240
            let slope=b.rise ?? -130
            let bound=slope<0 ? max(0,(space.marks.min() ?? 0)-136) :
                min(1920,(space.marks.max() ?? 1920)+136)
            let far=intercept+bound*slope/1920
            // Leave room for hair and slight movement over a 500-unit
            // actor. Keep parallel to the submitted line unless the far
            // edge would lose its beam entirely.
            guard far>298 else { continue }
            var rise=slope
            while rise != 0 {
                let y=298-bound*rise/1920
                if min(y,y+rise)>=92 { break }
                rise=rise*9/10
            }
            let newY=298-bound*rise/1920
            b.y=newY
            b.rise=rise
            planes[i].paint=b
            #if ANIMUSE_FILM_HOST
            if GLM54LiveTest.enabled {
                print("Online fascia · low edge \(far) to \(newY+bound*rise/1920) · rise \(slope) to \(rise)")
            }
            #endif
        }
    }

    private static func hangAboveEyes(_ planes:inout [Plane],landmark:String?,space:FixtureSpace) {
        guard let i=planes.firstIndex(where:{ $0.piece.name==landmark }),
              var b=planes[i].paint,b.overhead==true,b.watch?.isEmpty==false,
              b.kind == .lamp || b.kind == .clock else { return }
        let plate=planes[i].piece
        let clock=b.kind == .clock
        let proposed=b.size ?? (clock ? 96 : 68)
        guard plate.depth == .mid,plate.paths.isEmpty,plate.lights?.isEmpty != false,
              plate.cutouts?.isEmpty != false,
              (clock ? 72...166 : 44...128).contains(proposed) else { return }
        let roofs=planes.indices.filter { j in
            planes[j].paint?.kind == .eave && planes[j].piece.depth != .far &&
            (planes[j].piece.opacity ?? 100)>=90
        }
        // The solo floor is 869, the tallest native figure occupies
        // 500 units. Under the crown, keep at least 72 units of rise
        // even for a tall actor. Reserve enough roof for the near plane.
        let ceiling=overheadLimit
        let crown=clock ? 17 : 20
        let reserve=roofs.isEmpty ? 18 : 88
        // A dedicated dial shot supplies legibility. In the master
        // keep the housing below two thirds of a standing figure.
        let radius=min(proposed,(ceiling-reserve)*10/crown,clock && space.clock ? 104 : proposed)
        let requested=b.x ?? (clock ? 300 : 1400)
        let x=space.fittedX(requested,radius:radius,isClock:clock)
        let top=radius*crown/10
        let y=max(top+reserve,min(ceiling,b.y ?? ceiling))
        for j in roofs {
            guard var roof=planes[j].paint,planes[j].piece.paths.isEmpty,
                  planes[j].piece.cutouts?.isEmpty != false else { continue }
            let rise=roof.rise ?? -130
            let edge=x+(rise<0 ? -1 : 1)*radius*13/10
            let lower=roof.y ?? 240
            guard lower+edge*rise/1920>y-top-6 else { continue }
            // Slide parallel to the existing roof first. Limit its
            // slope only when a corner would leave the screen. The
            // farthest edge of the casing must clear the lowest rafter.
            var slope=rise
            while true {
                let h=y-top-6-edge*slope/1920
                if slope==0 || min(h,h+slope)>=58 {
                    roof.y=h
                    roof.rise=slope
                    break
                }
                slope=slope*9/10
            }
            planes[j].paint=roof
        }
        b.size=radius
        b.x=x
        b.y=y
        planes[i].paint=b
    }

    // The brush locates the bottom crossbar. Keep both bars in place
    // when only the post bases need to reach the lip of the platform.
    private struct Rail {
        let y,foot:Int
        private(set) var height:Int
        let stone:Bool

        // A horizontal bar passing behind the jaw reads as part of it.
        // Keep the feet and the deck fixed. If the entire bar cannot
        // clear the chin without crushing the posts, leave it alone.
        mutating func clearPortraits(_ marks:[Int]) {
            let margin=stone ? 10 : 0
            let goal=y-488-margin
            guard goal<height,goal>=max(48,height*2/3),
                  spans.contains(where:{ span in marks.contains { x in
                      x+88>=span.lowerBound && x-88<=span.upperBound
                  } }) else { return }
            height=goal
        }
        var wall:ClosedRange<Int>?

        // Windows onto a distant river. Leave room for both the
        // coping and the plinth. A metal handrail has one more bar.
        func riverWindow(water:Int,deck:Int) -> ClosedRange<Int>? {
            guard stone,wall==nil,deck>water,y+14>=water,foot<=deck+4 else { return nil }
            let above=(water+2,y-height-8)
            let through=(max(water+2,y-height+coping+8),foot-plinth-6)
            let span=through.1-through.0>above.1-above.0 ? through : above
            guard span.1-span.0>=45 else { return nil }
            return span.0...span.1
        }

        var shaft:Int { min(22,max(10,height/7)) }
        var coping:Int { min(26,max(11,height/6)) }
        var plinth:Int { min(32,max(12,height/5)) }
        var piers:[Int] {
            // Keep the whole cap on the exposed side of each arcade jamb.
            let pad=shaft+8
            return posts.compactMap { x in
                guard let span=spans.first(where:{ $0.contains(x) }) else { return nil }
                return max(span.lowerBound+pad,min(span.upperBound-pad,x+5))
            }
        }

        // Both ends of the platform may be exposed. Anchor the last post
        // against each jamb and keep the natural pitch towards the edges.
        var spans:[ClosedRange<Int>] {
            guard let wall else { return [-200...2120] }
            var sections=[ClosedRange<Int>]()
            if wall.lowerBound>=24 { sections.append(-200...wall.lowerBound) }
            if wall.upperBound<=1896 { sections.append(wall.upperBound...2120) }
            return sections
        }
        var posts:[Int] {
            guard let wall else { return (0..<16).map { $0*144-100 } }
            var result=[Int]()
            for span in spans {
                if span.upperBound==wall.lowerBound {
                    result += stride(from:span.upperBound-15,through:-14,by:-144).reversed()
                } else {
                    result += stride(from:span.lowerBound+5,through:1924,by:144)
                }
            }
            return result
        }

        init(_ brush:Brush,horizon:Int,deck:Int?=nil,behindActors:Bool=false) {
            stone=brush.stone==true
            let bar=brush.y ?? horizon+110
            let size=brush.size ?? 100
            let base=bar+14
            // The floor check probes the actor corridor from y=846.
            // A midground rail in front of that mark puts the boots
            // on a crossbar. Project its foot onto the far edge and
            // scale its height with the distance to the horizon.
            if behindActors,let deck,deck>horizon,deck<840,base>=846 {
                foot=deck+2
                y=foot-14
                height=max(36,size*(foot-horizon)/(base-horizon))
                return
            }
            y=bar
            height=size
            if let deck,deck>base,deck-base<=height/2 {
                foot=deck+2
            } else { foot=base }
        }
    }

    // The ground line for a solo standing rig is 869. Its back boot
    // and the far end of the contact shadow need a solid plane *behind*
    // that line. A lake covering the actor probes is not a landing.
    // Fit only a single new native deck. User contours, damaged surfaces
    // and stacked or translucent floors keep their stated geometry.
    private static func fitFooting(_ planes:inout [Plane],horizon:Int) throws {
        let decks=planes.indices.filter { planes[$0].paint?.kind == .paving && planes[$0].piece.foreground != true }
        guard decks.count==1,let i=decks.first,var brush=planes[i].paint,
              brush.mark==nil,planes[i].piece.paths.isEmpty,
              planes[i].piece.cutouts?.isEmpty != false,planes[i].piece.lights?.isEmpty != false,
              (planes[i].piece.opacity ?? 100)==100 else { return }
        let prior=brush.y ?? horizon+114
        let tracks=planes[..<i].contains { $0.paint?.kind == .tracks }
        let deck=min(prior,tracks ? 824 : 812)
        guard prior>deck,deck>horizon else { return }
        if let water=planes[..<i].last(where:{ $0.paint?.kind == .lake })?.paint,
           deck-(water.y ?? horizon+40)<64 {
            throw DirectionFailure("岸边缺少供演员站立的地面。请让水线比铺地上沿至少高 100 像素，铺地 y 取 740–812。")
        }
        brush.y=deck
        planes[i].paint=brush
        // A railing resting on that same sill belongs to the same
        // projection. Keep the height-to-distance ratio, including when
        // the rail was painted first and its foot will be overdrawn.
        for j in planes.indices where j != i {
            guard var rail=planes[j].paint,rail.kind == .rail,rail.mark==nil,
                  planes[j].piece.foreground != true,planes[j].piece.paths.isEmpty,
                  planes[j].piece.lights?.isEmpty != false,planes[j].piece.cutouts?.isEmpty != false,
                  let y=rail.y,abs(y+14-prior)<=26 else { continue }
            rail.y=deck-14
            rail.size=max(48,(rail.size ?? 100)*(deck-horizon)/(prior-horizon))
            planes[j].paint=rail
        }
        #if ANIMUSE_FILM_HOST
        if GLM54LiveTest.enabled {
            print("Online footing · requested \(prior) · projected \(deck) · reserve \(869-deck) px")
        }
        #endif
    }

    private static func limited(_ hue:String,_ ceiling:Int) -> String {
        guard let rgb=DirectorCelPaint.rgb(hue) else { return hue }
        let value=(54*rgb[0]+183*rgb[1]+19*rgb[2]+128)/256
        guard value>ceiling else { return hue }
        let scaled=rgb.map { ($0*ceiling+value/2)/value }
        return String(DirectorCelPaint.colour(scaled).dropFirst())
    }

    static func expand(_ decoder:Decoder) throws -> (pieces:[Piece],landmark:String?,nightAir:String?)? {
        let box=try decoder.container(keyedBy:Keys.self)
        guard var layout=try box.decodeIfPresent(Layout.self,forKey:.layout) else { return nil }
        layout.shadow=brushRGB(layout.shadow)
        layout.air=brushRGB(layout.air)
        layout.light=brushRGB(layout.light)
        layout.accent=brushRGB(layout.accent)
        func pigment(_ v:String) -> Bool { v.utf8.count==6 && DirectorCelPaint.rgb(v) != nil }
        // Use the same field names as the brush commission. Return
        // all offending layout fields while there is still a correction.
        var problems=[String]()
        if !(0...1920).contains(layout.vanish) { problems.append("layout.vanish 需要 0 至 1920 的整数") }
        if !(380...680).contains(layout.horizon) { problems.append("layout.horizon 需要 380 至 680 的整数") }
        if let x=layout.lightX,!(-100...2020).contains(x) { problems.append("layout.lightX 需要 -100 至 2020 的整数") }
        if let wet=layout.wetness,!(0...100).contains(wet) { problems.append("layout.wetness 需要 0 至 100 的整数") }
        let palette=[("shadow",layout.shadow),("air",layout.air),("light",layout.light),("accent",layout.accent)]
        for (field,value) in palette where !pigment(value) {
            problems.append("layout."+field+" 使用六位十六进制色值，可带一个前缀 #")
        }
        if !problems.isEmpty { throw DirectionFailure("布景 "+problems.joined(separator:"，")) }
        var rows=try box.nestedUnkeyedContainer(forKey:.pieces)
        // The sky glow may follow a brush in painter order. Collect only
        // the bounded input before painting. Lamps illuminate their own
        // pools and must not steer the mountains or the entire skyline.
        var landmark=try? box.decode(String.self,forKey:.landmark)
        var planes=[Plane]()
        while !rows.isAtEnd {
            guard planes.count<16 else { throw DirectionFailure("透视布景最多 16 层") }
            let plane=try rows.decode(Plane.self)
            // Sky clearance and the valley floor depend on later pieces.
            // Validate coordinates before using any of them in arithmetic.
            if let b=plane.paint {
                // Return all bad fields on this brush in one correction.
                // A set has just one more attempt, even with several errors.
                var issues=[String]()
                if let x=b.x,!(-100...2020).contains(x) { issues.append("paint.x 应在 -100 至 2020") }
                if let y=b.y,!(0...1080).contains(y) { issues.append("paint.y 应在 0 至 1080") }
                if let size=b.size,!(8...1100).contains(size) { issues.append("paint.size 应在 8 至 1100") }
                if let rise=b.rise,!(-500...500).contains(rise) { issues.append("paint.rise 应在 -500 至 500") }
                if let minute=b.minute,!(0...719).contains(minute) { issues.append("paint.minute 是 12 小时制钟面分钟数，应在 0 至 719") }
                if let tiers=b.tiers,!(2...7).contains(tiers) { issues.append("paint.tiers 应在 2 至 7") }
                if let trim=b.trim,(!pigment(trim) || ![Brush.Kind.ferry,.train,.curtain,.auditorium,.entrance,.workshop].contains(b.kind)) {
                    issues.append("paint.trim 仅用于列车色带、渡轮烟囱、幕绳、门窗建筑或观众厅饰带，使用六位十六进制")
                }
                if b.reverse != nil,(b.kind != .entrance && b.kind != .workshop || b.ignite==nil) {
                    issues.append("paint.reverse 仅用于逐窗亮灯的 entrance 或 workshop，可省略。")
                }
                if b.sconces==true && b.kind != .auditorium {
                    issues.append("sconces:true 仅用于 auditorium 楼座壁灯，放在观众厅的 paint 内")
                }
                if b.kind == .auditorium && (plane.piece.depth != .far || plane.piece.foreground==true) {
                    issues.append("观众厅 auditorium 只用于远景 far，不作前景")
                }
                if b.boards==true && (b.kind != .paving || b.mark != nil) {
                    issues.append("木板 boards:true 只用于 paving，石地裂痕另用普通铺地")
                }
                if let tint=b.tint,!pigment(tint) { issues.append("paint.tint 使用六位十六进制，可带一个前缀 #") }
                if b.roofs != nil,b.kind != .town { issues.append("paint.roofs 仅适用于 town") }
                if b.stone==true && (b.kind != .rail || b.mark != nil || !(48...240).contains(b.size ?? 100)) {
                    issues.append("石栏 stone:true 只配 rail，size 48–240；金属栏杆的痕迹不能画在石栏上")
                }
                if b.travel != nil,b.kind != .train && b.kind != .ferry {
                    issues.append("paint.travel 只属于 train 或 ferry")
                }
                if Piece.Transit.Kind(rawValue:b.kind.rawValue) != nil {
                    if plane.piece.depth != .mid || plane.piece.foreground==true ||
                        (plane.piece.opacity ?? 100) != 100 || !plane.piece.paths.isEmpty || plane.piece.lights?.isEmpty==false {
                        issues.append("tracks、train、ferry 分别单独放在不透明 mid 层，只用 paint")
                    }
                    if b.kind != .tracks,let width=b.size,width<560 {
                        issues.append("车船的 size 取 560 到 1100，train 表示半车长，ferry 表示整船长度")
                    }
                }
                if let m=b.mark {
                    if plane.piece.depth != .mid || plane.piece.foreground==true || (plane.piece.opacity ?? 100) != 100 ||
                       !plane.piece.paths.isEmpty || (m.kind == .crack ? b.kind != .paving : b.kind != .rail) {
                        issues.append("paint.mark 的 crack 只画在 mid paving，weld 和 scratch 只画在 mid rail，保持不透明")
                    }
                    if !(100...1820).contains(m.x) || !(4...9).contains(m.trace.count) ||
                        !m.trace.allSatisfy({ (-8...8).contains($0) }) {
                        issues.append("paint.mark 需要 x 横坐标 100 至 1820 和 trace 数组，4 至 9 个 -8 至 8 的整数")
                    }
                    if let branches=m.branches {
                        let valid=branches.count<=3 && branches.allSatisfy { b in
                            b.count==3 && (5...95).contains(b[0]) && (-22...22).contains(b[1]) &&
                                (-18...18).contains(b[2]) && abs(b[2])>=3
                        }
                        if !valid || m.kind != .crack {
                            issues.append("只有 crack 支持 paint.mark.branches，最多三条 [起点百分比 5 至 95, 横向 -22 至 22, 纵向 ±3 至 ±18]")
                        }
                    }
                }
                if !issues.isEmpty {
                    throw DirectionFailure("布景第 \(planes.count+1) 件 \(b.kind.rawValue) 的"+issues.joined(separator:"，"))
                }
            }
            planes.append(plane)
        }
        // Resolve the model's choice before drawing landmark hardware and
        // reflections. Persist the existing named reference so projects
        // reopen without either the temporary flag or a brush layout.
        let selected=planes.filter(\.landmark)
        if let mark=selected.first {
            let name=mark.piece.name.trimmingCharacters(in:.whitespacesAndNewlines)
            guard selected.count==1,mark.piece.depth == .mid,mark.piece.foreground != true,
                  !name.isEmpty,name.count<=48,name.rangeOfCharacter(from:.controlCharacters)==nil,
                  planes.filter({ $0.piece.name.trimmingCharacters(in:.whitespacesAndNewlines)==name }).count==1,
                  landmark==nil || landmark==name else {
                let issue:String
                if selected.count != 1 { issue="多件同时标记" }
                else if mark.piece.depth != .mid || mark.piece.foreground==true { issue="须为 mid 且省略 foreground" }
                else if name.isEmpty || name.count>48 || name.rangeOfCharacter(from:.controlCharacters) != nil { issue="名称需为 1 到 48 字" }
                else if planes.filter({ $0.piece.name.trimmingCharacters(in:.whitespacesAndNewlines)==name }).count != 1 { issue="名称与其他图层重复" }
                else { issue="顶层与图层选择不一致" }
                #if ANIMUSE_FILM_HOST
                if GLM54LiveTest.enabled { print("Online landmark conflict · \(issue)") }
                #endif
                throw DirectionFailure("地标标记有冲突（"+issue+"）。仅在一件名称唯一的 mid 中景图层上写 landmark:true，省略顶层 landmark。")
            }
            landmark=name
        }
        for row in planes {
            guard let brush=row.paint else { continue }
            if brush.kind == .entrance || brush.kind == .workshop {
                guard row.piece.depth == .mid,row.piece.foreground != true,row.piece.paths.isEmpty,
                      row.piece.lights?.isEmpty != false,row.piece.cutouts?.isEmpty != false,
                      (row.piece.opacity ?? 100)==100,(brush.ignite ?? 1)>0 else {
                    throw DirectionFailure("entrance 和 workshop 单独画在 mid 中景，使用不透明画面，省略 paths、lights、opacity。逐窗亮灯镜号 ignite 从 1 起。")
                }
                continue
            }
            if brush.kind == .beacon {
                guard row.piece.depth == .far || row.piece.depth == .mid,row.piece.name != landmark,
                      (8...24).contains(brush.size ?? 14),row.piece.paths.isEmpty,
                      row.piece.lights?.isEmpty != false,row.piece.cutouts?.isEmpty != false,
                      (row.piece.opacity ?? 100)==100,(brush.ignite ?? 1)>0 else {
                    throw DirectionFailure("远灯 beacon 参数不符，单独画在 far 或 mid，size 8–24，省略 opacity，另选 mid 地标。亮起镜号 ignite 从 1 开始")
                }
                continue
            }
            guard let shot=brush.ignite else { continue }
            guard shot>0,brush.kind == .lamp,row.piece.name==landmark,row.piece.depth == .mid,
                  (44...128).contains(brush.size ?? 68),row.piece.paths.isEmpty,row.piece.lights?.isEmpty != false,
                  row.piece.cutouts?.isEmpty != false,(row.piece.opacity ?? 100)==100 else {
                throw DirectionFailure("paint.ignite 只用于选作地标的中景 lamp，值为本场镜号，从 1 开始。主灯 size 62–84，省略 opacity")
            }
        }
        if decoder.userInfo[FixtureSpace.key] != nil {
            try Self.fitFooting(&planes,horizon:layout.horizon)
        }
        let opposite=Self.oppositePlatform(&planes,horizon:layout.horizon)
        var glazing:(name:String,bays:Set<Int>)?
        if let space=decoder.userInfo[FixtureSpace.key] as? FixtureSpace {
            clearFascia(&planes,layout:layout,landmark:landmark,space:space)
            hangAboveEyes(&planes,landmark:landmark,space:space)
            glazing=stageFacade(&planes,layout:layout,space:space)
        }
        if layout.lightX==nil {
            let suns=planes.compactMap { row -> Brush? in
                guard row.piece.depth == .far,let b=row.paint,b.kind == .glow,
                      b.source==nil,(-100...2020).contains(b.x ?? 1400) else { return nil }
                return b
            }
            if let sun=suns.max(by:{ ($0.size ?? 176)<($1.size ?? 176) }) {
                layout.lightX=sun.x ?? 1400
            }
        }
        let rain=planes.first { $0.paint?.kind == .rain }?.paint
        let wind=rain.map { $0.rise ?? -28 }
        // The pine's rise describes the permanent lean of its trunk.
        // Read the moving air from the weather, independent of layer order.
        let breeze=wind ?? planes.first { $0.paint?.kind == .sky && $0.paint?.clouds != .clear }?.paint?.rise
        let canopy=planes.last { $0.paint?.kind == .eave && $0.piece.depth != .far && ($0.piece.opacity ?? 100)>=90 }?.paint
        let decks=planes.filter { $0.paint?.kind == .paving && $0.piece.foreground != true }
        let paving=decks.first?.paint
        let track=planes.firstIndex { $0.paint?.kind == .tracks }
        let edge=paving?.y ?? layout.horizon+114
        let road=planes.firstIndex { $0.paint?.kind == .paving && $0.piece.foreground != true }
        var contacts=[String:Int]()
        var ferryWater=Set<String>()
        for (i,row) in planes.enumerated() {
            guard let b=row.paint,let kind=Piece.Transit.Kind(rawValue:b.kind.rawValue) else { continue }
            let contact:Int
            switch kind {
            case .tracks,.train:
                guard let track,let road,track<=i,i<road,edge>layout.horizon,edge<=840,
                      kind == .train ? i>track : i==track else {
                    throw DirectionFailure("站台需要按 tracks、可选 train、paving 顺序放置图层。轨道只画一次，paving.y 设在 740–836。")
                }
                contact=edge-21
            case .ferry:
                guard let waterPlane=planes[..<i].last(where:{ $0.paint?.kind == .lake }),
                      let lake=waterPlane.paint,road.map({ $0>i }) ?? true else {
                    throw DirectionFailure("先画 lake 水面，在水面上画 ferry，再画近处地面。")
                }
                ferryWater.insert(waterPlane.piece.name)
                let water=lake.y ?? layout.horizon+40
                let shore=road == nil ? 1060 : edge
                guard shore-water>=64 else {
                    throw DirectionFailure("渡轮需要可见水面，lake.y 要比地面 paving.y 小至少 100。")
                }
                contact=water+min(105,(shore-water)*2/5)
            }
            contacts[row.piece.name]=contact
        }
        if layout.wetness==nil {
            let water=planes.contains { $0.paint?.kind == .reflection }
            layout.wetness=rain != nil ? 94 : water ? 76 : 0
        }
        var result=[Piece](),sources=[String:Brush](),total=0
        var ridges=[String:MountainRange]()
        var distantShore:MountainRange?
        // Layout comes from the full brush list. The ground commonly
        // precedes its railing in painter order. Keep that order intact.
        // A single opaque deck can carry a nearby rail. Multiple levels,
        // custom contours and distant rails have no inferred contact.
        let deck:Int?
        if decks.count==1,let surface=decks.first?.piece,surface.depth == .mid || surface.depth == .near,
           (surface.opacity ?? 100)==100,surface.paths.isEmpty,surface.lights?.isEmpty != false {
            deck=paving?.y ?? layout.horizon+114
        } else { deck=nil }
        let pavedOnly=deck != nil && !planes.contains(where:{ $0.paint?.kind == .lake })
        let proscenium=planes.contains { $0.paint?.kind == .curtain }
        // A deck and an apron may be two planes of the same stage.
        // Keep the back edge of the first opaque deck for masonry.
        let theatreFloor=proscenium && !planes.contains(where:{ $0.paint?.kind == .lake }) &&
            decks.first?.piece.paths.isEmpty==true && (decks.first?.piece.opacity ?? 100)==100 &&
            decks.first?.piece.cutouts?.isEmpty != false
        // A distant sea behind the platform does not turn a station
        // into a bridge. Require the near sill to reach the paving and
        // keep water painted over (or cut out of) that surface open.
        func reachesLand(_ brush:Brush,_ ground:Int) -> Bool {
            guard ground>layout.horizon,decks.first?.piece.cutouts?.isEmpty != false else { return false }
            if pavedOnly { return true }
            let foot=(brush.y ?? 805)+(brush.size ?? 620)*48/1000
            guard foot>=ground-24,
                  let floor=planes.firstIndex(where:{ $0.paint?.kind == .paving && $0.piece.foreground != true })
            else { return false }
            return planes.indices.allSatisfy { i in
                let row=planes[i]
                guard row.paint?.kind == .lake else { return true }
                return i<floor && row.piece.depth != .near && row.piece.foreground != true &&
                    (row.paint?.y ?? layout.horizon+40)<ground
            }
        }
        let galleries=planes.filter { $0.paint?.kind == .arcade }
        var wall:(nearX:Int,nearY:Int,farX:Int,farY:Int)?
        if let deck,galleries.count==1,let row=galleries.first,let b=row.paint,reachesLand(b,deck),
           row.piece.depth == .mid,row.piece.foreground != true,(row.piece.opacity ?? 100)==100,
           row.piece.paths.isEmpty,row.piece.cutouts?.isEmpty != false,row.piece.lights?.isEmpty != false,
           !planes.contains(where:{ $0.paint?.kind == .reflection && $0.paint?.source==row.piece.name }) {
            let v=layout.vanish,x=b.x ?? (v>960 ? 0 : 1920)
            let end=v+(x-v)*1000/6250
            let span=min(x,end)...max(x,end)
            if max(span.lowerBound,1920-span.upperBound)>=192 {
                let h=layout.horizon
                let foot=((b.y ?? 805)-h)*1000+(b.size ?? 620)*48
                wall=(x,h+foot/1000,end,h+foot/6250)
            }
        }
        let space=decoder.userInfo[FixtureSpace.key] as? FixtureSpace
        // At a single waterfront the deck is the only solid footing
        // between us and the water. A rail painted after the water and
        // standing wholly inside its near half cannot rest on a wave.
        // Keep distant banks, landmarks and custom surfaces untouched.
        let landing:String? = {
            guard let deck,deck<=824,galleries.isEmpty,
                  decks.first?.piece.cutouts?.isEmpty != false,paving?.mark==nil,
                  planes.filter({ $0.paint?.kind == .rail }).count==1,
                  planes.filter({ $0.paint?.kind == .lake }).count==1,
                  let water=planes.firstIndex(where:{ $0.paint?.kind == .lake }),
                  let edge=planes.firstIndex(where:{ $0.paint?.kind == .rail }),
                  let floor=planes.firstIndex(where:{ $0.paint?.kind == .paving }),
                  water<edge,water<floor,planes[water].piece.depth != .near,
                  planes[water].piece.foreground != true,
                  let lake=planes[water].paint,let brush=planes[edge].paint,brush.mark==nil,
                  let y=brush.y,(48...240).contains(brush.size ?? 100) else { return nil }
            let surface=lake.y ?? layout.horizon+40
            let base=y+14,depth=deck-surface
            let row=planes[edge]
            guard depth>=64,base>=surface+depth/3,base<deck,
                  row.piece.name != landmark,!row.landmark,
                  row.piece.lights?.isEmpty != false,row.piece.cutouts?.isEmpty != false,
                  !planes.contains(where:{ $0.paint?.source==row.piece.name }) else { return nil }
            return row.piece.name
        }()
        func supportedRail(_ row:Plane) -> Rail? {
            guard row.piece.depth == .mid,row.piece.foreground != true,
                  row.piece.paths.isEmpty,(row.piece.opacity ?? 100)==100,
                  var b=row.paint,b.kind == .rail,(48...240).contains(b.size ?? 100) else { return nil }
            if row.piece.name==landing,let y=b.y,let deck {
                let gap=deck-y-14,size=b.size ?? 100
                if gap>size/2 {
                    // Preserve part of the silhouette over the water.
                    // Overextending the posts alone would make the base
                    // grow taller than the openings.
                    b.y=deck-14
                    b.size=min(240,size+min(size/3,gap/2))
                }
            }
            var rail=Rail(b,horizon:layout.horizon,deck:row.piece.lights?.isEmpty != false ? deck : nil,
                          behindActors:pavedOnly)
            if let deck,let wall,row.piece.cutouts?.isEmpty != false,
               row.piece.lights?.isEmpty != false,row.piece.name != landmark {
                // A rail running across the middle of the floor can pass
                // in front of the distant windows. Terminate it where its
                // feet meet the projected plinth, not at the far jamb.
                let x=wall.nearX
                var end=wall.farX
                if abs(rail.foot-deck)>24 {
                    guard rail.foot>deck,rail.foot<wall.nearY else { return rail }
                    if rail.foot>wall.farY {
                        let run=(wall.farX-x)*(wall.nearY-rail.foot)
                        end=x+Int((Double(run)/Double(wall.nearY-wall.farY)).rounded())
                    }
                }
                if abs(end-x)>=10 { rail.wall=min(x,end)...max(x,end) }
            }
            if let space,row.piece.name != landmark,row.piece.lights?.isEmpty != false,
               row.piece.cutouts?.isEmpty != false {
                rail.clearPortraits(space.marks)
            }
            return rail
        }
        let rails=planes.compactMap(supportedRail)
        // Only a single exposed paved surface is unambiguous. Across
        // a lake or multiple decks the streak can belong to another plane.
        var lastRailFoot:Int?
        let ridgeCount=planes.filter { $0.paint?.kind == .ridge }.count
        let frontRange=planes.lastIndex { $0.paint?.kind == .ridge && $0.piece.depth == .far }
        var ridgelineDetails=[(index:Int,paths:[String])]()
        var baseTrim=[(index:Int,paths:[String])]()
        var streetTrim=[(index:Int,returns:[String])]()
        var clockTrim:(index:Int,brush:Brush)?
        var reflectionSource:(index:Int,weather:Clouds)?
        var waterfront:(index:Int,facades:[Waterfront])?
        for (rowIndex,row) in planes.enumerated() {
            var detail:Piece?
            var piece=row.piece
            if var b=row.paint {
                if b.kind == .sky {
                    if b.rise==nil { b.rise=wind }
                    if b.clouds==nil { b.clouds=rain==nil ? .cumulus : .storm }
                }
                if b.kind == .beacon {
                    b.x=b.x ?? 1400
                    b.y=b.y ?? layout.horizon-18
                }
                var fitted=false
                if b.kind == .lamp,let space,piece.depth == .mid,piece.foreground != true,
                   !row.landmark,piece.name != landmark,piece.paths.isEmpty,
                   piece.lights?.isEmpty != false,b.mark==nil,b.ignite==nil,
                   b.watch?.isEmpty != false,b.overhead != true {
                    fitted=hangPendant(&b,at:space.marks,under:canopy)
                }
                let isClock=b.kind == .clock
                let radius=b.size ?? (isClock ? 96 : 68)
                if piece.name==landmark,piece.depth == .mid,piece.paths.isEmpty,piece.lights?.isEmpty != false,
                   (isClock && (72...166).contains(radius)) || (b.kind == .lamp && (44...128).contains(radius)) {
                    // Fit a requested insert before measuring the eave.
                    // The same plumb line feeds the housing, light, gaze,
                    // glow and all source-linked reflections.
                    let requested=b.x ?? (isClock ? 300 : 1400)
                    let space=decoder.userInfo[FixtureSpace.key] as? FixtureSpace
                    let x=space?.fittedX(requested,radius:radius,isClock:isClock) ?? requested
                    if x != requested { b.x=x }
                    var centre=b.y ?? (isClock ? 300 : 320)
                    for roof in planes.dropFirst(result.count+1) {
                        guard let e=roof.paint,e.kind == .eave,roof.piece.depth != .far,
                              roof.piece.paths.isEmpty,(roof.piece.opacity ?? 100)>=90 else { continue }
                        let rise=e.rise ?? -130
                        let edge=x+(rise<0 ? -1 : 1)*radius*13/10
                        let lower=(e.y ?? 240)+edge*rise/1920
                        centre=max(centre,lower+(isClock ? 17*radius/10 : 2*radius))
                    }
                    guard centre+(isClock ? 16 : 14)*radius/10<1080 else {
                        throw DirectionFailure("主景缺少悬挂空间，抬高屋檐或把钟、灯放到屋檐较高的一端")
                    }
                    if b.overhead==true,b.watch?.isEmpty==false,centre>overheadLimit,
                       decoder.userInfo[FixtureSpace.key] != nil {
                        throw DirectionFailure("仰视的悬挂物低于站立人物的眼睛。请抬高屋檐，在上方给钟或吊灯留出空间。")
                    }
                    b.y=centre
                }
                if b.kind == .reflection || b.source != nil {
                    guard let name=b.source,let original=sources[name] else {
                        throw DirectionFailure("\(piece.name) 须引用前面已绘制的景物名称")
                    }
                    switch (b.kind,original.kind) {
                    case (.lake,.ridge):
                        guard ridges[name] != nil else { throw DirectionFailure("湖面只能映照已绘制的远山") }
                    case (.reflection,.arcade):
                        b.x=original.x
                        b.y=original.y
                        b.size=original.size
                    case (.glow,.lamp),(.shimmer,.lamp),(.shimmer,.beacon):
                        b.x=original.x
                        if b.kind == .glow { b.y=original.y }
                    default: throw DirectionFailure("倒影需引用拱廊，光晕或碎光需引用灯具")
                    }
                    if b.kind != .lake { b.tint=b.tint ?? original.tint }
                }
                // The footprint of the colonnade is the projection of its
                // lower rail. A reflection must start below it, even when
                // the director supplies the lamp's height as the waterline.
                if b.kind == .shimmer || b.kind == .rain {
                    let centre=b.x ?? 1400, half=(b.size ?? 160)/2
                    let horizon=layout.horizon, v=layout.vanish
                    var floorY=b.y ?? (b.kind == .rain ? 832 : 790)
                    for plane in sources.values {
                        switch plane.kind {
                        case .paving: floorY=max(floorY,plane.y ?? horizon+114)
                        case .lake: floorY=max(floorY,plane.y ?? horizon+40)
                        case .arcade:
                            let x=plane.x ?? (v>960 ? 0 : 1920)
                            let far=v+(x-v)*1000/6250
                            let reach=b.kind == .rain ? x : min(centre+half,max(centre-half,x))
                            guard x != v, (min(x,far)...max(x,far)).contains(reach) else { continue }
                            let elevation=(plane.y ?? 805)-horizon + (plane.size ?? 620)*48/1000
                            floorY=max(floorY,horizon+elevation*(reach-v)/(x-v)+5)
                        default: break
                        }
                    }
                    if b.kind == .shimmer,piece.depth == .near,pavedOnly,
                       let foot=lastRailFoot,piece.paths.isEmpty {
                        // The reflection lies on the viewer's side of
                        // the posts. Reserve the base and a narrow joint.
                        floorY=max(floorY,foot+4)
                    }
                    b.y=min(1080,floorY)
                }
                sources[piece.name]=b
                if let contact=contacts[piece.name] { b.y=contact }
                let pen=Pen(layout,b)
                pen.fittedPendant=fitted
                pen.stationRoof=b.kind == .eave && track != nil && space != nil &&
                    piece.paths.isEmpty && piece.lights?.isEmpty != false && piece.foreground != true &&
                    piece.depth != .far && piece.cutouts?.isEmpty != false
                if b.kind == .tracks || b.kind == .train || b.kind == .ferry || b.kind == .curtain {
                    pen.portraitMarks=space?.marks ?? []
                }
                if b.kind == .curtain || b.kind == .auditorium { pen.pavingEdge=edge }
                if b.kind == .tracks {
                    pen.longestCar=planes.compactMap { row -> Int? in
                        guard let brush=row.paint,brush.kind == .train else { return nil }
                        return brush.size ?? 795
                    }.max()
                }
                pen.platform=b.kind == .paving && track != nil && b.y==paving?.y
                if let glazing,(b.kind == .arcade && piece.name==glazing.name) ||
                    (b.kind == .reflection && b.source==glazing.name) {
                    pen.clearBays=glazing.bays
                }
                pen.landmark=piece.depth == .mid && (row.landmark || piece.name==landmark)
                pen.brushOnly=piece.paths.isEmpty
                if b.kind == .sky,b.clouds == .cumulus { pen.canopy=canopy }
                if b.kind == .paving,pen.wetness==0,(piece.depth == .mid || piece.depth == .near),piece.foreground != true,
                   abs(pen.keyX-960)>=200 {
                    let ground=b.y ?? layout.horizon+114
                    pen.railing=rails.last { (0...18).contains($0.foot-ground) || ($0.wall != nil && $0.foot>ground) }
                }
                if b.kind == .rail {
                    pen.railing=supportedRail(row)
                    if let rail=pen.railing {
                        lastRailFoot=max(lastRailFoot ?? 0,rail.foot)
                        #if ANIMUSE_FILM_HOST
                        if GLM54LiveTest.enabled,landing==piece.name,let deck,let y=b.y {
                            print("Online quay rail · prior gap \(deck-y-14) · final gap \(deck-rail.foot) · height \(rail.height)")
                            guard (0...2).contains(rail.foot-deck) else { throw FilmRequestError.failed }
                        }
                        #endif
                    }
                }
                // A stack of ridges with no elevation at one horizon must not
                // retrace the same peaks. Explicit relief still wins.
                if b.kind == .ridge {
                    if let space,piece.depth == .far,pen.brushOnly,piece.foreground != true,
                       piece.lights?.isEmpty != false,piece.cutouts?.isEmpty != false {
                        pen.portraitMarks=space.marks
                    }
                    if result.count==frontRange,pen.brushOnly,piece.foreground != true,
                       (piece.opacity ?? 100)==100,piece.lights?.isEmpty != false {
                        // Estimate how much valley is exposed in front of
                        // the last distant range, in canvas coordinates.
                        if let paving { pen.pavingEdge=paving.y ?? layout.horizon+114 }
                        let base=b.y ?? layout.horizon
                        let cover=planes.dropFirst(result.count+1).compactMap { row -> Int? in
                            guard let next=row.paint,(row.piece.opacity ?? 100)>=90 else { return nil }
                            switch next.kind {
                            case .town: return (next.y ?? layout.horizon+90)-(next.size ?? 100)/2
                            case .paving: return next.y ?? layout.horizon+114
                            case .lake: return next.y ?? layout.horizon+40
                            default: return nil
                            }
                        }.min() ?? base+212
                        let gap=max(0,min(212,cover-base))
                        if gap>=36 || ridgeCount==1 { pen.valleyGap=gap }
                    }
                    pen.distance=ridgeCount<=1 ? 25 : max(0,ridgeCount-1-ridges.count)*100/(ridgeCount-1)
                }
                if b.kind == .ridge,b.y==nil,!ridges.isEmpty {
                    pen.seed &+= UInt64(ridges.count) &* 0x9e3779b97f4a7c15
                    pen.defaultRelief=max(65,150-ridges.count*36)
                }
                let pine=b.kind == .pine && (b.size ?? 820)>=160 &&
                    (piece.depth == .mid || piece.depth == .near) && piece.foreground != true &&
                    piece.paths.isEmpty && piece.lights?.isEmpty != false
                if pine,let paving {
                    pen.pavingEdge=paving.y ?? layout.horizon+114
                    pen.planter=proscenium || paving.boards==true || track != nil
                }
                // A reflected arcade already meets its mirror at the
                // plinth. Keep that joint and any custom paint intact.
                if b.kind == .arcade,piece.depth == .mid,pen.brushOnly,let paving,
                   piece.foreground != true,(piece.opacity ?? 100)==100,piece.lights?.isEmpty != false,
                   !planes.contains(where:{ $0.paint?.kind == .reflection && $0.paint?.source==piece.name }) {
                    pen.pavingEdge=paving.y ?? layout.horizon+114
                    pen.closedBase=theatreFloor || piece.name==opposite || rails.contains { $0.wall != nil }
                    if theatreFloor { pen.portraitMarks=space?.marks ?? [] }
                    if let deck,piece.cutouts?.isEmpty != false,reachesLand(b,deck) {
                        // Railings meet the first straight edge of the
                        // footing. The bays beyond that edge can stay open.
                        pen.openQuay = !pavedOnly && piece.name != opposite
                        pen.closedBase=true
                        pen.portraitMarks=space?.marks ?? []
                    }
                }
                if b.kind == .entrance || b.kind == .workshop {
                    let ground:Brush.Kind=b.kind == .entrance ? .paving : .lake
                    let contact=planes.compactMap(\.paint).first { $0.kind==ground }
                    if let contact { pen.pavingEdge=contact.y ?? layout.horizon+(ground == .lake ? 40 : 114) }
                    else if let paving { pen.pavingEdge=paving.y ?? layout.horizon+114 }
                    pen.portraitMarks=space?.marks ?? []
                }
                if b.kind == .town {
                    if piece.depth == .far,let paving { pen.pavingEdge=paving.y ?? layout.horizon+114 }
                    pen.foothills=distantShore
                    if piece.depth == .far,pen.brushOnly,piece.foreground != true {
                        pen.portraitMarks=space?.marks ?? []
                    }
                    pen.lowRise=b.roofs == .gables || (piece.depth == .far && b.roofs==nil && (b.size ?? 100)<=96)
                    // A lake and a railway parapet both cover the lower
                    // skyline. Reserve a sliver above the nearest opaque
                    // edge. Keep the settlement's specified ground intact.
                    if pen.lowRise,pen.brushOnly,piece.depth == .far,piece.foreground != true,
                       piece.cutouts?.isEmpty != false,piece.lights?.isEmpty != false,(piece.opacity ?? 100)==100 {
                        var front=1080
                        for item in planes.dropFirst(rowIndex+1) where (item.piece.opacity ?? 100)==100 &&
                            item.piece.cutouts?.isEmpty != false {
                            guard let next=item.paint else { continue }
                            switch next.kind {
                            case .tracks:
                                let line=edge-21
                                front=min(front,line-min(62,max(36,(line-layout.horizon)/3))-111)
                            case .paving: front=min(front,next.y ?? layout.horizon+114)
                            case .lake: front=min(front,next.y ?? layout.horizon+40)
                            default: break
                            }
                        }
                        pen.streetFront=front
                    }
                    // Bind only an unbroken, opaque physical bank. An
                    // intervening town, hill, custom plate or a designated
                    // mirror owns its own silhouette and can hide this one.
                    if !pen.lowRise,pen.brushOnly,piece.depth == .far,piece.foreground != true,
                       piece.cutouts?.isEmpty != false,piece.lights?.isEmpty != false,(piece.opacity ?? 100)==100,
                       let water=planes.indices.dropFirst(rowIndex+1).first(where:{ j in
                            guard let paint=planes[j].paint else { return true }
                            switch paint.kind {
                            case .beacon,.glow,.shimmer,.rain,.pine,.lamp,.eave: return false
                            default: return true
                            }
                       }),let brush=planes[water].paint,brush.kind == .lake,brush.source==nil {
                        let layer=planes[water].piece
                        let line=brush.y ?? layout.horizon+40
                        let gap=line-(b.y ?? layout.horizon+90)
                        if layer.paths.isEmpty,layer.foreground != true,layer.cutouts?.isEmpty != false,
                           layer.lights?.isEmpty != false,(layer.opacity ?? 100)==100,
                           (-110...260).contains(gap),(330...970).contains(line) {
                            pen.quay=line
                            waterfront=(water,[])
                        }
                    }
                }
                // GLM sometimes puts the translucent brush's opacity next
                // to tint. The layer's explicit setting always wins.
                if piece.opacity==nil,b.kind == .glow || b.kind == .rain || b.kind == .shimmer,
                   let opacity=b.opacity,(10...100).contains(opacity) { piece.opacity=opacity }
                pen.lightBudget=8-(piece.lights?.count ?? 0)
                if b.kind == .lake {
                    pen.shore=b.source.flatMap { ridges[$0] } ?? distantShore
                    pen.ferryWater=ferryWater.contains(piece.name)
                    if pen.landmark,pen.brushOnly,let deck,rails.count==1,let rail=rails.first,
                       planes.dropFirst(rowIndex+1).contains(where:{ $0.paint?.kind == .rail }) {
                        pen.riverWindow=rail.riverWindow(water:b.y ?? layout.horizon+40,deck:deck)
                    }
                    if let bank=waterfront,bank.index==rowIndex,bank.facades.count==7 {
                        pen.facades=bank.facades
                    }
                    if let paving { pen.pavingEdge=paving.y ?? layout.horizon+114 }
                }
                if pine {
                    let height=b.size ?? 820
                    pen.layeredPine(b.x ?? 1800,b.y ?? 980,height,b.rise ?? -min(190,height/3))
                } else { try pen.draw() }
                #if ANIMUSE_FILM_HOST
                if GLM54LiveTest.enabled,pen.stationRoof,!pen.accents.isEmpty {
                    try GLM54LiveTest.inspectRafters(pen.paths,v:layout.vanish,h:layout.horizon)
                }
                #endif
                if pen.lights.first?.field == .lantern || b.kind == .beacon {
                    // A linked wash or streak inherits the radiance that
                    // was painted, even if the lamp omitted its own tint.
                    sources[piece.name]?.tint=pen.emission
                }
                if b.kind == .ridge,let profile=pen.shore {
                    ridges[piece.name]=profile
                    if piece.paths.isEmpty { ridgelineDetails.append((result.count,pen.accents)) }
                    if piece.foreground != true { distantShore=profile }
                }
                if b.kind == .sky,piece.depth == .far,pen.brushOnly,pen.paths.count==21,
                   let weather=b.clouds,reflectionSource==nil {
                    reflectionSource=(result.count,weather)
                }
                if pen.quay != nil,pen.facades.count==7 { waterfront?.facades=pen.facades }
                if pen.brushOnly,pen.lowRise,pen.streetReturns.count==5,pen.paths.count==35,
                   piece.depth == .far,piece.lights?.isEmpty != false,piece.cutouts?.isEmpty != false {
                    streetTrim.append((result.count,pen.streetReturns))
                }
                if pen.closedBase,!pen.accents.isEmpty { baseTrim.append((result.count,pen.accents)) }
                if b.kind == .clock,pen.landmark,piece.paths.isEmpty { clockTrim=(result.count,b) }
                let count=pen.paths.count
                guard b.kind != .glow || piece.paths.isEmpty,
                      count+piece.paths.count<=40,pen.lights.count+(piece.lights?.count ?? 0)<=8 else {
                    throw DirectionFailure("布景 \(piece.name) 分层过密，请拆分绘制，光晕独占一层")
                }
                for light in piece.lights ?? [] where piece.paths.indices.contains(light.path) {
                    pen.lights.append(.init(path:light.path+count,to:light.to,angle:light.angle,field:light.field))
                }
                piece=Piece(name:piece.name,paths:pen.paths+piece.paths,foreground:piece.foreground,
                            lights:pen.lights.isEmpty ? nil : pen.lights,cutouts:piece.cutouts,opacity:piece.opacity,depth:piece.depth)
                if let mark=b.mark {
                    detail=try pen.surface(mark,source:piece)
                }
                if b.kind == .paving { piece.pavingWetness=pen.wetness }
                piece.building=pen.building
                if b.kind == .workshop,let road,road>rowIndex,decks.count==1 {
                    let water=planes[..<road].filter { row in
                        row.paint?.kind == .lake && row.piece.foreground != true &&
                            row.piece.paths.isEmpty && (row.piece.opacity ?? 100)==100
                    }
                    if water.count==1,let lake=water.first {
                        let rim=lake.paint?.y ?? layout.horizon+40
                        if (330...842).contains(rim),edge-rim>=38 {
                            piece.building?.shore = .init(water:lake.piece.name,horizon:rim,edge:edge)
                        }
                    }
                }
                if let kind=Piece.Transit.Kind(rawValue:b.kind.rawValue),let contact=b.y {
                    piece.transit = .init(kind:kind,contact:contact,travel:b.travel)
                }
                if b.kind == .lamp || b.kind == .beacon { piece.lampOn=b.ignite }
                if let ticks=b.ticks,!ticks.isEmpty {
                    guard b.kind == .clock,pen.landmark else {
                        throw DirectionFailure("paint.ticks 只写在主景 clock 的 paint 内")
                    }
                    piece.ticks=ticks
                }
                if let watch=b.watch,!watch.isEmpty {
                    guard pen.building != nil || b.kind == .beacon || (pen.landmark && (b.kind == .lamp || b.kind == .clock)) else {
                        throw DirectionFailure("paint.watch 只写在 entrance、workshop、主景吊灯、钟或远灯 beacon 内")
                    }
                    piece.watch=watch
                }
                if b.kind == .glow || b.kind == .shimmer,let source=b.source {
                    piece.lampOn=sources[source]?.ignite
                }
                if b.kind == .sky,b.clouds != .clear,let drift=b.rise,drift != 0 {
                    piece.motion=drift<0 ? .cloudsLeft : .cloudsRight
                }
                if pine,let breeze,breeze != 0 {
                    piece.motion=breeze<0 ? .pineLeft : .pineRight
                }
                if b.kind == .lake,pen.mirroredCity { piece.motion = .cityWater }
                if b.kind == .rain { piece.motion = .rain }
                if b.kind == .reflection,rain != nil { piece.motion = .rainGlass }
                if b.kind == .shimmer { piece.motion = .shimmer }
            }
            total += piece.paths.count+(detail?.paths.count ?? 0)
            guard total<=320 else { throw DirectionFailure("透视布景超过 320 条路径，合并重复景物") }
            result.append(piece)
            if let detail { result.append(detail) }
        }
        // Reserve authored contours and the entire set before spending
        // spare paths on hardware. Do not cover over hand-painted marks.
        if let (index,brush)=clockTrim {
            let pen=Pen(layout,brush)
            pen.clockTrim(brush.x ?? 300,brush.y ?? 300,brush.size ?? 96)
            let old=result[index]
            if !pen.paths.isEmpty,total+pen.paths.count<=320,old.paths.count+pen.paths.count<=40 {
                var glass=[String]()
                var lights=old.lights ?? []
                let x=brush.x ?? 300,y=brush.y ?? 300,r=brush.size ?? 96
                let spare=min(320-total,40-old.paths.count)-pen.paths.count
                if spare>=3,lights.last?.field == .dial,lights.count<=5,let source=reflectionSource {
                    let sky=pen.reflectedSky(result[source.index],source.weather,x,y,r)
                    if sky.count==2 {
                        // Put reflected colour behind the markings. All
                        // lights in the base brush end at the enamel face.
                        glass=sky+[pen.glassCatch(x,y,r)]
                        for i in 6...7 {
                            lights.append(.init(path:i,to:layout.light,angle:90,field:.skyMirror))
                        }
                        lights.append(.init(path:8,to:layout.light,angle:90,field:.vertical))
                    }
                }
                if spare>glass.count,lights.contains(where:{ $0.field == .dial }) {
                    pen.rivetGlints(x,y,r)
                }
                let face=Array(old.paths.prefix(6))+glass+Array(old.paths.dropFirst(6))
                result[index]=Piece(name:old.name,paths:face+pen.paths,foreground:old.foreground,
                                    lights:lights,cutouts:old.cutouts,opacity:old.opacity,depth:old.depth,watch:old.watch,ticks:old.ticks)
            }
        }
        total=result.reduce(0) { $0+$1.paths.count }
        for (index,details) in baseTrim {
            let old=result[index]
            let count=min(details.count,40-old.paths.count,320-total)
            if count>0 {
                result[index]=Piece(name:old.name,paths:old.paths+details.prefix(count),foreground:old.foreground,
                                    lights:old.lights,cutouts:old.cutouts,opacity:old.opacity,depth:old.depth)
                total+=count
            }
        }
        // All five nearest strips share the same painting order.
        // Reserve the full street, existing lighting and any authored
        // additions before fitting the return faces and the eaves.
        for (i,returns) in streetTrim where total+5<=320 {
            let row=result[i]
            guard row.paths.count==35,let l=row.lights,
                  l.first?.field == .terrace || l.first?.field == .district else { continue }
            var paths=row.paths
            for j in (0..<5).reversed() { paths.insert(returns[j],at:20+j*3) }
            let lights=l.map { wash in
                let earlier=(0..<5).filter { 20+$0*3<=wash.path }.count
                return Piece.Light(path:wash.path+earlier,to:wash.to,angle:wash.angle,field:wash.field)
            }
            result[i]=Piece(name:row.name,paths:paths,foreground:row.foreground,lights:lights,
                            opacity:row.opacity,depth:row.depth)
            total+=5
        }
        // First cover all four sunward faces on every range, then
        // distribute paired folds and rims. Leave partial groups unused.
        let extra=320-total,count=ridgelineDetails.count
        let nightAir=layout.night==true ? "#"+limited(layout.air,76) : nil
        if count>0,extra>=4*count {
            let pairs=(extra-4*count)/2
            for (index,item) in ridgelineDetails.enumerated() {
                let old=result[item.index]
                let quota=pairs/count+(index>=count-pairs%count ? 1 : 0)
                let detail=item.paths.prefix(4+2*quota)
                result[item.index]=Piece(name:old.name,paths:old.paths+detail,foreground:old.foreground,
                    lights:old.lights,cutouts:old.cutouts,opacity:old.opacity,depth:old.depth)
            }
        }
        // A long pavement can span more than one depth plane. Reserve
        // all authored details first. Place its nearest stones underneath
        // weather and reflections and outside the actors' footing.
        // At a covered street or station entrance the stone floor runs
        // past a colonnade. Avoid both the original plinth and every bay
        // of its moving mirror, including horizontal displacement by rain.
        let arches=planes.compactMap { row -> ClosedRange<Int>? in
            guard let brush=row.paint,brush.kind == .arcade else { return nil }
            let v=layout.vanish,x=brush.x ?? (v>960 ? 0 : 1920)
            return (min(x,v)-76)...(max(x,v)+76)
        }
        let plaza = !arches.isEmpty && !proscenium && planes.allSatisfy { row in
            guard let brush=row.paint,brush.kind == .arcade || brush.kind == .reflection else { return true }
            return row.piece.paths.isEmpty && row.piece.cutouts?.isEmpty != false &&
                row.piece.foreground != true && row.piece.depth == .mid
        }
        if space != nil,let deck,let paving,let road,paving.mark==nil,paving.boards != true,deck<840,
           let base=decks.first?.piece,base.cutouts?.isEmpty != false,result.count<16,
           let edge=result.firstIndex(where:{ $0.depth == .near }),
           plaza || arches.isEmpty && planes.contains(where:{ $0.paint?.kind == .lake || $0.paint?.kind == .tracks }),
           !planes.contains(where:{ $0.paint?.source==base.name }),
           planes.dropFirst(road+1).allSatisfy({ row in
               guard row.piece.paths.isEmpty,row.piece.cutouts?.isEmpty != false,let item=row.paint else { return false }
               if item.kind == .rail {
                   return item.mark==nil && (item.y ?? layout.horizon+110)+14<=870
               }
               if item.kind == .pine { return row.piece.depth == .near }
               if plaza {
                   if item.kind == .reflection || item.kind == .arcade { return true }
                   if item.kind == .lamp { return (item.y ?? 320)+4*(item.size ?? 68)<880 }
               }
               return [.rain,.shimmer,.glow].contains(item.kind)
           }) {
            let title=String(base.name.prefix(40))+" · 近处铺石"
            let draw=Pen(layout,paving)
            draw.forecourt(deck,avoiding:arches)
            let count=result.reduce(0) { $0+$1.paths.count }
            let insert:Int? = base.depth == .mid ? edge : result.firstIndex(where:{ $0.name==base.name }).map { $0+1 }
            if let insert,draw.paths.count>=3,draw.paths.count<=40,draw.lights.count<=8,
               count+draw.paths.count<=320,!result.contains(where:{ $0.name==title }) {
                let stone=Piece(name:title,paths:draw.paths,foreground:nil,
                                lights:draw.lights.isEmpty ? nil : draw.lights,opacity:88,depth:.near)
                result.insert(stone,at:insert)
            }
        }
        // Fit only a newly commissioned brush, after every silhouette
        // is painted. Gaze reads the final halo. A reflection retains
        // the authored x and its own waterline throughout the edit.
        if sources.values.contains(where:{ $0.kind == .beacon }) {
            let set=DirectorScenery(background:layout.air,pieces:result,landmark:landmark,nightAir:nightAir)
            let lifts: [String:Int]
            do { lifts=try set.beaconLifts() }
            catch is CancellationError { throw CancellationError() }
            catch { return (result,landmark,nightAir) } // Normal cleanup and validation still run.
            for i in result.indices {
                let old=result[i]
                guard let dy=lifts[old.name],let brush=sources[old.name],brush.kind == .beacon,
                      let x=brush.x,let y=brush.y else { continue }
                let pen=Pen(layout,brush)
                pen.beacon(x,y-dy,(brush.size ?? 14)/2)
                result[i]=Piece(name:old.name,paths:pen.paths,foreground:old.foreground,
                                lights:pen.lights,opacity:old.opacity,depth:old.depth,
                                lampOn:old.lampOn,watch:old.watch)
            }
        }
        return (result,landmark,nightAir)
    }

    /// Uniform horizontal samples let the shoreline cast a reflection
    /// without reparsing a path, re-rolling a seed or copying manual ink.
    private struct MountainRange {
        static let span=43
        static let panels=4
        static func x(_ i:Int) -> Int { -244+i*14 }
        struct Bend {
            let x1,x2,lift1,lift2:Int
        }
        let crest:[Int]
        let bends:[Bend?]
        let pigment:String
        let base:Int
        static func indices(_ panel:Int) -> ClosedRange<Int> {
            let start=panel*span
            return start...min(start+span+1,panels*span)
        }
    }

    /// Project a sky sample in units of dial radius. Bend the reflected
    /// horizon up towards the edges of the glass.
    private static func glassPoint(_ p:Vec2,in box:Rect) -> Vec2 {
        let u=(p.x-box.center.x)/box.width
        let v=(p.y-box.maxY)/box.height
        let depth=min(0.29,1.22*box.height/box.width)
        return Vec2(1.18*u,depth*v-0.34*u*u)
    }

    /// Work at sixteen samples per stage unit. The centre of the mark is
    /// the origin in this space. Store normal editable ink, not a second
    /// enlarged copy for the close shot.
    private final class SurfaceInk {
        let site:Piece.Surface
        let black,shade,body,edge,light,warm,oxide,steel:String
        let sign:Double
        let trace:[Int]
        let branches:[[Int]]
        var grain:UInt64
        var paths=[String](),lights=[Piece.Light]()

        init(site:Piece.Surface,base:String,pen:Pen,mark:Mark) {
            self.site=site
            self.trace=mark.trace
            self.branches=mark.branches ?? []
            grain=pen.seed &+ UInt64(site.x*1000+site.y)
            let blued=pen.mix(pen.air,"405072",56)
            oxide=pen.mix(base,blued,52)
            steel=pen.mix(blued,pen.lit,38)
            sign=pen.keyX<site.x ? -1 : 1
            let rim=pen.mix(pen.air,pen.lit,55)
            black=pen.mix(pen.dark,"090B19",56)
            shade=pen.mix(base,black,56)
            body=pen.mix(base,rim,28)
            edge=pen.mix(base,rim,68)
            light=pen.mix(rim,"FFF9E3",pen.windowLight==nil ? 52 : 14)
            warm=pen.mix(base,pen.fire,38)
        }

        func p(_ x:Double,_ y:Double) -> String {
            let c=Piece.Surface.centre,s=Double(Piece.Surface.units)
            return "\(Int((c.x+x*s).rounded())) \(Int((c.y+y*s).rounded()))"
        }
        func fill(_ pigment:String,_ line:String,to:String?=nil) {
            if let to { lights.append(.init(path:paths.count,to:to,angle:90,field:.vertical)) }
            paths.append("\(pigment) M \(line) Z")
        }
        func fleck(_ pigment:String,_ x:Double,_ y:Double,_ width:Double,_ height:Double) {
            fill(pigment,"\(p(x-width,y)) L \(p(x-width*0.2,y-height)) L \(p(x+width,y-height*0.35)) L \(p(x+width*0.4,y+height))")
        }

        // Preserve the rhythm of the offsets specified by the artist.
        // Pin the central sample so the most readable part of the
        // stroke stays on the measured joint when the trace is steep.
        func height(_ u:Double) -> Double {
            func sample(_ t:Double) -> Double {
                let k=min(1,max(0,t))*Double(trace.count-1)
                let i=min(Int(k),trace.count-2)
                return Double(trace[i])+Double(trace[i+1]-trace[i])*(k-Double(i))
            }
            let amplitude:Double
            switch site.kind {
            case .weld: amplitude=1.75
            case .scratch: amplitude=2.45
            case .crack: amplitude=12
            }
            return amplitude*tanh((sample(u)-sample(0.5))/7)
        }

        func band(_ color:String,_ reach:Double,_ half:Double,_ y:Double,to:String?=nil) {
            let n=2*(trace.count-1)
            var top=[String](),bottom=[String]()
            for i in 0...n {
                let u=Double(i)/Double(n)
                let x=reach*(2*u-1),v=height(u)+y
                let pressure=sin(Double.pi*u)*(0.90+0.10*cos(Double(5*i)))
                let w=half*(site.kind == .weld ? 0.04+0.96*sqrt(max(0,pressure)) : pressure)
                top.append(p(x,v-w))
                if w>0.02 { bottom.append(p(x,v+w)) }
            }
            fill(color,(top+bottom.reversed()).joined(separator:" L "),to:to)
        }

        func metal(_ top:Double) {
            // Cool rolling light across the enamel, interrupted by chips
            // at the exposed rim. All taper out within the supporting bar.
            let y=top+3
            fill(edge,"\(p(-32,y)) L \(p(-12,y-1.6)) L \(p(17,y-1.1)) L \(p(33,y)) L \(p(5,y+1.3))",to:body)
            fill(light,"\(p(-26,y-2)) Q \(p(-5,y-2.8)) \(p(12,y-2.3)) L \(p(5,y-1.9)) L \(p(1,y-2.1)) L \(p(-6,y-1.5))")
            fill(shade,"\(p(-23,y-0.3)) L \(p(-16,y-1)) L \(p(-14,y-0.4)) L \(p(-13,y-1.5)) L \(p(-9,y)) L \(p(-18,y+0.7))")
            fill(body,"\(p(-29,y+4.5)) L \(p(-19,y+3.9)) L \(p(-13,y+4.2)) L \(p(-9,y+3.7)) L \(p(-10,y+4.6))")
            fill(edge,"\(p(11,y+1.4)) L \(p(15,y+0.5)) L \(p(26,y+0.7)) L \(p(17,y+1))")
            fleck(black,15,y-1.4,2.1,0.6)
            fleck(warm,15.4,y-1.6,1.1,0.38)
            fleck(light,17.7,y-1.5,0.76,0.32)
        }

        func weld() {
            // The air gap under the bead and the discolouration of
            // the parent metal follow one continuous run of molten iron.
            band(black,9.5,3.15,0.55)
            metal(-10)
            fill(black,"\(p(-5,2)) L \(p(5,2)) L \(p(5,6+sign)) L \(p(3,5.8)) L \(p(-2,5)) L \(p(-5,6-sign))",to:shade)
            let rim=sign*4.6
            fill(body,"\(p(rim,5)) L \(p(rim-sign*1.1,8)) L \(p(rim-sign*0.52,19)) L \(p(rim,14))",to:edge)
            fill(shade,"\(p(-4.6,10)) L \(p(-4.4,7)) L \(p(-3.8,8)) L \(p(-3.3,8.2)) L \(p(-4,9)) L \(p(-3.6,16))")
            band(warm,10.4,2.4,-1.14,to:shade)
            band(oxide,9.2,2.96,-0.22,to:black)
            band(steel,8.7,2.18,-0.66,to:oxide)

            // Leave most of the body uninterrupted. Trace variations
            // bunch the ripples or open them out. A shallow trailing
            // crease and a broken lip replace outlines around each drop.
            let n=trace.count+1
            for i in 0..<n {
                let delta=Double(trace[(i+1)%trace.count]-trace[i%trace.count])
                let flow=tanh(delta/6)
                let u=(Double(i)+0.5+flow*0.23)/Double(n)
                let x=(u-0.5)*16.6,y=height(u)-0.5
                let w=(14.5/Double(n))*(1.0-0.22*flow)
                let tall=(0.52+1.88*sin(Double.pi*u))*(1+0.15*flow)
                let lean=0.17+flow*0.32
                func q(_ a:Double,_ b:Double) -> String {
                    p(x+sign*w*(a+b*lean),y+b*tall)
                }
                let toe=0.62+0.26*abs(flow)
                fill(flow>0.2 ? black : shade,
                     "\(q(-0.66,toe)) Q \(q(0.89,0.20)) \(q(-0.36,-0.82)) Q \(q(1.04,-0.02)) \(q(-0.03,toe)) L \(q(-0.13,toe-0.11)) L \(q(-0.56,toe+0.08))")
                let end=0.36+0.27*flow
                let glint=flow>0.24 || i==n/2
                fill(glint ? light : edge,
                     "\(q(-0.77,-0.72)) L \(q(-0.31,-1.02)) L \(q(end,-0.84)) L \(q(0.53,-0.4+0.17*flow)) L \(q(end-0.16,-0.69)) L \(q(-0.36,-0.82))")
            }
            fleck(oxide,-9.8,-1.7,0.66,0.38)
            fleck(light,-9.9,-1.88,0.37,0.17)
            fleck(black,10.9,-0.5,0.74,0.44)
            fleck(warm,10.8,-0.68,0.52,0.31)
            fleck(light,9.7,-2.6,0.31,0.22)
        }

        func scratch() {
            band(black,21,1.1,0)
            metal(-6)
            fill(shade,"\(p(-20,4.6)) L \(p(-15,4.2)) L \(p(-12,4.8)) L \(p(-14,5.5)) L \(p(-17,5.3))")
            fill(edge,"\(p(-17,5.3)) L \(p(-12,4.8)) L \(p(-10,5.1)) L \(p(-14,5.6))")
            band(shade,21,1.35,-0.3,to:body)
            band(light,21,0.93,0.46)
            band(black,21,0.68,-0.28)
            for i in 1..<(trace.count-1) {
                let u=Double(i)/Double(trace.count-1),x=21*(2*u-1),y=height(u)
                fleck(warm,x,y-0.62,1.3,0.52)
                fleck(light,x+0.6,y+0.91,1.6,0.21)
            }
        }

        func noise() -> Double {
            grain=grain &* 6364136223846793005 &+ 1442695040888963407
            return Double(grain>>32)/Double(UInt32.max)
        }

        // One continuous centreline runs through the artist's samples.
        // Vary the chipped edges between them, keeping the centre pinned.
        // Forks share the actual interpolated line, including its kinks.
        func fracture() {
            let n=2*(trace.count-1)
            var line=[Vec2](),widths=[Double]()
            for i in 0...n {
                let u=Double(i)/Double(n)
                let d=i%2==1 && 2*i != n ? (noise()-0.5)*3.2 : 0
                line.append(Vec2(72*u-36,height(u)+d))
                widths.append((0.29+noise()*0.62)*sqrt(max(0,sin(.pi*u))))
            }
            func ribbon(_ color:String,_ a:Double,_ b:Double) {
                func edge(_ i:Int,_ delta:Double) -> String {
                    p(line[i].x,line[i].y+widths[i]*delta)
                }
                let side=(0...n).map { edge($0,a) }
                let back=(1..<n).reversed().map { edge($0,b) }
                fill(color,(side+back).joined(separator:" L "))
            }
            ribbon(shade,-2.3,2.1)
            ribbon(body,0.35,1.91)
            ribbon(black,-1.22,0.6)
            for branch in branches {
                let f=Double(branch[0])*Double(n)/100,j=min(n-1,Int(f))
                let start=line[j].lerp(line[j+1],f-Double(j))
                let dx=Double(branch[1]),dy=Double(branch[2])
                let length=hypot(dx,dy)
                func tip(_ scale:Double,_ offset:Double) -> String {
                    p(start.x+dx*scale-dy*offset/length,start.y+dy*scale+dx*offset/length)
                }
                let v=(0.09+noise()*0.12)*length*sign
                let end=tip(1,0),elbow=tip(0.41,v),root=tip(0,0)
                fill(body,"\(root) L \(tip(0.41,v-0.6)) L \(tip(0.64,-0.5)) L \(end) L \(tip(0.65,0.14)) L \(elbow)")
                fill(shade,"\(tip(0,-0.1)) L \(elbow) L \(tip(0.64,0)) L \(end) L \(tip(0.65,0.28)) L \(tip(0.41,v+0.58)) L \(tip(0,0.85))")
                fill(black,"\(tip(0,-0.42)) L \(tip(0.41,v-0.24)) L \(tip(0.64,-0.22)) L \(end) L \(tip(0.64,0.1)) L \(tip(0.4,v+0.28)) L \(tip(0,0.2))")
            }
            // Broken planes and a few bright edges, concentrated at
            // changes in direction. Avoid a stone chip at every sample.
            let bends=(1..<n).map { i in
                (i,abs(line[i-1].y+line[i+1].y-2*line[i].y)+noise()*0.7)
            }.sorted { $0.1>$1.1 }
            for (i,_) in bends.prefix(5) {
                let a=line[i],b=line[i+1],c=line[i-1]
                let v=widths[i]*(1.7+noise()*2)
                let x=a.x+(noise()-0.5)*1.8
                fill(shade,"\(p(c.x,c.y)) L \(p(a.x,a.y-widths[i]*0.7)) L \(p(b.x,b.y)) L \(p(x,a.y-v))")
                fill(edge,"\(p(c.x,c.y)) L \(p(x,a.y+v)) L \(p(b.x,b.y)) L \(p(a.x,a.y+widths[i]*1.5))")
                let u=x+1.2+noise()*2.6,y=a.y-v-0.6-noise()*3
                let r=0.36+noise()*1.1
                fleck(shade,u,y,r,0.62*r)
                fleck(body,u-0.14*r,y-0.34*r,r*0.84,r*0.37)
            }
            for i in 0..<8 {
                let x=(noise()-0.5)*98
                let y=(12+noise()*14)*(i%2==0 ? 1.0 : -1.0)
                let w=1+noise()*9
                fill(i%3==0 ? shade : body,"\(p(x-w,y)) L \(p(x,y-0.3)) L \(p(x+w,y-0.1)) L \(p(x+w*0.2,y+0.06+noise()*0.35))")
            }
        }

        func piece() -> Piece {
            switch site.kind {
            case .weld: weld()
            case .scratch: scratch()
            case .crack: fracture()
            }
            let title=site.kind == .weld ? "焊痕" : (site.kind == .scratch ? "刻痕" : "裂纹")
            return Piece(name:String(site.source.prefix(42))+" · "+title,paths:paths,
                         lights:lights,depth:.mid,surface:site)
        }
    }

    // Temporary paint registration, discarded after both native
    // layers are drawn. Only editable contours go into the document.
    private struct Waterfront {
        struct Plot {
            let start:Int, end:Int, roof:Int, corner:Int
            let pane:Int, width:Int, sill:Int
        }
        let walls:String, glass:String, rooms:String
        struct Light { let x:Int,y:Int,width:Int }
        var plots=[Plot]()
        var lights=[Light]()
    }

    private final class Pen {
        var shore:MountainRange?
        var quay:Int?
        var facades=[Waterfront]()
        var building:Piece.Building?
        var mirroredCity=false
        var portraitMarks=[Int]()
        var lightBudget=8
        var landmark=false
        var platform=false
        var longestCar:Int?
        var ferryWater=false
        var riverWindow:ClosedRange<Int>?
        var defaultRelief=150
        var distance=0
        var accents=[String]()
        var pavingEdge:Int?
        var foothills:MountainRange?
        var lowRise=false
        var streetFront:Int?
        var streetReturns=[String]()
        var brushOnly=false
        var fittedPendant=false
        var stationRoof=false
        var valleyGap:Int?
        var canopy:Brush?
        var railing:Rail?
        var closedBase=false
        var planter=false
        var openQuay=false
        var clearBays=Set<Int>()
        let b:Brush
        let v,h,keyX,wetness:Int
        let hasSolarKey:Bool
        let dark,air,lit,fire:String
        let windowLight:String?
        var paths=[String](),lights=[Piece.Light]()
        var seed:UInt64
        init(_ layout:Layout,_ brush:Brush) {
            // The lantern's emission must not warm the whole horizon
            // before ignition. Use the chosen night air as the source of
            // diffuse light. Preserve the hue of each darker local wash.
            let night=layout.night==true
            let environment=night && ![Brush.Kind.lamp,.beacon,.glow,.shimmer,.clock].contains(brush.kind)
            var local=brush
            if environment,let pigment=local.tint {
                local.tint=limited(pigment,brush.kind == .sky ? 62 : 80)
            }
            b=local
            v=layout.vanish
            h=layout.horizon
            hasSolarKey=layout.lightX != nil && !night
            keyX=layout.lightX ?? 960
            wetness=layout.wetness ?? 0
            dark=environment ? limited(layout.shadow,34) : layout.shadow
            air=environment ? limited(layout.air,76) : layout.air
            windowLight=night ? layout.light : nil
            if environment {
                lit=limited(String(HexColor.mix(air,"FFFFFF",0.20).dropFirst()),108)
                fire=limited(String(HexColor.mix(air,layout.accent,0.17).dropFirst()),92)
            } else {
                lit=layout.light
                fire=layout.accent
            }
            seed=UInt64(truncatingIfNeeded:layout.seed ?? 17) &+ UInt64(b.y ?? 0)
        }
        func pick(_ range:ClosedRange<Int>) -> Int {
            seed=seed &* 6364136223846793005 &+ 1442695040888963407
            return range.lowerBound+Int(seed>>32)%range.count
        }
        func mix(_ a:String,_ b:String,_ amount:Int) -> String {
            String(HexColor.mix(a,b,Double(amount)/100).dropFirst())
        }
        func point(_ x:Int,_ y:Int) -> String {
            "\(max(-300,min(2220,x))) \(max(-300,min(1380,y)))"
        }
        func path(_ c:String,_ line:String) { paths.append("\(c) M \(line) Z") }
        func poly(_ c:String,_ coords:Int...) {
            path(c,stride(from:0,to:coords.count,by:2).map { point(coords[$0],coords[$0+1]) }.joined(separator:" L "))
        }
        func bar(_ c:String,_ x:Int,_ y:Int,_ w:Int,_ height:Int) {
            poly(c,x,y,x+w,y,x+w,y+height,x,y+height)
        }
        func fade(_ c:String,_ angle:Int=90) {
            var field:Piece.Light.Field? = angle==90 ? .vertical : nil
            if brushOnly,lights.isEmpty,angle==90 {
                if b.kind == .ridge { field = .mountain }
                if b.kind == .auditorium { field = .auditorium }
                if b.kind == .lamp { field = .pendant }
                if b.kind == .eave && stationRoof { field = .stationBeam }
                if b.kind == .town { field = lowRise ? (streetFront==nil ? .terrace : .district) : .towers }
            }
            lights.append(.init(path:paths.count-1,to:c,angle:angle,field:field))
        }
        func oval(_ c:String,_ x:Int,_ y:Int,_ a:Int,_ r:Int) {
            let dx=a*55/100,dy=r*55/100
            path(c,"\(point(x-a,y)) C \(point(x-a,y-dy)) \(point(x-dx,y-r)) \(point(x,y-r)) C \(point(x+dx,y-r)) \(point(x+a,y-dy)) \(point(x+a,y)) C \(point(x+a,y+dy)) \(point(x+dx,y+r)) \(point(x,y+r)) C \(point(x-dx,y+r)) \(point(x-a,y+dy)) \(point(x-a,y))")
        }

        func draw() throws {
            switch b.kind {
            case .sky: sky()
            case .ridge: ridge(b.y ?? h,b.size ?? defaultRelief)
            case .pine: pine(b.x ?? 1800,b.y ?? 980,b.size ?? 820,b.rise ?? -190)
            case .pagoda: pagoda(b.x ?? 440,b.y ?? 774,b.size ?? 510,b.tiers ?? 4)
            case .lake: lake(b.y ?? h+40)
            case .town: town(b.y ?? h+90,b.size ?? 100)
            case .rail: rail(railing ?? Rail(b,horizon:h))
            case .auditorium: auditorium()
            case .entrance,.workshop: buildingFront(hall:b.kind == .entrance)
            case .paving: try paving(b.y ?? h+114)
            case .tracks: tracks(b.y ?? h+93)
            case .train,.ferry: vehicle(b.y ?? h+93)
            case .arcade,.reflection: try arcade(b.x ?? (v>960 ? 0 : 1920),b.y ?? 805,b.size ?? 620)
            case .eave: eave(b.y ?? 240,b.rise ?? -130)
            case .curtain: curtain(b.x ?? 960,b.y ?? pavingEdge ?? h+114,b.size ?? 620)
            case .clock: clock(b.x ?? 300,b.y ?? 300,b.size ?? 96)
            case .beacon:
                beacon(b.x ?? 1400,b.y ?? h-18,(b.size ?? 14)/2)
            case .lamp:
                let x=b.x ?? 1400,y=b.y ?? 320,r=b.size ?? (landmark ? 68 : 42)
                if landmark,brushOnly,lightBudget==8,(44...128).contains(r) {
                    lantern(x,y,r)
                } else { lamp(x,y,r) }
            case .glow:
                let r=b.size ?? 176
                oval(b.tint ?? fire,b.x ?? 1400,b.y ?? 320,r,r)
                lights.append(.init(path:0,to:b.tint ?? fire,angle:0,field:.glow))
            case .shimmer: shimmer(b.x ?? 1400,b.y ?? 790,b.size ?? 160)
            case .rain: rain()
            }
        }

        // The sunlit band stays on the horizon as the director moves it.
        func sky() {
            let top=b.tint ?? air
            let edge=mix(fire,lit,66)
            let violet=mix(top,mix(lit,fire,24),46)
            // Overlap adjacent bands by two pixels to keep antialiasing
            // from exposing the backing sky at fractional camera zoom.
            func wash(_ start:String,_ end:String,_ y:Int,_ height:Int) {
                bar(start,-280,y,2480,height)
                if lights.count<lightBudget { fade(end) }
            }
            let weather=b.clouds ?? .cumulus
            if weather == .cumulus,hasSolarKey,lightBudget>=4 {
                // Put the warm sky around the distant light, not along
                // the entire horizon. Three connected washes and a foot
                // leave the fifth stationary plate for scattered light.
                let high=mix(air,top,canopy==nil ? 46 : 14)
                let middle=mix(mix(air,fire,65),lit,78)
                let foot=mix(fire,lit,27)
                wash(dark,high,-280,h-22)
                wash(high,middle,h-304,128)
                wash(middle,foot,h-178,180)
                bar(foot,-280,h,2480,662)
                // A bounded, transparent radial wash. Its bearing comes
                // from the layout even when the sun is behind a mountain.
                let y=h-94
                let r=min(840,keyX+300,2220-keyX,y+300,1380-y)
                bar(mix(lit,"FFFFFF",43),keyX-r,y-r,2*r,2*r)
                lights.append(.init(path:paths.count-1,to:lit,angle:0,field:.pool))
            } else {
                let zenith=canopy==nil ? top : mix(air,top,22)
                wash(dark,zenith,-280,h+22)
                wash(zenith,violet,h-260,99)
                wash(violet,mix(fire,lit,24),h-163,85)
                wash(mix(fire,lit,24),edge,h-80,84)
                bar(edge,-280,h+2,2480,660)
            }
            let storm=weather == .storm
            let veil=weather == .veil
            guard weather != .clear else { return }
            // A tint close to the light colour is common at sunset. Keep
            // the cool air in the occluded planes even in a golden sky.
            let reflectedAir=mix(top,air,76)
            let mirror=pick(0...1)==0 ? 1 : -1
            // The two closest masses enter from opposite edges. Keep a
            // break near the centre instead of lining up four peaks.
            let scale=min(150,max(16,b.size ?? 81))
            let shear=min(85,max(-85,b.rise ?? -18))
            let gaps=veil ? [324,417,636,618] : [352,490,731,storm ? 457 : 674]
            let widths=veil ? [672,911,1210,1520] : [790,1040,1310,storm ? 1880 : 1380]
            let levels=veil ? [136,261,450,646] : [149,241,storm ? 443 : 343,storm ? 535 : 404]
            let sizes=veil ? [61,94,164,245] : storm ? [93,161,316,699] : [94,167,364,528]
            for (i,bank) in CloudBank.banks(weather).enumerated() {
                let dir=(i.isMultiple(of:2) ? 1 : -1)*mirror
                var x=960-dir*(gaps[i]+pick(-123...123))
                var w=widths[i]+pick(-117...117)
                var z=h-(levels[i]+pick(-31...31))*h/1000
                var amp=max(15,min(z+180,h*sizes[i]*scale/81000))
                // Alter relative spacing and height inside the silhouette.
                // Both sides of a shared arc must call exactly this map.
                let shift=Double(pick(-81...81)),tilt=Double(pick(-19...19))
                let phase=Double(pick(0...628))/100
                func warp(_ u:Int,_ a:Int) -> (Int,Double) {
                    let t=Double(u)/1000
                    let along=Double(u)+shift*sin(t * .pi)+23*sin(8*t+phase)
                    let up=Double(a)*(1+tilt*(t-0.5)/100+0.12*sin(10*t+phase))
                    return (x+dir*Int((Double(w)*(along-500)/1000).rounded()),up/100)
                }
                // Frame billows inside the opening under the eave. The
                // canopy is a line, so fitting the control hull keeps the
                // complete curve inside it. Shear changes x as well as y.
                if let canopy,i>=2 {
                    let edge=canopy.y ?? 240,rise=canopy.rise ?? -130
                    let opening=h-edge-rise*x/1920
                    if opening>=130,z-amp<edge+rise*x/1920+24 {
                        z=max(z,h-max(h/5,opening*(i==3 ? 39 : 47)/100))
                        let ratio=max(54,min(100,(z-h+opening)*100/amp))
                        w=w*ratio/100
                        x=min(1920-w/3,max(w/3,x))
                        let tilt=Double(rise)/1920
                        var limit=Double(amp)
                        for stroke in [bank.body,bank.front,bank.back,bank.trail] {
                            stroke.visit { u,a in
                                let (px,up)=warp(u,a)
                                let slope=up*(1+tilt*Double(shear)/100)
                                guard slope>0 else { return }
                                let room=Double(z-edge-19)-tilt*Double(px)
                                limit=min(limit,room/slope)
                            }
                        }
                        amp=max(15,Int(limit.rounded(.down)))
                    }
                }
                func project(_ u:Int,_ a:Int) -> String {
                    let (px,up)=warp(u,a)
                    let dy=Int((Double(amp)*up).rounded())
                    return point(px+dy*shear/100,z-dy)
                }
                let heat=max(0,100-abs(keyX-x)/15)
                let facing=min(100,max(0,50+(keyX-x)*dir/13))
                // Keep the local air colour in the shadows. Only the
                // sunward planes and the bounce below take the horizon hue.
                let mist=mix(top,lit,62-i*12)
                let cool=mix(reflectedAir,dark,(storm ? 18 : 4)+i*(storm ? 16 : 6))
                let body=mix(mist,cool,[19,54,78,100][i])
                let sun=mix(fire,lit,36+heat/2)
                let amber=mix(mist,sun,60+heat/4)
                let baseLight=mix(body,amber,storm ? 43-i*8 : 62)
                let shadow=mix(body,dark,storm ? 20 : 4)
                let highlight=mix(body,sun,(i==3 && storm ? 13 : 43)+facing/2)
                let counter=mix(shadow,sun,(100-facing)/2)
                let tail=storm && i==3 ? mix(body,top,68) : mix(baseLight,sun,veil ? 34 : 19)
                path(tail,bank.trail.line(project))
                path(veil ? mix(top,mist,59) : body,bank.body.line(project))
                // Spend the remaining washes on the two larger banks.
                // A low sun lights the underside of a storm, while daylight
                // rolls across the crown of a fair-weather cloud.
                if i>=2,lights.count<lightBudget { fade(veil ? amber : baseLight) }
                let graded=i>=2 && !veil && lights.count<lightBudget
                let crown=storm ? mix(body,highlight,36) : mix(highlight,lit,54)
                let bounce=storm ? mix(highlight,lit,28) : mix(body,highlight,56)
                path(graded ? crown : highlight,bank.front.line(project))
                if graded { fade(bounce) }
                path(veil ? mix(top,amber,45) : counter,bank.back.line(project))
            }
        }

        // Traverse the same two handles in either direction on an exposed
        // edge. On water preserve the horizontal parameterisation but
        // shorten the relief to the neighbouring reflected heights.
        func crestEdge(_ hill:MountainRange,_ a:Int,_ b:Int,water:[Int]?=nil) -> String {
            let i=min(a,b),x=MountainRange.x
            let levels=water ?? hill.crest
            let target=point(x(b),levels[b])
            guard let elbow=hill.bends[i] else { return " L "+target }
            func control(_ u:Int,_ v:Int) -> String {
                let z=levels[i]*(14-u)+levels[i+1]*u
                let chord=Int(floor(Double(z)/14))
                return point(x(i)+u,chord-(water==nil ? v : 0))
            }
            let p=control(elbow.x1,elbow.lift1),q=control(elbow.x2,elbow.lift2)
            return " C "+(a<b ? p+" "+q : q+" "+p)+" "+target
        }

        // A summit centred above the crown can still read as part of
        // the head even when the central ray misses the silhouette. Score
        // the entire head width, including both flanks and the turn arc.
        private func skylineOffset(_ ridge:[Int]) -> Int {
            func cost(_ shift:Int) -> Int {
                var worst=0,total=0
                for mark in portraitMarks {
                    let centre=(mark+244+7)/14-shift
                    guard centre>=11,centre+11<ridge.count else { return Int.max }
                    let span=ridge[(centre-6)...(centre+6)]
                    let high=span.min() ?? 0,low=span.max() ?? 0
                    // Prefer a valley below the shoulders or a broad
                    // unbroken plane above the hair. A diagonal across
                    // the entire face is worse than a near tangent.
                    let intrusion=max(0,min(low-332,500-high))
                    var summit=0,variation=0
                    for dx in -6...6 {
                        let j=centre+dx
                        let rise=min(ridge[j-5],ridge[j+5])-ridge[j]
                        let weight=9-abs(dx)
                        let visible=max(0,min(100,ridge[j]-164,526-ridge[j]))
                        summit=max(summit,rise*visible*weight)
                        variation+=abs(ridge[j-1]-ridge[j+1])*visible*weight
                    }
                    let risk=intrusion*1300+summit*3+variation/3
                    worst=max(worst,risk)
                    total+=risk
                }
                return worst+total/portraitMarks.count+abs(shift)*1900
            }
            var offset=0,best=cost(0)
            guard best>0 else { return 0 }
            // -244...2164 of coverage leaves twenty units of overscan.
            for step in -16...16 where step != 0 {
                let next=cost(step)
                if next<best { best=next; offset=step }
            }
            return offset
        }

        // When translation alone cannot clear a stationary actor, carry
        // the surrounding slope through the busy area at lower contrast
        // in relief. Do this once, before cutting panels, facets and the
        // reflected shore, so the ink and water use identical contours.
        private func quietShoulder(_ ridge:inout [Int],base:Int,height:Int) {
            guard portraitMarks.count==1,let mark=portraitMarks.first else { return }
            let centre=(mark+244+7)/14
            let band=ridge[(centre-6)...(centre+6)]
            guard let high=band.min(),let low=band.max(),low>332,high<500 else { return }
            let above=max(base-height,322),below=min(base-4,510)
            let up=low-above+max(0,above-332)*4
            let down=below-high+max(0,500-below)*4
            let ceiling=up<down
            let target=ceiling ? above : below
            let change=ceiling ? low-target : target-high
            guard change>0,change<=min(116,height*3/4) else { return }
            for j in (centre-16)...(centre+16) {
                let w=min(1,Double(16-abs(j-centre))/10)
                let edge=ceiling ? min(0,target-ridge[j]) : max(0,target-ridge[j])
                let offset=Double(edge)*w*w*(3-2*w)
                // Retain the small breaks of the original rock surface.
                ridge[j]+=Int((offset*0.90).rounded())
            }
        }

        func ridge(_ y:Int,_ relief:Int) {
            let tint=b.tint ?? mix(dark,air,60)
            let floor=min(1320,y+212),height=min(y+284,relief)
            let count=MountainRange.span*MountainRange.panels
            let x=MountainRange.x
            var ridge=[Int](repeating:y,count:count+1)
            // A summit divides two basins. Keep the broad slope under the
            // smaller changes of direction, especially on a low ridge.
            func shoulder(_ a:Int,_ z:Int,_ rough:Int) {
                guard z>a+1 else { return }
                let m=(a+z)/2
                let line=(ridge[a]*(z-m)+ridge[z]*(m-a))/(z-a)
                let chip=pick(-rough...rough)
                ridge[m]=min(y,max(y-height,line+chip))
                let next=rough*3/5
                shoulder(a,m,next)
                shoulder(m,z,next)
            }
            var peaks=[(left:Int,top:Int,right:Int)]()
            var start=0
            ridge[0]=y-height/4
            while start<count {
                let end=min(count,start+pick(19...41))
                ridge[end]=y-height*pick(5...34)/100
                if end-start>=8 {
                    let top=start+(end-start)*pick(25...72)/100
                    ridge[top]=y-height*pick(62...100)/100
                    shoulder(start,top,height/5)
                    shoulder(top,end,height/5)
                    peaks.append((start,top,end))
                } else { shoulder(start,end,height/10) }
                start=end
            }
            // Break the long incline with a subordinate outcrop on its
            // shoulder. Its higher lip and the saddle beside it belong to
            // the terrain, before either the sun or the lake sees it.
            for peak in peaks where y-ridge[peak.top]>=44 {
                let depth=y-ridge[peak.top]
                for dir in [-1,1] {
                    let steps=dir<0 ? peak.top-peak.left : peak.right-peak.top
                    guard steps>=6 else { continue }
                    let j=pick(2...min(steps-2,steps*2/3))
                    let shoulder=peak.top+dir*j
                    let rise=depth*pick(4...14)/100
                    let saddle=shoulder-dir
                    ridge[saddle]=min(y,ridge[saddle]+rise/4)
                    ridge[shoulder]=max(ridge[peak.top]+3,ridge[shoulder]-rise)
                    let lip=shoulder+dir
                    ridge[lip]=max(ridge[shoulder]+1,ridge[lip]-rise*3/4)
                }
            }
            // Shift the intact range into the overscan before cutting
            // panels or inking its spurs. Keep the skyline continuous
            // across the cast, even when someone walks through a valley.
            if !portraitMarks.isEmpty,height>=44 {
                let shift=skylineOffset(ridge)
                if shift != 0 {
                    let moved=peaks.compactMap { p -> (left:Int,top:Int,right:Int)? in
                        let lo=max(0,p.left+shift),hi=min(count,p.right+shift),tip=p.top+shift
                        guard tip-lo>=2,hi-tip>=2 else { return nil }
                        return (lo,tip,hi)
                    }
                    if moved.count>=4 {
                        let source=ridge
                        ridge=source.indices.map { source[min(count,max(0,$0-shift))] }
                        peaks=moved
                    }
                }
                quietShoulder(&ridge,base:y,height:height)
            }
            // The lake sees the same silhouette. Lighting cannot move
            // the crest or change the spacing of the spurs.
            let pigment=mix(tint,air,distance*18/100)
            // Round over some shoulders, retaining a few straight breaks.
            // Lift only above the chord so inset brushwork is still inside.
            // At most two cubic edges in three keep even a full panel
            // inside the scenery grammar's 1,200-byte limit.
            var bends=[MountainRange.Bend?]()
            for j in 0..<count {
                let rise=abs(ridge[j+1]-ridge[j])
                guard j%3 != 0,rise>=3,height>=44 else { bends.append(nil);continue }
                let lift=pick(1...min(8,1+rise/3))
                let turn=ridge[j]<ridge[j+1]
                bends.append(.init(x1:pick(2...7),x2:pick(8...13),
                                   lift1:turn ? lift : 0,lift2:turn ? 0 : lift))
            }
            let hill=MountainRange(crest:ridge,bends:bends,pigment:pigment,base:y)
            shore=hill
            let high=ridge.min() ?? y
            let vapour=mix(air,mix(fire,lit,77),52+distance/4)
            func haze(_ z:Int) -> String {
                mix(pigment,vapour,max(0,min(100,(z-high)*100/(floor-high))))
            }
            // A low platform can start below the normal valley wash.
            // Extend only the four backing panels under its 16-unit lip.
            // Keep the first move at the original foot for haze grading.
            let backing=max(floor,(pavingEdge ?? 0)+16)
            for i in 0..<MountainRange.panels {
                let indices=MountainRange.indices(i)
                let a=indices.lowerBound,end=indices.upperBound
                var line=point(x(a),floor)
                line+=" L "+point(x(a),ridge[a])
                for j in indices.dropFirst() { line+=crestEdge(hill,j-1,j) }
                let top=ridge[a...end].min() ?? y
                line+=" L "+point(x(end),backing)
                if backing>floor { line+=" L "+point(x(a),backing) }
                path(haze(top),line)
                if lights.count<lightBudget { fade(vapour) }
            }
            func score(_ i:Int) -> Int { ridge[i]+max(0,-x(i),x(i)-1920) }
            let ranked=peaks.sorted { score($0.top)<score($1.top) }
            let terrainSeed=seed
            let visible=ranked.prefix(4)
            var glints=[String](),folds=[String]()
            for peak in visible {
                let i=peak.top
                let side=x(i)<keyX ? 1 : -1
                let shade=min(18,side>0 ? i-peak.left : peak.right-i)
                let sun=min(17,side>0 ? peak.right-i : i-peak.left)
                let depth=y-ridge[i]
                let cast=pick(48...79)
                let heat=max(0,100-abs(x(i)-keyX)/14)
                // A shoulder projects a long rib into the valley. A
                // saddle between two shoulders exposes a short gully.
                // Both passes on a flank share the same erosion profile.
                func relief(_ dir:Int,_ steps:Int) -> [Int] {
                    (0...steps).map { j in
                        let k=i+dir*j
                        let drop=ridge[max(0,k-1)]+ridge[min(count,k+1)]-2*ridge[k]
                        let spur=drop*166/max(32,depth)
                        return min(113,max(62,pick(72...104)+spur))
                    }
                }
                let lee=relief(-side,shade),sunward=relief(side,sun)
                // Both sides of the projecting spur meet on the same
                // ledges. Measure their depth below the local skyline
                // so a shallow saddle cannot leak.
                let reach=min(sun-1,min(6,max(0,depth/24)))
                // Let the local rock decide where a shelf interrupts a
                // steep pitch. Distribute the total drop over unequal
                // steps without reversing the downhill direction.
                let steps=(0..<reach).map { j -> Int in
                    let k=i+side*j
                    let run=ridge[k+side]-ridge[k]
                    let grain=sunward[j+1]-sunward[j]
                    return min(194,max(14,85+run*2+grain*3))
                }
                let weight=max(1,steps.reduce(0,+))
                var divide=[0],ledges=[String](),travel=0
                for j in 1..<(reach+1) {
                    let k=i+side*j,prior=k-side
                    travel+=steps[j-1]
                    let drop=depth*cast*travel/(112*weight)
                    let fall=ridge[k]-ridge[i]
                    let start=ridge[prior]+divide[j-1]
                    let lip=max(start+1,ridge[k]+max(2,drop-fall*3/5))
                    let end=min(floor-1,lip)
                    divide.append(end-ridge[k])
                    // Both faces share this curve. Keep its control
                    // between the terrain chord and the straight line
                    // joining the ledges. The lee face can't fold over it.
                    let at=7+(sunward[j]-88)/8
                    let roof=Int(ceil(Double(ridge[prior]*(14-at)+ridge[k]*at)/14))
                    let seam=Int(ceil(Double(start*(14-at)+end*at)/14))
                    let turn=max(0,min(9,(steps[j-1]-36)/14))
                    let control=point(x(prior)+side*at,min(seam,max(roof,start,seam-turn)))
                    ledges.append(" Q "+control+" "+point(x(prior),start))
                }
                // Trace the skyline at its original samples. Negative
                // columns extend the lee face across the projected spur.
                // Reserve both boundaries before adding eroded edges.
                func facet(_ dir:Int,_ ribs:[Int],_ amount:Int,overlap:Int=0,focus:Int?=nil,litFace:Bool=false,
                           _ edges:(Int,Int,Int)->(Int,Int)) -> (String,Int) {
                    var outer="",inner=[String]()
                    let n=min(ribs.count-1,22-overlap)
                    let first=focus.map { max(0,$0-3) } ?? -overlap
                    let last=focus.map { min(n,$0+2) } ?? n
                    var bottom=ridge[i],spare=47-2*(last-first)
                    var previous=(x:x(i),top:ridge[i],foot:ridge[i])
                    for j in first...last {
                        let k=i+dir*j,z=ridge[k]
                        let (lo,hi)=edges(j,n,j<0 ? sunward[-j] : ribs[j])
                        let a=min(floor-1,z+max(0,lo))
                        let b=min(floor,max(a+1,z+hi))
                        if j == first { outer=point(x(k),a) }
                        else if j<=0,overlap>0 { outer+=ledges[-j] }
                        else if a==z,previous.top==ridge[k-dir] {
                            outer+=crestEdge(hill,k-dir,k)
                        } else { outer+=" L "+point(x(k),a) }
                        if j>max(first,dir==side ? reach : 0),spare>=2,min(b-a,previous.foot-previous.top)>5,pick(0...99)<amount {
                            // A stroke travels down the slope before
                            // returning towards the ridge. Preserve the
                            // narrow tip even when the surface tilts.
                            let t=pick(8...12)
                            let edge=(previous.foot*(14-t)+b*t+7)/14
                            inner.append(" L "+point(previous.x+dir*t,edge))
                            let back=t-pick(3...7)
                            let roof=(previous.top*(14-back)+a*back+13)/14
                            let toe=(previous.foot*(14-back)+b*back)/14
                            let cut=max(1,(toe-roof)*pick(60...89)/100)
                            inner.append(" L "+point(previous.x+dir*back,roof+cut))
                            spare-=2
                        }
                        if litFace,j<reach { inner.append(ledges[j]) }
                        else { inner.append(" L "+point(x(k),b)) }
                        previous=(x(k),a,b)
                        bottom=max(bottom,b)
                    }
                    return (outer+inner.reversed().joined(),bottom)
                }
                let ink=mix(haze(ridge[i]),dark,51-distance/4)
                let (face,foot)=facet(-side,lee,50,overlap:reach) { j,n,spur in
                    if j<0 {
                        let cut=divide[-j]
                        let thickness=depth*cast*(reach+j)/(82*reach)
                        return (cut,cut+thickness)
                    }
                    let t=j*100/n
                    let flank=min(100,104-t)
                    let wall=depth*cast*flank/10000
                    return (0,max(2,wall*(150+spur)/230))
                }
                path(ink,face)
                if lights.count<lightBudget { fade(haze(foot)) }
                let reflected=mix(fire,lit,42+heat/3)
                let (plane,_)=facet(side,sunward,53,litFace:true) { j,n,spur in
                    let t=j*100/n
                    let thickness=depth*(100-t)*spur/13000
                    if j<=reach { return (0,divide[j]) }
                    return (0,max(1,thickness))
                }
                let wash=mix(haze(ridge[i]+depth/4),reflected,20+heat/4-distance/14)
                glints.append("\(wash) M \(plane) Z")
                // The ledge with the greatest local drop interrupts
                // the shadow. Its sunward wall narrows to a long point
                // down the valley, split by a few darker clefts.
                let shoulder=(1..<max(2,shade*2/3)).max { a,b in
                    func lip(_ j:Int) -> Int {
                        let k=i-side*j
                        return ridge[k+side]+ridge[k-side]-2*ridge[k]-(ridge[k]-ridge[i])/6
                    }
                    return lip(a)<lip(b)
                } ?? 1
                let (fold,_)=facet(-side,lee,77,focus:shoulder) { j,n,spur in
                    let offset=abs(j-shoulder)
                    let rise=depth*offset*(j<shoulder ? 11 : 20)/100
                    let drop=max(0,51-offset*(j<shoulder ? 17 : 26))
                    // A short flank can clip the shoulder before the
                    // taper finishes. Close it at the summit or saddle.
                    let width=(j==0 || j==n) ? 0 : depth*drop*spur/10200
                    return (rise,rise+width)
                }
                let reflectedShade=mix(haze(ridge[i]+depth/4),reflected,11+heat/8)
                folds.append("\(reflectedShade) M \(fold) Z")
                let (rim,_)=facet(side,sunward,83) { j,n,spur in
                    let t=j*100/n
                    let skim=(100-t)*depth*max(5,spur-55)/70000
                    return (0,max(1,j<=reach ? min(divide[j],skim) : skim))
                }
                let light=mix(wash,lit,23+heat/3-distance/8)
                folds.append("\(light) M \(rim) Z")
            }
            accents=glints+folds
            guard let gap=valleyGap,accents.count==12,height>=44 else { return }
            // Lighting changes the number of chips along the facets.
            // Continue from the terrain seed so turning the key light
            // cannot move a foothill or the silhouette in the lake.
            seed=terrainSeed
            lowerSlopes(hill,peaks:ranked,gap:gap)
        }

        private func lowerSlopes(_ hill:MountainRange,peaks:[(left:Int,top:Int,right:Int)],gap:Int) {
            let ridge=hill.crest,y=hill.base,x=MountainRange.x
            let count=ridge.count-1
            for peak in peaks.prefix(10) {
                let depth=y-ridge[peak.top]
                guard depth>=32 else { continue }
                let longSide=peak.right-peak.top>peak.top-peak.left ? 1 : -1
                let centre=peak.top+longSide*pick(2...7)
                // A steep scarp faces the parent summit. Carry the other
                // flank towards the valley on a longer, broken shelf.
                let short=pick(8...14),long=pick(21...29)
                let a=max(0,centre-(longSide>0 ? short : long))
                let z=min(count,centre+(longSide>0 ? long : short))
                guard centre-a>=4,z-centre>=4 else { continue }
                let rise=min(130,depth*pick(31...58)/100)
                let level=y+gap*pick(3...41)/100
                let toe=y+min(198,60+depth/3+gap*2/3)
                let summit=level-rise
                let saddle=pick(21...44),lip=saddle+pick(10...23)
                let notch=pick(23...48),outcrop=notch-pick(7...21)
                let ledge=pick(44...72)
                var levels=[Int](),drift=0
                for j in a...z {
                    let t=abs(j-centre)*100/(j<centre ? centre-a : z-centre)
                    let fall:Int
                    if (j-centre)*longSide>0 {
                        if t<saddle { fall=notch*t/saddle }
                        else if t<lip { fall=notch+(outcrop-notch)*(t-saddle)/(lip-saddle) }
                        else {
                            let u=(t-lip)*100/(100-lip)
                            fall=outcrop+(100-outcrop)*u*(65+u*35/100)/10000
                        }
                    } else {
                        fall=t<ledge ? 72*t/ledge : 72+28*(t-ledge)/(100-ledge)
                    }
                    drift=drift/2+pick(-6...6)
                    let worn=(ridge[j]-ridge[max(0,j-1)])/4
                    let height=summit+(toe-summit)*fall/100+drift+worn
                    levels.append(min(toe-1,max(ridge[j]+6,height)))
                }
                levels[0]=toe
                levels[z-a]=toe
                let crown=levels.indices.min(by:{ levels[$0]<levels[$1] }) ?? 0
                let side=x(a+crown)<keyX ? 1 : -1
                let run=min(14,crown,z-a-crown)
                guard levels[crown]<level,run>=3 else { continue }
                let wood=mix(hill.pigment,dark,pick(22...36)+(level-y)/8)
                let line=levels.indices.map { point(x(a+$0),levels[$0]) }
                // Round selected shoulders with the same quadratic in
                // either direction. Both the point and its control stay
                // below the chord of the parent ridge.
                var edges=[String]()
                for j in 0..<(z-a) {
                    let lift=pick(0...8)
                    if lift<3 { edges.append(" L ");continue }
                    let k=a+j
                    let roof=(ridge[k]+ridge[k+1]+1)/2+3
                    let mid=(levels[j]+levels[j+1])/2
                    edges.append(" Q "+point(x(k)+7,max(roof,mid-lift))+" ")
                }
                var face=line[0]
                for j in edges.indices { face+=edges[j]+line[j+1] }
                accents.append("\(wood) M "+face+" Z")
                // Broken skylight on just the sunward bank. Both edges
                // follow the same samples and meet at the two tips.
                var upper=line[crown],lower=[String]()
                for j in 1...run {
                    let k=crown+side*j
                    upper+=edges[min(k,k-side)]+line[k]
                    if j<run {
                        let width=rise*pick(16...50)*(run-j)/(100*run)
                        lower.append(point(x(a+k),min(toe,levels[k]+max(1,width))))
                    }
                }
                let gleam=mix(wood,mix(fire,lit,68),46)
                accents.append("\(gleam) M "+upper+" L "+lower.reversed().joined(separator:" L ")+" Z")
            }
        }

        // Reuse the actual district plots. The water compresses the
        // silhouette into the distance, leaving broken shafts of light
        // under the rooms that were painted on the front row.
        func cityReflection(_ y:Int,_ surface:String,_ deep:String) {
            guard facades.count==7,facades.enumerated().allSatisfy({ index,block in
                block.plots.count==(index<3 ? 8 : 7) && (1...8).contains(block.lights.count)
            }),paths.count<=5 else { return }
            func projection(_ roof:Int) -> Int {
                let height=max(0,y-roof)
                return min(1310-y,max(3,height*60/(100+height/10)))
            }
            for (index,block) in facades.enumerated() {
                let far=index<3
                let ink=mix(surface,block.walls,far ? 29 : 45)
                var shadows=[[String]]()
                for plot in block.plots {
                    let z=y+projection(plot.roof)
                    let scale=max(1,min(8,(plot.end-plot.start)/8))
                    let shift=scale*(plot.corner-v)/1900
                    shadows.append([point(plot.start,y),point(plot.end,y),
                        point(plot.end+shift-scale,z),point(plot.start+shift+scale,z-pick(0...min(8,(z-y)/2)))])
                }
                shapes(ink,shadows)
                if !far,lights.count<lightBudget { fade(mix(surface,deep,21)) }
            }
            for block in facades.dropFirst(3) {
                var panes=[[String]](),sparks=[[String]]()
                for plot in block.plots {
                    let x=plot.pane,cut=x+plot.width
                    let a=y+max(1,projection(plot.sill)/2)
                    let bottom=max(a+1,y+projection(plot.roof)*pick(66...93)/100)
                    let shift=max(1,min(7,plot.width/4))
                    panes.append([point(x,a),point(cut,a),point(cut-shift,bottom),point(x,bottom-1)])
                }
                for room in block.lights {
                    let z=y+projection(room.y)
                    // A point light breaks across the nearest wave
                    // crests. Stretch along the water, shortening to a
                    // hairline at the bank. Its centre still belongs to
                    // the actual window, independent of camera motion.
                    let distance=z-y
                    let half=min(24,max(5,room.width*3/4+distance/20))
                    let centre=room.x+room.width/2+(z%5)-2
                    let height=min(4,1+distance/47)
                    let slant=centre<keyX ? -1 : 1
                    sparks.append([point(centre-half,z),point(centre+half/3,z-1),
                                   point(centre+half,z+slant),point(centre-half/3,z+height)])
                }
                shapes(mix(surface,block.glass,36),panes)
                shapes(mix(surface,block.rooms,windowLight==nil ? 48 : 76),sparks)
            }
            mirroredCity=true
        }

        func lake(_ y:Int) {
            let c=b.tint ?? air
            let surface=mix(c,lit,63)
            bar(surface,-260,y,2440,1360-y)
            fade(c)
            if let shore,shore.base<=y,y-shore.base<=212 {
                // Preserve the horizontal bearing of each mountain. Small
                // waves shorten and fragment the reflected silhouette.
                let reflection=mix(surface,shore.pigment,47)
                let x=MountainRange.x
                let spans=shore.crest.map { z in
                    max(2,min(1320-y,(y-z)*pick(48...63)/100))
                }
                let extent=spans.max() ?? 2
                let reflectedEdge=spans.map { y+$0 }
                let water=mix(surface,c,extent*100/(1360-y))
                for i in 0..<MountainRange.panels {
                    let indices=MountainRange.indices(i)
                    var line=point(x(indices.lowerBound),y)
                    line+=" L "+point(x(indices.lowerBound),reflectedEdge[indices.lowerBound])
                    for j in indices.dropFirst() { line+=crestEdge(shore,j-1,j,water:reflectedEdge) }
                    line+=" L "+point(x(indices.upperBound),y)
                    let bottom=indices.map { spans[$0] }.max() ?? 2
                    if lightBudget>MountainRange.panels {
                        path(reflection,line)
                        fade(mix(reflection,water,bottom*100/extent))
                    } else {
                        path(mix(reflection,water,65),line)
                    }
                }
            }
            if brushOnly,!facades.isEmpty { cityReflection(y,surface,c) }
            if landmark || ferryWater,brushOnly,y<990 {
                // Stage the large water planes before the fine broken
                // highlights. They get broader and deeper toward the
                // observer. The shore reflection remains visible between
                // them, even in a narrow gap behind a paved embankment.
                let depth=max(98,min(440,(pavingEdge ?? 1080)-y))
                #if ANIMUSE_FILM_HOST
                if let band=riverWindow,GLM54LiveTest.enabled {
                    print("Online river rail · water \(y) · crest window \(band.lowerBound)–\(band.upperBound)")
                }
                #endif
                let trough=mix(surface,dark,56)
                let ridge=mix(surface,windowLight != nil ? air : lit,63)
                func swell(_ x:Int,_ distance:Int,_ span:Int,_ height:Int,_ paint:String,_ rim:Bool) {
                    // Pull the large middle swells into the visible
                    // water. Leave the other reflections on their own
                    // perspective lines above and below the handrail.
                    let mid,thick:Int
                    if let window=riverWindow,(39...67).contains(distance) {
                        let span=window.upperBound-window.lowerBound
                        mid=window.lowerBound+span*(distance-28)/50
                        thick=max(7,min(span/4,height*depth/100))
                    } else {
                        mid=y+depth*distance/100
                        thick=max(5,height*depth/100)
                    }
                    let skew=pick(-4...4)
                    func p(_ along:Int,_ drop:Int) -> String {
                        point(x+span*along/100,max(y+1,mid+thick*drop/100+skew*along/100))
                    }
                    let a=pick(21...39),b=pick(54...76)
                    let lead="\(p(0,0)) Q \(p(a-9,-8)) \(p(a,-34)) L \(p(a-6,-29)) "
                    let crest="Q \(p(b-12,-65)) \(p(b,-28)) Q \(p(87,-3)) \(p(100,0)) "
                    let heel="Q \(p(b,19)) \(p(b-8,59)) L \(p(b-1,22)) Q \(p(a,72)) \(p(0,0))"
                    path(paint,lead+crest+heel)
                    if lights.count<lightBudget { fade(mix(paint,surface,64)) }
                    if rim {
                        path(ridge,"\(p(a-5,-29)) Q \(p(b-15,-61)) \(p(b+6,-19)) L \(p(b-3,-24)) L \(p(b+1,-16)) Q \(p(b-17,-44)) \(p(a-5,-29))")
                    }
                }
                swell(-176,14,1024,9,mix(surface,trough,62),false)
                swell(930,19,1162,11,mix(surface,trough,76),true)
                swell(360,39,1126,17,trough,true)
                swell(-130,55,862,19,mix(surface,trough,68),false)
                swell(1116,67,990,21,trough,true)
                swell(25,88,1294,25,mix(trough,c,29),true)
            }
            // Blades of light get wider and less frequent towards the
            // camera. Keep their upper tips below the shore at any zoom.
            let remaining=35-paths.count
            for i in 0..<remaining {
                let t=i*100/remaining
                let z=y+4+max(0,1075-y)*t*t/10000
                let x=i%4==1 ? min(1760,max(-45,keyX+pick(-271...171))) : pick(-55...1860)
                let w=pick(98...246)*(105+t)/100
                let d=min(z-y,2+pick(1...6)*t/75)
                let base=mix(surface,c,min(100,(z-y)*100/(1360-y)))
                let hot=abs(x+w/2-keyX)<w
                let hue=i%4==0 ? mix(base,c,54) : mix(base,lit,hot ? 93 : pick(36...73))
                poly(hue,x,z,x+w/4,z-1,x+w/3,z-d,x+w,z,x+w*3/5,z+1,x+w*2/3,z+d,x+w/6,z+1)
            }
        }

        func pagoda(_ x:Int,_ y:Int,_ scale:Int,_ tiers:Int) {
            let c=b.tint ?? dark,edge=mix(c,air,48)
            let step=max(8,scale*84/(100*tiers))
            let spire=y-step*tiers
            let base=scale*18/100
            poly(c,x-base,y,x+base,y,x+base*6/5,y+step/3,x-base*6/5,y+step/3)
            for i in 0..<tiers {
                let z=y-step*(i+1),e=z+step/3
                let w=scale*(30-15*i/tiers)/100
                let a=w*51/100
                let ledge=z+step*9/10,lip=max(2,step/14)
                let side=a+a/5
                poly(c,x-a,e,x+a,e,x+a,ledge,x+side,ledge,x+side,ledge+lip,x+a,ledge+lip,
                     x+a,z+step+step/3,x-a,z+step+step/3,x-a,ledge+lip,x-side,ledge+lip,x-side,ledge,x-a,ledge)
                poly(mix(c,air,18),x,e,x+a,e,x+a,ledge,x+side,ledge,x+side,ledge+lip/2,
                     x-side,ledge+lip/2,x-side,ledge,x,ledge)
                let window=max(2,a/7)
                let glow=mix(fire,lit,pick(10...60))
                var line=point(x-a,e+step/5)
                for j in [-4,-2,0,2,4] {
                    let u=x+j*a/6,base=e+step/5
                    let sill=base+step/4
                    line += " L \(point(u,base)) L \(point(u,sill)) L \(point(u+window/3,sill)) L \(point(u+window/3,base+1))"
                    line += " L \(point(u+window*2/3,base+1)) L \(point(u+window*2/3,sill)) L \(point(u+window,sill)) L \(point(u+window,base))"
                }
                path(glow,line)
                // Alternating convex ridges and lifted corners of the eaves.
                let tip=z-step/12
                let crest=i==tiers-1 ? z-step/2 : z-step/8
                path(c,"\(point(x-w,tip)) Q \(point(x-a,e)) \(point(x,crest)) Q \(point(x+a,e)) \(point(x+w,tip)) Q \(point(x+w*4/5,e)) \(point(x,e+step/8)) Q \(point(x-w*4/5,e)) \(point(x-w,tip))")
                fade(mix(c,air,27))
                path(edge,"\(point(x-w,tip)) Q \(point(x-a,e)) \(point(x,crest)) L \(point(x,crest+step/14)) Q \(point(x-a,e+step/7)) \(point(x-w,tip))")
            }
            poly(c,x-scale/30,spire,x,y-scale,x+scale/30,spire)
            oval(c,x,spire-scale/12,max(1,scale/49),max(1,scale/49))
            bar(edge,x-base,y,base*2,max(1,step/16))
        }

        /// The same 33 slots as the distant silhouette. Six for the
        /// footing and trunk, then a branch, foliage and a broken sunlit
        /// plane for each of eight boughs and the leader.
        func layeredPine(_ x:Int,_ foot:Int,_ height:Int,_ lean:Int) {
            let c=b.tint ?? dark
            let shade=mix(c,dark,42),glaze=mix(air,lit,47)
            let sun=keyX<x ? -1 : 1
            let paved=pavingEdge.map { foot >= $0 } ?? false
            // A timber deck cannot have a root cutout like a footpath.
            // Raise the trunk to the soil while preserving its crown,
            // projected footprint, wind anchor and four fixed base paths.
            let tub=paved && planter && (214...790).contains(height) ? min(117,height/5) : 0
            let scale=height-tub,y=foot-tub
            func offset(_ u:Int) -> Int { u*scale/1000 }
            func ground(_ u:Int,_ v:Int) -> String { point(x+offset(u),y+offset(v)) }
            func spine(_ t:Int) -> Int {
                let f=Double(t)
                let bend=0.043*sin(f/108)+0.013*sin(f/53)
                return x+lean*t/1000+Int(Double(scale)*bend)
            }
            func p(_ t:Int,_ d:Int) -> String { point(spine(t)+offset(d),y-offset(t)) }

            // Cast a short contact shadow away from the key. A curb sits
            // flush with the paving. On open ground the roots fan out.
            let tail = -sun
            let heel=mix(dark,c,30)
            if tub>0 {
                let bottom=tub*4/5,top=tub+9,lip=max(5,tub/8)
                let body=mix(mix(dark,fire,42),air,17)
                let stone=mix(body,lit,31),rim=mix(body,lit,54)
                let cold=mix(dark,body,25)
                func base(_ u:Int,_ z:Int) -> String { point(x+sun*u,y+z) }
                let cast=point(x+tail*bottom,foot+lip)
                path(heel,"\(base(bottom,tub-6)) Q \(base(0,tub-2*lip)) \(base(-bottom,tub-lip)) " +
                     "L \(base(-top*2,tub+lip)) Q \(cast) \(base(2,tub+lip)) Q \(base(bottom,tub+lip)) \(base(bottom,tub-6))")
                if lights.count<lightBudget { fade(mix(heel,air,26)) }
                path(cold,"\(base(-top,-lip)) Q \(base(0,-3*lip)) \(base(top,-lip)) " +
                     "L \(base(top,lip)) L \(base(top-7,lip+4)) L \(base(bottom,tub-lip)) " +
                     "Q \(base(bottom-2,tub+lip)) \(base(-bottom,tub-lip)) " +
                     "L \(base(-top+7,lip+4)) L \(base(-top,lip))")
                if lights.count<lightBudget { fade(body) }
                path(stone,"\(base(top-9,lip+4)) L \(base(bottom-3,tub-lip)) " +
                     "Q \(base(bottom/2,tub)) \(base(0,tub-lip/2)) L \(base(0,lip*3)) " +
                     "Q \(base(top/2,lip*3)) \(base(top-9,lip+4))")
                path(rim,"\(base(-top,-lip)) Q \(base(0,lip+4)) \(base(top,-lip)) L \(base(top,lip-2)) " +
                     "Q \(base(0,lip*3)) \(base(-top,lip-3))")
            } else {
                path(heel,ground(-tail*118,3)+" Q "+ground(0,-21)+" "+ground(tail*117,2)
                     + " L "+ground(tail*296,27)+" L "+ground(tail*162,25)+" L "+ground(tail*201,34)
                     + " Q "+ground(tail*27,31)+" "+ground(-tail*118,3))
                if lights.count<lightBudget { fade(mix(heel,air,32)) }
            }
            if tub==0 && paved {
                let w=offset(134),r=offset(24)
                oval(mix(c,air,48),x,y,w,r)
                oval(shade,x,y,offset(112),offset(17))
                path(mix(c,glaze,53),ground(sun*134,0)+" Q "+ground(sun*128,-29)+" "+ground(-sun*55,-21)
                     + " Q "+ground(sun*101,-20)+" "+ground(sun*112,0))
            } else if tub==0 {
                path(mix(c,air,16),ground(-141,1)+" L "+ground(-84,-12)+" L "+ground(-47,-10)
                     + " L "+ground(-28,-24)+" L "+ground(90,-12)+" L "+ground(146,4)
                     + " L "+ground(12,15)+" L "+ground(-111,10))
                path(heel,ground(-119,7)+" L "+p(55,-7)+" L "+ground(126,9)
                     + " L "+ground(48,9)+" L "+ground(-18,15))
                path(mix(c,glaze,23),ground(sun*136,2)+" L "+p(48,sun*20)
                     + " L "+ground(sun*43,0)+" L "+ground(sun*93,-3))
            }
            let knots=[0,35,86,143,212,296,355,440,528,580,665,746,833,886,955,1000]
            func radius(_ t:Int) -> Int { max(5,38-t*35/1000)+max(0,80-t)/4 }
            func strip(_ a:(Int)->Int,_ b:(Int)->Int) -> String {
                let front=knots.map { p($0,a($0)) }
                let back=knots.reversed().map { p($0,b($0)) }
                return (front+back).joined(separator:" L ")
            }
            path(c,strip({ -radius($0) },radius))
            if lights.count<lightBudget { fade(mix(c,dark,65)) }
            path(mix(c,glaze,hasSolarKey ? 36 : 18),strip({ sun*radius($0) },{ t in
                sun*radius(t)*(4+abs((t/11)%7))/11
            }))
            if lights.count<lightBudget { fade(mix(c,air,18)) }

            var pads=[(ink:String,edge:String,light:String,cap:String)]()
            for i in 0...8 {
                let leader=i==8
                let side=i%2==0 ? -1 : 1
                let t=leader ? 886 : 267+76*i+pick(-22...22)
                let height=leader ? 954 : t+pick(32...102)
                let origin=spine(t),reach=side*offset(pick(220...387)*(15-i)/15)
                let middle=leader ? spine(1000) : origin+reach*76/100
                let width=leader ? offset(158) : abs(reach)*46/100+offset(pick(54...101))
                let z=y-offset(height)
                let h=leader ? offset(102) : offset(pick(69...116))
                // Taper to two separate supports within the pad. The
                // leader forks on one side of the last trunk segment.
                let limb=leader && middle>origin ? 1 : side
                let outside=middle+limb*width*(leader ? 5 : 3)/8
                let inside=middle+limb*width*(leader ? 1 : -3)/8
                let fork=origin+(outside-origin)*pick(37...51)/100
                let elbow=z+offset((height-t)*2/3+pick(-4...13))
                let knee=origin+(fork-origin)/2,heel=y-offset(t)+offset(pick(-4...21))
                let bend=fork+(outside-fork)*2/3,spur=(inside+fork)/2+limb*offset(9)
                let weight=offset(17-i)
                let branch=point(origin,y-offset(t)+weight)
                    + " Q "+point(knee,heel+weight)+" "+point(fork,elbow)
                    + " Q "+point(bend,elbow-weight)+" "+point(outside,z)
                    + " Q "+point(bend,elbow-2*weight)+" "+point(fork,elbow-weight)
                    + " Q "+point(spur,(elbow+z)/2)+" "+point(inside,z)
                    + " Q "+point(spur-limb*weight,(elbow+z)/2)+" "+point(fork-limb*weight,elbow-weight)
                    + " Q "+point(knee,heel-weight)+" "+point(origin,y-offset(t)-weight)
                path(shade,branch)

                let phase=Double(pick(0...62))/10
                var tips=[String](),arcs=[String](),returnEdge=[String]()
                // Vary the spacing of needle tips on a few larger lobes.
                // A curved approach to a sharp tip keeps a distinct edge
                // at close range without drawing every individual needle.
                for j in 0...32 {
                    let u=Double(j-16)/16
                    let pad=0.69+0.14*sin(9*u+phase)+0.09*cos(16*u-phase)
                    let rise=Int(Double(h)*(1-u*u)*pad)
                    let px=middle+width*(j-16)/16
                    let top=z-rise+(j%2==0 ? 0 : rise*pick(8...27)/100)
                    let mark=point(px,top)
                    tips.append(mark)
                    if j>0 {
                        if j%2==0 { arcs.append(" Q "+point(px-width/20,top)+" "+mark) }
                        else { arcs.append(" L "+mark) }
                    }
                    let depth=(z-top)*pick(18...51)/100
                    returnEdge.append(point(px,top+depth))
                }
                var edge=tips[0]+arcs.joined()
                for j in stride(from:15,through:1,by:-1) {
                    let px=middle+width*(j-8)/8
                    let base=z+h*pick(5...28)/100
                    if j%3==2 { edge+=" Q "+point(px+width/12,base)+" "+point(px,base) }
                    else { edge+=" L "+point(px,base) }
                }
                let ink=mix(shade,air,leader ? 20 : pick(1...13))
                let start=sun<0 ? pick(2...6) : pick(12...16)
                let end=start+pick(12...16)
                let cap=tips[start]+arcs[start..<end].joined()
                let back=returnEdge[start...end].reversed().joined(separator:" L ")
                let strength=(leader ? 55 : side==sun ? 41 : 20)+(hasSolarKey ? 0 : -10)
                pads.append((ink,edge,mix(ink,glaze,strength),cap+" L "+back))
            }
            // Lay the foliage over the complete branch structure, so
            // the next branch never cuts through a lower pad.
            for (i,pad) in pads.enumerated() {
                path(pad.ink,pad.edge)
                path(pad.light,pad.cap)
                if i%2==0,lights.count<lightBudget { fade(mix(pad.ink,air,18)) }
            }
        }

        func pine(_ x:Int,_ y:Int,_ scale:Int,_ lean:Int) {
            let c=b.tint ?? dark
            // Branches and tapering bark share a bent spine. Offsets in
            // thousandths keep small distant trees in the same proportions.
            func spine(_ t:Int) -> Int {
                x+lean*t/1000+Int(sin(Double(t)/104)*Double(scale)*0.057)
            }
            func p(_ t:Int,_ d:Int) -> String {
                point(spine(t)+d*scale/1000,y-scale*t/1000)
            }
            var trunk=p(0,-42),bark=p(0,18)
            for n in 1...10 {
                trunk += " L "+p(n*100,4*n-42)
                bark += " L "+p(n*100,(10-n)*2)
            }
            for n in (0..<10).reversed() {
                trunk += " L "+p(n*100,42-4*n)
                bark += " L "+p(n*100,34-3*n)
            }
            path(c,trunk)
            path(mix(c,air,22),bark)
            func foliage(_ centre:Int,_ z:Int,_ w:Int,_ r:Int) {
                var tuft=point(centre-w,z)
                for k in -8...8 {
                    let rise=(82-k*k)*r/100
                    let u=centre+w*k/9
                    let top=z-rise*pick(72...120)/100
                    tuft += " Q \(point(u-w/16,top)) \(point(u,top))"
                    tuft += " L "+point(u+w/24,top+pick(0...max(1,r/4)))
                }
                tuft += " L "+point(centre+w,z)
                for k in (1...11).reversed() { tuft += " L "+point(centre-w+w*k/6,z+pick(0...max(1,r/3))) }
                path(mix(c,air,pick(0...15)),tuft)
            }
            for i in 0..<10 {
                let t=292+i*71+pick(-28...25),side=i%2==0 ? -1 : 1
                let reach=pick(225...423)*(13-i)*side/13
                let branch=t+pick(22...108)
                let fork=reach*6/10
                path(c,"\(p(t-21,0)) Q \(p(branch-65,reach/3)) \(p(branch-48,fork)) L \(p(branch-5,reach)) L \(p(branch-37,fork)) L \(p(branch+2,reach/2)) L \(p(branch-40,fork-12*side)) Q \(p(branch-55,reach/3)) \(p(t+15,0))")
                for j in 0...1 {
                    let centre=spine(branch)+scale*reach*(j+1)/2000
                    let z=y-scale*(branch-pick(5...17))/1000
                    let w=max(12,scale*pick(95...170)/1000)
                    let r=max(4,scale*pick(24...59)/1000)
                    foliage(centre,z,w,r)
                }
            }
            let crown=spine(1000),top=y-scale
            let r=max(4,scale/10)
            foliage(crown,top+r/5,r,max(4,r/2))
        }

        // Link independent facets along a retraced line. Exact reverse
        // traversal leaves the streets between lit windows transparent.
        func shapes(_ color:String,_ items:[[String]]) {
            guard !items.isEmpty else { return }
            var line=[String]()
            for item in items { line+=item+[item[0]] }
            for item in items.dropLast().reversed() { line.append(item[0]) }
            path(color,line.joined(separator:" L "))
        }

        /// A distant roof line, a terrace of middle roofs and a row of
        /// nearby houses. Wider plots and steeper apparent roof pitches
        /// as we come forward. 7 + 6×2 + 5×3 + 1 = 35 contours.
        func streets(_ y:Int,_ height:Int) {
            let wall=b.tint ?? mix(dark,air,42)
            let warm=mix(fire,lit,47)
            let mist=mix(air,lit,37)
            let floor=max(y+160,min(1080,pavingEdge ?? 0))
            let depth=max(28,min(248,(pavingEdge ?? y+126)-y))
            let phase=Double(pick(0...628))/100
            let pitch=max(12,height)
            let reveal:Int
            if let streetFront {
                // Adjust visible building height, not the deck or the
                // waterline. Never expose a second town above a hill if
                // the author placed the entire settlement behind it.
                let lip=min(45,max(17,pitch/3))
                let hidden=y+depth*47/100+lip-streetFront
                reveal=min(max(0,hidden),min(152,pitch*5/4))
            } else { reveal=0 }
            // Put the settlement on the flank of the valley. Interpolate
            // over a neighbourhood so a crag cannot lift a single house.
            func seat(_ x:Int,_ rank:Int) -> Int {
                let wave=Double(x-v)/277
                let slope=sin(wave+phase-Double(rank))+0.36*sin(2.7*wave+phase)
                var rise=Int(slope*Double(pitch)/5)
                if let hill=foothills {
                    let i=(x-MountainRange.x(0))/14
                    if i>=4,i+4<hill.crest.count {
                        let lower=hill.crest[(i-4)...(i+4)].reduce(0,+)/9
                        rise+=max(0,min(pitch*2,hill.base-lower))/4
                    }
                }
                let edge=min(1260,abs(x-v))
                let seat=y+depth*[2,20,47][rank]/100-rise-edge*depth/12000
                guard streetFront != nil else { return seat }
                // Three staggered rows. The farthest seen through
                // gaps in the middle row needs a softer, higher ridge.
                let terrace=(2-rank)*max(0,min(19,pitch/5)-depth/8)
                return max(-60+pitch/2,seat-reveal-terrace)
            }
            for rank in 0..<3 {
                let panels=7-rank
                let count=[10,8,7][rank]
                let base=mix(wall,rank==0 ? mist : dark,[42,4,27][rank])
                for panel in 0..<panels {
                    let start = -116+panel*2152/panels
                    let end = -116+(panel+1)*2152/panels+2
                    let widths=(0..<count).map { _ in pick(25...64) }
                    let span=widths.reduce(0,+)
                    var used=0,outline=[point(start,floor)]
                    var roofs=[[String]](),windows=[[String]](),returns=[[String]]()
                    var features=rank==0 ? 1 : rank==1 ? 3 : 4
                    for j in 0..<count {
                        let x=start+used*(end-start)/span
                        used+=widths[j]
                        let right=start+used*(end-start)/span,w=right-x
                        let mid=(x+right)/2
                        let z=seat(mid,rank)-pitch*pick(4...44)/100
                        let lift=max(2,min(pitch/2,w*pick(10...29)/100))
                        let gable=max(2,w*pick(12...38)/100)
                        let hip=max(2,min(w/3,w*pick(9...29)/100))
                        let a=x+gable,b=right-hip
                        let top=z-lift
                        outline.append(point(x,z))
                        outline.append(point(a,top))
                        // Leave small roof gaps and occasional raised
                        // skylights. Keep the cap inside the ridge.
                        if features>0,b-a>10,pick(0...3)<2 {
                            features-=1
                            let stack=pick(3...(5+rank*4))
                            let u=pick(a+1...b-8)
                            let width=pick(3...min(17,b-u-1))
                            outline += [point(u,top),point(u,top-stack),
                                        point(u+width,top-stack),point(u+width,top)]
                        }
                        outline.append(point(b,top))
                        outline.append(point(right,z))
                        if rank==0 { continue }
                        let sun=mid<keyX
                        let above=pick(0...3) != 0
                        if above {
                            // The pitch facing the distant light is broad
                            // or foreshortened according to the ridge line.
                            let l=sun ? x+gable*3/2 : x
                            let r=sun ? right : right-hip*3/2
                            roofs.append([point(a,top),point(b,top),point(r,z),point(l,z)])
                        } else {
                            let e=sun ? right : x
                            let direction=sun ? -1 : 1
                            let run=max(4,w/3)
                            let u=e+direction*run
                            let base=z+min(depth/4,pitch*pick(22...61)/100)
                            roofs.append([point(e,z),point(u,z),point(u,base-2),point(e,base)])
                        }
                        if rank==2 {
                            // Project a shaded end wall under each individual
                            // rake. Its amount follows the sloping roof over it.
                            let d=sun ? -1 : 1
                            let e=sun ? right : x
                            let u=sun ? b : a
                            let toe=z+max(8,min(w,depth/3))
                            let edge=e+d*max(3,min(w/4,abs(u-e)))
                            let tilt=min(7,max(1,abs(v-mid)/200))
                            let top=max(z-lift+1,z-lift*abs(edge-e)/max(1,abs(u-e)))
                            var plane=[point(e,z),point(edge,top+1),point(edge,toe),point(e,toe-tilt)]
                            if !sun { plane.reverse() }
                            returns.append(plane)
                        }
                        if rank==2,windows.count<8 {
                            // Small groups of lit rooms with dark neighbours.
                            // Leave clearance from either rake of the roof.
                            let group=min(8-windows.count,pick(0...3))
                            if group==0 && (j<count-1 || !windows.isEmpty) { continue }
                            let panes=max(1,group)
                            let width=max(2,min(9,(w-6)/(panes*2)))
                            let left=x+pick(2...max(2,w-(panes*2-1)*width-2))
                            let sill=z+pick(8...max(9,min(depth/4,pitch/2)))
                            let size=pick(2...max(2,min(6,w/8)))
                            for k in 0..<panes {
                                let window=left+2*k*width
                                windows.append([point(window,sill-size),point(window+width,sill-size),
                                                point(window+width,sill),point(window,sill)])
                            }
                        }
                    }
                    outline.append(point(end,floor))
                    path(base,outline.joined(separator:" L "))
                    if rank==2 && lights.count<lightBudget { fade(mix(dark,air,26)) }
                    let heat=max(0,100-abs((start+end)/2-keyX)/13)
                    let light=mix(base,warm,(rank==2 ? 21 : 14)+heat/5)
                    if rank==2,!returns.isEmpty {
                        shapes(mix(base,dark,48),returns)
                        streetReturns.append(paths.removeLast())
                    }
                    shapes(light,roofs)
                    shapes(mix(base,windowLight ?? warm,pick(41...72)+heat/6),windows)
                }
            }
            // Let the near bank hide the feet of the houses, with gaps
            // opening toward the vanishing point.
            var bank=[point(-130,floor)]
            for i in 0...43 {
                let x = -130+i*51
                let z=seat(x,2)+depth*pick(16...32)/100
                if i==0 { bank.append("L "+point(x,z)) }
                else {
                    let r=pick(6...26)
                    bank.append("Q "+point(x-pick(12...49),z-r)+" "+point(x,z))
                }
            }
            path(mix(wall,dark,52),bank.joined(separator:" ")+" L "+point(2063,floor))
            if lights.count<lightBudget { fade(mix(dark,air,55)) }
        }

        /// A city is two overlapping rows of blocks. Each district keeps
        /// five editable fills, so changing the roof treatment never takes
        /// contours away from the rest of the set or the model's additions.
        // A modular elevation in thousandths of the wall. Project
        // each jamb, crossbar and sill, including the back edge of
        // every step. Equal divisions are made before foreshortening.
        func buildingFront(hall:Bool) {
            let base=pavingEdge ?? b.y ?? (hall ? h+148 : h+46)
            let y=min(842,max(330,base))
            let requested=b.size ?? (hall ? 562 : 198)
            let height=hall ? min(780,y-60,max(410,requested)) : min(370,max(128,requested))
            let width=hall ? min(1640,height*23/10) : min(1510,height*39/10)
            let clear=(portraitMarks.min() ?? v)<960 ? 1350 : 570
            let left=width/2+30+v*9/100
            let right=1890-width/2-(1920-v)*9/100
            let centre=min(right,max(left,b.x ?? clear))
            let face=centre<v ? 1 : -1
            let slope=min(0.17,Double(abs(v-centre)+108)/6600.0)*Double(face)
            let wall=b.tint ?? mix(air,dark,36)
            let band=b.trim ?? mix(fire,wall,40)
            let warm=windowLight ?? lit
            let ink=mix(dark,wall,12),shade=mix(wall,dark,53)
            let rim=mix(wall,lit,47),seam=mix(shade,air,31)
            let foil=mix(rim,lit,30)
            let stone=mix(air,wall,33)
            func project(_ u:Int,_ t:Int,_ advance:Int=0) -> String {
                let unit=Double(u-500)*0.001
                let depth=1+unit*slope-Double(advance)*0.001
                let px=Double(v)+(Double(centre-v)+unit*Double(width))/depth
                let lift=Double(height)*Double(1000-t)*0.001
                let py=Double(h)+(Double(y-h)-lift)/depth
                return point(Int(px.rounded()),Int(py.rounded()))
            }
            func panel(_ a:Int,_ t:Int,_ z:Int,_ d:Int) -> [String] {
                [project(a,t),project(z,t),project(z,d),project(a,d)]
            }
            func row(_ color:String,_ a:Int,_ t:Int,_ z:Int,_ d:Int) {
                path(color,panel(a,t,z,d).joined(separator:" L "))
            }
            func strip(_ color:String,_ items:[[String]]) {
                // Four boxes with their invisible return edges per run.
                var start=0
                while start<items.count {
                    let end=min(start+4,items.count)
                    shapes(color,Array(items[start..<end]))
                    start=end
                }
            }
            // The side return and all landings recede to the set's
            // actual vanishing point, including in an off-axis view.
            let side=face>0 ? 982 : 18
            let lip=hall ? 192 : 292
            path(shade,[project(side,lip),project(side,lip,-92),project(side,1000,-92),project(side,1000)].joined(separator:" L "))
            fade(ink)
            row(wall,18,lip,982,1010)
            fade(mix(wall,air,31))
            row(shade,18,lip,982,lip+88)
            row(stone,18,875,982,1010)
            row(ink,18,974,982,1010)
            row(band,18,824,982,846)
            if hall {
                // Bent sheet flashing around a long-span barrel roof.
                let a=project(0,188),z=project(1000,188)
                path(band,"\(a) C \(project(154,-32)) \(project(846,-32)) \(z) L \(project(1000,219)) L \(project(0,219))")
                fade(mix(band,dark,46))
                let lead=project(18,175),stop=project(982,175)
                path(rim,"\(lead) C \(project(182,-17)) \(project(818,-17)) \(stop) C \(project(805,4)) \(project(195,4)) \(lead)")
                row(ink,-4,193,1004,224)
                row(foil,-4,186,1004,195)
                let vents=(0..<7).map { panel(370+$0*38,112,400+$0*38,167) }
                strip(mix(dark,air,26),vents)
            } else {
                // North lights with deep sawtooth returns and a rain gutter.
                var blades=[[String]](),lights=[[String]](),caps=[[String]]()
                for j in 0..<4 {
                    let a=12+j*244,z=a+244,r=a+190
                    blades.append([project(a,300),project(r,52),project(r,300)])
                    lights.append([project(r,52),project(z,300),project(r,300)])
                    caps.append([project(a,283),project(r-1,19),project(r,53),project(a,311)])
                }
                strip(mix(wall,air,24),blades)
                strip(mix(seam,lit,38),lights)
                strip(ink,caps)
                row(ink,6,287,994,348)
                row(rim,6,280,994,298)
                let gutter=[36,272,500,728,958]
                strip(seam,gutter.map { panel($0,337,$0+12,990) })
                strip(rim,gutter.map { panel($0,354,$0+4,974) })
            }
            let starts=hall ? [48,188,690,830] : [70,298,526,754]
            let span=hall ? 122 : 174
            let top=hall ? 338 : 422
            let bottom=hall ? 742 : 752
            let cap=top+(bottom-top)*31/100
            let step=hall ? 5 : 9
            strip(shade,starts.map { panel($0-6,top-14,$0+span+6,bottom+42) })
            strip(ink,starts.map { panel($0,top,$0+span,bottom) })
            strip(rim,starts.map { panel($0-6,bottom,$0+span+6,bottom+12) })
            strip(stone,starts.map { panel($0-4,top-28,$0+span+4,top-11) })
            strip(mix(foil,wall,35),starts.map { panel($0,top-27,$0+span,top-22) })
            var panes=[Int]()
            let event=b.ignite != nil
            for (j,u) in starts.enumerated() {
                let a=u+step,z=u+span-step,c=u+span/2
                let islands=[panel(a,top+12,c-step/2,cap-5),panel(c+step/2,top+12,z,cap-5),
                             panel(a,cap+7,c-step/2,bottom-14),panel(c+step/2,cap+7,z,bottom-14)]
                let sun=hasSolarKey && (keyX<centre ? j<2 : j>=2)
                let glass=event ? mix(warm,"FFF3D1",pick(12...27)) : mix(air,lit,sun ? 33 : 17)
                let floor=event ? mix(warm,band,23) : mix(wall,ink,pick(32...65))
                panes.append(paths.count)
                shapes(glass,islands)
                fade(floor)
            }
            building = .init(kind:hall ? .entrance : .workshop,panes:panes,ignite:b.ignite,reverse:b.reverse==true)
            if !event {
                // A shallow sky reflection crosses only the left lights.
                let gleam=mix(air,lit,36)
                strip(gleam,starts.map { a in
                    let l=a+step+1,r=a+span/2-step/2-1
                    return [project(l,cap+138),project(r,cap+18),project(r,cap+68),project(l,cap+160)]
                })
            }
            if hall {
                // The doors are recessed behind the overhang. The
                // handrails are supported at the first and last tread.
                row(shade,330,300,670,906)
                row(ink,348,394,652,905)
                let glass=mix(air,wall,34)
                let left=panel(362,412,494,879),right=panel(506,412,638,879)
                strip(mix(ink,glass,69),[left,right])
                fade(mix(ink,warm,46))
                strip(mix(glass,lit,34),[[project(365,653),project(491,451),project(491,522),project(365,692)],
                                         [project(511,754),project(635,536),project(635,586),project(511,793)]])
                strip(mix(ink,wall,56),[panel(360,570,640,590),panel(360,842,640,878),panel(358,881,642,904)])
                strip(band,[panel(366,618,490,645),panel(510,618,634,645)])
                strip(foil,[panel(474,603,481,747),panel(519,603,526,747),panel(354,409,360,881)])
                path(ink,[project(319,305),project(681,305),project(656,400),project(345,400)].joined(separator:" L "))
                row(band,304,264,696,329)
                row(rim,301,251,699,265)
                row(mix(warm,stone,45),362,344,638,353)
                var treads=[[String]](),risers=[[String]](),edges=[[String]]()
                for j in 0..<3 {
                    let top=899+j*32,a=13*j,z=13*(j+1)
                    func edge(_ l:Int,_ r:Int,_ y:Int,_ d:Int) -> [String] {
                        [project(l,y,d),project(r,y,d)]
                    }
                    let start=edge(289,711,top,a),end=edge(289,711,top,z)
                    let lower=edge(289,711,top+32,z)
                    treads.append(start+end.reversed())
                    risers.append(end+lower.reversed())
                    edges.append(end+edge(289,711,top+5,z).reversed())
                }
                strip(stone,treads)
                strip(seam,risers)
                strip(foil,edges)
                var posts=[[String]](),bars=[[String]](),returns=[[String]]()
                for u in [307,686] {
                    for j in [0,2] {
                        let d=j*13+7
                        posts.append([project(u,697+j*32,d),project(u+6,697+j*32,d),
                                      project(u+6,899+j*32,d),project(u,899+j*32,d)])
                    }
                    bars.append([project(u,687,0),project(u,788,43),project(u+6,806,43),project(u+6,704,0)])
                    returns.append([project(u,687,0),project(u+6,687,0),project(u+6,788,43),project(u,788,43)])
                }
                strip(ink,posts)
                strip(shade,bars)
                strip(foil,returns)
            } else {
                // Course lines and foundation vents stay in the shadow
                // family. Let the lit panes carry the local contrast.
                row(ink,18,954,982,967)
                row(rim,18,939,982,954)
                strip(mix(ink,shade,37),starts.map { panel($0+18,891,$0+63,934) })
                strip(foil,starts.map { panel($0+18,933,$0+64,938) })
                let ledge=mix(band,rim,36)
                strip(ledge,starts.map { panel($0+102,867,$0+163,881) })
                var brackets=[[String]]()
                for a in starts {
                    brackets.append([project(a,783),project(a+16,783),project(a,812)])
                    brackets.append([project(a+span-16,783),project(a+span,783),project(a+span,812)])
                }
                strip(shade,brackets)
            }
            #if ANIMUSE_FILM_HOST
            if GLM54LiveTest.enabled {
                print("Online facade · \(b.kind.rawValue) · \(width) × \(height) at \(centre),\(y) · \(paths.count) contours · \(lights.count) washes")
            }
            #endif
        }

        func town(_ y:Int,_ scale:Int) {
            if lowRise {
                streets(y,min(150,scale))
                return
            }
            let foot=quay ?? y
            let topLine=min(y,foot)
            let height=min(scale,topLine+210)
            let floor=max(foot+16,y+160,min(1080,pavingEdge ?? 0))
            let wall=b.tint ?? mix(dark,air,28)
            let mist=mix(air,lit,28)
            // Repeated high-rise brushes may share a baseline. Use the
            // chosen height to separate their plots even at the same y.
            seed &+= UInt64(scale) &* 0x9e3779b97f4a7c15
            let marks=Set(portraitMarks)
            let phase=Double(pick(0...628))/100
            for rank in 0...1 {
                let panels=3+rank
                for index in 0..<panels {
                    let left = -108+index*2136/panels
                    let right = -108+(index+1)*2136/panels+2
                    let heat=max(0,100-abs((left+right)/2-keyX)/13)
                    let cool=mix(wall,air,rank==0 ? 38 : 5)
                    let tone=mix(cool,rank==0 ? mist : dark,pick(5...18))
                    let plane=mix(tone,windowLight==nil ? mix(lit,fire,19) : air,
                                  (rank==0 ? 16 : 23)+(hasSolarKey ? heat/5 : 0))
                    let glass=mix(tone,dark,rank==0 ? 26 : 47)
                    let sky=mix(plane,lit,rank==0 ? 18 : 31)
                    let rooms=mix(tone,windowLight ?? mix(lit,fire,34),pick(53...76))
                    var frontage=Waterfront(walls:tone,glass:glass,rooms:rooms)
                    let count=rank==0 ? 8 : 7
                    let centre=pick(1...count-2)
                    let crown=(index+rank*2+Int(phase*10))%5
                    let widths=(0..<count).map { $0==centre ? pick(37...54) : pick(15...57) }
                    let total=widths.reduce(0,+)
                    var start=0,roof=[point(left,floor)]
                    var sides=[[String]](),panes=[[String]](),rims=[[String]](),sills=[[String]]()
                    // With eight folded roofs we can spend 21 additional
                    // vertices on setbacks and antennae within a 48-edge path.
                    var spare=21
                    for j in 0..<count {
                        let x=left+start*(right-left)/total
                        start+=widths[j]
                        let r=left+start*(right-left)/total
                        let w=r-x,mid=(x+r)/2
                        let wave=sin(phase+Double(mid-v)/234.0)
                        let local=Int(wave*13)+max(0,3-abs(j-centre))*5
                        let percent=rank==0 ? (j==centre ? 94 : pick(42...80)) : (j==centre ? 58 : pick(16...47))
                        let rise=max(9,height*max(12,min(113,percent+local))/100)
                        var z=max(-225,topLine-rise)
                        let gap=marks.map { max(x-$0,$0-r,0) }.min() ?? 1000
                        // Let the roof step down near a stationary head,
                        // before tracing any glass, sills or roof equipment.
                        let quiet=gap<58 && topLine>340 && z<510
                        if quiet { z=max(z,min(topLine-9,510)) }
                        let depth=foot-z
                        // Both eaves approach the horizon. Narrow the return
                        // facing the street's vanishing point as it recedes.
                        let toward=mid<v
                        let returnWidth=max(5,w*pick(19...41)/100)
                        let corner=toward ? r-returnWidth : x+returnWidth
                        func top(_ u:Int) -> Int {
                            let near=(u<corner) != toward
                            let d=(near ? 940 : 2400)+abs(corner-v)
                            let offset=(h-z)*abs(corner-u)/d
                            let bound=min(depth/5,w/7)
                            return z+max(-bound,min(bound,offset))
                        }
                        let a=toward ? x : corner
                        let b=toward ? corner : r
                        let span=b-a
                        roof.append(point(x,top(x)))
                        if !toward { roof.append(point(corner,z)) }
                        let lift=max(2,min(30,span/5,depth/6))
                        let trim=pick(0...4)
                        if !quiet,span>=14,spare>=4,(j==centre || trim>1 && (j>centre || spare>=12)) {
                            let l=a+span/(trim==3 ? 3 : 7)
                            let u=b-span/(trim==2 ? 3 : 7)
                            let high=min(top(l),top(u))-lift
                            roof += [point(l,top(l)),point(l,high)]
                            if j==centre,spare>=8,span>=26 {
                                let d=max(3,(u-l)/4)
                                if crown==0 {
                                    let mast=l+d
                                    let peak=high-min(34,2*lift)
                                    roof += [point(mast-2,high),point(mast,peak),
                                             point(mast+2,high-lift/2),point(u-d,high-lift/2)]
                                    spare-=4
                                } else if crown==1 || crown==2 {
                                    let f=high-(crown==1 ? lift : max(2,lift/3))
                                    roof += [point(l+d,high),point(l+d,f),point(u-d,f),point(u-d,high)]
                                    spare-=4
                                } else if crown==3 {
                                    roof += [point(l+d,high),point(u,high-lift)]
                                    spare-=2
                                }
                            }
                            roof += [point(u,high),point(u,top(u))]
                            spare-=4
                        }
                        if toward { roof.append(point(corner,z)) }
                        roof.append(point(r,top(r)))

                        // One corner is shared by the lit plane and shadow.
                        // Relighting the set must never move the architecture.
                        let sun=mid<keyX
                        let edge=sun ? r-1 : x+1
                        sides.append([point(edge,top(edge)+1),point(corner,z+1),point(corner,foot),point(edge,foot)])
                        let inset=max(2,span/10)
                        let outer=a+inset,inner=b-inset
                        let shallow=max(top(x),top(r),z)+max(2,depth/16)
                        let deep=foot-max(1,depth/(quay==nil ? 10 : 16))
                        let pitch=max(1,min(5,depth/22))
                        // Glazed vertical bays alternate with narrow horizontal
                        // service floors. Anchor the glass to its own facade.
                        let glint=pick(0...3)
                        let cut=glint==0 ? outer+(inner-outer)/3 : inner
                        let short=glint==1 && (quay==nil || depth<32 || j==0)
                        let bottom=short ? min(deep,shallow+pitch) : deep
                        if quay != nil {
                            frontage.plots.append(.init(start:x,end:r,roof:z,corner:corner,
                                pane:outer,width:max(1,cut-outer),sill:bottom))
                        }
                        let slant=min(top(inner)-top(outer),bottom-shallow-1)
                        panes.append([point(outer,shallow),point(cut,shallow+max(0,slant)),
                                      point(cut,bottom),point(outer,bottom)])
                        let e=glint<2 ? x+1 : a+1,f=glint<2 ? r-1 : b-1
                        let rim=max(top(e),top(f),z)+1
                        let thick=max(1,min(3,depth/28))
                        if glint==2 {
                            rims.append([point(corner-1,rim),point(corner+1,rim),
                                         point(corner+1,deep-pitch),point(corner-1,deep)])
                        } else {
                            rims.append([point(e,rim),point(f,rim),point(f,rim+thick),point(e,rim+thick)])
                        }
                        // In a long exposure some floors read as a sliver
                        // and others as a group of lit rooms. Keep the gaps
                        // in the ink by retracing each connecting segment.
                        let cells=min(8-sills.count,pick(1...3))
                        if cells>0,(j==centre || pick(0...3)>0 || sills.isEmpty) {
                            let step=max(2,(inner-outer)/max(3,cells+1))
                            let width=max(1,step*pick(38...75)/100)
                            let first=outer+pick(0...max(0,inner-outer-step*(cells-1)-width))
                            let row=pick(shallow...max(shallow,deep-pitch))
                            for k in 0..<cells {
                                let l=first+k*step
                                let end=min(inner,l+width)
                                if end>l {
                                    sills.append([point(l,row),point(end,row),point(end,row+pitch),point(l,row+pitch)])
                                    if quay != nil {
                                        frontage.lights.append(.init(x:l,y:row,width:end-l))
                                    }
                                }
                            }
                        }
                    }
                    roof.append(point(right,floor))
                    path(tone,roof.joined(separator:" L "))
                    if lights.count<lightBudget { fade(mix(tone,mist,84)) }
                    shapes(plane,sides)
                    shapes(glass,panes)
                    shapes(sky,rims)
                    shapes(rooms,sills)
                    if quay != nil { facades.append(frontage) }
                }
            }
        }

        // Convert the director's desired x to an exposed area on the
        // painted material. The bars may have been split at a facade,
        // or the feet raised to the rear edge of the actors' corridor.
        func surface(_ mark:Mark,source:Piece) throws -> Piece {
            typealias Site=Piece.Surface
            let name=source.name.trimmingCharacters(in:.whitespacesAndNewlines)
            let site:Site
            let unavailable=DirectionFailure("paint.mark 没有可用的承托面。栏杆用 size 60–180，露出一段宽于 200 的横杆，铺装远端 y 在 840 以内")
            if mark.kind == .crack {
                let edge=b.y ?? h+114
                guard edge<=900 else { throw unavailable }
                site=Site(kind:mark.kind,source:name,support:0,x:min(1820,max(100,mark.x)),
                          y:min(1000,max(edge+54,mark.y ?? (edge+108))))
            } else {
                guard let rail=railing else { throw unavailable }
                let isWeld=mark.kind == .weld
                let spans=rail.spans
                var locations=[(x:Int,bar:Int)]()
                for (index,span) in spans.enumerated() {
                    let lo=max(80,span.lowerBound+36),hi=min(1840,span.upperBound-36)
                    guard lo<=hi else { continue }
                    let bar=paths.count-4*(spans.count-index)
                    if isWeld {
                        for post in rail.posts where (lo...hi).contains(post+5) { locations.append((post+5,bar)) }
                    } else { locations.append((min(hi,max(lo,mark.x)),bar)) }
                }
                let y=rail.y-rail.height+(isWeld ? 10 : 6)
                guard (54...1020).contains(y),let hit=locations.min(by:{ abs($0.x-mark.x)<abs($1.x-mark.x) })
                else { throw unavailable }
                site=Site(kind:mark.kind,source:name,support:hit.bar,x:hit.x,y:y)
            }
            let paper=mark.kind == .crack ? (b.tint ?? air) : (b.tint ?? mix(dark,air,22))
            let pigment=SurfaceInk(site:site,base:paper,pen:self,mark:mark)
            return pigment.piece()
        }

        // Bevels, joints and chipped edges are separate paint passes.
        // The same spans and pier positions also drive the cast shadow.
        func balustrade(_ rail:Rail) {
            let top=rail.y-rail.height,end=rail.foot,base=end-rail.plinth
            let stone=b.tint ?? mix(air,dark,35)
            let shade=mix(stone,dark,68),sun=mix(stone,lit,48),edge=mix(sun,lit,38)
            let lip=rail.coping,r=rail.shaft
            let plane=max(3,min(lip/2,abs(top-h)/22+2))
            let piers=rail.piers
            // All islands in one path use the same winding. Four with
            // ten sides each still fit the 48-command contour limit.
            func facets(_ tone:String,_ sides:(Int)->[(Int,Int)]) {
                for start in stride(from:0,to:piers.count,by:4) {
                    let batch=piers[start..<min(start+4,piers.count)]
                    shapes(tone,batch.map { x in sides(x).map { point($0.0,$0.1) } })
                }
            }
            let step=max(3,r/3)
            facets(shade) { x in
                [(x-r,top),(x+r,top),(x+r,base-step),(x+r+step,base),
                 (x+r+step,base+4),(x-r-step,base+4),(x-r-step,base),(x-r,base-step)]
            }
            facets(stone) { x in
                let side=x<keyX ? 1 : -1
                let l=x-r+(side>0 ? step : 2),u=x+r-(side>0 ? 2 : step)
                return [(l,top+lip+4),(u,top+lip+3),(u,base-step),(l,base-step)]
            }
            facets(sun) { x in
                let side=x<keyX ? 1 : -1
                let a=x+side*(r-1),b=a-side*max(2,step-1)
                return [(a,top+lip+2),(b,top+lip+3),(b,base-step),(a,base-step+1)]
            }
            for span in rail.spans {
                let l=span.lowerBound,w=span.upperBound-l
                bar(shade,l,base,w,rail.plinth)
                bar(stone,l,base+3,w,rail.plinth-6)
                if lights.count<lightBudget { fade(mix(stone,dark,43)) }
                bar(sun,l,base,w,3)
                bar(shade,l,top,w,lip)
                bar(stone,l,top+2,w,lip-5)
                if lights.count<lightBudget { fade(mix(stone,dark,38)) }
                bar(top<h ? mix(shade,dark,24) : sun,l,top<h ? top+lip-plane : top,w,plane)
                bar(edge,l,top,w,2)
            }
            // Capped piers interrupt the coping and catch light on
            // individual corners. Vary chips with the scene seed.
            facets(shade) { x in
                let a=r+6
                return [(x-a,top-5),(x-a+5,top-10),(x+a-5,top-10),(x+a,top-5),
                        (x+a,top+lip),(x+r,top+lip+4),(x-r,top+lip+4),(x-a,top+lip)]
            }
            facets(mix(stone,air,16)) { x in
                let a=r+4,d=pick(2...6)
                return [(x-a,top-4),(x+a,top-4),(x+a,top+lip-3),
                        (x-a+d,top+lip-3),(x-a,top+lip-6)]
            }
            facets(sun) { x in
                let a=r+5,s=x<keyX ? 1 : -1
                return [(x-a*s,top-5),(x-(a-4)*s,top-9),(x+(a-4)*s,top-9),
                        (x+a*s,top-5),(x+a*s,top+lip-3),(x+(a-3)*s,top+lip-4),(x+(a-3)*s,top-5)]
            }
        }

        func rail(_ rail:Rail) {
            if rail.stone { balustrade(rail);return }
            let posts=rail.posts
            let y=rail.y,height=rail.height,base=rail.foot-14
            let c=b.tint ?? mix(dark,air,22),top=y-height
            let rim=mix(air,lit,48)
            let steel=mix(c,rim,42)
            for x in posts {
                poly(c,x,top,x+10,top,x+10,base-4,x+15,base,x+15,rail.foot,
                     x-5,rail.foot,x-5,base,x,base-4)
            }
            let group=rail.wall==nil ? 4 : 8
            for i in stride(from:0,to:posts.count,by:group) {
                var bevels=[[String]]()
                for x in posts[i..<min(i+group,posts.count)] {
                    let edge=x<keyX ? x+8 : x
                    bevels.append([point(edge,top),point(edge+2,top),
                                   point(edge+2,base),point(edge,base)])
                }
                shapes(steel,bevels)
            }
            for span in rail.spans {
                let left=span.lowerBound,width=span.upperBound-left
                bar(c,left,top,width,12)
                if lights.count<lightBudget { fade(dark) }
                bar(rim,left,top,width,3)
                bar(c,left,top+height*3/5,width,5)
                bar(dark,left,y-9,width,12)
            }
        }

        func railShade(_ rail:Rail,_ floor:Int,_ tone:String) {
            let ground=rail.foot,height=rail.height
            let length=ground-(rail.y-height)
            let dx=groundSlope.x*(keyX>960 ? -1 : 1)
            func z(_ rise:Int) -> Int {
                max(floor,ground+Int((Double(rise)*groundSlope.y).rounded()))
            }
            let far=z(length)
            let offset=Int((Double(length)*dx).rounded())
            let posts=rail.stone ? rail.piers.map { $0-rail.shaft } : rail.posts
            let width=rail.stone ? rail.shaft*2 : 10
            for start in stride(from:0,to:posts.count,by:8) {
                let row=posts[start..<min(start+8,posts.count)].map { x in
                    [point(x,ground),point(x+width,ground),point(x+offset+width,far),point(x+offset,far)]
                }
                shapes(tone,row)
            }
            if !rail.stone,rail.wall==nil {
                bar(tone,-210,z(length-height*3/5-5),2340,2)
                bar(tone,-210,z(length-12),2340,far-z(length-12)+1)
            } else {
                let bars=rail.stone ? [(0,rail.plinth),(length-rail.coping,rail.coping)]
                                    : [(length-height*3/5-5,5),(length-12,12)]
                for (rise,depth) in bars {
                    let u=Int((Double(rise)*dx).rounded()),v=Int((Double(rise+depth)*dx).rounded())
                    let top=z(rise),bottom=max(top+1,z(rise+depth))
                    shapes(tone,rail.spans.map { span in
                        [point(span.lowerBound+u,top),point(span.upperBound+u,top),
                         point(span.upperBound+v,bottom),point(span.lowerBound+v,bottom)]
                    })
                }
            }
        }

        // The same projective grid drives the large ground wash, its
        // seams and the foreshortening of each individual stone face.
        private struct PavingGrid {
            let h:Int,v:Int,back:Int
            let front=1190
            func edge(_ row:Int) -> Int {
                if row>=7 { return front }
                let depth=max(1048,back+78)-h
                return h+(back-h)*depth*6/(depth*(6-row)+(back-h)*row)
            }
            func joint(_ n:Int,_ z:Int) -> Int {
                let x=960+350*n
                return v+(x-v)*(z-h)/(front-h)
            }
        }

        func forecourt(_ y:Int,avoiding occupied:[ClosedRange<Int>]) {
            guard y>h,y<840 else { return }
            let grid=PavingGrid(h:h,v:v,back:y+16)
            let stone=b.tint ?? air
            let cool=mix(stone,lit,wetness/5),toe=mix(dark,stone,4)
            let bounce=mix(lit,air,28)
            var chips=[[String]](),edges=[[String]](),cores=[[String]]()
            for row in 1...6 {
                let top=grid.edge(row)+max(4,(grid.edge(row)-y+70)/88+2)
                let bottom=grid.edge(row+1)-2
                guard top>=901,top<=1078,bottom-top>=10 else { continue }
                let middle=(top+bottom)/2
                let base=mix(cool,toe,min(100,(middle-y)*100/(1170-y)))
                var faces=[[[String]]](repeating:[],count:3)
                for n in -5...5 {
                    let l=grid.joint(n,top)+5,r=grid.joint(n+1,top)-2
                    let a=grid.joint(n,bottom)+6,d=grid.joint(n+1,bottom)-3
                    guard r>0,l<1920,r-l>=68,d-a>=68 else { continue }
                    let span=min(l,a)...max(r,d)
                    guard !occupied.contains(where:{ $0.overlaps(span) }) else { continue }
                    let center=(l+r)/2
                    let tone=min(2,pick(0...2)+(abs(center-keyX)<380 ? 1 : 0))
                    let k=pick(2...11),cut=pick(2...6)
                    faces[tone].append([point(l+k,top),point(r,top),point(d,bottom),
                                        point(a,bottom),point(l,top+cut)])
                    let edge=keyX>center ? l+k : r
                    let side=keyX>center ? 1 : -1
                    if top<1070 {
                        let w=min((r-l)*3/4,pick(42...186))
                        edges.append([point(edge,top),point(edge+side*w,top),
                                      point(edge+side*w/3,top+1),point(edge+side*6,top+2)])
                        if k>5 {
                            chips.append([point(l,top),point(l+k,top),point(l+1,top+cut)])
                            cores.append([point(l+1,top+cut),point(l+k,top),point(l+k+5,top+1)])
                        }
                    }
                }
                for (i,group) in faces.enumerated() where !group.isEmpty {
                    // Small changes in reflection vary along the direction
                    // of the key. Never tessellate in screen-space squares.
                    let amount=6+i*6+wetness/20
                    let pigment=mix(base,bounce,amount)
                    let tint=mix(base,dark,13)
                    let end=mix(tint,bounce,amount/2)
                    for start in stride(from:0,to:group.count,by:6) {
                        shapes(pigment,Array(group[start..<min(start+6,group.count)]))
                        if lights.count<lightBudget,pigment != end { fade(end) }
                    }
                }
            }
            for (ink,groups) in [(mix(toe,bounce,34+wetness/4),edges),
                                 (mix(toe,dark,60),chips),(mix(toe,bounce,52),cores)] {
                for start in stride(from:0,to:groups.count,by:8) {
                    shapes(ink,Array(groups[start..<min(start+8,groups.count)]))
                }
            }
        }

        // Painted cross-grain boards. Equal lengths across the stage
        // project towards the same vanishing point as the scenery.
        // Stagger the end joints and follow each board with the grain.
        // Keep the first slab and 37 contours used for floor contact.
        func floorboards(_ y:Int) {
            let wood=b.tint ?? mix(fire,dark,39)
            let base=mix(wood,lit,17+wetness/6)
            let toe=mix(wood,dark,71),seam=mix(wood,dark,82)
            let glint=mix(lit,air,18)
            let back=y+16,front=1170
            func edge(_ i:Int) -> Int {
                let d=max(152,back-h),span=front-back
                return back+span*d*i/(d*11+span*(11-i))
            }
            func project(_ x:Int,_ z:Int) -> Int {
                v+(x-v)*(z-h)/(front-h)
            }
            bar(base,-260,y,2440,front-y)
            if lights.count<lightBudget { fade(toe) }
            bar(toe,-260,front-2,2440,160)
            bar(seam,-255,y,2430,15)
            bar(mix(base,glint,31),-255,y+13,2430,3)
            let reserve=paths.count
            if let railing { railShade(railing,y,mix(base,dark,68)) }
            let skip=paths.count-reserve
            for i in 0..<11 {
                let top=edge(i),bottom=edge(i+1)
                let z=(top+bottom)/2,depth=bottom-top
                let ground=mix(base,toe,(z-back)*100/(front-back))
                let cut=max(1,min(depth/3,1+(z-back)/130))
                let shade=mix(ground,seam,52)
                let edgeLight=mix(ground,glint,17+wetness/6)
                var group=[[point(-238,top),point(2158,top),
                            point(2158,top+cut),point(-238,top+cut)]]
                let pitch=pick(1020...1400)
                let shift=i%2==0 ? 0 : pitch/2
                for n in -4...4 {
                    let x=960+shift+n*pitch+pick(-93...93)
                    let u=project(x,top),w=project(x,bottom)
                    guard max(u,w)>0,min(u,w)<1920,group.count<8 else { continue }
                    group.append([point(u,top+cut),point(u+cut,top+cut),point(w+cut,bottom),point(w,bottom)])
                }
                shapes(shade,group)
                let x=pick(40...1850)
                let left=max(-230,x-pick(160...820)),right=min(2140,x+pick(190...660))
                let cap=top+cut
                poly(edgeLight,left,cap,right,cap,right-63,cap+cut,x,cap+cut,left+22,cap+1)
                // Leave the far rows quiet in the projected rail shadow.
                if i<skip { continue }
                let a=pick(270...1630),w=pick(169...362)+depth*2
                let t=max(1,depth/6),lean=pick(-t...t)
                let leftTip=point(a-w,z),rightTip=point(a+w,z+lean)
                let grain="\(leftTip) Q \(point(a-w/2,z+t)) \(point(a-36,z)) " +
                    "C \(point(a+8,z-t)) \(point(a+50,z+t)) \(rightTip) " +
                    "Q \(point(a+73,z+t+cut)) \(point(a-24,z+cut)) " +
                    "Q \(point(a-w/2,z+t+cut)) \(leftTip)"
                path(mix(ground,i%3==1 ? glint : seam,pick(11...26)),grain)
            }
        }

        func paving(_ y:Int) throws {
            guard y>h else { throw DirectionFailure("铺装的远端必须低于地平线") }
            if b.boards==true { floorboards(y);return }
            let c=b.tint ?? air
            let ink=mix(c,dark,85)
            let horizon=railing==nil ? mix(c,lit,wetness/5) : mix(c,mix(fire,lit,28),31)
            let toe=mix(dark,c,4)
            let grid=PavingGrid(h:h,v:v,back:y+16)
            let back=grid.back,front=grid.front
            let spread=max(1,front-back)
            func ground(_ z:Int) -> String {
                mix(horizon,toe,min(100,max(0,100*(z-y)/max(1,1170-y))))
            }
            bar(horizon,-260,y,2440,max(180,1170-y))
            fade(toe)
            bar(toe,-260,max(y+178,1168),2440,160)
            bar(ink,-250,y,2420,14)
            bar(mix(c,lit,16+wetness/4),-250,y+12,2420,4)

            // Paint the sky light underneath the joints. A broken patch of
            // water can pick up the sky, but cannot erase the tile edges.
            if wetness>0,lights.count<lightBudget {
                let z=back+spread/4
                let wash=mix(ground(z),mix(fire,lit,65),wetness*9/10)
                oval(wash,keyX,z,390+wetness*3,max(35,spread/4))
                lights.append(.init(path:paths.count-1,to:mix(c,lit,wetness/2),angle:0,field:.pool))
            }
            // Distribute uneven facets in depth. Avoid a screen full of
            // identical white dashes, in particular on a dry rooftop.
            let end=railing==nil ? 13 : 9
            for i in paths.count..<end {
                let z=back+spread*(i-3)*pick(69...93)/1000
                let depth=max(0,z-back)
                let x=pick(13...1900)
                let width=pick(58...143)+depth/2
                let d=max(1,(depth+29)/32)
                let u=x+pick(-width...width)/3
                let distance=min(100,abs(x-keyX)/8)
                let reflected=mix(mix(lit,fire,28),mix(air,lit,44),distance)
                let base=ground(z)
                let paint=i%3==0 ? mix(base,dark,11) : mix(base,reflected,5+wetness*pick(16...45)/100)
                let a=point(x-width,z),b=point(x+width,z-d/3)
                path(paint,"\(a) L \(point(x-width/2,z-d/3)) L \(point(u-24,z-d)) Q \(point(u,z-d*2)) \(point(u+36,z-d)) L \(point(x+width/2,z-d/2)) L \(b) L \(point(x+width/3,z+1)) L \(point(u+29,z+d)) L \(point(u-16,z+d/2)) L \(point(x-width/3,z+d/3))")
                if lights.count<lightBudget { fade(mix(base,paint,32)) }
            }

            if let railing { railShade(railing,y,mix(ground(back),dark,62)) }

            // Equal intervals in reciprocal depth. A chipped highlight
            // follows only part of a bevel, never the entire width.
            for n in -5...6 {
                let x=grid.joint(n,front)
                let start=grid.joint(n,back)
                let t=pick(2...4)
                poly(mix(ground(back),dark,51),start,back,x,front,x+t,front,start+1,back)
                if lights.count<lightBudget { fade(ink) }
            }
            for row in 1...6 {
                let z=grid.edge(row)
                let t=max(1,(z-back+86)/88)
                let x=pick(240...1680)
                let base=ground(z)
                poly(mix(base,dark,33),-225,z,x-75,z,x-50,z+1,x+27,z,2145,z,
                     2145,z+t,x+22,z+t,x-49,z+t+1,x-83,z+t,-225,z+t)
                let w=pick(82...329)+row*17
                let a=x-w,b=x+w,d=max(1,t-1)
                poly(mix(base,lit,10+wetness/4),a,z+t+1,x+14,z+t+1,b,z+t,
                     x+w/2,z+t+d,x+31,z+t+d,x,z+t+2*d,x-w/2,z+t+d)
            }
            if platform,paths.count<=37 {
                // The safety strip belongs to the walkable deck. Keep it
                // in front of wheels, but behind the actor and shoe shadows.
                let tile=mix(windowLight == nil ? lit : air,"F1B837",windowLight == nil ? 70 : 44)
                bar(mix(tile,dark,48),-246,y+21,2412,23)
                bar(tile,-246,y+22,2412,17)
                var joints=[[String]]()
                for x in stride(from:110,through:1920,by:240) {
                    let toe=x+(x-v)*16/max(96,y+22-h)
                    joints.append([point(x,y+22),point(toe+4,y+39),point(toe-3,y+39)])
                }
                shapes(mix(tile,dark,29),joints)
            }
        }

        // A broadside railway shares the paving perspective. The steel
        // running surface is also the train's wheel contact line.
        // Project a doorway from the actor's ground plane (foot y 880).
        // A 540 px standing clearance there scales with distance from
        // the horizon. Doors take 194 thousandths of the side elevation.
        func carWidth(_ half:Int,rail:Int) -> Int {
            let clearance=540*max(0,rail-h)/max(1,880-h)
            let minimum=min(2070,clearance*1000/194)
            return max(2*half,minimum)
        }

        func tracks(_ y:Int) {
            let metal=b.tint ?? mix(air,dark,52)
            let shade=mix(metal,dark,69),sky=mix(metal,air,53),lip=mix(metal,lit,48)
            let gap=min(62,max(36,(y-h)/3)),back=y-gap
            bar(shade,-268,back-98,2456,120+gap)
            fade(mix(sky,dark,37))
            bar(sky,-268,back-109,2456,16)
            bar(mix(lip,air,34),-268,back-111,2456,4)
            bar(mix(shade,air,23),-268,back-61,2456,21)
            for i in 0..<3 {
                var sleepers=[[String]]()
                for j in 0..<7 {
                    let x=(i*7+j)*104-80
                    let far=v+(x-v)*max(44,y-h-gap)/max(86,y-h)
                    sleepers.append([point(x-18,y+20),point(x+19,y+20),point(far+12,back-15),point(far-12,back-15)])
                }
                shapes(mix(dark,metal,13),sleepers)
            }
            for z in [back,y] {
                bar(shade,-264,z+1,2448,12)
                bar(metal,-264,z+3,2448,5)
                bar(lip,-264,z,2448,3)
                let x=min(1880,max(40,keyX))
                poly(mix(lip,lit,63),x-330,z+2,x-46,z-1,x+270,z+1,x+34,z+4)
            }
            // Keep the overhead wire above the portrait band. Vary the
            // position of the masts and avoid splitting the actor's face.
            let roof=longestCar.map { carWidth($0,rail:y)*294/1000 } ?? 0
            let high=max(20,min(248,y-max(562,roof+46)))
            let requested=max(62,min(580,b.x ?? 231))
            func pole(_ x:Int,_ sign:Int) -> Int {
                let alternates=[x,x-sign*164,x+sign*177].filter { (45...1875).contains($0) }
                return alternates.first { p in portraitMarks.allSatisfy { abs(p-$0)>174 } } ?? x
            }
            let a=pole(requested,1),z=pole(1840-requested/2,-1)
            for x in [a,z] {
                let sign=x==a ? 1 : -1
                let toe=back-41
                poly(shade,x-17,toe,x-10,high-105,x+11,high-105,x+17,toe)
                poly(mix(sky,lip,29),x-13,toe,x-8,high-100,x-2,high-100,x-5,toe)
                bar(shade,x-24,toe-58,48,58)
                bar(sky,x-23,toe-56,12,55)
                let hook=x+sign*142
                poly(shade,x,high-57,hook,high-18,hook,high-10,x,high-47)
                poly(shade,x,high+72,hook,high-16,hook,high-10,x,high+80)
                bar(shade,hook-3,high-22,6,44)
                shapes(lip,(-2...2).map { j in
                    let u=x+sign*92,t=high-36+j*6
                    return [point(u-11,t),point(u+12,t),point(u+10,t+3),point(u-11,t+3)]
                })
            }
            let u=a+142,w=z-142,m=(u+w)/2
            path(shade,"\(point(-248,high+10)) L \(point(u,high-14)) Q \(point(m,high+47)) \(point(w,high-14)) L \(point(2170,high+6)) L \(point(2170,high+10)) L \(point(w,high-10)) Q \(point(m,high+51)) \(point(u,high-10)) L \(point(-248,high+14))")
            bar(shade,-256,high+22,2432,4)
            var suspension=[[String]]()
            for i in 1..<7 {
                let x=u+(w-u)*i/7,t=high-12+122*i*(7-i)/49
                suspension.append([point(x,t),point(x+2,t),point(x+2,high+23),point(x,high+23)])
            }
            shapes(metal,suspension)
        }

        // A separate editable sheet for each vehicle. Dimensions are
        // measured along the body in thousandths of its overall length.
        // The drawing is always at the mooring or stopping mark. Travel
        // translates the whole sheet, including its reflections.
        func vehicle(_ y:Int) {
            let train=b.kind == .train
            // A full carriage spans two design bays. Fit the standing
            // mark within the overscan so the rounded ends stay intact.
            let width=train ? carWidth(b.size ?? 795,rail:y) : (b.size ?? 806)
            let sign=b.travel?.direction == .left ? -1 : 1
            let defaultX=portraitMarks.first.map { $0>960 ? 496 : 1424 } ?? 1200
            let centre=min(2130-width/2,max(width/2-210,b.x ?? defaultX))
            func x(_ u:Int) -> Int { centre+sign*(u-500)*width/1000 }
            func z(_ a:Int) -> Int { y-a*width/1000 }
            func p(_ u:Int,_ a:Int) -> String { point(x(u),z(a)) }
            func box(_ u:Int,_ a:Int,_ w:Int,_ height:Int) -> [String] {
                [p(u,a),p(u+w,a),p(u+w,a+height),p(u,a+height)]
            }
            func band(_ c:String,_ u:Int,_ a:Int,_ w:Int,_ height:Int) {
                path(c,box(u,a,w,height).joined(separator:" L "))
            }
            func window(_ slots:[[String]],_ color:String) {
                shapes(color,slots)
                lights.append(.init(path:paths.count-1,to:windowLight ?? mix(air,lit,57),angle:90,field:.glass))
            }
            let paint=b.tint ?? mix(fire,dark,22)
            let stripe=b.trim ?? paint
            let light=mix(air,lit,64)
            let enamel=train && b.tint != nil ? mix(paint,light,28) : light
            let shade=mix(air,dark,47),rim=mix(lit,air,18)
            let ink=mix(dark,"101728",42),glass=mix(ink,air,33)
            let glint=mix(windowLight ?? lit,"FFF5D5",24)
            if train {
                // Two bogies, axle boxes and a dark space under the sill.
                for u in [94,202,742,850] {
                    let r=25*width/1000
                    oval(ink,x(u),y-r,r,r)
                    oval(shade,x(u),y-r,r/2,r/2)
                }
                shapes(ink,[box(54,20,194,36),box(698,20,195,36),box(254,33,426,33)])
                band(shade,277,35,203,10)
                // Curved trailing shell and three-quarter cab at the nose.
                path(ink,"\(p(6,43)) L \(p(4,235)) Q \(p(4,274)) \(p(39,278)) L \(p(859,278)) Q \(p(926,279)) \(p(951,242)) L \(p(991,165)) Q \(p(1005,117)) \(p(979,50)) L \(p(900,27)) L \(p(60,27))")
                path(enamel,"\(p(11,51)) L \(p(11,232)) Q \(p(12,269)) \(p(38,273)) L \(p(855,273)) Q \(p(876,269)) \(p(888,240)) L \(p(900,49)) L \(p(52,43))")
                fade(mix(shade,air,25))
                path(shade,"\(p(877,270)) Q \(p(921,267)) \(p(946,238)) L \(p(986,161)) Q \(p(997,106)) \(p(975,57)) L \(p(901,39)) L \(p(887,242))")
                path(rim,"\(p(25,259)) L \(p(809,259)) Q \(p(869,259)) \(p(883,248)) L \(p(866,262)) L \(p(78,265))")
                // Group the roof and the door recesses, and the two
                // levels of lining, to keep room for interior detail.
                let doors=[71,558]
                let vents=[box(69,278,145,16),box(636,278,155,13)]
                shapes(ink,[box(10,131,877,104),box(17,45,879,8)])
                band(stripe,10,91,887,35)
                shapes(enamel,[box(12,102,881,5),box(15,84,877,2),box(17,78,874,2)])
                shapes(shade,doors.map { box($0,50,122,194) }+vents)
                let panels=[(17,52),(197,357),(684,203)]
                shapes(mix(shade,air,33),panels.flatMap { u,w in
                    [box(u,59,w,2),box(u,64,w,2)]
                })
                // Both leaves reflect the platform near the step.
                shapes(enamel,doors.map { box($0+4,53,114,187) })
                fade(mix(enamel,ink,33))
                shapes(stripe,doors.map { box($0+4,91,114,35) })
                shapes(ink,doors.flatMap { [box($0+59,54,4,185),box($0+11,139,42,81),box($0+69,139,42,81)] })
                window(doors.flatMap { [box($0+15,143,34,72),box($0+73,143,34,72)] },glass)
                let bays=[(22,38),(207,101),(320,104),(436,107),(694,81),(792,73)]
                window(bays.map { box($0.0,141,$0.1,83) },glass)
                let sheen=mix(glass,windowLight ?? lit,49)
                shapes(sheen,bays.map { u,w in
                    [p(u+2,143),p(u+w/3,143),p(u+w-2,222),p(u+2*w/3,222)]
                })
                // The runner, straps and seat backs are stationary in
                // carriage space. The moving sky is the preceding path.
                let seats=bays.dropFirst().map { u,w in
                    [p(u,141),p(u,151),p(u+w/4,157),p(u+w/2,156),
                     p(u+w/2+4,152),p(u+w,154),p(u+w,141)]
                }
                shapes(mix(glass,ink,36),seats)
                let stanchions=[bays[2],bays[4]].map { u,w in box(u+w*2/3,142,3,63) }
                shapes(shade,bays.map { box($0.0,205,$0.1,3) }+stanchions)
                let handles=[234,279,344,482,714,815]
                let straps=handles.map { u in
                    [p(u,206),p(u+2,206),p(u+2,191),p(u+9,179),p(u-7,179),p(u,191)]
                }
                shapes(mix(ink,glass,40),straps)
                shapes(rim,doors.flatMap { [box($0+8,230,106,3),box($0+6,55,2,173),
                    box($0+55,96,2,39),box($0+65,96,2,39)] })
                // Windshield, sun visor, and side destination lamp.
                path(ink,"\(p(894,239)) L \(p(931,230)) L \(p(974,158)) L \(p(904,141))")
                path(glass,"\(p(900,232)) L \(p(927,224)) L \(p(963,163)) L \(p(908,149))")
                fade(mix(air,lit,55))
                poly(rim,x(908),z(155),x(954),z(181),x(948),z(193),x(908),z(163))
                // At most eight rectangles fit a single contour with
                // their return edges and the 48-command path limit.
                let slats=[79,647].flatMap { start in (0..<3).map { box(start+42*$0,281,32,7) } }
                shapes(ink,slats+[box(706,237,64,15)])
                shapes(glint,bays.map { box($0.0+1,139,$0.1-2,2) }+[box(712,241,48,6)])
                path(stripe,"\(p(900,125)) L \(p(988,143)) L \(p(989,111)) L \(p(902,91))")
                shapes(ink,[box(910,85,30,18),box(961,94,18,17)])
                if windowLight != nil {
                    for (u,a) in [(925,94),(970,102)] {
                        let r=width*33/1000
                        oval(glint,x(u),z(a),r,r)
                        lights.append(.init(path:paths.count-1,to:glint,angle:0,field:.pool))
                    }
                }
                let holes=handles.map { u in
                    [p(u+1,189),p(u+5,182),p(u-3,182)]
                }
                shapes(glint,[box(914,89,23,9),box(965,98,11,8)]+holes)
                path(ink,"\(p(912,65)) L \(p(980,81)) L \(p(974,57)) L \(p(908,41))")
            } else {
                // The reflection starts at the waterline and breaks into
                // progressively shallower facets below the hull.
                path(mix(shade,paint,31),"\(p(48,0)) L \(p(957,0)) L \(p(914,-12)) L \(p(846,-13)) L \(p(918,-22)) L \(p(641,-29)) L \(p(791,-46)) L \(p(300,-52)) L \(p(205,-34)) L \(p(31,-19)) L \(p(173,-14))")
                lights.append(.init(path:0,to:air,angle:90,field:.reflection))
                shapes(mix(air,lit,42),[box(56,-23,258,4),box(458,-38,309,3),box(755,-27,210,3)])
                // A stepped wheelhouse, vents, a funnel and mast.
                band(ink,368,208,11,158)
                band(shade,326,321,91,6)
                poly(ink,x(372),z(361),x(506),z(219),x(510),z(219),x(376),z(361))
                poly(ink,x(370),z(358),x(79),z(160),x(84),z(160),x(371),z(354))
                path(stripe,"\(p(158,207)) L \(p(132,297)) L \(p(209,297)) L \(p(246,207))")
                path(ink,"\(p(132,297)) L \(p(138,276)) L \(p(217,276)) L \(p(209,297))")
                band(shade,594,254,7,72)
                band(ink,558,318,76,7)
                band(rim,586,325,18,10)
                path(shade,"\(p(98,97)) L \(p(98,217)) L \(p(755,217)) L \(p(842,123)) L \(p(837,93))")
                path(enamel,"\(p(108,110)) L \(p(108,211)) L \(p(736,211)) L \(p(795,110))")
                fade(mix(air,lit,31))
                band(ink,82,209,686,13)
                band(rim,83,219,685,5)
                path(enamel,"\(p(461,222)) L \(p(485,275)) L \(p(734,275)) L \(p(714,222))")
                band(ink,462,272,294,7)
                window((0..<5).map { box(490+45*$0,237,34,29) },ink)
                window((0..<7).map { box(129+89*$0,144,71,49) },glass)
                shapes(rim,(0..<7).map { box(125+89*$0,139,78,5) })
                shapes(shade,(0..<7).map { box(160+89*$0,144,5,48) })
                // Railings stop at the bow. Negative space separates the
                // cabin windows from the structural posts.
                band(ink,718,167,235,5)
                shapes(ink,(0..<6).map { box(733+42*$0,119,4,51) })
                path(ink,"\(p(0,136)) L \(p(652,122)) Q \(p(878,132)) \(p(1000,157)) L \(p(947,43)) Q \(p(926,0)) \(p(849,0)) L \(p(54,0))")
                path(paint,"\(p(10,127)) L \(p(648,115)) Q \(p(873,122)) \(p(987,147)) L \(p(932,42)) L \(p(43,34))")
                fade(mix(paint,ink,37))
                path(mix(ink,paint,45),"\(p(649,115)) Q \(p(889,122)) \(p(988,147)) L \(p(937,35)) L \(p(790,22)) Q \(p(855,82)) \(p(649,115))")
                path(rim,"\(p(15,119)) L \(p(654,105)) Q \(p(866,112)) \(p(985,140)) L \(p(981,129)) Q \(p(866,104)) \(p(654,98)) L \(p(17,111))")
                shapes(ink,(0..<7).map { box(150+79*$0,65,21,15) })
                shapes(glint,[box(368,367,11,7),box(721,273,22,6)])
                let foam=mix(air,lit,59)
                path(foam,"\(p(36,5)) L \(p(391,0)) L \(p(259,-5)) L \(p(115,-2)) L \(p(-17,-5))")
                path(foam,"\(p(782,0)) Q \(p(932,3)) \(p(950,42)) L \(p(949,21)) L \(p(983,32)) Q \(p(962,11)) \(p(1031,2)) L \(p(918,-8))")
                shapes(rim,[box(624,-4,142,3),box(487,-11,108,3),box(53,-15,117,3)])
            }
        }

        // The sill follows the vanishing point all the way to the last
        // opening. Only the exposed masonry below it reaches the apron.
        // The first edge is also used to fit a freestanding railing.
        func foundation(_ wall:Facade,ground:Int,stone:String) {
            let a=wall.project(0,-48),b=wall.project(1050,-48)
            let floor=ground+2,heel=max(floor,a.y),toe=max(floor,b.y)
            let sign=a.x<b.x ? 1 : -1
            let cross=a.x+(b.x-a.x)*min(max(0,a.y-floor),a.y-b.y)/max(1,a.y-b.y)
            let darkStone=mix(mix(stone,dark,46),"101325",28)
            let saddle=wall.project(1050,4),ledge=wall.project(0,4)
            // A solid skirt across a waterfront hides the sea through
            // the entire run. Cut openings in the actual silhouette. A
            // moving vessel, wave or reflection can then pass behind it.
            var base=point(a.x,a.y),returns=[String]()
            if b.y<floor {
                base+=" L "+point(cross,floor)
                if openQuay,floor-b.y>36 {
                    let length=abs(b.x-a.x)
                    func sill(_ x:Int) -> Int {
                        a.y-(a.y-b.y)*abs(x-a.x)/max(1,length)
                    }
                    let lip=min(14,max(7,wall.height/43))
                    let start=a.x+sign*length*max(0,a.y-floor+lip+22)/max(1,a.y-b.y)
                    for i in 0..<4 {
                        let near=wall.project(i*260+20,-48).x
                        let right=wall.project(i*260+233,-48).x
                        let left=sign*(near-start)<0 ? start : near
                        let span=(right-left)*sign
                        guard span>=19,floor-sill(left)>=lip+15 else { continue }
                        let step=max(2,min(6,span/14,(floor-sill(left)-lip)/4))
                        let bevel=min(span/3,36)
                        let l=left+sign*step,r=right-sign*step
                        let u=left+sign*bevel,t=right-sign*bevel
                        let rise=min(bevel,(floor-sill(left)-lip)/2-2)
                        let head=sill(l)+lip,tail=sill(r)+lip
                        let boot=floor-step
                        // Ten commands per opening keeps the entire contour
                        // under 48. The arch and sill share a depth grid.
                        base+=" L "+point(left,floor)+" L "+point(left,boot)+" L "+point(l,boot-step)
                        base+=" L "+point(l,head+rise)+" Q "+point(l,head)+" "+point(u,sill(u)+lip)
                        base+=" L "+point(t,sill(t)+lip)+" Q "+point(r,tail)+" "+point(r,tail+rise)
                        base+=" L "+point(r,boot-step)+" L "+point(right,boot)+" L "+point(right,floor)
                        // One bevel strip follows the underside of the sill
                        // and runs down the solid side of each near jamb.
                        let outer=left-sign*step
                        returns += [point(outer,sill(outer)+5),point(outer,boot),
                                    point(left,boot),point(l,boot-step),point(l,head+rise),
                                    point(l,head-2),point(u,sill(u)+6)]
                    }
                }
                base+=" L "+point(b.x,floor)
            }
            base+=" L "+point(b.x,b.y)+" L "+point(saddle.x,saddle.y)+" L "+point(ledge.x,ledge.y)
            path(darkStone,base)

            // Reserve room for the entire set first. An occlusion line,
            // end pier, moulding and paneled base share four spare slots.
            func accent(_ ink:String,_ vertices:[String]) {
                accents.append("\(ink) M "+vertices.joined(separator:" L ")+" Z")
            }
            let x=a.x,height=wall.height
            let facing=(keyX-x)*sign
            let cap=mix(stone,air,hasSolarKey && facing>0 ? 14 : 32)
            let rim=mix(cap,lit,hasSolarKey && facing<0 ? 41 : 22)
            // In one-point perspective, a face perpendicular to the run
            // is parallel to the picture plane. Do not take its silhouette
            // into the actor's head clearance or beyond the drawing limits.
            let room=sign>0 ? x+300 : 2220-x
            var width=min(height*23/100,max(0,room-2))
            for mark in portraitMarks where (x-mark)*sign >= 0 {
                width=min(width,max(0,abs(x-mark)-110))
            }
            if width<26 || (sign>0 ? x<2 : x>1918) || wall.y-height < -300 { width=0 }
            let reach=max(3,min(14,height/48))
            let drift=hasSolarKey ? max(-reach,min(2*reach,-facing*reach/540)) : 0
            let outer=x-sign*width
            var shade=[point(outer,heel-1),point(x,heel-1)]
            if a.y>floor,b.y<floor { shade.append(point(cross,floor-1)) }
            shade += [point(b.x,toe-1),point(b.x+sign*2,toe+1)]
            if a.y>floor,b.y<floor { shade.append(point(cross+sign*4,floor+3)) }
            shade += [point(x+sign*(reach+drift),heel+reach),point(outer+sign*drift,heel+reach*2/3),
                      point(outer-sign*reach,heel+1)]
            if width>0 {
                func p(_ t:Int,_ z:Int) -> String {
                    point(x-sign*(width*t/100),wall.project(0,z).y)
                }
                // A stepped capital and a splayed foot share the exact
                // arrises of the cornice, string course and projecting sill.
                accent(cap,[point(x,heel),p(0,1000),p(100,1000),p(100,900),p(93,884),
                            p(93,856),p(98,852),p(98,765),p(91,754),p(84,700),
                            p(84,105),p(91,82),p(98,80),point(outer,heel)])
                accent(mix(darkStone,dark,35),shade)
                let line=hasSolarKey && facing<0 ? rim : darkStone
                accent(line,[p(4,908),p(99,908),p(93,884),p(93,866),p(9,866),p(9,796),
                             p(97,796),p(97,768),p(87,752),p(14,752),p(20,704),p(76,704),
                             p(76,130),p(67,154),p(67,649),p(53,677),p(28,677),p(22,649),
                             p(22,123),p(28,101),p(83,101),p(94,74),p(8,74),p(8,22),
                             p(98,22),p(98,3),p(4,3)])
            } else {
                accent(mix(darkStone,dark,35),shade)
            }
            // A continuous strip beneath the sill feeds four recessed
            // panels. Stop at the paving intersection even within a bay.
            if !returns.isEmpty {
                returns += [point(b.x,b.y+5),point(b.x,b.y+1),point(cross,min(a.y,floor)+1)]
                accent(mix(stone,air,18),returns)
            } else if floor-b.y>12 {
                let start=a.x+(b.x-a.x)*max(0,a.y-floor+10)/max(1,a.y-b.y)
                let top=min(floor-10,a.y)
                var panels=[point(start,top+2),point(b.x,b.y+2),point(b.x,b.y+6)]
                for i in (0..<4).reversed() {
                    let l=wall.project(i*260+27,-48),r=wall.project(i*260+234,-48)
                    let left=sign*(l.x-start)<0 ? start : l.x
                    guard (r.x-left)*sign>6,r.y<floor-10 else { continue }
                    let bottom=floor-3
                    let high=b.y+(top-b.y)*abs(b.x-r.x)/max(1,abs(b.x-start))
                    let low=b.y+(top-b.y)*abs(b.x-left)/max(1,abs(b.x-start))
                    panels += [point(r.x,high+6),point(r.x,bottom),point(left,bottom),point(left,low+6)]
                }
                panels.append(point(start,top+6))
                accent(mix(stone,air,14),panels)
            }
        }

        // Map a rectified facade to a one-point perspective plane. Equal bays
        // have equal increments in reciprocal scale, including their arches.
        func arcade(_ x:Int,_ y:Int,_ height:Int) throws {
            guard abs(x-v)>=320,y>h else { throw DirectionFailure("拱廊近端要在地平线下，距消失点至少 320") }
            let c=b.tint ?? dark
            let edge=mix(c,air,56),trim=mix(mix(c,fire,46),lit,17)
            let wall=Facade(v:v,h:h,x:x,y:y,height:height)
            func project(_ u:Int,_ elevation:Int,_ dx:Int=0) -> String {
                let p=wall.project(u,elevation)
                return point(p.x+dx,p.y)
            }
            func beam(_ color:String,_ u:Int,_ a:Int,_ w:Int,_ d:Int) {
                path(color,"\(project(u,a)) L \(project(u+w,a)) L \(project(u+w,a+d)) L \(project(u,a+d))")
            }
            // The same pane supplies the visible window and the broken
            // reflection on the paving. The second bay picks up cool sky.
            func pane(_ i:Int) -> (head:String,sill:String) {
                let head=i%2==0 ? fire : mix(fire,lit,44)
                let sill=i==1 ? air : lit
                return (mix(head,air,i*6),mix(sill,air,i*9))
            }
            if b.kind == .reflection {
                // Elevation -48 is the bottom of the projecting plinth.
                // Mirror about it in each bay before projecting to the
                // pavement. Shared screen x survives either vanishing side.
                func image(_ u:Int,_ elevation:Int) -> String { project(u,-96-elevation) }
                func wash(_ to:String) {
                    lights.append(.init(path:paths.count-1,to:to,angle:90,field:.reflection))
                }
                beam(c,0,-832,1050,784)
                wash(mix(air,c,48))
                for i in 0..<4 {
                    let u=i*260
                    let light=pane(i)
                    let glow=mix(light.sill,light.head,32)
                    // Ripples bend the edges across the screen. Changing
                    // facade depth here would also move the y coordinate
                    // and leave a row of diagonal saw teeth.
                    func broken(_ side:Int,_ e:Int,_ dx:Int) -> String {
                        let width=1000+(u+side)*5
                        let scale=min(28,abs(x-v)*130/width)
                        return project(u+side,-96-e,dx*scale/20)
                    }
                    var line=image(u+32,88)
                    for k in 1...10 {
                        let z=88+k*52-pick(2...31)
                        let step=pick(-3...8)+k/2
                        line += " L "+broken(32,z-8,step)+" L "+broken(32,z,pick(-3...4))
                    }
                    line += " Q "+image(u+129,794)+" "+image(u+228,608)
                    for k in (1...10).reversed() {
                        let z=88+k*52-pick(3...30)
                        let step=pick(-5...8)+k/2
                        line += " L "+broken(228,z,pick(-3...4))+" L "+broken(228,z-7,-step)
                    }
                    line += " L "+image(u+228,88)
                    path(glow,line)
                    wash(mix(light.head,c,38))
                    if clearBays.contains(i) {
                        // The sill replaces the central post in the wet
                        // ground as well. Retain one moving reflection.
                        path(mix(glow,c,47),"\(image(u+32,88)) L \(image(u+228,88)) L \(image(u+228,108)) L \(image(u+32,108))")
                        if i<lightBudget-5 { wash(mix(air,c,40)) }
                    } else {
                        // The cross bar and the mullion meet in one contour.
                        path(mix(c,air,18),"\(image(u+122,88)) L \(image(u+122,225)) L \(image(u+32,225)) L \(image(u+32,248)) L \(image(u+122,248)) L \(image(u+119,438)) L \(image(u+127,492)) L \(image(u+124,608)) L \(image(u+134,608)) L \(image(u+140,432)) L \(image(u+134,248)) L \(image(u+228,248)) L \(image(u+228,225)) L \(image(u+134,225)) L \(image(u+134,88))")
                        if i<lightBudget-5 { wash(mix(air,c,48)) }
                    }
                    let z=pick(132...210)
                    path(mix(glow,lit,63),"\(broken(70,z,28)) L \(broken(70,z-6,4)) L \(broken(70,z-9,13)) L \(broken(70,z-7,-48)) L \(broken(70,z,-59)) L \(broken(70,z+1,-8)) L \(broken(70,z+8,4)) L \(broken(70,z+5,10))")
                }
                return
            }
            if let ground=pavingEdge,ground>h {
                // Each of the four bays has a load-bearing pier. In
                // perspective the foot can recede above the paving edge.
                // Extend the same plinth contour down to the deck only
                // where the support is exposed. Never move a pane.
                let direction=x<v ? 1 : -1
                let foot=(y-h)*1000+height*48
                func post(_ u:Int) -> (x:Int,y:Int) {
                    let scale=1000+u*5
                    return (v+(x-v)*1000/scale,h+foot/scale)
                }
                if closedBase {
                    foundation(wall,ground:ground,stone:c)
                } else {
                    var line=project(0,-48)
                    var endSupported=false
                    for i in 0...4 {
                        let u=i*260
                        let a=post(max(0,u-18)),b=post(min(1050,u+30))
                        let gap=ground-max(a.y,b.y)
                        let width=abs(b.x-a.x)
                        guard gap>3,width>=2 else { continue }
                        let collar=min(gap/3,10)
                        let taper=width*collar/(1+abs(a.y-b.y))
                        let inset=min(7,width/4,collar,taper)*direction
                        if i>0 { line+=" L "+point(a.x,a.y) }
                        line+=" L "+point(a.x+inset,a.y+collar)
                        line+=" L "+point(a.x+inset,ground+2)
                        line+=" L "+point(b.x-inset,ground+2)
                        line+=" L "+point(b.x-inset,b.y+collar)
                        line+=" L "+point(b.x,b.y)
                        endSupported=i==4
                    }
                    if !endSupported { line+=" L "+project(1050,-48) }
                    path(c,line+" L "+project(1050,4)+" L "+project(0,4))
                }
            } else { beam(c,0,-48,1050,52) }
            // The lit return faces the vanishing point, on either side
            // of the canvas. Carry the same air colour into the ironwork.
            beam(x<v ? c : edge,0,0,1050,1000)
            fade(x<v ? edge : c,0)
            // Project recesses in the cornice on the same depth grid.
            var crown=project(0,1000)+" L "+project(1050,1000)+" L "+project(1050,900)
            for n in (0..<10).reversed() {
                let u=n*105
                crown+=" L "+project(u+61,900)+" L "+project(u+54,865)+" L "+project(u+34,865)+" L "+project(u+28,900)
            }
            path(mix(c,dark,32),crown+" L "+project(0,900))
            beam(trim,0,853,1050,8)
            beam(mix(c,air,10),0,765,1050,92)
            beam(edge,0,775,1050,12)
            beam(mix(c,dark,18),0,0,1050,80)
            beam(trim,0,76,1050,8)
            for i in 0..<4 {
                let u=i*260,light=pane(i)
                let ink=mix(mix(c,dark,28),air,i*13)
                let rim=mix(trim,air,i*11)
                func arch(_ color:String,_ a:Int,_ d:Int) {
                    let left=u+a,right=u+260-a
                    // Split the arch before projection. Its centre has
                    // the same depth as the central window mullion.
                    let mid=u+130,top=490+d*3/4
                    let shoulder=490+d/2
                    let crown="C \(project(left,shoulder)) \(project((left+mid)/2,top)) \(project(mid,top)) C \(project((right+mid)/2,top)) \(project(right,shoulder)) \(project(right,490))"
                    path(color,"\(project(left,88)) L \(project(left,490)) \(crown) L \(project(right,88))")
                }
                arch(rim,24,310)
                arch(light.head,32,282)
                lights.append(.init(path:paths.count-1,to:light.sill,angle:90,field:.glass))
                func p(_ x:Int,_ y:Int) -> String { project(u+x,y) }
                if clearBays.contains(i) {
                    // Move the glass reflection to the reveal. Preserve
                    // all three paint slots and the pane's moving light.
                    path(mix(light.head,light.sill,40),"\(p(43,132)) L \(p(48,476)) Q \(p(48,614)) \(p(106,657)) Q \(p(64,606)) \(p(61,474)) L \(p(51,196))")
                    if i<lightBudget-5 { fade(light.sill) }
                    let recess=mix(ink,light.head,38)
                    path(recess,"\(p(32,88)) L \(p(32,490)) Q \(p(32,620)) \(p(87,680)) Q \(p(39,611)) \(p(39,490)) L \(p(39,99)) L \(p(228,99)) L \(p(228,88))")
                    path(mix(rim,light.sill,64),"\(p(220,100)) L \(p(220,481)) Q \(p(220,613)) \(p(187,654)) Q \(p(228,608)) \(p(228,490)) L \(p(228,100))")
                } else {
                    // Branch the tracery from the centre post to the spring
                    // points. Keep the light well visible through the fan.
                    // A soft, angled image of the sky catches one side of
                    // the glass. Stop at the inner edge of the arched reveal.
                    path(mix(light.head,light.sill,62),"\(p(34,246)) L \(p(86,588)) L \(p(100,618)) L \(p(64,291)) L \(p(128,651)) L \(p(151,652)) L \(p(70,210)) L \(p(42,170))")
                    if i<lightBudget-5 { fade(light.sill) }
                    path(ink,"\(p(122,88)) L \(p(122,225)) L \(p(32,225)) L \(p(32,237)) L \(p(122,237)) L \(p(122,477)) Q \(p(98,546)) \(p(33,566)) L \(p(34,582)) Q \(p(91,573)) \(p(125,510)) L \(p(125,702)) L \(p(133,702)) L \(p(133,512)) Q \(p(165,573)) \(p(226,582)) L \(p(227,566)) Q \(p(161,546)) \(p(134,477)) L \(p(134,237)) L \(p(228,237)) L \(p(228,225)) L \(p(134,225)) L \(p(134,88))")
                    beam(ink,u+32,454,196,13)
                }
                // A cast-iron pier has a broad foot and a flared capital.
                path(ink,"\(p(0,6)) L \(p(25,6)) L \(p(25,68)) L \(p(19,83)) L \(p(15,112)) L \(p(15,556)) Q \(p(16,646)) \(p(54,712)) L \(p(54,732)) L \(p(29,732)) L \(p(29,763)) L \(p(0,763))")
                path(rim,"\(p(3,17)) L \(p(21,17)) L \(p(21,26)) L \(p(9,29)) L \(p(9,75)) L \(p(7,85)) L \(p(6,561)) Q \(p(7,686)) \(p(44,719)) L \(p(4,713))")
            }
        }

        /// A view from the stage. The boxes and balcony follow one
        /// curved wall. The seat banks fan out towards the apron, with
        /// a single uninterrupted aisle down to the orchestra pit.
        /// 1 wall + 1 cove + 1 pit + 5×3 boxes + 2 sconces + 4 fasciae +
        /// 4×2×2 banks. The whole plate fits in one 40-path layer.
        func auditorium() {
            let edge=max(400,min(930,pavingEdge ?? h+114))
            let middle=min(1090,max(830,b.x ?? v))
            let line=edge*41/100
            let rise=max(34,line/4)
            let cloth=b.tint ?? mix(fire,dark,36)
            let brass=b.trim ?? mix(lit,fire,45)
            let bulb=windowLight ?? lit
            let velvet=mix(cloth,dark,24),wood=mix(cloth,dark,70)
            let pit=mix(dark,"100F19",38)
            let aged=mix(brass,wood,58),rim=mix(brass,bulb,24)
            let plaster=mix(wood,air,22)
            func y(_ x:Int,_ base:Int) -> Int {
                let d=x-middle
                return base-rise*d*d/(1120*1120)
            }
            // For a quadratic cap, recover the control ordinate
            // from the sag at its midpoint and the two endpoints.
            func cove(_ ink:String,_ base:Int,_ width:Int) {
                let a=y(-100,base),b=y(2020,base),control=2*y(960,base)-(a+b)/2
                path(ink,"\(point(-100,a)) Q \(point(960,control)) \(point(2020,b)) L \(point(2020,b+width)) Q \(point(960,control+width)) \(point(-100,a+width))")
            }
            bar(plaster,-182,-172,2284,1450)
            if lights.count<lightBudget { fade(pit) }
            cove(wood,line/4-56,47)
            let depth=max(34,line/4)
            let top=line+depth+max(20,(edge-line)/11)
            // The darkness between individual chairs should read all
            // the way to the floor, including the last row at the apron.
            bar(mix(pit,wood,12),-92,top-8,2104,edge-top+56)
            var lamps=[[String]](),rays=[[String]]()
            // Each box has a rim, a dark opening and one continuous
            // drape. The hems of the wings run behind the gallery.
            let pitch=404
            for i in -2...2 {
                let x=960+pitch*i+(middle-960)/3
                let top=y(x,line/4+17),foot=y(x,line)
                let pad=159+abs(i)*6
                func opening(_ ink:String,_ radius:Int,_ lift:Int) {
                    let apex=top+lift,shoulder=apex+max(24,(foot-apex)*38/100)
                    path(ink,"\(point(x-radius,foot+18)) L \(point(x-radius,shoulder)) C \(point(x-radius,apex)) \(point(x-radius/2,apex)) \(point(x,apex)) C \(point(x+radius/2,apex)) \(point(x+radius,apex)) \(point(x+radius,shoulder)) L \(point(x+radius,foot+18))")
                }
                opening(mix(aged,wood,17+abs(i)*12),pad,0)
                opening(pit,pad-10,8)
                if abs(i)==1,lights.count<lightBudget { fade(mix(wood,brass,18)) }
                let l=x-pad+13,r=x+pad-13,m=top+(foot-top)*48/100
                let a=top+18,k=max(19,(foot-top)/4)
                let cut=mix(velvet,wood,16+abs(i)*12)
                path(cut,"\(point(l,foot+20)) L \(point(l,m)) Q \(point(l,a)) \(point(x,a)) Q \(point(r,a)) \(point(r,m)) L \(point(r,foot+20)) L \(point(r-k,foot+20)) Q \(point(r-16,foot-22)) \(point(r-17,m+5)) Q \(point(x+k,m-12)) \(point(x,a+13)) Q \(point(x-k,m-12)) \(point(l+17,m+5)) Q \(point(l+16,foot-22)) \(point(l+k,foot+20))")
                if i<2 {
                    let cx=x+pitch/2,cy=y(cx,line*65/100)
                    let w=max(7,line/29),t=max(14,line/12)
                    rays.append([point(cx-2,cy-t-18),point(cx+w+4,cy),point(cx+4,cy+t),
                                 point(cx,cy+t+28),point(cx-4,cy+t),point(cx-w-4,cy)])
                    lamps.append([point(cx,cy-t),point(cx+w,cy-6),point(cx+4,cy+t/2),
                                  point(cx,cy+t/2+3),point(cx-4,cy+t/2),point(cx-w,cy-6)])
                }
            }
            shapes(mix(aged,brass,14),rays)
            let wallLight=b.sconces==true
            shapes(mix(brass,bulb,wallLight ? 70 : 19),lamps)
            if brushOnly,lights.count<lightBudget {
                // Persist the material on the four registered wall mounts.
                // Older scenery keeps its original flat lamp inlays.
                lights.append(.init(path:paths.count-1,to:bulb,angle:90,field:wallLight ? .sconces : .inlay))
            }
            // Keep the fascia below the box openings dark. Break the
            // polished edge into short, directional glints.
            cove(wood,line-4,depth)
            if lights.count<lightBudget { fade(mix(plaster,brass,16)) }
            cove(aged,line-6,8)
            cove(mix(wood,brass,39),line+depth-12,5)
            var glints=[[String]]()
            for i in [-3,-1,1,3] {
                let x=960+i*278+pick(-56...56),size=pick(36...99)
                glints.append([point(x-size,y(x-size,line-5)),point(x+size,y(x+size,line-5)),
                               point(x,y(x,line-2)),point(x-size/2,y(x-size/2,line-3))])
            }
            // Four low brass nosings follow the widening centre aisle.
            for (i,offset) in [13,33,59,89].enumerated() {
                let step=top+(edge-top)*offset/100
                let side=37+22*i
                glints.append([point(middle-side,step),point(middle+side,step),
                               point(middle+side-6,step+2+i),point(middle-side+9,step+2+i)])
            }
            shapes(mix(rim,aged,38),glints)

            for row in 0..<4 {
                let offset=[0,17,38,65][row]
                let y0=top+(edge-top)*offset/100
                let seat=max(25,(edge-top)*(17+3*row)/100)
                let left=middle-42-24*row,right=middle+42+24*row
                for side in 0...1 {
                    let l=side==0 ? -40 : right,r=side==0 ? left : 1960
                    let seats=min(12,max(6,(r-l)/(69+16*row)))
                    let key=keyX<960 ? 0 : 1
                    let shadow=mix(velvet,pit,70-2*row)
                    let cover=mix(velvet,pit,54-row*9)
                    let facing=mix(cover,brass,side==key ? 18 : 11)
                    // The gap between two rounded cushions reveals the
                    // row behind it. Keep both sides of the aisle
                    // open even when the vanishing point is off centre.
                    func bank(_ ink:String,_ inset:Int) {
                        let foot=row==3 ? edge+32 : top+(edge-top)*[17,38,65][row]/100+max(8,seat/5)
                        func arc(_ x:Int) -> Int {
                            let d=x-middle
                            return y0+inset-(16+row*5)*d*d/1_250_000
                        }
                        // Both cubic shoulders meet at the crown. Return
                        // to the baseline between chairs, so a pair of
                        // handles near the crown cannot fill the whole row.
                        var chairs=[String]()
                        let gap=2+row
                        for j in 0..<seats {
                            let a=l+(r-l)*j/seats+gap+(key==0 ? inset : inset/3)
                            let b=l+(r-l)*(j+1)/seats-gap-(key==1 ? inset : inset/3)
                            let centre=(a+b)/2,crest=arc(centre)
                            let dx=max(1,(b-a)/16)
                            let shoulder=crest+max(5,seat/7)
                            let base=foot+8
                            let crown=point(centre,crest)
                            let start=point(a,base)
                            let left=" C \(point(a,shoulder)) \(point(a+dx,crest)) \(crown)"
                            let right=" C \(point(b-dx,crest)) \(point(b,shoulder)) \(point(b,base))"
                            // A retraced baseline closes each cushion.
                            // Up to 12 seats and 47 commands per bank.
                            chairs.append(start+left+right+" L \(point(a,base))")
                        }
                        path(ink,chairs.joined(separator:" L "))
                    }
                    bank(facing,0)
                    bank(cover,3+row)
                    if row>=2,lights.count<lightBudget { fade(shadow) }
                }
            }
        }

        /// Two gathered panels. Their folds converge at the tieback
        /// and open again near the floor. The same cloth and thread
        /// feed three hanging swags. 2×14 + 10 contours, up to 8 fades.
        func curtain(_ centre:Int,_ hem:Int,_ opening:Int) {
            let cloth=b.tint ?? mix(fire,dark,43)
            let thread=b.trim ?? mix(lit,fire,45)
            let core=mix(cloth,dark,69),rim=mix(cloth,lit,24)
            let cord=mix(thread,dark,38),satin=mix(thread,lit,38)
            let bottom=min(1020,max(530,hem))
            let half=min(840,max(420,opening))
            let centre=min(1380,max(540,centre))
            let sag=max(52,min(143,100+(b.rise ?? 0)/3))
            for side in [1,-1] {
                let available=side>0 ? centre : 1920-centre
                let actor=portraitMarks.map { side>0 ? $0 : 1920-$0 }.min() ?? 1920
                let width=max(142,min(578,available-half,max(142,actor-104)))
                let knot=min(width*58/100,actor>195 ? actor-94 : 124)
                let tie=bottom*pick(59...67)/100
                let hem=width*87/100
                let litSide=side>0 ? keyX>centre : keyX<centre
                let light=litSide ? rim : mix(cloth,lit,12)
                func x(_ u:Int) -> Int { side>0 ? u : 1920-u }
                func p(_ u:Int,_ y:Int) -> String { point(x(u),y) }
                func border(_ start:Int,_ end:Int,_ gap:Int) -> String {
                    let d=(end-start)/4
                    return "C \(p(start+d,tie-98)) \(p(end-d,tie-42)) \(p(end,tie+gap)) "
                }
                let body="\(p(-260,-228)) L \(p(width+48,-228)) " +
                    "C \(p(width+46,112)) \(p(width-24,tie-127)) \(p(knot,tie)) " +
                    "C \(p(knot+8,tie+66)) \(p(hem,bottom-84)) \(p(hem,bottom-13)) " +
                    "Q \(p(hem-23,bottom+8)) \(p(hem-60,bottom-6)) " +
                    "Q \(p(hem/3,bottom+12)) \(p(-260,bottom))"
                path(core,body)
                if lights.count<lightBudget { fade(mix(dark,core,49)) }
                for j in 0..<4 {
                    let u=width*(j*24+8)/100
                    let a=knot*(j*24+10)/100
                    let z=hem*(j*24+7)/100
                    let pitch=width/7
                    let mid=(tie+bottom)/2
                    let foot=bottom-(j==3 ? 14 : pick(4...10))
                    let band="\(p(u-pitch,-145)) Q \(p(u-pitch,108)) \(p(u-pitch,tie-156)) " +
                        border(u-pitch,a-13,1) +
                        "Q \(p(z-pitch,mid)) \(p(z-pitch,foot)) " +
                        "Q \(p(z,foot+12)) \(p(z+pitch/3,foot)) " +
                        "Q \(p(z+pitch/4,mid-16)) \(p(a+9,tie)) " +
                        "C \(p(a+13,tie-41)) \(p(u+pitch/2,tie-146)) \(p(u+pitch/2,-148))"
                    path(j==0 ? mix(core,cloth,53) : cloth,band)
                    if j%2==1,lights.count<lightBudget { fade(mix(core,cloth,41)) }
                    let sheen="\(p(u,19)) C \(p(u+14,tie-122)) \(p(a+5,tie-52)) \(p(a,tie-16)) " +
                        "Q \(p(a-3,tie-76)) \(p(u-pitch/3,109))"
                    path(j==0 ? mix(cloth,core,37) : light,sheen)
                }
                // The cord runs under tension around the bundle. The
                // loose loop and weighted tassel hang vertically.
                path(cord,"\(p(-165,tie-68)) Q \(p(36,tie+16)) \(p(knot+4,tie-9)) " +
                     "L \(p(knot+5,tie+15)) Q \(p(43,tie+46)) \(p(-164,tie-39))")
                path(satin,"\(p(-110,tie-37)) Q \(p(38,tie+15)) \(p(knot+5,tie-7)) " +
                     "L \(p(knot+5,tie-2)) Q \(p(40,tie+22)) \(p(-110,tie-37))")
                let drop=bottom/8
                path(thread,"\(p(knot-10,tie+6)) Q \(p(knot+28,tie+3)) \(p(knot+12,tie+drop)) " +
                     "L \(p(knot+8,tie+drop)) Q \(p(knot+14,tie+22)) \(p(knot-10,tie+13))")
                let tassel=tie+drop
                path(cord,"\(p(knot+10,tassel-4)) Q \(p(knot+21,tassel+4)) \(p(knot+27,tassel+47)) " +
                     "Q \(p(knot+8,tassel+54)) \(p(knot-5,tassel+47)) Q \(p(knot,tassel+6)) \(p(knot+10,tassel-4))")
                oval(thread,x(knot+10),tassel,9,12)
            }
            let rail=max(-36,min(48,bottom/18))
            bar(core,-258,-260,2436,rail+260)
            let joins=[-145,centre-350,centre+350,2065]
            for j in 0..<3 {
                let a=joins[j],d=joins[j+1],w=d-a
                let drop=sag+(j==1 ? -27 : 20)
                func drape(_ offset:Int) -> String {
                    let y=rail+offset
                    return "C \(point(a+w/4,y+drop)) \(point(d-w/4,y+drop)) \(point(d,y-26))"
                }
                path(cloth,"\(point(a,-247)) L \(point(a,rail-26)) "+drape(0)+" L \(point(d,-247))")
                if lights.count<lightBudget { fade(core) }
                path(rim,"\(point(a,rail-58)) "+drape(-32)+" Q \(point((a+d)/2,rail+drop-13)) \(point(a,rail-58))")
                let y=rail+drop-5
                path(cord,"\(point(a,rail-31)) "+drape(-5) +
                     " C \(point(d-w/4,y-6)) \(point(a+w/4,y-6)) \(point(a,rail-31))")
            }
        }

        func eave(_ y:Int,_ rise:Int) {
            let c=b.tint ?? dark,edge=mix(c,air,46)
            func p(_ x:Int,_ offset:Int) -> String { point(x,y+offset+x*rise/1920) }
            func band(_ ink:String,_ d:Int,_ t:Int) {
                path(ink,"\(p(-240,d)) L \(p(2160,d)) L \(p(2160,d+t)) L \(p(-240,d+t))")
            }
            path(edge,"-240 -300 L 2160 -300 L \(p(2160,0)) L \(p(-240,0))")
            fade(c)
            let trim=mix(c,fire,48)
            // Project each rafter backwards from its seat on the
            // steel fascia. Intersect the ray with the overscan box
            // before rounding, keeping even the outside return on its
            // own line to the common vanishing point.
            let exposed=stationRoof && max(y,y+rise)>115 && min(y,y+rise)>0 && max(y,y+rise)<h+20
            func flared(_ x:Int) -> String {
                let dx=Double(x-v),dy=Double(y-42+x*rise/1920-h)
                guard dy < -1 else { return point(x,-225) }
                let scale=Double(-225-h)/dy
                let factor=dx<0 ? min(scale,Double(-294-v)/dx) :
                    dx>0 ? min(scale,Double(2214-v)/dx) : scale
                let q=max(1,factor)
                return point(v+Int((q*dx).rounded()),h+Int((q*dy).rounded()))
            }
            for i in -1...8 {
                let x=i*292-48
                if exposed,(0...1920).contains(x) {
                    let top=flared(x),plane=flared(x+26),rim=flared(x+29)
                    path(c,"\(p(x,-42)) L \(top) L \(plane) L \(p(x+26,-42))")
                    path(edge,"\(p(x+26,-42)) L \(plane) L \(rim) L \(p(x+29,-42))")
                    continue
                }
                let near=x+(x-v)*2/3
                path(c,"\(p(x,-42)) L \(point(near,-225)) L \(point(near+64,-225)) L \(p(x+26,-42))")
                path(edge,"\(p(x+26,-42)) L \(point(near+64,-225)) L \(point(near+70,-225)) L \(p(x+29,-42))")
            }
            band(c,-90,74)
            band(edge,-90,5)
            band(trim,-36,6)
            band(c,-24,24)
            band(mix(c,fire,70),-4,4)
            guard exposed else { return }
            let metal=mix(c,air,24),darkEdge=mix(c,dark,48)
            let bevel=mix(edge,lit,20),under=mix(darkEdge,"181926",24)
            // Six bearing shoes. Their spacing belongs to the rafters,
            // not the screen. The lower flange catches the grazing key.
            let shoes=(1...6).map { $0*292-35 }
            let start=paths.count
            band(under,-84,10)
            band(metal,-74,4)
            band(under,-25,13)
            band(edge,-12,3)
            shapes(under,shoes.map { x in
                [p(x-25,-87),p(x+27,-87),p(x+19,-68),p(x+14,-9),p(x-14,-9),p(x-20,-68)]
            })
            shapes(metal,shoes.map { x in
                [p(x-19,-84),p(x+18,-84),p(x+12,-69),p(x+9,-10),p(x-9,-10),p(x-13,-69)]
            })
            shapes(bevel,shoes.map { x in
                [p(x-18,-82),p(x+17,-82),p(x+14,-78),p(x-13,-78)]
            })
            func bolt(_ x:Int,_ dy:Int) -> [String] {
                [p(x-5,dy),p(x-3,dy-4),p(x+3,dy-4),p(x+5,dy),p(x+3,dy+5),p(x-3,dy+5)]
            }
            for depth in [-62,-20] {
                shapes(under,shoes.map { bolt($0,depth) })
                shapes(bevel,shoes.map { x in [p(x-3,depth),p(x,depth-3),p(x+3,depth),p(x,depth+1)] })
            }
            let sun=min(1810,max(110,keyX))
            path(mix(bevel,fire,40),"\(p(sun-182,-5)) L \(p(sun+27,-7)) L \(p(sun+166,-5)) L \(p(sun-43,-2))")
            // The carried detail can be omitted from dense sets. The
            // untrimmed canopy still has exactly 26 source contours.
            closedBase=true
            accents=Array(paths[start...])
            paths.removeSubrange(start...)

        }

        func clock(_ x:Int,_ y:Int,_ r:Int) {
            let metal=b.tint ?? fire,edge=mix(dark,metal,48)
            let detailed=brushOnly && lightBudget==8 && (72...166).contains(r)
            let bearing=keyX<x ? 135 : 45
            func bevel(_ to:String,_ fallback:Int) {
                if detailed {
                    lights.append(.init(path:paths.count-1,to:to,angle:bearing,field:.burnished))
                } else { fade(to,fallback) }
            }
            if landmark {
                // A station clock that carries the composition needs its
                // cast housing. Keep the dial, hands and path count intact.
                // Work in hundredths of the radius around the axle.
                func casing(_ inset:Int) -> String {
                    func p(_ u:Int,_ a:Int) -> String {
                        point(x+u*r/100,y+a*r/100)
                    }
                    let neck=28-inset,wing=129-inset
                    let crown = -151+inset
                    let foot=144-inset
                    var d=point(x-neck*r/100,-200)+" L "+point(x+neck*r/100,-200)
                    var reflected=[String]()
                    var previous:String?
                    func edge(_ u:Int,_ a:Int,via control:(Int,Int)?=nil) {
                        func command(_ sign:Int) -> String {
                            guard let c=control else { return " L " }
                            return " Q "+p(sign*c.0,c.1)+" "
                        }
                        d+=command(1)+p(u,a)
                        if let previous { reflected.append(command(-1)+previous) }
                        previous=p(-u,a)
                    }
                    edge(neck,crown-15)
                    edge(49,crown-15)
                    edge(54,crown)
                    edge(wing-14,-97,via:(104,crown+9))
                    edge(wing,-97)
                    edge(wing,-78)
                    edge(wing-8,-73)
                    edge(wing-8,74)
                    edge(wing,78)
                    edge(wing,93)
                    edge(wing-16,94)
                    edge(54,foot-13,via:(101,foot-16))
                    edge(42,foot)
                    edge(0,foot+15)
                    return d+reflected.reversed().joined()
                }
                path(dark,casing(0))
                if lights.count<lightBudget-3 { fade(mix(dark,metal,32)) }
                path(mix(metal,lit,38),casing(10))
                if lights.count<lightBudget-3 { bevel(mix(dark,metal,29),keyX<x ? 34 : 146) }
            } else {
                bar(dark,x-r/8,-200,max(3,r/4),y+200)
                bar(edge,x-r/8,-200,max(1,r/22),y+200)
            }
            let shell=mix(dark,air,32)
            oval(shell,x,y,r,r)
            if lights.count<lightBudget-2 { fade(dark) }
            oval(mix(metal,lit,60),x,y-r/40,r*93/100,r*93/100)
            bevel(edge,120)
            oval(dark,x,y,r*89/100,r*89/100)
            oval(lit,x,detailed ? y : y+r/40,r*81/100,r*81/100)
            if detailed {
                lights.append(.init(path:paths.count-1,to:mix(metal,air,68),angle:90,field:.dial))
            } else { fade(mix(metal,lit,26),105) }
            func tick(_ a:Double,_ start:Int,_ end:Int,_ width:Int,hand:Bool=false) {
                func polar(_ distance:Int,_ offset:Int,_ minute:Int=0) -> String {
                    let theta=a+Double(minute)*Double.pi/30
                    let dx=Double(distance)*sin(theta)+Double(offset)*cos(theta)
                    let dy=Double(offset)*sin(theta)-Double(distance)*cos(theta)
                    if detailed { return point(x+Int(dx.rounded()),y+Int(dy.rounded())) }
                    return point(x+Int(dx),y+Int(dy))
                }
                let w=max(1,width)
                if detailed && hand {
                    let neck=max(1,w/2),heel=start+w
                    let blade=end*7/10
                    let left=polar(start,0)+" L "+polar(heel,-w)+" L "+polar(0,-neck)
                        + " Q "+polar(blade/2,-neck)+" "+polar(blade,-w)
                    let right=polar(end,0)+" L "+polar(blade,w)+" Q "+polar(blade/2,neck)
                        + " "+polar(0,neck)+" L "+polar(heel,w)
                    path(dark,left+" L "+right)
                } else if detailed {
                    // Each hour and its four minute divisions are one
                    // editable ink. Retrace connectors in reverse order.
                    var marks=[[polar(start,-w),polar(end,-w),polar(end,w),polar(start,w)]]
                    if r>=88 {
                        for i in 1...4 {
                            marks.append([polar(end-r/22,0,i),polar(end,-1,i),polar(end,1,i)])
                        }
                    }
                    shapes(dark,marks)
                } else if hand {
                    let t=end*3/4
                    path(dark,"\(polar(start,-2*w)) L \(polar(0,-w)) L \(polar(t,-w)) L \(polar(end,0)) L \(polar(t,w)) L \(polar(0,w)) L \(polar(start,2*w)) L \(polar(start-w,0))")
                } else {
                    let bevel=max(1,w/2)
                    path(dark,"\(polar(start,-bevel)) L \(polar(end,-w)) L \(polar(end,w)) L \(polar(start,bevel))")
                }
            }
            for i in 0..<12 {
                let cardinal=i%3==0
                let length=detailed ? (cardinal ? 63 : 67) : (cardinal ? 56 : 65)
                tick(Double(i)*Double.pi/6,r*length/100,r*74/100,r/(detailed && cardinal ? 32 : 46))
            }
            let minute=Double(b.minute ?? 605)
            tick(minute*Double.pi/360,-r/10,r*44/100,r/19,hand:true)
            // Leave air between the minute tip and even the longest index.
            tick(minute*Double.pi/30,-r/6,r*(detailed ? 59 : 70)/100,r/34,hand:true)
            oval(dark,x,y,max(2,r/12),max(2,r/12))
            oval(metal,x,y,max(1,r/27),max(1,r/27))
        }

        /// Sample a painted cloud bank, after the sky brush
        /// has applied its seed, shear and clearance under the roof.
        /// Compress the complete control hull inside the convex crystal.
        func reflectedSky(_ sky:Piece,_ weather:Clouds,_ x:Int,_ y:Int,_ r:Int) -> [String] {
            guard sky.paths.count==21,let range=weather.mirrorPair else { return [] }
            let pair=sky.paths[range]
            let art=DirectorPart("",0,0,pair.joined(separator:"\n")).art
            guard art.shapes.count==2,art.shapes.allSatisfy({ $0.commands.count<=38 }) else { return [] }
            let box=Rect.bounding(points:PointEditing.points(in:art).map(\.position))
            guard box.width>0,box.height>0 else { return [] }
            let radius=Double(r)
            let lift=min(0.07,max(-0.07,Double(h-y)/1500))
            let offset=Vec2(keyX<x ? -0.07 : 0.07,lift-0.13)
            var layers=[String]()
            for (i,path) in pair.enumerated() {
                var words=path.split(separator:" ").map(String.init)
                words[0]=mix(words[0],i==0 ? air : lit,22)
                var col:Int?
                for j in words.indices.dropFirst() {
                    guard let a=Double(words[j]) else { continue }
                    if let k=col,let b=Double(words[k]) {
                        let q=DirectorSetDrawing.glassPoint(Vec2(b,a),in:box)+offset
                        let scale=radius*min(1,0.72/max(0.01,q.length))
                        let px=x+Int((scale*q.x).rounded())
                        let py=y+Int((scale*q.y).rounded())
                        words[k]=String(px)
                        words[j]=String(py)
                        col=nil
                    } else { col=j }
                }
                layers.append(words.joined(separator:" "))
            }
            return layers
        }

        // A curved highlight on the light-facing edge, inside the rim.
        func glassCatch(_ x:Int,_ y:Int,_ r:Int) -> String {
            let sign=keyX<x ? -1 : 1
            func p(_ a:Int,_ z:Int) -> String { point(x+sign*a*r/100,y+z*r/100) }
            let white=mix(lit,"FFFFFF",76)
            return white+" M "+p(10,-71)+" Q "+p(40,-70)+" "+p(58,-41)
                + " L "+p(48,-43)+" Q "+p(36,-61)+" "+p(10,-71)+" Z"
        }

        // The brass face, lacquered recess and turned edges take
        // different widths of reflection from the same distant light.
        func rivetGlints(_ x:Int,_ y:Int,_ r:Int) {
            let side=keyX<x ? -1 : 1
            var arcs=[[String]]()
            for a in [-1,1] {
                for b in [-1,1] {
                    let cx=x+a*94*r/100,cy=y+b*84*r/100
                    let w=max(3,r/16)
                    arcs.append([point(cx-side*w/2,cy-w/2),point(cx,cy-w+1),
                                 point(cx+side*w*2/3,cy-w/2),point(cx+side*w*2/3,cy)])
                }
            }
            shapes(mix(b.tint ?? fire,lit,51),arcs)
        }

        func clockTrim(_ x:Int,_ y:Int,_ r:Int) {
            guard (60...166).contains(r),(0...1920).contains(x),y>r*17/10 else { return }
            let side=keyX<x ? -1 : 1
            let metal=b.tint ?? fire
            let gold=mix(metal,lit,64),deep=mix(dark,metal,28)
            let glint=mix(lit,"FFFFFF",42)
            func p(_ u:Int,_ v:Int) -> String { point(x+side*u*r/100,y+v*r/100) }
            func facet(_ colour:String,_ coords:Int...) {
                path(colour,stride(from:0,to:coords.count,by:2).map{ p(coords[$0],coords[$0+1]) }.joined(separator:" L "))
            }
            let top = -(y+200)*100/r
            facet(deep,-18,top,-18,-155,-6,-155,-6,top)
            facet(gold,10,top,16,top,16,-155,10,-155)
            facet(deep,-53,-142,-48,-152,48,-152,53,-142,51,-136,-51,-136)
            facet(gold,-51,-149,46,-149,51,-145,-44,-146)
            path(deep,p(-110,-78)+" Q "+p(-78,-131)+" "+p(-21,-129)+" L "+p(43,-122) +
                 " Q "+p(-32,-113)+" "+p(-72,-73)+" L "+p(-109,-32))
            path(gold,p(10,-134)+" Q "+p(80,-145)+" "+p(110,-90)+" L "+p(101,-88) +
                 " Q "+p(74,-127)+" "+p(10,-134))
            facet(gold,107,-76,111,-78,111,71,104,57)
            facet(deep,-110,-70,-103,-55,-103,52,-110,76)
            for a in [-1,1] {
                for b in [-1,1] {
                    oval(mix(deep,dark,60),x+a*94*r/100,y+b*84*r/100,max(3,r/16),max(3,r/16))
                }
            }
            path(glint,p(-67,-65)+" Q "+p(8,-137)+" "+p(81,-46)+" Q "+p(8,-128)+" "+p(-67,-65))
            path(metal,p(-87,31)+" Q "+p(-47,123)+" "+p(47,77)+" Q "+p(-47,130)+" "+p(-87,31))
        }

        // A horizon accent can be brick red or even midnight blue.
        // Use the requested light instead. Bring dim local pigments
        // up to a luminous value without changing their hue.
        var emission:String {
            let colour=b.tint ?? lit
            guard let rgb=DirectorCelPaint.rgb(colour),let peak=rgb.max(),peak>0,peak<232 else { return colour }
            let bright=rgb.map { ($0*232+peak/2)/peak }
            return String(DirectorCelPaint.colour(bright).dropFirst())
        }

        // The lens resolves the hot core and a thin horizontal flare.
        // The light is too distant for a housing, cable or local spill.
        func beacon(_ x:Int,_ y:Int,_ r:Int) {
            let hue=emission,hot=mix(hue,"FFFFFF",86),mist=mix(hue,air,22)
            oval(hue,x,y,10*r,10*r)
            lights.append(.init(path:0,to:mist,angle:0,field:.beacon))
            oval(hot,x,y,3*r,3*r)
            lights.append(.init(path:1,to:hue,angle:0,field:.pool))
            let seam=max(1,r/4),left=x-6*r,right=x+5*r
            path(hue,"\(point(left,y)) Q \(point(x,y-seam*2)) \(point(right,y)) Q \(point(x,y+seam*2)) \(point(left,y))")
            lights.append(.init(path:2,to:mist,angle:0,field:.pool))
            oval(hue,x,y,r+2,r+2)
            oval(hot,x,y,r,r)
        }

        // A glazed fixture seen from below or above. The model sets
        // the light centre, colour and apparent half-width. Project the
        // front three facets of two hexagonal rims from this set's eye
        // level, so the stiles, glazing and shade all share their joints.
        func lantern(_ x:Int,_ y:Int,_ r:Int) {
            let amber=emission
            let white=mix(amber,"FFFFFF",85),hot=mix(amber,white,56)
            let steel=mix(dark,air,24),brass=mix(dark,mix(fire,amber,30),55)
            let side=keyX<x ? -1 : 1
            let turn=max(-0.21,min(0.21,Double(v-x)/4900))
            let elevation=max(-0.24,min(0.24,Double(y-h)/1550))
            let theta=[-Double.pi/2,-Double.pi/6+turn,Double.pi/6+turn,Double.pi/2]
            func p(_ u:Int,_ t:Int) -> String { point(x+u*r/100,y+t*r/100) }
            func ring(_ i:Int,_ t:Int,_ width:Int,_ dx:Int=0) -> String {
                let u=sin(theta[i])*Double(width)
                let z=cos(theta[i])*Double(width)*elevation
                return p(Int(u.rounded())+dx,t+Int(z.rounded()))
            }
            func sweep(_ t:Int,_ width:Int,reverse:Bool=false) -> String {
                let corners=reverse ? [3,2,1,0] : [0,1,2,3]
                return corners.map { ring($0,t,width) }.joined(separator:" L ")
            }
            func band(_ colour:String,_ top:Int,_ a:Int,_ base:Int,_ z:Int) {
                path(colour,sweep(top,a)+" L "+sweep(base,z,reverse:true))
            }
            func field(_ to:String,_ kind:Piece.Light.Field) {
                lights.append(.init(path:paths.count-1,to:to,angle:kind == .burnished ? (side<0 ? 135 : 45) : 90,field:kind))
            }

            // Back-scatter fades into the existing sky. Never displace
            // the luminous centre to keep the halo inside the artboard.
            let reach=min(324,r*9/2,x+300,2220-x,y+300,1380-y)
            oval(hot,x,y,reach,reach)
            field(amber,.lantern)
            let stem=max(4,r/9)
            bar(dark,x-stem,-250,stem*2,250+y-r)
            let glint=max(1,stem/3)
            bar(brass,side<0 ? x-stem : x+stem-glint,-250,glint,250+y-r)
            oval(dark,x,y-r*157/100,r/4,r/4)
            oval(brass,x,y-r*157/100,r/7,r/7)
            band(dark,-156,22,-132,28)
            band(brass,-152,23,-146,25)
            band(dark,-96,101,102,77)

            // Centre glass first, then the two facets reflecting the
            // environment. Keep the lamp's own hue in their lower ends.
            for i in [1,0,2] {
                let centre=i==1,litSide=(i==0)==(side<0)
                let pane=centre ? hot : mix(amber,white,litSide ? 32 : 9)
                let base=centre ? white : mix(hot,amber,litSide ? 21 : 48)
                let a=ring(i,-85,95,3),b=ring(i+1,-85,95,-3)
                let c=ring(i+1,88,74,-3),d=ring(i,88,74,3)
                path(pane,"\(a) L \(b) L \(c) L \(d)")
                field(base,.glass)
            }
            // Diffuse light inside the glass, with a narrow reflection
            // on the key-facing arris and a warm return on the other side.
            oval(white,x,y,r*42/100,r*76/100)
            field(white,.pool)
            for i in 1...2 {
                let d=i==1 ? -1 : 1
                let inner=ring(i,-86,95,-d*3),tip=ring(i,88,74,-d*3)
                path(d==side ? brass : steel,"\(inner) L \(tip) L \(ring(i,48,79)) L \(ring(i,-86,95))")
                let a=ring(i,-71,93,d*8),b=ring(i,5,84,d*8)
                path(d==side ? white : hot,"\(a) L \(ring(i,-65,92,d*14)) L \(b)")
                path(hot,"\(ring(i,60,77,d*7)) L \(ring(i,32,81,d*11)) L \(ring(i,66,76,d*10))")
            }
            // The roof projects beyond the glass. Its underside shares
            // the near edge of the rim, including the perspective pitch.
            path(dark,p(-26,-144)+" L "+p(26,-144)+" Q "+p(67,-117)+" "+ring(3,-91,127)+" L "+sweep(-81,119,reverse:true)+" Q "+p(-67,-117)+" "+p(-26,-144))
            path(mix(brass,lit,27),p(-21,-141)+" L "+p(21,-141)+" Q "+p(51,-114)+" "+sweep(-95,115,reverse:true)+" Q "+p(-59,-112)+" "+p(-21,-141))
            field(steel,.burnished)
            path(steel,p(-12,-141)+" L "+p(12,-141)+" L "+ring(2,-94,117)+" L "+ring(1,-94,117))
            path(brass,p(side*12,-141)+" L "+p(side*19,-138)+" L "+ring(side<0 ? 1 : 2,-94,117))
            band(dark,-95,130,-81,122)
            band(amber,-86,121,-82,118)
            band(dark,88,81,106,84)
            band(mix(brass,lit,22),91,80,99,81)
            field(steel,.burnished)
            band(dark,104,79,120,23)
            band(brass,106,67,112,38)
            oval(dark,x,y+r*122/100,r/7,r/6)
            oval(brass,x+side*r/24,y+r*124/100,max(1,r/16),r/14)
        }

        func lamp(_ x:Int,_ y:Int,_ r:Int) {
            let hue=b.tint ?? fire,trim=mix(hue,dark,40)
            let thick=max(2,r/8)
            bar(dark,x-thick,-200,thick*2,y+200)
            bar(trim,x-thick,-200,max(1,r/17),y+200)
            oval(dark,x,y-r,r/2,r/2)
            oval(trim,x,y-r,r/3,r/3)
            poly(dark,x-r,y-r,x+r,y-r,x+3*r/4,y+r,x-3*r/4,y+r)
            poly(hue,x-r+thick,y-r,x+r-thick,y-r,x+2*r/3,y+r-thick,x-2*r/3,y+r-thick)
            fade(lit)
            // A white-hot core inside two amber bevels. Keep the
            // folded roof, sill and hanging finial in silhouette.
            func q(_ a:Int,_ d:Int) -> String { point(x+r*a/100,y+r*d/100) }
            path(mix(lit,"FFFFFF",54),"\(q(-44,-88)) L \(q(44,-88)) L \(q(32,72)) L \(q(-32,72))")
            if lights.count<lightBudget { fade(mix(lit,hue,49)) }
            for d in [-1,1] {
                path(trim,"\(q(d*59,-98)) L \(q(d*35,92)) L \(q(d*28,92)) L \(q(d*43,-98))")
                if lights.count<lightBudget { fade(mix(trim,hue,62)) }
            }
            path(dark,"\(q(-136,-96)) Q \(q(-57,-119)) \(q(-31,-153)) L \(q(31,-153)) Q \(q(57,-119)) \(q(136,-96)) L \(q(113,-88)) L \(q(-113,-88))")
            path(mix(trim,lit,19),"\(q(-126,-96)) L \(q(-29,-141)) L \(q(7,-142)) L \(q(32,-104)) L \(q(117,-97)) L \(q(116,-88)) L \(q(-121,-88))")
            path(dark,"\(q(-86,81)) L \(q(86,81)) L \(q(81,101)) Q \(q(0,134)) \(q(-81,101))")
            path(mix(hue,lit,47),"\(q(-79,82)) L \(q(73,82)) L \(q(22,90)) L \(q(-65,91))")
            oval(dark,x,y+r+thick,r/6,r/4)
            if fittedPendant {
                // Turn a rolled metal edge in the same light as the
                // supporting bar. Two facets return the glass reflection.
                let pewter=mix(dark,lit,46),silver=mix(trim,lit,57)
                path(pewter,"\(q(-29,-149)) Q \(q(-61,-113)) \(q(-129,-96)) L \(q(-97,-97)) Q \(q(-54,-113)) \(q(-17,-149))")
                fade(dark)
                path(silver,"\(q(27,-148)) Q \(q(63,-112)) \(q(129,-96)) L \(q(90,-99)) Q \(q(37,-115)) \(q(13,-148))")
                fade(trim)
                let finial=mix(dark,hue,24)
                path(finial,"\(q(-39,-161)) Q \(q(0,-174)) \(q(39,-161)) L \(q(34,-144)) L \(q(-34,-144))")
                fade(pewter)
                path(mix(lit,"FFFFFF",80),"\(q(-67,-82)) L \(q(-51,-82)) L \(q(-47,-59)) L \(q(-55,-21))")
                fade(mix("FFFFFF",hue,39))
            }
        }

        func shimmer(_ x:Int,_ y:Int,_ width:Int) {
            let c=b.tint ?? fire
            let hot=mix(c,"FFFFFF",72)
            let length=max(72,min(370,1110-y))
            // The underpainting stays registered to the source. The narrow
            // highlights break into asymmetric facets toward the viewer.
            oval(c,x,y+length/2,max(18,width*2/3),length/2)
            lights.append(.init(path:0,to:c,angle:0,field:.pool))
            for n in 0..<19 {
                let band=n/3
                let centre=y+8+length*band*(band+8)/100
                let z=centre+(n%3)*(3+band)+pick(-1...1)
                let w=max(5,width*pick(27...89)*(35+3*n)/10000)
                let u=x+pick(-width...width)*(19+n)/160
                let t=pick(1...3)+n/8
                let hue=n%3==1 ? hot : mix(c,air,pick(3...38))
                let l=u-w, r=u+w, a=u+pick(-w...w)/2
                poly(hue,l,z,l+w/3,z-1,a,z-t,r-w/4,z-t/3,r,z-1,
                     u+w/5,z+1,u+w/3,z+t,a,z+1,l+w/5,z+2)
                if n%3==0 { fade(mix(c,dark,25)) }
            }
        }

        func rain() {
            let c=b.tint ?? lit
            // A plane stores 24 shutter streaks and eight contact arcs.
            // Their lengths, rake and positions seed the editable animation.
            for i in 0..<24 {
                let x=i*80+pick(0...79),y=pick(0...882)
                let l=pick(38...84)+(i%3)*26
                let drift=(b.rise ?? -28)*l/100
                let hue=mix(c,"FFFFFF",pick(10...52))
                poly(hue,x,y,x+drift,y+l,x+drift+(i%3==2 ? 3 : 2),y+l)
            }
            let ground=b.y ?? 832
            for i in 0..<8 {
                let x=i*240+pick(36...202),y=pick(ground...max(ground,1066))
                let a=pick(18...38),d=pick(3...6)
                path(mix(c,"FFFFFF",40),"\(point(x-a,y)) Q \(point(x-3,y-d)) \(point(x+a,y)) Q \(point(x,y+d+2)) \(point(x-a,y)) Q \(point(x,y+d-2)) \(point(x+a-3,y)) Q \(point(x,y-d+2)) \(point(x-a,y))")
            }
        }
    }
}

extension DirectorSetDrawing {
    /// Bake on the same timeline as the actors. Only exposed ranges get keys.
    /// A cut to a different set neither resets the clock nor costs hidden frames.
    static func animate(_ scene:DirectorScenery,in layers:inout [Layer],exposures:[Range<Int>],clock:FrameClock,
                        wind:DirectorStage.Wind?=nil) throws {
        // A camera cut within one location must not interrupt the water.
        var spans=[Range<Int>]()
        for span in exposures where !span.isEmpty {
            if let previous=spans.last,previous.upperBound==span.lowerBound {
                spans[spans.count-1]=previous.lowerBound..<span.upperBound
            } else { spans.append(span) }
        }
        guard let first=spans.first,first.lowerBound>=0,clock.rate>0 else { return }
        let frames=spans.reduce(0) { $0+$1.count }
        // Retain enough samples for a slow reflected wave before giving
        // the rain and lamp streaks the rest of the same scene budget.
        let windows=scene.pieces.filter { $0.motion == .rainGlass && $0.foreground != true }
        let slowest=max(1,min(60,Int(clock.rate/2)))
        let minimum=sampledKeyCount(spans,step:slowest)
        var reserved=0
        for window in windows {
            guard let layer=layers.first(where:{ $0.name==window.name && $0.tags.contains("film-original-set") }),
                  let art=layer.art,layer.pointAnimation==nil,isWindowReflection(art) else { continue }
            let count=PointEditing.points(in:art).count
            guard (1...4096).contains(count),minimum<=(56_000-reserved)/count else { continue }
            reserved+=minimum*count
        }
        try scene.checkSetCues(shots:exposures.count)
        let vehicles=try moveTransit(scene,layers:&layers,shots:exposures,clock:clock)
        let dial=try DialMotion(scene,layers:layers,shots:exposures,clock:clock)
        var budget=360_000-reserved-vehicles-(dial?.cost ?? 0)
        guard budget>=0 else { throw DirectionFailure("主钟动作超出场景节点预算，请减少连续拨针次数。") }
        let pieces=scene.pieces.filter { $0.motion != .rainGlass }+windows
        for piece in pieces {
            guard let motion=piece.motion,piece.foreground != true,
                  let slot=layers.firstIndex(where:{ $0.name==piece.name && $0.tags.contains("film-original-set") }),
                  var art=layers[slot].art,art.shapes.count>=motion.count else { continue }
            try Task.checkCancellation()
            if motion == .pineLeft || motion == .pineRight || motion == .cityWater { continue }
            if motion == .cloudsLeft || motion == .cloudsRight {
                try moveClouds(art,motion:motion,spans:spans,clock:clock,budget:&budget,layer:&layers[slot])
                continue
            }
            if motion == .rainGlass {
                guard layers[slot].pointAnimation==nil,isWindowReflection(art) else { continue }
                let points=PointEditing.points(in:art)
                guard (1...4096).contains(points.count) else { continue }
                let share=minimum<=(reserved/points.count) ? minimum*points.count : 0
                budget+=share
                reserved-=share
                try rippleWindows(art,points:points,spans:spans,clock:clock,budget:&budget,layer:&layers[slot])
                continue
            }
            let raining=motion == .rain
            let types=art.pointTopology
            if raining {
                guard types.prefix(24).allSatisfy({ $0=="MLLZ" }),
                      types[24..<32].allSatisfy({ $0=="MQQQQZ" }) else { continue }
                // Separate closed subpaths have no hairline bridges at high zoom.
                // A long take uses fewer simultaneous drops to preserve cadence.
                let streams=max(1,min(5,3000/frames))
                for i in 0..<24 {
                    let stroke=art.shapes[i].commands
                    for _ in 1..<streams { art.shapes[i].commands += stroke }
                }
            } else {
                guard types[0]=="MCCCCZ",types[1..<20].allSatisfy({ $0=="MLLLLLLLLZ" }) else { continue }
            }
            let points=PointEditing.points(in:art)
            guard (1...4096).contains(points.count) else { continue }
            let rest=points.map(\.position)
            let boxes=art.shapes.prefix(motion.count).map { VectorArt.computeBounds([$0]) }
            let maxKeys=min(budget,raining ? 288_000 : 72_000)/rest.count
            guard maxKeys>=2*spans.count else { continue }
            let spacing=max(raining ? 1 : 3,1+(frames-1)/(maxKeys-spans.count))
            var track=VectorPointAnimation(art:art)
            var bounds=art.bounds
            for span in spans {
                for frame in stride(from:span.lowerBound,to:span.upperBound,by:spacing) {
                    let t=clock.seconds(frame)
                    var pose=rest
                    if raining {
                        rainPose(&pose,boxes:boxes,time:t,streams:art.shapes[0].commands.count/4)
                    } else {
                        // Leave the diffuse pool fixed. Vary the lengths and
                        // local slopes of individual highlights across the water.
                        for i in 1..<20 {
                            let centre=boxes[i].center
                            let wave=t*(2.2+Double(i%5)*0.3)+centre.y*0.062
                            let scale=0.79+0.24*cos(wave+Double(i)*2.4)
                            let drift=sin(wave)*min(12,boxes[i].width*0.12)
                            let base=13+(i-1)*9
                            for j in base..<(base+9) {
                                let d=rest[j]-centre
                                pose[j]=centre+Vec2(d.x*scale+drift,d.y*scale+1.8*sin(wave+d.x*0.05))
                            }
                        }
                    }
                    bounds=bounds.union(Rect.bounding(points:pose))
                    // No interpolation across the jump from ground to sky.
                    track.keys.append(.init(time:t,positions:pose,easing:.linear,
                                            hold:raining || frame+spacing>=span.upperBound))
                }
            }
            try track.validate(for:art)
            budget -= track.keys.count*rest.count
            layers[slot].art=art
            layers[slot].bounds=bounds
            layers[slot].pointAnimation=track
            layers[slot].tags.append("film-weather:"+motion.rawValue)
        }
        // Reserve the existing rain, cloud and reflection tracks first.
        // Divide what remains among the exposed pines in painter order.
        let blowing=wind?.moving(in:spans)==true
        let trees=scene.pieces.filter { piece in
            guard piece.foreground != true else { return false }
            if wind==nil { return piece.motion == .pineLeft || piece.motion == .pineRight }
            // Wind can arrive under a clear sky. Confirm the entire
            // native outline in swayPine before moving a single point.
            return blowing && piece.depth != .far && piece.paths.count==Piece.Motion.pineRight.count
        }
        for (i,piece) in trees.enumerated() {
            guard let slot=layers.firstIndex(where:{ $0.name==piece.name && $0.tags.contains("film-original-set") }),
                  layers[slot].pointAnimation==nil,let art=layers[slot].art else { continue }
            let share=budget/(trees.count-i)
            let cost=try swayPine(art,motion:piece.motion ?? .pineRight,spans:spans,clock:clock,
                                  budget:share,layer:&layers[slot],wind:wind)
            budget-=cost
        }
        if blowing,let wind,let slot=layers.firstIndex(where:{ $0.tags.contains("film-design-landmark") }),
           let art=layers[slot].art,layers[slot].pointAnimation==nil {
            budget-=try rippleLake(art,spans:spans,clock:clock,budget:budget,layer:&layers[slot],wind:wind)
        }
        // A small current persists in still air. An explicit wind adds
        // to the travel of these same ripples, including across a cut.
        for piece in pieces where piece.motion == .cityWater && piece.foreground != true {
            guard let slot=layers.firstIndex(where:{ $0.name==piece.name && $0.tags.contains("film-original-set") }),
                  layers[slot].pointAnimation==nil,let art=layers[slot].art else { continue }
            budget-=try rippleLake(art,spans:spans,clock:clock,budget:budget,layer:&layers[slot],wind:wind,city:true)
        }
        try moveGlass(scene,layers:&layers,budget:budget)
        if let dial { try dial.apply(to:&layers[dial.slot]) }
        try lightLamp(scene,layers:&layers,shots:exposures,clock:clock)
        try lightWindows(scene,layers:&layers,shots:exposures,clock:clock)
        // The clock mirror can already have spent up to 30,000 points.
        // Let near water and transit finish before spending the remainder.
        try windowReflections(scene,layers:&layers,spans:spans,clock:clock,wind:wind,
                              budget:max(0,budget-30_000))
    }

    // A single world-space track survives cuts and retiming. A train
    // brakes into its stop and accelerates out of it. A pass traverses
    // both overscan margins without slowing down for a camera cut.
    private static func moveTransit(_ scene:DirectorScenery,layers:inout [Layer],
                                    shots:[Range<Int>],clock:FrameClock) throws -> Int {
        var spent=0
        for item in scene.pieces {
            guard let lane=item.transit,lane.kind != .tracks else { continue }
            guard let i=layers.firstIndex(where:{ $0.name==item.name && $0.tags.contains("film-original-set") }),
                  let art=layers[i].art,!art.bounds.isEmpty else {
                throw DirectionFailure("未找到车船的独立原画层。")
            }
            if let travel=lane.travel {
                let start=shots[travel.first-1].lowerBound
                let end=shots[(travel.last ?? travel.first)-1].upperBound-1
                guard end>start else { throw DirectionFailure("车船运动至少需要两帧。") }
                let right=travel.direction == .right
                let leftEdge = -300-art.bounds.maxX,rightEdge=2220-art.bounds.minX
                let from=travel.action == .depart ? 0 : (right ? leftEdge : rightEdge)
                let to=travel.action == .arrive ? 0 : (right ? rightEdge : leftEdge)
                let ease:Easing
                switch travel.action {
                case .arrive: ease = .easeOut
                case .depart: ease = .easeIn
                case .pass: ease = .linear
                }
                layers[i].anim.x.setKey(time:0,value:from,easing:.segmentStep)
                layers[i].anim.x.setKey(time:clock.seconds(start),value:from,easing:ease)
                layers[i].anim.x.setKey(time:clock.seconds(end),value:to,easing:.segmentStep)
                layers[i].tags.append("film-journey:"+travel.action.rawValue)
                if lane.kind == .train {
                    spent+=try slidingGlass(&layers[i],panes:item.lights?.last(where:{ $0.field == .glass })?.path,
                        start:start,end:end,clock:clock,budget:54_000-spent)
                }
            }
            if lane.kind == .ferry {
                // Small heave, even at anchor. Its phase is global so
                // cutting away and returning cannot restart the wave.
                let amplitude=min(2.5,art.bounds.width*0.0026)
                for cut in shots where !cut.isEmpty {
                    let step=max(1,Int(clock.rate/4))
                    var frames=Array(stride(from:cut.lowerBound,to:cut.upperBound,by:step))
                    if frames.last != cut.upperBound-1 { frames.append(cut.upperBound-1) }
                    for f in frames {
                        let t=clock.seconds(f)
                        let lift=amplitude*(0.71*sin(2.34*t)+0.29*sin(4.31*t))
                        layers[i].anim.y.setKey(time:t,value:lift,easing:.linear)
                    }
                }
                if let journey=lane.travel,let limit=shots.last?.upperBound,
                   let (surface,cost)=try wake(layers[i],level:lane.contact,sign:journey.direction == .right ? 1 : -1,
                        start:shots[journey.first-1].lowerBound,end:shots[(journey.last ?? journey.first)-1].upperBound-1,
                        limit:limit-1,clock:clock,budget:54_000-spent) {
                    // Place the wake between the water and the vessel.
                    // Later railings and the paved pier occlude both.
                    for j in layers.indices where layers[j].order>=surface.order { layers[j].order+=1 }
                    layers.insert(surface,at:i)
                    spent+=cost
                }
            }
        }
        return spent
    }

    // Sample where the stern passed, rather than scaling a triangle
    // behind the ferry. Old crests keep opening after the engine stops.
    // One point track and a fixed contour count cover the whole crossing.
    private static func wake(_ vessel:Layer,level:Int,sign:Double,start:Int,end:Int,
                             limit:Int,clock:FrameClock,budget:Int) throws -> (Layer,Int)? {
        guard let art=vessel.art,let tint=art.shapes.last?.fillHex else { return nil }
        // A light streak alone vanishes against a reflected sunset.
        // Keep a cool trough below a narrow sunlit crest on each front,
        // using a single contour so the key budget stays independent of
        // the number of colour stops.
        let crest=HexColor.mix(tint,"#FFFEF0",0.72)
        let trough=HexColor.mix(art.shapes.first?.fillHex ?? tint,"#132740",0.45)
        let wash=Gradient(stops:[.init(offset:0,hex:crest),.init(offset:0.48,hex:crest),
                                 .init(offset:0.57,hex:trough),.init(offset:1,hex:trough)],
                          start:Vec2(0.5,0),end:Vec2(0.5,1))
        let facing=sign>0
        let stern=(facing ? art.bounds.minX : art.bounds.maxX)+sign*art.bounds.width*0.061
        let width=art.bounds.width,travel=vessel.anim.x
        let lifetime=1.75
        let last=min(limit,end+Int(ceil(lifetime*clock.rate)))
        let total=20
        guard let step=(1...6).first(where:{ 1+(last-start+$0-1)/$0<=budget/(total*8) }) else { return nil }
        // Each bar has its own age, wave height and distance from the
        // centre line. Let the nearer bank run a little wider in perspective.
        func sheet(_ time:Double) -> VectorArt {
            var shapes=[VectorShape]()
            for i in 0..<total {
                let bank=i%2==0 ? 1.0 : -1.0
                let f=(Double(i/2)+0.40+0.16*bank)/10
                let age=lifetime*f
                let t=time-age
                let x=travel.value(at:max(0,t))
                let behind=travel.value(at:max(0,t-0.075))
                let speed=abs(x-behind)
                let phase=time*3.8-Double(i)*2.9
                let gain=min(1,speed/13)*(1-0.76*f)
                let foam=min(0.95,speed/70)
                let cross=bank>0 ? 33.0 : -24.0
                let origin=Vec2(stern+x,Double(level)+cross*f+1.7*sin(phase))
                let length=(0.072*width+98*foam)*(0.71+0.27*cos(phase))
                let height=(7+5*foam)*(1.0+0.22*sin(phase))
                func pt(_ u:Double,_ a:Double) -> Vec2 {
                    origin+Vec2(-sign*u*length,a*height+bank*u*5)*gain
                }
                let line:[PathCommand]=[
                    .move(pt(-0.53,0)),.quad(control:pt(-0.17,-0.23),to:pt(0.02,-0.56)),
                    .line(pt(0.12,-0.18)),.quad(control:pt(0.29,0.09),to:pt(0.53,0)),
                    .quad(control:pt(0.09,0.37),to:pt(-0.53,0)),.close
                ]
                var front=VectorShape(fillHex:crest,commands:line,opacity:0.92-0.48*f)
                front.gradient=wash
                shapes.append(front)
            }
            return VectorArt(shapes:shapes)
        }
        // Before departure all contours collapse. Pick a non-degenerate
        // base for the editable layer, then key the exact first and last pose.
        let middle=clock.seconds((start+end)/2)
        let base=sheet(middle)
        var layer=DirectorStage.vector("航迹 · "+vessel.name,base.shapes,vessel.order)
        layer.tags+=["film-transit-wake","film-design-depth:mid"]
        var track=VectorPointAnimation(art:base)
        var bounds=base.bounds
        var f=start
        while true {
            try Task.checkCancellation()
            let t=clock.seconds(f),drawing=sheet(clock.seconds(f))
            let positions=PointEditing.points(in:drawing).map(\.position)
            bounds=bounds.union(Rect.bounding(points:positions))
            track.keys.append(.init(time:t,positions:positions,easing:.linear))
            if f==last { break }
            f=min(last,f+step)
        }
        try track.validate(for:base)
        layer.bounds=bounds
        layer.pointAnimation=track
        return (layer,track.keys.count*total*8)
    }

    // Window bars are fixed to the coach. Only the diagonal reflections
    // slide over the glazing, driven by distance travelled, never cut age.
    private static func slidingGlass(_ layer:inout Layer,panes:Int?,start:Int,end:Int,
                                     clock:FrameClock,budget:Int) throws -> Int {
        guard let art=layer.art,let panes,panes>=0,art.shapes.indices.contains(panes+1),
              layer.pointAnimation==nil else { return 0 }
        let points=PointEditing.points(in:art)
        let windows=points.filter { $0.ref.shape==panes }.map(\.position)
        let shimmer=points.indices.filter { points[$0].ref.shape==panes+1 }
        // Six rectangles with a repeated first vertex and five retraced
        // joins. Keep the joins exactly retraced on every interpolation.
        guard windows.count==35,shimmer.count==35,points.count<=4096,
              let step=(1...6).first(where:{ 1+(end-start+$0-1)/$0<=budget/points.count }) else { return 0 }
        let rest=points.map(\.position)
        var track=VectorPointAnimation(art:art)
        var f=start
        while true {
            try Task.checkCancellation()
            let time=clock.seconds(f)
            let shift=layer.anim.x.value(at:time)
            var sample=rest
            for j in 0..<6 {
                let a=windows[5*j].x,b=windows[5*j+1].x
                let beam=sin((shift+(a+b)*0.5)/178)
                for k in 0..<5 {
                    let slot=shimmer[5*j+k]
                    let back=k==0 || k==3 || k==4
                    let top=k==2 || k==3
                    let u=0.5+0.19*beam+(top ? 0.14 : -0.14)+(back ? -0.12 : 0.12)
                    sample[slot].x=a+(b-a)*u
                }
            }
            for j in 0..<5 { sample[shimmer[30+j]]=sample[shimmer[(4-j)*5]] }
            track.keys.append(.init(time:time,positions:sample,easing:.linear))
            if f==end { break }
            f=min(end,f+step)
        }
        try track.validate(for:art)
        layer.pointAnimation=track
        layer.tags.append("film-transit-glass")
        layer.tags.append("film-transit-panes:\(panes)")
        return track.keys.count*points.count
    }

    // The dial and its reflected sky share one point track. Reserve the
    // story action before allocating weather, then sample both clocks at
    // the union of their keys. No new contours or per-frame layer copies.
    private struct DialMotion {
        let slot:Int
        let centre:Vec2
        let hour,minute:[Int]
        let turns:Track
        let cost:Int

        init?(_ scene:DirectorScenery,layers:[Layer],shots:[Range<Int>],clock:FrameClock) throws {
            guard let clockPiece=scene.pieces.first(where:{ $0.name==scene.landmark }),
                  let events=clockPiece.ticks,!events.isEmpty else { return nil }
            let invalid=DirectionFailure("主钟缺少可动指针或有效的拨针镜头。")
            guard let face=clockPiece.lights?.first(where:{ $0.field == .dial })?.path,
                  let i=layers.firstIndex(where:{ $0.name==clockPiece.name && $0.tags.contains("film-design-landmark") }),
                  layers[i].pointAnimation==nil,let art=layers[i].art,art.shapes.indices.contains(face) else { throw invalid }
            let topology=art.pointTopology
            let hands=topology.indices.filter { topology[$0]=="MLLQLLQLZ" }
            let points=PointEditing.points(in:art)
            guard hands.count==2,hands[0]>=face+13,hands[1]==hands[0]+1,
                  (1...4096).contains(points.count) else { throw invalid }
            centre=Rect.bounding(points:LiveCloth.polygon(art.shapes[face])).center
            hour=points.indices.filter { points[$0].ref.shape==hands[0] }
            minute=points.indices.filter { points[$0].ref.shape==hands[1] }
            slot=i

            // Keep the signed, unwrapped minute count. The hands can
            // traverse twelve o'clock or reverse without a 359° rewind.
            var motion=Track(),advance=0.0
            for event in events {
                try Task.checkCancellation()
                guard event.shot>0,event.shot<=shots.count else { throw invalid }
                let shot=shots[event.shot-1],steps=abs(event.minutes)
                guard shot.count>=2 else { throw invalid }
                let last=shot.upperBound-1
                let settle=min(shot.count/4,max(1,Int((clock.rate*0.14).rounded())))
                let hit=min(last-settle,shot.lowerBound+max(1,(shot.count-1)*(event.peak ?? 45)/100))
                let duration=min(hit-shot.lowerBound,max(1,Int((clock.rate*(0.09+0.035*sqrt(Double(steps)))).rounded())))
                let start=hit-duration
                // A small mechanical recoil, independent of the total
                // distance. Subdivide large turns so a chord never
                // visibly shortens a hand, even halfway through a frame.
                let division=max(1,Int(ceil(1.5*Double(steps)/Double(duration))))
                let recoil=settle>0 ? (event.minutes>0 ? 0.065 : -0.065) : 0
                let delta=Double(event.minutes)
                let count=duration*division
                for k in 0...count {
                    let u=Double(k)/Double(count),frame=start+k/division
                    let time=clock.seconds(frame)+Double(k%division)/(Double(division)*clock.rate)
                    motion.setKey(time:time,value:advance+(delta+recoil)*u*u*(3-2*u),easing:.linear)
                }
                advance+=delta
                if settle>=3 {
                    motion.setKey(time:clock.seconds(hit+settle/2),value:advance-0.22*recoil,easing:.linear)
                }
                if settle>0 { motion.setKey(time:clock.seconds(hit+settle),value:advance,easing:.linear) }
            }
            turns=motion
            cost=points.count*motion.keys.count
        }

        func apply(to layer:inout Layer) throws {
            guard let art=layer.art else { throw VectorPointError.layer }
            let glass=layer.pointAnimation
            let rest=PointEditing.points(in:art).map(\.position)
            var track=VectorPointAnimation(art:art)
            let times=Set(turns.keys.map(\.time)).union(glass?.keys.map(\.time) ?? [])
            for t in times.sorted() {
                try Task.checkCancellation()
                var row=glass?.positions(at:t) ?? rest
                let change=turns.value(at:t)*Angle.deg2rad
                for i in hour { row[i]=centre+(rest[i]-centre).rotated(by:0.5*change) }
                for i in minute { row[i]=centre+(rest[i]-centre).rotated(by:6*change) }
                let hold=glass?.key(at:t)?.hold ?? false
                track.keys.append(.init(time:t,positions:row,easing:.linear,hold:hold))
            }
            try track.validate(for:art)
            layer.pointAnimation=track
            layer.tags.append("film-dial-motion")
        }
    }

    /// Original native lamp, in painter order. The first three
    /// shapes are the optical glow, stem and stem glint.
    static func lanternEnvelope(_ shapes:[VectorShape]) -> Rect? {
        guard shapes.count==30,shapes[0].gradient?.isRadial==true else { return nil }
        let housing=shapes.dropFirst(3).filter { $0.gradient?.isRadial != true }
        return Rect.bounding(points:housing.flatMap { LiveCloth.polygon($0) })
    }

    // With the filament off, the viewer sees the reflected sky and a
    // much dimmer strip of ground across three differently tilted panes.
    // Leave the brass bevels readable without retaining emissive ink.
    private static func unlitLamp(_ art:VectorArt,lamp:Piece,scene:DirectorScenery,
                                  layers:[Layer],shadow:String) -> [VectorShape] {
        let lights=lamp.lights ?? []
        let glass=lights.filter { $0.field == .glass }.map(\.path)
        let native=glass.count==3 && lanternEnvelope(art.shapes) != nil
        let sky=layers.lazy.filter { $0.tags.contains("film-design-depth:far") }
            .compactMap { $0.art?.shapes.first }.first { shape in
                let box=VectorArt.computeBounds([shape])
                return box.width>=1840 && box.minY<24 && box.maxY>300
            }
        let air=scene.nightAir ?? sky?.gradient?.toHex ?? sky?.fillHex ?? scene.background
        let bounce=HexColor.mix(air,"#FFFFFF",scene.nightAir==nil ? 0.25 : 0.12)
        let side=lights.first(where:{ $0.field == .burnished })?.angle ?? 90
        return art.shapes.enumerated().compactMap { i,shape -> VectorShape? in
            guard shape.gradient?.isRadial != true else { return nil }
            var plate=shape
            plate.fillHex=HexColor.mix(shape.fillHex,shadow,native ? 0.72 : 0.84)
            plate.gradient=nil
            guard native else { return plate }
            if let facet=glass.firstIndex(of:i) {
                let facing=facet==(side>90 ? 1 : 2)
                let glassTone=HexColor.mix(shadow,bounce,facet==0 ? 0.60 : facing ? 0.76 : 0.37)
                let sill=HexColor.mix(shadow,air,0.27)
                let rim=HexColor.mix(glassTone,bounce,0.39)
                let horizon=facet==0 ? 0.56 : facing ? 0.51 : 0.61
                let dx=facet==0 ? 0.04 : facet==1 ? -0.17 : 0.17
                plate.fillHex=glassTone
                plate.gradient=Gradient(stops:[
                    .init(offset:0,hex:HexColor.mix(shadow,glassTone,0.28)),
                    .init(offset:0.28,hex:glassTone),
                    .init(offset:horizon-0.045,hex:rim),
                    .init(offset:horizon,hex:glassTone),
                    .init(offset:horizon+0.012,hex:sill),
                    .init(offset:0.91,hex:HexColor.mix(sill,glassTone,0.32)),
                    .init(offset:1,hex:sill)
                ],start:Vec2(0.5-dx,0),end:Vec2(0.5+dx,1))
            } else if lights.contains(where:{ $0.path==i && $0.field == .burnished }),
                      var gradient=shape.gradient,let stops=gradient.stops {
                gradient.stops=stops.map {
                    let tint=HexColor.mix($0.hex,air,0.22)
                    return GradientStop(offset:$0.offset,hex:HexColor.mix(shadow,tint,0.51))
                }
                plate.gradient=gradient
            }
            return plate
        }
    }

    /// One bay contains four trapezoids. Paint inside each island
    /// of glass in its own projected coordinates so no band of light
    /// can cover a mullion, including in steep off-axis views.
    private static func litBay(_ material:VectorShape,bay:Int,frame:String,workshop:Bool) -> [VectorShape] {
        let path=LiveCloth.polygon(material)
        guard path.count>=20 else { return [material] }
        let source=material.gradient?.stops?.first?.hex ?? material.fillHex
        let lower=material.gradient?.stops?.last?.hex ?? material.fillHex
        let shade=HexColor.mix(frame,lower,0.18)
        let white=HexColor.mix(source,"#FFF7CF",0.78)
        let haze=HexColor.mix(lower,shade,0.41)
        var lamp=material
        lamp.gradient = .ramp([(0,haze),(0.16,source),(0.36,white),
                               (0.63,HexColor.mix(white,lower,0.36)),(1,lower)])
        var rows=[lamp]
        for n in 0..<4 {
            let p=Array(path[(n*5)..<(n*5+4)])
            guard path[n*5]==path[n*5+4],p[1].x>p[0].x,p[3].y>p[0].y else { return [material] }
            func point(_ u:Double,_ v:Double) -> Vec2 {
                p[0].lerp(p[1],u).lerp(p[3].lerp(p[2],u),v)
            }
            func patch(_ colour:String,_ alpha:Double,_ outline:[(Double,Double)]) {
                let corners=outline.map { point($0.0,$0.1) }
                rows.append(.init(fillHex:colour,commands:Shapes.polygon(corners),opacity:alpha))
            }
            let window=n%2
            let away=bay<2
            let edge=away ? 0.0 : 1.0
            let recess=away ? 0.087 : 0.913
            let sill=0.71+0.055*Double((3*bay+window)%4)
            if n<2 {
                // The lintel shades part of the ceiling. A narrow
                // fluorescent tube catches in the two upper lights.
                patch(shade,0.41,[(0,0),(1,0),(1,0.23),(0,0.30)])
                patch(white,0.82,[(0.15,0.60),(0.87,0.52),(0.87,0.71),(0.15,0.82)])
            } else {
                // Only the workshops have a low bench and a few
                // staggered silhouettes just visible past the glass.
                if workshop {
                    let u=0.12+0.10*Double((window+bay)%3)
                    let v=sill-0.09-0.055*Double((bay+2*window)%3)
                    patch(shade,0.53,[(0,sill),(u,sill),(u,v),(u+0.24,v),(u+0.24,sill),
                                      (0.73,sill),(0.73,sill-0.08),(1,sill-0.08),(1,1),(0,1)])
                    patch(white,0.57,[(u,v),(u+0.24,v),(u+0.24,v+0.028),(u,v+0.028)])
                    if window==(bay+1)%2 {
                        let x=0.46+Double(bay%3)*0.06
                        patch(shade,0.48,[(x-0.018,0),(x+0.018,0),(x+0.018,0.15),(x+0.16,0.27),
                                          (x-0.16,0.27),(x-0.018,0.15)])
                        patch(white,0.94,[(x-0.14,0.27),(x+0.14,0.27),(x+0.09,0.33),(x-0.09,0.33)])
                    }
                }
                patch(white,0.19,[(0,0.60),(1,0.05),(1,0.20),(0,0.68)])
            }
            patch(shade,0.35,[(edge,0),(recess,0),(recess,0.91),(edge,1)])
        }
        return rows
    }

    // The wall and its water are two independently editable pieces.
    // Construct the joining course from the actual bottom edge of the
    // wall only after colour grading, so morning and evening can differ.
    private struct Quay {
        let left,right,edge,limit:Double
        let water,shade,stone,glaze:String
        let l,r:Vec2
        var length:Double { right-left }

        init?(_ wall:VectorArt,surface:VectorShape,shore:Piece.Building.Shore) {
            guard wall.shapes.count>=5,wall.pointTopology[1]=="MLLLZ",
                  (330...842).contains(shore.horizon),(shore.horizon+38...1080).contains(shore.edge)
            else { return nil }
            let ends=LiveCloth.polygon(wall.shapes[1]),rim=LiveCloth.polygon(surface)
            let top=Double(shore.horizon)
            guard ends.count>=4,let waterline=rim.map(\.y).min(),abs(top-waterline)<1,
                  ends[2].x-ends[3].x>=340,
                  abs(ends[2].y-top)<28,abs(ends[3].y-top)<28 else { return nil }
            l=ends[3]
            r=ends[2]
            let shoulder=(r.x-l.x)*0.023
            left=max(-260,l.x-shoulder)
            right=min(2180,r.x+shoulder)
            let depth=Double(shore.edge)-top
            edge=top+min(depth*0.24,min(21,max(10,(r.x-l.x)*0.017)))
            limit=min(Double(shore.edge)-5,top+(r.x-l.x)*0.157)
            guard edge+20<=limit else { return nil }
            water=surface.fillHex
            shade=HexColor.mix(wall.shapes[4].fillHex,"#131C33",0.32)
            stone=HexColor.mix(wall.shapes[3].fillHex,shade,0.32)
            glaze=HexColor.mix(water,"#FFF4D2",0.45)
        }

        func footing() -> [VectorShape] {
            var result=[VectorShape]()
            let cap=edge-min(6,length*0.005)
            let a=min(cap-5,min(l.y,edge-12)-4),b=min(cap-5,min(r.y,edge-12)-4)
            let under=HexColor.mix(shade,water,0.22)
            let shelf=[Vec2(left,a),Vec2(right,b),Vec2(right,edge),Vec2(left,edge)]
            result.append(.init(fillHex:stone,commands:Shapes.polygon(shelf),
                                gradient:Gradient(fromHex:stone,toHex:under)))
            // A wet toe, a chipped cap and the inclined joints between
            // unequal lengths of masonry. Avoid a floating straight rule.
            var joints=[PathCommand](),rim=[PathCommand](),patch=[PathCommand]()
            let breaks=[0.0,0.094,0.180,0.286,0.39,0.453,0.56,0.637,0.773,0.836,0.921,1]
            for i in 0..<(breaks.count-1) {
                let t=breaks[i],u=breaks[i+1]
                let x=left+length*t,z=left+length*u
                let y=a+(b-a)*t,w=a+(b-a)*u
                joints+=Shapes.polygon([Vec2(x,y),Vec2(x+3,y),Vec2(x+6,cap),Vec2(x+4,cap)])
                rim+=Shapes.polygon([Vec2(x+2,y),Vec2(z-3,w),Vec2(z-5,w+2),Vec2(x+7,y+3)])
                if i%3 != 0 {
                    patch+=Shapes.polygon([Vec2(x+7,cap),Vec2(x+8,y+6),Vec2(z-8,cap-1)])
                }
            }
            result += [
                .init(fillHex:shade,commands:joints,opacity:0.72),
                .init(fillHex:glaze,commands:rim,opacity:0.65),
                .init(fillHex:shade,commands:patch,opacity:0.34),
                .init(fillHex:shade,commands:Shapes.polygon([Vec2(left,cap),Vec2(right,cap),
                    Vec2(right+8,edge),Vec2(left-7,edge)]))
            ]
            // The dark contact is strongest at the waterline and
            // breaks apart in the direction of the current.
            let colour=HexColor.mix(shade,water,0.18)
            // A reflected wall breaks across horizontal wavelets.
            // Work in fractions of the visible strip even at low tide.
            func facet(_ x:Double,_ y:Double) -> Vec2 {
                Vec2(left+length*x,edge+(limit-edge)*y)
            }
            let strip=[Vec2(left-14,edge),Vec2(right+13,edge),
                       facet(1.007,0.12),facet(0.954,0.17),facet(1.016,0.19),
                       facet(0.965,0.35),facet(0.988,0.37),facet(0.964,0.48),
                       facet(0.87,0.56),facet(0.95,0.59),facet(0.924,0.64),
                       facet(0.78,0.72),facet(0.86,0.73),facet(0.76,0.80),
                       facet(0.69,0.77),facet(0.52,0.92),facet(0.55,0.84),
                       facet(0.44,0.85),facet(0.37,0.72),facet(0.24,0.76),
                       facet(0.19,0.69),facet(0.32,0.65),facet(0.08,0.62),
                       facet(0.16,0.53),facet(0.038,0.48),facet(0.017,0.38),
                       facet(0.081,0.32),facet(-0.011,0.29),facet(0.024,0.19),
                       facet(0.14,0.15),facet(0.013,0.12)]
            result.append(.init(fillHex:colour,commands:Shapes.polygon(strip),opacity:0.58,
                                gradient:Gradient(fromHex:colour,toHex:water)))
            var dark=[PathCommand](),foam=[PathCommand]()
            for i in 0..<16 {
                let p=Double(i),x=left+length*(0.03+0.92*Double(i*7%16)/16)
                let f=Double((i*5+3)%17)/18
                let y=edge+2+f*(limit-edge-5)
                let w=length*(0.018+0.041*f)
                let crest=[Vec2(x-w,y),Vec2(x+w,y-0.6),Vec2(x+w*0.42,y+1.7),Vec2(x-w*0.6,y+1)]
                if cos(p)<0 { foam+=Shapes.polygon(crest) } else { dark+=Shapes.polygon(crest) }
            }
            result.append(.init(fillHex:under,commands:dark,opacity:0.52))
            result.append(.init(fillHex:glaze,commands:foam,opacity:0.48))
            return result
        }

        /// Reflect the photographed part of one bay, including the
        /// central mullion. Break the reflected column into short facets
        /// progressively farther from the wall. Clip above the near quay.
        func reflection(_ pane:VectorShape,number:Int,lit:Bool) -> [VectorShape] {
            let opening=Rect.bounding(points:LiveCloth.polygon(pane))
            guard opening.width>24,opening.height>16,opening.maxY<edge else { return [] }
            let span=limit-edge
            let scale=min(0.77,span*0.9/(edge-opening.minY))
            let depth=(edge-opening.maxY)*scale
            let height=opening.height*scale
            let lamp=pane.gradient?.stops?.dropFirst(2).first?.hex ?? pane.fillHex
            let warm=HexColor.mix(lamp,water,lit ? 0.16 : 0.43)
            let bounce=HexColor.mix(warm,glaze,lit ? 0.24 : 0.44)
            let gain=lit ? 1.0 : 0.52
            var facets=[VectorShape]()
            for row in 0..<10 {
                let angle=Double(number*5+row*3)*1.46
                let f=[0.01,0.13,0.23,0.34,0.40,0.55,0.67,0.79,0.95,1.17][row]
                let y=edge+depth+height*f
                guard y<limit-3 else { continue }
                let h=min(limit-y-1,max(0.7,height*(row==0 || row==4 ? 0.12 : 0.061)))
                let mid=opening.center.x+opening.width*sin(angle)*0.056
                let width=opening.width*(0.37+0.095*cos(angle))*(1-0.22*f)
                var segments=[PathCommand]()
                for sign in [-1.0,1.0] {
                    let skip=row>5 && (sin(angle)*sign)>0.5
                    if skip { continue }
                    let split=mid+sign*opening.width*(0.025+0.035*sin(angle))
                    let x=mid+sign*width*(1+sign*0.18*sin(angle))
                    let q=[Vec2(split,y),Vec2(x,y+0.21*h),Vec2(x-sign*width*0.29,y+h),Vec2(split,y+0.82*h)]
                    segments+=Shapes.polygon(q)
                }
                facets.append(.init(fillHex:row%3==1 ? bounce : warm,commands:segments,
                                    opacity:(0.88-0.38*f)*gain))
            }
            return facets
        }
    }

    /// Tie opacity to the same electrical cue as the corresponding pane.
    /// Do this after lighting, because the four windows can turn on in
    /// either order. The current has a separate, continuous clock.
    private static func windowReflections(_ scene:DirectorScenery,layers:inout [Layer],
                                          spans:[Range<Int>],clock:FrameClock,
                                          wind:DirectorStage.Wind?,budget:Int) throws {
        var remaining=min(56_000,budget)
        for item in scene.pieces {
            guard let bank=item.building,bank.kind == .workshop,let shore=bank.shore,
                  let facade=layers.firstIndex(where:{ $0.name==item.name && $0.tags.contains("film-design-building:workshop") }),
                  let body=layers[facade].art,
                  let lake=layers.firstIndex(where:{ $0.name==shore.water && $0.tags.contains("film-original-set") }),
                  let surface=layers[lake].art?.shapes.first,surface.commands.count==5,
                  let quay=Quay(body,surface:surface,shore:shore) else { continue }
            let illuminated=bank.ignite != nil
            let after=facade+(illuminated ? 4 : 0)
            let slot=max(after,lake)
            guard layers.indices.contains(slot),bank.panes.count==4,
                  !layers.contains(where:{ $0.tags.contains("film-quay:"+layers[facade].id.uuidString) }) else { continue }
            let tags=["film-quay:"+layers[facade].id.uuidString,"film-design-depth:mid"]
            let rank=layers[slot].order
            var base=DirectorStage.vector(item.name+" · 水际",quay.footing(),rank)
            base.tags+=tags+["film-quay-stone"]
            var bands=[Layer]()
            for (i,k) in bank.panes.enumerated() where body.shapes.indices.contains(k) {
                var glass=body.shapes[k],ramp=Track(defaultValue:1)
                if illuminated {
                    guard let on=layers[(facade+1)...after].first(where:{ $0.tags.contains("film-window-path:\(k)") }),
                          let warm=on.art?.shapes.first else { continue }
                    glass=warm
                    ramp=on.anim.opacity
                }
                let rays=quay.reflection(glass,number:i,lit:illuminated)
                guard !rays.isEmpty else { continue }
                var layer=DirectorStage.vector(item.name+" · 水中窗影 \(i+1)",rays,rank)
                layer.tags+=tags+["film-quay-ray:\(k)"]
                layer.anim.opacity=ramp
                bands.append(layer)
            }
            guard bands.count==4 else { continue }
            let cost=bands.reduce(0) { n,b in n+(b.art.map { PointEditing.points(in:$0).count } ?? 0) }
            if cost>0,let step=(2...12).first(where:{ sampledKeyCount(spans,step:$0)<=remaining/cost }) {
                for i in bands.indices {
                    try quayRipple(&bands[i],edge:quay.edge,spans:spans,clock:clock,step:step,wind:wind)
                }
                remaining-=cost*sampledKeyCount(spans,step:step)
            }
            layers.insert(contentsOf:[base]+bands,at:slot+1)
        }
    }

    private static func quayRipple(_ layer:inout Layer,edge:Double,spans:[Range<Int>],clock:FrameClock,
                                    step:Int,wind:DirectorStage.Wind?) throws {
        guard let art=layer.art else { return }
        let points=PointEditing.points(in:art)
        let span=min(1,max(0.18,art.bounds.width/120))
        var curve=VectorPointAnimation(art:art),box=art.bounds
        for cut in spans {
            var frames=Array(stride(from:cut.lowerBound,to:cut.upperBound,by:step))
            if frames.last != cut.upperBound-1 { frames.append(cut.upperBound-1) }
            for f in frames {
                try Task.checkCancellation()
                let t=clock.seconds(f),force=min(1,max(-1,wind?.pressure(f) ?? 0))
                let shift=(3.6+1.7*abs(force))*span
                let pose=points.map { control -> Vec2 in
                    let p=control.position
                    let u=(p.y-edge)*0.226+p.x*0.023-t*2.51
                    let v=(p.y-edge)*0.077-p.x*0.014+t*1.81
                    let dx=shift*(sin(u)+0.57*cos(v)+0.8*force)
                    return p+Vec2(dx,0.44*cos(u)+0.27*sin(v))
                }
                box=box.union(Rect.bounding(points:pose))
                curve.keys.append(.init(time:t,positions:pose,easing:.linear,hold:f==cut.upperBound-1))
            }
        }
        try curve.validate(for:art)
        layer.pointAnimation=curve
        layer.bounds=box
    }

    /// Use the painted panes themselves as four exposure layers.
    /// The dark glazing stays behind them, with continuous metal
    /// frames. All local shot numbers refer to this location only.
    private static func lightWindows(_ scene:DirectorScenery,layers:inout [Layer],
                                     shots:[Range<Int>],clock:FrameClock) throws {
        guard let item=scene.pieces.first(where:{ $0.building?.ignite != nil }),
              let bank=item.building,let number=bank.ignite else { return }
        guard number>0,shots.indices.contains(number-1),
              let index=layers.firstIndex(where:{ $0.name==item.name && $0.tags.contains("film-original-set") }),
              var wall=layers[index].art,bank.panes.count==4,
              let first=bank.panes.first,first>=5,first<=wall.shapes.count-4,bank.panes==Array(first..<(first+4)),
              bank.panes.allSatisfy(wall.shapes.indices.contains) else {
            throw DirectionFailure("逐扇亮起的四组窗格需要同一栋建筑。保留完整的 entrance 或 workshop。")
        }
        let shot=shots[number-1],room=shot.count-1
        guard room>=4 else { throw DirectionFailure("逐窗亮灯至少需要五帧。") }
        let duration=min(room,max(4,Int((clock.rate*1.40).rounded())))
        let start=shot.lowerBound+min(room-duration,shot.count/9)
        let warmup=max(1,min(duration/4,Int((clock.rate*0.19).rounded())))
        let lead=wall.shapes[first-4].fillHex
        let tint=HexColor.mix(lead,wall.shapes[first-3].fillHex,0.34)
        let deep=HexColor.mix(lead,"#0E192E",0.36)
        let order=bank.reverse ? Array(bank.panes.reversed()) : bank.panes
        var cells=[Layer]()
        for (j,k) in order.enumerated() {
            let material=wall.shapes[k]
            guard material.gradient != nil,material.commands.count>=16 else {
                throw DirectionFailure("门窗玻璃丢失了原来的透视分格或渐变。")
            }
            wall.shapes[k].fillHex=tint
            wall.shapes[k].gradient = .init(stops:[.init(offset:0,hex:tint),.init(offset:1,hex:deep)],
                                            start:Vec2(0.5,0),end:Vec2(0.5,1))
            let on=start+(duration-warmup)*j/3
            let pane=litBay(material,bay:k-first,frame:deep,workshop:bank.kind == .workshop)
            var glass=DirectorStage.vector(item.name+" · 窗光 \(j+1)",pane,layers[index].order)
            glass.tags += ["film-window-light","film-window-path:\(k)","film-design-depth:mid"]
            var ramp=Track(defaultValue:0)
            ramp.setKey(time:0,value:0,easing:.linear)
            ramp.setKey(time:clock.seconds(on),value:0,easing:.easeInOut)
            ramp.setKey(time:clock.seconds(on+warmup),value:1,easing:.linear)
            glass.anim.opacity=ramp
            cells.append(glass)
        }
        layers[index].art=wall
        layers.insert(contentsOf:cells,at:index+1)
    }

    // Keep the unlit fixture in place. Only its emitted light, pane
    // colours and linked streaks rise. The shot number refers to this
    // location's original cuts, before adjacent exposures were merged.
    private static func lightLamp(_ scene:DirectorScenery,layers:inout [Layer],shots:[Range<Int>],clock:FrameClock) throws {
        guard let lamp=scene.lightSource,let cue=lamp.lampOn else { return }
        let distant=lamp.lights?.first?.field == .beacon
        let tag=distant ? "film-design-beacon" : "film-design-lantern"
        let shot=shots[cue-1]
        guard shot.count>=2,
              let slot=layers.firstIndex(where:{ $0.name==lamp.name && $0.tags.contains(tag) }),
              let art=layers[slot].art,let shadow=art.shapes.dropFirst().first?.fillHex,
              lamp.cutouts?.isEmpty != false,(lamp.opacity ?? 100)==100 else {
            throw DirectionFailure(distant ? "远灯需要独立的光心和至少两帧的点灯镜头" : "主灯需要可见灯壳、独立玻璃和至少两帧的点灯镜头")
        }

        let duration=min(shot.count-1,max(2,Int((clock.rate*0.42).rounded())))
        let first=shot.lowerBound+min(shot.count-1-duration,shot.count/8)
        let last=first+duration
        for piece in scene.pieces where piece.lampOn==cue {
            guard let index=layers.firstIndex(where:{ $0.name==piece.name && $0.tags.contains("film-original-set") }) else {
                throw DirectionFailure("点灯缺少关联景层")
            }
            let peak=layers[index].anim.opacity.value(at:0)
            var ramp=Track(defaultValue:0)
            ramp.setKey(time:0,value:0,easing:.linear)
            ramp.setKey(time:clock.seconds(first),value:0,easing:.easeInOut)
            ramp.setKey(time:clock.seconds(last),value:peak,easing:.linear)
            layers[index].anim.opacity=ramp
            layers[index].tags.append("film-lamp-rise")
        }
        // No shape should remain where a distant point was dark.
        guard !distant else { return }
        // The dark plate shares every metal edge with the lit drawing.
        // Remove the outer scatter and inner diffuser instead of leaving
        // a faint copy of the luminous glass at the start of the shot.
        let dark=unlitLamp(art,lamp:lamp,scene:scene,layers:layers,shadow:shadow)
        var base=DirectorStage.vector("熄灯时的灯壳",dark,layers[slot].order)
        base.tags += ["film-lamp-housing","film-design-depth:mid"]
        // Stable painter order keeps the backing immediately underneath
        // the emissive sheet. Both receive the set's existing cut gates.
        layers.insert(base,at:slot)
    }

    // The model supplies a single reading, so animate only the two
    // reflected contours. Use the actual cloud keys after visibility
    // and weather budgeting, including the holds between visits.
    private static func moveGlass(_ scene:DirectorScenery,layers:inout [Layer],budget:Int) throws {
        guard let clock=scene.pieces.first(where:{ $0.name==scene.landmark }),
              clock.lights?.filter({ $0.field == .skyMirror }).map(\.path)==[6,7],
              let slot=layers.firstIndex(where:{ $0.name==clock.name && $0.tags.contains("film-design-landmark") }),
              layers[slot].pointAnimation==nil,let art=layers[slot].art,art.shapes.count>=39 else { return }
        let skies=layers.filter { layer in
            guard layer.tags.contains("film-design-depth:far"),let ink=layer.art,ink.shapes.count==21 else { return false }
            return Clouds.match(ink.pointTopology) != nil
        }
        guard skies.count==1,let sky=skies.first,let bank=sky.art,let wind=sky.pointAnimation,
              !wind.keys.isEmpty,let range=Clouds.match(bank.pointTopology)?.mirrorPair,
              art.pointTopology[6...7].elementsEqual(bank.pointTopology[range]) else { return }
        let points=PointEditing.points(in:art),src=PointEditing.points(in:bank)
        let from=src.indices.filter { range.contains(src[$0].ref.shape) }
        let to=points.indices.filter { (6...7).contains(points[$0].ref.shape) }
        guard !from.isEmpty,from.count==to.count,wind.keys.count<=min(budget,30_000)/points.count else { return }
        let box=Rect.bounding(points:from.map { src[$0].position })
        let face=Rect.bounding(points:points.filter { $0.ref.shape==5 }.map(\.position))
        guard box.width>0,box.height>0,face.width>0,abs(face.height-face.width)<0.01 else { return }
        let radius=face.width/2
        let rest=points.map(\.position)
        let outer=to.map { rest[$0].distance(to:face.center) }.max() ?? radius
        let room=radius*0.97-outer
        guard room>0 else { return }

        var moves=[[Vec2]](),peak=0.0
        let scale=radius/0.81
        for key in wind.keys {
            try Task.checkCancellation()
            guard key.positions.count==src.count else { return }
            let shifts=from.map { n in
                (glassPoint(key.positions[n],in:box)-glassPoint(src[n].position,in:box))*scale
            }
            for shift in shifts { peak=max(peak,shift.length) }
            moves.append(shifts)
        }
        // One scale for the complete exposure keeps the lit edge
        // registered. Do not clip individual points against the bezel.
        guard peak>0 else { return }
        let gain=min(1,room/peak)
        var track=VectorPointAnimation(art:art)
        for (key,shifts) in zip(wind.keys,moves) {
            var pose=rest
            for (i,shift) in zip(to,shifts) { pose[i]=rest[i]+shift*gain }
            track.keys.append(.init(time:key.time,positions:pose,easing:.linear,hold:key.hold))
        }
        try track.validate(for:art)
        layers[slot].pointAnimation=track
        layers[slot].tags.append("film-weather:clockGlass")
    }

    /// Bend the tree as a continuous field. The needle silhouette and
    /// lit edge can share positions even though they are separate fills.
    /// Only animate the six native swells and their glints. The water
    /// plate, shoreline and reflected relief stay registered to the set.
    private static func rippleLake(_ art:VectorArt,spans:[Range<Int>],clock:FrameClock,
                                   budget:Int,layer:inout Layer,wind:DirectorStage.Wind?,city:Bool=false) throws -> Int {
        let types=art.pointTopology
        let swell="MQLQQQLQZ",rim="MQLLQZ"
        let band=[swell,swell,rim,swell,rim,swell,swell,rim,swell,rim]
        guard types.count==35,types.first=="MLLLZ" else { return 0 }
        let start:Int
        if city {
            // Seven district shadows, four groups of bays and their
            // actual window streaks. A custom or edited layout stays still.
            func quads(_ n:Int) -> String { "M"+String(repeating:"L",count:6*n-2)+"Z" }
            let rooms=Set((1...8).map(quads))
            guard let first=[1,1+MountainRange.panels].first(where:{ offset in
                (0..<7).allSatisfy { types[offset+$0]==quads($0<3 ? 8 : 7) }
            }) else { return 0 }
            start=first
            for i in stride(from:first+7,to:first+15,by:2) {
                guard types[i]==quads(7),rooms.contains(types[i+1]) else { return 0 }
            }
        } else {
            guard wind != nil,let first=types.firstIndex(of:swell),
                  first==1 || first==1+MountainRange.panels else { return 0 }
            start=first
        }
        var next=start+(city ? 15 : 0)
        if types[next]==swell {
            guard types[next..<(next+band.count)].elementsEqual(band) else { return 0 }
            next+=band.count
        } else if !city { return 0 }
        guard types.dropFirst(next).allSatisfy({ $0=="MLLLLLLZ" }) else { return 0 }
        let points=PointEditing.points(in:art)
        guard let shore=points.first?.position.y,(1...4096).contains(points.count) else { return 0 }
        let limit=min(budget,108_000)/points.count
        guard let step=(2...(city ? 10 : 6)).first(where:{ sampledKeyCount(spans,step:$0)<=limit }) else { return 0 }
        let rest=points.map(\.position)
        let free=points.indices.filter { points[$0].ref.shape>=start }
        var track=VectorPointAnimation(art:art),box=art.bounds
        for span in spans {
            var frame=span.lowerBound
            while true {
                try Task.checkCancellation()
                let time=clock.seconds(frame)
                let end=frame==span.upperBound-1
                let gust=abs(wind?.delayed(frame) ?? 0)
                let amplitude=city ? 0.44+0.56*gust : gust
                let shift=(wind?.drift(frame) ?? 0)*4.2+(city ? time*1.46 : 0)
                var pose=rest
                // Evaluate one continuous moving surface for body, rim
                // and glints. Integrated phase cannot jump on reversal.
                for j in free {
                    let p=rest[j],depth=max(0,p.y-shore)
                    let gain=amplitude*min(1,depth/(city ? 84 : 240))
                    let phase=p.x/134+depth/(city ? 22 : 41)-shift
                    let cross=p.x/75-depth/(city ? 31 : 53)-shift*0.71
                    let surge=6*sin(phase)+2*sin(cross)
                    let lift=3.6*cos(phase)+1.3*cos(cross)
                    pose[j]=p+Vec2(surge,lift)*gain
                }
                box=box.union(Rect.bounding(points:pose))
                track.keys.append(.init(time:time,positions:pose,easing:.linear,hold:end))
                if end { break }
                frame=min(span.upperBound-1,frame+step)
            }
        }
        try track.validate(for:art)
        layer.bounds=box
        layer.pointAnimation=track
        if city { layer.tags.append("film-weather:city-water") }
        if !city || wind?.moving(in:spans)==true { layer.tags.append("film-weather:wind-water") }
        return points.count*track.keys.count
    }

    private static func isLayeredPine(_ art:VectorArt) -> Bool {
        guard art.shapes.count==Piece.Motion.pineRight.count else { return false }
        let types=art.pointTopology
        let stripe="M"+String(repeating:"L",count:31)+"Z"
        let tuft="M"+String(repeating:"LQ",count:16)+String(repeating:"LQL",count:5)+"Z"
        guard types[4]==stripe,types[5]==stripe else { return false }
        guard types[6..<15].allSatisfy({ $0=="MQQQQQQZ" }) else { return false }
        for k in stride(from:15,to:types.count,by:2) {
            guard types[k]==tuft,(27...35).contains(types[k+1].count) else { return false }
        }
        return true
    }

    /// When the actor and an ink-dark canopy overlap, bring the pine
    /// toward the air colour. Grade the connected tree once per location
    /// so neither a cut nor a swaying branch can make the colour pump.
    static func separatePine(_ art:inout VectorArt,marks:[Int],look:DirectorBoard.OriginalLook) -> Bool {
        guard !marks.isEmpty,isLayeredPine(art) else { return false }
        let crossing=stride(from:15,to:art.shapes.count,by:2).contains { i in
            let b=VectorArt.computeBounds([art.shapes[i]])
            guard b.minY<585,b.maxY>300 else { return false }
            return marks.contains { abs(Double($0)*19.2-b.center.x)<b.width/2+75 }
        }
        guard crossing else { return false }
        let haze=HexColor.mix(look.air,look.light,0.32)
        guard let source=DirectorCelPaint.rgb(art.shapes[15].fillHex),
              let target=DirectorCelPaint.rgb(haze) else { return false }
        func luma(_ c:[Int]) -> Double { Double(21*c[0]+72*c[1]+7*c[2])/100 }
        let room=luma(target)-luma(source)
        guard room>20,luma(source)<116 else { return false }
        let amount=min(0.32,(116-luma(source))/room)
        for i in art.shapes.indices where i>=4 {
            var shape=art.shapes[i]
            if var gradient=shape.gradient {
                guard gradient.stops==nil else { continue }
                gradient.fromHex=HexColor.mix(gradient.fromHex,haze,amount)
                gradient.toHex=HexColor.mix(gradient.toHex,haze,amount)
                shape.gradient=gradient
            }
            shape.fillHex=HexColor.mix(shape.fillHex,haze,amount)
            art.shapes[i]=shape
        }
        return true
    }

    private static func swayPine(_ art:VectorArt,motion:Piece.Motion,spans:[Range<Int>],clock:FrameClock,
                                 budget:Int,layer:inout Layer,wind:DirectorStage.Wind?) throws -> Int {
        guard motion == .pineLeft || motion == .pineRight,isLayeredPine(art) else { return 0 }
        let points=PointEditing.points(in:art)
        let trunk=points.filter { $0.ref.shape==4 }.map(\.position)
        guard let a=trunk.first,let b=trunk.last,trunk.count==32,abs(a.y-b.y)<0.01 else { return 0 }
        let root=(a+b)*0.5,height=root.y-trunk[15].y
        guard height>=150 else { return 0 }

        // On long takes, keep at least four samples per shortest gust.
        // Never bridge two visits to the location across a hidden span.
        let limit=min(104_000,budget)/points.count
        let maximum=max(1,Int(min(120,clock.rate*0.82)))
        var step=max(1,Int(min(120,clock.rate*0.18)))
        while step<maximum && sampledKeyCount(spans,step:step)>limit { step+=1 }
        guard sampledKeyCount(spans,step:step)<=limit else { return 0 }

        let sign=motion == .pineLeft ? -1.0 : 1.0
        let travel=min(15,height*0.024)
        let rest=points.map(\.position)
        let weights=points.map { point -> Vec2 in
            let p=point.position
            // Hold the foot, the root flare and the first bark knots.
            guard point.ref.shape>=4,p.y<root.y-height*0.14 else { return .zero }
            let u=min(1,(root.y-p.y-height*0.14)/(height*0.86))
            let flex=u*u
            return Vec2(flex*travel,sign*p.x/238+0.67*u)
        }
        var track=VectorPointAnimation(art:art)
        var bounds=art.bounds
        for span in spans {
            var frame=span.lowerBound
            while true {
                try Task.checkCancellation()
                let time=clock.seconds(frame)
                let onset=1-exp(-time*2)
                var pose=rest
                for j in pose.indices where weights[j].x>0 {
                    let phase=weights[j].y
                    if let wind {
                        let response=wind.delayed(frame)
                        let flutter=0.13*(wind.pressure(frame)-response)*cos(phase)
                        let bend=weights[j].x*(response+flutter)
                        pose[j]=rest[j]+Vec2(bend,abs(bend)*0.13)
                        continue
                    }
                    let gust=0.55+0.34*sin(1.14*time-phase)+0.11*sin(1.87*time-2*phase)
                    let swing=onset*weights[j].x*gust
                    pose[j]=rest[j]+Vec2(sign*swing,swing*(0.11+0.08*sin(1.14*time-phase)))
                }
                let end=frame==span.upperBound-1
                bounds=bounds.union(Rect.bounding(points:pose))
                track.keys.append(.init(time:time,positions:pose,easing:.linear,hold:end))
                if end { break }
                frame=min(span.upperBound-1,frame+step)
            }
        }
        // Keep whole-second samples and each return to the location.
        // The shared reducer bounds every other handle to 0.08 units.
        let anchors=Set(track.keys.indices.filter { i in
            let t=track.keys[i].time
            return abs(t-t.rounded())<1e-8
        })
        if let reduced=try DirectorStage.reducedLinearTrack(track,limit:track.keys.count,anchors:anchors) {
            track=reduced
        }
        try track.validate(for:art)
        layer.pointAnimation=track
        layer.bounds=bounds
        layer.tags.append(wind==nil ? "film-weather:"+motion.rawValue : "film-weather:wind-pine")
        return points.count*track.keys.count
    }

    private static func isWindowReflection(_ art:VectorArt) -> Bool {
        let edge=String(repeating:"L",count:20)
        let bay=["M"+edge+"Q"+edge+"LZ","M"+String(repeating:"L",count:14)+"Z","MLLLLLLLZ"]
        return art.pointTopology.starts(with:["MLLLZ"]+Array(repeating:bay,count:4).flatMap { $0 })
    }

    // Include the terminal hold even for a span shorter than one step.
    private static func sampledKeyCount(_ spans:[Range<Int>],step:Int) -> Int {
        spans.reduce(0) { $0+1+($1.count-1+step-1)/step }
    }

    // Reflected panes, mullions and fragments sample one travelling
    // disturbance. The plinth and manual paths are fixed. The scale is
    // local to each bay so distant windows are never swept away.
    private static func rippleWindows(_ art:VectorArt,points:[ArtPoint],spans:[Range<Int>],clock:FrameClock,
                                      budget:inout Int,layer:inout Layer) throws {
        let rest=points.map(\.position)
        let capacity=min(56_000,budget)/rest.count
        let slowest=max(1,min(60,Int(clock.rate/2)))
        guard let step=(min(2,slowest)...slowest).first(where:{ sampledKeyCount(spans,step:$0)<=capacity }) else { return }
        let panes=(0..<4).map { VectorArt.computeBounds([art.shapes[1+$0*3]]) }
        let weights=points.map { point -> Double in
            let index=point.ref.shape
            guard (1..<13).contains(index) else { return 0 }
            let box=panes[(index-1)/3]
            return min(1,box.width/140)*min(1,max(0,(point.position.y-box.minY)/85))
        }
        var track=VectorPointAnimation(art:art)
        var bounds=art.bounds
        for span in spans {
            var frames=Array(stride(from:span.lowerBound,to:span.upperBound,by:step))
            if frames.last != span.upperBound-1 { frames.append(span.upperBound-1) }
            for frame in frames {
                try Task.checkCancellation()
                let time=clock.seconds(frame)
                var pose=rest
                for i in pose.indices where weights[i]>0 {
                    let p=rest[i]
                    // At least four samples per cycle even when the
                    // long-take interval reaches half a second.
                    let u=0.18*p.y+0.021*p.x-2.96*time
                    let v=0.061*p.y-0.012*p.x+1.64*time
                    let drift=Vec2(3.8*sin(u)+2.2*cos(v),0.9*cos(u)+0.45*sin(v))
                    pose[i]=p+drift*weights[i]
                }
                bounds=bounds.union(Rect.bounding(points:pose))
                track.keys.append(.init(time:time,positions:pose,easing:.linear,hold:frame==span.upperBound-1))
            }
        }
        try track.validate(for:art)
        budget-=points.count*track.keys.count
        layer.pointAnimation=track
        layer.bounds=bounds
        layer.tags.append("film-weather:rainGlass")
    }

    /// A single mist level for the whole valley. The four overlapping
    /// panels have different top elevations. Clip the same vertical
    /// colour function into each local box so the haze stays horizontal.
    private static func valleyHaze(_ art:inout VectorArt,distance:Double,look:DirectorBoard.OriginalLook) {
        let box=art.shapes.prefix(MountainRange.panels).map { VectorArt.computeBounds([$0]) }
        guard let start=box.indices.min(by:{ box[$0].minY<box[$1].minY }),
              let paint=art.shapes[start].gradient,
              case .move(let foot)=art.shapes[0].commands.first else { return }
        let top=box[start].minY,floor=box[start].maxY
        let depth=foot.y-212-top
        guard depth>=24,box.allSatisfy({ $0.maxY==floor && $0.height>0 }) else { return }
        // Even when the layout uses the air colour for the whole
        // mountain, keep a cool crest and scatter skylight in the valley.
        let ink=look.style == .ink
        let crest=HexColor.mix(paint.fromHex,look.shadow,(ink ? 0.09 : 0.17)*(1-distance))
        let ground=HexColor.mix(paint.toHex,look.light,ink ? 0.12 : 0.22)
        func mix(_ t:Double) -> String { HexColor.mix(crest,ground,t) }
        let low=(ink ? 0.46 : 0.28)+distance*0.45
        let bands:[(Double,String)]=[
            (top,mix(distance*0.07)),
            (top+depth*0.24,mix(0.05+distance*0.10)),
            (top+depth*0.57,mix(low*0.50)),
            (top+depth*0.92,mix(low)),
            (floor,ground)
        ]
        for i in box.indices {
            let y=box[i].minY
            guard let next=bands.firstIndex(where:{ $0.0>y }),next>0 else { continue }
            let a=bands[next-1],b=bands[next]
            let first=HexColor.mix(a.1,b.1,(y-a.0)/(b.0-a.0))
            var stops=[(0.0,first)]
            for (z,colour) in bands[next...] {
                stops.append(((z-y)/box[i].height,colour))
            }
            art.shapes[i].fillHex=first
            art.shapes[i].gradient = .ramp(stops)
        }
    }

    // Fan-shaped frosted glass on a brass foot. Its reflected pool
    // spreads vertically on the wall and falls away before the next box.
    private static func mountGlass(at center:Vec2,width:Double,rise:Double,light:String,metal:String,shade:String,
                                   in art:inout [VectorShape]) {
        func q(_ x:Double,_ y:Double) -> Vec2 { center+Vec2(x*width,y*rise) }
        let hot=HexColor.mix(light,"#FFFFFF",0.79),core=HexColor.mix(light,hot,0.36)
        let amber=HexColor.mix(metal,light,0.62),gold=HexColor.mix(metal,light,0.39)
        let point=Vec2(0.5,0.54)
        let pool=Gradient.ramp([(0,core+"B0"),(0.18,light+"7C"),(0.51,amber+"36"),(0.82,gold+"0A"),(1,gold+"00")],
                               from:point,to:point,radius:0.51)
        let halo=Shapes.ellipse(center:q(0,-0.48),rx:width*6.7,ry:rise*3.0)
        art.append(.init(fillHex:core,commands:halo,gradient:pool))
        let foot:[PathCommand]=[.move(q(-0.82,0.20)),.line(q(0.82,0.20)),
            .cubic(c1:q(0.77,0.67),c2:q(0.21,0.57),to:q(0.14,1.02)),
            .line(q(0,1.49)),.line(q(-0.14,1.02)),
            .cubic(c1:q(-0.21,0.57),c2:q(-0.77,0.67),to:q(-0.82,0.20)),.close]
        let bevel=Gradient.ramp([(0,shade),(0.19,metal),(0.43,amber),(0.49,hot),(0.54,gold),(0.9,metal),(1,shade)],
                               from:Vec2(0,0.5),to:Vec2(1,0.5))
        art.append(.init(fillHex:metal,commands:foot,gradient:bevel))
        let glass:[PathCommand]=[.move(q(-0.57,0.23)),.quad(control:q(-1.31,-0.43),to:q(-1.40,-1.03)),
            .quad(control:q(-0.4,-1.10),to:q(0,-1.35)),.quad(control:q(0.4,-1.10),to:q(1.40,-1.03)),
            .quad(control:q(1.31,-0.43),to:q(0.57,0.23)),.close]
        let frosting=Gradient.ramp([(0,light),(0.23,hot),(0.43,core),(0.79,light),(1,amber)])
        art.append(.init(fillHex:light,commands:glass,gradient:frosting))
        var flutes=[PathCommand]()
        for side in [-1.0,1.0] {
            flutes += [.move(q(0.32*side,0.22)),.quad(control:q(0.79*side,-0.46),to:q(0.87*side,-1.13)),
                       .quad(control:q(0.65*side,-0.46),to:q(0.12*side,0.22)),.close]
        }
        art.append(.init(fillHex:hot,commands:flutes,opacity:0.80))
        let rim:[PathCommand]=[.move(q(-0.97,0.12)),.line(q(0.97,0.12)),.line(q(0.76,0.33)),
            .quad(control:q(0,0.42),to:q(-0.76,0.33)),.close]
        art.append(.init(fillHex:gold,commands:rim,gradient:bevel))
        let crown:[PathCommand]=[.move(q(-1.4,-1.02)),.quad(control:q(-0.4,-1.04),to:q(0,-1.29)),
            .quad(control:q(0.4,-1.04),to:q(1.4,-1.02)),.quad(control:q(0,-0.80),to:q(-1.4,-1.02)),.close]
        art.append(.init(fillHex:hot,commands:crown))
    }

    /// Decode only a complete, marked gallery from the model's drawing.
    /// Keep the 40 original contour slots addressable on every reopen.
    /// Trim, cloth and the four fixtures remain ordinary vector paths.
    static func finishHouse(_ shapes:inout [VectorShape],light:String,lit:Bool) -> Bool {
        guard shapes.count==40,shapes[19].commands.count==32,
              shapes[20].commands.count==5,
              case .move(let a)=shapes[20].commands[0],
              case .quad(let c,let b)=shapes[20].commands[1],
              case .line(let low)=shapes[20].commands[2],
              a.x == -100,b.x==2020,c.x==960,(32...100).contains(low.y-b.y) else { return false }
        let mounts=shapes[19].commands.compactMap(\.endPoint)
        guard mounts.count==31 else { return false }
        var anchors=[(Vec2,Double,Double)]()
        for i in stride(from:0,to:28,by:7) {
            let tip=mounts[i],r=mounts[i+1],l=mounts[i+5]
            let x=tip.x,y=r.y+6,w=r.x-x,h=y-tip.y
            guard tip==mounts[i+6],r.y==l.y,x-l.x==w,(6...15).contains(w),(12...36).contains(h),
                  (60...1860).contains(x),(12...310).contains(y) else { return false }
            anchors.append((Vec2(x,y),w,h))
        }
        let dark=shapes[2].fillHex,brass=shapes[21].fillHex
        let gloss=HexColor.mix(brass,light,0.53)
        let warmth=HexColor.mix(light,"#FFFFFF",0.56)
        let rear=shapes[20].fillHex
        var art=shapes
        var tufts=[VectorShape]()
        for bank in 0..<8 {
            let i=24+2*bank,row=bank/2
            let cover=art[i+1].commands
            guard (25...49).contains(cover.count),cover.count%4==1 else { return false }
            let cloth=art[i+1].fillHex,piping=art[i].fillHex
            let nap=HexColor.mix(cloth,light,0.075+Double(row)*0.012)
            let fall=HexColor.mix(cloth,dark,0.54)
            let seam=HexColor.mix(piping,gloss,0.13)
            let left=bank%2==0
            art[i].gradient = .ramp([(0,seam),(0.40,piping),(1,fall)])
            art[i+1].gradient = .ramp([(0,nap),(0.21,cloth),(0.71,HexColor.mix(cloth,dark,0.18)),(1,fall)],
                                           from:Vec2(left ? 0.33 : 0.67,0),to:Vec2(left ? 0.49 : 0.51,1))
            // Press the nap into the upper cushion near its piping. Keep
            // the insert short enough that the row in front hides its foot.
            guard row>=2 else { continue }
            var loops=[PathCommand]()
            for j in stride(from:0,to:cover.count-1,by:4) {
                guard let base=cover[j].endPoint,case .cubic(_,_,let top)=cover[j+1],
                      case .cubic(_,_,let end)=cover[j+2],base.y==end.y,end.x>top.x,top.x>base.x,
                      top.y+8<end.y else { return false }
                let w=(end.x-base.x)*0.5,y=end.y-top.y
                func q(_ x:Double,_ d:Double) -> Vec2 { top+Vec2(w*x,(0.08+d)*y) }
                let start=q(-0.69,0.28)
                loops += [.move(start),.cubic(c1:q(-0.67,0.01),c2:q(-0.48,0),to:q(0,0)),
                          .cubic(c1:q(0.48,0),c2:q(0.67,0.01),to:q(0.69,0.28)),
                          .cubic(c1:q(0.59,0.09),c2:q(0.35,0.035),to:q(0,0.035)),
                          .cubic(c1:q(-0.35,0.035),c2:q(-0.59,0.09),to:start),.close]
            }
            tufts.append(.init(fillHex:fall,commands:loops,opacity:0.39))
        }
        guard tufts.count==4 else { return false }
        art+=tufts

        // The balcony rail follows the same quadratic as the facing
        // below it. Each panel returns just inside its own moulding.
        let d=low.y-b.y
        func fascia(_ t:Double,_ f:Double) -> Vec2 {
            a.lerp(c,t).lerp(c.lerp(b,t),t)+Vec2(0,d*f)
        }
        var recess=[PathCommand](),trim=[PathCommand]()
        for k in 0..<16 {
            let l=(Double(k)+0.073)/16.0,r=(Double(k)+0.927)/16.0
            let m=(l+r)*0.5
            recess += [.move(fascia(l,0.31)),.quad(control:fascia(m,0.20),to:fascia(r,0.31)),
                       .line(fascia(r,0.70)),.quad(control:fascia(m,0.64),to:fascia(l,0.70)),.close]
            trim += [.move(fascia(l,0.63)),.line(fascia(l,0.31)),.quad(control:fascia(m,0.20),to:fascia(r,0.31)),
                     .quad(control:fascia(m,0.26),to:fascia(l+0.002,0.33)),.close]
            let w=(r-l)*0.044
            trim += [.move(fascia(m,0.30)),.line(fascia(m+w,0.45)),.line(fascia(m,0.61)),
                     .line(fascia(m-w,0.45)),.close]
        }
        art.append(.init(fillHex:HexColor.mix(rear,dark,0.54),commands:recess,opacity:0.67))
        art.append(.init(fillHex:gloss,commands:trim,opacity:0.59))
        art[19].gradient = .ramp([(0,lit ? warmth : brass),(0.31,lit ? light : gloss),(1,brass)])
        if lit {
            for (point,w,h) in anchors {
                mountGlass(at:point,width:w,rise:h,light:light,metal:brass,shade:dark,in:&art)
            }
        }
        shapes=art
        return true
    }

    /// The compact district stores the four corners of each glazed area.
    /// Divide these into actual banks of windows on expansion. Between
    /// adjacent panels the wall remains visible as a mullion. Keeping the
    /// original contour slots makes the authored lights stable on reopen.
    static func divideTowerGlass(_ shapes:inout [VectorShape]) {
        guard shapes.count==35 else { return }
        for panel in 0..<7 {
            let slot=panel*5+2,count=panel<3 ? 8 : 7
            let src=LiveCloth.polygon(shapes[slot])
            guard src.count==count*6-2 else { continue }
            var first=[Vec2](),commands=[PathCommand]()
            var fitted=0
            for j in 0..<count {
                let i=5*j
                let a=src[i],b=src[i+1],c=src[i+2],d=src[i+3]
                let width=b.x-a.x
                let height=min(d.y-a.y,c.y-b.y)
                guard width>0,height>0,d.x==a.x,c.x==b.x,d.y==c.y,src[i+4]==a else { break }
                fitted+=1
                let pattern=abs(Int(a.x)+3*Int(c.y))%5
                // Continuous vertical ribbons, grouped floors, or individual
                // window bays. A short ribbon gets just one row. The cap
                // also bounds the work of the phone's exposure sampler.
                let pitch=pattern==1 ? 8 : 14
                let columns=pattern==0 ? 1 : max(1,min(4,Int(width)/pitch))
                let floors=pattern==1 ? 2 : 12/columns
                let rows=max(1,min(floors,Int(height)/(panel<3 ? 12 : 16)))
                let step=1/Double(columns),rise=1/Double(rows)
                let gap=min(step*0.21,(panel<3 ? 0.80 : 1.28)/width)
                let beam=min(rise*0.28,(panel<3 ? 1.1 : 1.65)/height)
                func project(_ x:Double,_ y:Double)->Vec2 {
                    a.lerp(b,x).lerp(d.lerp(c,x),y)
                }
                for row in 0..<rows {
                    let top=Double(row)*rise
                    let base=row==rows-1 ? 1 : top+rise-beam
                    for col in 0..<columns {
                        let l=Double(col)*step
                        let r=col==columns-1 ? 1 : l+step-gap
                        let p=project(l,top)
                        commands.append(first.isEmpty ? .move(p) : .line(p))
                        commands.append(.line(project(r,top)))
                        commands.append(.line(project(r,base)))
                        commands.append(.line(project(l,base)))
                        commands.append(.line(p))
                        first.append(p)
                    }
                }
            }
            guard fitted==count else { continue }
            for p in first.dropLast().reversed() { commands.append(.line(p)) }
            commands.append(.close)
            shapes[slot].commands=commands
        }
    }

    /// The fronts extend under the quay to avoid a seam. Measure their
    /// exposed height from the returns, which end at the true waterline.
    /// Otherwise a short skyline can be almost black above the occluder.
    private static func finishTowers(_ art:inout VectorArt,look:DirectorBoard.OriginalLook) {
        guard let style=look.style,art.shapes.count==35 else { return }
        let air=HexColor.mix(look.air,look.light,0.17)
        for i in stride(from:0,to:35,by:5) {
            let far=i<15
            let bounds=VectorArt.computeBounds([art.shapes[i]])
            let bottom=VectorArt.computeBounds([art.shapes[i+1]]).maxY
            let toe=max(0.04,min(0.985,(bottom-bounds.minY)/max(1,bounds.height)))
            let shade=art.shapes[i].fillHex
            let haze=art.shapes[i].gradient?.toHex ?? air
            let plane=art.shapes[i+1].fillHex
            let glass=art.shapes[i+2].fillHex
            let trim=art.shapes[i+3].fillHex
            switch style {
            case .anime:
                let top=HexColor.mix(shade,look.shadow,far ? 0.04 : 0.14)
                let ground=HexColor.mix(haze,air,far ? 0.18 : 0.09)
                art.shapes[i].gradient = .ramp([(0,top),(toe*0.46,shade),
                    (toe,HexColor.mix(shade,ground,far ? 0.70 : 0.51)),(1,ground)])
                art.shapes[i+1].gradient = .ramp([(0,plane),(0.44,plane+"CC"),(1,plane+"19")])
                // Catch a sloping sky reflection across the divided glass.
                // Vary its position so unrelated facades do not read as
                // one horizontal strip running through the city.
                let cold=HexColor.mix(glass,look.air,0.35)
                let cut=HexColor.mix(glass,look.shadow,0.32)
                let flash=HexColor.mix(plane,look.light,0.25)
                let t=0.21+Double((i/5)%3)*0.13
                let slope=i%2==0 ? 0.41 : 0.59
                art.shapes[i+2].gradient = .ramp([
                    (0,cold+"F2"),(0.12,glass+"E1"),(t,glass+"E6"),
                    (t+0.008,flash+"9B"),(t+0.061,cold+"C4"),(t+0.083,glass+"D8"),
                    (0.72,cut+"B2"),(0.91,glass+"66"),(1,glass+"14")
                ],from:Vec2(slope,0),to:Vec2(1-slope,1))
                art.shapes[i+3].gradient = .ramp([(0,trim),(1,trim+"38")])
                art.shapes[i+4].opacity *= far ? 0.68 : 0.89
            case .comic:
                art.shapes[i].gradient=nil
                art.shapes[i].fillHex=HexColor.mix(shade,far ? air : look.shadow,far ? 0.14 : 0.32)
                art.shapes[i+2].gradient=nil
                art.shapes[i+2].fillHex=HexColor.mix(glass,look.shadow,0.36)
                art.shapes[i+3].fillHex=HexColor.mix(trim,look.light,0.32)
            case .ink:
                art.shapes[i].gradient = .ramp([(0,shade),(toe,HexColor.mix(haze,air,0.42)),(1,haze)])
                art.shapes[i+1].gradient = .ramp([(0,plane+"E0"),(1,plane+"00")])
                art.shapes[i+2].gradient = .ramp([(0,glass+"BF"),(0.63,glass+"50"),(1,glass+"00")])
                art.shapes[i+3].opacity *= far ? 0.28 : 0.52
                art.shapes[i+4].opacity *= far ? 0.51 : 0.74
            }
        }
    }

    /// Read the actual crest, including optional skylights. Nothing
    /// outside the compact brush's silhouette should acquire a facade
    /// when the light pass runs. Each lot has a level ridge and eave.
    private struct StreetLot {
        let x,rise,ridge,right,y,top,floor:Double
        let pitch:Int
        var width:Double { right-x }

        static func row(_ shape:VectorShape,count:Int) -> [Self]? {
            var path=[Vec2]()
            for c in shape.commands {
                switch c {
                case .move(let u): guard path.isEmpty else { return nil };path.append(u)
                case .line(let u): path.append(u)
                case .close: break
                default: return nil
                }
            }
            guard let start=path.first,let end=path.last,start.y==end.y,
                  path.allSatisfy({ (-320...2200).contains($0.x) && (-300...1370).contains($0.y) })
            else { return nil }
            var cursor=1,edge=start.x,lots=[Self]()
            for _ in 0..<count {
                guard cursor+3<path.count else { return nil }
                let l=path[cursor],a=path[cursor+1]
                if path[cursor+2].x==path[cursor+3].x && path[cursor+3].y<a.y {
                    guard cursor+7<path.count,path[cursor+2].y==a.y,path[cursor+5].y==a.y,
                          path[cursor+4].x==path[cursor+5].x else { return nil }
                    cursor+=4
                }
                let b=path[cursor+2],r=path[cursor+3]
                guard edge==l.x,l.x<a.x,a.x<=b.x,b.x<r.x,r.y==l.y,
                      a.y==b.y,a.y<l.y,l.y<start.y,r.x-l.x>=8 else { return nil }
                let seed=abs(Int(l.x)*31+Int(a.y)*17+Int(r.x-l.x)*13)
                lots.append(.init(x:l.x,rise:a.x,ridge:b.x,right:r.x,
                                  y:l.y,top:a.y,floor:start.y,pitch:seed))
                edge=r.x
                cursor+=4
            }
            return cursor==path.count-1 && edge==end.x ? lots : nil
        }
    }

    private struct StreetPaint {
        var shade=[PathCommand](),eaves=[PathCommand](),glass=[PathCommand](),glints=[PathCommand]()
        var rooms=0,open=0

        mutating func add(_ lot:StreetLot,rank:Int,night:Bool,soft:Bool) {
            let x=lot.x,r=lot.right,y=lot.y,w=lot.width
            let a=lot.rise,b=lot.ridge,p=lot.pitch
            let z=lot.top,depth=min(lot.floor-y,min(w*0.73,rank==0 ? 13 : rank==1 ? 24 : 34))
            guard depth>=5 else { return }
            func panel(_ l:Double,_ h:Double,_ width:Double,_ height:Double,_ lean:Double=0) -> [PathCommand] {
                [.move(Vec2(l,h)),.line(Vec2(l+width,h+lean)),
                 .line(Vec2(l+width,h+height+lean)),.line(Vec2(l,h+height)),.close]
            }
            let weight=rank==0 ? 1.0 : rank==1 ? 1.45 : 2.0
            let rake=lot.y-lot.top
            // A rake, soffit and cast shadow describe the turn of the
            // roof. Let the oblique return meet the top of its own wall.
            if rank>0 || p%4==1 {
                let contact=min(3.7,weight*1.54)
                let short=p%5==2 || p%5==4
                let u=short ? x+w*0.28 : x+0.5
                shade += [.move(Vec2(u,y)),.line(Vec2(r-0.5,y)),
                          .line(Vec2(r-1,y+contact*0.65)),.line(Vec2(u,y+contact)),.close]
            }
            if rank>0 && w>24 && rake>3 {
                let t=0.54+Double(p%4)*0.11
                let q=Vec2(a*(1-t)+x*t,z+rake*t)
                let e=Vec2(b*(1-t)+r*t,q.y)
                eaves += [.move(Vec2(a,z)),.line(Vec2(b,z)),.line(Vec2(e.x,e.y)),
                          .line(Vec2(b-1,z+min(weight,rake*t))),.line(Vec2(a,z+0.72)),.close]
                if rank==2,p%3==0 {
                    // A worn strip of flashing; the ends stop short of
                    // both rakes even on a shallow hipped roof.
                    glints += panel(q.x+1,q.y,e.x-q.x-2,0.87)
                }
            }
            if p%5==0,depth>9 {
                let edge=p%2==0 ? x+0.6 : r-max(2.5,w*0.11)
                shade += panel(edge,y+1,max(1.5,w*0.07),depth-2)
            }
            // The nearest row already contains editable window ink.
            // Add its shutters behind it, never compete with a lit room.
            if rank==2 {
                if w>40,depth>16,p%3 != 1 {
                    let left=x+w*0.23
                    let top=y+depth*0.37
                    shade += panel(left,top,w*0.35,min(8,depth*0.3),0.35)
                    if p%2==0 { eaves += panel(left+w*0.12,top,1.6,min(8,depth*0.3)) }
                }
                return
            }
            guard depth>7,w>=16,(rank==1 || p%3 != 0) else { return }
            let columns=rank==0 ? (w>34 && p%3==1 ? 2 : 1) : min(3,1+p%3,Int(w)/13)
            let span=min(w*0.58,Double(columns)*(rank==1 ? 11.5 : 6.8))
            let dx=span/Double(columns),left=x+(w-span)*(0.25+Double(p%6)*0.085)
            let top=y+min(depth*0.55,3+Double(p%4)+weight)
            let size=min(depth*0.36,rank==1 ? 6.2 : 3.8)
            for i in 0..<columns {
                let l=left+Double(i)*dx
                let width=dx*(p%3==2 ? 0.74 : 0.57)
                let bright=(p/5+i*11)%9 < (night ? 4 : 2)
                rooms+=1
                glass+=panel(l,top,width,size)
                if bright && !soft {
                    let margin=rank==1 ? 0.76 : 0.35
                    let length=(width-margin*2)*(p%7==1 ? 0.55 : 1)
                    glints+=panel(l+margin,top+margin,length,size-margin*1.7)
                    open+=1
                }
            }
        }

        func ink(wall:String,warm:String,look:DirectorBoard.OriginalLook,rank:Int,night:Bool) -> [VectorShape] {
            let air=look.air
            let key=night ? HexColor.mix(air,look.light,0.72) : look.light
            let dark=HexColor.darker(look.shadow,0.30)
            let ink=HexColor.mix(wall,dark,0.68)
            let roof=HexColor.mix(wall,key,night ? 0.58 : 0.69)
            let window=HexColor.mix(warm,night ? "#FFE2A9" : key,night ? 0.34 : 0.28)
            let far=rank==0
            let density=[0.31,0.52,0.69][rank]*(look.style == .ink ? 0.76 : 1)
            var rows=[VectorShape]()
            func draw(_ commands:[PathCommand],_ hex:String,_ opacity:Double) {
                if !commands.isEmpty {
                    rows.append(.init(fillHex:hex,commands:commands,opacity:min(1,opacity)))
                }
            }
            draw(shade,ink,density)
            draw(eaves,roof,density*(night ? 0.52 : 0.79))
            draw(glass,HexColor.mix(ink,air,far ? 0.22 : 0.09),density*1.25)
            draw(glints,rank==2 ? roof : window,density*(night ? 1.78 : 1.05))
            return rows
        }
    }

    /// Insert paint before the next row and behind the bank. The source
    /// remains a small 35/40-path drawing. The actual graded result goes
    /// through the complete production contrast and composition check.
    static func finishDistrict(_ art:inout VectorArt,look:DirectorBoard.OriginalLook,
                               night:Bool,marks:[Int],room:Int) -> Int {
        let source=art.shapes,n=source.count
        guard n==35 || n==40 else { return 0 }
        let near=n==40 ? 4 : 3
        let warm=source[n-2].fillHex
        var rows=[VectorShape](),used=0,houses=0,rooms=0,sparks=0
        for rank in 0...2 {
            let width=[1,2,near][rank]
            let count=[10,8,7][rank]
            for panel in 0..<(7-rank) {
                let i=[0,7,19][rank]+panel*width
                guard let lots=StreetLot.row(source[i],count:count) else { return 0 }
                var paint=StreetPaint()
                for lot in lots {
                    let mid=(lot.x+lot.right)*0.5
                    let quiet=marks.contains { abs(19.2*Double($0)-mid)<96 }
                    paint.add(lot,rank:rank,night:night,soft:quiet)
                }
                let added=paint.ink(wall:source[i].fillHex,warm:warm,look:look,rank:rank,night:night)
                let top=i+width-(rank==2 ? 1 : 0)
                rows+=source[i..<top]
                for detail in added {
                    used+=detail.commands.count
                    guard used<=room else { return 0 }
                    rows.append(detail)
                }
                if rank==2 { rows.append(source[top]) }
                houses+=lots.count
                rooms+=paint.rooms
                sparks+=paint.open
            }
        }
        rows.append(source[n-1])
        guard houses==153,rooms>0,rows.count>n else { return 0 }
        art.shapes=rows
        #if ANIMUSE_FILM_HOST
        if GLM54LiveTest.enabled {
            print("Online district · \(houses) homes · \(rooms) panes · \(sparks) lights · \(used) extra points / \(room)")
        }
        #endif
        return used
    }

    /// Only complete brush planes carry the wash marker. The four base
    /// panels share a vertical colour ramp, including in ink and comics.
    /// Grade corresponding stops identically so the joins stay invisible.
    static func finishLandscape(_ art:inout VectorArt,tags:[String],look:DirectorBoard.OriginalLook,distance:Double) {
        guard let style=look.style else { return }
        if tags.contains("film-design-towers") {
            finishTowers(&art,look:look)
            return
        }
        let range=tags.contains("film-design-mountain")
        let town=tags.contains("film-design-terrace")
        let n=art.shapes.count
        guard (range && (8...40).contains(n)) || (town && (n==35 || n==40)) else { return }
        let wash=HexColor.mix(look.air,look.light,0.62)
        let ink=HexColor.darker(look.shadow,0.32)
        for i in art.shapes.indices {
            let bank=range && i>=20
            let edge=range && i>=12 && i%2==1
            let pitch=n==40 ? 4 : 3
            let nearHouse=town && (19..<(n-1)).contains(i)
            let window=nearHouse && (i-19)%pitch==pitch-1
            let side=nearHouse && pitch==4 && (i-19)%pitch==1
            let roof=town && ((7..<19).contains(i) && i%2==0 || nearHouse && (i-19)%pitch==pitch-2)
            let lit=edge || window || roof || (range && (8..<12).contains(i))
            let base=range && i<4
            var shape=art.shapes[i]
            let pigment=shape.fillHex
            func fade(_ a:String,_ b:String) {
                shape.fillHex=a
                shape.gradient=Gradient(stops:[.init(offset:0,hex:a),.init(offset:1,hex:b)],
                                        start:Vec2(0.5,0),end:Vec2(0.5,1))
            }
            switch style {
            case .anime:
                // Let the tiles catch the warm sky at their upper edges.
                if roof { fade(HexColor.mix(pigment,look.light,0.19),pigment) }
                if side {
                    fade(HexColor.mix(pigment,look.shadow,0.13),HexColor.mix(pigment,look.air,0.38))
                    shape.opacity*=0.81
                }
                if window { shape.fillHex=HexColor.mix(pigment,look.light,0.33) }
                if bank {
                    let toe=HexColor.mix(pigment,wash,0.54)
                    shape.gradient = .ramp([(0,pigment),(0.24,pigment+"B0"),(0.63,toe+"46"),(1,toe+"00")])
                    shape.opacity *= edge ? 0.54 : 0.69
                } else if range && !base {
                    // Let the valley's continuous haze show through the
                    // lower slopes. Sharp breaks in the light belong to
                    // the crest. Reflect the cool sky on the shaded side.
                    let peak=HexColor.mix(pigment,lit ? look.light : look.shadow,edge ? 0.53 : lit ? 0.25 : 0.10)
                    let toe=HexColor.mix(pigment,look.air,0.30)
                    let fold=i>=12 && !edge
                    let middle=fold ? "60" : lit ? "B4" : "C8"
                    shape.gradient = .ramp([(0,peak),(edge ? 0.27 : 0.18,pigment+"EA"),
                                            (0.49,pigment+middle),(0.81,toe+(fold ? "1C" : "48")),(1,toe+"00")])
                    if fold { shape.opacity *= 0.72 }
                }
            case .comic:
                if base,let gradient=shape.gradient {
                    fade(HexColor.mix(pigment,ink,0.28),HexColor.mix(gradient.toHex,ink,0.28))
                } else {
                    shape.gradient=nil
                    let weight=lit ? (edge || window ? 0.50 : 0.15) : (town && i<7 ? 0.23 : 0.56)
                    shape.fillHex=HexColor.mix(pigment,lit ? look.light : ink,weight)
                }
            case .ink:
                if base,let gradient=shape.gradient {
                    fade(HexColor.mix(pigment,wash,0.32),HexColor.mix(gradient.toHex,wash,0.32))
                } else if lit {
                    shape.fillHex=HexColor.mix(pigment,window ? look.light : wash,0.44)
                    shape.gradient=nil
                    shape.opacity *= window ? 0.87 : 0.69
                } else {
                    let start=HexColor.mix(pigment,look.shadow,0.23)
                    fade(start,HexColor.mix(pigment,wash,0.72))
                    shape.opacity *= 0.82
                }
            }
            if range && !base {
                shape.opacity *= 1-distance*(style == .comic ? 0.30 : 0.44)
            }
            art.shapes[i]=shape
        }
        if range,style != .comic { valleyHaze(&art,distance:distance,look:look) }
    }

    /// Style only the four known banks. Older skies, freehand art, the
    /// backing gradient and any appended lights keep the usual set grade.
    static func finishClouds(_ art:inout VectorArt,look:DirectorBoard.OriginalLook) {
        guard let style=look.style,art.shapes.count>=21,
              let weather=Clouds.match(art.pointTopology) else { return }
        let sunlight=weather == .cumulus && art.shapes[4].gradient?.isRadial==true
        if sunlight,let horizon=art.shapes[2].gradient?.toHex {
            // Aerial perspective also grades large solid planes. Match
            // the last wash exactly on open skies without a foreground.
            art.shapes[3].fillHex=horizon
            art.shapes[3].gradient=nil
        }
        if style == .anime {
            if weather == .veil {
                // Leave the atmosphere visible through the ends of thin
                // cirrus. Use the selected sky palette on the underside.
                for i in 0..<4 {
                    let strength=Double(i)/3
                    for j in 0..<4 {
                        let k=5+4*i+j
                        var cloud=art.shapes[k]
                        let base=cloud.fillHex
                        let light=HexColor.mix(base,look.light,j==2 ? 0.36 : 0.12)
                        let edge=HexColor.mix(base,look.air,j==1 ? 0.20 : 0.39)
                        let foot=cloud.gradient.map { String($0.toHex.prefix(7)) } ?? base
                        let ridge=HexColor.mix(foot,light,0.30)
                        let opacity=j==1 ? 0.78 : j==2 ? 0.64 : 0.47
                        cloud.opacity*=opacity*(0.64+0.36*strength)
                        cloud.gradient = .ramp([(0,edge+"00"),(0.24,edge+"96"),(0.45,light+"F2"),
                                                (0.64,ridge+"DE"),(0.82,foot+"77"),(1,foot+"00")],
                                               from:Vec2(0,0.34),to:Vec2(1,0.66))
                        art.shapes[k]=cloud
                    }
                }
                return
            }
            guard sunlight else { return }
            // Split the light at the top of each cloud and soften the
            // spreading streaks below. Keep the wind rig and hand-drawn
            // suffix unchanged. The static halo shines through the gaps.
            for i in 0..<4 {
                let first=5+4*i
                for j in 0..<4 {
                    var shape=art.shapes[first+j]
                    let base=shape.fillHex
                    if i<2 || j==0 {
                        let tint=HexColor.mix(base,look.light,j==0 ? 0.37 : 0.15)
                        let opacity=i==0 ? "42" : j==0 ? "74" : "C0"
                        shape.gradient = .ramp([(0,tint+"00"),(0.42,tint+opacity),(0.72,base+opacity),(1,base+"00")],
                                               from:Vec2(0,0.5),to:Vec2(1,0.5))
                    } else if j==1 {
                        let shade=HexColor.mix(base,look.shadow,0.12)
                        let underside=shape.gradient.map { String($0.toHex.prefix(7)) } ?? HexColor.mix(base,look.light,0.26)
                        shape.gradient = .ramp([(0,base),(0.52,shade),(0.87,underside+"EA"),(1,underside+"88")])
                    } else if j==2 {
                        let foot=shape.gradient.map { String($0.toHex.prefix(7)) } ?? base
                        let warm=HexColor.mix(base,look.light,0.52)
                        shape.gradient = .ramp([(0,HexColor.mix(warm,"#FFFFFF",0.27)),(0.23,warm),
                                                (0.72,foot),(1,foot+"86")])
                    } else {
                        let shadow=HexColor.mix(base,look.shadow,0.18)
                        shape.gradient = .ramp([(0,base),(0.66,shadow),(1,base+"99")])
                    }
                    art.shapes[first+j]=shape
                }
            }
            return
        }
        let black=HexColor.darker(look.shadow,0.42)
        let wash=HexColor.mix(look.air,look.light,0.46)
        func value(_ colour:String) -> Double {
            let c=HexColor.parse(colour)
            return 0.21*c.r+0.72*c.g+0.07*c.b
        }
        for i in 0..<4 {
            let start=5+4*i
            let body=value(art.shapes[start+1].fillHex)
            let depth=Double(i)/3
            for j in 0..<4 {
                var shape=art.shapes[start+j]
                let base=shape.fillHex
                let lit=j != 1 && value(base)>body+0.04
                if style == .comic {
                    // Group shadow into one graphic mass with small cuts
                    // of light. Thin high streaks stay much less dense.
                    let weight=weather == .veil ? 0.22 : 0.15+depth*0.53
                    shape.fillHex=lit ? HexColor.mix(base,look.light,0.29) : HexColor.mix(base,black,weight)
                    shape.gradient=nil
                } else {
                    // Let the background show through the far washes.
                    // Dissolve the lower edge of the ink into the air.
                    let density=weather == .veil ? 0.52 : 0.82
                    shape.opacity *= density*(0.48+0.52*depth)
                    let pigment=HexColor.mix(base,lit ? look.light : look.shadow,lit ? 0.56 : 0.24)
                    shape.fillHex=pigment
                    let foot=HexColor.mix(pigment,wash,lit ? 0.44 : 0.76)
                    shape.gradient=Gradient(stops:[.init(offset:0,hex:pigment),.init(offset:1,hex:foot)],
                                            start:Vec2(0.5,0),end:Vec2(0.5,1))
                }
                art.shapes[start+j]=shape
            }
        }
    }

    /// Advection in screen space. A bank's lit rim, underpainting and
    /// shelf follow the same wind field, even on interpolated exposures.
    /// The five sky plates and any added ink stay fixed. For sunlit
    /// cumulus, sample the changing lift as it crosses the landscape.
    private static func moveClouds(_ art:VectorArt,motion:Piece.Motion,spans:[Range<Int>],clock:FrameClock,
                                   budget:inout Int,layer:inout Layer) throws {
        let bank=["MLQQLCCQQQLQLLZ","MLQQLCCQQQLQLLZ","MQQQCQLQZ","MQLLLQLZ"]
        let veil=["MQCQCCQCLQZ","MQCQCCQCLQZ","MQQCQLLLLZ","MQLLLQLZ"]
        let bands=Array(repeating:"MLLLZ",count:5)
        let topology=art.pointTopology
        guard layer.pointAnimation==nil,topology.starts(with:bands) else { return }
        let strokes=topology.dropFirst(bands.count)
        // Saved sets contain the original strokes. Animate them without
        // regenerating their ink, and never include a manual path suffix.
        let legacy=strokes.starts(with:bank+veil+veil+bank)
        let weather=Clouds.match(topology)
        guard legacy || weather != nil else { return }
        let points=PointEditing.points(in:art)
        guard (1...4096).contains(points.count) else { return }
        let limit=min(24_000,budget)/points.count
        let billows=weather == .cumulus && art.shapes[4].gradient?.isRadial==true
        var frames=[Int]()
        for span in spans {
            frames.append(span.lowerBound)
            if span.count>1 { frames.append(span.upperBound-1) }
        }
        guard frames.count<=limit else { return }
        if billows {
            let step=Int(min(240,max(1,(clock.rate*2).rounded())))
            if sampledKeyCount(spans,step:step)<=limit {
                for span in spans {
                    var f=span.lowerBound
                    while span.upperBound-1-f>step { f+=step; frames.append(f) }
                }
                frames.sort()
            }
        }
        let sign=motion == .cloudsLeft ? -1.0 : 1.0
        let bases=(0..<4).map { VectorArt.computeBounds([art.shapes[6+4*$0]]).maxY }
        let wind=weather == .storm ? 1.38 : weather == .veil ? 0.68 : 1.0
        let drift=points.map { point -> Vec2 in
            let shape=point.ref.shape
            guard (5..<motion.count).contains(shape) else { return .zero }
            let i=(shape-5)/4
            let height=max(0,bases[i]-point.position.y)
            let speed=sign*wind*(1.2+0.9*Double(i)+height*0.003)
            // A level cloud base and a changing crown. All paint at a
            // given point in a bank uses exactly the same displacement.
            let amplitude=billows && i>=2 ? min(8,height*0.052) : 0
            return Vec2(speed,amplitude)
        }
        var track=VectorPointAnimation(art:art)
        var bounds=art.bounds
        let ends=Set(spans.map { $0.upperBound-1 })
        for frame in frames {
            let time=clock.seconds(frame)
            let pose=points.indices.map { j -> Vec2 in
                let p=points[j].position,d=drift[j]
                let x=p.x+time*d.x
                guard d.y>0 else { return Vec2(x,p.y) }
                // Integrate a spatially varying updraft from the original
                // position. Returning to this set uses absolute film time.
                let lift=sign*d.y*(sin(x/38)-sin(p.x/38))
                return Vec2(x,p.y-lift)
            }
            bounds=bounds.union(Rect.bounding(points:pose))
            track.keys.append(.init(time:time,positions:pose,easing:.linear,hold:ends.contains(frame)))
        }
        try track.validate(for:art)
        budget-=points.count*frames.count
        layer.pointAnimation=track
        layer.bounds=bounds
        layer.tags.append("film-weather:"+motion.rawValue)
    }

    private static func rainPose(_ pose:inout [Vec2],boxes:[Rect],time:Double,streams:Int) {
        for i in 0..<24 {
            let first=i*streams*3, origin=pose[first]
            let delta=pose[first+1]-origin
            let rake=delta.x/max(1,delta.y)
            let impact=boxes[24+i%8].center
            for j in 0..<streams {
                let k=first+3*j
                let near=j==0 && i<8
                let depth=Double((i+3*j)%7)/7
                let length=min(160,max(16,delta.y*(0.38+0.64*depth)))
                let floorY=impact.y
                let speed=740+12*length
                let fall=(floorY+length)/speed
                let period=fall+(near ? 0.38 : 0)
                guard period>0 else { continue }
                let elapsed=time+(origin.y+Double(j*379))/speed
                let cycle=floor(elapsed/period)
                let age=elapsed-cycle*period
                // A new lane for each successive drop. Keep the splash on
                // its parent streak's actual contact point for the entire decay.
                let lane=(near ? impact.x : origin.x)+Double(j*487)+cycle*733
                let x=lane-floor(lane/1920)*1920
                let y=min(floorY,age*speed)
                let end=Vec2(x+(y-floorY)*rake,y)
                let width=age<fall ? 0.65+depth*1.5 : 0
                pose[k]=end-Vec2(rake,1)*max(0,min(length,(fall-age)*speed))
                pose[k+1]=end
                pose[k+2]=end+Vec2(width,0)
                if near {
                    let u=max(0,(age-fall)/0.38)
                    let start=24*streams*3+i*9
                    for n in start..<(start+9) {
                        let d=pose[n]-impact
                        pose[n]=Vec2(x+d.x*sqrt(u)*1.65,floorY+d.y*(u>0 ? 1-u*u : 0))
                    }
                }
            }
        }
    }
}

extension DirectorStage {
    // A passing carriage changes the light on the platform. Project the
    // actual pane intervals onto two receivers at either side of the actor.
    // Keep the light broad in space to avoid strobing between narrow bars.
    private static func receiveWindows(_ rigs:[Rig],look:DirectorBoard.OriginalLook,
                                       cuts:[Range<Int>],in p:inout Project) throws {
        let cars=p.layers.filter { $0.visible && $0.tags.contains("film-transit-glass") }
        guard !cars.isEmpty,let last=cuts.last?.upperBound,(1...1440).contains(last) else { return }
        let clock=p.frameClock
        let actors=rigs.flatMap { rig -> [Layer] in
            let primary=p.layers[rig.base]
            guard primary.tags.contains("director:drawn-rig") else { return [] }
            let owner="director:angle-owner:"+primary.id.uuidString
            return [primary]+p.layers.filter { $0.tags.contains(owner) }
        }
        var draft=p
        for car in cars {
            try Task.checkCancellation()
            let prefix="film-transit-panes:"
            guard let sheet=car.art,let tag=car.tags.first(where:{ $0.hasPrefix(prefix) }),
                  let slot=Int(tag.dropFirst(prefix.count)),sheet.shapes.indices.contains(slot),
                  let stops=sheet.shapes[slot].gradient?.stops,stops.count>=4 else { continue }
            let glass=PointEditing.points(in:sheet).filter { $0.ref.shape==slot }.map(\.position)
            guard glass.count==35 else { continue }
            let bays=(0..<6).map { i in Rect.bounding(points:Array(glass[i*5..<(i*5+4)])) }
            let colour=HexColor.mix(stops[3].hex,look.light,0.18)
            let lit=sheet.shapes.contains(where:{ $0.gradient?.isRadial==true })
            let strength=lit ? 0.59 : 0.35
            let source="director:coach-source:"+car.id.uuidString
            for actor in actors {
                let children=actor.childIDs.compactMap { p.layer($0) }
                let coat=children.first { $0.name==actor.name+" · 外衣" } ??
                    children.first { $0.tags.contains("director:body:躯干") }
                for part in children {
                    let head=part.tags.contains("director:body:头")
                    guard head || part.id==coat?.id,let i=p.layerIndex(part.id),
                          let art=part.art,part.bindingMode == .rigid,part.boundBoneIDs.count==1,
                          part.visible,!art.bounds.isEmpty,!part.hasVisualEffects,part.maskStencils.isEmpty else { continue }
                    // The tips can swing outside the resting cel. Cover
                    // the swept box and use the live contour as matte.
                    let box=part.bounds.union(art.bounds)
                    // Both keys and masks stay local to the painted part.
                    // Angle switches hide their own light along with it.
                    for side in [-1.0,1.0] {
                        var track=Track()
                        var peak=0.0
                        let step=max(1,(last+419)/420)
                        for cut in cuts where !cut.isEmpty {
                            var frame=cut.lowerBound
                            while true {
                                let t=clock.seconds(frame)
                                let sx=actor.anim.scaleX.value(at:t)
                                let sy=actor.anim.scaleY.value(at:t)
                                let centre=actor.pivot.x+actor.anim.x.value(at:t)+(box.center.x-actor.pivot.x)*sx
                                let height=actor.pivot.y+actor.anim.y.value(at:t)+(box.center.y-actor.pivot.y)*sy
                                let x=centre+side*(sx<0 ? -1 : 1)*(48+abs(sx)*box.width*0.6)
                                let offset=car.anim.x.value(at:t)
                                var value=0.0
                                if car.timelineBlock?.shown(at:t) != false {
                                    for bay in bays {
                                        let radius=max(112,bay.width*0.66)
                                        let dx=abs(bay.center.x+offset-x)/radius
                                        guard dx<2.5 else { continue }
                                        let dy=(bay.center.y-height)/320
                                        let weight=min(1,bay.width/110)*exp(-dx*dx)/(1+dy*dy)
                                        value=max(value,weight)
                                    }
                                }
                                let amount=value*strength*(head ? 1 : 0.83)
                                peak=max(peak,amount)
                                let end=frame==cut.upperBound-1
                                // Hold the flat spans around a passage with
                                // just their end points. Preserve every cut.
                                let n=track.keys.count
                                if n>=2,track.keys[n-1].value==amount,track.keys[n-2].value==amount,
                                   track.keys[n-2].time>=clock.seconds(cut.lowerBound) {
                                    track.keys.removeLast()
                                }
                                track.keys.append(.init(time:t,value:amount,easing:end ? .segmentStep : .linear))
                                if end { break }
                                frame=min(cut.upperBound-1,frame+step)
                            }
                        }
                        guard peak>0.008 else { continue }
                        let extent=look.style == .ink ? 0.25 : 0.18
                        let start=Vec2(side>0 ? 1 : 0,0.50)
                        let wash=Gradient.ramp([(0,colour+"FD"),(0.07,colour+"C0"),
                            (extent,colour+"74"),(extent+0.03,colour+"38"),(0.38,colour+"00"),(1,colour+"00")],
                            from:start,to:Vec2(1-start.x,0.50))
                        let shape=VectorShape(fillHex:colour,commands:Shapes.rect(box),gradient:wash)
                        let label=side>0 ? " · 车窗反光右" : " · 车窗反光左"
                        var layer=vector(part.name+label,[shape],side>0 ? 8 : 7)
                        layer.parentID=part.id
                        layer.boundBoneIDs=part.boundBoneIDs
                        layer.rigidBindOffset=part.rigidBindOffset
                        layer.installMaskStack([MaskStencil(source:part.id,excludeStrokes:true)])
                        layer.tags=["director:local-light",source,"director:coach-fill"]
                        layer.timelineBlock=car.timelineBlock
                        layer.blendMode = .screen
                        layer.anim.opacity=track
                        draft.layers[i].childIDs.append(layer.id)
                        draft.layers.append(layer)
                    }
                }
            }
        }
        guard draft.layers.count>p.layers.count else { return }
        try Task.checkCancellation()
        // Keep the validated performance if an unusual rig cannot support
        // extra mattes or has exhausted the project-wide layer budget.
        do { try ProjectFile.validate(draft) }
        catch is CancellationError { throw CancellationError() }
        catch { return }
        p=draft
    }

    // Sample the installed lamp. Its pane and halo have already been
    // fitted to the roof, and its opacity track owns the ignition timing.
    // Reuse the local light stack so edited drawings and moving contours
    // remain the matte. The original head and its point keys stay intact.
    static func receiveLanterns(_ rigs:[Rig],look:DirectorBoard.OriginalLook,
                                cuts:[Range<Int>],in p:inout Project) throws {
        try receiveWindows(rigs,look:look,cuts:cuts,in:&p)
        let lamps=p.layers.filter { $0.tags.contains("film-design-landmark") &&
            $0.tags.contains("film-design-lantern") && $0.visible }
        guard !lamps.isEmpty else { return }
        let clock=p.frameClock
        var frames=Set<Int>()
        for cut in cuts where !cut.isEmpty {
            frames.formUnion(stride(from:cut.lowerBound,to:cut.upperBound,by:5))
            frames.insert(cut.upperBound-1)
        }
        guard !frames.isEmpty,frames.count<=512 else { return }
        let ordered=frames.sorted()
        let rest=Pose(project:p,time:0)
        for lamp in lamps {
            guard let halo=lamp.art?.shapes.first,let stops=halo.gradient?.stops,
                  halo.gradient?.isRadial==true,let last=stops.last,last.hex.count==9,
                  lamp.tags.contains(where:{ $0.hasPrefix("film-set:") }) else { continue }
            let pool=Rect.bounding(points:LiveCloth.polygon(halo))
            guard !pool.isEmpty else { continue }
            let colour=String(last.hex.prefix(7))
            let cue=lamp.tags.contains("film-lamp-rise")
            let owner="director:lamp-source:"+lamp.id.uuidString
            let times=ordered.map { clock.seconds($0) }.filter { lamp.timelineBlock?.shown(at:$0) != false }
            guard !times.isEmpty else { continue }
            var draft=p
            for rig in rigs {
                guard p.layers[rig.base].tags.contains("director:drawn-rig") else { continue }
                let angle="director:angle-owner:"+p.layers[rig.base].id.uuidString
                let views=[p.layers[rig.base]]+p.layers.filter { $0.tags.contains(angle) }
                for view in views {
                    let children=view.childIDs.compactMap { p.layer($0) }
                    let coat=children.first { $0.name==view.name+" · 外衣" } ??
                        children.first { $0.tags.contains("director:body:躯干") }
                    for part in children {
                        let id=part.id
                        let head=part.tags.contains("director:body:头")
                        let arm=part.tags.contains("director:body:近臂") || part.tags.contains("director:body:远臂")
                        guard head || id==coat?.id || arm,let index=p.layerIndex(id),
                              part.kind == .vector,part.visible,let art=part.art,!art.bounds.isEmpty,
                              part.maskStencils.isEmpty,!part.hasVisualEffects else { continue }
                        let bone:UUID,box:Rect
                        if arm {
                            // Bind a small pool to the palm, not the
                            // shoulder. The arm's final skin is the matte,
                            // including changing gaps between the fingers.
                            guard part.bindingMode == .smooth,part.boundBoneIDs.count==3,
                                  let hand=p.bone(part.boundBoneIDs.last),hand.tags.contains("director:hand"),
                                  hand.length>0 else { continue }
                            bone=hand.id
                            let palm=rest.restHead(hand).lerp(rest.restTail(hand),0.52)
                            let span=max(34,hand.length*2.65)
                            box=Rect(center:palm,size:Vec2(span,span))
                        } else {
                            guard part.bindingMode == .rigid,part.boundBoneIDs.count==1,
                                  let first=part.boundBoneIDs.first else { continue }
                            bone=first
                            box=art.bounds
                        }
                        var keys=[PaintKey]()
                        for time in times {
                            try Task.checkCancellation()
                            let pose=Pose(project:p,time:time)
                            guard let transform=pose.layerTransform[id],!pose.inactiveBoneIDs.contains(bone) else { continue }
                            let world=transform * pose.skinMatrix(forBone:bone) * (part.rigidBindOffset ?? .identity)
                            let delta=pool.center-world.apply(box.center)
                            // Project the incoming ray onto the two *posed*
                            // local axes. Their lengths account for both a
                            // mirrored head and a much longer coat panel.
                            let u=world.apply(box.center+Vec2(box.width,0))-world.apply(box.center)
                            let v=world.apply(box.center+Vec2(0,box.height))-world.apply(box.center)
                            let axis=Vec2(delta.dot(u),delta.dot(v))
                            guard axis.length>1e-6 else { continue }
                            let edge=axis*(0.5/max(abs(axis.x),abs(axis.y)))
                            let span=max(1,pool.width*1.10)
                            let falloff=1/(1+delta.dot(delta)/(span*span))
                            // Keep the broad fill below the strength of
                            // the contour. The sharper second stop is the
                            // cel break across the cheek or lapel.
                            let gain=falloff*(head ? 1 : 0.73)
                            let boundary:Double=look.style == .comic ? 0.20 : look.style == .ink ? 0.37 : 0.28
                            let feather:Double=look.style == .ink ? 0.13 : 0.022
                            func rgba(_ amount:Double) -> String {
                                colour+String(format:"%02X",Int((255*gain*amount).rounded()))
                            }
                            let light:Gradient
                            if arm {
                                let centre=Vec2(0.5,0.5)+edge*0.14
                                light = .ramp([(0,rgba(0.40)),(0.26,rgba(0.28)),(0.64,rgba(0.16)),(1,rgba(0))],
                                              from:centre,to:centre,radius:0.42)
                            } else {
                                light = .ramp([(0,rgba(0.76)),(0.09,rgba(0.45)),
                                    (boundary,rgba(0.30)),(boundary+feather,rgba(0.095)),(0.76,rgba(0)),(1,rgba(0))],
                                    from:Vec2(0.5,0.5)+edge,to:Vec2(0.5,0.5)-edge)
                            }
                            keys.append(PaintKey(time:time,gradient:light))
                        }
                        guard let first=keys.first else { continue }
                        func add(_ shape:VectorShape,ambient:Bool) {
                            let label=ambient ? "灯前暗部" : "灯光反照"
                            var layer=vector(part.name+" · "+label,[shape],ambient ? 5 : 6)
                            layer.parentID=part.id
                            layer.boundBoneIDs=[bone]
                            layer.rigidBindOffset=part.rigidBindOffset
                            layer.installMaskStack([MaskStencil(source:part.id,excludeStrokes:true)])
                            layer.tags=["director:local-light",owner,ambient ? "director:lamp-dim" : "director:lamp-fill"]
                            layer.timelineBlock=lamp.timelineBlock
                            layer.blendMode=ambient ? .multiply : .screen
                            var track=lamp.anim.opacity
                            if ambient { track.defaultValue=1-track.defaultValue }
                            for k in track.keys.indices {
                                track.keys[k].id=UUID()
                                if ambient { track.keys[k].value=1-track.keys[k].value }
                            }
                            layer.anim.opacity=track
                            draft.layers[index].childIDs.append(layer.id)
                            draft.layers.append(layer)
                        }
                        if cue {
                            let shade=HexColor.mix(look.shadow,look.air,0.34)
                            let cool:Gradient
                            if arm {
                                cool = .ramp([(0,shade+"68"),(0.65,shade+"60"),(1,shade+"00")],
                                             from:Vec2(0.5,0.5),to:Vec2(0.5,0.5),radius:0.5)
                            } else {
                                cool = .ramp([(0,shade+"26"),(0.58,shade+(head ? "68" : "48")),(1,shade+"43")])
                            }
                            add(VectorShape(fillHex:shade,commands:Shapes.rect(box),gradient:cool),ambient:true)
                        }
                        var light=VectorShape(fillHex:colour,commands:Shapes.rect(box),gradient:first.gradient)
                        if keys.contains(where:{ $0.gradient != first.gradient }) {
                            light.paintStyle=PaintStyle(name:"",base:first.gradient,keys:keys)
                        }
                        add(light,ambient:false)
                    }
                }
            }
            guard draft.layers.count>p.layers.count else { continue }
            do { try ProjectFile.validate(draft) }
            catch is CancellationError { throw CancellationError() }
            catch { continue }
            p=draft
        }
    }

    /// The paint pass expands the slab to ordinary paths. Only a retained
    /// slab that actually crosses this actor's baseline can catch the boots.
    /// No inference from a location name, a rain cue or a backdrop colour.
    private static func pavingSurface(_ scene:DirectorScenery,floor:Double) -> (wet:Double,opacity:Double,rain:Bool)? {
        for piece in scene.pieces.reversed() {
            guard let wet=piece.pavingWetness,(0...100).contains(wet),
                  piece.depth != .far,piece.foreground != true,piece.paths.count>=37,
                  let slab=piece.paths.first else { continue }
            let plate=DirectorPart(piece.name,0,0,slab).art
            guard let shape=plate.shapes.first,shape.commands.count==5,
                  case .move(let corner)=shape.commands.first,
                  corner.y+16<=floor,1170>=floor else { continue }
            let bounds=Rect(minX:-260,minY:corner.y,maxX:2180,maxY:1170)
            guard shape.commands==Shapes.rect(bounds) else { continue }
            let opacity=min(1,max(0,Double(piece.opacity ?? 100)/100))
            let rain=scene.pieces.contains { $0.motion == .rain && $0.foreground != true }
            return (Double(wet)/100,opacity,rain)
        }
        return nil
    }

    /// A moving alpha break, drawn across the reflected image, never
    /// through the solid ankle. Both legs and both facing directions see
    /// the same water. Animate only these few strip ends, not the figure.
    private static func surfaceBreaks(_ name:String,order:Int,floor:Double,cuts:[Range<Int>],
                                      surfaces:[(strength:Double,rain:Bool)],clock:FrameClock) throws -> Layer {
        var strips=[VectorShape]()
        for (i,depth) in [13,29,37,62,84,89,114,148,176].enumerated() {
            let y=floor+Double(depth)
            let width=0.75+Double(depth)*0.015
            var top=[Vec2](),bottom=[Vec2]()
            for j in 0...12 {
                let phase=Double(i*7+j*11)
                let x = -120.0+Double(j)*180+23*sin(phase*1.21)
                let z=y+sin(phase*1.73)*2.1
                top.append(Vec2(x,z))
                bottom.append(Vec2(x,z+width*(1.15+cos(phase))))
            }
            let edge=top+bottom.reversed()
            let commands:[PathCommand]=[.move(edge[0])]+edge.dropFirst().map { .line($0) }+[.close]
            strips.append(VectorShape(fillHex:"#FFFFFF",commands:commands,opacity:i%3==1 ? 0.8 : 0.48))
        }
        var layer=vector("水纹遮片 · "+name,strips,order)
        layer.visible=false
        layer.tags=["director:paving-ripples"]
        guard let art=layer.art else { return layer }
        let wet=cuts.indices.filter { surfaces[$0].strength>0 }
        let rainy=wet.filter { surfaces[$0].rain }
        guard !rainy.isEmpty else { return layer }
        let points=PointEditing.points(in:art)
        let capacity=56_000/points.count
        let frames=rainy.reduce(0) { $0+cuts[$1].count }
        // Reserve the start of each wet exposure and the last sample
        // of each rain exposure. Never tween through a cut.
        let available=capacity-wet.count-rainy.count
        guard available>0 else { return layer }
        let step=max(4,1+(frames-1)/available)
        var track=VectorPointAnimation(art:art)
        var bounds=art.bounds
        for i in wet {
            let span=cuts[i]
            if !surfaces[i].rain {
                track.keys.append(.init(time:clock.seconds(span.lowerBound),positions:points.map(\.position),
                                        easing:.linear,hold:true))
                continue
            }
            var samples=Array(stride(from:span.lowerBound,to:span.upperBound,by:step))
            if samples.last != span.upperBound-1 { samples.append(span.upperBound-1) }
            for frame in samples {
                try Task.checkCancellation()
                let t=clock.seconds(frame)
                let pose=points.map { point -> Vec2 in
                    let p=point.position
                    let lane=Double(point.ref.shape)
                    let phase=p.x*0.013+lane*2.3-2.96*t
                    return p+Vec2(12*sin(phase),1.3*cos(phase)+0.9*cos(t*1.64+lane))
                }
                track.keys.append(.init(time:t,positions:pose,easing:.linear,hold:frame==span.upperBound-1))
                bounds=bounds.union(Rect.bounding(points:pose))
            }
        }
        try track.validate(for:art)
        layer.pointAnimation=track
        layer.bounds=bounds
        return layer
    }

    private static func pavingPose(_ view:Layer,parent:UUID,name:String,tag:String) -> Layer {
        var group=Layer(name:name+" · "+view.name,kind:.group,order:view.order,
                        pivot:view.pivot,bounds:view.bounds,tags:[LinkedScene.stackTag,tag])
        group.parentID=parent
        group.anim=view.anim
        group.holdOpacityShutter=view.holdOpacityShutter
        group.holdLocalShutter=view.holdLocalShutter
        group.timelineBlock=view.timelineBlock
        group.visible=view.visible
        return group
    }

    /// Keep the cloth and its elbow correction on the static prefix.
    /// A turned hand also animates the smoothly skinned palm immediately
    /// before the pinned digits. Split only on a whole contour.
    private static func castFingers(_ arm:inout Layer,source:UUID) -> Layer? {
        guard let ink=arm.art,let track=arm.pointAnimation,arm.boundBoneIDs.count==3,
              let pinned=ink.shapes.firstIndex(where:{ $0.pointRig != nil }),pinned>0,
              ink.shapes[pinned...].allSatisfy({ shape in
                  shape.pointRig==Array(repeating:2,count:shape.commands.count)
              }) else { return nil }
        let points=PointEditing.points(in:ink)
        guard var prefix=points.firstIndex(where:{ $0.ref.shape==pinned }) else { return nil }
        for key in track.keys {
            guard key.positions.count==points.count else { return nil }
            if let i=(0..<prefix).first(where:{ key.positions[$0] != points[$0].position }) { prefix=i }
        }
        let first=points[prefix].ref.shape
        guard first>0 else { return nil }
        let sleeve=VectorArt(shapes:Array(ink.shapes[..<first]))
        let rest=PointEditing.points(in:sleeve).map(\.position)
        guard !rest.isEmpty,track.keys.allSatisfy({ $0.positions.starts(with:rest) }),
              (arm.smartShapes ?? []).allSatisfy({ curve in
                  curve.stops.allSatisfy { stop in stop.indices.allSatisfy(rest.indices.contains) }
              }) else { return nil }
        let inkTips=VectorArt(shapes:Array(ink.shapes[first...]))
        var motion=VectorPointAnimation(art:inkTips)
        motion.keys=track.keys.map { sample in
            var key=sample
            key.positions=Array(sample.positions.dropFirst(rest.count))
            return key
        }
        guard (try? motion.validate(for:inkTips)) != nil else { return nil }
        var tips=arm
        tips.id=UUID()
        tips.name += first==pinned ? " · 五指" : " · 手掌与五指"
        tips.art=inkTips
        tips.tags=["director:cast-fingers:"+source.uuidString]
        tips.pointAnimation=motion
        tips.smartShapes=nil
        // Unpinned palm contours need the same wrist blend and grid
        // bounds as the source arm. Only a digit-only copy is rigid.
        if first==pinned { tips.weightOverrides=nil }
        arm.art=sleeve
        arm.pointAnimation=nil
        arm.smartShapes=arm.smartShapes?.map { curve in
            SmartShapeTrack(driver:curve.driver,topology:sleeve.pointTopology,stops:curve.stops)
        }
        return tips
    }

    static func installPavingShadows(_ rig:Rig,actor:Int,parts:[DirectorPart],angles:[DirectorBoard.ActorView:[DirectorPart]],
                                     look:DirectorBoard.OriginalLook,cuts:[Range<Int>],
                                     locations:[String],sets:[String:DirectorScenery],in p:inout Project) throws {
        let clock=p.frameClock
        guard look.key == .upperLeft || look.key == .upperRight,
              let total=clock.count(seconds:p.duration),cuts.first?.lowerBound==0,cuts.last?.upperBound==total,
              locations.count==cuts.count,cuts.allSatisfy({ !$0.isEmpty }),
              zip(cuts,cuts.dropFirst()).allSatisfy({ $0.upperBound==$1.lowerBound }) else { return }

        // A parallel light over a level floor keeps every grounded point fixed.
        // Factor [1 -dx; 0 -dy] into rotation, signed scale, rotation. Both
        // groups turn around the same world-space baseline. Deform first,
        // project last, even when the character is mirrored or leaning.
        let slope=DirectorSetDrawing.groundSlope
        let dx=look.key == .upperLeft ? slope.x : -slope.x
        let dy=slope.y
        let sum=atan2(dx,1-dy),difference=atan2(-dx,1+dy)
        let plus=hypot(1-dy,dx),minus=hypot(1+dy,dx)
        let density=look.style == .comic ? 0.76 : look.style == .ink ? 0.51 : 0.66
        let tint=HexColor.mix(look.shadow,"#0C1222",0.40)
        try Task.checkCancellation()
        guard p.layers.indices.contains(rig.base),p.layers.indices.contains(rig.shadow) else { return }
        let base=p.layers[rig.base],ambient=p.layers[rig.shadow]
        let owner="director:cast-owner:"+base.id.uuidString
        guard base.parentID==nil,base.tags.contains("director:drawn-rig"),base.tags.contains(DirectorFigure.Wave.tag),
              ambient.parentID==nil,ambient.pivot == .zero,
              !p.layers.contains(where:{ $0.tags.contains(owner) }) else { return }
        let floor=ambient.anim.y.value(at:0)
        guard floor.isFinite,floor>0,floor<p.canvasHeight,
              ambient.anim.y.keys.allSatisfy({ abs($0.value-floor)<0.001 }) else { return }
        let tones=sets.compactMapValues { scene -> Double? in
            guard let slab=pavingSurface(scene,floor:floor) else { return nil }
            return density*slab.opacity*(1-0.26*slab.wet)
        }
        guard locations.contains(where:{ (tones[$0] ?? 0)>0 }) else { return }
        let origin=Vec2(0,floor),order=ambient.order-5
        var cast=Layer(name:"地面投影 · "+base.name,kind:.group,order:order,pivot:origin,
                       bounds:base.bounds,tags:[LinkedScene.stackTag,owner])
        var axis=Layer(name:"投影方向 · "+base.name,kind:.group,order:order,pivot:origin,
                       bounds:base.bounds,tags:[LinkedScene.stackTag])
        cast.isolatedGroup=true
        cast.anim.rotation.setKey(time:0,value:(sum+difference)*0.5*Angle.rad2deg)
        cast.anim.scaleX.setKey(time:0,value:(plus+minus)*0.5)
        cast.anim.scaleY.setKey(time:0,value:(plus-minus)*0.5)
        axis.anim.rotation.setKey(time:0,value:(sum-difference)*0.5*Angle.rad2deg)
        axis.parentID=cast.id
        cast.childIDs=[axis.id]
        cast.holdOpacityShutter=true
        for (i,cut) in cuts.enumerated() {
            cast.anim.opacity.setKey(time:clock.seconds(cut.lowerBound),value:tones[locations[i]] ?? 0,easing:.segmentStep)
        }
        // Mask the composited silhouette once. The darks of crossing
        // arms, hair and coat must never stack at the seams.
        let region=Rect(minX:-260,minY:floor,maxX:2180,maxY:min(1170,floor+235))
        let falloff=Gradient.ramp([(0,"#FFFFFFFF"),(0.36,"#FFFFFFD8"),(0.72,"#FFFFFF87"),(1,"#FFFFFF00")])
        let wash=VectorShape(fillHex:"#FFFFFF",commands:Shapes.rect(region),gradient:falloff)
        var fade=vector("投影衰减 · "+base.name,[wash],order)
        fade.visible=false
        fade.tags=["director:cast-fade"]
        cast.installMaskStack([MaskStencil(source:fade.id)])

        let viewTag="director:angle-owner:"+base.id.uuidString
        let views=[base]+p.layers.filter { $0.tags.contains(viewTag) }
        var images=[Layer]()
        for view in views {
            try Task.checkCancellation()
            let drawing = view.id==base.id ? parts : angles.first { item in
                item.key.actor==actor && view.tags.contains("director:angle:"+item.key.angle.rawValue)
            }?.value
            guard view.parentID==nil,let drawing,
                  let head=drawing.first(where:{ $0.joint=="头" }),head.portrait?.figure != nil else { return }
            let children=view.childIDs.compactMap { p.layer($0) }
            var pose=pavingPose(view,parent:axis.id,name:"投影姿态",tag:"director:cast-view")
            let required:Set<String> = ["头","近腿","远腿","近臂","远臂","躯干"]
            guard required.isSubset(of:drawing.map(\.joint)) else { return }
            for part in drawing {
                guard let source=children.first(where:{ $0.name==view.name+" · "+part.joint }),
                      source.parentID==view.id,source.kind == .vector,source.maskStencils.isEmpty,
                      !source.boundBoneIDs.isEmpty,let art=source.art else { return }
                // The limbs keep their original mesh bounds, hinge corrections
                // and finger curves. No new bones or sampled pose keys.
                var image=source
                image.id=UUID()
                image.name="影形 · "+source.name
                image.parentID=pose.id
                image.childIDs=[]
                image.tags=["director:cast-of:"+source.id.uuidString]
                var shapes=art.shapes.map { original in
                    var solid=VectorShape(fillHex:tint,commands:original.commands)
                    solid.pointRig=original.pointRig
                    return solid
                }
                if part.joint=="头" {
                    // The rigid head needs no eye, lip or expression keys.
                    // Separate the moving locks to avoid leaving a second
                    // frozen fringe behind them when they sway.
                    guard art==part.art,source.boundBoneIDs.count==1 else { return }
                    image.pointAnimation=nil
                    if let hair=part.hair,let locks=lockPlate(hair,head:source,tint:tint),let strands=locks.art {
                        let slots=Set(hair.compactMap { $0.slots(in:art) }.joined())
                        shapes=shapes.indices.compactMap { slots.contains($0) ? nil : shapes[$0] }
                        var moving=image
                        moving.id=UUID()
                        moving.name="影形 · "+source.name+" · 发束"
                        moving.tags=["director:cast-locks"]
                        moving.art=strands
                        moving.pointAnimation=locks.pointAnimation
                        pose.childIDs.append(moving.id)
                        images.append(moving)
                    }
                }
                image.art=VectorArt(shapes:shapes)
                if source.tags.contains(fingerTag),let fingers=castFingers(&image,source:source.id) {
                    pose.childIDs.append(fingers.id)
                    images.append(fingers)
                }
                pose.childIDs.append(image.id)
                images.append(image)
            }
            axis.childIDs.append(pose.id)
            images.append(pose)
        }
        var candidate=p
        candidate.layers += [fade,cast,axis]+images
        do { try ProjectFile.validate(candidate) }
        catch is CancellationError { throw CancellationError() }
        catch { return }
        p=candidate
    }

    static func installPavingReflections(_ rigs:[Rig],look:DirectorBoard.OriginalLook,cuts:[Range<Int>],
                                         locations:[String],sets:[String:DirectorScenery],in p:inout Project) throws {
        let clock=p.frameClock
        guard let total=clock.count(seconds:p.duration),cuts.first?.lowerBound==0,cuts.last?.upperBound==total,
              locations.count==cuts.count,cuts.allSatisfy({ !$0.isEmpty }),
              zip(cuts,cuts.dropFirst()).allSatisfy({ $0.upperBound==$1.lowerBound }),
              sets.values.contains(where:{ $0.pieces.contains(where:{ $0.pavingWetness != nil }) }) else { return }
        for rig in rigs {
            try Task.checkCancellation()
            guard p.layers.indices.contains(rig.base),p.layers.indices.contains(rig.shadow) else { continue }
            let base=p.layers[rig.base],ambient=p.layers[rig.shadow]
            let owner="director:paving-owner:"+base.id.uuidString
            guard base.tags.contains("director:drawn-rig"),base.parentID==nil,
                  ambient.parentID==nil,ambient.pivot == .zero,
                  !p.layers.contains(where:{ $0.tags.contains(owner) }) else { continue }
            let floor=ambient.anim.y.value(at:0)
            guard floor.isFinite,floor>0,floor<p.canvasHeight,
                  ambient.anim.y.keys.allSatisfy({ abs($0.value-floor)<0.001 }) else { continue }
            let responses=sets.compactMapValues { scene -> (strength:Double,rain:Bool)? in
                guard let slab=pavingSurface(scene,floor:floor) else { return nil }
                return (slab.wet*slab.opacity,slab.rain)
            }
            let surfaces=locations.map { responses[$0] ?? (strength:0,rain:false) }
            guard surfaces.contains(where:{ $0.strength>0 }) else { continue }
            let order=ambient.order-12
            var mirror=Layer(name:"地面积水 · "+base.name,kind:.group,order:order,pivot:Vec2(0,floor),
                             bounds:base.bounds,tags:[LinkedScene.stackTag,owner])
            mirror.anim.scaleY.setKey(time:0,value:-1)
            mirror.holdOpacityShutter=true
            for (i,cut) in cuts.enumerated() {
                let amount=surfaces[i].strength
                mirror.anim.opacity.setKey(time:clock.seconds(cut.lowerBound),value:0.58*amount,easing:.segmentStep)
            }
            let rectangle=Rect(minX:-260,minY:floor,maxX:2180,maxY:floor+216)
            let falloff=Gradient.ramp([(0,"#FFFFFFFF"),(0.12,"#FFFFFFD4"),(0.38,"#FFFFFF82"),
                                      (0.71,"#FFFFFF34"),(1,"#FFFFFF00")])
            let wash=VectorShape(fillHex:"#FFFFFF",commands:Shapes.rect(rectangle),gradient:falloff)
            var fade=vector("湿地衰减 · "+base.name,[wash],order)
            fade.visible=false
            fade.tags=["director:paving-fade"]
            let gaps=try surfaceBreaks(base.name,order:order,floor:floor,cuts:cuts,surfaces:surfaces,clock:clock)
            let masks=[MaskStencil(source:fade.id),MaskStencil(source:gaps.id,operation:.subtract)]
            func tint(_ source:String) -> String {
                let ink=HexColor.mix(source,look.air,0.18)
                let shade=HexColor.parse(HexColor.mix(ink,look.shadow,0.23))
                return HexColor.format(r:shade.r,g:shade.g,b:shade.b,a:HexColor.parse(source).a)
            }
            let viewTag="director:angle-owner:"+base.id.uuidString
            let views=[base]+p.layers.filter { $0.tags.contains(viewTag) }
            var images=[Layer]()
            for view in views where view.parentID==nil {
                let children=view.childIDs.compactMap { p.layer($0) }
                var group=pavingPose(view,parent:mirror.id,name:"水中姿态",tag:"director:paving-view")
                var legs=[Layer]()
                for label in ["远腿","近腿"] {
                    guard let leg=children.first(where:{ $0.name==view.name+" · "+label }),
                          leg.parentID==view.id,leg.kind == .vector,leg.maskStencils.isEmpty,
                          leg.boundBoneIDs.count==3,leg.bindingMode == .smooth,
                          p.bone(leg.boundBoneIDs.last)?.tags.contains("director:foot")==true,
                          var art=leg.art else { continue }
                    // Share the three bone IDs, painted skin weights and knee
                    // correction. The group outside the pose reflects the
                    // fully posed outline. A rising heel leaves a real gap.
                    var image=leg
                    image.name="倒影 · "+leg.name
                    image.id=UUID()
                    image.parentID=group.id
                    image.childIDs=[]
                    image.tags=["director:paving-reflection","director:mirror-of:"+leg.id.uuidString]
                    for i in art.shapes.indices {
                        var shape=art.shapes[i]
                        shape.fillHex=tint(shape.fillHex)
                        shape.strokeHex=shape.strokeHex.map(tint)
                        shape.gradient=nil
                        art.shapes[i]=shape
                    }
                    image.art=art
                    image.installMaskStack(masks)
                    group.childIDs.append(image.id)
                    legs.append(image)
                }
                guard legs.count==2 else { continue }
                mirror.childIDs.append(group.id)
                images.append(group)
                images+=legs
            }
            guard !images.isEmpty else { continue }
            var candidate=p
            candidate.layers += [fade,gaps,mirror]+images
            do { try ProjectFile.validate(candidate) }
            catch is CancellationError { throw CancellationError() }
            catch { continue }
            p=candidate
        }
    }
}

// Cloud strokes in local coordinates. u runs along the shelf (0...1000),
// a rises from its base in percent of bank height. A shared warp keeps
// coincident edges registered through changes in scale, shear and motion.
private extension DirectorSetDrawing {
    enum Clouds:String,Decodable {
        case cumulus,storm,veil,clear
        static let profiles:[(Clouds,[String])]=[Clouds.cumulus,.storm,.veil].map {
            ($0,Array(repeating:"MLLLZ",count:5)+CloudBank.banks($0).flatMap(\.topology))
        }
        // Body and sunward edge must both fit the reusable prop grammar
        // (36 edges). When the nearest bank is too complex, sample the
        // next pair together, in both the still and the animation.
        var mirrorPair:ClosedRange<Int>? {
            let banks=CloudBank.banks(self)
            for i in banks.indices.reversed() {
                let bank=banks[i]
                if bank.body.edges.count<=36,bank.front.edges.count<=36 {
                    let body=5+i*4+1
                    return body...(body+1)
                }
            }
            return nil
        }
        static func match(_ topology:[String]) -> Clouds? {
            profiles.first { topology.starts(with:$0.1) }?.0
        }
    }

    struct CloudStroke {
        enum Edge {
            case l(Int,Int)
            case q(Int,Int,Int,Int)
            case c(Int,Int,Int,Int,Int,Int)
        }
        let x,y:Int
        let edges:[Edge]
        init(_ x:Int,_ y:Int,_ edges:Edge...) { self.x=x; self.y=y; self.edges=edges }
        func visit(_ body:(Int,Int)->Void) {
            body(x,y)
            for edge in edges {
                switch edge {
                case let .l(a,b): body(a,b)
                case let .q(a,b,c,d): body(a,b);body(c,d)
                case let .c(a,b,c,d,e,f): body(a,b);body(c,d);body(e,f)
                }
            }
        }
        func line(_ p:(Int,Int)->String) -> String {
            var d=p(x,y)
            for edge in edges {
                switch edge {
                case let .l(a,b): d+=" L "+p(a,b)
                case let .q(a,b,c,e): d+=" Q "+p(a,b)+" "+p(c,e)
                case let .c(a,b,c,e,f,g): d+=" C "+p(a,b)+" "+p(c,e)+" "+p(f,g)
                }
            }
            return d
        }
        var topology:String {
            var s="M"
            for edge in edges {
                switch edge {
                case .l: s+="L"
                case .q: s+="Q"
                case .c: s+="C"
                }
            }
            return s+"Z"
        }
    }

    struct CloudBank {
        let trail,body,front,back:CloudStroke
        var topology:[String] { [trail,body,front,back].map(\.topology) }

        // Long broken strokes recede into the haze. Keep clear air between
        // the two ribbons and catch the light on only part of each turn.
        static let feather=CloudBank(
            trail:.init(260,-8,.q(462,-4,525,2),.l(508,-3),.q(582,3,571,-2),.l(895,22),
                        .q(690,-1,600,-3),.l(636,-5),.l(490,-7),.q(455,-12,260,-8)),
            body:.init(-50,9,.q(130,17,289,41),.l(263,34),.q(376,43,405,53),.l(383,46),
                       .q(499,70,606,71),.l(543,65),.c(658,62,848,98,1050,102),
                       .q(863,83,772,61),.l(804,62),.l(629,45),.l(689,46),
                       .q(587,28,426,25),.l(489,31),.l(220,16),.l(286,17),.q(170,8,-50,9)),
            front:.init(210,22,.q(362,32,532,55),.l(484,46),.q(635,63,817,82),
                        .l(663,58),.l(727,61),.l(530,42),.l(569,42),.q(445,28,210,22)),
            back:.init(46,55,.q(312,82,398,94),.l(351,84),.l(628,111),.q(409,85,334,73),
                       .l(359,79),.q(241,63,46,55)))

        static let fragments=CloudBank(
            trail:.init(-6,12,.l(123,22),.q(177,32,231,27),.l(180,23),.l(320,20),.l(140,16),.l(145,12)),
            body:.init(210,40,.q(318,45,363,60),.l(357,55),.q(377,59,392,75),.q(406,91,448,84),
                       .q(461,107,507,95),.q(541,97,557,82),.l(559,86),.q(568,78,590,74),
                       .q(655,81,678,66),.q(710,74,718,61),.l(842,55),.l(742,47),.l(769,43),
                       .q(653,50,573,35),.l(612,42),.l(494,36),.q(445,21,367,29),.l(405,35)),
            front:.init(461,88,.q(486,104,524,90),.l(510,90),.q(543,88,579,74),.l(555,76),
                        .q(518,61,461,68),.q(411,53,342,51),.l(435,73),.l(424,77)),
            back:.init(449,12,.l(575,20),.q(596,32,642,20),.q(694,34,738,23),
                       .l(729,25),.q(764,21,818,24),.l(995,15),.l(771,15),.l(814,11),.l(662,12),.l(689,10)))

        // Smaller shoulders gather around the crown, followed by a long
        // low tail. The two facets share portions of the outer silhouette.
        static let tower=CloudBank(
            trail:.init(546,-7,.q(590,-8,638,-4),.q(646,1,670,-2),.q(708,7,730,-1),
                        .q(761,1,755,-3),.l(880,-4),.l(806,-6),.l(830,-8),
                        .q(742,-6,710,-11),.l(722,-8),.l(648,-12),.l(666,-8)),
            body:.init(-24,3,.l(101,11),.q(113,19,171,17),.q(167,25,210,25),
                       .c(201,39,270,55,334,48),.q(321,54,346,56),.q(349,68,397,66),
                       .q(384,74,410,76),.q(409,82,423,83),.q(423,92,463,94),.q(479,106,527,100),
                        .q(525,102,538,101),.q(575,102,588,94),.q(635,94,630,82),
                       .q(654,83,664,78),.q(687,78,694,70),.q(728,65,710,51),.q(732,56,734,49),.q(754,51,763,43),
                        .q(783,45,784,40),.q(812,40,803,31),
                       .q(816,30,814,27),.q(870,32,878,18),.q(927,20,941,11),.l(1012,8),
                       .l(943,4),.l(966,3),.q(859,6,827,0),.l(846,3),.q(764,-6,663,2),
                       .l(703,3),.l(549,7),.q(469,-3,414,3),.l(428,5),.l(147,1),.l(220,5)),
            front:.init(410,76,.q(409,82,423,83),.q(423,92,463,94),.q(479,106,527,100),
                        .q(525,102,538,101),.q(575,102,588,94),.q(635,94,630,82),
                        .q(654,83,664,78),.q(687,78,694,70),.q(728,65,710,51),.q(732,56,734,49),.q(754,51,763,43),
                        .q(783,45,784,40),.q(812,40,803,31),
                        .q(816,30,814,27),.q(870,32,878,18),.q(844,24,810,21),
                        .q(767,18,751,24),.q(782,26,769,33),.q(747,32,733,36),
                        .q(667,28,628,38),.q(655,38,658,48),.q(595,51,607,59),
                        .q(584,62,572,61),.q(573,68,553,73),.q(563,70,582,72),
                        .q(590,70,603,75),.q(596,81,578,80),.l(582,82),.q(559,86,547,84),
                        .q(546,88,536,87),.q(532,91,514,90),.l(521,92),.q(504,95,490,90),
                        .q(478,91,473,86),.q(450,87,440,81)),
            back:.init(126,12,.q(182,16,206,13),.q(259,11,277,22),
                       .q(283,32,332,28),.q(361,47,412,39),.q(405,55,468,51),
                       .c(480,67,553,52,546,41),.q(596,39,576,30),.q(648,26,617,18),
                       .q(571,24,513,16),.l(535,20),.q(475,26,404,17),.l(428,21),
                       .q(338,10,276,14),.l(296,11)))

        static let roll=CloudBank(
            trail:.init(651,68,.q(689,71,697,78),.q(711,86,738,80),.q(777,91,791,77),
                        .q(823,79,835,72),.l(919,73),.l(862,70),.q(748,72,746,65),.l(770,69)),
            body:.init(-50,11,.q(38,20,76,42),.q(74,55,107,55),.q(131,75,161,64),
                       .c(160,102,261,111,297,85),.q(319,93,333,79),.q(372,80,381,63),
                       .q(409,73,436,59),.q(439,66,460,65),.q(478,75,503,65),
                        .q(538,64,541,49),.q(548,53,554,50),.q(577,51,575,43),.q(591,45,593,35),
                       .q(618,46,644,37),.q(651,27,679,29),.l(670,30),.q(700,29,707,36),.q(717,39,738,31),
                       .q(745,35,757,32),.q(802,33,815,22),.q(853,26,856,16),
                       .l(1043,8),.l(829,6),.l(900,2),.l(703,7),.q(673,-3,559,2),
                       .l(593,5),.q(490,5,454,0),.l(467,3),.l(278,1),.l(354,6),.q(87,5,-50,11)),
            front:.init(381,63,.q(409,73,436,59),.q(439,66,460,65),.q(478,75,503,65),
                        .q(538,64,541,49),.q(548,53,554,50),.q(577,51,575,43),.q(591,45,593,35),
                        .q(618,46,644,37),.q(651,27,679,29),.l(670,30),.q(700,29,707,36),.q(717,39,738,31),
                        .q(745,35,757,32),.q(802,33,815,22),.q(729,25,719,20),
                        .q(706,26,672,21),.l(683,23),.q(613,16,568,18),.l(583,21),.q(564,19,560,24),.q(552,22,540,30),
                        .q(513,36,495,30),.l(505,34),.q(497,39,478,40),.q(522,48,494,53),.q(483,54,463,51),.q(455,46,424,47),.q(437,57,381,63)),
            back:.init(27,23,.q(101,37,153,32),.q(140,46,195,45),.q(218,73,265,60),
                       .q(308,71,319,48),.q(346,49,362,31),.q(401,42,431,26),
                       .q(459,28,484,19),.q(414,24,302,15),.l(353,21),.l(254,21),
                       .q(195,12,113,14),.l(161,21)))

        // A rain ceiling is read from below. Cut ragged losses out of
        // the lower edge and leave room for the warm horizon to show.
        static let squall=CloudBank(
            trail:.init(222,-15,.q(398,-11,436,-3),.l(430,-7),.q(464,-1,488,-3),
                        .q(493,3,539,4),.l(520,0),.q(554,5,582,1),.q(635,3,738,12),
                        .q(668,1,614,2),.q(621,0,593,0),.q(608,-5,578,-4),.l(611,-6),.q(580,-11,532,-9),.l(552,-7),
                        .q(489,-12,419,-11),.l(438,-10)),
            body:.init(-40,7,.l(-24,89),.q(190,120,376,98),.l(362,99),.q(570,94,625,75),
                       .q(697,77,747,60),.l(715,62),.q(750,55,805,54),.q(856,44,1003,40),
                       .l(905,36),.q(877,33,839,34),.l(867,32),
                        .q(826,33,809,30),.l(816,32),.q(775,32,773,29),.q(766,26,733,27),.q(739,21,677,24),
                       .l(689,23),.q(687,20,660,21),.q(649,17,633,20),.l(640,21),
                        .q(627,19,606,20),.q(600,16,590,17),.q(577,11,555,14),.q(515,5,489,11),
                       .l(520,15),.q(471,9,413,11),.q(405,8,379,9),.l(387,8),.q(373,4,342,6),.l(368,9),
                       .q(334,9,308,5),.q(305,1,291,3),.q(282,0,253,2),.l(262,3),.q(250,3,239,0),.q(207,-5,195,-1),.q(176,-3,151,1),.l(192,4),.q(95,1,-40,7)),
            front:.init(1003,40,.l(905,36),.q(877,33,839,34),.l(867,32),
                        .q(826,33,809,30),.l(816,32),.q(775,32,773,29),.q(766,26,733,27),
                        .q(739,21,677,24),.l(689,23),.q(653,18,606,20),.q(575,11,555,14),
                        .q(515,5,489,11),.l(520,15),.q(531,16,533,18),.q(548,17,557,21),.q(560,19,572,21),.l(569,20),.q(588,20,601,25),
                        .q(612,24,636,26),.l(626,27),.q(661,31,730,31),.l(707,33),
                        .q(818,35,886,40),.l(854,37)),
            back:.init(-24,21,.l(-12,76),.q(201,94,365,74),.q(430,77,507,58),.l(486,59),
                       .q(548,51,597,53),.l(584,51),.q(658,43,757,45),.q(670,42,648,43),.l(665,41),.q(581,38,547,43),.l(588,39),.q(551,34,498,37),
                       .l(512,38),.q(495,37,489,34),.q(479,32,468,34),.q(457,30,432,32),
                       .q(427,28,409,29),.q(407,25,386,28),.l(401,31),.q(357,23,311,27),
                       .q(307,23,278,24),.l(286,23),.q(272,19,250,22),.q(232,17,212,20),.l(214,19),.q(201,17,168,22),.l(194,26),.q(146,24,77,15)))

        static func banks(_ kind:Clouds) -> [CloudBank] {
            switch kind {
            case .cumulus: return [.feather,.fragments,.roll,.tower]
            case .storm: return [.feather,.fragments,.roll,.squall]
            case .veil: return [.feather,.fragments,.feather,.feather]
            case .clear: return []
            }
        }
    }
}

extension DirectorPropDrawing {
    /// The plate already carries this fixed object. Adapt its own contours
    /// to the prop archive's local coordinates without a second commission.
    /// Keep separate art for interactions, cutouts and ambiguous locations.
    static func fixedLandmark(_ name:String,board:DirectorBoard,brief:String,
                              sets:[String:DirectorScenery]) -> DirectorPropDrawing? {
        guard board.originalLook?.style != nil,!sets.isEmpty,
              let places=try? FilmAgentStory.locations(brief,board:board),
              places.count==board.shots.count else { return nil }
        let shots=board.shots.indices.filter { board.shots[$0].prop==name }
        guard let first=shots.first,let scene=sets[places[first]],scene.showsLandmark(name),
              shots.allSatisfy({ i in
                  let shot=board.shots[i]
                  return places[i]==places[first] && shot.carry==nil && shot.handoff==nil &&
                      shot.moves.allSatisfy { ["静候","表情","点头","摇头","挥手","鞠躬"].contains($0) }
              }),
              let item=scene.pieces.first(where:{ $0.name==scene.landmark }),
              item.cutouts?.isEmpty != false,item.motion==nil,(4...48).contains(item.paths.count) else { return nil }
        let bounds=DirectorPart("",0,0,item.paths.joined(separator:"\n")).art.bounds
        guard !bounds.isEmpty else { return nil }
        let scale=448/max(bounds.width,bounds.height)
        var contours=[String]()
        for path in item.paths {
            var words=path.split(separator:" ").map(String.init)
            var x=true
            for index in words.indices.dropFirst() {
                guard let coordinate=Int(words[index]) else { continue }
                let origin=x ? bounds.center.x : bounds.center.y
                words[index]=String(Int(((Double(coordinate)-origin)*scale).rounded()))
                x.toggle()
            }
            contours.append(words.joined(separator:" "))
        }
        let drawing=DirectorPropDrawing(paths:contours)
        guard (try? drawing.checkedArt(requireVolume:true)) != nil else { return nil }
        return drawing
    }
}
