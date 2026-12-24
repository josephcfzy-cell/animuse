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
    // lip curvature. Each control is normalized independently.
    var features:[Int]

    static let invalid=DirectionFailure("人像参数无效。size 取 76–132，skin、hair、iris 为六位 RGB，features 为七个 -10 至 10 的整数。头部仅填 portrait 或手绘 paths 其中一项。")
    func check() throws {
        guard (76...132).contains(size),features.count==7,features.allSatisfy({ (-10...10).contains($0) }),
              [skin,hair,iris].allSatisfy({ $0.utf8.count==6 && $0.allSatisfy { $0.isASCII && $0.isHexDigit } })
        else { throw Self.invalid }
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
            if source != nil {
                return """

                Use the approved portrait for this view. Return the head as {"part":"头","x":0,"y":-360,"paths":[]} at its actual neck pivot. The engine rotates the original face and hair, preserves the eyes and supplies mouth cels if needed. Omit duplicate head, hair, eyes and mouths. Draw the rest of the character.
                """
            }
            return """

            HUMAN PORTRAIT. For a visible human face with cropped, bobbed or tied hair prefer this head construction. Draw the body, clothing, hands and story-specific accessories in up to 56 other contours. Example head piece:
            {"part":"头","x":0,"y":-360,"portrait":{"size":100,"skin":"F6CCB2","hair":"273556","iris":"288E94","features":[-4,3,2,-4,5,1,2]}}
            Design the three RGB colours and all seven integer features from the character, do not copy the example. Each feature runs from -10 to 10 in this order: narrow to square jaw, narrow to open eyes, downward to raised outer corners, left to right hair parting, cut (-10 to -6 cropped, -5 to 7 progressively longer bob, 8 to 10 gathered with a knot), wind to the left or right, frown to smile. Size 76–132 is neck to crown in stage units. Put the neck pivot inside torso paint, 8–14 units below shoulder top. Allow another 15 units above the crown for a knot. Keep the top of a high collar within 8 units of the pivot.
            The engine draws facial planes, ears, hair, lashes, moving irises, brows, and any requested dialogue mouths. For this head omit paths, eye groups, faceInk, mouth cels and separate bangs. Keep hats and earrings on their own layers. For creatures, masks, baldness, facial hair or other hairstyles draw the full head manually with the normal path and speech instructions.
            """
        }
        func apply(to pieces:inout [DirectorDrawing.Piece]) throws {
            guard let i=pieces.firstIndex(where:{ $0.part=="头" }),
                  var spec=source ?? pieces[i].portrait else { return }
            try spec.check()
            spec.style=style
            spec.view=view
            if source != nil {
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
    let jaw,opening,tilt,part,length,curl,smile:Int
    let edge,skin,shade,blush,lip,pearl,hair,root,sheen,shine,iris,deep,glow:String
    var rows=[String]()
    var eyes=[DirectorPart.EyeGroup]()

    init(_ p:DirectorPortrait) {
        let comic=p.style == .comic,ink=p.style == .ink
        self.comic=comic
        self.ink=ink
        side=p.view == .right || p.view == .left
        back=p.view == .back
        let f=p.features
        jaw=f[0]+(comic ? 6 : 0)
        opening=f[1]/3-(ink ? 3 : comic ? 2 : 0)
        tilt=f[2]
        part=200+f[3]*6
        length=311+f[4]*8
        curl=f[5]*3+(ink ? 13 : 0)
        smile=f[6]
        func tint(_ a:String,_ b:String,_ weight:Int) -> String {
            let x=Int(a,radix:16) ?? 0,y=Int(b,radix:16) ?? 0
            var v=0
            for shift in [16,8,0] {
                let u=(x >> shift)&255,w=(y >> shift)&255
                v = v*256+(u*(100-weight)+w*weight+50)/100
            }
            return String(format:"%06X",v)
        }
        edge=comic ? "120F20" : tint(p.hair,"140F25",ink ? 62 : 71)
        skin=p.skin
        shade=tint(skin,comic ? "733034" : "B53D4B",comic ? 49 : ink ? 23 : 33)
        blush=tint(skin,"ED6559",ink ? 14 : 22)
        lip=tint(shade,"7A243A",ink ? 64 : 50)
        pearl=tint(skin,"FFF9E1",68)
        hair=p.hair
        root=tint(hair,edge,comic ? 94 : 65)
        sheen=tint(hair,ink ? "75AEA4" : "969FCE",comic ? 42 : ink ? 22 : 33)
        shine=tint(sheen,ink ? "F4E7BF" : "C2E7F5",ink ? 52 : 48)
        iris=p.iris
        deep=tint(p.iris,edge,72)
        glow=tint(p.iris,"FFF3A3",55)
    }

    func put(_ color:String,_ d:String) { rows.append(color+" M "+d+" Z") }
    func stroke(_ color:String,_ x:Int,_ y:Int,_ a:Int,_ b:Int,_ u:Int,_ v:Int,_ width:Int) {
        let dx=Double(u-x),dy=Double(v-y)
        let k=Double(width)/max(1,hypot(dx,dy))
        let h=Int((-dy*k).rounded()),w=Int((dx*k).rounded())
        put(color,"\(x) \(y) Q \(a+h) \(b+w) \(u) \(v) Q \(a-h) \(b-w) \(x) \(y)")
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

    func face() {
        if side {
            let chin=262+jaw
            put(edge,"104 144 Q 164 39 299 101 Q 344 125 335 173 L 328 212 Q 342 243 354 254 Q 355 260 339 269 L 337 282 Q 340 288 332 293 Q 340 299 332 307 C 325 324 \(chin+37) 355 \(chin+12) 357 Q \(chin) 361 218 343 L 130 295 Q 87 267 104 144")
            put(skin,"110 146 Q 166 44 298 106 Q 339 130 331 174 L 325 213 Q 338 244 350 255 Q 351 260 335 266 L 333 282 L 329 293 L 330 304 C 321 322 \(chin+32) 352 \(chin+9) 353 Q \(chin) 355 218 339 L 133 291 Q 91 260 110 146")
            put(shade,"109 153 Q 155 74 299 106 L 326 138 Q 274 128 233 170 L 214 198 L 216 165 Q 180 210 205 250 L 241 304 L 277 350 Q 255 362 218 339 L 135 291 Q 92 260 109 153")
            stroke(blush,214,251,236,242,273,246,7)
            put(shade,"325 215 L 330 253 L 350 255 Q 349 263 326 267 L 311 258 L 328 258")
            stroke(lip,311,260,319,256,323,262,2)
            stroke(pearl,330,234,334,247,348,254,5)
            stroke(blush,318,300,326,299,330,296,2)
            if comic {
                put(lip,"128 211 L 177 273 L 224 335 L 142 286")
                put(shade,"215 253 L 302 241 L 263 270 L 225 286 L 275 249")
            }
            ear(126)
        } else {
            let left=91-jaw,right=309+jaw
            put(edge,"67 164 Q 81 52 199 50 Q 320 54 333 164 L \(right) 273 Q 300 303 221 350 Q 200 364 179 350 Q 100 303 \(left) 273")
            put(skin,"72 164 Q 83 58 199 56 Q 318 58 328 164 L \(right-4) 271 Q 295 301 219 346 Q 200 360 181 346 Q 105 301 \(left+4) 271")
            put(shade,"72 164 L 126 100 L 292 106 L 314 173 Q 262 122 219 132 L 171 182 L 186 145 L 190 188 L 194 245 L 188 260 Q 169 298 206 349 L 193 352 L 179 348 Q 106 300 \(left+4) 271")
            put(shade,"196 213 Q 199 243 185 260 L 201 266 L 208 260 L 200 255")
            stroke(pearl,204,222,201,244,205,254,4)
            stroke(lip,192,261,195,265,199,264,2)
            for s in [-1,1] {
                let x=200+72*s
                stroke(blush,x-29,249,x,241,x+29,249,6)
                stroke(pearl,x-8,246,x,244,x+7,246,2)
            }
            if comic {
                put(shade,"109 249 L 169 267 L 134 284")
                put(shade,"292 249 L 227 267 L 263 284")
            }
        }
        if comic {
            for j in 0..<4 { stroke(edge,156+j*5,303+j*4,158+j*6,298+j*4,161+j*7,295+j*4,2) }
        } else {
            for j in 0..<3 { stroke(lip,side ? 233+j*7 : 122+j*7,257,side ? 236+j*7 : 125+j*7,254,side ? 239+j*7 : 128+j*7,251,1) }
        }
    }
    func ear(_ x:Int) {
        put(edge,"\(x+29) 237 Q \(x+1) 188 \(x-20) 213 C \(x-41) 239 \(x+4) 292 \(x+27) 271")
        put(skin,"\(x+25) 237 Q \(x+2) 195 \(x-17) 215 C \(x-36) 239 \(x+8) 288 \(x+23) 268")
        put(shade,"\(x+14) 233 Q \(x-13) 204 \(x-14) 235 Q \(x+6) 224 \(x+5) 255 L \(x+18) 263 L \(x+18) 246")
        stroke(lip,x-12,235,x-6,210,x+12,234,3)
    }
    func mouth(_ openness:Int) {
        let x=side ? 302 : 200
        let y=295,h=openness*6,lipY=293-smile
        let a=x-(side ? 24 : 32),b=x+(side ? 26 : 32)
        put(lip,"\(a) \(lipY) Q \(x) \(y-h) \(b) \(side ? 290 : lipY) Q \(x) \(y+5+h) \(a) \(lipY)")
        if h>0 {
            put("622433","\(a+5) \(lipY+1) Q \(x) \(y-h+2) \(b-5) \(side ? 291 : lipY+1) Q \(x) \(y+h+3) \(a+5) \(lipY+1)")
            if h>=12 { stroke("F6CCC0",a+9,lipY+1,x,y-h+6,b-8,side ? 291 : lipY+1,4) }
        } else {
            stroke(edge,a,lipY,x-12,y+1,b-9,side ? 292 : lipY+1,2)
            stroke(blush,x-11,305,x+2,310,x+14,303,5)
            stroke(pearl,x-7,303,x+4,306,x+12,301,2)
        }
    }

    // Exactly five eye contours and one brow. Pressure line and sclera
    // blink together. The last three remain a movable iris, arc and glint.
    func eye(_ x:Int,_ sign:Int) {
        let start=rows.count
        let y=211,w=side ? 46 : 42
        let up=20+opening,down=15+opening
        let rise=tilt/2+4,inner=y+6,outer=y-rise
        let nib=comic ? 11 : ink ? 5 : 8
        func X(_ u:Int) -> Int { x+u*sign }
        put(edge,"\(X(-w)) \(inner) Q \(X(-25)) \(y-up-nib-5) \(X(3)) \(y-up-nib) Q \(X(27)) \(y-up-nib) \(X(w-7)) \(outer-10) L \(X(w+14)) \(outer-18) L \(X(w+5)) \(outer-8) L \(X(w+16)) \(outer-13) Q \(X(31)) \(y+down+2) \(X(11)) \(y+down+1) L \(X(-11)) \(y+down) Q \(X(-34)) \(y+down) \(X(-w)) \(inner)")
        put(ink ? "FFF6E5" : "FFF8F0","\(X(-w+1)) \(inner) Q \(X(-21)) \(y-up) \(X(-7)) \(y-up) L \(X(9)) \(y-up) Q \(X(23)) \(y-up) \(X(w-1)) \(outer+2) Q \(X(28)) \(y+down) \(X(10)) \(y+down) L \(X(-10)) \(y+down) Q \(X(-27)) \(y+down) \(X(-w+1)) \(inner)")
        let r=12+opening,cx=x+(side ? 1 : -sign),cy=y-3
        let bottom=cy+r
        oval(deep,cx,cy,r+2,r)
        let a=r
        put(iris,"\(cx-a) \(cy-1) Q \(cx-a) \(bottom-1) \(cx) \(bottom-1) Q \(cx+a) \(bottom-1) \(cx+a) \(cy-2) Q \(cx+6) \(cy+8) \(cx) \(cy+4) Q \(cx-6) \(cy+9) \(cx-a) \(cy-1)")
        oval("FFFDF1",cx-6,cy-6,comic ? 3 : 4,comic ? 3 : 4)
        let by=158-tilt/3
        if comic {
            put(edge,"\(X(-43)) \(by+4) L \(X(-38)) \(by-7) L \(X(17)) \(by-18) L \(X(50)) \(by-5) L \(X(14)) \(by-7) L \(X(-39)) \(by+10)")
        } else {
            put(root,"\(X(-43)) \(by+4) Q \(X(-6)) \(by-24) \(X(49)) \(by-5) Q \(X(3)) \(by-12) \(X(-35)) \(by+7) L \(X(-42)) \(by+7)")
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
        } else {
            let tip=side ? 166 : 85
            put(edge,"48 184 Q 29 120 59 74 L 43 81 Q 78 21 183 7 L 164 -9 Q 300 -17 350 43 L 339 28 L 392 55 L 357 65 Q 381 95 352 149 L 328 124 L 334 166 Q \(x+48) 65 \(tip+24) 140 L \(tip) 233 L \(tip-22) 202 L 84 185 L 65 201")
            put(hair,"54 182 Q 28 86 105 49 L 70 58 Q 122 13 196 13 L 178 -4 Q 320 -7 352 50 L 371 55 L 344 59 Q 369 95 350 136 L 306 93 L 329 146 Q \(x+50) 47 \(tip+18) 138 L \(tip-3) 213 L \(tip-19) 192 L 86 176 L 65 187")
            put(sheen,"54 132 Q 99 20 227 9 L 193 33 Q 248 9 334 49 Q 242 30 158 94 L 178 66 Q 124 82 77 155 L 97 110")
            put(edge,"\(x+69) 54 Q 191 65 131 163 L 165 133 L 182 145 L 228 98 Q 309 83 339 127 Q 318 44 \(x+69) 54")
            put(hair,"\(x+66) 51 Q 180 71 144 148 L 182 106 L 171 139 Q 246 61 317 88 L 338 101 Q 305 36 \(x+66) 51")
            stroke(shine,89,99,130,45,191,37,7)
            stroke(edge,121,153,168,72,203,69,4)
            stroke(shine,228,67,262,46,313,62,7)
            if side {
                put(root,"51 153 L 99 175 L 112 212 L 85 201 L 98 242 L 65 217 L 75 244 L 54 218")
                stroke(sheen,67,135,77,176,91,188,7)
            }
        }
    }
    func knot() {
        let x=side ? 123 : 200
        put(edge,"\(x-74) 57 C \(x-114) -48 \(x+73) -53 \(x+74) 49 L \(x+55) 76")
        put(hair,"\(x-71) 51 C \(x-101) -44 \(x+65) -48 \(x+69) 45 L \(x+28) 61")
        stroke(sheen,x-67,41,x-42,-47,x+26,-8,13)
        stroke(shine,x-68,39,x-55,2,x-23,-10,3)
        stroke(root,x-48,54,x-8,-35,x+37,7,6)
        stroke(glow,x-82,31,x-1,9,x+77,44,8)
        if back { return }
        put(hair,"48 187 C 16 41 142 3 206 10 C 298 15 349 75 344 146 Q 272 140 217 83 Q 141 143 48 187")
        put(sheen,"51 148 C 58 24 206 -30 328 78 Q 269 55 208 78 L 224 59 Q 120 108 51 148")
        stroke(shine,69,108,99,58,153,48,4)
        stroke(shine,154,47,166,42,180,44,4)
        stroke(sheen,260,94,321,119,345,165,5)
        stroke(edge,52,147,33,207,48,248,2)
        stroke(shine,48,156,40,178,48,202,2)
        stroke(edge,65,160,76,295,26+curl,376,4)
        stroke(edge,89,131,72,359,33+curl,372,2)
        stroke(edge,335,112,375,190,350,232,2)
        stroke(shine,183,46,196,41,213,43,3)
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
        let stop=side ? 157 : 75
        put(edge,"41 200 C 34 96 73 19 \(a-26) 8 Q \(a+32) -3 273 24 Q 343 45 354 138 Q 319 98 \(a+17) 97 Q \(a-48) 123 \(stop) 217 L \(stop-22) 195 Q 93 229 \(47+w) \(end-5) Q 35 227 41 200")
        put(hair,"46 190 Q 37 43 \(a-30) 13 Q 305 -1 348 128 Q 311 94 \(a+14) 92 Q \(a-67) 132 \(stop) 209 L \(stop-21) 188 Q 82 244 \(51+w) \(end-22) Q 42 229 46 190")
        put(sheen,"52 182 Q 34 39 \(a-24) 15 Q 275 -4 332 96 L 271 64 L 294 92 Q 201 54 146 110 L 163 88 Q 107 107 77 178 L 87 134")
        if side {
            put(root,"56 172 Q 73 263 \(18+w) \(end-5) Q 94 \(end-15) 101 197 L 112 164")
            put(hair,"78 150 Q 101 \(end-17) \(35+w) \(end-7) Q 80 \(end-20) 85 199 L 100 151")
            put(hair,"109 265 Q 130 286 158 \(end-16) L 116 \(end-32) L 137 \(end-8) Q 87 \(end-27) 91 254")
            stroke(sheen,98,257,96,end-51,124,end-21,8)
            stroke(edge,75,217,81,end-21,17+w,end+6,3)
            stroke(shine,70,172,80,201,63,241,4)
        }
        let n=side ? 10 : 0
        for sign in [-1,1] where !side || sign<0 {
            func X(_ x:Int) -> Int { 200+sign*x+n }
            let u=side ? 46 : 108
            let bottom=side ? min(288,end-18) : end-8
            let tip=X(u-10)+w/2
            put(edge,"\(X(u-13)) 117 Q \(X(u+31)) 174 \(X(u+14)) 246 Q \(X(u+9)) \(bottom-11) \(tip) \(bottom+8) Q \(X(u+41)) \(bottom-43) \(X(u+24)) 146")
            put(hair,"\(X(u-8)) 110 Q \(X(u+33)) 159 \(X(u+18)) 247 Q \(X(u+14)) \(bottom-25) \(tip+sign*4) \(bottom-3) Q \(X(u+37)) \(bottom-42) \(X(u+21)) 143")
            stroke(sheen,X(u+19),130,X(u+37),176,X(u+20),251,5)
            stroke(edge,X(u-8),118,X(u+31),181,X(u+4),271,2)
        }
        // The parting and the fringe terminate on different curves. Keep
        // the visible edge clear of the gaze and the resting socket.
        let tip=side ? 174 : 99
        put(edge,"\(a+19) 57 C \(a-7) 136 \(tip+8) 140 \(tip-16) 221 Q \(tip-12) 177 \(tip+15) 138 L \(tip-8) 168 Q \(tip+19) 98 \(a-35) 51")
        put(hair,"\(a+15) 55 C \(a-9) 130 \(tip+2) 145 \(tip-11) 205 Q \(tip-7) 162 \(tip+36) 119 L \(tip-2) 160 Q \(tip+24) 91 \(a-36) 50")
        put(sheen,"\(a-19) 53 Q \(a-18) 85 \(tip+18) 128 L \(tip+36) 102 L \(tip+17) 113 Q \(a-40) 57 \(a-19) 53")
        let centre=side ? 231 : 196
        put(edge,"\(a+2) 51 Q \(a+61) 114 \(centre-32) 178 Q \(centre+6) 133 \(a-1) 69")
        put(hair,"\(a+5) 54 Q \(a+52) 112 \(centre-21) 164 Q \(centre+7) 129 \(a-3) 63")
        stroke(edge,a+7,69,centre+25,127,centre-14,179,2)
        let t=side ? 351 : 313
        put(root,"\(a+2) 38 Q \(a+8) 131 \(t) 172 L \(t-21) 129 Q \(t-6) 157 \(t+15) 167 Q 344 69 \(a+2) 38")
        put(hair,"\(a+7) 33 Q \(a+23) 122 \(t-6) 163 L \(t-40) 98 L \(t+10) 155 Q 343 66 \(a+7) 33")
        stroke(sheen,a+24,52,t-58,76,t-16,144,11)
        stroke(edge,a+24,90,t-81,142,t-9,158,2)
        stroke(shine,66,134,86,92,113,88,6)
        stroke(shine,114,89,120,79,140,77,4)
        stroke(shine,82,131,100,111,116,109,2)
        stroke(sheen,a-15,17,a-71,37,74,105,4)
        stroke(shine,t-65,73,t-53,85,t-46,105,4)
        if ink {
            stroke(edge,60,132,29,235,10+w,end,2)
            stroke(edge,68,188,42,end,7+w,end-10,3)
            stroke(edge,a-8,6,123,-8,51,103,2)
        } else if comic {
            put(edge,"70 101 L 104 56 L 92 87 L 137 59 L 90 118 L 94 92 L 62 146")
        }
    }

    func paint(speaking:Bool) {
        base()
        if !back {
            face()
            if !speaking { mouth(0) }
        }
        hairMass()
        if length>370 { knot() }
        if !back {
            if side { eye(266,-1) }
            else { eye(142,-1); eye(258,1) }
        }
    }
}

extension DirectorPortrait {
    private func contours(_ pen:PortraitPen,at pivot:Vec2) throws -> VectorArt {
        let draft=DirectorPart("头",0,0,pen.rows.joined(separator:"\n")).art
        let s=Double(size)/400
        let scale=AffineTransform.scale(view == .left ? -s : s,s)
        let transform=AffineTransform.translation(Vec2(-200,-400)).concatenated(scale)
            .concatenated(.translation(pivot))
        let art=draft.transformed(by:transform)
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
        // Both boundaries live in eye-local space and follow a blink.
        // A shadow below the upper lid and reflected light at the bottom
        // of the iris keep the moving highlights separate from the socket.
        for eye in pen.eyes {
            func tone(_ index:Int,_ other:String,_ edge:Double,_ down:Bool) {
                let base=art.shapes[index].fillHex
                let color="#"+other
                art.shapes[index].gradient=Gradient(stops:[
                    .init(offset:0,hex:base),.init(offset:edge-0.008,hex:base),
                    .init(offset:edge+0.008,hex:color),.init(offset:1,hex:color)
                ],start:Vec2(0.5,down ? 0 : 1),end:Vec2(0.5,down ? 1 : 0))
            }
            tone(eye.first+1,pen.comic ? "B6A6AD" : pen.ink ? "D7CDC2" : "C2BCCB",0.70,false)
            tone(eye.first+3,pen.glow,0.76,true)
        }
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
            if speaking,view != .front { head=head.withProfileEye(head.eyeGroups?.first) }
        }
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
