import Foundation

/// The LLM specifies the construction of one head, in local coordinates.
/// The same measurements drive every view, even after a checkpoint reload.
struct DirectorPortrait: Codable, Equatable {
    enum View: String, Codable { case right, left, front, back }
    var view:View?
    var style:DirectorBoard.OriginalLook.Style?
    var size:Int
    var skin:String
    var hair:String
    var iris:String
    // Narrow to broad jaw, eye opening, tilt, parting, bob length, curl,
    // lip curvature. Optional acting controls add brow angle, eye spacing
    // and a shared direction of gaze. Seven-value saved designs stay valid.
    var features:[Int]
    var figure:DirectorFigure? = nil
    /// Unsigned turn from the camera. Blocking, not the provider, owns
    /// left/right. Front and rear drawings inherit the same construction.
    struct ThreeQuarter:Codable,Equatable {
        enum Fringe:String,Codable { case sweep, curtain, wisps }
        let degrees:Int
        var bridge:Int?
        var chin:Int?
        var fringe:Fringe?
    }
    var threeQuarter:ThreeQuarter? = nil

    static let invalid=DirectionFailure("人像参数无效。size 取 76–132，skin、hair、iris 为六位 RGB，features 为七个或十个 -10 至 10 的整数。头部仅填 portrait 或手绘 paths 其中一项。")
    func check() throws {
        guard (76...132).contains(size),[7,10].contains(features.count),features.allSatisfy({ (-10...10).contains($0) }),
              [skin,hair,iris].allSatisfy({ $0.utf8.count==6 && $0.allSatisfy { $0.isASCII && $0.isHexDigit } })
        else { throw Self.invalid }
        if let q=threeQuarter {
            guard (18...42).contains(q.degrees),(-10...10).contains(q.bridge ?? 0),
                  (-10...10).contains(q.chin ?? 0) else {
                throw DirectionFailure("斜侧人像的 threeQuarter.degrees 取 18–42，bridge 和 chin 取 -10 至 10。")
            }
        }
        try figure?.check()
    }

    struct Request {
        let style:DirectorBoard.OriginalLook.Style
        let view:View
        let source:DirectorPortrait?

        init?(_ board:DirectorBoard,actor:Int,angle:DirectorBoard.ActorAngle?=nil,
              previous:[DirectorPart]?=nil) {
            guard let style=board.originalLook?.style,
                  !board.shots.contains(where:{ $0.turnIntoView==true && $0.actorView?.actor==actor }) else { return nil }
            self.style=style
            view=angle.map { $0 == .front ? .front : .back } ?? (actor==0 ? .right : .left)
            source=previous?.first(where:{ $0.joint=="头" })?.portrait
            if previous != nil && source == nil { return nil }
        }

        var instructions:String {
            if source?.figure != nil {
                return """

                Use the approved full figure. Return {"pieces":[{"part":"头","x":0,"y":-416,"paths":[]}]} only. The engine uses its approved measurements and palette to draw this view, including the complete body, fingers and any requested speech.
                """
            }
            if source != nil {
                return """

                Use the approved portrait for this view. Return the head as {"part":"头","x":0,"y":-360,"paths":[]} at its actual neck pivot. The engine rotates the original face and hair, preserves the eyes and supplies mouth cels if needed. Omit duplicate head, hair, eyes and mouths. Draw the rest of the character.
                """
            }
            return """

            HUMAN PORTRAIT. For a visible human face with cropped, bobbed or tied hair prefer this head construction. Draw the body, clothing, hands and story-specific accessories in up to 56 other contours. Example head piece:
            {"part":"头","x":0,"y":-360,"portrait":{"size":86,"skin":"F6CCB2","hair":"273556","iris":"288E94","features":[-4,3,2,-4,5,1,2,-3,1,0]}}
            Prefer a three-quarter face for human leads, especially reaction shots and dialogue. Add "threeQuarter":{"degrees":30,"bridge":-2,"chin":-3,"fringe":"curtain"} INSIDE portrait, also with figure. Degrees 18–42 from camera show both eyes. Pick different constructions for different actors. Choose bridge -10 short/subtle to 10 long/defined and chin -10 fine taper to 10 broad/flat. Choose fringe sweep, curtain or wisps for medium or gathered hair. Cropped hair has its own hairline. For a strict one-eye side profile omit threeQuarter. The engine owns facing, front and rear views.
            Design the RGB colours and ten integers from the role and its first readable acting beat. Each runs from -10 to 10 in this order: narrow to square jaw, narrowed to open eyes, lowered to raised outer corners, left to right hair parting, cut (-10 to -6 cropped, -5 to 7 progressively longer bob, 8 to 10 gathered with a knot), wind left to right, frown to smile, worried raised inner brow to determined lowered inner brow, close to wide eye spacing, gaze back to forward (0 centred). Let brows and mouth tell different parts of the emotion. Keep gaze near 0 for animated dialogue. Do not copy the example.
            Size 76–132 is neck to crown in stage units. For an adult use 76–88 at 455–495 units tall unless the story specifies other proportions. Keep the shoulders relaxed, offset rib cage and pelvis, wrap folds around the supporting leg. Give the hands a palm, opposing thumb and unequal curled fingers. Put the neck pivot inside torso paint, 8–14 units below shoulder top. Allow another 15 units above the crown for a knot. Keep the top of a high collar within 8 units of the pivot.
            The engine draws facial planes, ears, hair, lashes, moving irises, brows, and any requested dialogue mouths. For this head omit paths, eye groups, faceInk, mouth cels and separate bangs. Keep hats and earrings on their own layers. For creatures, masks, baldness, facial hair or other hairstyles draw the full head manually with the normal path and speech instructions.
            """ + DirectorFigure.instructions
        }
        func apply(to pieces:inout [DirectorDrawing.Piece]) throws {
            guard let i=pieces.firstIndex(where:{ $0.part=="头" }),
                  var spec=source ?? pieces[i].portrait else { return }
            try spec.check()
            if spec.figure != nil {
                guard pieces.count==1 else { throw DirectorFigure.invalid }
                pieces[i] = .init(part:"头",x:0,y:-min(416,500-spec.size),paths:[])
            }
            spec.style=style
            spec.view=view
            if source != nil && spec.figure==nil {
                // A view request owns the body projection. It cannot silently
                // change the identity of the approved portrait.
                pieces[i] = .init(part:"头",x:pieces[i].x,y:pieces[i].y,paths:[])
            }
            pieces[i].portrait=spec
        }
    }
}

/// Work at a fixed drafting scale, then apply one affine transform at the
/// neck. A fine lash can be smaller than a single integer story coordinate.
/// Every row is a separate opaque Bézier fill, including the pressure lines.
private final class PortraitPen {
    let comic,ink,side,back:Bool
    let jaw,opening,tilt,part,length,curl,smile,brow,spacing,gaze:Int
    let edge,skin,shade,blush,lip,pearl,hair,root,sheen,shine,iris,deep,glow,line,wash:String
    var rows=[String]()
    var eyes=[DirectorPart.EyeGroup]()
    var lights=[Int:Gradient]()
    var locks=[DirectorPart.HairLock]()
    let construction:DirectorPortrait.ThreeQuarter?
    let turn:Double
    var across:Double { sin(turn) }
    var farEye:(Range<Int>,AffineTransform)?

