import Foundation

/// Local, deterministic directing is a distinct path, not a claim that a model responded.
/// The short-film character rig and DirectorStage remain editable in the project after export.
enum FilmAgentStory {
    struct Script {
        var board: DirectorBoard
        var sources: [DirectorStage.Source]
        var scenic = false
    }

    static func length(_ request: DirectorRequest) -> Int {
        let text = request.brief.lowercased()
        if let range = text.range(of: #"[零一二两三四五六七八九十]{1,3}(?=\s*秒)"#, options: .regularExpression) {
            let value = String(text[range]).replacingOccurrences(of:"两",with:"二")
            let digits = Array("零一二三四五六七八九")
            let fields = value.components(separatedBy:"十")
            func digit(_ part:String, empty:Int) -> Int? {
                if part.isEmpty { return empty }
                guard part.count == 1, let first = part.first else { return nil }
                return digits.firstIndex(of:first)
            }
            if fields.count == 2, let a = digit(fields[0],empty:1), let b = digit(fields[1],empty:0) {
                return min(30,max(6,10*a+b))
            }
            if let n = digit(value,empty:0) { return max(6,n) }
        }
        return min(30,max(6,DirectorRequest.length(text,fallback:request.seconds)))
    }

    /// A scenic request does not need a model inventing an actor. The storyboard
    /// schema intentionally requires a cast for character-driven films.
    static func requestsEmptyStage(_ brief:String) -> Bool {
        let text = brief.lowercased()
        return ["空镜","无人风景","不要角色","不要人物","仅镜头","只推镜头","只做运镜","无人物","不加人物",
                "no characters","no people","camera only","pan only"].contains(where:text.contains)
    }

    static func muted(_ brief:String) -> Bool {
        let s = brief.lowercased()
        return ["无声","静音","不要声音","没有声音","silent film","without audio","no sound"].contains(where:s.contains)
    }

    static func music(_ brief:String) -> Bool {
        !muted(brief) && !["不要配乐","不要背景音乐","不加配乐","不加音乐","无配乐","no music","without music"].contains(where:brief.lowercased().contains)
    }

    /// Only the user's explicitly marked line is synthesized. Never turn model output
    /// into a remote billing instruction or implicitly send it to a speech provider.
    static func narration(_ brief:String) throws -> String? {
        guard !muted(brief) else { return nil }
        let pattern = #"(?:旁白|配音|narration)\s*[:：]\s*(?:「([^」]+)」|“([^”]+)”|"([^"]+)"|([^\n；;]+))"#
        guard let expression = try? NSRegularExpression(pattern:pattern,options:[.caseInsensitive]),
              let match = expression.firstMatch(in:brief,range:NSRange(brief.startIndex...,in:brief)) else { return nil }
        if brief.contains("小米配音") || brief.lowercased().contains("mimo") {
            throw DirectionFailure("小米配音需单独确认，未发出配音请求。请先生成画面，或改用「旁白：…」在本机朗读。")
        }
        for i in 1..<match.numberOfRanges {
            guard let r = Range(match.range(at:i),in:brief) else { continue }
            let line = brief[r].trimmingCharacters(in:.whitespacesAndNewlines)
            guard !line.isEmpty, line.count <= 110, line.utf8.count <= 660 else {
                throw DirectionFailure("请将旁白缩短到 110 字以内。")
            }
            return line
        }
        return nil
    }

    static func setting(_ text:String) -> String {
        if let scene = SceneComposer.theme(matching:text) { return scene.name }
        if ["雨","rain"].contains(where:text.contains) { return "雨夜街道" }
        if ["雪","snow"].contains(where:text.contains) { return "雪原" }
        if ["海","beach"].contains(where:text.contains) { return "海边日落" }
        if ["夜","月","night","moon"].contains(where:text.contains) { return "月夜山谷" }
        if ["晨","雾","fog"].contains(where:text.contains) { return "晨雾松岭" }
        return "暮色竹林"
    }

