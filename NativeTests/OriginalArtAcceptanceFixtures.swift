import Foundation
import XCTest
@testable import Animuse

/// Hand-authored, test-only input in the actual production JSON schemas.
/// Not stock app art, an AI-generation receipt, or an iPhone render.
enum OriginalArtAcceptanceFixture {
    static let character = #"""
    {
      "pieces": [
        {"part":"远腿","x":-24,"y":-166,"limb":[-39,-98,-44,-26,-25,0],"paths":[
          "172334 M -53 -183 Q -30 -190 -9 -176 L -16 -91 L -25 -32 L -10 -13 L -14 0 L -67 0 L -73 -16 L -65 -31 L -56 -101 Z",
          "253951 M -48 -179 L -26 -176 L -36 -97 L -45 -39 L -58 -36 L -49 -101 Z",
          "293442 M -66 -31 L -28 -29 L -18 -15 L -13 -8 L -70 -9 Z",
          "586570 M -69 -8 L -13 -8 L -14 0 L -67 0 Z"
        ]},
        {"part":"远臂","x":-39,"y":-330,"limb":[-66,-250,-59,-185,-66,-165],"paths":[
          "213145 M -53 -342 Q -28 -339 -20 -321 L -43 -248 L -42 -190 L -51 -170 L -80 -169 L -79 -190 L -92 -245 Z",
          "334861 M -63 -319 L -51 -326 L -53 -249 L -50 -203 L -66 -208 L -74 -254 Z",
          "977D65 M -74 -190 L -51 -187 L -50 -169 Q -57 -155 -69 -157 L -79 -170 Z",
          "AD9A7C M -76 -171 L -59 -168 L -62 -162 L -74 -163 Z"
        ]},
        {"part":"躯干","x":0,"y":-258,"cel":[0,77,64,23],"paths":[
          "324A66 M -67 -331 Q -48 -358 -15 -355 L 24 -357 Q 59 -347 66 -323 L 82 -160 Q 23 -133 -66 -160 L -79 -224 Z",
          "1B2B42 M -66 -333 Q -51 -338 -40 -347 L -31 -267 L -25 -170 L -66 -160 L -79 -224 Z",
          "46617B M -27 -344 L -2 -354 L 24 -355 L 42 -318 L 28 -252 L 57 -171 L 20 -158 L -11 -173 L -24 -267 Z",
          "A97A52 M 12 -341 L 28 -336 L 37 -313 L 28 -289 L 19 -302 L 13 -319 Z",
          "6388A0 M -57 -321 L -53 -314 L -53 -264 L -48 -223 L -54 -221 L -61 -264 Z",
          "263D58 M 4 -224 L 47 -222 L 52 -210 L 38 -198 L 4 -199 Z",
          "A9895B M 11 -222 L 47 -220 L 49 -215 L 12 -215 Z"
        ]},
        {"part":"头","x":4,"y":-343,"paths":[
          "D2A77E M -45 -423 C -19 -454 26 -450 50 -432 L 65 -407 L 79 -392 L 65 -387 L 70 -374 Q 46 -341 19 -345 L 17 -330 L -21 -331 L -27 -357 L -43 -375 Z",
          "A87963 M -48 -422 L -25 -431 Q -21 -405 -15 -389 L 0 -370 L 18 -346 L 17 -330 L -21 -331 L -27 -357 L -43 -375 Z",
          "E9BA8E M 11 -413 Q 30 -434 48 -427 L 61 -411 L 70 -395 L 60 -395 L 48 -379 L 32 -372 L 23 -386 Z",
          "EECC9A M 60 -406 L 75 -392 L 65 -390 L 60 -394 Z",
          "492E38 M 31 -409 Q 43 -416 56 -408 L 54 -405 L 32 -404 Z",
          "F9DFBD M 35 -400 Q 44 -406 55 -400 L 52 -394 L 36 -394 Z",
          "1A273B M 46 -402 L 52 -401 L 51 -394 L 45 -394 Z",
          "6C4446 M 48 -373 Q 56 -377 63 -375 L 61 -372 L 48 -370 Z",
          "273B53 M -48 -403 L -54 -428 Q -40 -454 -12 -462 Q 31 -465 55 -435 L 64 -419 L 32 -424 L 10 -416 L -5 -392 L -22 -382 L -38 -386 Z",
          "455E78 M -48 -429 Q -29 -452 -9 -452 Q 25 -452 48 -431 L 19 -436 L -8 -432 L -28 -411 Z",
          "708FA3 M -44 -430 Q -27 -450 -10 -451 L -13 -445 Q -33 -435 -40 -421 Z"
        ]},
        {"part":"近腿","x":21,"y":-164,"limb":[32,-99,27,-26,45,0],"paths":[
          "23324A M 2 -181 Q 29 -180 57 -166 L 63 -111 L 54 -54 L 51 -28 L 68 -14 L 66 0 L 11 0 L 4 -17 L 10 -32 L 10 -96 Z",
          "394E66 M 13 -173 L 45 -168 L 46 -111 L 41 -56 L 34 -33 L 21 -41 L 25 -99 Z",
          "596A7C M 40 -110 L 46 -109 L 40 -70 L 35 -69 Z",
          "232A38 M 11 -32 L 52 -29 L 59 -16 L 68 -8 L 8 -8 L 4 -17 Z",
          "8A684C M 8 -8 L 68 -8 L 66 0 L 11 0 Z"
        ]},
        {"part":"近臂","x":36,"y":-323,"limb":[60,-247,53,-179,62,-152],"paths":[
          "3E5670 M 24 -342 Q 53 -347 67 -325 L 83 -247 L 76 -182 L 70 -165 L 43 -164 L 32 -182 L 38 -245 Z",
          "293E5B M 31 -330 L 43 -329 L 52 -250 L 48 -190 L 37 -188 L 38 -244 Z",
          "7191A4 M 61 -321 L 68 -324 L 80 -247 L 72 -188 L 66 -191 L 73 -248 Z",
          "BA8B69 M 42 -184 L 71 -181 L 77 -159 Q 70 -144 61 -142 L 45 -150 L 40 -169 Z",
          "E5AE7D M 59 -174 L 70 -172 L 73 -159 L 61 -148 L 54 -150 Z"
        ]},
        {"part":"衣领","x":9,"y":-324,"paths":[
          "AD704B M -21 -348 L 28 -346 L 40 -330 L 19 -313 L -18 -323 Z",
          "E0A773 M 4 -346 L 27 -346 L 37 -334 L 29 -332 L 13 -337 Z",
          "674333 M -20 -340 L -7 -337 L 4 -322 L -18 -323 Z"
        ]},
        {"part":"近袖口","x":56,"y":-192,"paths":[
          "60483B M 37 -203 L 75 -198 L 72 -181 L 40 -184 Z",
          "CC9E66 M 39 -202 L 74 -197 L 73 -193 L 39 -197 Z"
        ]},
        {"part":"耳饰","x":-9,"y":-370,"paths":[
          "AB8055 M -14 -377 L -4 -377 L -3 -367 L -11 -363 L -15 -369 Z",
          "F1C181 M -10 -376 L -6 -376 L -5 -372 L -9 -372 Z"
        ]}
      ]
    }
    """#

    static let scenery = #"""
    {
      "background":"172639",
      "landmark":"远站砖墙与拱窗",
      "pieces":[
        {"name":"远天冷雾", "depth":"far", "paths":[
          "182537 M 0 0 L 1920 0 L 1920 790 L 0 790 Z",
          "344960 M 0 516 Q 220 330 472 448 Q 660 382 892 538 Q 1200 438 1477 566 L 1920 540 L 1920 815 L 0 815 Z",
          "55657B M 0 597 Q 310 514 625 592 Q 920 520 1190 605 Q 1500 542 1920 612 L 1920 815 L 0 815 Z",
          "BBC6C7 M 1523 178 Q 1572 135 1618 178 Q 1582 220 1530 205 Z",
          "96A2AB M 1180 254 Q 1400 210 1633 250 Q 1475 266 1220 275 Z"
        ],"lights":[{"path":0,"to":"608298","angle":90},{"path":1,"to":"475B70","angle":90}]},
        {"name":"远站砖墙与拱窗", "depth":"mid", "paths":[
          "1B2738 M 258 438 L 258 788 L 1660 788 L 1660 486 L 1490 433 L 1490 310 L 1242 310 L 1232 421 L 868 418 L 752 356 L 614 360 L 530 416 Z",
          "2B4054 M 304 463 L 304 779 L 1610 779 L 1610 504 L 1468 464 L 1454 345 L 1274 345 L 1258 451 L 850 450 L 736 402 L 635 400 L 528 452 Z",
          "3D5367 M 298 537 L 1620 537 L 1620 558 L 298 558 Z",
          "EFAC62 M 670 556 L 670 636 L 750 636 L 750 556 Q 710 502 670 556 Z",
          "8D5A40 M 682 562 L 682 625 L 737 625 L 737 562 Q 708 528 682 562 Z",
          "EFC38A M 1340 555 L 1340 638 L 1399 638 L 1399 555 Q 1374 518 1340 555 Z",
          "9A654B M 1350 559 L 1350 627 L 1389 627 L 1389 559 Q 1373 532 1350 559 Z"
        ],"lights":[{"path":1,"to":"171F2E","angle":90},{"path":3,"to":"B86946","angle":90}]},
        {"name":"雨棚主梁和灯柱", "depth":"mid", "paths":[
          "111C2B M 0 113 L 844 188 L 1720 258 L 1920 306 L 1920 360 L 1160 314 L 616 271 L 0 212 Z",
          "344A60 M 0 188 L 793 229 L 1740 309 L 1920 342 L 1920 360 L 1160 314 L 616 271 L 0 213 Z",
          "1F2C3E M 494 246 L 523 252 L 528 892 L 493 893 Z",
          "415368 M 512 262 L 523 265 L 528 892 L 512 892 Z",
          "1D2A3B M 1481 336 L 1505 338 L 1508 846 L 1480 846 Z",
          "D89154 M 1160 311 L 1164 393 L 1153 391 L 1153 311 Z",
          "624933 M 1131 392 Q 1159 381 1189 391 L 1198 416 L 1119 416 Z",
          "FFDA90 M 1130 411 L 1191 411 L 1183 428 L 1138 428 Z",
          "875C43 M 344 259 L 519 299 L 515 309 L 335 267 Z"
        ],"lights":[{"path":1,"to":"1F3147","angle":0},{"path":7,"to":"F1A056","angle":90}]},
        {"name":"湿地倒影和暖光", "depth":"near", "paths":[
          "738196 M 0 791 L 1920 764 L 1920 1080 L 0 1080 Z",
          "2D4259 M 0 849 Q 432 828 697 842 Q 1034 801 1413 818 L 1920 836 L 1920 973 L 0 1020 Z",
          "6B5E59 M 882 808 Q 1094 786 1277 809 L 1539 1013 L 664 1001 Z",
          "8E7867 M 990 853 Q 1088 836 1242 852 L 1386 963 L 854 948 Z",
          "C7A17E M 1061 889 Q 1174 879 1287 901 L 1300 914 L 1051 909 Z",
          "DDB58D M 941 947 L 1340 956 L 1349 965 L 936 961 Z",
          "9BAAB6 M 306 897 L 701 872 L 698 881 L 302 910 Z",
          "617F97 M 556 988 L 704 967 L 770 972 L 549 1005 Z",
          "D1A980 M 1193 997 L 1469 1006 L 1481 1019 L 1188 1010 Z"
        ],"lights":[{"path":0,"to":"132334","angle":90},{"path":2,"to":"364451","angle":114},{"path":3,"to":"435064","angle":91}]},
        {"name":"左侧窗格开孔", "depth":"near", "foreground":true,"opacity":83,"paths":[
          "142032 M 0 71 L 302 54 L 318 1040 L 0 1080 Z",
          "53677B M 279 57 L 302 54 L 318 1040 L 292 1041 Z",
          "2F4158 M 0 683 L 313 663 L 313 696 L 0 720 Z",
          "8493A0 M 0 718 L 306 691 L 307 698 L 0 727 Z"
        ],"cutouts":["000000 M 27 191 L 261 178 L 266 629 L 34 652 Z"]}
      ]
    }
    """#
}

final class OriginalArtAcceptanceTests:XCTestCase {
    private static let place="雨站"

    private func fields(_ source:String) throws -> [String:Any] {
        try XCTUnwrap(JSONSerialization.jsonObject(with:Data(source.utf8)) as? [String:Any])
    }

    private func decode<T:Decodable>(_ type:T.Type,_ input:[String:Any]) throws -> T {
        try JSONDecoder().decode(type,from:JSONSerialization.data(withJSONObject:input,options:.sortedKeys))
    }

    private func recolor(_ paths:[String],to color:String = "546475") -> [String] {
        paths.map { color+String($0.dropFirst(6)) }
    }

    /// Independently redrawn planes, not a translated or mirrored profile
    /// and not an AI-generation receipt. Every other named piece stays
    /// registered to the same coat, accessories, and articulated joints.
    private var frontHead:[String] {[
        "D2A77E M -52 -423 Q 2 -459 55 -426 Q 65 -412 53 -371 Q 41 -345 20 -347 L 18 -329 L -18 -330 L -20 -348 Q -44 -353 -53 -377 Z",
        "A87963 M -52 -424 L -29 -432 Q -35 -406 -29 -386 L -20 -348 L -18 -330 L -39 -340 L -46 -366 L -55 -391 Z",
        "E9BA8E M -14 -418 Q 17 -439 43 -425 L 49 -405 L 42 -367 Q 26 -353 11 -352 L 3 -375 L -8 -382 Z",
        "273B53 M -53 -395 Q -64 -429 -47 -447 Q -17 -470 10 -461 Q 38 -464 56 -440 Q 70 -418 54 -388 L 46 -416 L 35 -429 L 4 -416 L -17 -427 L -29 -415 L -43 -396 Z",
        "455E78 M -50 -436 Q -32 -455 -8 -453 Q 21 -459 45 -435 L 20 -442 L -9 -440 L -32 -425 Z",
        "F9DFBD M -36 -400 Q -25 -406 -14 -400 L -17 -394 L -33 -394 Z",
        "1A273B M -26 -401 L -20 -401 L -21 -396 L -26 -396 Z",
        "492E38 M -36 -414 Q -24 -420 -13 -413 L -16 -411 L -34 -411 Z",
        "F9DFBD M 17 -400 Q 26 -406 39 -400 L 35 -394 L 18 -394 Z",
        "1A273B M 26 -401 L 32 -401 L 31 -396 L 26 -396 Z",
        "492E38 M 17 -414 Q 28 -420 40 -413 L 37 -411 L 19 -411 Z"
    ]}

    private var rearHead:[String] {[
        "A87963 M -40 -411 Q 4 -451 48 -410 L 42 -364 L 25 -349 L 18 -330 L -19 -330 L -23 -346 L -44 -373 Z",
        "273B53 M -58 -412 Q -63 -439 -43 -450 Q -27 -468 5 -464 Q 41 -466 60 -439 Q 70 -423 54 -392 L 39 -372 L 22 -361 L 5 -369 L -14 -358 L -35 -371 L -49 -383 Z",
        "455E78 M -50 -437 Q -31 -454 -4 -453 Q 22 -457 48 -437 L 31 -416 L 2 -395 L -18 -403 L -37 -395 L -48 -409 Z",
        "324A66 M -54 -423 L -45 -432 Q -48 -405 -35 -383 L -19 -374 L -18 -366 L -36 -374 L -49 -390 Z",
        "708FA3 M -33 -445 Q -13 -455 11 -450 L 30 -444 Q 8 -444 -15 -438 L -30 -429 Z",
        "455E78 M 27 -425 L 45 -437 L 50 -427 Q 41 -401 25 -391 L 12 -386 Z",
        "324A66 M 33 -400 L 51 -424 L 56 -423 Q 50 -402 40 -390 L 26 -382 Z",
        "273B53 M -34 -404 Q -24 -418 -13 -425 L -18 -407 L -20 -394 Z",
        "455E78 M -10 -439 L -3 -448 Q 17 -446 28 -440 L 10 -439 Z",
        "273B53 M -21 -387 L -9 -399 L -7 -379 L 2 -371 L -13 -374 Z",
        "324A66 M 13 -389 L 20 -393 L 18 -378 L 16 -370 L 7 -373 Z"
    ]}

    private func turnArt(head:[String]? = nil,eyes:[[Int]]? = nil,omitNearArmChain:Bool = false) throws -> [DirectorPart] {
        var source=try fields(OriginalArtAcceptanceFixture.character)
        var pieces=try XCTUnwrap(source["pieces"] as? [[String:Any]])
        let index=try XCTUnwrap(pieces.firstIndex { $0["part"] as? String == "头" })
        if let head {
            pieces[index]["paths"]=head
            pieces[index]["eyeGroups"]=eyes
        } else {
            // Put the profile eye, iris, brow in native eye-group order.
            // Make a native-safe gap above the eye in this independent input.
            var paths=try XCTUnwrap(pieces[index]["paths"] as? [String])
            paths.remove(at:4)
            paths.insert("492E38 M 31 -415 Q 43 -422 56 -414 L 54 -411 L 32 -410 Z",at:6)
            pieces[index]["paths"]=paths
            pieces[index]["eyeGroups"]=[[4,2,1,0]]
        }
        if omitNearArmChain {
            let arm=try XCTUnwrap(pieces.firstIndex { $0["part"] as? String == "近臂" })
            pieces[arm]["limb"]=nil
        }
        source["pieces"]=pieces
        return try decode(DirectorDrawing.self,source).parts()
    }

    func testPortraitInkFollowsTheLidWithoutChangingGazeOrSourcePaths() throws {
        let marks=[[5,2,1,1],[8,2,1,1]]
        let parts=try turnArt(head:frontHead,eyes:marks)
        var look=DirectorBoard.OriginalLook(key:.upperLeft,shadow:"#182442",mid:"#767A99",
            light:"#FFF4CE",accent:"#E2804F",air:"#688CA4",motif:"雨丝与铜扣")
        for original in [parts,parts.map { $0.lookingLeft() }] {
            let source=try XCTUnwrap(original.first { $0.joint=="头" })
            XCTAssertEqual(source.eyeGroups?.map(\.pupil),[1,1])
            let ink=try DirectorDrawing.finishPortrait(original,look:look,angle:.front)
            XCTAssertEqual(ink.eyes,2)
            let restored=try JSONDecoder().decode([DirectorPart].self,from:JSONEncoder().encode(ink.parts))
            let portrait=try XCTUnwrap(restored.first { $0.joint=="头" })
            XCTAssertEqual(portrait.eyeGroups,source.eyeGroups)
            XCTAssertEqual(portrait.art.bounds,source.art.bounds)
            XCTAssertEqual(portrait.art.shapes.map(\.commands),source.art.shapes.map(\.commands))
            for i in source.art.shapes.indices where i != 5 && i != 8 {
                XCTAssertEqual(portrait.art.shapes[i],source.art.shapes[i])
            }
            for i in [5,8] {
                let white=portrait.art.shapes[i]
                let pen=try XCTUnwrap(white.ink)
                XCTAssertEqual(pen.hiddenEdges,[2,3,4])
                XCTAssertEqual(pen.stops.map(\.command),[0,1,2,3])
                XCTAssertEqual(white.gradient?.stops?.count,4)
                XCTAssertEqual(pen.stops[0].width>pen.stops[1].width,i==5)
            }
            let rendered=try portrait.art.resolvingInk(at:0)
            XCTAssertGreaterThan(rendered.shapes.count,source.art.shapes.count)
            XCTAssertEqual(try DirectorDrawing.finishPortrait(restored,look:look).eyes,0)
            XCTAssertEqual(try DirectorDrawing.finishPortrait(original,look:look,previous:original).eyes,0)
            try DirectorDrawing.requireOriginalArtQuality(restored,angle:.front)
        }
        let profile=try turnArt(head:frontHead,eyes:[[8,2,1,1]]).map { piece -> DirectorPart in
            guard let eye=piece.eyeGroups?.first else { return piece }
            return piece.withProfileEye(eye)
        }
        let acted=try DirectorDrawing.finishPortrait(profile,look:look)
        let speaking=try XCTUnwrap(acted.parts.first(where:{ $0.joint=="头" }))
        XCTAssertEqual(speaking.profileEye?.pupil,1)
        XCTAssertNil(speaking.eyeGroups)
        let stroke=try XCTUnwrap(speaking.art.shapes[8].ink)
        XCTAssertGreaterThan(stroke.stops[0].width,stroke.stops[1].width)
        look.key = .diffuse
        let soft=try DirectorDrawing.finishPortrait(parts,look:look)
        XCTAssertEqual(soft.eyes,2)
        XCTAssertNil(soft.parts.first(where:{ $0.joint=="头" })?.art.shapes[5].gradient)
        XCTAssertEqual(try DirectorDrawing.finishPortrait(parts,look:look,angle:.back).eyes,0)
        let hidden=try turnArt(head:frontHead+["D2A77E M -41 -419 L -10 -419 L -10 -390 L -41 -390 Z"],eyes:marks)
        XCTAssertThrowsError(try DirectorDrawing.requireOriginalArtQuality(hidden))
        let skipped=try DirectorDrawing.finishPortrait(hidden,look:look)
        XCTAssertEqual(skipped.eyes,0)
        XCTAssertEqual(skipped.parts.map(\.art),hidden.map(\.art))
        let sheet=try DirectorDrawing.originalViewModelSheet(parts)
        XCTAssertTrue(sheet.contains("visible iris fills: #1A273B, #1A273B"))
        var swapped=frontHead
        swapped[6]="8C3434"+String(swapped[6].dropFirst(6))
        let drift=try turnArt(head:swapped,eyes:marks)
        try DirectorDrawing.requireOriginalArtQuality(drift,angle:.front)
        XCTAssertThrowsError(try DirectorDrawing.requireOriginalViewIdentity(drift,against:parts,angle:.front)) { error in
            XCTAssertTrue(error.localizedDescription.contains("虹膜"))
        }
        var blank=frontHead
        blank[6]="F9DFBD"+String(blank[6].dropFirst(6))
        let invisible=try turnArt(head:blank,eyes:marks)
        XCTAssertThrowsError(try DirectorDrawing.requireOriginalArtQuality(invisible))
    }

    func testOriginalViewsKeepPaintedIdentityThroughNativeAngleSwitchAndReopen() throws {
        let eyes=[[5,2,1,0],[8,2,1,0]]
        let primary=try turnArt()
        let front=try turnArt(head:frontHead,eyes:eyes)
        let rear=try turnArt(head:rearHead)
        XCTAssertEqual(primary.first(where:{ $0.joint=="头" })?.eyeGroups?.count,1)
        XCTAssertEqual(front.first(where:{ $0.joint=="头" })?.eyeGroups?.count,2)
        XCTAssertNil(rear.first(where:{ $0.joint=="头" })?.eyeGroups)
        let anchor=try DirectorIdentityAnchor(parts:primary)
        try anchor.validateAngle(front,against:primary)
        try anchor.validateAngle(rear,against:primary)
        try DirectorIdentityAnchor.checkOtherView(front,other:rear)
        let frontProof=try DirectorDrawing.requireOriginalViewIdentity(front,against:primary,angle:.front,pairedTurn:true)
        let rearProof=try DirectorDrawing.requireOriginalViewIdentity(rear,against:primary,angle:.back)
        XCTAssertEqual(frontProof.paintBands,3)
        XCTAssertEqual(rearProof.paintBands,3)
        XCTAssertEqual(frontProof.visibleEyes,2)
        XCTAssertEqual(rearProof.visibleEyes,0)
        XCTAssertGreaterThanOrEqual(frontProof.costumeDetails,1)

        let marks=[34],view=DirectorBoard.ActorView(actor:0,angle:.front)
        let back=DirectorBoard.ActorView(actor:0,angle:.back)
        let actor=DirectorBoard.Role(name:"检票员",design:"冷蓝雨衣，同一件铜色衣领和袖扣")
        var board=DirectorBoard(title:"檐下的背影",setting:Self.place,cast:[actor],
            shots:[nil,view,back,nil].enumerated().map { index,angle in
                .init(beat:"原地取景 \(index+1)",lens:"全景",moves:["静候"],end:marks,weight:1,actorView:angle)
            },lockedShotFrames:[48,48,48,48])
        board.originalLook = .init(key:.upperLeft,shadow:"#172639",mid:"#66809B",light:"#EADCC5",
                                   accent:"#E8A05F",air:"#324A66",motif:"雨棚拱窗和铜色袖扣")
        let brief="剧情成片：8秒，【雨站】检票员原地等车。取正面镜头。取背面镜头。切回原来方向。"
        func make(_ frontArt:[DirectorPart]) throws -> Project {
            try DirectorStage.compile(board,brief:brief,seconds:8,sources:[.drawing(primary)],
                original:Project(),includeScenery:false,actorAngles:[view:frontArt,back:rear])
        }
        let finished=try DirectorDrawing.finishPortrait(front,look:XCTUnwrap(board.originalLook),angle:.front)
        XCTAssertEqual(finished.eyes,2)
        let film=try ProjectFile.decode(JSONEncoder().encode(make(finished.parts)))
        let roots=try [nil,view,back].map { angle -> Layer in
            try XCTUnwrap(film.layers.first(where:{ layer in
                if let angle { return layer.tags.contains("director:angle:"+angle.angle.rawValue) }
                return layer.name==actor.name
            }))
        }
        let heads=try roots.map { root in
            try XCTUnwrap(film.layers.first(where:{ $0.parentID==root.id && $0.name.hasSuffix(" · 头") }))
        }
        let cuff=try roots.map { root in
            try XCTUnwrap(film.layers.first(where:{ $0.parentID==root.id && $0.name.hasSuffix(" · 近袖口") }))
        }
        let restored=try XCTUnwrap(heads[1].art)
        XCTAssertTrue(restored.hasInk)
        let motion=try XCTUnwrap(heads[1].pointAnimation)
        try motion.validate(for:restored)
        for key in motion.keys {
            let pose=try XCTUnwrap(heads[1].vectorArt(at:key.time))
            let resolved=try pose.resolvingInk(at:key.time,rest:restored)
            XCTAssertGreaterThan(resolved.shapes.count,restored.shapes.count)
        }
        XCTAssertEqual(Set(heads.map(\.id)).count,3)
        XCTAssertEqual(heads.map { $0.tags.contains(DirectorStage.eyeTag) },[true,true,false])
        XCTAssertTrue(heads.allSatisfy { !$0.boundBoneIDs.isEmpty })
        XCTAssertTrue(cuff.dropFirst().allSatisfy { $0.art?.shapes==cuff[0].art?.shapes })
        for (root,trim) in zip(roots,cuff) {
            let arm=try XCTUnwrap(film.layers.first(where:{ $0.parentID==root.id && $0.name.hasSuffix(" · 近臂") }))
            XCTAssertEqual(arm.boundBoneIDs.count,3)
            XCTAssertEqual(trim.boundBoneIDs,arm.boundBoneIDs)
        }
        XCTAssertTrue(roots.dropFirst().allSatisfy { $0.tags.contains("director:angle-owner:"+roots[0].id.uuidString) })
        let reflections=film.layers.filter { $0.name.hasSuffix(" · 环境反光") }
        let collars=film.layers.filter { $0.name.hasSuffix(" · 衣领 · 投影") }
        XCTAssertEqual(reflections.count,3)
        XCTAssertEqual(collars.count,3)
        let foot=try XCTUnwrap(film.layers.first { $0.tags.contains("director:foot-shadow:近脚") })
        XCTAssertEqual(foot.art?.shapes.first?.fillHex,board.originalLook?.shadow)
        XCTAssertTrue(roots[0].tags.contains { $0.hasPrefix("director:foot-shadow-proof:") })
        for (shot,visible) in [0,1,2,0].enumerated() {
            let time=film.frameClock.seconds(48*shot)
            var fixed=film
            fixed.camera.exposureFrameTime=time
            let current=Pose(project:fixed,time:time)
            let leg=try XCTUnwrap(film.layers.first { $0.parentID==roots[visible].id && $0.name.hasSuffix(" · 近腿") })
            let ankle=try XCTUnwrap(film.bone(leg.boundBoneIDs.last))
            let m=try XCTUnwrap(current.layerTransform[leg.id])
            let midpoint=(m.apply(current.boneHead(ankle))+m.apply(current.boneTail(ankle)))*0.5
            let contact=try XCTUnwrap(current.layerTransform[foot.id])
            XCTAssertEqual(contact.apply(.zero).x,midpoint.x,accuracy:1e-5)
            for delta in [-0.25,0.0,0.25] {
                let pose=Pose(project:fixed,time:max(0,time+delta/24))
                if delta<0,shot>0 {
                    let incoming=try XCTUnwrap(pose.layerTransform[foot.id])
                    XCTAssertEqual(incoming.apply(.zero).x,midpoint.x,accuracy:1e-5)
                }
                for group in [reflections,collars] {
                    let lit=group.filter { pose.isVisible($0) }
                    XCTAssertEqual(lit.count,1)
                    let receiver=try XCTUnwrap(lit.first?.maskStencils.first?.source)
                    XCTAssertEqual(film.layer(receiver)?.parentID,roots[visible].id)
                }
                XCTAssertEqual(heads.indices.filter { pose.isVisible(heads[$0]) },[visible])
            }
        }

        // First exercise structurally plausible misses through both the
        // same native evidence API used by the refined generation route. The
        // generic stage entry deliberately remains compatible with old art.
        let unmarked=try turnArt(head:frontHead)
        XCTAssertNoThrow(try anchor.validateAngle(unmarked,against:primary))
        XCTAssertThrowsError(try DirectorDrawing.requireOriginalViewIdentity(unmarked,against:primary,angle:.front))
        board.originalLook=nil
        let plain=try make(unmarked)
        XCTAssertFalse(plain.layers.contains { $0.tags.contains("director:local-light") ||
            $0.tags.contains("director:foot-contact-shadow") })
    }

    func testOriginalCrossViewRejectsCoveredEyesWrongActorAndHiddenPalette() throws {
        let eyes=[[5,2,1,0],[8,2,1,0]]
        let primary=try turnArt()
        let front=try turnArt(head:frontHead,eyes:eyes)
        let hiddenEyes=try turnArt(head:frontHead+[
            "D2A77E M -45 -420 L 44 -420 L 44 -390 L -45 -390 Z"
        ],eyes:eyes)
        XCTAssertEqual(hiddenEyes.first(where:{ $0.joint=="头" })?.eyeGroups?.count,2,
                       "Metadata remains plausible; the paint above both eye groups actually covers them")
        XCTAssertThrowsError(try DirectorDrawing.requireOriginalViewIdentity(hiddenEyes,against:primary,angle:.front))
        XCTAssertThrowsError(try DirectorDrawing.requireOriginalViewIdentity(front,against:primary,angle:.back))
        let unbound=try turnArt(head:frontHead,eyes:eyes,omitNearArmChain:true)
        XCTAssertNoThrow(try DirectorDrawing.requireOriginalViewIdentity(unbound,against:primary,angle:.front))
        XCTAssertThrowsError(try DirectorDrawing.requireOriginalViewIdentity(unbound,against:primary,angle:.front,pairedTurn:true))

        // Replace visible material with a new pigment while leaving every
        // old coat contour, gradient, joint, and costume part in place.
        let switched=front.map { part -> DirectorPart in
            guard part.joint=="躯干" else { return part }
            var art=part.art
            let cover=DirectorPart("躯干",0,-255,"952C18 M -68 -332 Q -45 -357 -14 -355 L 24 -357 Q 61 -346 66 -323 L 82 -160 Q 21 -133 -66 -160 L -79 -224 Z")
            let original=art.shapes
            for _ in 0..<5 { art.shapes+=original }
            art.shapes+=cover.art.shapes
            return part.withArt(art)
        }
        XCTAssertNoThrow(try DirectorIdentityAnchor(parts:primary).validateAngle(switched,against:primary),
                         "An area-weighted sum can still be dominated by the buried original pigment")
        XCTAssertThrowsError(try DirectorDrawing.requireOriginalViewIdentity(switched,against:primary,angle:.front)) { error in
            XCTAssertTrue((error as? DirectionFailure)?.message.contains("躯干") == true)
        }
        let differentHair=frontHead.enumerated().map { index,path in
            (index==3 || index==4) ? "923124"+String(path.dropFirst(6)) : path
        }
        let changed=try turnArt(head:differentHair,eyes:eyes)
        XCTAssertThrowsError(try DirectorDrawing.requireOriginalViewIdentity(changed,against:primary,angle:.front))
    }

    func testRetakeProtectsPaintedEyeSpacingIrisSidesAndCostumeOrder() throws {
        let groups=[[5,2,1,1],[8,2,1,1]]
        var paths=frontHead
        paths[9]="873935"+String(paths[9].dropFirst(6))
        let original=try turnArt(head:paths,eyes:groups)
        let head=try XCTUnwrap(original.firstIndex { $0.joint=="头" })
        let measurements=try DirectorDrawing.originalViewModelSheet(original)
        XCTAssertTrue(measurements.contains("Visible eye centres"))
        XCTAssertTrue(measurements.contains("近臂 two long bones"))
        XCTAssertTrue(measurements.contains("近袖口 visible trim"))
        let reversed=try turnArt(head:paths,eyes:Array(groups.reversed()))
        XCTAssertNoThrow(try DirectorDrawing.requireOriginalRetake(reversed,against:original))
        paths[6]="873935"+String(paths[6].dropFirst(6))
        paths[9]="1A273B"+String(paths[9].dropFirst(6))
        let swapped=try turnArt(head:paths,eyes:groups)
        XCTAssertThrowsError(try DirectorDrawing.requireOriginalRetake(swapped,against:original)) { error in
            XCTAssertTrue(error.localizedDescription.contains("虹膜"))
        }
        func shifted(_ dx:Double) throws -> [DirectorPart] {
            var parts=original,art=original[head].art
            for i in 5...10 {
                let eye=VectorArt(shapes:[art.shapes[i]])
                art.shapes[i]=eye.transformed(by:.translation(Vec2(i<8 ? dx : -dx,0))).shapes[0]
            }
            parts[head]=parts[head].withArt(art).withEyes(original[head].eyeGroups)
            XCTAssertEqual(parts[head].eyeGroups?.count,2)
            return parts
        }
        let close=try shifted(9),touchup=try shifted(1)
        XCTAssertNoThrow(try DirectorDrawing.requireOriginalRetake(touchup,against:original))
        XCTAssertThrowsError(try DirectorDrawing.requireOriginalRetake(close,against:original)) { error in
            XCTAssertTrue(error.localizedDescription.contains("眼距"))
        }
        let cuff=try XCTUnwrap(original.firstIndex { $0.joint=="近袖口" })
        func striped(_ upper:String,_ lower:String) -> [DirectorPart] {
            var parts=original
            parts[cuff]=DirectorPart("近袖口",56,-192,"""
            \(upper) M 37 -205 L 75 -205 L 75 -195 L 37 -195 Z
            \(lower) M 37 -195 L 75 -195 L 75 -185 L 37 -185 Z
            """)
            return parts
        }
        let approved=striped("60483B","CC9E66")
        XCTAssertNoThrow(try DirectorDrawing.requireOriginalRetake(striped("64473D","CE9F67"),against:approved))
        XCTAssertThrowsError(try DirectorDrawing.requireOriginalRetake(striped("CC9E66","60483B"),against:approved)) { error in
            XCTAssertTrue(error.localizedDescription.contains("近袖口"))
        }
    }

    func testOriginalHingeSplitSurvivesSmallCorrectionsAndRejectsDrift() throws {
        let primary=try turnArt()
        let front=try turnArt(head:frontHead,eyes:[[5,2,1,0],[8,2,1,0]])
        let arm=try XCTUnwrap(front.firstIndex { $0.joint=="近臂" })
        let original=try XCTUnwrap(front[arm].limb)
        func changing(_ hinge:Vec2) -> [DirectorPart] {
            var result=front
            result[arm]=front[arm].withLimb(.init(hinge:hinge,tip:original.tip,end:original.end))
            return result
        }
        let good=changing(original.hinge+Vec2(1,-2))
        XCTAssertNoThrow(try DirectorDrawing.requireOriginalViewIdentity(good,against:primary,angle:.front))
        let bad=changing(front[arm].pivot+Vec2(12,41))
        let chain=try XCTUnwrap(bad[arm].limb)
        XCTAssertTrue(chain.valid(from:bad[arm].pivot,in:bad[arm].art.bounds))
        XCTAssertLessThan(abs(original.hinge.y-chain.hinge.y),40)
        XCTAssertThrowsError(try DirectorDrawing.requireOriginalViewIdentity(bad,against:primary,angle:.front)) { error in
            XCTAssertTrue(error.localizedDescription.contains("肘"))
        }
        XCTAssertThrowsError(try DirectorDrawing.requireOriginalRetake(bad,against:front))
        let lost=try turnArt(head:frontHead,eyes:[[5,2,1,0],[8,2,1,0]],omitNearArmChain:true)
        XCTAssertThrowsError(try DirectorDrawing.requireOriginalRetake(lost,against:front))
    }

    func testDirectionalFinishKeepsTheDrawingAndDoesNotStackOnResume() throws {
        let parts=try decode(DirectorDrawing.self,fields(OriginalArtAcceptanceFixture.character)).parts()
        var look=DirectorBoard.OriginalLook(key:.upperLeft,shadow:"#182442",mid:"#767A99",
            light:"#FFF4CE",accent:"#E2804F",air:"#688CA4",motif:"雨丝与铜扣")
        let finished=try DirectorDrawing.finishMaterials(parts,look:look)
        XCTAssertGreaterThanOrEqual(finished.count,2)
        try DirectorDrawing.requireOriginalArtQuality(finished.parts)
        for (a,b) in zip(parts,finished.parts) {
            XCTAssertEqual(a.joint,b.joint)
            XCTAssertEqual(a.pivot,b.pivot)
            XCTAssertEqual(a.art.shapes.map(\.commands),b.art.shapes.map(\.commands))
            XCTAssertEqual(a.art.shapes.map(\.fillHex),b.art.shapes.map(\.fillHex))
            if DirectorPartLayout.base.contains(a.joint) { XCTAssertEqual(a.art,b.art) }
        }
        func plane(_ label:String,_ stack:[DirectorPart]) throws -> Gradient {
            let piece=try XCTUnwrap(stack.first { $0.joint==label })
            return try XCTUnwrap(piece.art.shapes.first?.gradient)
        }
        let collar=try plane("衣领",finished.parts),ear=try plane("耳饰",finished.parts)
        XCTAssertGreaterThan(try XCTUnwrap(collar.end).x,try XCTUnwrap(collar.start).x)
        XCTAssertGreaterThan(try XCTUnwrap(collar.end).y,try XCTUnwrap(collar.start).y)
        XCTAssertLessThan(try XCTUnwrap(ear.end).x,try XCTUnwrap(ear.start).x)
        XCTAssertLessThan(try XCTUnwrap(ear.end).y,try XCTUnwrap(ear.start).y)
        XCTAssertEqual(collar.stops?.count,4)
        XCTAssertEqual(collar.stops?.first?.hex,"#AD704B")
        XCTAssertEqual(ear.stops?.first?.hex,"#AB8055")
        XCTAssertEqual(ear.stops?.count,6)
        XCTAssertEqual(ear.fromHex,ear.toHex)
        XCTAssertNotEqual(ear.stops?[2].hex,ear.fromHex)
        let again=try DirectorDrawing.finishMaterials(finished.parts,look:look)
        XCTAssertEqual(again.count,0)
        XCTAssertEqual(again.parts.map(\.art),finished.parts.map(\.art))
        let saved=try JSONDecoder().decode([DirectorPart].self,from:JSONEncoder().encode(finished.parts))
        XCTAssertEqual(saved.map(\.art),finished.parts.map(\.art))
        look.key = .upperRight
        let reverse=try plane("衣领",DirectorDrawing.finishMaterials(parts,look:look).parts)
        XCTAssertLessThan(try XCTUnwrap(reverse.end).x,try XCTUnwrap(reverse.start).x)
        look.key = .overhead
        let overhead=try plane("衣领",DirectorDrawing.finishMaterials(parts,look:look).parts)
        XCTAssertEqual(overhead.end?.x,overhead.start?.x)
        look.key = .diffuse
        XCTAssertEqual(try DirectorDrawing.finishMaterials(parts,look:look).parts.map(\.art),parts.map(\.art))

        // Cover the accessory in the final native order. Hidden highlights
        // cannot be counted merely because their source path still exists.
        let cover=DirectorPart("头饰",0,-370,"3D4052 M -21 -382 L 5 -382 L 5 -359 L -21 -359 Z")
        look.key = .upperLeft
        let untouched=try DirectorDrawing.finishMaterials(parts,look:look,previous:parts+[cover])
        XCTAssertEqual(untouched.count,0,"Removing another layer does not authorise repainting the ear")
        let obscured=try DirectorDrawing.finishMaterials(parts+[cover],look:look)
        XCTAssertNil(obscured.parts.first(where:{ $0.joint=="耳饰" })?.art.shapes.first?.gradient)
    }

    func testPropValueContrastMustBelongToAdjoiningPlanesOnTheSubject() throws {
        func block(_ ink:String,_ a:Int,_ b:Int) -> String {
            "\(ink) M \(a) -48 L \(b) -48 L \(b) 48 L \(a) 48 Z"
        }
        let base=block("273449",-96,96),bright=block("D7B375",0,96)
        let joined=DirectorPropDrawing(paths:[base,bright,base,bright])
        XCTAssertNoThrow(try joined.checkedArt(requireVolume:true))
        let split=DirectorPropDrawing(paths:[block("273449",-96,-16),block("D7B375",16,96),
                                            block("273449",-96,-16),block("D7B375",16,96)])
        XCTAssertNoThrow(try split.checkedArt(requireVolume:false))
        XCTAssertThrowsError(try split.checkedArt(requireVolume:true))
        let stripes=DirectorPropDrawing(paths:(0..<24).map { i in
            block(i.isMultiple(of:2) ? "273449" : "D7B375",i*8-96,i*8-88)
        })
        XCTAssertThrowsError(try stripes.checkedArt(requireVolume:true))
        let detached=DirectorPropDrawing(paths:[block("696969",-96,40),block("273449",48,72),
                                               block("D7B375",72,96),block("696969",-96,40)])
        XCTAssertThrowsError(try detached.checkedArt(requireVolume:true))
    }

    func testFaceVolumeFollowsKeyLightAndPreservesEyeAndJawRegistration() throws {
        let parts=try turnArt(head:frontHead,eyes:[[5,2,1,1],[8,2,1,1]])
        let i=try XCTUnwrap(parts.firstIndex { $0.joint=="头" })
        let head=parts[i],source=head.art
        var look=DirectorBoard.OriginalLook(key:.upperLeft,shadow:"#182442",mid:"#767A99",
            light:"#FFF4CE",accent:"#E2804F",air:"#688CA4",motif:"雨丝与铜扣")
        var centers=[Double]()
        for key in [DirectorBoard.OriginalLook.Key.upperLeft,.overhead,.upperRight] {
            look.key=key
            let result=try DirectorDrawing.finishFaceVolume(parts,look:look,angle:.front)
            XCTAssertEqual(result.planes,1)
            let restored=try JSONDecoder().decode([DirectorPart].self,from:JSONEncoder().encode(result.parts))
            let face=restored[i],surface=face.art.shapes[0]
            let fill=try XCTUnwrap(surface.gradient),c=try XCTUnwrap(fill.start)
            centers.append(c.x)
            XCTAssertTrue(fill.isRadial)
            XCTAssertEqual(fill.end,c)
            XCTAssertEqual(fill.fromHex,source.shapes[0].fillHex.uppercased())
            XCTAssertNotEqual(fill.fromHex,fill.toHex)
            XCTAssertEqual(fill.stops?.map(\.offset),[0,0.88,0.896,1])
            XCTAssertEqual(face.art.shapes.map(\.commands),source.shapes.map(\.commands))
            XCTAssertEqual(Array(face.art.shapes.dropFirst()),Array(source.shapes.dropFirst()))
            XCTAssertEqual(face.eyeGroups,head.eyeGroups)
            XCTAssertEqual(face.pivot,head.pivot)
            let reflected=try XCTUnwrap(face.lookingLeft().art.shapes[0].gradient)
            let mirror=try XCTUnwrap(reflected.start)
            XCTAssertEqual(mirror.x,1-c.x,accuracy:1e-8)
            XCTAssertEqual(mirror.y,c.y,accuracy:1e-8)
            XCTAssertEqual(reflected.radius,fill.radius)
            XCTAssertEqual(reflected.stops,fill.stops)
            try DirectorDrawing.requireOriginalArtQuality(restored,angle:.front)
            try DirectorDrawing.requireOriginalRetake(restored,against:parts)
            let repeatPass=try DirectorDrawing.finishFaceVolume(restored,look:look)
            XCTAssertEqual(repeatPass.planes,0)
            XCTAssertEqual(repeatPass.parts[i].art,face.art)
        }
        XCTAssertLessThan(centers[0],centers[1])
        XCTAssertLessThan(centers[1],centers[2])
        XCTAssertEqual(try DirectorDrawing.finishFaceVolume(parts,look:look,angle:.back).planes,0)
        XCTAssertEqual(try DirectorDrawing.finishFaceVolume(parts,look:look,previous:parts).planes,0)
        let unmarked=try turnArt(head:frontHead)
        XCTAssertEqual(try DirectorDrawing.finishFaceVolume(unmarked,look:look).planes,0)
        // Leave the eyes visible while hiding the lower-face arc.
        let scarf=DirectorPart("前发",0,-382,"273B53 M -62 -393 L 65 -393 L 65 -325 L -62 -325 Z")
        let covered=try DirectorDrawing.finishFaceVolume(parts+[scarf],look:look)
        XCTAssertEqual(covered.planes,0)
        XCTAssertEqual(covered.parts[i].art,source)
        var authored=parts,cel=source
        cel.shapes[0].gradient=Gradient.ramp([(0,"#D2A77E"),(0.5,"#D2A77E"),(0.51,"#844532"),(1,"#844532")])
        authored[i]=head.withArt(cel)
        let kept=try DirectorDrawing.finishFaceVolume(authored,look:look)
        XCTAssertEqual(kept.planes,0)
        XCTAssertEqual(kept.parts[i].art,cel)
        look.key = .diffuse
        XCTAssertEqual(try DirectorDrawing.finishFaceVolume(parts,look:look).planes,0)
    }

    func testCloseupHighlightsKeepIrisIdentityAndMovingLockAddresses() throws {
        let eyes=[[5,2,1,1],[8,2,1,1]]
        let strand="273B53 M -7 -450 L 7 -450 L 4 -411 L 0 -404 L -5 -414 Z"
        var paths=frontHead+[strand]
        paths[9]="753A42"+String(paths[9].dropFirst(6))
        var parts=try turnArt(head:paths,eyes:eyes)
        let h=try XCTUnwrap(parts.firstIndex { $0.joint=="头" })
        let lock=DirectorPart.HairLock(first:11,count:1,root:Vec2(0,-449),tip:Vec2(0,-405),flex:75)
        parts[h]=parts[h].withHair([lock])
        XCTAssertEqual(parts[h].hair,[lock])
        let original=parts[h]
        var look=DirectorBoard.OriginalLook(key:.upperLeft,shadow:"#182442",mid:"#767A99",
            light:"#FFF4CE",accent:"#E2804F",air:"#688CA4",motif:"雨丝与铜扣")
        let volume=try DirectorDrawing.finishFaceVolume(parts,look:look,angle:.front)
        XCTAssertEqual(volume.planes,1)
        let jaw=try XCTUnwrap(volume.parts[h].art.shapes[0].gradient)
        let portrait=try DirectorDrawing.finishPortrait(volume.parts,look:look,angle:.front)
        XCTAssertEqual(portrait.eyes,2)
        let detail=try DirectorDrawing.finishHighlights(portrait.parts,look:look,angle:.front,previous:nil,
                                                        freshLids:portrait.eyes)
        XCTAssertEqual(detail.glints,2)
        XCTAssertEqual(detail.bands,1)
        let restored=try JSONDecoder().decode([DirectorPart].self,from:JSONEncoder().encode(detail.parts))
        let head=restored[h]
        XCTAssertEqual(head.hair,original.hair)
        XCTAssertEqual(head.eyeGroups,original.eyeGroups)
        XCTAssertEqual(head.art.shapes.map(\.commands),original.art.shapes.map(\.commands))
        XCTAssertEqual(head.art.shapes.map(\.fillHex),original.art.shapes.map(\.fillHex))
        let sheet=try DirectorDrawing.originalViewModelSheet(restored)
        XCTAssertTrue(sheet.contains("visible iris fills: #1A273B, #753A42"))
        try DirectorDrawing.requireOriginalArtQuality(restored,angle:.front)
        for i in [6,9] {
            let fill=try XCTUnwrap(head.art.shapes[i].gradient)
            XCTAssertTrue(fill.isRadial)
            XCTAssertEqual(fill.start,Vec2(0.34,0.33))
            XCTAssertEqual(fill.end,fill.start)
            XCTAssertEqual(fill.toHex,original.art.shapes[i].fillHex.uppercased())
        }
        let band=try XCTUnwrap(head.art.shapes[11].gradient)
        XCTAssertEqual(band.stops?.count,6)
        XCTAssertEqual(band.fromHex,band.toHex)
        // Move the root across the stage while the eyes blink. Both
        // effects must stay attached to their own animated point slots.
        var p=Project()
        p.duration=2
        p.fps=24
        let rig=try DirectorStage.install(.drawing(restored),name:"检票员",index:0,original:Project(),into:&p)
        let headIndex=try XCTUnwrap(rig.joints["头"])
        let actor=DirectorBoard.Role(name:"检票员",design:"铜扣雨衣")
        let board=DirectorBoard(title:"檐下",setting:Self.place,cast:[actor],shots:[
            .init(beat:"眨眼",lens:"近景",moves:["表情"],end:[34],weight:1)
        ])
        p.layers[rig.base].anim.x.setKey(time:0,value:0,easing:.linear)
        p.layers[rig.base].anim.x.setKey(time:1,value:200,easing:.linear)
        let body=p.layers[rig.base],clock=p.frameClock
        var animated=p.layers[headIndex]
        try DirectorStage.bakeHair(head,body:body,head:&animated,cuts:[0..<48],clock:clock)
        try DirectorStage.bakeEyes(head,body:body,head:&animated,actor:0,board:board,cuts:[0..<48],clock:clock)
        XCTAssertTrue(animated.tags.contains(DirectorStage.hairTag))
        XCTAssertTrue(animated.tags.contains(DirectorStage.eyeTag))
        p.layers[headIndex]=animated
        let saved=try ProjectFile.decode(JSONEncoder().encode(p))
        let closed=try XCTUnwrap(saved.layers[headIndex].vectorArt(at:clock.seconds(19)))
        XCTAssertEqual(closed.shapes[0].gradient,jaw)
        XCTAssertNotEqual(closed.shapes[11].commands,head.art.shapes[11].commands)
        // The editable gradient stays at rest. Only the render copy
        // reacts to the moving lock after points and skinning are posed.
        XCTAssertEqual(closed.shapes[11].motionShade?.kind,.strand)
        func renderedBand(_ frame:Int) throws -> Gradient {
            let pose=Pose.unprojected(project:saved,time:clock.seconds(frame))
            let layer=saved.layers[headIndex]
            let sample=try XCTUnwrap(VectorPointPose(layer:layer,pose:pose))
            let ink=try sample.renderedArt(layer:layer,pose:pose)
            return try XCTUnwrap(ink.shapes.compactMap(\.gradient).first { $0.stops?.count==6 })
        }
        let swing=try renderedBand(19)
        XCTAssertNotEqual(swing,band)
        XCTAssertEqual(swing.stops?.map(\.hex),band.stops?.map(\.hex))
        _=try renderedBand(47)
        _=try renderedBand(0)
        XCTAssertEqual(try renderedBand(19),swing)
        XCTAssertEqual(closed.shapes[11].gradient,band)
        for i in [6,9] {
            let iris=VectorArt(shapes:[closed.shapes[i]])
            let box=Rect.bounding(points:PointEditing.points(in:iris).map(\.position))
            XCTAssertEqual(box.height,0.4,accuracy:1e-5)
            XCTAssertEqual(closed.shapes[i].gradient,head.art.shapes[i].gradient)
        }
        let repeated=try DirectorDrawing.finishHighlights(restored,look:look,angle:.front,previous:nil,freshLids:2)
        XCTAssertEqual(repeated.glints+repeated.bands,0)
        XCTAssertEqual(repeated.parts.map(\.art),restored.map(\.art))
        let cover=DirectorPart("前发",0,-430,"273B53 M -9 -455 L 9 -455 L 9 -403 L -9 -403 Z")
        let hidden=try DirectorDrawing.finishHighlights(portrait.parts+[cover],look:look,angle:.front,
                                                        previous:nil,freshLids:2)
        XCTAssertEqual(hidden.bands,0)
        XCTAssertEqual(hidden.glints,2)
        look.key = .upperRight
        let right=try DirectorDrawing.finishHighlights(portrait.parts,look:look,angle:.front,previous:nil,freshLids:2)
        XCTAssertEqual(right.parts[h].art.shapes[6].gradient?.start,Vec2(0.66,0.33))
        var custom=portrait.parts
        var painted=custom[h].art
        painted.shapes[9].gradient=Gradient.night
        custom[h]=custom[h].withArt(painted)
        let kept=try DirectorDrawing.finishHighlights(custom,look:look,angle:.front,previous:nil,freshLids:2)
        XCTAssertEqual(kept.glints,0)
        XCTAssertNil(kept.parts[h].art.shapes[6].gradient)
        XCTAssertEqual(kept.parts[h].art.shapes[9].gradient,Gradient.night)
        look.key = .diffuse
        let soft=try DirectorDrawing.finishHighlights(portrait.parts,look:look,angle:.front,previous:nil,freshLids:2)
        XCTAssertEqual(soft.parts.map(\.art),portrait.parts.map(\.art))
    }

    func testLayeredHairUsesOnlyTheExposedInsetAndKeepsMotionSlots() throws {
        let base="273B53 M -7 -450 L 7 -450 L 4 -411 L 0 -404 L -5 -414 Z"
        let ribbon="6784A0 M -3 -445 L 1 -443 L 2 -422 L 0 -414 L -2 -424 Z"
        let dark="14233B M 3 -442 L 5 -440 L 4 -424 L 3 -423 Z"
        let raw=try turnArt(head:frontHead+[base,ribbon,dark],eyes:[[5,2,1,1],[8,2,1,1]])
        let h=try XCTUnwrap(raw.firstIndex { $0.joint=="头" })
        let lock=DirectorPart.HairLock(first:11,count:3,root:Vec2(0,-449),tip:Vec2(0,-405),flex:75)
        var parts=raw
        parts[h]=parts[h].withHair([lock])
        XCTAssertEqual(parts[h].hair,[lock])
        let look=DirectorBoard.OriginalLook(key:.upperLeft,shadow:"#182442",mid:"#767A99",
            light:"#FFF4CE",accent:"#E2804F",air:"#688CA4",motif:"雨丝与铜扣")
        func shine(_ source:[DirectorPart]) throws -> (parts:[DirectorPart],glints:Int,bands:Int) {
            try DirectorDrawing.finishHighlights(source,look:look,angle:.front,previous:nil,freshLids:0)
        }
        for original in [parts,parts.map { $0.lookingLeft() }] {
            let detail=try shine(original)
            XCTAssertEqual(detail.bands,1)
            let restored=try JSONDecoder().decode([DirectorPart].self,from:JSONEncoder().encode(detail.parts))
            let head=restored[h]
            XCTAssertEqual(head.hair,original[h].hair)
            XCTAssertEqual(head.eyeGroups,original[h].eyeGroups)
            XCTAssertEqual(head.art.shapes.map(\.commands),original[h].art.shapes.map(\.commands))
            for i in head.art.shapes.indices where i != 12 {
                XCTAssertEqual(head.art.shapes[i],original[h].art.shapes[i])
            }
            let fill=try XCTUnwrap(head.art.shapes[12].gradient)
            let stops=try XCTUnwrap(fill.stops)
            XCTAssertEqual(stops.count,6)
            XCTAssertEqual(fill.fromHex,fill.toHex)
            XCTAssertEqual((stops[2].offset+stops[3].offset)/2,(44*0.36-4)/31,accuracy:1e-6)
            XCTAssertEqual(try shine(restored).bands,0)
            try DirectorDrawing.requireOriginalArtQuality(restored,angle:.front)
        }
        let mask=DirectorPart("前发",0,-433,"273B53 M -6 -438 L 5 -438 L 5 -429 L -6 -429 Z")
        XCTAssertEqual(try shine(parts+[mask]).bands,0)
        var custom=parts,art=parts[h].art
        art.shapes[13].gradient=Gradient.night
        custom[h]=parts[h].withArt(art)
        XCTAssertEqual(try shine(custom).parts[h].art,art)
        art.shapes[13].gradient=nil
        art.shapes[13].fillHex="#6784A0"
        custom[h]=parts[h].withArt(art)
        XCTAssertEqual(try shine(custom).bands,0,"Two bright ribbons are ambiguous")
    }

    func testLocalLightSurvivesReflectionCutsAndReopen() throws {
        var parts=try turnArt()
        parts.append(DirectorPart("前发",0,-425,"273B53 M -32 -430 L 25 -436 L 5 -398 Z"))
        var p=Project()
        p.duration=2
        p.fps=24
        let cuts=[0..<24,24..<48]
        let rig=try DirectorStage.install(.drawing(parts),name:"雨站",index:0,original:Project(),into:&p)
        let h=try XCTUnwrap(rig.joints["头"])
        let fringe=try XCTUnwrap(rig.joints["前发"])
        p.layers[rig.base].anim.scaleX.setKey(time:0,value:-1.2)
        p.layers[rig.base].anim.scaleY.setKey(time:0,value:0.8)
        p.layers[rig.base].anim.rotation.setKey(time:0,value:13)
        p.layers[h].anim.rotation.setKey(time:0,value:-18)
        p.layers[h].anim.rotation.setKey(time:1,value:23)
        try DirectorStage.syncDetails(rig,in:&p)
        let look=DirectorBoard.OriginalLook(key:.upperLeft,shadow:"#172639",mid:"#66809B",light:"#EADCC5",
            accent:"#E8A05F",air:"#324A66",motif:"雨棚拱窗和铜色袖扣")
        func finish(_ key:DirectorBoard.OriginalLook.Key,allow:Bool=true) throws -> Project {
            var project=p,design=look
            design.key=key
            for _ in 0..<2 {
                try DirectorStage.installCharacterLight(design,rig:rig,actor:0,parts:parts,angles:[:],
                    cuts:cuts,allowOverlays:allow,in:&project)
            }
            return try ProjectFile.decode(JSONEncoder().encode(project))
        }
        for (key,ray) in [(DirectorBoard.OriginalLook.Key.upperLeft,Vec2(0.65,0.76)),
                          (.upperRight,Vec2(-0.65,0.76)),(.overhead,Vec2(0,1))] {
            let film=try finish(key)
            let lights=film.layers.filter { $0.name.hasSuffix(" · 前发 · 投影") }
            XCTAssertEqual(lights.count,1)
            let shade=try XCTUnwrap(lights.first)
            let caster=film.layers[fringe]
            XCTAssertEqual(shade.parentID,caster.id)
            XCTAssertEqual(shade.boundBoneIDs,caster.boundBoneIDs)
            XCTAssertEqual(shade.maskStencils,[MaskStencil(source:p.layers[h].id,excludeStrokes:true)])
            XCTAssertEqual(film.layers[h].art,p.layers[h].art)
            let order=film.sortedLayers.map(\.id)
            let slot=try XCTUnwrap(order.firstIndex(of:shade.id))
            XCTAssertLessThan(try XCTUnwrap(order.firstIndex(of:p.layers[h].id)),slot)
            XCTAssertLessThan(slot,try XCTUnwrap(order.firstIndex(of:caster.id)))
            XCTAssertEqual(shade.anim.x.keys.count,48)
            XCTAssertEqual(shade.anim.x.keys.dropFirst(23).first?.easing,.segmentStep)
            for frame in 0..<48 {
                let pose=Pose(project:film,time:film.frameClock.seconds(frame))
                let a=try XCTUnwrap(pose.layerTransform[caster.id])
                let b=try XCTUnwrap(pose.layerTransform[shade.id])
                XCTAssertLessThan((b.apply(.zero)-a.apply(.zero)).distance(to:ray*7),1e-5)
            }
        }
        let soft=try finish(.diffuse)
        XCTAssertFalse(soft.layers.contains { $0.name.hasSuffix(" · 投影") })
        XCTAssertTrue(soft.layers.contains { $0.name.hasSuffix(" · 环境反光") })
        let fallback=try finish(.upperLeft,allow:false)
        XCTAssertNotNil(fallback.layers[rig.shadow].art?.shapes.first?.gradient)
        XCTAssertFalse(fallback.layers.contains { $0.tags.contains("director:local-light") })
    }

    func testBodyInkFollowsExposedEdgesAndLeavesContactArtUntouched() throws {
        let parts=try decode(DirectorDrawing.self,fields(OriginalArtAcceptanceFixture.character)).parts()
        let look=DirectorBoard.OriginalLook(key:.upperLeft,shadow:"#182442",mid:"#767A99",
            light:"#FFF4CE",accent:"#E2804F",air:"#688CA4",motif:"雨丝与铜扣")
        let sash=DirectorPart("衣带",108,-276,"688CAA M 104 -281 L 143 -281 L 143 -210 L 104 -210 Z")
        let coat=DirectorPart("外衣",-29,-276,"""
        708CA8 M -54 -300 L 15 -300 L 15 -241 L -54 -241 Z
        485E78 M -42 -289 L -36 -289 L -39 -252 Z
        """)
        let input=parts+[sash,coat]
        let result=try DirectorDrawing.finishLinework(input,look:look)
        XCTAssertGreaterThanOrEqual(result.rims,4)
        XCTAssertGreaterThanOrEqual(result.folds,1)
        func pen(_ label:String,_ slot:Int,_ stack:[DirectorPart]) throws -> InkProfile {
            let layer=try XCTUnwrap(stack.first { $0.joint==label })
            return try XCTUnwrap(layer.art.shapes[slot].ink)
        }
        let full=try pen("衣带",0,result.parts)
        XCTAssertTrue(full.hiddenEdges.isEmpty)
        XCTAssertLessThan(full.stops[0].width,full.stops[2].width)
        let crease=try pen("外衣",1,result.parts)
        XCTAssertEqual(crease.hiddenEdges.count,2,"Only one long fold edge is accented")
        XCTAssertEqual(crease.stops.count,2)
        XCTAssertNotEqual(crease.stops[0].width,crease.stops[1].width)
        let reverse=DirectorPart("外衣",-29,-276,"""
        708CA8 M -54 -300 L 15 -300 L 15 -241 L -54 -241 Z
        485E78 M -42 -289 L -39 -252 L -36 -289 Z
        """)
        let reversed=try DirectorDrawing.finishLinework(parts+[sash,reverse],look:look)
        let other=try pen("外衣",1,reversed.parts)
        XCTAssertEqual(crease.hiddenEdges,[1,2])
        XCTAssertEqual(other.hiddenEdges,[2,3])
        XCTAssertGreaterThan(crease.stops[0].width,crease.stops[1].width)
        XCTAssertEqual(crease.stops.map(\.width),other.stops.map(\.width))
        for (a,b) in zip(input,result.parts) {
            XCTAssertEqual(a.art.bounds,b.art.bounds)
            XCTAssertEqual(a.art.shapes.map(\.commands),b.art.shapes.map(\.commands))
            XCTAssertEqual(a.art.shapes.map(\.fillHex),b.art.shapes.map(\.fillHex))
            if a.joint=="外衣" {
                XCTAssertEqual(a.art.shapes[0].gradient,b.art.shapes[0].gradient)
                let shade=try XCTUnwrap(b.art.shapes[1].gradient)
                XCTAssertEqual(shade.stops?.count,4)
                let start=try XCTUnwrap(shade.start),end=try XCTUnwrap(shade.end)
                XCTAssertLessThan(end.y,start.y)
                let flipped=try XCTUnwrap(reversed.parts.first { $0.joint=="外衣" })
                XCTAssertEqual(flipped.art.shapes[1].gradient,shade)
            } else {
                XCTAssertEqual(a.art.shapes.map(\.gradient),b.art.shapes.map(\.gradient))
            }
            if a.joint.hasSuffix("腿") {
                XCTAssertTrue(b.art.shapes.allSatisfy { $0.strokeHex==nil && $0.strokeWidth==0 })
            }
            try b.art.validateInk()
        }
        let repeated=try DirectorDrawing.finishLinework(result.parts,look:look)
        XCTAssertEqual(repeated.rims+repeated.folds,0)
        XCTAssertEqual(repeated.parts.map(\.art),result.parts.map(\.art))
        let cover=DirectorPart("饰物",110,-273,"936649 M 100 -290 L 126 -290 L 126 -200 L 100 -200 Z")
        let obscured=try DirectorDrawing.finishLinework(input+[cover],look:look)
        XCTAssertEqual(try pen("衣带",0,obscured.parts).hiddenEdges,[1,3,4])
        let pinned=try DirectorDrawing.finishLinework(input,look:look,previous:input+[cover])
        XCTAssertEqual(pinned.parts.map(\.art),input.map(\.art))
        let contact=try DirectorDrawing.finishLinework(input,look:look,protectContact:true)
        for (a,b) in zip(input,contact.parts) {
            let owner=DirectorPartLayout.owners[a.joint] ?? a.joint
            if ["近臂","远臂","躯干"].contains(owner) { XCTAssertEqual(a.art,b.art) }
        }
    }

    func testMotionShadeTracksSkirtCompressionWithoutTouchingUserPaint() throws {
        let look=DirectorBoard.OriginalLook(key:.upperLeft,shadow:"#182442",mid:"#767A99",
            light:"#FFF4CE",accent:"#E2804F",air:"#688CA4",motif:"雨丝与铜扣")
        let skirt=DirectorPart("裙摆",-29,-210,"""
        708CA8 M -54 -232 L 15 -232 L 15 -132 L -54 -132 Z
        485E78 M -42 -215 L -34 -215 L -38 -155 Z
        """)
        let materials=try DirectorDrawing.finishMaterials(try turnArt()+[skirt],look:look)
        let finish=try DirectorDrawing.finishLinework(materials.parts,look:look)
        let part=try XCTUnwrap(finish.parts.first { $0.joint=="裙摆" })
        let source=try JSONDecoder().decode(VectorArt.self,from:JSONEncoder().encode(part.art))
        XCTAssertEqual(source.shapes[0].motionShade?.kind,.cloth)
        XCTAssertEqual(source.shapes[1].motionShade?.kind,.crease)
        XCTAssertEqual(source.shadingMotion(from:source,stage:.identity),source)
        let rest=try XCTUnwrap(source.shapes[1].gradient)
        func boundary(_ fill:Gradient) throws -> Double {
            let stops=try XCTUnwrap(fill.stops)
            XCTAssertEqual(stops.count,4)
            return (stops[1].offset+stops[2].offset)/2
        }
        let neutral=try boundary(rest)
        for scale in [0.80,1.20] {
            let warped=source.transformed(by:.scale(1,scale))
            let frame=warped.shadingMotion(from:source,stage:.identity)
            let crease=try XCTUnwrap(frame.shapes[1].gradient)
            let edge=try boundary(crease)
            XCTAssertTrue(scale<1 ? edge<neutral : edge>neutral)
            XCTAssertEqual(crease.stops?.map(\.hex),rest.stops?.map(\.hex))
            XCTAssertEqual(frame.shapes.map(\.commands),warped.shapes.map(\.commands))
            XCTAssertEqual(frame.shapes.map(\.ink),source.shapes.map(\.ink))
            XCTAssertEqual(frame.bounds,warped.bounds)
        }
        let moved=source.transformed(by:.init(a:1,b:0,c:0.12,d:1,tx:30,ty:50))
        let normal=moved.shadingMotion(from:source,stage:.identity)
        let reflected=moved.shadingMotion(from:source,stage:.scale(-1,1))
        XCTAssertNotEqual(normal.shapes[0].gradient,reflected.shapes[0].gradient)
        XCTAssertEqual(normal.shapes[0].gradient?.stops?.map(\.hex),source.shapes[0].gradient?.stops?.map(\.hex))
        XCTAssertEqual(moved.shadingMotion(from:source,stage:.scale(0,1)),moved)
        let flat=source.transformed(by:.scale(1,0))
        XCTAssertEqual(flat.shadingMotion(from:source,stage:.identity),flat)
        var edited=source
        edited.shapes[0].gradient=Gradient.night
        edited.shapes[1].fillHex="#243040"
        XCTAssertTrue(edited.shapes.allSatisfy { $0.motionShade==nil })
        let custom=edited.transformed(by:.scale(1,0.8))
        XCTAssertEqual(custom.shadingMotion(from:edited,stage:.identity),custom)
        XCTAssertEqual(source,part.art)
    }

    func testSplitFoldCarriesOneTaperAcrossTheClosingCommand() throws {
        let parts=try turnArt()
        let look=DirectorBoard.OriginalLook(key:.upperLeft,shadow:"#182442",mid:"#767A99",
            light:"#FFF4CE",accent:"#E2804F",air:"#688CA4",motif:"雨丝与铜扣")
        let split="485E78 M -41 -269 L -42 -279 L -43 -289 L -35 -289 L -36 -279 L -37 -269 L -38 -259 L -39 -249 L -40 -259 Z"
        let reverse="485E78 M -41 -269 L -40 -259 L -39 -249 L -38 -259 L -37 -269 L -36 -279 L -35 -289 L -43 -289 L -42 -279 Z"
        func fold(_ path:String,covered:Bool=false) throws -> VectorShape {
            let coat=DirectorPart("外衣",-29,-276,"708CA8 M -54 -300 L 15 -300 L 15 -241 L -54 -241 Z\n"+path)
            let belt=DirectorPart("腰封",-39,-270,"4E2D22 M -48 -275 L -28 -275 L -28 -263 L -48 -263 Z")
            let layers=covered ? parts+[coat,belt] : parts+[coat]
            let result=try DirectorDrawing.finishLinework(layers,look:look)
            let item=try XCTUnwrap(result.parts.first { $0.joint=="外衣" })
            try item.art.validateInk()
            XCTAssertEqual(item.art.shapes.map(\.commands),coat.art.shapes.map(\.commands))
            return item.art.shapes[1]
        }
        let a=try fold(split),b=try fold(reverse)
        let forward=try XCTUnwrap(a.ink),back=try XCTUnwrap(b.ink)
        XCTAssertEqual(forward.hiddenEdges,[3,4,5,6,7])
        XCTAssertEqual(back.hiddenEdges,[3,4,5,6,7])
        func taper(_ ink:InkProfile,_ order:[Int]) throws -> [Double] {
            try order.map { i in try XCTUnwrap(ink.stops.first { $0.command==i }?.width) }
        }
        let widths=try taper(forward,[2,1,0,8,7])
        let reversed=try taper(back,[7,8,0,1,2])
        for (x,y) in zip(widths,reversed) { XCTAssertEqual(x,y,accuracy:1e-8) }
        XCTAssertTrue(zip(widths,widths.dropFirst()).allSatisfy { $0>$1 })
        XCTAssertNotNil(a.gradient)
        XCTAssertEqual(a.gradient,b.gradient)
        XCTAssertNil(try fold(split,covered:true).ink)
        XCTAssertNil(try fold("485E78 M -43 -289 L -35 -289 L -35 -249 L -43 -249 Z").ink)
    }

    func testOriginalArmGapBetweenQuarterPointsFailsWithOrWithoutSleeve() throws {
        let parts=try decode(DirectorDrawing.self,fields(OriginalArtAcceptanceFixture.character)).parts()
        let arm=DirectorPart("远臂",-39,-330,"""
        213145 M -52 -342 L -26 -342 L -26 -302 L -52 -302 Z
        213145 M -52 -296 L -26 -296 L -26 -156 L -52 -156 Z
        """).withLimb(.init(hinge:Vec2(-39,-250),tip:Vec2(-39,-185),end:Vec2(-39,-165)))
        let broken=parts.map { $0.joint=="远臂" ? arm : $0 }
        let sleeve=DirectorPart("远袖",-39,-300,"213145 M -52 -325 L -26 -325 L -26 -280 L -52 -280 Z")
        for candidate in [broken,broken+[sleeve]] {
            XCTAssertThrowsError(try DirectorDrawing.requireOriginalArtQuality(candidate)) { error in
                XCTAssertTrue(error.localizedDescription.contains("连续底色"))
            }
        }
    }

    func testOriginalCharacterPreservesRealEditablePartsAndRejectsFlatOrUnpaintedBind() throws {
        let drawings=try fields(OriginalArtAcceptanceFixture.character)
        let pieces=try XCTUnwrap(drawings["pieces"] as? [[String:Any]])
        let source=try decode(DirectorDrawing.self,drawings).parts()
        let proof=try DirectorDrawing.requireOriginalArtQuality(source)
        XCTAssertGreaterThanOrEqual(proof.headSamples,96)
        XCTAssertGreaterThanOrEqual(proof.bodySamples,96)
        XCTAssertEqual(proof.articulatedSites,16,"Both hands and feet retain four supported joints each")
        try DirectorStage.requireHandshakeArm(true,in:source)
        let actor=DirectorBoard.Role(name:"检票员",design:"冷蓝雨衣，暖铜袖扣和立体侧脸")
        var board = DirectorBoard(title:"檐下检票员",setting:Self.place,cast:[actor],shots:[
            .init(beat:"检票员在檐下等车",lens:"全景",moves:["静候"],end:[34],weight:1),
            .init(beat:"检票员挥手",lens:"全景",moves:["挥手"],end:[34],weight:1),
            .init(beat:"检票员放下手",lens:"全景",moves:["静候"],end:[34],weight:1)
        ])
        board.lockedShotFrames=[48,48,48]
        let look=DirectorBoard.OriginalLook(key:.upperLeft,shadow:"#182442",mid:"#767A99",
            light:"#FFF4CE",accent:"#E2804F",air:"#688CA4",motif:"雨丝与铜扣")
        let finished=try DirectorDrawing.finishLinework(source,look:look)
        XCTAssertGreaterThan(finished.rims,0)
        try DirectorDrawing.requireOriginalArtQuality(finished.parts)
        let compiled=try DirectorStage.compile(board,brief:"剧情成片：6秒，【雨站】检票员在檐下等车。检票员挥手。检票员放下手。",
                            seconds:6,sources:[.drawing(finished.parts)],original:Project(),includeScenery:false)
        let saved=try ProjectFile.decode(JSONEncoder().encode(compiled))
        let arm=try XCTUnwrap(saved.layers.first { $0.name==actor.name+" · 近臂" })
        let sleeve=try XCTUnwrap(saved.layers.first { $0.name==actor.name+" · 近袖口" })
        let body=try XCTUnwrap(saved.layers.first { $0.name==actor.name+" · 躯干" })
        XCTAssertEqual(arm.boundBoneIDs.count,3)
        let restored=try XCTUnwrap(arm.art)
        XCTAssertTrue(restored.hasInk)
        try restored.validateInk()
        XCTAssertGreaterThan(try restored.resolvingInk(at:0).shapes.count,restored.shapes.count)
        XCTAssertEqual(sleeve.boundBoneIDs,arm.boundBoneIDs);XCTAssertNotEqual(sleeve.id,arm.id)
        let range=try XCTUnwrap(body.art?.shapes.first?.gradient)
        XCTAssertEqual(range.stops?.count,4,"The cel shadows are stored on the editable native shape")
        let base=Pose.unprojected(project:saved,time:saved.frameClock.seconds(0))
        let gesture=Pose.unprojected(project:saved,time:saved.frameClock.seconds(72))
        let atRest=try XCTUnwrap(VectorPointPose(layer:sleeve,pose:base))
        let waving=try XCTUnwrap(VectorPointPose(layer:sleeve,pose:gesture))
        XCTAssertEqual(atRest.local,waving.local,"Drawing remains the same; bones move the sleeve")
        XCTAssertNotEqual(atRest.canvas,waving.canvas)

        var flat=drawings
        flat["pieces"]=try pieces.map { original -> [String:Any] in
            var row=original
            row["paths"]=recolor(try XCTUnwrap(row["paths"] as? [String]));row["cel"]=nil
            return row
        }
        let stillLayered=try decode(DirectorDrawing.self,flat).parts()
        XCTAssertEqual(stillLayered.map(\.joint),source.map(\.joint))
        XCTAssertThrowsError(try DirectorDrawing.requireOriginalArtQuality(stillLayered),"A valid contour count and layers do not provide real lighting")
        var dots=try XCTUnwrap(flat["pieces"] as? [[String:Any]])
        let headDot=try XCTUnwrap(dots.firstIndex { $0["part"] as? String == "头" })
        let bodyDot=try XCTUnwrap(dots.firstIndex { $0["part"] as? String == "躯干" })
        for (i,path) in [(headDot,"14191D M 29 -388 L 31 -388 L 31 -386 L 29 -386 Z"),
                         (bodyDot,"17212C M 17 -237 L 19 -237 L 19 -235 L 17 -235 Z")] {
            dots[i]["paths"]=try XCTUnwrap(dots[i]["paths"] as? [String])+[path]
        }
        let decorativeContrast=try decode(DirectorDrawing.self,["pieces":dots]).parts()
        XCTAssertThrowsError(try DirectorDrawing.requireOriginalArtQuality(decorativeContrast),
                             "A few true high-contrast pixels are not a connected lighting plane")
        let gap=try XCTUnwrap(pieces.firstIndex { $0["part"] as? String == "近臂" })
        var punched=pieces
        punched[gap]["paths"]=[
            "3E5670 M 24 -342 L 67 -342 L 69 -289 L 24 -289 Z",
            "BA8B69 M 30 -198 L 82 -198 L 79 -151 L 61 -142 L 34 -153 Z"
        ]
        // Same legal bounds/metadata: there is genuinely no fill around the
        // supplied elbow even though the shape's box contains it.
        let broken=try decode(DirectorDrawing.self,["pieces":punched]).parts()
        try DirectorStage.requireHandshakeArm(true,in:broken)
        XCTAssertThrowsError(try DirectorDrawing.requireOriginalArtQuality(broken))
        let composite=try pieces.flatMap { try XCTUnwrap($0["paths"] as? [String]) }
        XCTAssertThrowsError(try decode(DirectorDrawing.self,["pieces":[["part":"躯干","x":0,"y":-258,"paths":composite]]]).parts(),
                             "A composed card, even with attractive contours, is not an editable character rig")
    }

    func testOriginalSceneryInstallsMeasuredPlanesAndRejectsFlatOrOccludedDepth() throws {
        let payload=try fields(OriginalArtAcceptanceFixture.scenery)
        let art=try decode(DirectorScenery.self,payload)
        let marks=[34,53,71]
        let proof=try art.productionEvidence(marks:marks)
        XCTAssertGreaterThan(proof.far,0);XCTAssertGreaterThan(proof.mid,0);XCTAssertGreaterThan(proof.near,0)
        XCTAssertGreaterThan(proof.landmark,0);XCTAssertEqual(proof.markCount,marks.count)
        var plane=Project(name:"雨站原画结构验收")
        plane.canvasWidth=1920;plane.canvasHeight=1080;plane.duration=6;plane.fps=24
        try DirectorStage.stageLocations([Self.place,Self.place,Self.place],cuts:[0..<48,48..<96,96..<144],
            in:&plane,originalSets:[Self.place:art],productionMarks:[Self.place:marks])
        let reopened=try ProjectFile.decode(JSONEncoder().encode(plane))
        let rendered=reopened.renderOrder
        let ridge=try XCTUnwrap(rendered.first { $0.tags.contains("film-design-depth:far") })
        let landmark=try XCTUnwrap(rendered.first { $0.tags.contains("film-design-landmark") })
        let frame=try XCTUnwrap(rendered.first { $0.tags.contains("film-original-foreground") })
        XCTAssertLessThan(ridge.order,landmark.order);XCTAssertLessThan(landmark.order,frame.order)
        XCTAssertTrue(landmark.tags.contains("film-design-depth:mid"));XCTAssertTrue(frame.tags.contains("film-design-depth:near"))
        XCTAssertNotNil(ridge.art?.shapes.first?.gradient)
        XCTAssertTrue(landmark.art?.shapes.contains { $0.gradient != nil } ?? false)
        XCTAssertEqual(frame.maskStencils.count,1)
        let cutout=try XCTUnwrap(frame.maskStencils.first)
        XCTAssertEqual(cutout.operation,.subtract)
        XCTAssertNotNil(reopened.layer(cutout.source)?.art)

        let pieces=try XCTUnwrap(payload["pieces"] as? [[String:Any]])
        var flat=payload
        flat["pieces"]=try pieces.map { item -> [String:Any] in
            var row=item
            row["paths"]=recolor(try XCTUnwrap(row["paths"] as? [String]));row["lights"]=nil
            return row
        }
        let flatArt=try decode(DirectorScenery.self,flat)
        XCTAssertNoThrow(try flatArt.layers(),"Older jobs still use generic native path checks")
        XCTAssertThrowsError(try flatArt.productionEvidence(marks:marks))
        var hidden=payload,hiddenPieces=pieces
        let cover:[String:Any] = ["name":"误覆远景的实色挡板","depth":"mid","paths":[
            "6C625A M -5 -5 L 1925 -5 L 1925 1085 L -5 1085 Z"
        ]]
        hiddenPieces.insert(cover,at:1)
        hidden["pieces"]=hiddenPieces
        let hiddenArt=try decode(DirectorScenery.self,hidden)
        XCTAssertNoThrow(try hiddenArt.layers())
        XCTAssertThrowsError(try hiddenArt.productionEvidence(marks:marks),"Named far plane is not visible if covered later")
        let flattened=try pieces.flatMap { try XCTUnwrap($0["paths"] as? [String]) }
        let one=try decode(DirectorScenery.self,["background":"172639","pieces":[["name":"合成静帧","paths":flattened]]])
        XCTAssertThrowsError(try one.layers(),"A single merged scene is not an editable multi-plane set")
    }
}