    init(_ p:DirectorPortrait) {
        let comic=p.style == .comic,ink=p.style == .ink
        self.comic=comic
        self.ink=ink
        side=p.view == .right || p.view == .left
        back=p.view == .back
        construction=p.threeQuarter
        turn=side ? Double(p.threeQuarter?.degrees ?? 0)*Angle.deg2rad : 0
        let f=p.features
        jaw=f[0]+(comic ? 6 : 0)
        opening=max(-7,f[1]/2-(ink ? 4 : comic ? 5 : 0))
        tilt=f[2]
        part=200+f[3]*5
        length=311+f[4]*8
        curl=f[5]*3+(ink ? 13 : 0)
        smile=f[6]
        brow=f.count==10 ? f[7] : (comic ? 6 : -2)
        spacing=f.count==10 ? f[8]*2/3 : 0
        gaze=f.count==10 ? f[9]/2 : 0
        func tint(_ a:String,_ b:String,_ weight:Int) -> String {
            let x=Int(a,radix:16) ?? 0,y=Int(b,radix:16) ?? 0
            var v=0
            for shift in [16,8,0] {
                let u=(x >> shift)&255,w=(y >> shift)&255
                v = v*256+(u*(100-weight)+w*weight+50)/100
            }
            return String(format:"%06X",v)
        }
        edge=comic ? "120F20" : tint(p.hair,"1D1126",ink ? 76 : 86)
        skin=p.skin
        shade=tint(tint(skin,"552536",comic ? 42 : ink ? 13 : 18),"E86863",comic ? 5 : 14)
        blush=tint(skin,"F3726A",ink ? 18 : 27)
        lip=tint(shade,"7A243A",ink ? 63 : 54)
        line=tint(edge,lip,comic ? 8 : ink ? 48 : 38)
        pearl=tint(skin,"FFFAEC",77)
        wash=tint(skin,"FF8879",ink ? 10 : 16)
        hair=p.hair
        root=tint(tint(hair,"100F22",comic ? 79 : 61),edge,29)
        sheen=tint(hair,ink ? "75AEA4" : "9DA7DB",comic ? 37 : ink ? 19 : 26)
        shine=tint(sheen,ink ? "F4E7BF" : "C1E8FF",ink ? 45 : 56)
        iris=p.iris
        deep=tint(p.iris,edge,80)
        glow=tint(p.iris,"FFED9E",63)
    }

    func put(_ color:String,_ d:String) { rows.append(color+" M "+d+" Z") }
    /// Use the same four-stop boundary that the native art sampler reads.
    /// Express both endpoints in shape space so a turn or blink keeps it.
    func cel(_ other:String,_ ratio:Double) {
        let slot=rows.count-1,base="#"+rows[slot].prefix(6),color="#"+other
        lights[slot]=Gradient(stops:[
            .init(offset:0,hex:base),.init(offset:ratio-0.008,hex:base),
            .init(offset:ratio+0.008,hex:color),.init(offset:1,hex:color)
        ],start:Vec2(0.5,0),end:Vec2(0.5,1))
    }
    func stroke(_ color:String,_ x:Int,_ y:Int,_ a:Int,_ b:Int,_ u:Int,_ v:Int,_ width:Int) {
        let dx=Double(u-x),dy=Double(v-y)
        let k=Double(width)/max(1,hypot(dx,dy))
        let h=Int((-dy*k).rounded()),w=Int((dx*k).rounded())
        put(color,"\(x) \(y) Q \(a+h) \(b+w) \(u) \(v) Q \(a-h) \(b-w) \(x) \(y)")
    }
    func lock(_ start:Int,_ x:Int,_ y:Int,_ u:Int,_ v:Int,_ flex:Int) {
        locks.append(.init(first:start,count:rows.count-start,root:Vec2(Double(x),Double(y)),
                           tip:Vec2(Double(u),Double(v)),flex:flex))
    }
    func oval(_ color:String,_ x:Int,_ y:Int,_ w:Int,_ h:Int) {
        let a=Int((Double(w)*0.5523).rounded()),b=Int((Double(h)*0.5523).rounded())
        put(color,"\(x+w) \(y) C \(x+w) \(y+b) \(x+a) \(y+h) \(x) \(y+h) C \(x-a) \(y+h) \(x-w) \(y+b) \(x-w) \(y) C \(x-w) \(y-b) \(x-a) \(y-h) \(x) \(y-h) C \(x+a) \(y-h) \(x+w) \(y-b) \(x+w) \(y)")
    }

    func base() {
        let bottom=length,wind=curl
        if length<270 {
            if back { neck() }
            put(edge,"53 184 Q 27 29 174 14 Q 345 5 347 150 Q 340 244 267 299 L 198 345 L 103 286 L 93 249 L 60 234")
            put(root,"59 182 Q 32 40 174 21 Q 338 10 341 150 Q 335 231 265 294 L 198 341 L 107 283 L 94 243 L 65 228")
            if back {
                put(shade,"111 241 L 294 240 Q 251 305 245 357 L 154 354 Q 152 294 111 241")
                put(lip,"123 234 L 293 227 Q 250 291 160 318")
            } else { neck() }
            return
        }
        // The nape is behind the skin in a forward view. The same silhouette
        // wraps around and covers the neck when seen from the back.
        if back {
            neck()
            put(edge,"80 172 Q 200 114 320 172 L 281 283 Q 240 329 248 362 L 152 362 Q 156 327 119 282")
            put(shade,"85 177 Q 200 119 315 177 L 277 282 Q 235 325 245 366 L 155 366 Q 164 323 122 280")
            put(lip,"94 195 L 307 190 Q 279 279 168 334 L 152 296")
        }
        put(edge,"43 186 C 36 76 93 11 185 5 C 295 -3 356 58 356 167 C 354 228 \(356+wind) \(bottom-22) \(386+wind) \(bottom) Q 340 \(bottom-5) 320 \(bottom-25) L 332 \(bottom+6) Q 272 \(bottom-20) 232 \(bottom+19) Q 160 \(bottom-2) 98 \(bottom+17) L 104 \(bottom-5) Q 64 \(bottom+17) \(18+wind) \(bottom-2) C \(48+wind) \(bottom-26) 42 240 43 186")
        put(root,"48 193 C 36 70 114 7 200 9 C 295 9 359 73 349 180 Q 348 \(bottom-28) \(371+wind) \(bottom-5) Q 327 \(bottom-18) 312 \(bottom-51) L 322 \(bottom-4) Q 208 \(bottom-19) 110 \(bottom+7) L 113 \(bottom-29) Q 68 \(bottom+11) \(30+wind) \(bottom-4) Q 54 255 48 193")
        if !back { neck() }
    }
    func neck() {
        put(edge,"145 287 L 256 287 Q 241 375 266 420 Q 201 451 128 420 Q 157 372 145 287")
        put(shade,"149 294 L 251 289 Q 239 373 261 419 Q 200 448 133 418 Q 161 371 149 294")
        if !back {
            put(lip,side ? "149 301 L 249 312 L 247 364 L 226 371 L 157 340" :
                "149 307 L 248 307 L 247 347 L 200 379 L 155 349")
            put(skin,"166 364 Q 205 391 247 365 L 259 417 L 231 425 Q 209 394 166 364")
        }
    }