    static func cast(_ brief:String) -> [String] {
        let text = brief.lowercased().replacingOccurrences(of:"熊猫",with:"").replacingOccurrences(of:"猫头鹰",with:"")
        let aliases:[(String,[String])] = [
            ("小狐狸",["狐狸","小狐","fox"]), ("小兔",["兔","rabbit","bunny"]),
            ("小猫",["猫","kitten","cat"]), ("机器人",["机器人","robot"])
        ]
        var names:[(String,String.Index)] = []
        for (name, words) in aliases {
            let hits = words.compactMap { word -> String.Index? in
                let pattern = word.allSatisfy(\.isASCII) ? #"\b"# + word + #"s?\b"# : word
                guard let r = text.range(of:pattern,options:.regularExpression) else { return nil }
                let left = String(text[..<r.lowerBound].suffix(8))
                guard left.range(of:#"(不要|不是|别用|禁止|不画|不要用|不需要|no |not )小?$"#,options:.regularExpression) == nil else { return nil }
                return r.lowerBound
            }
            if let first = hits.min() { names.append((name,first)) }
        }
        return names.sorted { $0.1 < $1.1 }.map(\.0)
    }

    static func local(_ brief:String, actorIDs:[UUID], hasBackdrop:Bool) throws -> Script {
        let s = brief.lowercased()
        let legend = DirectorRequest.legend(s)
        if legend {
            guard actorIDs.count <= 2 else { throw DirectionFailure("武松与猛虎需要两位演员，请至多放入两份角色素材。") }
            let sources = (0..<2).map { i -> DirectorStage.Source in
                if actorIDs.indices.contains(i) { return .branch(actorIDs[i]) }
                return .drawing(i == 0 ? DirectorArt.hero : DirectorArt.tiger)
            }
            var board = DirectorBoard.legend
            board.setting = setting(s)
            return Script(board:board, sources:sources)
        }

        let known = actorIDs.isEmpty && requestsEmptyStage(brief) ? [] : cast(brief)
        let n = max(known.count,actorIDs.count)
        guard n <= 3 else { throw DirectionFailure("这一版最多三位演员，请减少角色后重试。") }
        let scenic = n == 0
        let title = setting(s)
        if scenic && !hasBackdrop {
            let landscape = ["空镜","风景","场景漫游","无人","景色","风光","延时摄影","landscape","scenery","timelapse"].contains(where:s.contains)
            guard landscape || requestsEmptyStage(brief) else {
                throw DirectionFailure("本地能让小狐狸、小猫、兔子、机器人或你上传的角色动起来。要按自由故事绘制其他人物，请在设置里选云端模型。")
            }
        }
        let names = (0..<n).map { known.indices.contains($0) ? known[$0] : "角色 \($0+1)" }
        let roles = names.enumerated().map { i, name in
            DirectorBoard.Role(name:name,design:actorIDs.indices.contains(i) ? "本机素材" : "侧面分层原画")
        }
        let sources = names.enumerated().map { i, name -> DirectorStage.Source in
            if actorIDs.indices.contains(i) { return .branch(actorIDs[i]) }
            let parts = FilmAgentArt.character(name)
            return .drawing(i == 0 ? parts : parts.map { $0.lookingLeft() })
        }
        let end:[Int] = n == 1 ? [63] : n == 2 ? [37,65] : n == 3 ? [25,50,75] : []
        let near:[Int] = n == 1 ? [44] : n == 2 ? [30,74] : n == 3 ? [21,50,79] : []
        let leap = ["跳","跃","飞起","jump","leap"].contains(where:s.contains)
        let fast = ["跑","追","奔","run","chase"].contains(where:s.contains)
        let prop = PropFactory.names.first { item in
            if let label = PropFactory.labels[item], s.contains(label) { return true }
            return s.range(of:#"\b"# + item + #"s?\b"#,options:.regularExpression) != nil
        } ?? (s.contains("星") ? "star" : nil)
        let lens = n > 1 ? "双人" : "主角"
        let shots:[DirectorBoard.Shot] = [
            .init(beat:scenic ? "远景初现" : "循光入画", lens:"全景",
                  moves:Array(repeating:"前行",count:n),end:near,weight:4),
            .init(beat:scenic ? "缓缓靠近" : "停步，发现微光", lens:scenic ? "推进" : lens,
                  moves:(0..<n).map { $0 == 0 && leap ? "蓄力" : "回望" },end:near,weight:2,prop:prop),
            .init(beat:scenic ? "光影掠过" : leap ? "纵身一跃" : fast ? "追向远方" : "再向前几步",lens:"推进",
                  moves:(0..<n).map { $0 == 0 && leap ? "扑跃" : "前行" },end:end,weight:fast ? 2 : 4,prop:prop),
            .init(beat:scenic ? "余韵" : "回身，目送",lens:"拉远",moves:Array(repeating:"回望",count:n),end:end,weight:3)
        ]
        let movie = names.first.map { $0 + " · " + (hasBackdrop ? "相遇" : title) } ?? (hasBackdrop ? "镜里时光" : title)
        let board = DirectorBoard(title:movie,setting:title,cast:roles,shots:shots)
        if !scenic { _ = try board.checked(brief:brief) }
        return Script(board:board,sources:sources,scenic:scenic)
    }

    /// A camera-only film is deliberately actor-free. A reference plate is inserted
    /// by the attachment transaction after this stage, never hidden behind scenery.
    static func scenic(_ board:DirectorBoard,seconds:Int,hasBackdrop:Bool) throws -> Project {
        var p = base(board,seconds:seconds,scenery:!hasBackdrop)
        let points:[(Double,Double,Double)] = [
            (960,540,1),(925,524,1.10),(1004,511,1.22),(1032,546,1.16),(960,540,1)
        ]
        let cuts = board.cuts(seconds)
        for i in cuts.indices {
            let t = Double(cuts[i].lowerBound)/24
            p.markers?.append(Marker(time:t,name:"\(i+1) · \(board.shots[i].beat)",colorHex:"#FAB956"))
        }
        for i in points.indices {
            let t = i == cuts.count ? p.duration : Double(cuts[i].lowerBound)/24
            p.camera.x.setKey(time:t,value:points[i].0)
            p.camera.y.setKey(time:t,value:points[i].1)
            p.camera.zoom.setKey(time:t,value:points[i].2)
        }
        try ProjectFile.validate(p)
        return p
    }

    static func base(_ board:DirectorBoard, seconds:Int, scenery:Bool) -> Project {
        var p = Project(name:board.title)
        p.canvasWidth = 1920; p.canvasHeight = 1080; p.fps = 24
        p.duration = Double(seconds); p.camera.useTrackCenter = true
        p.backgroundHex = "#192536"; p.transparentBackground = false; p.loop = false; p.markers = []
        if scenery { DirectorStage.scenery(board.setting,&p) }
        return p
    }
}

private enum FilmAgentArt {
    /// Side-on cutouts, feet at y=0. All parts remain normal named vector layers;
    /// the second and third actor mirror both the art and each articulation pivot.
    static func character(_ name:String) -> [DirectorPart] {
        let robot = name == "机器人", fox = name == "小狐狸", rabbit = name == "小兔"
        let fur = robot ? "A1BFD0" : fox ? "D96B32" : rabbit ? "EAD8BC" : "657F91"
        let light = robot ? "E3F5EF" : fox ? "FFAD55" : rabbit ? "FFF3DA" : "A4BCC6"
        let shade = robot ? "456677" : fox ? "923D2D" : rabbit ? "A78372" : "35475D"
        let scarf = robot ? "FFC059" : "E8543B"
        var parts:[DirectorPart] = []
        if !robot && !rabbit {
            parts.append(DirectorPart("尾",-48,-154, fox ? """
            58313A M-36 -159 Q-85 -106 -146 -177 Q-211 -257 -286 -216 Q-264 -77 -159 -70 Q-73 -52 -36 -142 Z
            D9592B M-43 -154 Q-93 -100 -149 -173 Q-189 -225 -279 -214 Q-227 -83 -150 -85 Q-74 -79 -43 -154 Z
            FAA442 M-97 -144 Q-128 -138 -159 -188 Q-211 -230 -281 -214 Q-196 -209 -163 -153 Q-130 -121 -97 -144 Z
            FFF0CF M-286 -216 Q-246 -238 -200 -211 L-212 -196 L-180 -184 L-194 -157 L-173 -141 L-222 -118 Q-266 -157 -286 -216 Z
            """ : """
            293E51 M-58 -146 C-194 -81 -255 -162 -213 -251 Q-201 -268 -183 -261 C-162 -248 -206 -190 -172 -164 Q-130 -135 -56 -176 Z
            7D9AAD M-70 -147 Q-240 -87 -207 -244 Q-197 -271 -184 -256 Q-211 -156 -136 -148 L-57 -168 Z
            F9DFC5 M-211 -251 Q-198 -272 -183 -261 Q-175 -251 -187 -226 L-216 -238 Z
            """))
        }
        parts.append(DirectorPart("远腿",19,-155,"""
        132B3D M-12 -177 L52 -174 L52 -37 Q116 -30 108 -2 L13 -2 L-17 -129 Z
        385069 M14 -157 L43 -151 L43 -41 L17 -36 Z
        9B704E M19 -31 Q84 -39 95 -13 L20 -12 Z
        """))
        parts.append(DirectorPart("远臂",40,-265,"""
        203D50 M25 -290 Q78 -302 81 -247 L93 -157 L56 -148 L18 -263 Z
        \(shade) M89 -176 Q123 -128 85 -118 Q60 -123 58 -163 Z
        """))
        parts.append(DirectorPart("躯干",0,-171,"""
        153345 M-61 -302 Q22 -354 72 -278 L90 -149 Q23 -103 -87 -135 L-66 -241 Z
        236070 M-57 -299 Q11 -331 60 -277 L81 -157 Q10 -126 -72 -147 L-49 -241 Z
        3A91A0 M-24 -303 Q30 -286 35 -173 L77 -163 L55 -283 Z
        A2DDCE M43 -281 L59 -265 L72 -184 L62 -191 Z
        132D3A M-96 -279 Q-68 -299 -41 -274 L-48 -168 L-119 -173 L-114 -258 Z
        9B422B M-105 -269 L-51 -270 L-52 -177 L-113 -182 Z
        DC8841 M-111 -266 L-59 -268 L-62 -225 L-112 -224 Z
        F9D483 M-89 -237 L-79 -237 L-80 -217 L-91 -217 Z
        A85529 M-62 -285 Q-35 -344 21 -277 L10 -271 Q-29 -322 -54 -264 Z
        153945 M15 -237 L53 -239 L56 -203 L24 -202 Z
        5EB1AA M21 -235 L53 -236 L48 -222 L30 -221 Z
        """))
        parts.append(DirectorPart("近腿",-24,-152,"""
        14283C M-58 -153 Q-32 -189 1 -152 L-4 -39 Q54 -36 53 -3 L-53 -2 L-63 -88 Z
        336178 M-53 -146 Q-27 -171 -5 -145 L-12 -42 L-48 -42 Z
        638B93 M-22 -77 L-16 -125 L-10 -138 L-12 -58 L-47 -55 Z
        A55D37 M-55 -49 L-9 -45 Q-6 -30 20 -30 Q41 -29 48 -13 L-50 -13 Z
        F6AF5B M-25 -35 Q38 -37 39 -17 L-10 -27 Z
        DB893C M-53 -55 L-8 -52 L-10 -41 L-53 -43 Z
        F8D98E M-45 -43 L-32 -43 L-34 -32 L-46 -32 Z
        """))
        let head:String
        if robot {
            head = """
            1C4153 M-100 -418 Q-87 -478 -3 -488 L97 -463 Q145 -445 145 -390 L133 -337 Q107 -284 42 -287 L-32 -293 Q-106 -302 -100 -418 Z
            9AC4C5 M-91 -417 Q-80 -473 -1 -477 L81 -458 Q118 -448 124 -416 L109 -335 Q88 -303 12 -303 Q-106 -292 -91 -417 Z
            E3FCF3 M-71 -443 Q-3 -504 107 -440 L94 -419 Q-48 -446 -71 -443 Z
            1C3C4A M24 -433 Q87 -440 139 -416 L136 -363 Q105 -318 21 -339 Q-3 -391 24 -433 Z
            0F2334 M43 -422 L124 -414 L126 -374 Q120 -343 42 -353 Q21 -387 43 -422 Z
            9FFCE7 M72 -401 Q90 -411 91 -388 Q93 -361 78 -365 Q65 -368 72 -401 Z
            F6E09A M111 -395 Q119 -401 120 -384 Q120 -366 111 -373 Z
            294C61 M-99 -408 L-42 -413 L-26 -375 L-47 -339 L-95 -349 Z
            F4AC4D M-85 -399 L-51 -401 L-42 -374 L-57 -355 L-92 -366 Z
            FFE09D M-67 -391 L-54 -389 L-57 -372 L-76 -375 Z
            405D71 M-55 -462 L-77 -529 L-68 -530 L-41 -462 Z
            F9A34F M-88 -528 Q-88 -552 -67 -545 Q-50 -528 -68 -519 Q-83 -514 -88 -528 Z
            """
        } else {
            let ears = rabbit ? """
            \(shade) M-75 -420 C-186 -606 -95 -638 -22 -437 Q-21 -439 15 -421 Z
            \(fur) M-26 -407 C-76 -630 35 -626 33 -430 Z
            F29C7E M-19 -414 C-43 -599 18 -578 19 -426 Z
            """ : """
            \(shade) M-84 -404 L-85 -505 Q-56 -513 11 -439 L74 -487 L91 -398 Z
            \(light) M-72 -411 L-77 -497 Q-38 -477 -7 -428 Z
            783C37 M-60 -433 L-67 -475 L-26 -442 Z
            \(fur) M38 -430 L75 -481 L85 -421 Z
            """
            head = ears + "\n" + """
            \(shade) M-79 -425 Q4 -478 90 -415 L118 -382 L152 -356 Q119 -283 9 -282 Q-99 -292 -108 -369 Z
            \(fur) M-77 -423 Q5 -467 83 -411 L122 -369 L143 -355 Q90 -310 45 -301 Q-69 -292 -98 -365 Z
            \(light) M-58 -425 Q12 -466 79 -414 Q26 -434 -26 -409 L-51 -358 Z
            FDEAC3 M-75 -344 Q-13 -344 9 -371 Q45 -372 78 -366 Q117 -350 144 -359 Q108 -290 30 -298 Q-51 -302 -75 -344 Z
            252638 M124 -362 Q142 -376 155 -359 L142 -344 Z
            392B32 M36 -389 Q59 -415 80 -391 L72 -368 Q45 -369 36 -389 Z
            121D30 M46 -388 Q52 -402 72 -389 L65 -373 L51 -374 Z
            FFF5D9 M52 -389 L59 -391 L61 -382 L53 -381 Z
            522D31 M35 -405 Q62 -429 85 -405 Q63 -415 35 -405 Z
            BD7045 M1 -359 L21 -356 L9 -347 L-9 -354 Z
            7E3A32 M81 -332 Q109 -319 133 -347 Q116 -317 81 -332 Z
            """
        }
        parts.append(DirectorPart("头",4,-312,head))
        parts.append(DirectorPart("衣带",-52,-297,"""
        862E2D M-58 -302 Q-142 -319 -197 -295 Q-156 -261 -98 -284 L-184 -235 Q-104 -206 -49 -289 Z
        \(scarf) M-47 -304 Q-109 -324 -183 -296 Q-130 -268 -58 -290 Z
        F79D54 M-59 -297 Q-119 -310 -182 -293 Q-133 -319 -59 -306 Z
        """))
        parts.append(DirectorPart("近臂",-27,-255,"""
        163344 M-61 -277 Q-26 -311 7 -275 L17 -178 L38 -148 L-19 -133 L-65 -219 Z
        287788 M-55 -269 Q-30 -294 1 -270 L8 -182 L-25 -171 L-56 -221 Z
        52AFB2 M-24 -282 Q-1 -250 1 -215 L7 -183 L-9 -181 L-16 -231 Z
        E3C178 M-30 -179 L14 -192 L19 -175 L-25 -162 Z
        \(fur) M-20 -157 L21 -172 Q51 -150 42 -127 Q23 -108 0 -124 Z
        \(light) M19 -164 Q48 -149 37 -136 L11 -152 Z
        """))
        parts.append(DirectorPart("围巾",4,-294,"""
        962D28 M-80 -317 Q-24 -290 75 -310 L68 -276 Q-12 -246 -91 -295 Z
        \(scarf) M-76 -318 Q14 -289 81 -312 L77 -295 Q-6 -265 -86 -303 Z
        FCBF66 M-61 -306 Q4 -290 76 -306 L70 -301 Q16 -283 -57 -301 Z
        """))
        return parts
    }
}