    // A rotated cranium and a projecting muzzle have different radii.
    // The forward plane of the cheek meets the far ear behind the eye,
    // while the near jaw sweeps all the way from the visible ear.
    func turnedFace(_ design:DirectorPortrait.ThreeQuarter) {
        let chin=design.chin ?? 0,bridge=design.bridge ?? 0
        let centre=200+Int(across*88)
        let fillet=max(8,(comic ? 33 : 18)+chin)
        let shelf=355+chin/3
        let l=92-jaw+Int(across*22), r=309+jaw/2+Int(across*14)
        let cheek=(comic ? 274 : 257)+jaw/2
        let temple=69+Int(across*46)
        let cut=centre-(comic ? 9 : 14)
        func jawline(_ inset:Int) -> String {
            let a=centre-fillet+inset,b=centre+fillet-inset,z=shelf-inset
            let near=l+inset,far=r-inset
            return "Q \(far+7) 244 \(far) \(cheek) C \(far-9) \(cheek+23) \(b+19) \(z-25) \(b) \(z-10) Q \(centre) \(z+2) \(a) \(z-10) C \(a-20) \(z-23) \(near+8) \(cheek+31) \(near) \(cheek)"
        }
        for inset in [0,comic ? 5 : 3] {
            let x=temple+inset
            put(inset==0 ? line : skin,"\(x) 178 C \(x) 36 \(325-inset) 24 \(333-inset) 164 Q \(334-inset) 197 \(r+9-inset) 224 "+jawline(inset)+" Q \(x) 233 \(x) 178")
        }
        let d=comic ? 5 : 3
        let a=centre-fillet+d,z=shelf-d
        let sweep="C \(a-20) \(z-23) \(l+d+8) \(cheek+31) \(l+d) \(cheek) Q \(temple+d) 233 \(temple+d) 178"
        // Forelock occlusion changes into a cheek plane below the orbit.
        put(shade,"\(temple+d) 178 Q 128 81 233 99 Q 302 94 322 166 Q 287 153 \(centre) 134 L \(centre-18) 158 L \(centre-15) 136 Q \(cut-12) 175 \(cut-35) 164 Q \(cut+13) 178 \(cut) 208 L \(cut-10) 235 L \(cut-2) 231 L \(cut-8) 258 L \(cut-19) 264 Q \(cut-13) 277 \(cut-6) 281 L \(cut-18) 277 Q \(cut-11) 317 \(a) \(z-10) "+sweep)
        let x=centre+Int(across*16)
        let nose=254+bridge
        let tip=x+Int(across*Double(20+bridge))+3
        let plane=x-11+bridge/2
        let rootY=219-bridge
        put(wash,"\(x-4) \(rootY) Q \(x) \(nose-12) \(tip) \(nose-2) L \(x+2) \(nose+7) L \(plane) \(nose) Q \(x) \(nose-4) \(x-4) \(rootY)")
        put(shade,"\(plane-4) \(nose-1) Q \(x+1) \(nose+3) \(tip) \(nose-2) L \(x+2) \(nose+8)")
        stroke(line,plane-4,nose+3,plane,nose+1,x-4,nose+5,2)
        stroke(pearl,x+1,nose-21,x+3,nose-8,tip-1,nose-4,3)
        if comic || bridge>=5 {
            stroke(lip,x-5,rootY-10,x-8,nose-12,plane-1,nose-1,comic ? 4 : 2)
            put(line,"\(tip) \(nose-4) L \(tip-1) \(nose+1) L \(x+1) \(nose+9) L \(x-1) \(nose+5)")
        }
        let near=centre-68
        if comic {
            put(lip,"\(l+d+3) 250 L \(near) 282 L \(near+24) 313 L \(l+d+11) \(cheek+10)")
            put(shade,"\(near-12) 249 L \(near+49) 242 L \(near+20) 261 L \(near+30) 249")
            for i in 0..<4 { stroke(line,near+i*5,293+i*4,near+i*5+4,287+i*4,near+i*5+9,282+i*4,2) }
        } else {
            stroke(wash,near-20,250,near,238,near+28,245,10)
            stroke(pearl,near-10,246,near-4,243,near+5,244,3)
            stroke(wash,x+20,243,r,238,r+1,243,6)
            for i in 0..<3 { stroke(blush,near-3+i*7,253,near+i*7,250,near+3+i*7,248,2) }
        }
        if side { ear(temple+1) }
    }
    func face() {
        if let construction { turnedFace(construction); return }
        if side {
            let chin=284+jaw,angle=comic ? 293 : 282
            // The brow ridge recedes at the bridge. The upper and lower
            // lips step back towards the chin instead of sharing a bevel.
            put(line,"103 158 C 135 46 314 34 332 151 C 339 183 323 193 325 211 Q 328 231 349 252 Q 352 257 336 262 Q 330 269 333 279 L 336 284 Q 338 287 331 291 C 339 298 328 301 325 309 C 321 322 \(chin+29) 353 \(chin+8) 354 Q \(chin-5) 355 223 332 Q 166 307 129 \(angle) Q 90 249 103 158")
            put(skin,"106 159 C 135 52 313 40 329 152 C 336 180 319 192 322 211 Q 326 233 346 254 Q 346 256 333 261 Q 327 267 331 281 L 334 285 Q 335 287 328 291 C 335 297 326 300 322 308 C 318 320 \(chin+27) 350 \(chin+8) 351 Q \(chin-5) 352 223 328 Q 166 302 132 \(angle-3) Q 92 250 106 159")
            put(shade,"105 154 Q 162 79 304 111 L 327 172 Q 305 164 289 142 Q 264 123 221 163 L 238 134 Q 222 159 211 218 Q 212 253 245 283 L 219 256 Q 248 310 \(chin+8) 351 Q \(chin-5) 353 223 328 Q 166 302 132 \(angle-3) Q 92 250 105 154")
            put(wash,"322 211 Q 325 235 346 254 L 330 258 L 312 257 Q 328 256 322 211")
            put(shade,"346 254 Q 341 259 333 261 L 327 267 L 307 257 Q 322 259 346 254")
            stroke(line,304,259,309,256,315,260,2)
            stroke(pearl,326,232,334,245,344,252,4)
            stroke(blush,317,301,325,298,329,295,3)
            if comic {
                put(lip,"128 211 L 169 273 L 221 327 L 142 288")
                put(shade,"212 250 L 294 239 L 259 259 L 225 277 L 261 246")
                put(line,"312 256 L 337 259 L 329 271 L 326 263")
                stroke(lip,247,272,260,266,275,255,3)
            } else {
                stroke(wash,218,253,239,235,284,245,11)
                stroke(pearl,233,246,247,242,255,245,3)
            }
            ear(126)
        } else {
            let left=91-jaw,right=309+jaw,flat=comic ? 33 : 12
            let y=comic ? 281 : 251
            put(line,"68 166 C 78 20 320 21 332 166 Q 328 230 \(right) \(y) C \(right-10) \(y+27) \(223+flat) 330 \(200+flat) 347 Q 200 359 \(200-flat) 347 C \(177-flat) 330 \(left+10) \(y+27) \(left) \(y) Q 72 230 68 166")
            put(skin,"71 166 C 79 25 319 25 329 166 Q 325 230 \(right-3) \(y-1) C \(right-13) \(y+26) \(222+flat) 328 \(199+flat) 344 Q 200 355 \(201-flat) 344 C \(178-flat) 328 \(left+13) \(y+26) \(left+3) \(y-1) Q 75 230 71 166")
            put(shade,"72 166 L 121 96 L 285 92 L 318 185 Q 264 163 238 126 Q 220 164 184 178 L 208 133 Q 145 178 129 182 L 154 155 Q 112 167 182 198 Q 184 231 167 244 L 159 241 Q 172 278 181 286 L 161 275 Q 171 316 199 347 L \(201-flat) 344 C \(178-flat) 328 \(left+13) \(y+26) \(left+3) \(y-1) Q 75 230 72 166")
            put(wash,"197 231 Q 199 250 207 257 L 202 264 L 188 255 Q 196 249 197 231")
            put(shade,"188 255 Q 197 259 207 257 L 202 264")
            stroke(pearl,201,242,200,250,204,255,3)
            stroke(line,193,260,196,263,198,262,2)
            for s in [-1,1] {
                let x=200+69*s
                stroke(wash,x-25,247,x,241,x+27,247,comic ? 5 : 11)
                stroke(pearl,x-9,244,x,242,x+5,244,2)
            }
            if comic {
                put(shade,"118 162 L 176 157 L 191 186 L 197 226 L 188 255 L 159 266 L 189 303 L 219 344 L 173 327 L \(left+3) 280 L 96 235 L 140 241 L 178 209")
                put(lip,"186 256 L 209 258 L 200 266")
                put(shade,"302 244 L 243 259 L 270 278")
                stroke(line,257,253,276,248,296,237,2)
            }
        }
        if comic {
            for j in 0..<4 { stroke(edge,156+j*5,301+j*4,160+j*6,296+j*4,165+j*7,292+j*4,2) }
        } else {
            for j in 0..<4 {
                let x=(side ? 228 : 119)+j*7
                stroke(blush,x,254,x+4,250,x+6,248,2)
            }
        }
    }
    func ear(_ x:Int) {
        put(edge,"\(x+29) 237 Q \(x+1) 188 \(x-20) 213 C \(x-41) 239 \(x+4) 292 \(x+27) 271")
        put(skin,"\(x+25) 237 Q \(x+2) 195 \(x-17) 215 C \(x-36) 239 \(x+8) 288 \(x+23) 268")
        put(shade,"\(x+14) 233 Q \(x-13) 204 \(x-14) 235 Q \(x+6) 224 \(x+5) 255 L \(x+18) 263 L \(x+18) 246")
        stroke(lip,x-12,235,x-6,210,x+12,234,3)
    }
    func mouth(_ openness:Int) {
        if construction != nil {
            let x=200+Int(98*across)
            let a=x-(comic ? 35 : 29),b=x+Int(28*cos(turn))-Int(7*across)
            let left=289-smile*5/4,right=289-smile
            let mid=288+smile/2
            if openness==0 {
                put(lip,"\(a) \(left) Q \(x-7) \(mid-2) \(x) \(mid-2) Q \(x+9) \(mid-1) \(b) \(right) Q \(x) \(mid+6) \(a) \(left)")
                stroke(line,a,left,x-5,mid+1,b,right,2)
                stroke(blush,x-13,300,x,305,x+11,298,4)
                stroke(pearl,x-7,299,x+1,301,x+7,298,3)
            } else {
                let top=286-openness*4,base=292+openness*6
                put(lip,"\(a) \(left) Q \(x-9) \(top) \(x) \(top+1) Q \(x+8) \(top-1) \(b) \(right) Q \(x+2) \(base) \(x-4) \(base) Q \(x-15) \(base) \(a) \(left)")
                put("592032","\(a+4) \(left+1) Q \(x) \(top-2) \(b-3) \(right+1) Q \(x) \(base+3) \(a+4) \(left+1)")
                if openness>=2 { stroke("FFF0DD",a+4,left,x-1,top-2,b-4,right,5) }
            }
            return
        }
        let x=side ? 308 : 200
        let y=290,h=openness*6,lipY=y-smile*3/2
        let a=x-(side ? 21 : 28),b=x+(side ? 22 : 28),other=side ? 289 : lipY
        if h>0 {
            put(lip,"\(a) \(lipY) Q \(x) \(y-h) \(b) \(other) Q \(x) \(y+6+h) \(a) \(lipY)")
            put("592032","\(a+4) \(lipY) Q \(x) \(y-h+2) \(b-4) \(other) Q \(x) \(y+h+2) \(a+4) \(lipY)")
            if h>=12 { stroke("FFF0DD",a+5,lipY,x,y-h+5,b-6,other,5) }
        } else {
            let curve=2*y-(lipY+other)/2
            put(lip,"\(a) \(lipY) Q \(x) \(curve-2) \(b) \(other) Q \(x) \(curve+5) \(a) \(lipY)")
            stroke(line,a,lipY,x-2,curve-1,b,other,2)
            stroke(blush,x-12,300,x,305,x+12,299,4)
            stroke(pearl,x-7,299,x+2,302,x+9,297,3)
        }
    }

    // Exactly five eye contours and one brow. Pressure line and sclera
    // blink together. The last three remain a movable iris, arc and glint.
    func eye(_ x:Int,_ sign:Int) {
        func X(_ offset:Int) -> Int { x+offset*sign }
        let projected=construction != nil
        let w=(side ? 36 : (ink ? 40 : 39))-(projected ? 2 : 0),y=212
        let up=22+opening+(projected ? (comic ? 2 : 3) : 0)
        let down=12+opening/2+(projected ? 1 : 0)
        let inner=y+8,outer=y-tilt/2-(ink ? 7 : 5),top=y-up,base=y+down
        let weight=top-(comic ? 6 : 4)
        // The fold belongs to the stationary skin. The taper below it
        // belongs to the lid, so it closes with the sclera.
        stroke(lip,X(-w+7),inner-13,X(-4),weight-16,X(w-5),outer-13,comic ? 3 : 2)
        stroke(shade,X(-22),base+1,X(7),base+11,X(w+1),outer+10,3)
        let start=rows.count
        let flick=comic ? "L \(X(w+8)) \(outer-7)" :
            "Q \(X(w+9)) \(outer-9) \(X(w+15)) \(outer-19) L \(X(w+7)) \(outer-6) L \(X(w+19)) \(outer-12)"
        let lower=projected ?
            "Q \(X(w-6)) \(base+3) \(X(11)) \(base+1) L \(X(-13)) \(base-1) Q \(X(-28)) \(base-1) \(X(-w)) \(inner)" :
            "Q \(X(26)) \(base-1) \(X(8)) \(base+1) L \(X(-10)) \(base-2) Q \(X(-26)) \(base-4) \(X(-w)) \(inner)"
        put(edge,"\(X(-w-3)) \(inner+3) C \(X(-w+6)) \(top+3) \(X(-13)) \(weight) \(X(4)) \(weight) Q \(X(25)) \(weight-1) \(X(w+1)) \(outer-7) \(flick) L \(X(w+4)) \(outer+5) \(lower)")
        put(ink ? "FFFBF2" : "FFF9F3","\(X(-w)) \(inner) Q \(X(-27)) \(top) \(X(-14)) \(top) L \(X(14)) \(top) Q \(X(27)) \(top) \(X(w)) \(outer+3) Q \(X(28)) \(base) \(X(13)) \(base) L \(X(-13)) \(base) Q \(X(-28)) \(base) \(X(-w)) \(inner)")
        // A curved lid and narrow penumbra, in the same local box as the
        // white. Radii compress with it during a blink.
        let white="#"+rows[rows.count-1].prefix(6)
        let center=Vec2(0.5,0.94)
        let penumbra=comic ? "#AD8782" : ink ? "#CCBBB5" : "#BAB1C8"
        lights[rows.count-1]=Gradient.ramp([(0,white),(0.71,white),(0.73,penumbra),
            (0.88,penumbra),(0.896,"#"+deep),(1,"#"+deep)],from:center,to:center,radius:ink ? 0.76 : 0.82)
        // Draw an iris partly hidden by the upper lid. A shallow top arc
        // and an open horseshoe of light surround a distinct dark pupil.
        // The far iris rounds the eyeball and foreshortens less than the lid.
        let radius=comic ? 13 : ink ? (projected ? 15 : 16) : 17
        let r=radius+opening/3+(projected && side && sign>0 ? 2 : 0)
        let cx=x+(side ? (projected ? 4-sign : 3) : -sign*2)+gaze
        let a=top+(projected ? 6 : 7),b=base-(projected ? 6 : 4),mid=(a+b)/2
        put(deep,"\(cx-r) \(mid-2) Q \(cx-r) \(a+4) \(cx-r/2) \(a) L \(cx+r/2) \(a) Q \(cx+r) \(a+4) \(cx+r) \(mid-2) C \(cx+r) \(b-7) \(cx+r/2) \(b) \(cx) \(b) C \(cx-r/2) \(b) \(cx-r) \(b-7) \(cx-r) \(mid-2)")
        let t=r-3,u=max(4,r/3)
        put(iris,"\(cx-t) \(mid-1) Q \(cx-t) \(a+4) \(cx-u+1) \(a+3) C \(cx-u-5) \(mid) \(cx-u) \(mid+5) \(cx) \(mid+5) C \(cx+u) \(mid+5) \(cx+u+4) \(mid) \(cx+u-1) \(a+3) Q \(cx+t) \(a+4) \(cx+t) \(mid-1) C \(cx+t) \(b-6) \(cx+u) \(b-2) \(cx) \(b-2) C \(cx-u) \(b-2) \(cx-t) \(b-6) \(cx-t) \(mid-1)")
        if projected {
            let base="#"+iris,light="#"+glow
            lights[rows.count-1]=Gradient.ramp([(0,base),(0.702,base),(0.718,light),
                (0.922,light),(0.938,base),(1,base)],from:Vec2(0.5,0),to:Vec2(0.5,1))
        } else { cel(glow,0.8) }
        oval("FFFEF9",cx-r/2,mid-3,comic ? 3 : 5,comic ? 2 : 4)
        let by=min(weight-1,outer-19)-(construction == nil ? 22 : 25)-max(0,brow-4)
        let bridge=by+brow,tail=by-brow/2
        if comic {
            put(edge,"\(X(-38)) \(bridge+4) L \(X(-43)) \(bridge-8) L \(X(10)) \(tail-12) L \(X(45)) \(tail) L \(X(14)) \(tail-3) L \(X(-29)) \(bridge+4)")
        } else {
            put(line,"\(X(-35)) \(bridge) C \(X(-17)) \(bridge-2) \(X(9)) \(tail-20) \(X(47)) \(tail+3) C \(X(11)) \(tail-10) \(X(-12)) \(bridge+7) \(X(-29)) \(bridge+7) Q \(X(-35)) \(bridge+6) \(X(-35)) \(bridge)")
        }
        eyes.append(.init(first:start,eye:5,brow:1,pupil:3))
    }

    // Each lock has its own two edges. Vary the taper along the flow, so
    // highlights follow the strand rather than crossing the skull in a band.
    // A short cut exposes the ears and hairline. Gathered lengths turn
    // around a tied crown, with two gravity-driven loose tips at the temples.
    func cropped() {
        let x=part
        if back {
            put(hair,"51 161 Q 32 12 \(x) 7 Q 360 21 345 172 L 327 218 L 314 194 L 290 256 L 279 219 L 261 265 L 247 236 L 210 267 L 193 240 L 167 262 L 145 239 L 136 259 L 113 199 L 106 232 L 75 181 L 76 219")
            put(sheen,"53 147 Q 40 7 \(x) 8 Q 318 4 338 102 Q 258 72 189 126 L 218 86 Q 125 106 88 158 L 98 125")
            for i in 0..<5 { stroke(edge,90+i*49,145,110+i*47,176,120+i*41,231,6) }
            put(root,"53 153 L 66 137 Q 66 192 94 208 L 82 181 L 127 220 L 135 197 L 176 235 L 197 209 L 214 237 L 254 206 L 266 230 L 297 192 L 290 215 Q 316 189 340 147 L 321 204 L 313 185 L 282 239 L 276 214 L 259 251 L 248 230 L 209 254 L 192 229 L 170 254 L 148 227 L 132 253 L 111 200 L 107 219 L 78 184")
            stroke(shine,84,81,140,28,195,31,5)
            stroke(root,162,124,261,51,320,97,5)
            stroke(sheen,87,167,93,184,111,201,4)
        } else {
            let tip=construction != nil ? 80+Int(across*76) : side ? 166 : 85
            put(edge,"48 184 Q 29 120 59 74 L 43 81 Q 78 21 183 7 L 164 -9 Q 300 -17 350 43 L 339 28 L 392 55 L 357 65 Q 381 95 352 149 L 328 124 L 334 166 Q \(x+48) 65 \(tip+24) 140 L \(tip) 233 L \(tip-22) 202 L 84 185 L 65 201")
            put(hair,"54 182 Q 28 86 105 49 L 70 58 Q 122 13 196 13 L 178 -4 Q 320 -7 352 50 L 371 55 L 344 59 Q 369 95 350 136 L 306 93 L 329 146 Q \(x+50) 47 \(tip+18) 138 L \(tip-3) 213 L \(tip-19) 192 L 86 176 L 65 187")
            put(sheen,"54 132 Q 99 20 227 9 L 193 33 Q 248 9 334 49 Q 242 30 158 94 L 178 66 Q 124 82 77 155 L 97 110")
            put(edge,"\(x+69) 54 Q 191 65 131 163 L 165 133 L 182 145 L 228 98 Q 309 83 339 127 Q 318 44 \(x+69) 54")
            put(hair,"\(x+66) 51 Q 180 71 144 148 L 182 106 L 171 139 Q 246 61 317 88 L 338 101 Q 305 36 \(x+66) 51")
            stroke(shine,89,99,130,45,191,37,7)
            stroke(edge,121,153,168,72,203,69,4)
            stroke(shine,228,67,262,46,313,62,7)
            put(root,"64 160 L 105 104 L 96 132 Q 130 90 162 82 L 114 132 L 131 124 L 106 164 L 87 186 L 81 165")
            put(hair,"69 158 L 108 115 L 98 142 L 145 95 L 109 148 L 90 166 L 92 150")
            put(sheen,"101 83 Q 153 18 208 24 L 181 35 L 203 34 Q 163 39 127 75 L 139 52")
            stroke(edge,152,140,179,88,252,69,3)
            stroke(root,262,68,330,53,347,111,5)
            stroke(sheen,213,85,251,69,283,73,6)
            stroke(shine,246,29,271,23,298,34,3)
            stroke(shine,100,85,121,55,165,44,6)
            stroke(shine,130,73,140,65,148,62,3)
            stroke(root,233,12,288,3,337,47,4)
            stroke(edge,56,98,83,50,146,31,3)
            if comic {
                for i in 0..<4 { stroke(edge,94+i*6,160,104+i*7,147,112+i*7,135,2) }
            }
            if side {
                put(root,"51 153 L 99 175 L 112 212 L 85 201 L 98 242 L 65 217 L 75 244 L 54 218")
                stroke(sheen,67,135,77,176,91,188,7)
            }
        }
    }
    func knot() {
        let x=side ? 135 : 200
        put(edge,"\(x-75) 66 C \(x-110) 27 \(x-70) -24 \(x-18) -24 C \(x+48) -37 \(x+87) 24 \(x+68) 61 Q \(x-10) 10 \(x-75) 66")
        put(hair,"\(x-72) 60 C \(x-104) 21 \(x-62) -22 \(x-14) -20 C \(x+67) -23 \(x+66) 47 \(x+62) 54 Q \(x-13) 7 \(x-72) 60")
        put(sheen,"\(x-77) 37 C \(x-72) -22 \(x+1) -37 \(x+43) -1 Q \(x+7) -19 \(x-11) -8 L \(x+7) -9 Q \(x-31) 0 \(x-52) 31 L \(x-46) 14")
        stroke(root,x-58,45,x-8,-45,x+61,21,7)
        stroke(shine,x-71,25,x-47,-11,x-16,-9,3)
        stroke(hair,x-85,31,x-41,-51,x+39,-10,2)
        stroke(edge,x-76,54,x-12,-2,x+69,44,8)
        stroke(glow,x-77,50,x-12,-4,x+69,42,5)
        stroke(shine,x-53,30,x-27,16,x-3,18,3)
        if back {
            stroke(edge,x-69,66,x-34,6,x+65,47,6)
        }
    }

    /// A single loose lock owns its outline, core, reflected colour and
    /// tapered filament. Its four paths share one root and one flex value.
    func temple(_ s:Int,root x:Int,tip u:Int,bottom b:Int) {
        let start=rows.count
        let k=x+s*31,v=u+s*33
        put(edge,"\(x) 116 C \(k+s*15) 157 \(v) \(b-60) \(u) \(b) C \(v+s*16) \(b-52) \(k+s*16) 163 \(k) 106")
        put(hair,"\(x+s*3) 111 C \(k+s*17) 155 \(v+s*3) \(b-60) \(u+s*6) \(b-12) C \(v+s*10) \(b-61) \(k+s*19) 169 \(k-s*2) 113")
        stroke(sheen,x+s*26,144,k+s*18,194,v-s*12,b-45,4)
        stroke(edge,x+s*9,123,k+s*15,185,u-s*6,b-9,2)
        lock(start,x+s*16,127,u+s*8,b-14,ink ? 42 : 28)
    }

    // Broken reflection over the convex side of the skull. The abrupt
    // stops describe lock boundaries, the long runs describe hair flow.
    func reflection() {
        put(hair,"50 164 Q 53 40 184 20 Q 306 13 344 130 Q 286 91 240 86 L 249 98 Q 189 79 157 113 L 167 97 Q 95 135 86 180 L 81 164 L 59 194")
        put(sheen,"46 175 C 40 88 102 13 188 13 Q 265 9 316 81 Q 286 58 245 62 L 269 78 Q 226 58 213 63 Q 167 79 142 114 L 153 90 Q 119 105 90 158 L 101 127 L 67 180 L 68 151 Q 52 165 48 197")
        put(shine,"62 121 Q 76 84 117 68 L 100 82 L 107 81 L 88 97 L 90 90 Q 76 96 62 121")
        put(shine,"116 68 Q 136 53 157 54 L 143 58 L 145 61 L 130 62 L 134 59")
        stroke(shine,59,137,78,110,90,109,2)
        stroke(hair,55,155,82,117,128,90,3)
        stroke(shine,94,104,97,99,102,98,3)
        stroke(hair,108,72,135,49,171,38,2)
        stroke(shine,110,50,130,24,179,18,3)
        stroke(sheen,147,102,173,71,209,69,6)
        stroke(hair,117,91,145,60,165,58,2)
        stroke(shine,93,75,108,63,122,58,4)
        stroke(shine,127,57,141,48,148,47,4)
        stroke(hair,228,49,269,54,301,87,3)
        stroke(shine,263,75,282,79,296,93,5)
        stroke(shine,293,95,301,101,303,107,3)
        stroke(root,171,109,201,59,225,54,3)
        if !side && !comic {
            // Carry the dark fringe under the broken line of reflected light.
            put(hair,"115 139 Q 148 89 182 83 L 167 99 Q 211 56 249 74 Q 287 84 312 129 L 282 108 L 295 130 Q 261 118 231 96 L 201 118 L 209 102 Q 153 124 115 139")
            stroke(sheen,160,100,204,56,236,71,4)
        }
    }

    func partedFringe(_ style:DirectorPortrait.ThreeQuarter.Fringe,_ split:Int,_ templeX:Int) {
        if style == .wisps {
            // Alternate broad masses and fine negative spaces. Reserve the
            // bottom edge of the fringe for the animated eyebrow arc.
            let start=templeX-8,span=329-start
            let tips=[180,149,166,137,176,155,168]
            for i in 0..<7 {
                let u=start+(span*i)/7
                let d=(u-split)/4
                let y=tips[i]+curl/8
                let x=split+(u-split)*2/3
                let w=i%2==0 ? 38 : 27
                put(root,"\(x-14) 57 Q \(u-7) 102 \(u+d/2) \(y) L \(u+10) \(y-21) L \(u+12) \(y-5) Q \(u+w) 127 \(x+w) 43")
                put(hair,"\(x-13) 52 Q \(u-2) 100 \(u+d/2+2) \(y-10) L \(u+13) \(y-30) L \(u+14) \(y-13) Q \(u+w-4) 125 \(x+w) 44")
                if i%2==0 { stroke(sheen,x+6,71,u+5,100,u+3,y-34,5) }
            }
            stroke(edge,start+4,72,start-28,131,start-8,190,2)
            stroke(edge,split+12,82,split+6,132,split-6,169,2)
            stroke(hair,split+15,67,split-59,-23,split-112,37,3)
        } else {
            let u=templeX-4,fall=split-17
            put(edge,"\(split) 59 C \(split-4) 156 \(u-17) 144 \(u-31) 225 L \(u-44) 205 Q \(u-57) 81 \(split-12) 39")
            put(hair,"\(split) 52 C \(split-19) 134 \(u-9) 151 \(u-34) 211 Q \(u-43) 170 \(u-23) 122 L \(u-43) 157 Q \(u-2) 53 \(split-9) 46")
            put(root,"\(split) 60 Q \(split+3) 119 \(fall-35) 165 L \(fall-10) 113 Q \(fall-38) 151 \(u-11) 186 Q \(fall-49) 132 \(split-4) 53")
            put(hair,"\(split-2) 56 Q \(split) 103 \(fall-26) 147 L \(fall-7) 97 Q \(fall-22) 132 \(u+8) 161 Q \(fall-32) 118 \(split-9) 48")
            stroke(sheen,split-47,56,u+26,85,u+7,142,12)
            stroke(shine,split-58,73,u+19,102,u+16,114,5)
            stroke(edge,split-6,104,split-15,143,split-67,177,2)
            stroke(hair,split-1,85,split-3,141,split-42,190,2)
            put(edge,"\(split-4) 55 Q \(split+20) 126 310 145 L 283 117 Q 311 160 371 179 Q 344 152 328 105 Q 321 45 \(split-4) 55")
            put(hair,"\(split-4) 48 Q \(split+23) 123 294 136 L 256 84 Q 325 157 356 172 Q 343 131 318 93 Q 289 36 \(split-4) 48")
            stroke(sheen,split+2,56,293,58,325,121,11)
            stroke(shine,289,81,308,91,314,106,4)
            stroke(edge,split+18,92,291,133,343,155,3)
            stroke(edge,split-8,79,split+19,131,split+9,166,2)
            stroke(hair,286,69,322,163,375,175,2)
            stroke(shine,u-21,140,u-6,113,u+1,111,3)
        }
    }

    func sweptFringe(_ split:Int,_ t:Int) {
        // The fringe follows two different sweeps from the same part.
        // Shorter strands float above a larger, darker underdrawing.
        put(root,"\(split+10) 42 C \(split-3) 122 \(t+24) 125 \(t-7) 212 Q \(t-12) 183 \(t+9) 140 Q \(t-32) 187 \(t-52) 173 Q \(t-16) 76 \(split+10) 42")
        put(hair,"\(split+6) 39 C \(split-12) 117 \(t+15) 122 \(t-4) 197 Q \(t-4) 161 \(t+31) 122 Q \(t+12) 139 \(t-52) 174 Q \(t-18) 60 \(split+6) 39")
        stroke(sheen,split-13,61,t+17,91,t+4,157,10)
        stroke(edge,t+2,107,t-15,139,t-26,190,2)
        stroke(edge,t+42,115,t+9,162,t+3,206,2)
        let m=construction != nil ? 174+Int(across*78) : side ? 207 : 174
        put(root,"\(split-1) 56 C \(split+15) 111 \(m+40) 141 \(m-10) 187 Q \(m+24) 146 \(m+26) 119 L \(m-21) 161 Q \(split+2) 91 \(split-1) 56")
        put(hair,"\(split-4) 43 C \(split+24) 86 \(m+41) 136 \(m) 175 Q \(m+28) 129 \(m+28) 101 L \(m-9) 144 Q \(split-17) 85 \(split-4) 43")
        stroke(sheen,split-3,57,split-4,108,m-4,135,7)
        stroke(line,split+4,80,m+49,128,m-1,185,2)
        let f=side ? 351 : 316
        put(edge,"\(split-3) 51 Q \(split-4) 138 \(f) 184 Q \(f-22) 159 \(f-30) 132 Q \(f-11) 160 \(f+24) 176 C \(f-7) 135 359 49 \(split-3) 51")
        put(hair,"\(split) 41 Q \(split+4) 132 \(f-6) 176 Q \(f-34) 143 \(f-44) 103 Q \(f-23) 154 \(f+16) 170 C \(f-12) 116 362 62 \(split) 41")
        put(sheen,"\(split+10) 42 Q 314 40 \(f+5) 142 Q \(f-25) 92 \(f-48) 91 L \(f-31) 111 Q \(f-62) 74 \(split+10) 42")
        stroke(root,split+7,61,f-92,111,f-21,150,6)
        stroke(edge,split+16,87,f-75,153,f-11,182,2)
        stroke(hair,f-40,87,f+1,184,f+35,174,2)
        stroke(shine,f-61,78,f-44,86,f-35,102,5)
        stroke(shine,f-32,101,f-23,109,f-21,117,3)
    }

    func hairMass() {
        if length<270 { cropped(); return }
        let a=part,w=curl,end=length
        if back {
            put(hair,"49 184 C 32 77 115 4 \(a) 10 Q 341 6 348 159 C 342 225 \(337+w) \(end-10) \(360+w) \(end-8) Q 319 \(end-20) 310 \(end-68) L 308 \(end-11) L 268 \(end-43) Q 251 \(end-3) 231 \(end+8) Q 230 \(end-18) 218 \(end-21) L 194 \(end+4) L 167 \(end-35) L 122 \(end+6) L 127 \(end-57) Q 86 \(end+3) \(36+w) \(end-7) Q 62 \(end-46) 49 184")
            put(sheen,"60 201 Q 24 53 \(a) 15 Q 307 26 341 119 Q 304 104 287 77 L 310 122 Q 258 90 240 95 Q 209 134 145 158 L 153 146 L 93 193 L 98 169")
            for i in 0..<7 {
                let u=69+43*i
                let d=i%2==0 ? 12 : -17
                let tip=end-26-i*9%25
                put(i%2==0 ? root : sheen,"\(u) 131 Q \(u+d*2) 220 \(u+w+d) \(tip) Q \(u+d) 212 \(u) 131")
                stroke(edge,u+7,164,u+d+7,261,u+w+d+12,tip+10,comic ? 5 : 2)
            }
            stroke(shine,86,119,118,57,185,69,6)
            stroke(shine,190,68,216,66,242,79,4)
            stroke(sheen,248,209,276,274,262,end-20,5)
            return
        }
        let split=construction != nil ? min(271,a+Int(across*53)) : side ? min(260,a+30) : a
        let templeX=construction != nil ? 105+Int(across*65) : side ? 165 : 99
        // One uninterrupted crown underlies the locks. Its lower edge
        // becomes the cast shadow on the forehead.
        put(edge,"42 198 C 28 93 77 19 165 8 Q 228 -8 279 30 C 336 44 364 126 349 186 Q 290 140 \(split) 88 Q 120 142 99 205 Q 68 244 47 249")
        put(hair,"45 197 C 35 88 79 24 169 12 Q 230 -3 271 33 C 329 45 353 120 347 156 Q 290 135 \(split) 78 Q 130 126 92 199 L 53 241")
        put(sheen,"51 143 Q 60 22 176 11 Q 265 1 310 67 Q 281 48 256 47 L 287 71 Q 224 36 177 67 Q 119 86 67 149 L 83 110")
        stroke(root,141,22,185,1,239,24,3)
        stroke(shine,69,81,105,19,162,18,3)
        stroke(edge,107,35,172,-14,241,17,2)
        stroke(hair,177,15,237,-15,284,38,3)
        if side {
            put(root,"50 156 C 42 204 78 \(end-49) \(14+w) \(end-2) C \(69+w) \(end-1) 105 300 113 164")
            put(hair,"53 141 C 78 254 \(41+w) \(end-34) \(21+w) \(end-5) Q 52 \(end-10) 77 \(end-46) Q 66 \(end-17) 53 \(end+3) C 103 \(end-42) 76 207 106 121")
            put(hair,"99 244 Q 103 296 \(177+w) \(end-10) Q 144 \(end-8) 115 \(end-35) L 133 \(end-3) Q 82 \(end-28) 99 244")
            stroke(sheen,98,260,97,end-51,125,end-26,8)
            stroke(sheen,59,122,68,173,61,201,6)
            stroke(shine,54,135,58,148,56,167,3)
            stroke(edge,77,175,103,end-31,32+w,end+3,3)
            stroke(hair,87,209,102,end-2,161+w,end-6,3)
            temple(-1,root:templeX+13,tip:templeX+8+w/3,bottom:294)
        } else {
            for s in [-1,1] {
                let sideX=200+s*144,tip=200+s*180+w
                put(hair,"\(sideX) 132 C \(sideX-s*10) 244 \(tip-s*29) \(end-23) \(tip) \(end-7) Q \(sideX) \(end-12) \(sideX-s*22) \(end-69) L \(sideX-s*17) \(end-23) C \(sideX-s*48) \(end-68) \(sideX-s*15) 188 \(sideX-s*32) 107")
                stroke(sheen,sideX-s*7,144,sideX-s*8,234,tip-s*35,end-35,8)
                stroke(edge,sideX-s*15,182,sideX-s*20,end-28,tip,end-4,3)
                stroke(shine,sideX,154,sideX-s*2,175,sideX,208,3)
                temple(s,root:200+s*92,tip:200+s*86+w/3,bottom:end-20)
            }
        }
        if let style=construction?.fringe,style != .sweep {
            partedFringe(style,split,templeX)
        } else {
            sweptFringe(split,templeX)
        }
        reflection()
        let loose=rows.count
        put(root,"45 143 C 40 221 \(72+w) \(end-39) \(12+w) \(end+7) C \(49+w) \(end-37) 34 229 38 178 Q 37 152 45 143")
        put(hair,"44 147 C 40 223 \(67+w) \(end-35) \(15+w) \(end+2) C \(58+w) \(end-41) 30 194 44 147")
        stroke(sheen,42,157,39,221,42+w/2,end-55,3)
        lock(loose,42,176,25+w,end-11,46)
        stroke(edge,46,130,17,196,30+w,end-41,2)
        stroke(hair,57,209,46+w,end-18,3+w,end-16,2)
        stroke(edge,342,111,377,243,363+w,end-40,ink ? 2 : 1)
        if ink {
            stroke(edge,60,132,29,235,10+w,end,2)
            stroke(edge,68,188,42,end,7+w,end-10,3)
            stroke(edge,a-8,6,123,-8,51,103,2)
        } else if comic {
            put(edge,"70 101 L 104 56 L 92 87 L 137 59 L 90 118 L 94 92 L 62 146")
        }
    }

    func drawEyes() {
        if side,construction != nil {
            let mid=200+Int(84*across),distance=Int(Double(57+spacing)*cos(turn))
            let far=mid+distance
            eye(mid-distance,-1)
            let start=rows.count
            eye(far,1)
            // Draft both lids at the same scale. Recede the entire far
            // socket including its fold, pupil, glint and movable brow.
            let centre=Vec2(Double(far),212)
            let projection=AffineTransform.scale(1-0.61*across,1-0.15*across)
            farEye=(start..<rows.count,.translation(centre-Vec2(0,2))*projection*AffineTransform.translation(-centre))
        } else if side { eye(268+spacing/2,-1) }
        else { eye(143-spacing,-1); eye(257+spacing,1) }
    }

    func paint(speaking:Bool) {
        base()
        if !back {
            face()
            if !speaking { mouth(0) }
            if construction != nil { drawEyes() }
        }
        hairMass()
        if length>370 { knot() }
        // Legacy speech guides address the final contours of the head.
        if !back,construction==nil { drawEyes() }
    }
}

extension DirectorPortrait {
    private func placement(_ pivot:Vec2) -> AffineTransform {
        let s=Double(size)/400
        let scale=AffineTransform.scale(view == .left ? -s : s,s)
        return AffineTransform.translation(Vec2(-200,-400)).concatenated(scale)
            .concatenated(.translation(pivot))
    }

    private func contours(_ pen:PortraitPen,at pivot:Vec2) throws -> VectorArt {
        var draft=DirectorPart("头",0,0,pen.rows.joined(separator:"\n")).art
        if let (indices,map)=pen.farEye, draft.shapes.count==pen.rows.count {
            for i in indices {
                draft.shapes[i].commands=VectorArt.transformed(draft.shapes[i].commands,by:map)
            }
        }
        let art=draft.transformed(by:placement(pivot))
        let b=art.bounds
        guard !b.isEmpty,art.shapes.count==pen.rows.count,
              b.minX >= -240,b.maxX <= 240,b.minY >= -520,b.maxY <= 0 else {
            throw DirectionFailure("人像超出绘画范围。请核对颈部坐标与头部高度，发顶不得高于 -520。")
        }
        return art
    }

    func head(at pivot:Vec2,speaking:Bool) throws -> DirectorPart {
        try check()
        guard view != nil,style != nil,(!speaking || view != .back) else { throw Self.invalid }
        let pen=PortraitPen(self)
        pen.paint(speaking:speaking)
        var art=try contours(pen,at:pivot)
        for (slot,gradient) in pen.lights { art.shapes[slot].gradient=gradient }
        var head=DirectorPart("头",pivot.x,pivot.y,"").withArt(art)
        if !pen.eyes.isEmpty {
            let groups=pen.eyes
            head=head.withEyes(groups)
            guard head.eyeGroups?.count==groups.count else { throw DirectionFailure("眼眉范围超出头型，请收小眼睛开度或倾斜度。") }
            // The camera scale determines the clearance needed by the gaze
            // solver. Fit the three moving fills together inside each white.
            if head.eyeGroups != groups {
                var fitted=art
                for group in groups {
                    let start=group.first+group.eye-group.pupil
                    let center=VectorArt(shapes:[art.shapes[start]]).bounds.center
                    let slots=start..<(start+group.pupil)
                    for factor in [0.94,0.88,0.80,0.72,0.64] {
                        let ink=VectorArt(shapes:Array(fitted.shapes[group.first..<(start+group.pupil)]))
                        if DirectorDrawing.Speaking.PupilTravel(art:ink,count:group.pupil) != nil { break }
                        let scale=AffineTransform.translation(center * -1).concatenated(.scale(factor,factor))
                            .concatenated(.translation(center))
                        for i in slots { fitted.shapes[i].commands=VectorArt.transformed(art.shapes[i].commands,by:scale) }
                    }
                }
                head=head.withArt(fitted).withEyes(groups)
            }
            guard head.eyeGroups==groups else { throw DirectionFailure("虹膜超出可动范围，请减少眼角倾斜或增大头部尺寸。") }
            if speaking,view != .front,groups.count==1 { head=head.withProfileEye(head.eyeGroups?.first) }
        }
        let transform=placement(pivot)
        let locks=pen.locks.map { $0.transformed(transform) }.filter { $0.slots(in:head.art) != nil }
        head=head.withHair(locks)
        head.portrait=self
        return head
    }

    func speech(at pivot:Vec2) throws -> [[VectorShape]] {
        try check()
        guard view != .back,view != nil else { throw Self.invalid }
        return try (0...3).map { level in
            let pen=PortraitPen(self)
            pen.mouth(level)
            if level==0 { pen.rows=Array(pen.rows.prefix(2)) }
            return try contours(pen,at:pivot).shapes
        }
    }
}
