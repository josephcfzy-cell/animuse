import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
#if canImport(zlib)
import zlib
#endif

// Public model/host interfaces only. Linux substitutes independent SVG rendering,
// WAV decoding and FFmpeg for Metal/AVFoundation, never the actual runner.
enum PlannerKind { case builtin, onDevice, cloud }

/// Explicit network smoke test. The ordinary suite never reads a key.
actor GLM54LiveTest {
    static let enabled=Array(CommandLine.arguments.dropFirst())==["--glm54-live"]
    static let ownInk=enabled && ProcessInfo.processInfo.environment["ANIMUSE_GLM54_REVIEW_OWN_INK"]=="1"
    static let proofStages:Set<String>=["scenery","pencil","rehearsal","contactPass","prop","character","proportion","detail","polish","portraitPlanes","portraitInk","penReview","portraitSelect","focal","focalReview","insertReview","figureForm","setForm","insert","finish","posture","gripInk","claspInk","meeting","expression","actingRead","eyePass"]
    private var proofCount=0
    private var previousLimit=false
    private var previousProof:(String,Data)?
    private var repeatedStage:String?
    private var previousSerial=0
    private var repeatCause=""
    func recheckPreview(_ image:Data,invalid:Bool) throws {
        guard Self.ownInk,previousLimit || invalid,let (stage,prior)=previousProof,
              previousSerial==replies,repeatCause.isEmpty,
              image==prior,repeatedStage==nil else { throw FilmRequestError.failed }
        repeatedStage=stage
        repeatCause=invalid ? "invalid answer" : "truncated answer"
    }
    #if canImport(zlib)
    /// Decode independently from the writer. Only the single opaque
    /// RGB image produced for this request may travel in an ink review.
    private static func readProof(_ data:Data,width:Int,height:Int,panels:[Int],mirror:Bool,crops:Int) throws -> Int {
        let bytes=Array(data)
        func word(_ i:Int) -> Int { bytes[i..<(i+4)].reduce(0) { $0*256+Int($1) } }
        var offset=8
        func chunk(_ name:String) throws -> [UInt8] {
            let pos=offset+8
            guard pos+4<=bytes.count else { throw FilmRequestError.badResponse }
            let size=word(offset),last=pos+size
            guard last+4<=bytes.count,
                  String(decoding:bytes[(pos-4)..<pos],as:UTF8.self)==name else { throw FilmRequestError.badResponse }
            let checked=Array(bytes[(pos-4)..<last])
            guard crc32(0,checked,uInt(checked.count))==uLong(word(last)) else { throw FilmRequestError.badResponse }
            offset=last+4
            return Array(bytes[pos..<last])
        }
        let header=try chunk("IHDR")
        guard header.count==13,header.suffix(5).elementsEqual([8,2,0,0,0]) else { throw FilmRequestError.badResponse }
        let payload=try chunk("IDAT")
        guard !payload.isEmpty,try chunk("IEND").isEmpty,offset==bytes.count else { throw FilmRequestError.badResponse }
        let pitch=1+3*width
        var pixels=[UInt8](repeating:0,count:pitch*height)
        var length=uLong(pixels.count),used=uLong(payload.count)
        guard uncompress2(&pixels,&length,payload,&used)==Z_OK,
              length==pixels.count,used==payload.count else { throw FilmRequestError.badResponse }
        var distinct=0
        for y in 0..<height {
            let row=y*pitch
            guard pixels[row]==0 else { throw FilmRequestError.badResponse }
            for x in 0..<width {
                let i=row+3*x
                if pixels[i+1] != pixels[1] || pixels[i+2] != pixels[2] || pixels[i+3] != pixels[3] { distinct+=1 }
            }
        }
        if crops>0 {
            guard (1...2).contains(crops),width==416,height==446,panels.isEmpty,!mirror else {
                throw FilmRequestError.badResponse
            }
            for y in 234..<height {
                let row=pitch*y+1
                let blank:[Range<Int>]
                if y<242 { blank=[0..<416] }
                else if crops==2 { blank=[204..<212] }
                else { blank=[0..<106,310..<416] }
                for range in blank {
                    let gap=pixels[(row+3*range.lowerBound)..<(row+3*range.upperBound)]
                    guard gap.allSatisfy({ $0==216 }) else { throw FilmRequestError.failed }
                }
            }
            print("Online set panels · \(crops) crops · exact margins")
        }
        if mirror {
            guard width==480,height==480,panels.isEmpty else { throw FilmRequestError.badResponse }
            for y in 0..<240 {
                let top=y*pitch+1,bottom=(y+240)*pitch+1
                for column in 0..<480 {
                    let reflected=(column<240 ? 239 : 719)-column
                    for channel in 0..<3 where pixels[top+3*column+channel] != pixels[bottom+3*reflected+channel] {
                        throw FilmRequestError.failed
                    }
                }
            }
            print("Online mirrored portraits · 2 exact 240 square reflections · 2 selectable IDs")
        }
        if !panels.isEmpty {
            guard panels.count.isMultiple(of:2),panels.count>=6,panels.first==0 else {
                throw FilmRequestError.badResponse
            }
            var total=0,last=0
            for j in stride(from:0,to:panels.count,by:2) {
                let a=panels[j],b=panels[j+1]
                guard a>=last,a<b,b<=width,j==0 || a-last==8 else { throw FilmRequestError.badResponse }
                for y in 0..<height {
                    let row=y*pitch+1
                    let gap=pixels[(row+3*last)..<(row+3*a)]
                    guard gap.allSatisfy({ $0==216 }) else { throw FilmRequestError.badResponse }
                    if j>0 {
                        for x in a..<b {
                            let i=row+3*x
                            if pixels[i] != 216 || pixels[i+1] != 216 || pixels[i+2] != 216 { total+=1 }
                        }
                    }
                }
                last=b
            }
            guard width-last==4 else { throw FilmRequestError.badResponse }
            print("Online isolated layers · \(panels.count/2-1) columns · \(total) visible pixels · clean gutters")
        }
        return distinct
    }
    #endif

    /// Confirm the exact Messages payload before starting the transfer.
    /// No request headers, decoded provider data or credentials are logged.
    static func proofMessage(_ body:Data?,stage:String?,png:Data) throws -> String {
        guard Self.ownInk,let stage,Self.proofStages.contains(stage),let body,
              let json=try JSONSerialization.jsonObject(with:body) as? [String:Any],
              json["model"] as? String==CloudWire.GLM54Messages.model,
              let items=json["messages"] as? [[String:Any]],items.count==1,items[0]["role"] as? String=="user",
              let content=items[0]["content"] as? [[String:Any]],content.count==2,
              content[0]["type"] as? String=="text",let question=content[0]["text"] as? String,
              question.contains("VISUAL PROOF."),content[1]["type"] as? String=="image",
              let source=content[1]["source"] as? [String:String],source["type"]=="base64",
              source["media_type"]=="image/png",let payload=source["data"],Data(base64Encoded:payload)==png,
              (64...768*1024).contains(png.count),Array(png.prefix(8))==[137,80,78,71,13,10,26,10],
              String(decoding:png[12..<16],as:UTF8.self)=="IHDR",png[24]==8,png[25]==2 else {
            throw FilmRequestError.notConfigured
        }
        if stage=="penReview" {
            guard question.contains("Last pen group only."),question.contains("ID 0 box ") else {
                throw FilmRequestError.badResponse
            }
        }
        if stage=="prop" {
            guard question.contains("Visible object cells"),question.contains("locked paths and current pigment"),
                  question.contains("single-surface object") else { throw FilmRequestError.badResponse }
        }
        let w=png[16..<20].reduce(0) { $0*256+Int($1) }
        let h=png[20..<24].reduce(0) { $0*256+Int($1) }
        guard (1...480).contains(w),(1...480).contains(h) else { throw FilmRequestError.badResponse }
        if stage=="eyePass" {
            let panels=question.components(separatedBy:"\nGaze panel ").dropFirst()
            guard (2...4).contains(panels.count),w==480,h==(panels.count>2 ? 480 : 240),
                  question.contains("Your registered eyes before acting."),
                  question.contains("Measured cast and approved cues as data:") else { throw FilmRequestError.failed }
            var detail=[Double]()
            for (index,row) in panels.enumerated() {
                let first=String(row.prefix(while:{ !$0.isNewline }))
                guard first.hasPrefix("\(index) actor "),let last=first.split(separator:" ").last,
                      let span=Double(last),span>0 else { throw FilmRequestError.failed }
                if first.contains("eye group ") { detail.append(span) }
            }
            guard detail.isEmpty || (detail.count==2 && detail[0]==detail[1]) else { throw FilmRequestError.failed }
            print("Online gaze proof · \(panels.count) exact panels · \(detail.count) matched eye details")
        }
        if question.contains("Current head paint for a local value correction.") {
            guard stage=="detail",question.contains("Latest close-up to correct in place"),
                  let system=json["system"] as? String,
                  system.contains("\"tints\"") || system.contains("\"tone\""),
                  !question.contains("Your open lines before colour.") else { throw FilmRequestError.failed }
            print("Online value proof · current head at registered placement")
        }
        if question.contains("Right shows only your deposited paint") {
            guard stage=="character",w==480,[240,480].contains(h),
                  let system=json["system"] as? String,system.contains("LAST PAINT DELIVERY."),
                  question.contains("Deposited paint in original draft coordinates"),
                  question.contains("YOUR PENCIL SHEET."),!question.contains("Your open lines before colour.") else {
                throw FilmRequestError.failed
            }
            print("Online paint page · approved pencil and current rear paint on the same paper")
        }
        if question.contains("Right isolates only the layers awaiting joint repair") {
            guard stage=="character",w==480,[240,480].contains(h),
                  let system=json["system"] as? String,system.contains("DIRECT INK JOINT REPAIR."),
                  !question.contains("Your open lines before colour.") else { throw FilmRequestError.failed }
            print("Online contact proof · draft vs requested repair layers · same crop")
        }
        if question.contains("Check the lip registration on your current head.") {
            guard stage=="character",w==480,h==480,
                  question.contains("Indexed original head as data."),
                  question.contains("without (right) the submitted lip IDs"),
                  let system=json["system"] as? String,system.contains("FACIAL REGISTRATION."),
                  !question.contains("Your open lines before colour.") else { throw FilmRequestError.failed }
            print("Online lip registration image · current head, faceSurface and exact pair with and without lip paint")
        }
        if question.contains("Check the eye registration on your current head.") {
            let isolated=question.contains("Bottom right isolates these stationary contours")
            guard stage=="character",w==480,h==(isolated ? 480 : 240),
                  !isolated || question.contains("Editable underlay IDs for this request only"),
                  question.contains("Approved head geometry. Actual zero-based path numbers"),
                  question.contains("Right isolates only your declared faceSurface "),
                  let system=json["system"] as? String,system.contains("CHECK YOUR OWN EYE INDICES."),
                  !question.contains("Your open lines before colour.") else { throw FilmRequestError.failed }
            print("Online eye registration image · raw head and faceSurface in the same crop · isolated underlay \(isolated)")
        }
        if question.contains("Your open lines before colour.") {
            let combined=question.contains("LEFT is your original clear drawing sheet.")
            guard !combined || (stage=="character" && question.contains("RIGHT shows only your current scene") &&
                        question.contains("Lower right places the unfilled lines at the mark for shot ") &&
                        question.contains("Measured set paint (reference only).") && h>=416),
                  ["detail","character","scenery"].contains(stage),combined || max(w,h)==416,
                  question.contains("YOUR PENCIL SHEET."),let system=json["system"] as? String,
                  system.contains("INK AND COLOUR."),system.contains("PEN id"),system.contains("LOOP id id"),
                  !system.contains("YOUR PENCIL SHEET."),!system.contains("closed colored contours"),
                  !system.contains("Always close a contour") else { throw FilmRequestError.failed }
            if stage=="scenery" {
                guard w==416,h==234,question.contains("Entire 1920 by 1080 layout") else { throw FilmRequestError.failed }
            }
            let indexed=question.contains("CELL numbers only, distinct from pen numbers.")
            guard question.contains("Fields of surviving marks")==system.contains("RRGGBB AT fieldID") else {
                throw FilmRequestError.failed
            }
            guard indexed==system.contains("RRGGBB CELL id"),
                  !system.contains("CELL numbers only, distinct from pen numbers.") else { throw FilmRequestError.failed }
        }
        if question.contains("Temporary construction sheet.") {
            guard stage=="pencil",max(w,h)==416,
                  let prompt=json["system"] as? String,prompt.hasPrefix("CLEAN DRAWING OVER YOUR OWN CONSTRUCTION."),
                  question.contains("Underlay. Your own guide equations on full paper."),
                  !question.contains("Open line numbers on the supplied draft"),
                  !question.contains("YOUR PENCIL SHEET.") else { throw FilmRequestError.failed }
            print("Online draw-through · current construction only · no contours from first alternative")
        }
        if question.contains("Your reserved pencil regions.") {
            guard stage=="pencil",w==480,h==240 || h==480,let prompt=json["system"] as? String,
                  prompt.hasPrefix("LOCAL PENCIL REDRAW."),
                  question.contains("Row @0, paper bounds "),(h==480)==question.contains("Row @1, paper bounds "),
                  question.contains("lifted IDs"),!question.contains("Open line numbers on the supplied draft") else {
                throw FilmRequestError.failed
            }
        }
        if question.contains("Original pencil inspection.") {
            let panels=question.components(separatedBy:"\nPencil panel ").dropFirst()
            let n=panels.count
            guard stage=="pencil",w==480,h==(n>2 ? 480 : 240),(2...4).contains(n),
                  question.contains("Open line numbers on the supplied draft"),
                  !question.contains("YOUR MOVING PAINT."),!question.contains("relaxed bind pose"),
                  question.contains("Pencil panel 0 upper left bounds ") else { throw FilmRequestError.failed }
            let rectangles=try panels.map { piece -> [Int] in
                guard let a=piece.range(of:" bounds ["),let b=piece[a.upperBound...].firstIndex(of:"]") else {
                    throw FilmRequestError.failed
                }
                let e=piece[a.upperBound..<b].split { $0=="," || $0.isWhitespace }.compactMap { Int($0) }
                guard e.count==4,e[0]<e[2],e[2]-e[0]==e[3]-e[1] else { throw FilmRequestError.failed }
                return e
            }
            let first=rectangles[0]
            if question.contains("The entire left column") {
                guard n>=3,rectangles[2]==[first[0],first[3],first[2],2*first[3]-first[1]] else {
                    throw FilmRequestError.failed
                }
            } else if question.contains("The entire top row") {
                guard n>=3,rectangles[1]==[first[2],first[1],2*first[2]-first[0],first[3]] else {
                    throw FilmRequestError.failed
                }
            } else if question.contains("Two independent options at matching scale.") {
                guard (n==2 || n==4),rectangles[1]==first,(n==2 || rectangles[2]==rectangles[3]),
                      let system=json["system"] as? String,system.contains("ASSESS TWO TAKES."),
                      question.contains("Left column A, IDs 0"),question.contains("Right column B, IDs") else {
                    throw FilmRequestError.failed
                }
                if question.contains("Each continuous column") {
                    guard n==4,rectangles[2]==[first[0],first[3],first[2],2*first[3]-first[1]] else {
                        throw FilmRequestError.failed
                    }
                }
            }
        }
        if stage=="focal" {
            guard w==480,h==480,question.contains("Your chosen portrait and its two eye boards"),
                  question.contains("Eye board 0, local 0…960"),question.contains("Eye board 1, local 0…960"),
                  question.contains("Lower left eye board 0, lower right eye board 1"),
                  question.contains("rim reference 0"),question.contains("mobile reference 0") else {
                throw FilmRequestError.badResponse
            }
        } else if stage=="focalReview" {
            guard w==480,h==480,question.contains("Your eye drawing before and after"),
                  question.contains("Left column take 0, right column take 1") else { throw FilmRequestError.badResponse }
        }
        if stage=="insertReview" {
            guard w==480,h==240 || h==480,question.contains("Your set close-ups in identical windows"),
                  question.contains("Left column original, right column revised"),
                  question.contains("Row 1 = id "),(h==480)==question.contains("Row 2 = id ") else {
                throw FilmRequestError.badResponse
            }
        }
        if stage=="insert" || stage=="setForm" {
            guard w==416,h==234 || h==446,
                  !question.contains("Repair structure in edits"),!question.contains("as quad for new paint"),
                  !question.contains("put \"gaze\":[[localShot,actorNumber,firstPathIndex,count]]"),
                  question.contains(stage=="insert" ? "Return patches only, using window IDs" :
                                    "Decide redraw and keep for the listed contour IDs") else { throw FilmRequestError.badResponse }
            if stage=="insert" {
                guard let map=question.range(of:"Shared stage map [window ID",options:.backwards),
                      let start=question[map.upperBound...].firstIndex(of:"\n"),
                      let stop=question[start...].range(of:"\nCURRENT WINDOWS."),
                      let rows=try? JSONDecoder().decode([[Int]].self,from:Data(question[start..<stop.lowerBound].utf8)),
                      !rows.isEmpty,rows.enumerated().allSatisfy({ i,row in
                          row.count==7 && row[0]==i && row[1]>=0 && row[2]>=0 && row[3]>=row[2] && row[6]>0
                      }) else { throw FilmRequestError.badResponse }
                print("Online insert overview · \(rows.count) local grids on the same painted set")
            }
        }
        if stage=="expression" {
            guard w==480,h==240,
                  question.contains("Left is the complete resting head."),
                  question.contains("Right is the same mouth at higher magnification"),
                  question.contains("Resting ink weight in point units"),
                  question.contains("Exposed vertical bands."),
                  question.contains("Actor and visible shot data:") else { throw FilmRequestError.badResponse }
        }
        if stage=="actingRead" {
            guard w==480,h==480,question.contains("Right column is your performed head and mouth"),
                  question.contains("Current pose offsets from REST"),
                  question.contains("Painted vertical extents"),
                  question.components(separatedBy:"Exposed vertical bands.").count>=3,
                  let marker=question.range(of:"\nDisplayed pose ID ",options:.backwards),
                  let n=Int(question[marker.upperBound...].prefix(while:{ $0.isNumber })),
                  (1...12).contains(n) else { throw FilmRequestError.badResponse }
            print("Online acting sheet · pose \(n) · equal-scale heads and detail pair")
        }
        if ["detail","polish","portraitSelect"].contains(stage) {
            // Decode the actual outgoing data. Screen order can differ
            // from the original IDs used to place the two eye groups.
            let tag="\nEye depth [signed yaw, screen left ID, screen right ID, near ID, far ID, far width as % of near] "
            for field in question.components(separatedBy:tag).dropFirst() {
                guard let end=field.firstIndex(of:"]"),
                      let row=try? JSONDecoder().decode([Int].self,from:Data(field[...end].utf8)),
                      row.count==6,(-89...89).contains(row[0]),row[0] != 0,
                      [row[1],row[2]].sorted()==[0,1],
                      row[3]==row[row[0]>0 ? 1 : 2],row[4]==row[row[0]>0 ? 2 : 1],row[5]>=0 else {
                    throw FilmRequestError.badResponse
                }
                print("Online eye perspective · \(stage) · yaw \(row[0]) · near \(row[3]) far \(row[4]) · projected \(row[5])%")
            }
        }
        if ["detail","polish","portraitPlanes","portraitInk"].contains(stage) {
            let eyes=question.contains("One portrait with matched eye crops")
            let linePair=question.contains("Registered pencil and colour.")
            let pairCorrection=question.contains("Current portrait before eye registration.")
            let crops=eyes || linePair || pairCorrection || question.contains("One portrait at four scales")
            guard crops==(w==480 && h==480) else { throw FilmRequestError.badResponse }
            if pairCorrection {
                let title="Crop squares in local units [left,top,side] "
                guard stage=="detail",question.contains("Latest close-up to correct in place"),
                      let prompt=json["system"] as? String,prompt.contains("LOCAL CLOSE DRAWING."),
                      prompt.contains("eyeLayout"),prompt.contains("whiteH="),prompt.contains("fixedH="),
                      let start=question.range(of:title,options:.backwards),
                      let end=question[start.upperBound...].firstIndex(of:"\n"),
                      let boxes=try? JSONDecoder().decode([[Double]].self,from:Data(question[start.upperBound..<end].utf8)),
                      boxes.count==4,boxes.allSatisfy({ $0.count==3 && $0[2]>0 }),
                      boxes[2][2]==boxes[3][2] else { throw FilmRequestError.badResponse }
                print("Online eyes at measured failure · 2 equal-scale crops · raw stage before masking")
            } else if linePair {
                let moving=question.contains("Lower right is an attachment test from your head motion.")
                let key=moving ? "Lower left is the resting paint enlarged at " : "Shared lower bounds "
                guard stage=="polish",question.contains("Open stroke IDs on this head paper only"),
                      let start=question.range(of:key,options:.backwards),
                      let end=question[start.upperBound...].firstIndex(of:"]"),
                      let rect=try? JSONDecoder().decode([Int].self,from:Data(question[start.upperBound...end].utf8)),
                      rect.count==4,rect.allSatisfy({ (0...960).contains($0) && $0%4==0 }),
                      rect[2]-rect[0]==480,rect[3]-rect[1]==480 else { throw FilmRequestError.badResponse }
                print("Online pencil pair · same 960 square and 480 crop · \(rect)")
                if moving {
                    guard let begin=question.range(of:"Key [clockwise degrees,pivot x,pivot y,crop side] ",options:.backwards),
                          let end=question[begin.upperBound...].firstIndex(of:"]"),
                          let numbers=try? JSONDecoder().decode([Int].self,from:Data(question[begin.upperBound...end].utf8)),
                          numbers.count==4,(-360...360).contains(numbers[0]),numbers[0] != 0,numbers[3]>0,
                          question.contains("original UNTURNED portrait grid") else { throw FilmRequestError.badResponse }
                    print("Online moving join in Messages · authored head angle \(numbers[0]) · paper span \(numbers[3])")
                }
            } else if crops {
                let names=eyes ? ["Upper right eye index 0 ","Lower left eye index 1 ","Lower right resting mouth "] :
                    ["Upper right face ","Lower left eye region ","Lower right attachment "]
                var sides=[Int]()
                for name in names {
                    guard let info=question.range(of:name,options:.backwards),
                          let close=question[info.upperBound...].firstIndex(of:"]"),
                          let data=question[info.upperBound...close].data(using:.utf8),
                          let rect=try? JSONDecoder().decode([Int].self,from:data),rect.count==4,
                          rect.allSatisfy({ (0...960).contains($0) }),rect[2]>rect[0],
                          rect[2]-rect[0]==rect[3]-rect[1] else { throw FilmRequestError.badResponse }
                    sides.append(rect[2]-rect[0])
                }
                if eyes {
                    guard stage=="portraitInk",sides.count==3,sides[0]==sides[1],
                          sides.allSatisfy({ $0<550 }) else { throw FilmRequestError.badResponse }
                    print("Online paired eye windows · \(sides[0]) units each · mouth \(sides[2]) units")
                }
            }
        }
        if stage=="contactPass" {
            guard w==480,h==480,question.contains("Your actual stride in one common stage crop"),
                  question.contains("Release, apex, landing"),question.contains("previousSteps"),
                  question.contains("0 upper left"),question.contains("3 lower right") else { throw FilmRequestError.failed }
        }
        if stage=="rehearsal" {
            guard w==480,h==480,question.contains("Your staged actor in motion."),
                  question.contains("0 upper left 0%"),question.contains("3 lower right 100%"),
                  question.contains("chronological poses") else { throw FilmRequestError.badResponse }
        }
        if question.contains("One finish group in isolation.") {
            let key="Editable run ID "
            guard stage=="finish",w==480,h==480,
                  let system=json["system"] as? String,system.contains("LOCAL FINISH REDRAW."),
                  question.contains("Repair this run."),question.contains("Lower head square [left,top,side]"),
                  let start=question.range(of:key,options:.backwards),
                  let run=Int(question[start.upperBound...].prefix(while:{ $0.isNumber })),(0..<32).contains(run),
                  question.contains("\"run\":\(run),") || question.contains("\"run\":\(run)}"),
                  !question.contains("Your approved figure AFTER silhouette corrections.") else { throw FilmRequestError.badResponse }
            let lips=question.contains("omit only the affected lip ink")
            guard lips==question.contains("The measured covering stroke interrupted your own lip support.") else {
                throw FilmRequestError.badResponse
            }
            print("Online finish pair · run \(run) · 2 matched scales · hidden lip ink \(lips)")
        }
        if question.contains("Your approved figure AFTER silhouette corrections.") {
            guard stage=="finish" else { throw FilmRequestError.badResponse }
            if let view=question.range(of:"At right are ",options:.backwards),
               question[view.upperBound...].contains("magnified windows from the SAME painted contours") {
                let notes=question[view.upperBound...]
                guard let count=Int(notes.prefix(while:{ $0.isNumber })),(2...4).contains(count),
                      h==416,w>212,notes.components(separatedBy:"\nWindow ").count==count+1,
                      notes.contains(count==2 ? "1 per row" : "2 per row") else { throw FilmRequestError.badResponse }
            }
        }
        if stage=="penReview" {
            guard question.contains("previously exposed face paint") else { throw FilmRequestError.badResponse }
            if question.contains("Last pen group. Left BEFORE, right AFTER.") {
                guard w==480,(h==240 || h==480),
                      (h==480)==question.contains("Lower pair magnifies the same region") else { throw FilmRequestError.badResponse }
            }
        }
        let mirror=stage=="portraitSelect" && question.contains("The lower row is a mirror check of the same two faces")
        if stage=="portraitSelect" {
            guard w==480,h==480,
                  question.contains("Portrait candidates in matching crops"),question.contains("Portrait paint index."),
                  question.contains("Take 0"),question.contains("Take 1"),
                  question.contains("0 upper left, 1 upper right"),
                  mirror != question.contains("2 lower left"),
                  !mirror || (!question.contains("Take 2\n") && question.contains("Only the TOP two views are selectable.")) else {
                throw FilmRequestError.badResponse
            }
        }
        #if canImport(zlib)
        var panels=[Int]()
        let marker="Panel pixel intervals [start,end) from left to right\n"
        if let proof=question.range(of:"VISUAL PROOF.",options:.backwards),
           let header=question[proof.upperBound...].range(of:marker) {
            let keys=question[header.upperBound...].prefix(while:{ $0 != "\n" }).split(separator:" ")
            panels=keys.compactMap { Int($0) }
            guard ["pencil","proportion","character","figureForm"].contains(stage),
                  panels.count==keys.count,!panels.isEmpty,
                  let caption=question[proof.upperBound...].range(of:"of THAT SAME actor, in order "),
                  let stop=question[caption.upperBound...].range(of:". All share the same scale"),
                  caption.upperBound<=stop.lowerBound,stop.lowerBound<header.lowerBound else { throw FilmRequestError.badResponse }
            let names=question[caption.upperBound..<stop.lowerBound].components(separatedBy:", ")
            guard names.count*2+2==panels.count,Set(names).count==names.count,
                  names.allSatisfy({ DirectorPartLayout.base.contains($0) }) else { throw FilmRequestError.badResponse }
            for (front,back) in [("近臂","远臂"),("近腿","远腿")] {
                if let a=names.firstIndex(of:front),let b=names.firstIndex(of:back) {
                    guard b==a+1 else { throw FilmRequestError.badResponse }
                    print("Online paired layers · \(stage) · \(front) \(back) adjacent · same scale")
                }
            }
        }
        var crops=0
        if ["finish","setForm","insert"].contains(stage),w==416,h==446 {
            guard let start=question.range(of:"Lower row shows ",options:.backwards),
                  let n=Int(question[start.upperBound...].prefix(while:{ $0.isNumber })),(1...2).contains(n),
                  question.contains("Top panel is the complete set."),
                  question.components(separatedBy:"\nSet crop ").count==n+1 else { throw FilmRequestError.failed }
            crops=n
        }
        let distinct=try readProof(png,width:w,height:h,panels:panels,mirror:mirror,crops:crops)
        print("Online image decode · \(stage) · exact RGB stream and checksums · \(distinct) pixels differ from the top left")
        #endif
        print("Online image payload · \(stage) · \(w)x\(h) · \(png.count) bytes · exact PNG in Messages")
        return question
    }
    func confirmImage(_ image:Data,stage:String) throws {
        guard Self.ownInk,Self.proofStages.contains(stage) else { throw FilmRequestError.notConfigured }
        if let pending=paperImage {
            guard pending.0==stage,pending.1==image else { throw FilmRequestError.failed }
            paperImage=nil
            print("Online pencil image · \(stage) · exact verified sheet")
        }
        if let expected=repeatedStage {
            guard expected==stage,previousProof?.1==image else { throw FilmRequestError.failed }
            guard previousSerial+1==replies,!repeatCause.isEmpty else { throw FilmRequestError.failed }
            print("Online proof retained · \(stage) · byte-identical after \(repeatCause)")
            repeatedStage=nil
            repeatCause=""
            previousProof=nil
        } else {
            previousProof=(stage,image)
            previousSerial=replies
        }
        proofCount+=1
        if let path=ProcessInfo.processInfo.environment["ANIMUSE_GLM54_PREVIEWS"],!path.isEmpty {
            let packet=URL(fileURLWithPath:path,isDirectory:true).appendingPathComponent("proofs",isDirectory:true)
            try FileManager.default.createDirectory(at:packet,withIntermediateDirectories:true)
            let sample=packet.appendingPathComponent("review-\(replies)-\(stage).png")
            try image.write(to:sample,options:.withoutOverwriting)
        }
        print("Online image response · \(replies) · glm-5.4 · \(stage)")
    }
    func requireReview(issued:Int) throws {
        guard proofCount==issued else {
            print("Online image count mismatch · UI \(issued) · verified \(proofCount)")
            throw FilmRequestError.failed
        }
        guard Self.ownInk else {
            guard proofCount==0 else { throw FilmRequestError.failed }
            return
        }
        guard proofCount>0,paperImage==nil else {
            print("Online image review missing")
            throw FilmRequestError.failed
        }
        print("Online image receipts · \(proofCount) verified responses for illustrated requests")
    }
    static let shared=GLM54LiveTest()
    private var replies=0
    private var stages=Set<String>()
    private var directedStyle:String?
    private var pendingSurround,actorLightMap:String?
    func expectSurround(_ note:String) {
        actorLightMap=nil
        pendingSurround=note.isEmpty ? nil : note
    }
    func confirmSurround(_ study:DirectorInkProof.Surround,proof:DirectorInkProof,actor:DirectorInk.Proof) throws {
        let mark=study.register
        guard Self.ownInk,study.scene.issuedInk==true,proof.pass == .body,proof.fitsInkReview,
              actorLightMap?.contains("s\(mark.shot) at \(mark.x),\(mark.y)  "+mark.cells)==true,
              proof.caption.contains("mark for shot \(mark.shot), stage \(mark.x),\(mark.y)"),
              accepted[.scenery]?.contains(where:{ $0.rows==study.scene.pieces.map(\.paths) &&
                  $0.lights==study.scene.pieces.map(\.lights) })==true,
              accepted[.character]?.contains(where:{ $0.partNames==actor.partNames && $0.rows==actor.rows })==true else {
            throw FilmRequestError.failed
        }
        print("Online colour study · original set paint and gradients · actor layers confirmed · s\(mark.shot)")
    }
    func confirmSurround(_ message:String?) throws {
        guard let note=pendingSurround else { return }
        guard message?.contains(note)==true else {
            throw DirectionFailure("人物绘制请求缺少本次已核准布景的实际颜色读数。")
        }
        let rows=note.split(separator:"\n").filter { $0.hasPrefix("s") && $0.contains(" at ") }
        guard (1...5).contains(rows.count),rows.allSatisfy({ row in
            let groups=row.split(separator:"|")
            return groups.count==3 && groups[0].split(separator:" ").count==6 &&
            groups.dropFirst().allSatisfy { $0.split(separator:" ").count==3 }
        }) else { throw DirectionFailure("布景颜色读数和机位不匹配。") }
        actorLightMap=note
        pendingSurround=nil
        print("Online set colour receipt · \(rows.count) stage maps · 3 by 3 swatches and masks in character request")
    }
    func replyCount() -> Int { replies }
    func selectedStyle() -> String? { directedStyle }

    static func stage(_ prompt:String,artStage:String?=nil) -> String {
        // The generic response type survives wording changes, e.g. a larger
        // drawing budget for objects that expose more than one surface.
        if prompt.hasPrefix("PERSPECTIVE PAINT.") || prompt.contains("FULL HUMAN FIGURE") {
            return "preset"
        }
        if let artStage,["pencil","finish","gestures","detail","polish","portraitPlanes","portraitInk","penReview","portraitSelect","focal","focalReview","insertReview","figureForm","setForm","figureRough","proportion","insert","rehearsal","reach","balance","camera","handling","expression","actingRead","gripInk","claspInk","contactPass","posture","embrace","meeting","eyePass","objectLinks"].contains(artStage) || DirectorInk(rawValue:artStage) != nil { return artStage }
        if prompt.contains("CONTACT CONTINUITY.") { return "contactRuns" }
        if prompt.contains("Adapt these ordered events") { return "adaptation" }
        if prompt.contains("continuity editor") { return "review" }
        if prompt.hasPrefix("DIRECTOR FIELD REVISION.") { return "field-repair" }
        if prompt.hasPrefix("POSITION REVISION.") { return "placement-repair" }
        if prompt.hasPrefix("HELD DESIGN REVISION.") { return "design-repair" }
        if prompt.hasPrefix("JOINT KEY REVISION.") { return "pose-repair" }
        if prompt.contains("LOCAL SHOT REVISION") { return "revision" }
        if prompt.hasPrefix("Plan a coherent 2D animation") { return "director" }
        return "other"
    }
    static func confirmed(_ data:Data) -> Bool {
        struct Envelope:Decodable { let model:String }
        return (try? JSONDecoder().decode(Envelope.self,from:data))?.model==CloudWire.GLM54Messages.model
    }
    func record(_ data:Data,stage:String) throws {
        guard Self.confirmed(data) else { throw FilmRequestError.badResponse }
        replies+=1
        stages.insert(stage)
        if ["director","revision","pose-repair","design-repair","placement-repair","field-repair"].contains(stage) {
            issuedBoardBytes=nil
            if let text=try? CloudWire.extractText(provider:.anthropic,data:data),
               let a=text.firstIndex(of:"{"),let b=text.lastIndex(of:"}"),a<b {
                issuedBoardBytes=Data(text[a...b].utf8)
            }
        }
        if stage=="contactRuns" {
            contactRunBytes=nil
            if let text=try? CloudWire.extractText(provider:.anthropic,data:data),
               let a=text.firstIndex(of:"{"),let b=text.lastIndex(of:"}"),a<b {
                contactRunBytes=Data(text[a...b].utf8)
            }
        }
        if stage=="adaptation",let reply=try? CloudWire.extractText(provider:.anthropic,data:data),
           let a=reply.firstIndex(of:"{"),let b=reply.lastIndex(of:"}"),a<b,
           let plan=try? JSONDecoder().decode(DirectorNovelAdaptation.self,from:Data(reply[a...b].utf8)) {
            print("Online edit · \(plan.edits.count) changes · \(plan.edits.filter { $0.operation == .split }.count) splits")
            if let links=plan.links,links.count<=8 {
                contactCitations=links
                print("Online source contacts · \(links.map { $0.kind.rawValue }) · original events \(links.map(\.event))")
            }
            if let actors=plan.players,actors.count<=3 {
                print("Online adaptation · \(actors.count) cited participants · original events \(actors.map(\.event))")
            }
            if let held=plan.held,held.actions.count<=4 {
                print("Online held plan · from start \(held.alreadyHeld) · \(held.actions.map(\.rawValue)) · reaction \(held.reaction?.rawValue ?? (held.closingWords == nil ? "-" : "cited"))")
                for cue in (held.between ?? []).prefix(3) {
                    print("Online held interval · after \(cue.after) · \(cue.mood?.rawValue ?? "cited") · \(cue.look?.rawValue ?? "-")")
                }
            }
        }
        if stage=="review" || stage=="revision",
           let text=try? CloudWire.extractText(provider:.anthropic,data:data),
           let a=text.firstIndex(of:"{"),let b=text.lastIndex(of:"}"),a<b {
            let doc=Data(text[a...b].utf8)
            if stage=="review",let review=try? JSONDecoder().decode(DirectorStoryReview.self,from:doc),
               review.issues.count<=8 {
                if let notes=review.contacts,notes.count<=8 {
                    print("Online bound shots · \(notes.map { $0.kind.rawValue }) · \(notes.map(\.shot))")
                }
                print("Online review · \(review.issues.map(\.rawValue)) · local \(review.localizedOnly)")
            } else if stage=="revision",
                      let patch=try? JSONDecoder().decode(DirectorStoryReview.LocalRevision.Reply.self,from:doc),
                      patch.changes.count<=24 {
                print("Online revision · \(patch.changes.map(\.shot))")
            }
        }
        if stage=="director" {
            directedStyle=nil
            if let reply=try? CloudWire.extractText(provider:.anthropic,data:data),
               let start=reply.firstIndex(of:"{"),let end=reply.lastIndex(of:"}"),start<end,
               let object=try? JSONSerialization.jsonObject(with:Data(reply[start...end].utf8)) as? [String:Any],
               let art=object["originalLook"] as? [String:Any],
               let name=(art["style"] ?? art["treatment"]) as? String,
               (1...36).contains(name.count),name.utf8.count<=120,
               name.rangeOfCharacter(from:.controlCharacters)==nil,name.rangeOfCharacter(from:.newlines)==nil {
                directedStyle=name
                print("Online director · \(name)")
                if let board=try? JSONDecoder().decode(DirectorBoard.self,from:Data(reply[start...end].utf8)),
                   (1...4).contains(board.cast.count),board.shots.count<=24 {
                    print("Online cast size · \(board.cast.count)")
                    for (i,cut) in board.shots.enumerated() {
                        for entry in cut.originalPerformance ?? [] {
                            let linked=entry.curves.filter { $0.link==true }
                            let edges=entry.curves.filter(\.hasCutPose)
                            let short=entry.curves.filter { $0.keys.count<3 }
                            print("Online gesture constraints · shot \(i+1) · valid \(entry.valid) · \(linked.count) links · \(edges.count) cut poses · \(short.count) short")
                        }
                    }
                    if let key=board.originalLook?.key { print("Online key light · \(key.rawValue)") }
                    let wind=board.shots.map { s -> String in
                        guard let force=s.wind,(-10...10).contains(force) else { return "·" }
                        return String(force)
                    }
                    print("Online shot wind · "+wind.joined(separator:"/"))
                    if board.cast.count>1 {
                        for i in board.cast.indices {
                            let actions=board.shots.compactMap { shot in
                                shot.moves.indices.contains(i) ? shot.moves[i] : nil
                            }.filter(DirectorBoard.moves.contains)
                            print("Online blocking · actor \(i) · \(actions.joined(separator:"/"))")
                        }
                    }
                    if board.shots.contains(where:{ $0.faceBeat?.smile != nil }) {
                        print("Online smiles · "+board.shots.map { $0.faceBeat?.smile?.rawValue ?? "·" }.joined(separator:"/"))
                    }
                    if board.shots.contains(where:{ $0.handBeat != nil }) {
                        print("Online hand direction · "+board.shots.map { $0.handBeat?.rawValue ?? "·" }.joined(separator:"/"))
                        print("Online hand pacing · "+board.shots.map { $0.handPace?.rawValue ?? "·" }.joined(separator:"/"))
                    }
                    let support=board.needsPerformanceSupport(0)
                    let drops=board.shots.indices.filter { board.shots[$0].faceBeat?.lowersGaze==true }
                    if !drops.isEmpty { print("Online cast · lowered gaze in shots \(drops.map { $0+1 })") }
                    let dips=board.shots.indices.filter { board.shots[$0].faceBeat?.lowersHead==true }
                    if !dips.isEmpty { print("Online cast · lowered head in shots \(dips.map { $0+1 })") }
                    let options=DirectorBoard.lenses+DirectorBoard.DetailLens.allCases.map(\.rawValue)
                    print("Online lenses · "+board.shots.map { options.contains($0.lens) ? $0.lens : "?" }.joined(separator:"/"))
                    let pool=board.shots.indices.filter { board.shots[$0].faceBeat?.detail=="含泪" }
                    let release=board.shots.indices.filter { board.shots[$0].faceBeat?.detail=="落泪" }
                    if !pool.isEmpty || !release.isEmpty {
                        print("Online tears · pooling shots \(pool.map { $0+1 }) · release shots \(release.map { $0+1 })")
                    }
                    let moves=board.shots.compactMap { $0.moves.first }.filter(DirectorBoard.moves.contains)
                    print("Online submitted cast · direct ink · leg curves \(support) · \(moves.joined(separator:"/"))")
                    print("Online joint keys · board submission · "+Self.jointSummary(board))
                    for (n,shot) in board.shots.enumerated() {
                        for motion in shot.originalPerformance ?? [] where motion.body != nil {
                            let fit=DirectorBoard.performanceFits(shot,performance:motion,cast:board.cast.count)
                            print("Online body submission · shot \(n+1) · actor \(motion.actor) · keys \(motion.body?.count ?? 0) · valid \(motion.valid) · fit \(fit) · steps \(motion.steps?.count ?? 0) · travel \(motion.travel ?? 0)")
                        }
                    }
                }
            }
        }
        if stage=="insertReview" {
            insertChoice=nil
            if let text=try? CloudWire.extractText(provider:.anthropic,data:data),
               let a=text.firstIndex(of:"{"),let b=text.lastIndex(of:"}"),a<b {
                insertChoice=Data(text[a...b].utf8)
            }
        }
        if stage=="focal" || stage=="focalReview" {
            if stage=="focal" { focusBytes=nil }
            focusChoice=nil
            if let text=try? CloudWire.extractText(provider:.anthropic,data:data),
               let a=text.firstIndex(of:"{"),let b=text.lastIndex(of:"}"),a<b {
                let value=Data(text[a...b].utf8)
                if stage=="focal" { focusBytes=value }
                else { focusChoice=value }
            }
        }
        if stage=="portraitSelect" {
            selectedBytes=nil
            if let text=try? CloudWire.extractText(provider:.anthropic,data:data),
               let a=text.firstIndex(of:"{"),let b=text.lastIndex(of:"}"),a<b {
                selectedBytes=Data(text[a...b].utf8)
            }
        }
        if stage=="penReview" {
            reviewInkBytes=nil
            if let text=try? CloudWire.extractText(provider:.anthropic,data:data),
               let a=text.firstIndex(of:"{"),let b=text.lastIndex(of:"}"),a<b {
                reviewInkBytes=Data(text[a...b].utf8)
            }
        }
        if stage=="pencil",let text=try? CloudWire.extractText(provider:.anthropic,data:data),
           let a=text.firstIndex(of:"{"),let b=text.lastIndex(of:"}"),a<b {
            pencilChain=Array((pencilChain+[Data(text[a...b].utf8)]).suffix(6))
        }
        if stage=="portraitInk" || stage=="portraitPlanes" {
            planeRequest=stage=="portraitPlanes"
            penBytes=nil
            if let text=try? CloudWire.extractText(provider:.anthropic,data:data),
               let a=text.firstIndex(of:"{"),let b=text.lastIndex(of:"}"),a<b {
                penChain=Array((penChain+[Data(text[a...b].utf8)]).suffix(4))
            }
        }
        if stage=="proportion" {
            proportionBytes=nil
            if let text=try? CloudWire.extractText(provider:.anthropic,data:data),
               let a=text.firstIndex(of:"{"),let b=text.lastIndex(of:"}"),a<b {
                let bytes=Data(text[a...b].utf8)
                proportionBytes=bytes
                figureReceipts=Array((figureReceipts+[bytes]).suffix(3))
            }
        }
        if stage=="figureRough" {
            approvedRough=nil
            proportionBytes=nil
            roughBytes=nil
            if let text=try? CloudWire.extractText(provider:.anthropic,data:data),
               let a=text.firstIndex(of:"{"),let b=text.lastIndex(of:"}"),a<b {
                let bytes=Data(text[a...b].utf8)
                roughBytes=bytes
                figureReceipts=Array((figureReceipts+[bytes]).suffix(3))
            }
        }
        if stage=="figureForm" || stage=="setForm" {
            formStage=stage
            figureBytes=nil
            if let text=try? CloudWire.extractText(provider:.anthropic,data:data),
               let a=text.firstIndex(of:"{"),let b=text.lastIndex(of:"}"),a<b {
                figureBytes=Data(text[a...b].utf8)
            }
        }
        if stage=="insert" {
            approvedInsert=nil
            if let text=try? CloudWire.extractText(provider:.anthropic,data:data),
               let a=text.firstIndex(of:"{"),let b=text.lastIndex(of:"}"),a<b {
                let raw=Data(text[a...b].utf8)
                insertBytes=Array((insertBytes+[raw]).suffix(6))
                if let issue=try? JSONDecoder().decode(DirectorInsertDrawing.self,from:raw) {
                    let amount=issue.patches.reduce(0) { $0+$1.paths.count }
                    print("Online local insert · \(issue.patches.count) windows · \(amount) commands")
                }
            }
        }
        if stage=="polish" {
            confirmedReview=nil
            if let text=try? CloudWire.extractText(provider:.anthropic,data:data),
               let a=text.firstIndex(of:"{"),let b=text.lastIndex(of:"}"),a<b {
                reviewBytes=Array((reviewBytes+[Data(text[a...b].utf8)]).suffix(6))
            }
        }
        if stage=="detail" {
            approvedDetail=nil
            if let text=try? CloudWire.extractText(provider:.anthropic,data:data),
               let a=text.firstIndex(of:"{"),let b=text.lastIndex(of:"}"),a<b {
                let bytes=Data(text[a...b].utf8)
                studyBytes=Array((studyBytes+[bytes]).suffix(6))
                if let proposal=try? JSONDecoder().decode(DirectorDetail.self,from:bytes) {
                    if proposal.heldMouths { print("Online close drawing · unregistered mouth bank · reissue required") }
                    let n=proposal.eyes.reduce(0){ $0+$1.fixed.count+$1.iris.count+$1.brow.count }
                    print("Online close drawing · \(proposal.paths.count) head · \(proposal.eyes.count) eyes · \(n) eye paths · \(proposal.mouths.count) cels")
                }
            }
        }
        if stage=="pose-repair" {
            poseBytes=nil
            if let text=try? CloudWire.extractText(provider:.anthropic,data:data),
               let a=text.firstIndex(of:"{"),let b=text.lastIndex(of:"}"),a<b {
                poseBytes=Data(text[a...b].utf8)
            }
        }
        if stage=="eyePass" {
            eyeBytes=nil
            if let text=try? CloudWire.extractText(provider:.anthropic,data:data),
               let a=text.firstIndex(of:"{"),let b=text.lastIndex(of:"}"),a<b {
                let bytes=Data(text[a...b].utf8)
                eyeBytes=bytes
                if let plan=try? JSONDecoder().decode(DirectorEyePass.self,from:bytes) {
                    registeredEyes=plan
                }
            }
        }
        if stage=="expression" {
            if let text=try? CloudWire.extractText(provider:.anthropic,data:data),
               let a=text.firstIndex(of:"{"),let b=text.lastIndex(of:"}"),a<b {
                expressionBytes.append(Data(text[a...b].utf8))
                if expressionBytes.count>3 { expressionBytes.removeFirst() }
            }
        }
        if stage=="actingRead" {
            actingReadBytes=nil
            if let text=try? CloudWire.extractText(provider:.anthropic,data:data),
               let a=text.firstIndex(of:"{"),let b=text.lastIndex(of:"}"),a<b {
                actingReadBytes=Data(text[a...b].utf8)
            }
        }
        if stage=="claspInk" {
            claspBytes=nil
            if let text=try? CloudWire.extractText(provider:.anthropic,data:data),
               let a=text.firstIndex(of:"{"),let b=text.lastIndex(of:"}"),a<b {
                claspBytes=Data(text[a...b].utf8)
            }
        }
        if stage=="gripInk" {
            gripInkBytes=nil
            if let text=try? CloudWire.extractText(provider:.anthropic,data:data),
               let a=text.firstIndex(of:"{"),let b=text.lastIndex(of:"}"),a<b {
                gripInkBytes=Data(text[a...b].utf8)
            }
        }
        if stage=="handling" {
            approvedHandling=nil
            if let text=try? CloudWire.extractText(provider:.anthropic,data:data),
               let a=text.firstIndex(of:"{"),let b=text.lastIndex(of:"}"),a<b {
                handlingBytes.append(Data(text[a...b].utf8))
                if handlingBytes.count>3 { handlingBytes.removeFirst() }
            }
        }
        if stage=="camera" {
            if let text=try? CloudWire.extractText(provider:.anthropic,data:data),
               let a=text.firstIndex(of:"{"),let b=text.lastIndex(of:"}"),a<b {
                cameraHistory.append(Data(text[a...b].utf8))
                if cameraHistory.count>6 { cameraHistory.removeFirst() }
            }
        }
        if stage=="objectLinks" {
            mountBytes=nil
            if let text=try? CloudWire.extractText(provider:.anthropic,data:data),
               let a=text.firstIndex(of:"{"),let b=text.lastIndex(of:"}"),a<b {
                mountBytes=Data(text[a...b].utf8)
            }
        }
        if stage=="posture" {
            postureBytes=nil
            if let text=try? CloudWire.extractText(provider:.anthropic,data:data),
               let a=text.firstIndex(of:"{"),let b=text.lastIndex(of:"}"),a<b {
                postureBytes=Data(text[a...b].utf8)
            }
        }
        if stage=="contactPass" || stage=="embrace" || stage=="meeting" {
            contactPassBytes=nil
            if let text=try? CloudWire.extractText(provider:.anthropic,data:data),
               let a=text.firstIndex(of:"{"),let b=text.lastIndex(of:"}"),a<b {
                contactPassBytes=Data(text[a...b].utf8)
            }
        }
        if stage=="balance" {
            balanceBytes=nil
            if let text=try? CloudWire.extractText(provider:.anthropic,data:data),
               let a=text.firstIndex(of:"{"),let b=text.lastIndex(of:"}"),a<b {
                balanceBytes=Data(text[a...b].utf8)
            }
        }
        if stage=="reach" {
            reachBytes=nil
            if let text=try? CloudWire.extractText(provider:.anthropic,data:data),
               let a=text.firstIndex(of:"{"),let b=text.lastIndex(of:"}"),a<b {
                reachBytes=Data(text[a...b].utf8)
            }
        }
        if stage=="rehearsal" {
            previousRehearsal=rehearsalBytes
            rehearsalBytes=nil
            if let text=try? CloudWire.extractText(provider:.anthropic,data:data),
               let a=text.firstIndex(of:"{"),let b=text.lastIndex(of:"}"),a<b {
                rehearsalBytes=Data(text[a...b].utf8)
            }
        }
        if stage=="gestures" {
            if let text=try? CloudWire.extractText(provider:.anthropic,data:data),
               let a=text.firstIndex(of:"{"),let b=text.lastIndex(of:"}"),a<b {
                gestureHistory=Array((gestureHistory+[Data(text[a...b].utf8)]).suffix(6))
            }
        }
        if stage=="finish" {
            passBytes=nil
            approvedPass=nil
            if let text=try? CloudWire.extractText(provider:.anthropic,data:data),
               let a=text.firstIndex(of:"{"),let b=text.lastIndex(of:"}"),a<b {
                let response=Data(text[a...b].utf8)
                passBytes=response
                passHistory.append(response)
                if passHistory.count>6 { passHistory.removeFirst() }
            }
        }
        if let medium=DirectorInk(rawValue:stage) {
            pending[medium]=nil
            if let reply=try? CloudWire.extractText(provider:.anthropic,data:data),
               let a=reply.firstIndex(of:"{"),let b=reply.lastIndex(of:"}"),a<b {
                let doc=Data(reply[a...b].utf8)
                pending[medium]=doc
                recentSheets.append(doc)
                if recentSheets.count>20 { recentSheets.removeFirst() }
                if let object=try? JSONSerialization.jsonObject(with:doc) as? [String:Any] {
                    let single=medium == .prop || (medium == .character && object["part"] != nil)
                    let groups=single ? [object] : object["pieces"] as? [[String:Any]] ?? []
                    var rows=groups.flatMap { $0["paths"] as? [String] ?? [] }
                    if medium == .prop,let lid=object["lid"] as? [String:Any] {
                        for key in ["wall","inside","cover","fixed"] { rows += lid[key] as? [String] ?? [] }
                    }
                    let curves=rows.filter { $0.contains(" C ") || $0.contains(" Q ") }.count
                    let compact=rows.filter { !$0.contains(" M ") }.count
                    let strokes=rows.filter { $0.contains(" T ") }.count
                    print("Online commands · \(stage) · layers \(groups.count) · paths \(rows.count) · curves \(curves) · compact \(compact) · variable \(strokes)")
                }
            }
        }
        // Numeric accounting only. Neither text nor reasoning is logged.
        struct Counts:Decodable {
            struct Usage:Decodable { let output_tokens:Int }
            let usage:Usage
        }
        if let n=try? JSONDecoder().decode(Counts.self,from:data).usage.output_tokens,n>=0 {
            print("Online usage · \(stage) · output \(n)")
        }
        let limit=CloudWire.stoppedAtLimit(provider:.anthropic,data:data)
        previousLimit=limit
        if repeatedStage==nil { previousProof=nil }
        print("Online reply \(replies) · \(CloudWire.GLM54Messages.model) · \(stage)" + (limit ? " · output-limit" : ""))
    }
    private var contactRunBytes:Data?
    private var contactCitations:[DirectorNovelAdaptation.Link]?
    func verifyReleases(_ links:[DirectorNovelAdaptation.Link],in board:DirectorBoard,
                        runs:DirectorNovelAdaptation.Runs?) throws {
        guard links.contains(where:{ $0.release != nil }) else { return }
        guard links==contactCitations else { throw FilmRequestError.failed }
        var next=0
        for group in try runs?.grouped(links) ?? links.map({ [$0] }) {
            guard let link=group.first,
                  let i=board.shots.indices.dropFirst(next).first(where:{ link.kind.binds(board.shots[$0]) }) else {
                throw FilmRequestError.failed
            }
            next=i+1
            guard let release=group.compactMap(\.release).first else { continue }
            guard let rows=board.shots[i].linkKeys,rows.last==[100,0,0,0,0],
                  let full=rows.last(where:{ $0.dropFirst().contains(100) })?.first,full<=92,
                  let pose=board.shots[i].inkEmbrace?.bodies,pose.keys.last==[100,0,0,0,0] else {
                throw FilmRequestError.failed
            }
            print("Online release receipt · original events \(link.event) to \(release.event) · shot \(i+1) · \(100-full)% after last contact · all four hands and poses released")
        }
    }
    func verifyContactRuns(_ runs:DirectorNovelAdaptation.Runs,links:[DirectorNovelAdaptation.Link]) throws {
        guard let bytes=contactRunBytes,links==contactCitations,
              try JSONDecoder().decode(DirectorNovelAdaptation.Runs.self,from:bytes)==runs,
              !runs.groups.isEmpty,runs.groups.allSatisfy({ !$0.isEmpty }),
              runs.groups.flatMap({ $0 })==links.indices.map({ $0+1 }) else { throw FilmRequestError.failed }
        for group in runs.groups {
            let types=Set(group.map { links[$0-1].kind })
            guard types.count==1 else { throw FilmRequestError.failed }
        }
        print("Online contact runs · \(links.count) full citations · \(runs.groups.count) distinct contacts · exact response")
    }

    private var roughBytes:Data?
    private var proportionBytes:Data?
    private var approvedRough:DirectorRough?
    private var figureReceipts=[Data]()
    func confirmRoughLines(_ chain:[Data],paper:DirectorRough?,revision:DirectorRough.Proportion?) throws {
        guard chain.count>1,(paper==nil) != (revision==nil),let addresses=lineRequests[chain] else {
            throw FilmRequestError.failed
        }
        let replay=try localReceipt(chain,figureReceipts)
        if let paper {
            guard chain.last==roughBytes,try JSONDecoder().decode(DirectorRough.self,from:replay)==paper else {
                throw FilmRequestError.failed
            }
            roughBytes=replay
        } else if let revision {
            guard chain.last==proportionBytes,
                  try JSONDecoder().decode(DirectorRough.Proportion.self,from:replay)==revision else {
                throw FilmRequestError.failed
            }
            proportionBytes=replay
        }
        print("Online rough lines · \(addresses.count) corrected · other contours, scale and order unchanged")
    }
    /// Inspect the generated path, not the interpolator. All section
    /// coordinates must come from the live command. Controls stay in
    /// their neighboring intervals, with matching clocks on both sides.
    /// Reconstruct the nonuniform tangent independently, using the
    /// three divided differences instead of the production weights.
    /// Both the issued knots and the meaning of a corner are checked.
    private static func checkKnots(_ terms:[Substring],_ stroke:String) throws {
        let nums=terms.dropFirst(2).compactMap { Double($0) }
        let count=nums.count/3,bad=FilmRequestError.failed
        guard (3...22).contains(count),terms.count==nums.count+2,count*3==nums.count,
              let shape=DirectorPart("",0,0,stroke).art.shapes.first else { throw bad }
        let nodes=(0..<count).map { Vec2(nums[$0*3],nums[$0*3+1]) }
        let weights=(0..<count).map { nums[$0*3+2] }
        guard Set(nodes).count==count,weights.allSatisfy({ (0...100).contains($0) }) else { throw bad }
        let commands=shape.commands
        guard commands.count==count+2,case let .move(p)=commands[0],p.distance(to:nodes[0])<0.00001,
              case .close=commands[count+1] else { throw bad }
        func handle(_ i:Int,_ interval:Double) -> Vec2 {
            let a=nodes[(i+count-1)%count],b=nodes[i],c=nodes[(i+1)%count]
            let x=sqrt(a.distance(to:b)),y=sqrt(b.distance(to:c))
            let v=(b-a)/x-(c-a)/(x+y)+(c-b)/y
            return b+v*(interval*weights[i]/300)
        }
        var edges=0,peak=0.0
        for i in nodes.indices {
            let j=(i+1)%count
            if weights[i]==0,weights[j]==0 {
                guard case let .line(end)=commands[i+1],end.distance(to:nodes[j])<0.00001 else { throw bad }
                edges+=1
            } else {
                guard case let .cubic(a,b,end)=commands[i+1],end.distance(to:nodes[j])<0.00001 else { throw bad }
                let span=sqrt(nodes[i].distance(to:nodes[j]))
                peak=max(peak,handle(i,span).distance(to:a),handle(j,-span).distance(to:b))
            }
        }
        guard peak<=0.00072 else { throw bad }
        print("Online ink knots · \(count) exact anchors · \(edges) straight edges · peak handle error \(peak)")
    }

    private func checkSections(_ source:String,compiled:String) throws {
        let words=source.split { $0.isWhitespace || $0=="," }
        if words.count>1,words[1]=="N" { try Self.checkKnots(words,compiled);return }
        guard words.count>1,words[1]=="W" || words[1]=="WX" else { return }
        let horizontal=words[1]=="WX"
        let raw=words.dropFirst(2).compactMap { Double($0) }
        let invalid=FilmRequestError.failed
        let n=raw.count/3
        guard raw.count+2==words.count,(3...15).contains(n),n*3==raw.count else { throw invalid }
        var tokens=compiled.split(separator:" ").dropFirst()
        func point(_ op:String?) throws -> Vec2 {
            if let op {
                guard tokens.first.map(String.init)==op else { throw invalid }
                tokens=tokens.dropFirst()
            }
            guard tokens.count>=2,let x=Double(tokens[tokens.startIndex]),
                  let y=Double(tokens[tokens.startIndex+1]) else { throw invalid }
            tokens=tokens.dropFirst(2)
            return horizontal ? Vec2(x,y) : Vec2(y,x)
        }
        func node(_ i:Int,_ j:Int) -> Vec2 { Vec2(raw[3*i],raw[3*i+j]) }
        guard try point("M").distance(to:node(0,1))<0.00001 else { throw invalid }
        var lower=[[Vec2]]()
        for side in [1,2] {
            if side==2,raw[3*n-2] != raw[3*n-1] {
                guard try point("L").distance(to:node(n-1,2))<0.00001 else { throw invalid }
            }
            for i in 0..<(n-1) {
                let a=side==1 ? i : n-1-i,b=side==1 ? i+1 : n-2-i
                let u=node(a,side),v=node(b,side)
                let first=try point("C"),second=try point(nil),end=try point(nil)
                guard end.distance(to:v)<0.00001 else { throw invalid }
                for (index,p) in [first,second].enumerated() {
                    guard abs(p.x-u.lerp(v,Double(index+1)/3).x)<0.00051,
                          p.y>=min(u.y,v.y)-0.00051,p.y<=max(u.y,v.y)+0.00051 else { throw invalid }
                }
                if side==1 { lower.append([first,second]) }
                else {
                    guard let left=lower.popLast(),left[0].y<=second.y,left[1].y<=first.y else { throw invalid }
                }
            }
        }
        guard lower.isEmpty,tokens.count==1,tokens.first=="Z" else { throw invalid }
        print("Online ink sections · \(words[1]) · \(2*n) edge anchors match · ordered controls")
    }

    func confirmRough(_ sheet:DirectorRough.Sheet,reviewed:Bool,prior:DirectorRough?=nil) throws {
        let bad=FilmRequestError.failed
        guard let data=roughBytes,sheet.discrepancy==nil else { throw bad }
        let draft:DirectorRough
        if let prior {
            guard reviewed,prior==approvedRough else { throw bad }
            draft=prior
            print("Online rough image after contour repair · verified incoming IDs")
        } else {
            let paper=try JSONDecoder().decode(DirectorRough.self,from:data)
            draft=try paper.registered()
            if let height=paper.drawingHeight {
                guard draft.drawingHeight==nil,draft.head==paper.head,draft.heads==paper.heads,
                      draft.intent==paper.intent,draft.masses.count==paper.masses.count else { throw bad }
                guard draft.axes?.count==paper.axes?.count else { throw bad }
                for (name,row) in paper.axes ?? [:] {
                    guard row.count==8,let coordinates=draft.axes?[name],coordinates.count==row.count else { throw bad }
                    for (i,n) in row.enumerated() {
                        let projected=(coordinates[i]+(i.isMultiple(of:2) ? 0 : Double(height)))/Double(height)
                        guard abs(n/(paper.heads*100)-projected)<1e-9 else { throw bad }
                    }
                }
                var count=0
                for (a,b) in zip(paper.masses,draft.masses) {
                    let issued=try DirectorInk.character.compile(a.path)
                    try checkSections(a.path,compiled:issued)
                    let source=issued.split(separator:" "),actual=b.path.split(separator:" ")
                    guard source.count==actual.count,source.first==actual.first,a.part==b.part else { throw bad }
                    var vertical=false
                    for k in source.indices.dropFirst() {
                        guard let x=Double(source[k]) else {
                            guard !vertical,source[k]==actual[k] else { throw bad }
                            continue
                        }
                        let scaled=x/100/paper.heads*Double(height)
                        guard let y=Double(actual[k]),abs(y-(vertical ? scaled-Double(height) : scaled))<0.00051 else { throw bad }
                        vertical.toggle()
                        count+=1
                    }
                }
                print("Online figure ruler · \(paper.heads) heads · \(height) units · \(count) coordinate values verified")
            }
        }
        let head=sheet.source.head
        var masses=draft.masses,order=Array(masses.indices)
        guard sheet.compiled.count==sheet.source.masses.count,
              sheet.source.masses.indices.contains(head),sheet.source.masses[head].part=="头",
              sheet.source.intent==draft.intent else { throw bad }
        if reviewed {
            guard let raw=proportionBytes else { throw bad }
            let patch=try JSONDecoder().decode(DirectorRough.Proportion.self,from:raw)
            guard patch.heads==sheet.source.heads else { throw bad }
            var changed=Set<Int>()
            for item in patch.redraw {
                guard masses.indices.contains(item.id),changed.insert(item.id).inserted else { throw bad }
                masses[item.id] = .init(part:item.part ?? masses[item.id].part,path:item.path)
            }
            var moved=Set<Int>(),registered=0
            for row in patch.moves ?? [] {
                guard row.count>=3 else { throw bad }
                let shift=Vec2(Double(row[0]),Double(row[1]))
                for id in row.dropFirst(2) {
                    guard draft.masses.indices.contains(id),!changed.contains(id),moved.insert(id).inserted,
                          let slot=(patch.order ?? order).firstIndex(of:id),sheet.compiled.indices.contains(slot) else { throw bad }
                    let from=try DirectorInk.character.compile(draft.masses[id].path)
                    let to=sheet.compiled[slot]
                    let p=DirectorPart("",0,0,from).art,q=DirectorPart("",0,0,to).art
                    guard sheet.source.masses[slot].part==draft.masses[id].part,
                          from.prefix(6)==to.prefix(6),p.pointTopology==q.pointTopology else { throw bad }
                    let a=PointEditing.points(in:p),b=PointEditing.points(in:q)
                    guard a.count==b.count,!a.isEmpty else { throw bad }
                    for (u,v) in zip(a,b) {
                        guard (u.position+shift).distance(to:v.position)<0.00001 else { throw bad }
                        registered+=1
                    }
                    masses[id]=sheet.source.masses[slot]
                }
            }
            if !moved.isEmpty {
                print("Online translated masses · \(moved.count) paths · \(registered) points match issued translations")
            }
            var resized=Set<Int>(),points=0
            for row in patch.resize ?? [] {
                guard row.count>=5 else { throw bad }
                for id in row.dropFirst(4) {
                    guard draft.masses.indices.contains(id),!changed.contains(id),!moved.contains(id),
                          resized.insert(id).inserted,let slot=(patch.order ?? order).firstIndex(of:id),
                          sheet.compiled.indices.contains(slot) else { throw bad }
                    let before=try DirectorInk.character.compile(draft.masses[id].path)
                    let after=sheet.compiled[slot]
                    guard before.prefix(6)==after.prefix(6),sheet.source.masses[slot].part==draft.masses[id].part,
                          before.split(separator:" ").dropFirst().filter({ Double($0)==nil }) ==
                          after.split(separator:" ").dropFirst().filter({ Double($0)==nil }),
                          let original=DirectorInk.character.coordinates(before,withinCanvas:false),
                          let revised=DirectorInk.character.coordinates(after),original.count==revised.count else { throw bad }
                    for (i,value) in original.enumerated() {
                        let fixed=Double(row[i%2])
                        let displacement=(value-fixed)*Double(row[i%2+2])
                        guard abs((revised[i]-fixed)*100-displacement)<0.0501 else { throw bad }
                    }
                    points+=original.count/2
                    masses[id]=sheet.source.masses[slot]
                }
            }
            if !resized.isEmpty {
                print("Online resized masses · \(resized.count) paths · \(points) points match issued scales")
            }
            let kept=Set(patch.keep)
            let changedIDs=changed.union(moved).union(resized)
            guard kept.count==patch.keep.count,kept==Set(draft.masses.indices).subtracting(changedIDs),
                  kept.allSatisfy({ masses[$0]==draft.masses[$0] }) else { throw bad }
            print("Online silhouette votes · \(kept.count) retained · \(changed.count) changed · all original ids accounted for")
            let extra=patch.add ?? []
            masses+=extra
            var axes=patch.axes
            if axes==nil {
                var carried=[String:[Double]]()
                for (name,points) in draft.axes ?? [:] {
                    let wanted=draft.masses.filter { $0.part==name }
                    guard !wanted.isEmpty,wanted==masses.filter({ $0.part==name }),
                          !changedIDs.contains(where:{ draft.masses[$0].part==name }) else { continue }
                    carried[name]=points
                }
                if !carried.isEmpty { axes=carried }
            }
            guard axes==sheet.source.axes else { throw bad }
            order=patch.order ?? Array(masses.indices)
            guard extra.count<=8,masses.count<=24,order.count==masses.count,
                  Set(order)==Set(masses.indices),order.indices.contains(head),order[head]==patch.head else { throw bad }
            print("Online rough receipt · \(changed.count) edits · \(kept.count) other contours locked")
            print("Online rough stacking · \(extra.count) new masses · \(order==Array(masses.indices) ? "original" : "reordered") · all IDs verified")
        } else { guard draft==sheet.source else { throw bad } }
        guard order.count==sheet.compiled.count else { throw bad }
        var original=[VectorShape]()
        for (i,id) in order.enumerated() {
            let mass=masses[id]
            guard mass==sheet.source.masses[i],
                  try DirectorInk.character.compile(mass.path)==sheet.compiled[i],
                  let mark=DirectorPart("",0,0,sheet.compiled[i]).art.shapes.first else { throw bad }
            try checkSections(mass.path,compiled:sheet.compiled[i])
            original.append(mark)
        }
        let total=DirectorInk.paintBox(original).height,unit=DirectorInk.paintBox([original[head]]).height
        let intended=total/sheet.source.heads
        guard total>0,unit>0,abs(unit-intended)<=max(3,intended*0.14) else { throw bad }
        let owner=DirectorInk.paintBox([original[head]])
        if owner.width>0.1 {
            guard let ruler=sheet.skullBounds,ruler.height==unit,ruler.width==owner.width,
                  ruler.minX==owner.minX,ruler.minY==owner.minY else { throw bad }
        }
        approvedRough=sheet.source
        print("Online rough source · \(masses.count) contours · \(sheet.source.heads) planned heads · \(DirectorInk.coordinate(total/unit)) measured · exact response")
    }

    private var figureBytes:Data?
    private var formStage:String?
    /// Check the geometric result at points that are not fitting samples.
    /// Old and new path segment indices need not match.
    private static func checkShift(_ source:String,_ result:String,_ edit:DirectorSectionEdit) throws -> Double {
        let bad=FilmRequestError.failed
        guard result.prefix(6)==source.prefix(6),DirectorInk.character.coordinates(result) != nil else { throw bad }
        func curves(_ row:String) throws -> [(Vec2,Vec2,Vec2,Vec2)] {
            guard let shape=DirectorPart("",0,0,row).art.shapes.first,
                  case .move(let origin)?=shape.commands.first,case .close?=shape.commands.last else { throw bad }
            var from=origin,output=[(Vec2,Vec2,Vec2,Vec2)]()
            for op in shape.commands.dropFirst() {
                switch op {
                case .move: throw bad
                case .close,.line:
                    let q:Vec2
                    if case .line(let p)=op { q=p } else { q=origin }
                    output.append((from,from.lerp(q,1.0/3),from.lerp(q,2.0/3),q))
                    from=q
                case .quad(let c,let q):
                    output.append((from,from.lerp(c,2.0/3),q.lerp(c,2.0/3),q))
                    from=q
                case .cubic(let a,let b,let q):
                    output.append((from,a,b,q))
                    from=q
                }
            }
            return output
        }
        var edges=[(Vec2,Vec2)]()
        func divide(_ p:Vec2,_ a:Vec2,_ b:Vec2,_ q:Vec2,_ depth:Int) throws {
            if max(a.distanceToSegment(p,q),b.distanceToSegment(p,q))<0.006 {
                edges.append((p,q))
                return
            }
            guard depth<15,edges.count<12000 else { throw bad }
            let (l,r)=PointEditing.splitCubic(p,a,b,q,0.5)
            try divide(p,l.0,l.1,l.2,depth+1)
            try divide(l.2,r.0,r.1,r.2,depth+1)
        }
        for (p,a,b,q) in try curves(result) { try divide(p,a,b,q,0) }
        var peak=0.0
        for (p,a,b,q) in try curves(source) {
            let n=max(17,Int(ceil((p.distance(to:a)+a.distance(to:b)+b.distance(to:q))*2)))
            for i in 0...n {
                let point=PointEditing.splitCubic(p,a,b,q,Double(i)/Double(n)).0.2
                let target=edit.map(point).point
                var miss=Double.infinity
                for edge in edges { miss=min(miss,target.distanceToSegment(edge.0,edge.1)) }
                peak=max(peak,miss)
            }
        }
        guard peak<0.075 else { throw bad }
        return peak
    }

    /// Preserve both spaces. The initial receipt owns the submitted anchors
    /// and ink. Compare the bound figure before it reaches a form or detail
    /// review, including when no optional portrait was accepted.
    func verifyBindings(_ issued:DirectorInk.Proof,bound:DirectorInk.Proof) throws {
        let fit=issued.registration
        let bad=FilmRequestError.failed
        guard issued.medium == .character,bound.medium == .character,bound.registration==nil,
              accepted[.character]?.contains(where:{ $0.partNames==issued.partNames && $0.rows==issued.rows &&
                    $0.joints==issued.joints && $0.mouths==issued.mouths })==true,
              issued.partNames==bound.partNames,issued.rows.count==bound.rows.count,
              issued.joints.count==bound.joints.count,bound.joints.count==bound.rows.count,
              issued.rows.map({ g in g.map { fit?.path($0) ?? $0 } })==bound.rows,
              issued.mouths.map({ g in g.map { fit?.path($0) ?? $0 } })==bound.mouths,
              issued.backing.map({ g in g.map { fit?.path($0) ?? $0 } })==bound.backing,
              issued.ground.map({ $0?.placed(fit) })==bound.ground,
              issued.movement.map({ item in item.map { fit?.actorTrack($0) ?? $0 } })==bound.movement,
              issued.eyeGroups==bound.eyeGroups,issued.faceMap==bound.faceMap,
              issued.cel==bound.cel,issued.washes==bound.washes else {
            print("Online binding mismatch · response to registered paint")
            throw bad
        }
        let contacts=Self.placedContacts(issued)
        var peak=0.0,count=0
        for i in bound.rows.indices {
            let name=bound.partNames[i]
            let before=fit?.anchors(issued.joints[i]) ?? issued.joints[i],after=bound.joints[i]
            // A dependent sleeve, fringe, etc. cannot own a second skeleton.
            let inherited=DirectorPartLayout.owners[name] != nil
            guard contacts[i]==bound.contacts[i] || (inherited && bound.contacts[i]==nil),
                  after.count>=2,after.count.isMultiple(of:2),
                  before.count==after.count || (inherited && after.count==2 && before.count>=2) else { throw bad }
            if let trail=bound.trails[i] {
                guard let original=issued.trails[i],trail.points==(fit?.anchors(original.points) ?? original.points),
                      trail.keys==original.keys,trail.flex==original.flex else { throw bad }
            } else if !inherited && issued.trails[i] != nil { throw bad }
            if before==after { continue }
            let art=DirectorPart(name,0,0,bound.rows[i].joined(separator:"\n")).art
            let inside=DirectorDrawing.Retouch.paintCoverage(art,tolerance:0.15)
            for j in stride(from:0,to:after.count,by:2) {
                let a=Vec2(Double(before[j]),Double(before[j+1]))
                let b=Vec2(Double(after[j]),Double(after[j+1]))
                let d=a.distance(to:b)
                if d==0 { continue }
                let toe=j==6 && name.hasSuffix("腿")
                guard d<=12.0001,["头","远腿","近腿","远臂","近臂"].contains(name),
                      inside(b) || (toe && inside(b-Vec2(0,1))) else {
                    print("Online binding mismatch · \(name) · anchor \(j/2) · displacement \(d)")
                    throw bad
                }
                peak=max(peak,d)
                count+=1
            }
        }
        accepted[.character,default:[]].append(bound)
        print("Online binding receipt · \(count) constrained points · peak \(peak) · \(bound.count) unchanged painted paths")
    }

    func verifyForm(_ decision:DirectorFinish.Form,study:DirectorFinish.Form.Study,
                    base:DirectorInk.Proof,final:DirectorInk.Proof) throws {
        let bad=FilmRequestError.failed
        let ink=study.canvas.ink
        let keepClear=decision.negative ?? []
        guard Set(keepClear).count==keepClear.count,keepClear.allSatisfy(study.holes.indices.contains) else { throw bad }
        if !study.holes.isEmpty {
            guard ink == .character,study.holes.count<=4,
                  study.holes.allSatisfy({ !$0.narrowExit && $0.probes.count==9 && $0.box.contains($0.sample) &&
                      $0.probes.allSatisfy($0.box.contains) && $0.adjacent.count>=2 }) else { throw bad }
            print("Online negative space · \(study.holes.count) reviewed · \(keepClear) explicitly kept · \(study.holes.count-keepClear.count) repainted")
        }
        // Scene planes have no actor part names. Keep both sets of
        // identifiers independent, as the production proof does.
        let layers=ink == .scenery ? base.planes.map(\.name) : base.partNames
        guard layers==study.canvas.layers.map(\.name),layers.count==base.rows.count,
              layers.count==final.rows.count,base.movement.count==layers.count,
              let data=figureBytes,try JSONDecoder().decode(DirectorFinish.Form.self,from:data)==decision,
              ink==base.medium,ink==final.medium,ink == .character || ink == .scenery,
              formStage==(ink == .scenery ? "setForm" : "figureForm"),
              accepted[ink]?.contains(where:{ $0.partNames==base.partNames && $0.rows==base.rows && $0.mouths==base.mouths })==true,
              final.registration==nil,base.partNames==final.partNames,
              final.contacts==Self.placedContacts(base),final.eyeGroups==base.eyeGroups,final.faceMap==base.faceMap,
              base.cel==final.cel,final.washes==base.washes,
              base.backing.map({ group in group.map { base.registration?.path($0) ?? $0 } })==final.backing,
              base.ground.map({ $0?.placed(base.registration) })==final.ground,
              base.mouths.map({ group in group.map { base.registration?.path($0) ?? $0 } })==final.mouths,
              base.movement.map({ item in item.map { base.registration?.actorTrack($0) ?? $0 } })==final.movement else { throw bad }
        if ink == .scenery {
            guard study.proof?.pass == .set,base.partNames.isEmpty,
                  accepted[.scenery]?.contains(where:{ $0.planes==base.planes && $0.rows==base.rows })==true,
                  base.planes==final.planes,base.landmark==final.landmark,
                  base.inserts==final.inserts,base.gaze==final.gaze,
                  base.attachment==final.attachment,base.registration==nil else { throw bad }
            if let motion=study.motion {
                guard let row=decision.reveal,row.count==2,motion.readings.indices.contains(row[0]),
                      (0...100).contains(row[1]),motion.source<layers.count,
                      layers[motion.source]==motion.layers[motion.slot].name,
                      base.rows[motion.source]==final.rows[motion.source] else { throw bad }
            } else if decision.reveal != nil { throw bad }
            var lights=base.lights,seen=Set<Int>()
            for row in decision.opacity ?? [] {
                guard let id=row.first,seen.insert(id).inserted,study.coverage.indices.contains(id) else { throw bad }
                let address=study.coverage[id],i=address.layer,j=address.light
                guard lights.indices.contains(i),var group=lights[i],group.indices.contains(j),
                      let old=base.lights[i]?[j],old==group[j] else { throw bad }
                let labels=old.ramp ?? []
                let a=old.alpha ?? 100,b=old.end ?? a
                var values=[a]
                for stop in labels {
                    let n=Int((Double(a)*(1-Double(stop.at)/100)+Double(b)*Double(stop.at)/100+1e-8).rounded())
                    values.append(stop.alpha ?? n)
                }
                values.append(b)
                guard values==address.values,row.count==labels.count+3,
                      row.dropFirst().allSatisfy({ (0...100).contains($0) }),
                      values != Array(row.dropFirst()) else { throw bad }
                group[j].alpha=row[1]
                group[j].end=row[row.count-1]
                for k in labels.indices { group[j].ramp?[k].alpha=row[2+k] }
                lights[i]=group
            }
            var altered=Set<Int>()
            for (id,item) in study.coverage.enumerated() where item.radial != nil {
                guard lights.indices.contains(item.layer),let group=lights[item.layer],
                      group.indices.contains(item.light),group[item.light].radial==item.radial,
                      item.notes.contains("edge opacity"),item.notes.contains("radius") else { throw bad }
                if decision.falloff?.contains(where:{ $0.first==id })==true { altered.insert(id) }
            }
            guard altered.count==(decision.falloff ?? []).count else { throw bad }
            for row in decision.falloff ?? [] {
                guard row.count==4,altered.contains(row[0]),(0...100).contains(row[1]),(0...100).contains(row[2]),
                      (1...200).contains(row[3]) else { throw bad }
                let rec=study.coverage[row[0]],values=[row[1],row[2],row[3]]
                guard values != rec.radial else { throw bad }
                lights[rec.layer]?[rec.light].radial=values
            }
            guard lights==final.lights else { throw bad }
            print("Online transmission receipt · \(seen.count) revised grades · \(altered.count) changed radii or centres · original stop colours, locations and geometry assignments")
        } else if decision.opacity != nil || decision.falloff != nil || base.lights != final.lights { throw bad }
        var joints=base.joints.map { base.registration?.anchors($0) ?? $0 }
        if ink == .character {
            guard study.canvas.layers.map({ $0.anchors?.flatMap { $0 } ?? [] })==joints else { throw bad }
        }
        var rows=base.rows.map { group in group.map { base.registration?.path($0) ?? $0 } }
        if let head=study.portrait {
            let i=head.index
            guard ink == .character,study.proof?.pass == .headForm,
                  Self.ownInk,rows.indices.contains(i),layers[i]=="头",base.movement[i]==nil,
                  head.source.pieces[i].paths==rows[i],decision.redraw.count<=10,
                  decision.negative==nil,decision.reveal==nil,joints==final.joints,
                  decision.keep.count+decision.redraw.count==rows[i].count else { throw bad }
            var seen=Set(decision.keep)
            let original=rows[i]
            for edit in decision.redraw {
                let j=edit.id
                guard original.indices.contains(j),seen.insert(j).inserted,
                      edit.shifts==nil,edit.reach==nil,let path=edit.path else { throw bad }
                let raw=path.split { $0.isWhitespace || $0=="," }
                guard raw.count>1,["M","K","T"].contains(raw[1]),
                      original[j].prefix(6).lowercased()==raw[0].lowercased() else { throw bad }
                let local=try DirectorInk.character.resolve(path,over:[],magnification:head.toLocal.scale)
                guard let xy=DirectorInk.character.coordinates(local,withinCanvas:false) else { throw bad }
                for (k,u) in xy.enumerated() {
                    let low=k.isMultiple(of:2) ? 0 : head.upper
                    guard (Double(low)...960).contains(u) else { throw bad }
                }
                rows[i][j]=head.toStage.path(local)
                guard rows[i][j] != original[j] else { throw bad }
            }
            guard seen==Set(original.indices),rows==final.rows else { throw bad }
            accepted[ink,default:[]].append(final)
            print("Online registered head receipt · \(decision.redraw.count) revised · \(decision.keep.count) original · all other layers, pigments, eye groups and bindings preserved")
            return
        }
        var seen=Set(decision.keep),slots=Set<[Int]>()
        var groups=Set<Int>(),bound=Set<Int>(),linkedRows=0
        var peak=0.0
        guard decision.keep.count==seen.count else { throw bad }
        for change in decision.redraw {
            guard study.targets.indices.contains(change.id),seen.insert(change.id).inserted else { throw bad }
            let target=study.targets[change.id]
            let i=target.layer,j=target.row
            guard rows.indices.contains(i),rows[i].indices.contains(j),slots.insert([i,j]).inserted,
                  target.on==layers[i],target.path==rows[i][j],ink == .scenery || target.on != "头",
                  base.movement[i]==nil else { throw bad }
            if change.shifts != nil || change.reach != nil {
                let shifts=change.shifts ?? []
                guard change.path==nil,ink == .character,
                      let guide=DirectorSectionEdit.Guide(target,on:study.canvas),
                      groups.insert(guide.owner).inserted,bound.isDisjoint(with:guide.layers),
                      joints[guide.owner].count>=6 else { throw bad }
                bound.formUnion(guide.layers)
                let edit=try DirectorSectionEdit(guide,shifts:shifts,reach:change.reach)
                let marks=joints[guide.owner]
                let axis=guide.vertical ? 1 : 0
                let start=Double(marks[axis]),elbow=Double(marks[axis+2]),wrist=Double(marks[axis+4])
                let palm=marks.count==8 ? Double(marks[axis+6]) : wrist
                let sign=start<wrist ? 1.0 : -1.0
                let end=sign>0 ? min(wrist,palm) : max(wrist,palm)
                let amounts=change.reach ?? [0,0]
                guard amounts.count==2,change.reach==nil || (layers[guide.owner].hasSuffix("臂") &&
                    base.contacts[guide.owner]==nil && (elbow-start)*sign>=5 && (end-elbow)*sign>=5) else { throw bad }

                // Independent cubic ease using Bernstein weights. Check
                // the whole longitudinal derivative, not just the two joints.
                func issuedAxis(_ v:Double) -> Double {
                    func ease(_ f:Double) -> Double {
                        let t=min(1,max(0,f))
                        return 3*(1-t)*t*t+t*t*t
                    }
                    let first=Double(amounts[0])*ease((v-start)/(elbow-start))
                    let second=Double(amounts[1])*ease((v-elbow)/(end-elbow))
                    return v+sign*(first+second)
                }
                if let reach=change.reach {
                    let advance=guide.vertical ? Vec2(0,1) : Vec2(1,0)
                    var peak=0.0
                    for step in -8...104 {
                        let v=start+(end-start)*Double(step)/96
                        let point=advance*v
                        let test=edit.map(point,tangent:advance)
                        let gradient=(issuedAxis(v+0.00001)-issuedAxis(v-0.00001))/0.00002
                        guard gradient>0.39,abs(test.point.dot(advance)-issuedAxis(v))<1e-7 else { throw bad }
                        peak=max(peak,abs(gradient-test.tangent.dot(advance)))
                    }
                    guard peak<0.00003 else { throw bad }
                    print("Online arm length · \(layers[guide.owner]) · \(reach) · wrist and palm displacement \(issuedAxis(wrist)-wrist) · peak derivative error \(peak)")
                }
                for row in shifts {
                    for edge in 0...1 {
                        let v=Double(row[0]),u=Double(edge==0 ? guide.low : guide.high)
                        let shifted=u+Double(row[edge+1])
                        let before=guide.vertical ? Vec2(u,v) : Vec2(v,u)
                        let pos=issuedAxis(v)
                        let after=guide.vertical ? Vec2(shifted,pos) : Vec2(pos,shifted)
                        guard edit.map(before).point.distance(to:after)<1e-8 else { throw bad }
                    }
                }
                for k in guide.layers {
                    let old=joints[k]
                    guard old.count.isMultiple(of:2) else { throw bad }
                    for offset in stride(from:0,to:old.count,by:2) {
                        let p=Vec2(Double(old[offset]),Double(old[offset+1]))
                        let q=edit.map(p).point
                        let destination=Double(old[offset+axis])
                        let forward=guide.vertical ? q.y : q.x
                        guard abs(issuedAxis(destination)-forward)<1e-8 else { throw bad }
                        if k==guide.owner {
                            if offset==0 { guard p==q else { throw bad } }
                            if offset>=4 {
                                let amount=sign*Double(amounts[0]+amounts[1])
                                let d=guide.vertical ? Vec2(0,amount) : Vec2(amount,0)
                                guard (q-p).distance(to:d)<1e-8 else { throw bad }
                            }
                        }
                        joints[k][offset]=Int(q.x.rounded())
                        joints[k][offset+1]=Int(q.y.rounded())
                    }
                    guard base.movement[k]==nil,base.backing[k].isEmpty,
                          rows[k]==study.canvas.layers[k].paths,rows[k].count==final.rows[k].count else { throw bad }
                    for s in rows[k].indices {
                        let before=rows[k][s],after=final.rows[k][s]
                        guard try edit.path(before)==after else { throw bad }
                        peak=max(peak,try Self.checkShift(before,after,edit))
                        if before != after { linkedRows+=1 }
                        rows[k][s]=after
                    }
                }
                continue
            }
            guard let path=change.path,!bound.contains(i) else { throw bad }
            let new=try ink.compile(path)
            try checkSections(path,compiled:new)
            guard new != rows[i][j],new.prefix(6).lowercased()==rows[i][j].prefix(6).lowercased() else { throw bad }
            rows[i][j]=new
        }
        guard rows==final.rows,seen==Set(study.targets.indices),joints==final.joints else { throw bad }
        if ink == .character {
            print("Online silhouette anchors · \(joints.count) exact pivots · \(joints.filter { $0.count>2 }.count) articulated layers")
        }
        accepted[ink,default:[]].append(final)
        if ink == .scenery { print("Online set repair · \(decision.redraw.count) contours redrawn · original layers, motions and indices") }
        if groups.isEmpty {
            print("Online silhouette decisions · \(decision.redraw.count) contours redrawn · \(decision.keep.count) retained · \(final.count-decision.redraw.count-decision.keep.count) outside selection · \(final.count) total")
        } else {
            print("Online linked contours · \(groups.count) bindings · \(bound.count) layers · \(linkedRows) rows changed together · \(decision.redraw.count-groups.count) individual drawings · peak error \(peak) · \(final.count) total")
        }
    }
    private var insertBytes=[Data]()
    private var approvedInsert:DirectorInsertDrawing?
    private var insertChoice:Data?

    // Request-local addresses can repeat on a subsequent commission.
    // Tie the table to this chain of original network receipts.
    private var lineRequests=[[Data]:[String]]()
    func noteLineOrder(_ chain:[Data],_ names:[String]) {
        if lineRequests.count>=12 { lineRequests.removeAll(keepingCapacity:true) }
        lineRequests[chain]=names
    }

    // Independently reassemble coordinates from the provider's JSON. No
    // production correction, row normalizer or coordinate mapping here.
    private func localReceipt(_ documents:[Data],_ wire:[Data]) throws -> Data {
        let bad=FilmRequestError.failed
        guard let first=documents.first,documents.last==wire.last,
              var value=try JSONSerialization.jsonObject(with:first) as? [String:Any] else { throw bad }
        if value["eyes"] != nil,let paths=value["mouths"] as? [String],(1...4).contains(paths.count) {
            value["mouths"]=[paths]
            print("Online still mouth · flat group · \(paths.count) exact strokes")
        }
        var available=wire[...]
        for raw in documents {
            guard let i=available.firstIndex(of:raw) else { throw bad }
            available=available.suffix(from:i+1)
        }
        for (offset,receipt) in documents.dropFirst().enumerated() {
            guard let raw=try JSONSerialization.jsonObject(with:receipt) as? [String:Any],
                  raw.count==1 else { throw bad }
            if let changes=raw["changes"] as? [[String:Any]],var windows=value["patches"] as? [[String:Any]] {
                var seen=Set<Int>()
                let count=windows.count
                for entry in changes {
                    guard entry.count==2 || (entry["paths"] is [String] && Set(entry.keys).isSubset(of:["id","paths","lightPaths","lights"])),
                          let id=entry["id"] as? Int,seen.insert(id).inserted,
                          let i=windows.firstIndex(where:{ ($0["id"] as? Int)==id }) else { throw bad }
                    if let paths=entry["paths"] as? [String] {
                        windows[i]=["id":id,"paths":paths]
                        if let lights=entry["lightPaths"] as? [Int] { windows[i]["lightPaths"]=lights }
                        if let marks=entry["lights"] as? [[String:Any]] { windows[i]["lights"]=marks }
                    } else if let marks=entry["lights"] as? [[String:Any]],entry.count==2 {
                        if marks.isEmpty { windows[i].removeValue(forKey:"lights") }
                        else { windows[i]["lights"]=marks }
                    } else if let lights=entry["lightPaths"] as? [Int],entry.count==2 {
                        if lights.isEmpty { windows[i].removeValue(forKey:"lightPaths") }
                        else { windows[i]["lightPaths"]=lights }
                    } else if let delta=entry["transform"] as? [Int],delta.count==3 {
                        windows[i]["transform"]=delta
                        windows[i].removeValue(forKey:"offsets")
                        windows[i].removeValue(forKey:"covered")
                    } else if let shifts=entry["offsets"] as? [[Int]],!shifts.isEmpty {
                        windows[i]["offsets"]=shifts
                        windows[i].removeValue(forKey:"covered")
                    } else if let accepted=entry["covered"] as? [Int],!accepted.isEmpty {
                        windows[i]["covered"]=accepted
                    } else if entry["omit"] as? Bool == true {
                        windows.remove(at:i)
                    } else { throw bad }
                }
                value["patches"]=windows
                print("Online window repair · \(seen.count) addressed · \(count-seen.count) other groups preserved")
                continue
            }
            if let revision=raw["review"] as? [String:Any],value["accents"] != nil,value["fixes"] != nil {
                if let held=revision["intentional"] as? [String] {
                    guard Set(revision.keys).isSubset(of:["fixes","intentional"]),
                          var paths=value["fixes"] as? [String:String],held.count==Set(held).count else { throw bad }
                    let count=paths.count
                    if revision["fixes"] != nil {
                        guard let extra=revision["fixes"] as? [String:String] else { throw bad }
                        for (key,path) in extra {
                            guard paths.updateValue(path,forKey:key)==nil else { throw bad }
                        }
                    }
                    guard Set(held).isDisjoint(with:paths.keys) else { throw bad }
                    value["fixes"]=paths
                    value["intentional"]=held
                    print("Online review decisions retained · \(count) original fixes · \(paths.count-count) new · \(held.count) kept")
                    continue
                }
                guard revision.count==1,let (field,submitted)=revision.first,
                      Set(DirectorDetail.Polish.CodingKeys.allCases.map(\.rawValue)).contains(field),
                      value[field] != nil,!(submitted is NSNull) else { throw bad }
                value[field]=submitted
                print("Online review receipt · \(field) · \(value.count-1) other fields preserved")
                continue
            }
            if let rows=raw["brows"] as? [[String:Any]],var eyes=value["eyes"] as? [[String:Any]] {
                var seen=Set<Int>()
                for row in rows {
                    guard row.count==2,let i=row["index"] as? Int,eyes.indices.contains(i),
                          seen.insert(i).inserted else { throw bad }
                    if let move=row["move"] as? [Int],move.count==2,
                       move.allSatisfy({ (-300...300).contains($0) }) {
                        let start=eyes[i]["browOffset"] as? [Int] ?? [0,0]
                        guard start.count==2,start.allSatisfy({ (-300...300).contains($0) }) else { throw bad }
                        eyes[i]["browOffset"]=zip(move,start).map { $0.0+$0.1 }
                    } else if let paths=row["brow"] as? [String],(1...2).contains(paths.count) {
                        eyes[i]["browOffset"]=nil
                        eyes[i]["brow"]=paths
                    } else { throw bad }
                }
                guard !seen.isEmpty else { throw bad }
                value["eyes"]=eyes
                print("Online brow registration · \(seen.sorted()) · fixed and moving eye drawings preserved")
                continue
            }
            if let update=raw["eye"] as? [String:Any],var eyes=value["eyes"] as? [[String:Any]],
               let i=update["index"] as? Int,eyes.indices.contains(i) {
                let names=Set(update.keys).subtracting(["index"])
                guard !names.isEmpty,names.isSubset(of:["fixed","iris","brow"]) else { throw bad }
                for key in names {
                    guard let strokes=update[key] as? [String],!strokes.isEmpty else { throw bad }
                    if key=="brow" { eyes[i]["browOffset"]=nil }
                    eyes[i][key]=strokes
                }
                print("Online eye components · \(i) · \(names.sorted()) · \(3-names.count) components unchanged")
                value["eyes"]=eyes
                print("Online local eye · \(i) · head, partner, mouth and colour addresses preserved")
                continue
            }
            if let place=raw["place"] as? [Int],value["eyes"] != nil {
                guard raw.count==1,place.count==3,(600...1700).contains(place[0]),
                      abs(Double(place[1]))<=320,abs(Double(place[2]))<=320 else { throw bad }
                print("Online portrait placement command · \(place) · local drawing intact")
                continue
            }
            if let patches=raw["motions"] as? [String:[String:Any]],value["eyes"] != nil {
                guard (1...4).contains(patches.count) else { throw bad }
                print("Online local portrait motion · \(patches.count) measured tracks · drawing locked")
                continue
            }
            if let rows=raw["eyeLayout"] as? [[Int]],let source=value["eyes"] as? [[String:Any]] {
                guard raw.count==1,source.count==2,(1...2).contains(rows.count) else { throw bad }
                _=try Self.mergedEyes(nil,rows,count:2)
                print("Online eye placement · \(rows.count) registrations · entire drawing preserved")
                continue
            }
            if let pair=raw["eyes"] as? [[String:[String]]],let original=value["eyes"] as? [[String:Any]] {
                guard original.count==2,pair.count==2,
                      pair.allSatisfy({ Set($0.keys)==["fixed","iris","brow"] }) else { throw bad }
                value["eyes"]=pair
                print("Online local pair · both eyes · head, mouth and colour addresses preserved")
                continue
            }
            if let still=raw["mouths"] as? [String],!still.isEmpty,value["eyes"] != nil {
                guard still.count<=4 else { throw bad }
                value["mouths"]=[still]
                print("Online local mouth · \(still.count) still strokes · same commissioned face")
                continue
            }
            if let cels=raw["mouths"] as? [[String]],value["eyes"] != nil {
                guard cels.count==4 || cels.count<=1 else { throw bad }
                value["mouths"]=cels
                print("Online local mouth · \(cels.count) cels · same commissioned face")
                continue
            }
            if let surface=raw["faceSurface"] as? [Int],value["eyes"] != nil {
                guard let paths=value["paths"] as? [String],!surface.isEmpty,Set(surface).count==surface.count,
                      surface.allSatisfy(paths.indices.contains) else { throw bad }
                value["faceSurface"]=surface
                continue
            }
            if let controls=raw["acting"] as? [String:Any],value["eyes"] != nil {
                guard Set(controls.keys).isSubset(of:["expressionInk","jawInk"]) else { throw bad }
                for key in ["expressionInk","jawInk"] { value[key]=controls[key] }
                print("Online local acting · original close-up strokes preserved")
                continue
            }
            if let tints=raw["tints"] as? [[String:Any]],value["eyes"] != nil {
                guard raw.count==1,(1...6).contains(tints.count),var rows=value["paths"] as? [String],
                      let owners=value["faceSurface"] as? [Int] else { throw bad }
                var selected=Set<Int>()
                for change in tints {
                    guard change.count==2,let i=change["path"] as? Int,owners.contains(i),
                          rows.indices.contains(i),selected.insert(i).inserted,
                          let paint=change["rgb"] as? String,paint.count==6,UInt32(paint,radix:16) != nil else { throw bad }
                    var row=rows[i].trimmingCharacters(in:.whitespacesAndNewlines)
                    let start=row.hasPrefix("#") ? 1 : 0
                    guard row.count>start+6 else { throw bad }
                    let range=row.index(row.startIndex,offsetBy:start)..<row.index(row.startIndex,offsetBy:start+6)
                    guard row[range].lowercased() != paint.lowercased() else { throw bad }
                    row.replaceSubrange(range,with:paint)
                    rows[i]=row
                }
                value["paths"]=rows
                print("Online face values · \(selected.count) base colours changed · identical path geometry")
                continue
            }
            if let patch=raw["plane"] as? [String:Any],value["eyes"] != nil {
                guard var prior=value["paths"] as? [String],let index=patch["over"] as? Int,
                      prior.indices.contains(index),let rows=patch["paths"] as? [String],(1...3).contains(rows.count),
                      let additions=patch["face"] as? [Int],additions.allSatisfy(rows.indices.contains),
                      var faces=value["faceSurface"] as? [Int] else { throw bad }
                for j in additions { faces.append(prior.count+j) }
                prior.append(contentsOf:rows)
                value["paths"]=prior
                value["faceSurface"]=faces
                print("Online local shade · \(rows.count) new contours · all preceding contours and eye groups retained")
                continue
            }
            if let tone=raw["tone"] as? [String:Any],value["eyes"] != nil {
                guard Set(tone.keys)==["path","wash"],let i=tone["path"] as? Int,
                      let lines=value["paths"] as? [String],lines.indices.contains(i),
                      let wash=tone["wash"] as? [String:Any] else { throw bad }
                var graded=value["pigment"] as? [String:Any] ?? [:]
                graded["paths#\(i)"]=wash
                value["pigment"]=graded
                print("Online close pigment · path \(i) · original eyes, mouth and contours retained")
                continue
            }
            if let patch=raw["pigmentPatch"] as? [String:Any],value["eyes"] != nil {
                guard var paint=value["pigment"] as? [String:Any],!patch.isEmpty else { throw bad }
                let before=paint.count
                var old=0
                for (key,entry) in patch {
                    if paint[key] != nil { old+=1 }
                    if entry is NSNull {
                        guard paint.removeValue(forKey:key) != nil else { throw bad }
                    } else {
                        guard entry is [String:Any] else { throw bad }
                        paint[key]=entry
                    }
                }
                guard old>0,patch.count<=2*old else { throw bad }
                value["pigment"]=paint
                print("Online pigment patch · \(old) addressed · \(before-old) locked · \(paint.count) final")
                continue
            }
            var updates=[String:String]()
            if let numbered=raw["byNumber"] as? [String:String] {
                guard let requested=lineRequests[Array(documents.prefix(offset+2))],
                      numbered.count==requested.count,Set(requested).count==requested.count else { throw bad }
                for (key,revision) in numbered {
                    guard let i=Int(key),String(i)==key,requested.indices.contains(i),
                          updates.updateValue(revision,forKey:requested[i])==nil else { throw bad }
                }
                print("Online numbered drawing · \(requested.count) exact positions")
            } else if let fixes=raw["fixes"] as? [String:String] { updates=fixes }
            if value["patches"] != nil {
                guard (1...72).contains(updates.count),
                      let requested=lineRequests[Array(documents.prefix(offset+2))],
                      requested.count==updates.count,Set(requested)==Set(updates.keys),
                      requested.allSatisfy({ $0.hasPrefix("window[") }) else { throw bad }
            } else if !(1...32).contains(updates.count) { throw bad }
            var pending=updates
            func applying(_ paths:[String],_ field:String) throws -> [String] {
                try paths.enumerated().map { i,original in
                    let key=field+"#"+String(i)
                    guard let new=pending.removeValue(forKey:key) else { return original }
                    guard new != original else { throw bad }
                    return new
                }
            }
            if let lines=value["lines"] as? [String] {
                guard let requested=lineRequests[Array(documents.prefix(offset+2))],
                      requested.count==updates.count,Set(requested)==Set(updates.keys) else { throw bad }
                value["lines"]=try applying(lines,"lines")
            } else if value["heads"] != nil,value["head"] != nil,
               value["masses"] != nil || value["redraw"] != nil {
                let names=value["masses"]==nil ? ["redraw","add"] : ["masses"]
                guard let requested=lineRequests[Array(documents.prefix(offset+2))],
                      requested.count==updates.count,Set(requested)==Set(updates.keys) else { throw bad }
                for name in names {
                    guard var contours=value[name] as? [[String:Any]] else { continue }
                    for i in contours.indices {
                        guard let path=pending.removeValue(forKey:name+"#"+String(i)) else { continue }
                        guard let before=contours[i]["path"] as? String,path != before else { throw bad }
                        contours[i]["path"]=path
                    }
                    value[name]=contours
                }
            } else if var ink=value["strokes"] as? [[String:Any]] {
                for i in ink.indices {
                    let key="strokes#"+String(i)
                    guard let replacement=pending.removeValue(forKey:key) else { continue }
                    guard let old=ink[i]["path"] as? String,old != replacement else { throw bad }
                    ink[i]["path"]=replacement
                }
                let remaining=ink.filter { $0["path"] as? String != "DROP" }
                let retired=updates.values.filter { $0=="DROP" }.count
                guard remaining.count+retired==ink.count else { throw bad }
                value["strokes"]=remaining
                print("Online local pen lines · \(updates.count-retired) replacements · \(retired) explicitly removed · all insertion IDs locked")
            } else if let back=value["accents"] as? [String],var changes=value["fixes"] as? [String:String] {
                for (name,line) in changes {
                    if let replacement=pending.removeValue(forKey:name) {
                        guard line != replacement else { throw bad }
                        changes[name]=replacement
                    }
                }
                value["fixes"]=changes
                value["accents"]=try applying(back,"accents")
                if let front=value["foreground"] as? [String] {
                    value["foreground"]=try applying(front,"newFront")
                }
                if var cels=value["cels"] as? [[String:Any]] {
                    for j in cels.indices {
                        guard let paths=cels[j]["paths"] as? [String] else { throw FilmRequestError.failed }
                        cels[j]["paths"]=try applying(paths,"cels[\(j)].paths")
                    }
                    value["cels"]=cels
                }
                if var groups=value["eyeInk"] as? [[String:Any]] {
                    for j in groups.indices {
                        guard let i=groups[j]["index"] as? Int else { throw bad }
                        for name in ["rim","iris"] {
                            if let paths=groups[j][name] as? [String] {
                                groups[j][name]=try applying(paths,"eyeInk[\(i)]."+name)
                            }
                        }
                    }
                    value["eyeInk"]=groups
                }
                print("Online local polish · \(updates.count) review strokes · underdrawing locked")
            } else if var patches=value["patches"] as? [[String:Any]] {
                for i in patches.indices {
                    guard let id=patches[i]["id"] as? Int,let paths=patches[i]["paths"] as? [String] else { throw bad }
                    patches[i]["paths"]=try applying(paths,"window[\(id)]")
                }
                value["patches"]=patches
            } else {
                guard let paths=value["paths"] as? [String],let mouths=value["mouths"] as? [[String]],
                      var eyes=value["eyes"] as? [[String:Any]] else { throw bad }
                value["paths"]=try applying(paths,"paths")
                if let foreground=value["foreground"] as? [String] {
                    value["foreground"]=try applying(foreground,"foreground")
                }
                value["mouths"]=try mouths.enumerated().map { i,lines in try applying(lines,"mouths[\(i)]") }
                for i in eyes.indices {
                    for field in ["fixed","iris","brow"] {
                        guard let lines=eyes[i][field] as? [String] else { throw bad }
                        eyes[i][field]=try applying(lines,"eyes[\(i)]."+field)
                    }
                }
                value["eyes"]=eyes
            }
            guard pending.isEmpty else { throw bad }
            print("Online local drawing · \(updates.count) addressed lines · all other rows and groups preserved")
        }
        return try JSONSerialization.data(withJSONObject:value)
    }

    func confirmInsert(_ documents:[Data],drawing:DirectorInsertDrawing) throws {
        let data=try localReceipt(documents,insertBytes)
        guard try JSONDecoder().decode(DirectorInsertDrawing.self,from:data)==drawing else { throw FilmRequestError.failed }
        insertBytes=[]
        approvedInsert=drawing
    }

    func confirmInsertChoice(_ pick:DirectorInsertDrawing.Pick,shown:[Int],selected:DirectorInsertDrawing) throws {
        guard let data=insertChoice,let issue=approvedInsert,
              let raw=try JSONSerialization.jsonObject(with:data) as? [String:[Int]],
              raw.count==1,raw["revert"]==pick.revert,(1...2).contains(shown.count),
              Set(shown).count==shown.count,Set(pick.revert).count==pick.revert.count,
              Set(pick.revert).isSubset(of:shown),shown.allSatisfy({ id in
                  issue.patches.contains { $0.id==id && $0.paths != ["KEEP"] }
              }),selected.patches==issue.patches.filter({ !pick.revert.contains($0.id) }) else {
            throw FilmRequestError.failed
        }
        print("Online insert selection · shown \(shown) · GLM withdrew \(pick.revert) · exact remaining changes")
        insertChoice=nil
        approvedInsert=selected
    }

    // Rebuild by descending splices, without using the production merge.
    // Each interval changes all later references by its own length delta.
    func checkInsert(_ sheet:DirectorInsertDrawing.Sheet,base:DirectorInk.Proof,final:DirectorInk.Proof) throws {
        guard let drawing=approvedInsert,base.medium == .scenery,final.medium == .scenery,
              base.rows==sheet.original.pieces.map(\.paths),final.planes==base.planes,
              final.landmark==base.landmark,final.washes==base.washes,final.attachment==base.attachment,
              accepted[.scenery]?.contains(where:{ $0.rows==base.rows })==true else { throw FilmRequestError.failed }
        var rows=base.rows,aim=base.gaze,shots=base.inserts,tracks=base.movement
        for w in sheet.windows {
            let box=w.extent,span=max(box.width,box.height)*4/3
            let target=[box.center.x-span/2,box.center.y-span/2,span]
            let row=w.stageSquare
            let lights=(base.lights[w.layer] ?? []).filter { w.slots.contains($0.path) }
            let slots=lights.map { $0.path-w.slots.lowerBound }.sorted()
            guard slots==w.lights,row.count==7,Array(row.prefix(4))==[w.id,w.layer,w.slots.lowerBound,w.slots.upperBound-1],
                  zip(row.suffix(3),target).allSatisfy({ abs(Double($0.0)/10-$0.1)<0.05001 }) else {
                throw FilmRequestError.failed
            }
        }
        var pigments=base.lights
        guard pigments.count==rows.count else { throw FilmRequestError.failed }
        var changed=0,original=0
        for patch in drawing.patches.sorted(by:{ $0.id>$1.id }) {
            guard sheet.windows.indices.contains(patch.id) else { throw FilmRequestError.failed }
            if patch.paths==["KEEP"],patch.transform==nil { continue }
            let window=sheet.windows[patch.id],i=window.layer
            let selected=(base.inserts[i] ?? []).compactMap { row -> Int? in
                guard row.count==3,row[1]<=window.slots.lowerBound,row[1]+row[2]>=window.slots.upperBound else { return nil }
                return row[0]
            }
            let looks=(base.gaze[i] ?? []).filter { row in
                row.count==4 && row[2]<=window.slots.lowerBound && row[2]+row[3]>=window.slots.upperBound
            }.map { Array($0.prefix(2)) }
            let named=sheet.original.landmark==sheet.original.pieces[i].name
            guard selected==window.shots,looks==window.sight,named==window.landmark,
                  named || !looks.isEmpty || !selected.isEmpty else { throw FilmRequestError.failed }
            print("Online focus provenance · \(selected.count) inserts · \(looks.count) gaze · landmark \(named)")
            var issued=[String]()
            let groups=patch.offsets ?? []
            let ids=groups.flatMap { $0.dropFirst(2) }
            try DirectorPencil.active.withValue(nil) {
                try Self.checkBezierInk(patch.paths.filter { $0 != "KEEP" },medium:.scenery)
            }
            guard groups.count<=16,Set(ids).count==ids.count,
                  ids.allSatisfy({ patch.paths.indices.contains($0) && patch.paths[$0] != "KEEP" }),
                  groups.allSatisfy({ $0.count>=3 && (-512...512).contains($0[0]) && (-512...512).contains($0[1]) }) else {
                throw FilmRequestError.failed
            }
            for (k,line) in patch.paths.enumerated() {
                if line=="KEEP" { issued+=base.rows[i][window.slots] }
                else {
                    var source=try DirectorPencil.active.withValue(nil) { try DirectorInk.scenery.compile(line) }
                    if let move=patch.transform {
                        guard move.count==3,(-512...512).contains(move[0]),(-512...512).contains(move[1]),
                              (250...3000).contains(move[2]) else { throw FilmRequestError.failed }
                        let scale=Double(move[2])/1000
                        let offset=512.0-512.0*scale
                        let registration=DirectorInk.Registration(scale:scale,dx:offset+Double(move[0]),dy:offset+Double(move[1]))
                        let result=registration.path(source)
                        guard let old=DirectorInk.scenery.coordinates(source,withinCanvas:false),
                              let positioned=DirectorInk.scenery.coordinates(result,withinCanvas:false),old.count==positioned.count else {
                            throw FilmRequestError.failed
                        }
                        for n in old.indices {
                            let expected=(old[n]-512)*scale+512+Double(move[n%2])
                            guard abs(expected-positioned[n])<=0.001,(0...1024).contains(positioned[n]) else { throw FilmRequestError.failed }
                        }
                        source=result
                    }
                    if let delta=groups.first(where:{ $0.dropFirst(2).contains(k) }) {
                        let moved=DirectorInk.Registration(scale:1,dx:Double(delta[0]),dy:Double(delta[1])).path(source)
                        guard let a=DirectorInk.scenery.coordinates(source,withinCanvas:false),
                              let b=DirectorInk.scenery.coordinates(moved,withinCanvas:false),a.count==b.count else {
                            throw FilmRequestError.failed
                        }
                        for j in a.indices {
                            guard abs(b[j]-a[j]-Double(delta[j%2]))<=0.001,(0...1024).contains(b[j]) else { throw FilmRequestError.failed }
                        }
                        source=moved
                    }
                    issued.append(window.toStage.path(source))
                }
            }
            if !ids.isEmpty || patch.covered != nil {
                print("Online local exposure receipt · \(ids.count) shifted strokes · \(patch.covered?.count ?? 0) signed occlusions")
            }
            if patch.transform != nil { print("Online insert registration · \(patch.id) · every knot and handle verified") }
            changed+=issued.count
            original+=window.slots.count
            let delta=issued.count-window.slots.count
            func adjusted(_ row:[Int]) throws -> [Int] {
                guard row.count>=2 else { throw FilmRequestError.failed }
                var result=row
                let j=row.count-2,k=row.count-1
                let start=row[j],end=start+row[k]
                if end<=window.slots.lowerBound { return row }
                if start>=window.slots.upperBound { result[j]+=delta }
                else {
                    guard start<=window.slots.lowerBound,end>=window.slots.upperBound else { throw FilmRequestError.failed }
                    result[k]+=delta
                }
                return result
            }
            shots[i]=try shots[i]?.map(adjusted)
            aim[i]=try aim[i]?.map(adjusted)
            if let run=tracks[i]?.run { tracks[i]?.run=try adjusted(run) }
            let destinations:[Int]
            if patch.paths.first=="KEEP" {
                guard patch.lightPaths==nil else { throw FilmRequestError.failed }
                destinations=window.lights
            } else {
                guard patch.lightPaths != nil || window.lights.isEmpty || window.lights==[0] else { throw FilmRequestError.failed }
                destinations=patch.lightPaths ?? window.lights
            }
            guard destinations.count==window.lights.count,Set(destinations).count==destinations.count,
                  destinations.allSatisfy(issued.indices.contains) else { throw FilmRequestError.failed }
            pigments[i]=try pigments[i]?.map { old in
                var next=old
                if window.slots.contains(old.path) {
                    guard let j=window.lights.firstIndex(of:old.path-window.slots.lowerBound) else { throw FilmRequestError.failed }
                    next.path=window.slots.lowerBound+destinations[j]
                } else if old.path>=window.slots.upperBound { next.path+=delta }
                return next
            }
            if let extra=patch.lights,!extra.isEmpty {
                guard extra.count<=12 else { throw FilmRequestError.failed }
                var combined=pigments[i] ?? []
                let keep=patch.paths.first=="KEEP"
                let fresh=try extra.map { input -> DirectorScenery.Piece.Light in
                    guard patch.paths.indices.contains(input.path),input.axis==nil,input.field==nil,
                          !keep || input.path>0,UInt32(input.to,radix:16) != nil,input.to.count==6 else {
                        throw FilmRequestError.failed
                    }
                    let tail=patch.paths.count-input.path
                    let index=issued.count-tail
                    guard issued.indices.contains(index),!destinations.contains(index) else { throw FilmRequestError.failed }
                    var mark=input
                    mark.path=window.slots.lowerBound+index
                    return mark
                }
                combined.insert(contentsOf:fresh,at:base.lights[i]?.count ?? 0)
                guard Set(combined.map(\.path)).count==combined.count else { throw FilmRequestError.failed }
                pigments[i]=combined
                print("Online insert lights · \(fresh.count) local gradients · \(fresh.filter { $0.radial != nil }.count) radial · \(fresh.filter { ($0.end ?? $0.alpha ?? 100)==0 }.count) transparent tails")
            }
            if !destinations.isEmpty {
                print("Online continuous window · \(window.slots.count) original paths · \(destinations.count) anchored gradients · KEEP \(patch.paths.first=="KEEP")")
            }
            rows[i].replaceSubrange(window.slots,with:issued)
        }
        guard rows==final.rows,shots==final.inserts,aim==final.gaze,tracks==final.movement,
              pigments==final.lights else {
            print("Online insert provenance mismatch")
            throw FilmRequestError.failed
        }
        print("Online insert match · \(original) prior · \(changed) painted · \(base.count-original) untouched · all bindings verified")
        approvedInsert=nil
        accepted[.scenery,default:[]].append(final)
    }

    private var pencilChain=[Data]()
    private var paperImage:(String,Data)?
    private var receivedPencil:DirectorPencil?
    private var earlierPencil:DirectorPencil?
    private var splitPencil:Int?
    private var localStudies=[FilmAgentState.InkStudy]()
    func shownStudies() -> [FilmAgentState.InkStudy] { localStudies }
    /// Check both edges against the raw artist-supplied stations without
    /// reusing the compiler's coordinate or pressure decomposition.
    private static func expectedEdges(_ raw:String) throws -> [String] {
        let tokens=raw.split { $0.isWhitespace || $0=="," }.map(String.init)
        if tokens.count>1,tokens[1]=="BAND" {
            guard let w=tokens.firstIndex(of:"W"),(14...50).contains(w),(w-2)%4==0 else { throw FilmRequestError.failed }
            let sizes=tokens[(w+1)...].split(separator:"V",omittingEmptySubsequences:false)
            let n=(w-2)/4
            let numbers=tokens[2..<w].compactMap(Double.init)
            guard (1...2).contains(sizes.count),sizes.allSatisfy({ $0.count==1 || $0.count==n }),
                  numbers.count==n*4 else { throw FilmRequestError.failed }
            let centre=(0..<n).map { Vec2(numbers[4*$0],numbers[4*$0+1]) }
            var edges=[[tokens[0],"T"],[tokens[0],"T"]]
            for i in centre.indices {
                let j=max(i-1,0),k=min(n-1,i+1)
                let a=(centre[j+1]-centre[j]).normalized,b=(centre[k]-centre[k-1]).normalized
                let axis=(a+b).normalized
                let point=centre[i]
                for side in edges.indices {
                    let width=numbers[4*i+2+side]
                    let d=side==0 ? width : -width
                    let x=DirectorInk.coordinate(point.x+axis.y*d),y=DirectorInk.coordinate(point.y-axis.x*d)
                    guard let u=Double(x),let v=Double(y) else { throw FilmRequestError.failed }
                    let shift=Vec2(u,v)-point
                    // Independently check signed distance, equal angle
                    // to each incident normal and the travel direction.
                    guard abs(shift.length-width)<0.00072,
                          abs(shift.dot(a)+shift.dot(b))<0.00145,
                          abs(shift.dot(axis.perpendicular)+d)<0.00072 else { throw FilmRequestError.failed }
                    edges[side]+=[x,y]
                }
            }
            print("Online band · \(n) stations · \(2*n) signed lateral offsets checked")
            return edges.indices.map { i in
                (edges[i]+["W"]+Array(sizes[min(i,sizes.count-1)])).joined(separator:" ")
            }
        }
        guard tokens.count>1,tokens[1]=="X" || tokens[1]=="Y" else { return [raw] }
        guard let w=tokens.firstIndex(of:"W"),(11...38).contains(w),(w-2)%3==0 else {
            throw FilmRequestError.failed
        }
        let sizes=tokens[(w+1)...].split(separator:"V",omittingEmptySubsequences:false)
        guard (1...2).contains(sizes.count),sizes.allSatisfy({ $0.count==1 || $0.count==(w-2)/3 }) else {
            throw FilmRequestError.failed
        }
        return [0,1].map { side in
            var path=[tokens[0],"T"]
            for j in stride(from:2,to:w,by:3) {
                let pair=[tokens[j],tokens[j+1+side]]
                if tokens[1]=="X" { path+=pair } else { path+=pair.reversed() }
            }
            path.append("W")
            path+=sizes[min(side,sizes.count-1)]
            return path.joined(separator:" ")
        }
    }

    // Reconstruct each affine image from the wire's three landmarks
    // using barycentric weights. Compare the supplied widths verbatim.
    private static func checkField(_ field:DirectorPencil.Field,raw:[Substring],landed:String) throws {
        let bad=FilmRequestError.failed
        let v=field.frame.map(Double.init)
        guard [4,6,7,8].contains(v.count) else { throw bad }
        let origin=Vec2(v[0],v[1])
        let x=v.count==6 ? Vec2(v[2],v[3]) : Vec2(v[2],v[1])
        let y=v.count==6 ? Vec2(v[4],v[5]) : Vec2(v[0],v[3])
        // The two diagonals cross at the image of the square's
        // centre. Their intersection gives the four homogeneous
        // weights without using the engine's homography.
        var corners=[Vec2](),weights=[Double]()
        if v.count>6 {
            if v.count==7 {
                let a=Vec2(v[3],v[4]),b=Vec2(v[5],v[6]),f=v[2]/100
                corners=[origin*(1-f)+a*f,origin*(1-f)+b*f,b,a]
            } else {
                corners=[origin,Vec2(v[2],v[3]),Vec2(v[4],v[5]),Vec2(v[6],v[7])]
            }
            func cross(_ a:Vec2,_ b:Vec2) -> Double { a.x*b.y-a.y*b.x }
            let h=corners[2]-corners[0],k=corners[3]-corners[1],j=corners[1]-corners[0]
            let det=cross(h,k)
            guard abs(det)>1e-9 else { throw bad }
            let l=cross(j,k)/det,r=cross(j,h)/det
            weights=[1-l,1-r,l,r]
            guard weights.allSatisfy({ $0>0 }) else { throw bad }
        }
        let saved=landed.split(separator:" ")
        guard saved.count==raw.count,saved.count>=7,
              raw.prefix(2).elementsEqual(saved.prefix(2)),["K","T","M"].contains(raw[1]) else { throw bad }
        var i=2
        while i<raw.count {
            if raw[i]=="W" {
                guard raw[i...].elementsEqual(saved[i...]) else { throw bad }
                return
            }
            if ["L","C","Q","Z"].contains(raw[i]) {
                guard raw[1]=="M",raw[i]==saved[i] else { throw bad }
                i+=1
                continue
            }
            guard i+1<raw.count,let u=Double(raw[i]),let w=Double(raw[i+1]),
                  (0...100).contains(u),(0...100).contains(w),
                  let px=Double(saved[i]),let py=Double(saved[i+1]) else { throw bad }
            let q:Vec2
            if !corners.isEmpty {
                let areas=[(100-u)*(100-w),u*(100-w),u*w,(100-u)*w]
                var p=Vec2.zero,d=0.0
                for index in 0...3 {
                    let weight=weights[index]*areas[index]
                    p+=corners[index]*weight
                    d+=weight
                }
                guard d>0 else { throw bad }
                q=p/d
            } else { q=(origin*(100-u-w)+x*u+y*w)/100 }
            guard abs(q.x-px)<0.000501,abs(q.y-py)<0.000501 else { throw bad }
            i+=2
        }
        guard raw.last=="Z" else { throw bad }
    }

    private static func knots(_ parts:[Substring],original:DirectorPencil.Sheet,landed:String) throws -> String {
        guard let cut=parts.firstIndex(of:"W"),cut>2 else { throw FilmRequestError.failed }
        var path=parts.prefix(2).map(String.init),hits=0
        for (index,token) in parts[2..<cut].enumerated() {
            if token.first=="p" {
                let terms=token.dropFirst().split(separator:":",omittingEmptySubsequences:false)
                let actual=landed.split(separator:" ")
                guard [2,4].contains(terms.count),let id=Int(terms[0]),let t=Double(terms[1]),(0...100).contains(t),
                      (index+hits).isMultiple(of:2),original.strokes.indices.contains(id),
                      path.count+1<actual.count,let x=Double(actual[path.count]),let y=Double(actual[path.count+1]) else {
                    throw FilmRequestError.failed
                }
                let curves=original.strokes[id].spine,f=Double(curves.count)*t/100
                guard !curves.isEmpty else { throw FilmRequestError.failed }
                let i=min(curves.count-1,Int(f)),c=curves[i]
                let u=f-Double(i),v=1-u
                var q:Vec2,direction:Vec2
                if let b=c.b {
                    let p0=c.from*(v*v*v),p1=c.a*(3*u*v*v),p2=b*(3*v*u*u),p3=c.to*(u*u*u)
                    q=p0+p1+p2+p3
                    direction=(c.a-c.from)*(v*v)+(b-c.a)*(2*u*v)+(c.to-b)*(u*u)
                } else {
                    q=c.from*(v*v)+c.a*(2*u*v)+c.to*(u*u)
                    direction=(c.a-c.from)*v+(c.to-c.a)*u
                }
                if terms.count==4 {
                    guard direction.length>0,let a=Double(terms[2]),let b=Double(terms[3]) else {
                        throw FilmRequestError.failed
                    }
                    let h=direction.x,k=direction.y
                    q+=Vec2(h*a-k*b,k*a+h*b)/hypot(h,k)
                }
                guard abs(q.x-x)<=0.000501,abs(q.y-y)<=0.000501 else { throw FilmRequestError.failed }
                path+=[DirectorInk.coordinate(x),DirectorInk.coordinate(y)]
                hits+=1
                continue
            }
            if token.first=="s" || token.first=="e" {
                guard (index+hits)%2==0,let id=Int(token.dropFirst()),original.source.lines.indices.contains(id) else {
                    throw FilmRequestError.failed
                }
                let input=try Self.pressureTerms(original.source.lines[id])
                let terms=try DirectorInk.pressureColumns(input)
                let stop=terms.count-(terms[1]=="T" ? 3 : 5)
                let start=token.first=="s" ? 2 : stop
                guard start>=2,start+1<terms.count,let x=Double(terms[start]),let y=Double(terms[start+1]) else {
                    throw FilmRequestError.failed
                }
                path+=[DirectorInk.coordinate(x),DirectorInk.coordinate(y)]
                hits+=1
            } else { path.append(String(token)) }
        }
        let result=(path+parts[cut...].map(String.init)).joined(separator:" ")
        print("Online pencil contacts · \(hits) knots from original commands")
        return result
    }

    func confirmConstruction(_ plan:DirectorPencil.Construction,first:DirectorPencil.Sheet,
                             proof:DirectorInkProof?) throws {
        guard Self.ownInk,paperImage==nil,first.source==earlierPencil,
              let delivered=receivedPencil,plan.fields==(delivered.fields ?? []),
              plan.drawing.board.target==first.board.target,first.board.subject != .setting else {
            throw FilmRequestError.failed
        }
        try checkPencilEdges(plan.drawing)
        guard receivedPencil==plan.drawing.source,plan.drawing.cells.isEmpty else { throw FilmRequestError.failed }
        // Restore the first candidate before accepting any clean strokes.
        // The construction never acquires IDs in either comparison column.
        receivedPencil=first.source
        earlierPencil=nil
        if let proof {
            guard proof.pass == .pencilReview,proof.paperWindows.isEmpty,
                  proof.caption.contains("Temporary construction sheet.") else { throw FilmRequestError.failed }
            paperImage=("pencil",proof.png)
        }
        print("Online construction · \(first.board.target) · \(plan.drawing.strokes.count) guides · \(plan.fields.count) fields")
    }

    func checkPencilEdges(_ paper:DirectorPencil.Sheet,construction:DirectorPencil.Construction?=nil) throws {
        guard let raw=receivedPencil,paper.strokes.count==paper.source.lines.count else { throw FilmRequestError.failed }
        guard paper.source.axes==(raw.axes ?? construction?.drawing.source.axes) else { throw FilmRequestError.failed }
        let chosen=raw.magnify ?? []
        guard chosen.isEmpty || (Self.ownInk && paper.board.subject == .setting && chosen.count<=2),
              Set(chosen).count==paper.zoom.count else { throw FilmRequestError.failed }
        var seen=Set<[Int]>()
        var slot=0
        for entry in chosen where seen.insert(entry).inserted {
            let crop=paper.zoom[slot]
            guard entry.count==3,(16...1280).contains(entry[2]),
                  crop.width==Double(entry[2]),crop.height==crop.width,
                  Int(floor(crop.center.x))==entry[0],Int(floor(crop.center.y))==entry[1] else {
                throw FilmRequestError.failed
            }
            slot+=1
        }
        var n=0,local=0,depth=0
        for row in raw.lines {
            let parts=row.split { $0.isWhitespace || $0=="," }
            if let tag=parts.first,tag.hasPrefix("@") {
                guard let i=Int(tag.dropFirst()),let fields=raw.fields ?? construction?.fields,fields.indices.contains(i) else {
                    throw FilmRequestError.failed
                }
                for edge in try Self.expectedEdges(parts.dropFirst().joined(separator:" ")) {
                    guard paper.strokes.indices.contains(n),paper.strokes[n].field==fields[i] else { throw FilmRequestError.failed }
                    try Self.checkField(fields[i],raw:edge.split(separator:" "),landed:paper.source.lines[n])
                    if fields[i].frame.count>6 { depth+=1 }
                    n+=1
                    local+=1
                }
            } else if let construction,parts.count>=3,["K","T"].contains(parts[1]),
                      parts.dropFirst(2).contains(where:{ $0.first=="s" || $0.first=="e" || $0.first=="p" }) {
                guard paper.source.lines.indices.contains(n) else { throw FilmRequestError.failed }
                let expected=try Self.knots(parts,original:construction.drawing,landed:paper.source.lines[n])
                guard paper.strokes.indices.contains(n),paper.strokes[n].field==nil,
                      paper.source.lines[n]==expected else { throw FilmRequestError.failed }
                n+=1
            } else {
                for stroke in try Self.expectedEdges(row) {
                    guard paper.strokes.indices.contains(n),paper.strokes[n].field==nil,
                          paper.source.lines[n]==stroke else { throw FilmRequestError.failed }
                    n+=1
                }
            }
        }
        guard n==paper.strokes.count else { throw FilmRequestError.failed }
        if let construction {
            let hidden=Set(construction.drawing.source.lines)
            let matches=paper.source.lines.filter { hidden.contains($0) }.count
            print("Online clean drawing · \(n) freshly issued lines · \(matches) submitted identically to a guide · \(local) in fields")
        }
        if let fields=raw.fields ?? construction?.fields {
            print("Online free fields · \(paper.board.target) · \(fields.count) authored · \(local) local lines verified · \(n-local) full board")
            if depth>0 { print("Online perspective grid · \(depth) projected lines checked by diagonal intersection") }
        }
        let pairs=paper.strokes.count-raw.lines.count
        if pairs>0 {
            print("Online pencil pairs · \(paper.board.target) · \(pairs) paired forms · \(2*pairs) edges checked")
        }
        receivedPencil=paper.source
    }

    func confirmAlternative(_ first:DirectorPencil.Sheet,_ other:DirectorPencil.Sheet) throws {
        guard Self.ownInk,paperImage==nil,first.source==earlierPencil,other.source==receivedPencil,
              first.board.target==other.board.target,first.board.subject != .setting else {
            throw FilmRequestError.failed
        }
        receivedPencil=first.source
        earlierPencil=other.source
    }
    func expectPencilReview(_ study:DirectorPencil.Sheet,proof:DirectorInkProof,
                            alternative:DirectorPencil.Sheet?,redraw:Bool) throws {
        guard let first=receivedPencil,paperImage==nil,proof.pass == .pencilReview,
              Self.ownInk,first.lines+(alternative?.source.lines ?? [])==study.source.lines else {
            throw FilmRequestError.failed
        }
        if redraw {
            guard alternative==nil,study.source==first,proof.paperWindows.count==study.rework.count,
                  (1...2).contains(study.rework.count),proof.caption.contains("Original left, lifted right.") else {
                throw FilmRequestError.failed
            }
            for (i,ids) in study.rework.enumerated() {
                let rect=proof.paperWindows[i]
                guard !ids.isEmpty,proof.caption.contains("lifted IDs \(ids).") else { throw FilmRequestError.failed }
                for id in ids {
                    guard study.strokes.indices.contains(id),
                          let a=study.strokes[id].spine.first?.from,
                          let b=study.strokes[id].spine.last?.to,rect.contains(a),rect.contains(b) else {
                        throw FilmRequestError.failed
                    }
                }
            }
        }
        if !study.zoom.isEmpty {
            guard alternative==nil,study.zoom.allSatisfy(proof.paperWindows.contains),
                  proof.caption.contains("detail you selected") else { throw FilmRequestError.failed }
            let sizes=study.zoom.map { Int($0.width) }
            print("Online pencil direction · \(study.board.target) · \(sizes) requested spans shown at 240 px")
        }
        splitPencil=nil
        if let other=alternative {
            guard other.source==earlierPencil,first != other.source,
                  proof.caption.contains("Right column B, IDs \(first.lines.count)…") else {
                throw FilmRequestError.failed
            }
            splitPencil=first.lines.count
            print("Online pencil alternatives · \(study.board.target) · \(first.lines.count) and \(other.strokes.count) original strokes · \(proof.paperWindows.count) tiles")
        }
        try Self.checkBezierInk(study.source.lines,medium:study.board.medium)
        paperImage=("pencil",proof.png)
    }
    // Compare the submitted fragment to the original parametric curve.
    // Evaluate with Bernstein weights so the check is independent of
    // de Casteljau subdivision used for the editable control points.
    // Independent from the arrangement's de Casteljau subdivision. Eval
    // the percentages the artist actually reads, including their rounding.
    static func checkCrossings(_ observed:[DirectorPencil.Sheet.Crossing],on paper:DirectorPencil.Sheet) throws {
        func centre(_ id:Int,_ at:Double) throws -> Vec2 {
            guard paper.strokes.indices.contains(id), (0...100).contains(at) else { throw FilmRequestError.failed }
            let segments=paper.strokes[id].spine
            let span=at*Double(segments.count)/100
            let i=min(segments.count-1,Int(span))
            guard segments.indices.contains(i) else { throw FilmRequestError.failed }
            let s=segments[i],t=span-Double(i),r=1-t
            if let b=s.b {
                let start=s.from*(r*r*r)+s.a*(3*r*r*t)
                let end=b*(3*r*t*t)+s.to*(t*t*t)
                return start+end
            }
            return s.from*(r*r)+s.a*(2*r*t)+s.to*(t*t)
        }
        var peak=0.0
        for x in observed {
            guard x.first != x.second else { throw FilmRequestError.failed }
            for (id,t) in [(x.first,x.at),(x.second,x.other)] {
                let p=try centre(id,t)
                guard p.distance(to:x.point)<0.0001 else { throw FilmRequestError.failed }
                let delivered=try centre(id,(t*1000).rounded()/1000)
                peak=max(peak,delivered.distance(to:p))
            }
        }
        print("Online crossing receipt · \(observed.count) X junctions · two Bernstein readings each · max rounded error \(peak)")
    }

    private static func slicedPencil(_ row:[Substring],on draft:DirectorPencil.Sheet,
                                     in result:DirectorPencil.Sheet,start:Int) throws -> [String] {
        guard row.count==8,row[4]=="W",let id=Int(row[1]),draft.strokes.indices.contains(id),
              let a=Double(row[2]),let b=Double(row[3]),a>=0,b<=100,b>a else { throw FilmRequestError.failed }
        let line=draft.strokes[id],curves=line.spine
        let sizes=row.suffix(3).compactMap { Double($0) }
        guard sizes.count==3 else { throw FilmRequestError.failed }
        func at(_ c:DirectorPencil.Segment,_ t:Double) -> Vec2 {
            let u=1-t
            if let h=c.b {
                return c.from*(u*u*u)+c.a*(3*u*u*t)+h*(3*u*t*t)+c.to*(t*t*t)
            }
            return c.from*(u*u)+c.a*(2*u*t)+c.to*(t*t)
        }
        var answer=[String]()
        let begin=a*Double(curves.count)/100,end=b*Double(curves.count)/100
        for (j,prior) in curves.enumerated() {
            let left=max(begin,Double(j)),right=min(end,Double(j+1))
            if left>=right { continue }
            let k=start+answer.count
            guard result.strokes.indices.contains(k),let new=result.strokes[k].spine.first,
                  result.strokes[k].spine.count==1,prior.b==nil ? new.b==nil : new.b != nil else {
                throw FilmRequestError.failed
            }
            let source=result.source.lines[k],terms=source.split(separator:" ")
            let pressure=terms.suffix(3).compactMap { Double($0) }
            guard pressure.count==3,terms.first==line.paint.prefix(6) else { throw FilmRequestError.failed }
            for t in 0...12 {
                let u=Double(t)/12,station=left+(right-left)*u
                guard at(prior,station-Double(j)).distance(to:at(new,u))<=0.00072 else { throw FilmRequestError.failed }
                if t%6==0 {
                    let s=(station-begin)/(end-begin)
                    let expected=s<0.5 ? sizes[0]*(1-2*s)+sizes[1]*2*s : sizes[1]*(2-2*s)+sizes[2]*(2*s-1)
                    guard abs(expected-pressure[t/6])<=0.000501 else { throw FilmRequestError.failed }
                }
            }
            answer.append(source)
        }
        guard !answer.isEmpty else { throw FilmRequestError.failed }
        print("Online pencil slice · ID \(id) · \(answer.count) retained arcs · geometry and pressure verified")
        return answer
    }

    func checkPencilReview(_ original:DirectorPencil.Sheet,edits:DirectorPencil,
                           revised:DirectorPencil.Sheet,proof:DirectorInkProof,redraw:Bool) throws {
        guard edits==receivedPencil,paperImage==nil,proof.pass == .pencilReview,
              (redraw ? 1...2 : 2...4).contains(proof.paperWindows.count) else { throw FilmRequestError.failed }
        var ids=Set<Int>(),expected=[String](),reserved=[[Int]](repeating:[],count:2)
        if redraw {
            let rows=edits.lines.map { $0.split { $0.isWhitespace } }
            var masked=Set<Int>()
            for (i,selection) in original.rework.enumerated() {
                let keep=rows.filter { $0.count==2 && $0[0]=="HOLD" && Int($0[1])==i }
                let drawn=rows.contains { $0.first?.first=="@" && Int($0[0].dropFirst())==i }
                guard keep.count==(drawn ? 0 : 1) else { throw FilmRequestError.failed }
                if drawn { masked.formUnion(selection) }
            }
            for j in original.strokes.indices where !masked.contains(j) {
                guard expected.count<revised.strokes.count,
                      original.strokes[j].field==revised.strokes[expected.count].field,
                      original.strokes[j].paint==revised.strokes[expected.count].paint else {
                    throw FilmRequestError.failed
                }
                ids.insert(j)
                expected.append(original.source.lines[j])
            }
            print("Online elected rework · \(original.rework.count) selected regions · \(masked.count) lifted · \(ids.count) locked strokes unchanged")
        }
        var local=0
        for raw in edits.lines {
            let tokens=raw.split { $0.isWhitespace }
            let parts=raw.split { $0.isWhitespace || $0=="," }
            if redraw,tokens.first=="HOLD" { continue }
            if redraw,tokens.first?.first != "@" { throw FilmRequestError.failed }
            if tokens.first=="KEEP" || tokens.first=="REWORK" {
                let offset=tokens.first=="REWORK" ? 2 : 1
                let indices=tokens.dropFirst(offset).compactMap { Int($0) }
                guard let first=indices.first,let last=indices.last,first>=0,first<=last,
                      last<original.strokes.count else { throw FilmRequestError.failed }
                for id in first...last {
                    guard ids.insert(id).inserted,expected.count<revised.strokes.count,
                          revised.strokes[expected.count].field==original.strokes[id].field,
                          revised.strokes[expected.count].paint==original.strokes[id].paint else {
                        throw FilmRequestError.failed
                    }
                    if offset==2 {
                        guard let box=Int(tokens[1]),reserved.indices.contains(box) else { throw FilmRequestError.failed }
                        reserved[box].append(expected.count)
                    }
                    expected.append(original.source.lines[id])
                }
            } else if tokens.first=="SLICE" {
                expected+=try Self.slicedPencil(tokens,on:original,in:revised,start:expected.count)
            } else if let tag=tokens.first,tag.hasPrefix("@") {
                // Independent inverse registration. Verify all control
                // points and require the unscaled widths byte for byte.
                let localPaths=try Self.expectedEdges(tokens.dropFirst().joined(separator:" "))
                for line in localPaths {
                    let parts=[tag]+line.split { $0.isWhitespace || $0=="," }
                    guard let id=Int(parts[0].dropFirst()),proof.paperWindows.indices.contains(id),
                          expected.count<revised.source.lines.count,let w=parts.firstIndex(of:"W"),w>=7 else {
                        throw FilmRequestError.failed
                    }
                    let bounds=proof.paperWindows[id]
                    let issued=revised.source.lines[expected.count]
                    let saved=issued.split(separator:" ")
                    guard saved.count==parts.count-1,saved.prefix(2).elementsEqual(parts[1...2]),
                          saved.dropFirst(w-1).elementsEqual(parts[w...]) else { throw FilmRequestError.failed }
                    for j in 3..<w {
                        guard let v=Double(parts[j]),let coordinate=Double(saved[j-1]) else { throw FilmRequestError.failed }
                        let offset=j.isMultiple(of:2) ? bounds.center.y : bounds.center.x
                        let side=j.isMultiple(of:2) ? bounds.height : bounds.width
                        let ideal=offset+(v-480)*(side/960)
                        guard abs(ideal-coordinate)<=0.000501 else { throw FilmRequestError.failed }
                    }
                    expected.append(issued)
                    local+=1
                }
            } else if parts.count>=3,["K","T"].contains(parts[1]),
                      parts.dropFirst(2).contains(where:{ $0.first=="s" || $0.first=="e" || $0.first=="p" }) {
                guard revised.source.lines.indices.contains(expected.count) else { throw FilmRequestError.failed }
                expected.append(try Self.knots(parts,original:original,landed:revised.source.lines[expected.count]))
            } else { expected+=try Self.expectedEdges(raw) }
        }
        let joints=edits.axes ?? (redraw ? original.source.axes : nil)
        guard expected==revised.source.lines,joints==revised.source.axes,
              reserved.filter({ !$0.isEmpty })==revised.rework else { throw FilmRequestError.failed }
        receivedPencil=revised.source
        if let split=splitPencil {
            let n=ids.filter { $0<split }.count
            print("Online pencil decision · \(original.board.target) · A \(n) · B \(ids.count-n) · \(expected.count-ids.count) redrawn")
        }
        print("Online pencil revision · \(original.board.target) · \(ids.count) untouched · \(original.strokes.count-ids.count) omitted · \(expected.count-ids.count) issued · \(local) on panel")
    }
    func confirmPencil(_ receipts:[Data],study:DirectorPencil) throws {
        let source=try localReceipt(receipts,pencilChain)
        guard try JSONDecoder().decode(DirectorPencil.self,from:source)==study else { throw FilmRequestError.failed }
        earlierPencil=receivedPencil
        receivedPencil=study
        pencilChain=[]
    }

    func checkPaper(_ paper:DirectorPencil.Sheet,proof:DirectorInkProof?,local:DirectorInkProof?,
                    light:DirectorInkProof.Surround?) throws {
        let source=paper.source.lines
        guard receivedPencil==paper.source,paperImage==nil,source.count==paper.strokes.count,
              Self.ownInk==(proof != nil),let local else { throw FilmRequestError.failed }
        if let light {
            let site=light.register
            guard let proof,Self.ownInk,paper.board.subject == .figure,
                  proof.pass == .character,proof.fitsInkReview,proof.width>local.width,proof.height>=local.height,
                  proof.caption.contains("mark for shot \(site.shot), stage \(site.x),\(site.y)"),
                  light.scene.issuedInk==true,
                  pendingSurround?.contains("s\(site.shot) at \(site.x),\(site.y)  "+site.cells)==true,
                  accepted[.scenery]?.contains(where:{ $0.rows==light.scene.pieces.map(\.paths) &&
                     $0.lights==light.scene.pieces.map(\.lights) })==true else { throw FilmRequestError.failed }
            print("Online first colour · confirmed issued set and light map · s\(site.shot)")
        } else if let proof,proof.png != local.png { throw FilmRequestError.failed }
        localStudies.append(.init(name:"GLM‑5.4 · "+paper.board.label,png:local.png))
        try Self.checkBezierInk(source,medium:paper.board.medium)
        var controls=0
        for (raw,line) in zip(source,paper.strokes) {
            let terms=try Self.pressureTerms(raw)
            guard terms.count>=3,line.paint.prefix(6)==terms[0] else { throw FilmRequestError.failed }
            guard !line.spine.isEmpty,let first=line.spine.first,let last=line.spine.last else {
                throw FilmRequestError.failed
            }
            if let w=terms.firstIndex(of:"W") {
                let values=terms[2..<w].compactMap { Double($0) }
                guard values.count>=4,first.from==Vec2(values[0],values[1]),
                      last.to==Vec2(values[values.count-2],values[values.count-1]) else { throw FilmRequestError.failed }
                if terms[1]=="K" {
                    guard values.count==6 || values.count==8,first.a==Vec2(values[2],values[3]),
                          first.b==(values.count==6 ? nil : Vec2(values[4],values[5])) else { throw FilmRequestError.failed }
                }
            }
            controls+=line.spine.count
        }
        let target=paper.board.target
        var sections=0,suggestions=0,bridges=0
        var tips=[Vec2]()
        for line in paper.strokes {
            if let a=line.spine.first?.from,let b=line.spine.last?.to { tips += [a,b] }
        }
        let maxSpan:Double
        switch paper.board.subject {
        case .figure: maxSpan=6
        case .portrait: maxSpan=12
        case .setting: maxSpan=16
        }
        for (id,cell) in paper.cells.enumerated() {
            let open=cell.edges.filter { $0.shape<0 }
            if !open.isEmpty {
                guard open.count<=4,cell.label(id)=="G\(id)",
                      paper.cellGuide.contains("\nG\(id) \(cell.bounds) \(cell.pens) gaps "),
                      paper.cellRules.contains("RRGGBB CELL Gid") else { throw FilmRequestError.failed }
                suggestions+=1
            } else if cell.label(id) != "\(id)" { throw FilmRequestError.failed }
            guard let start=cell.edges.first?.a,start==cell.edges.last?.b,cell.area>0 else { throw FilmRequestError.failed }
            var tip=start
            for item in cell.edges {
                guard tip==item.a else { throw FilmRequestError.failed }
                if item.shape == -1 {
                    let span=item.a.distance(to:item.b)
                    guard item.command == -1,item.handles.isEmpty,span>0,span<=maxSpan+0.00002,
                          tips.contains(where:{ $0.distance(to:item.a)<0.00002 || $0.distance(to:item.b)<0.00002 })
                    else { throw FilmRequestError.failed }
                    bridges+=1
                    tip=item.b
                    continue
                }
                guard paper.strokes.indices.contains(item.shape),
                      paper.strokes[item.shape].spine.indices.contains(item.command-1) else { throw FilmRequestError.failed }
                let piece=paper.strokes[item.shape].spine[item.command-1]
                let handles=[piece.a]+[piece.b].compactMap { $0 }
                let curve=BucketCurve(shape:item.shape,command:item.command,path:0,a:piece.from,b:piece.to,handles:handles,width:0)
                let lines=curve.chords(0.002)
                for step in 0...8 {
                    let p=item.split(Double(step)/8).0.b
                    guard lines.contains(where:{ p.distanceToSegment($0.a,$0.b)<0.004 }) else { throw FilmRequestError.failed }
                }
                tip=item.b
                sections+=1
            }
        }
        print("Online closed cells · \(paper.cells.count-suggestions) fully closed · \(sections) original curve sections · \(suggestions) optional · \(bridges) short spans require explicit G")
        if let proof { paperImage=(target,proof.png) }
        receivedPencil=nil
        earlierPencil=nil
        splitPencil=nil
        print("Online pencil receipt · \(target) · \(source.count) open marks · \(controls) segments")
    }

    private var studyBytes=[Data]()
    private var reviewBytes=[Data]()
    private var confirmedReview:DirectorDetail.Polish?
    func confirmReview(_ documents:[Data],review:DirectorDetail.Polish) throws {
        let submitted=try localReceipt(documents,reviewBytes)
        guard try JSONDecoder().decode(DirectorDetail.Polish.self,from:submitted)==review else {
            throw FilmRequestError.failed
        }
        confirmedReview=review
        reviewBytes=[]
    }

    // Independently reconstruct a partial outline from the two wire
    // strings. Match whole verbs, including every retained handle.
    private func reviewedLine(_ edit:String,source:String,address:String) throws -> String {
        guard edit.hasPrefix("SPAN ") else { return edit }
        func words(_ line:String) -> [String] {
            line.split(whereSeparator:{ $0.isWhitespace || $0=="," }).map(String.init)
        }
        let original=words(source),patch=words(edit)
        let verbs=original.indices.filter { ["M","Q","C","L","Z"].contains(original[$0]) }
        guard address.hasPrefix("paths#"),original.last=="Z",patch.count>=5,patch.last=="@",
              let a=Int(patch[1]),let b=Int(patch[2]),a>=0,b>a,b<verbs.count-1,
              verbs[b+1]>=2 else { throw FilmRequestError.failed }
        let start=verbs[a+1],end=verbs[b+1]-2
        let held=original[..<start]+original[end...]
        var revised=Array(held)
        revised.insert(contentsOf:patch[3..<(patch.count-1)],at:start)
        guard revised != original else { throw FilmRequestError.failed }
        print("Online contour span · \(address) · knots \(a)…\(b) · \(held.count) locked tokens, including both joins")
        return revised.joined(separator:" ")
    }

    func confirmPolish(_ change:DirectorDetail.Polish,room:Int,submitted:DirectorDetail,targets:[String]) throws {
        guard confirmedReview==change,var old=approvedDetail else {
            throw FilmRequestError.failed
        }
        // Independent reconstruction from the wire dictionary. Any
        // accidental change of another line, actor binding or wash fails.
        var claimed=Set<String>()
        func amend(_ name:String,_ rows:inout [String]) throws {
            for i in rows.indices {
                let label=name+"#"+String(i)
                if let new=change.fixes[label] {
                    guard claimed.insert(label).inserted,rows[i] != new else { throw FilmRequestError.failed }
                    rows[i]=try reviewedLine(new,source:rows[i],address:label)
                }
            }
        }
        try amend("paths",&old.paths)
        try amend("foreground",&old.foreground)
        for j in old.eyes.indices {
            try amend("eyes[\(j)].fixed",&old.eyes[j].fixed)
            try amend("eyes[\(j)].iris",&old.eyes[j].iris)
            try amend("eyes[\(j)].brow",&old.eyes[j].brow)
        }
        for j in old.mouths.indices { try amend("mouths[\(j)]",&old.mouths[j]) }
        let before=old
        let tint=change.glaze ?? [:],remove=change.flatten ?? []
        var paint=[String:DirectorFinish.Wash](),bind=[String:String]()
        if tint.isEmpty && remove.isEmpty {
            paint=before.pigment ?? [:]
        } else {
            guard Set(remove).count==remove.count,Set(remove).isDisjoint(with:tint.keys),
                  Set(remove).isSubset(of:Set((before.pigment ?? [:]).keys)) else { throw FilmRequestError.failed }
            for key in before.pigmentAddresses where !remove.contains(key) {
                paint[key]=tint[key] ?? before.pigment?[key]
            }
            old.pigment=paint.isEmpty ? nil : paint
        }
        for n in change.accents.indices { bind["accents#\(n)"]="paths#\(n+before.paths.count)" }
        for n in (change.foreground ?? []).indices { bind["newFront#\(n)"]="foreground#\(n+before.foreground.count)" }
        old.paths+=change.accents
        old.foreground+=change.foreground ?? []
        var touched=Set<Int>(),rimCount=0,movingCount=0
        for addition in change.eyeInk ?? [] {
            let i=addition.index
            guard touched.insert(i).inserted,old.eyes.indices.contains(i),
                  let opening=old.eyes[i].fixed.popLast() else { throw FilmRequestError.failed }
            let base="eyes[\(i)].fixed#"
            let prior=base+String(old.eyes[i].fixed.count)
            let lid=addition.rim ?? [],pigment=addition.iris ?? []
            guard !lid.isEmpty || !pigment.isEmpty else { throw FilmRequestError.failed }
            for n in lid.indices { bind["eyeInk[\(i)].rim#\(n)"]=base+String(old.eyes[i].fixed.count+n) }
            for n in pigment.indices { bind["eyeInk[\(i)].iris#\(n)"]="eyes[\(i)].iris#\(old.eyes[i].iris.count+n)" }
            old.eyes[i].fixed+=lid
            let new=base+String(old.eyes[i].fixed.count)
            old.eyes[i].fixed.append(opening)
            old.eyes[i].iris+=pigment
            rimCount+=lid.count
            movingCount+=pigment.count
            if new != prior,let wash=old.pigment?[prior] {
                guard old.pigment?[new]==nil else { throw FilmRequestError.failed }
                old.pigment?[new]=wash
                old.pigment?[prior]=nil
            }
        }
        if !tint.isEmpty || !remove.isEmpty {
            paint=old.pigment ?? [:]
            for (key,wash) in tint where !before.pigmentAddresses.contains(key) {
                guard let address=bind[key],paint[address]==nil else { throw FilmRequestError.failed }
                paint[address]=wash
            }
            old.pigment=paint.isEmpty ? nil : paint
            guard Set(paint.keys).isSubset(of:Set(old.pigmentAddresses)) else { throw FilmRequestError.failed }
            print("Online portrait pigments · \(tint.count) directed · \(remove.count) flattened · \(paint.count) retained after indexing")
        }
        old.cels=change.cels
        old.eyeLayout=try Self.mergedEyes(old.eyeLayout,change.eyeLayout ?? [],count:old.eyes.count)
        if let row=change.mouthLayout {
            guard row.count==7,!old.mouths.isEmpty else { throw FilmRequestError.failed }
            old.mouthLayout=row
        }
        var verified=Array(before.paths.indices),movedNames=Set<String>()
        if let rows=change.under,!rows.isEmpty {
            let anchors=rows.compactMap(\.first)
            guard Set(anchors).count==rows.count else { throw FilmRequestError.failed }
            for row in rows {
                guard row.count>=2,let anchor=row.first,verified.contains(anchor) else { throw FilmRequestError.failed }
                for (inserted,value) in row.dropFirst().reversed().enumerated() {
                    guard value>anchor,!anchors.contains(value),let from=verified.firstIndex(of:value),
                          movedNames.insert("paths#"+String(value)).inserted else { throw FilmRequestError.failed }
                    verified.remove(at:from)
                    guard let to=verified.firstIndex(of:anchor) else { throw FilmRequestError.failed }
                    // The next reverse insertion goes before this group.
                    guard to>=inserted else { throw FilmRequestError.failed }
                    verified.insert(value,at:to-inserted)
                }
            }
            old.stackOrder=verified+Array(before.paths.count..<old.paths.count)
            print("Online depth edits · \(movedNames.count) original strokes · reference IDs retained")
        }
        if let positions=change.accentAfter {
            let n=before.paths.count
            guard positions.count==change.accents.count else { throw FilmRequestError.failed }
            // Reconstruct by reverse insertion, independently of the
            // production grouping. Equal addresses keep painter order.
            var order=verified
            for i in positions.indices.reversed() {
                let at=positions[i]
                guard at>=(-1),at<n else { throw FilmRequestError.failed }
                var location=0
                if at>=0 {
                    guard let j=order.firstIndex(of:at) else { throw FilmRequestError.failed }
                    location=j+1
                }
                order.insert(n+i,at:location)
            }
            old.stackOrder=order
        }
        let transfers=(change.cels ?? []).flatMap { $0.take ?? [] }
        let withdrawn=(change.withdraw ?? [])+transfers
        let labels=withdrawn.map { "paths#"+String($0) }
        if !withdrawn.isEmpty {
            var moving=Set(before.jawInk ?? [])
            for group in before.hair ?? [] {
                guard group.count==7,group[0]>=0,group[0]<before.paths.count,
                      group[1]>0,group[1]<=before.paths.count-group[0] else { throw FilmRequestError.failed }
                moving.formUnion(group[0]..<(group[0]+group[1]))
            }
            guard Set(withdrawn).count==withdrawn.count,withdrawn.count<=8,
                  withdrawn.allSatisfy(before.paths.indices.contains),moving.isDisjoint(with:withdrawn),
                  Set(before.faceSurface ?? []).isDisjoint(with:withdrawn),claimed.isDisjoint(with:labels),
                  Set(labels).isDisjoint(with:tint.keys),Set(labels).isDisjoint(with:remove),
                  Set(withdrawn).isDisjoint(with:change.accentAfter ?? []) else { throw FilmRequestError.failed }
            for id in transfers {
                old.transferredWashes[id]=before.pigment?["paths#"+String(id)]
            }
            old.withdrawn=Set(withdrawn)
            for key in labels { old.pigment?.removeValue(forKey:key) }
            if old.pigment?.isEmpty==true { old.pigment=nil }
            print("Online portrait withdrawal · \(withdrawn.count) static marks by ID · face, motion and other paint locked")
        }
        let timed=(change.cels ?? []).reduce(0) { $0+$1.paths.count }
        let count=change.accents.count+(change.foreground?.count ?? 0)+rimCount+movingCount+timed
        guard count<=room,count==change.added,claimed==Set(change.fixes.keys),old==submitted else {
            throw FilmRequestError.failed
        }
        if !touched.isEmpty {
            print("Online eye revisions · \(touched.count) groups · \(rimCount) lid · \(movingCount) mobile · aperture pigments verified")
        }
        let held=change.intentional ?? []
        let resolved=claimed.union(labels).union(movedNames)
        guard Set(held).count==held.count,Set(held).isSubset(of:Set(targets)),Set(held).isDisjoint(with:resolved),
              targets.allSatisfy({ held.contains($0) || resolved.contains($0) }) else { throw FilmRequestError.failed }
        print("Online occlusion decisions · \(targets.count) addresses · \(held.count) retained by artist · \(targets.count-held.count) revised")
        print("Online polish match · \(claimed.count) revisions · \(change.accents.count) back · \(change.foreground?.count ?? 0) front · all other commands locked")
        confirmedReview=nil
        approvedDetail=old
    }

    private var penBytes:Data?
    private var penChain=[Data]()
    func confirmPenChain(_ receipts:[Data],lines:DirectorDetail.Inking) throws {
        let data=try localReceipt(receipts,penChain)
        guard try JSONDecoder().decode(DirectorDetail.Inking.self,from:data)==lines else {
            throw FilmRequestError.failed
        }
        penBytes=data
        penChain=[]
    }
    private var planeRequest=false
    func confirmPen(_ plan:DirectorDetail.Inking,submitted:DirectorDetail,room:Int,planes:Bool,targets:Set<Int>) throws {
        let bad=FilmRequestError.failed
        guard planes==planeRequest,let data=penBytes,var exact=approvedDetail,
              try JSONDecoder().decode(DirectorDetail.Inking.self,from:data)==plan,
              let raw=try JSONSerialization.jsonObject(with:data) as? [String:Any],
              raw.count==(plan.keep==nil ? 1 : 2),plan.keep==nil || planes,
              (raw["keep"] as? [Int])==plan.keep,
              (plan.keep ?? []).allSatisfy({ targets.contains($0) }),
              let items=raw["strokes"] as? [[String:Any]],
              items.count==plan.strokes.count,items.count<=room else { throw bad }
        let order=exact.stackOrder ?? Array(exact.paths.indices),first=exact.paths.count
        var painted=order
        let surfaces=Set(exact.faceSurface ?? [])
        var arcs=0,curves=0,clipped=0
        for (i,item) in items.enumerated() {
            let skin=item["skin"] as? Bool
            let keys:Set<String>=skin==nil ? ["after","path"] : ["after","path","skin"]
            guard Set(item.keys)==keys,let slot=item["after"] as? Int,
                  let stroke=item["path"] as? String,order.contains(slot) else { throw bad }
            let raw=stroke.trimmingCharacters(in:.whitespacesAndNewlines)
            let terms=raw.dropFirst(raw.first=="#" ? 7 : 6).split(whereSeparator:{ $0.isWhitespace || $0=="," })
            let command=terms.first
            if skin==true {
                guard planes,command=="I",terms.count>=3,
                      let id=Int(terms[1]),surfaces.contains(id) else { throw bad }
                exact.faceSurface?.append(first+i)
                clipped+=1
            }
            if command=="R" { arcs+=1 }
            if command=="K" { curves+=1 }
            exact.paths.append(stroke)
            guard let target=painted.firstIndex(of:slot) else { throw bad }
            var position=target+1
            while position<painted.count,painted[position]>=first { position+=1 }
            painted.insert(first+i,at:position)
        }
        if !items.isEmpty { exact.stackOrder=painted }
        guard submitted==exact else { throw bad }
        let stage=planes ? "planes" : "ink"
        if clipped>0 { print("Online face shading · \(clipped) explicit clips to original skin supports · addresses verified") }
        print("Online portrait \(stage) · \(items.count) verified lines · \(arcs) arcs · \(curves) pressure curves · previous order and bindings retained")
        if !planes { latestPen=plan }
        approvedDetail=exact
        penBytes=nil
    }

    private var reviewInkBytes:Data?
    private var latestPen:DirectorDetail.Inking?
    func confirmPenReview(_ review:DirectorDetail.Inking.Review,base:DirectorDetail,final:DirectorDetail) throws {
        let bad=FilmRequestError.failed
        guard let raw=reviewInkBytes,let original=latestPen,let prior=approvedDetail,
              try JSONDecoder().decode(DirectorDetail.Inking.Review.self,from:raw)==review,
              base.paths+original.strokes.map(\.path)==prior.paths else { throw bad }
        var changed=base
        var order=base.stackOrder ?? Array(base.paths.indices)
        let start=order.count
        var used=Set<Int>()
        for (i,line) in original.strokes.enumerated() {
            let key=String(i)
            let group=(review.keep.contains(i) ? 1 : 0)+(review.drop.contains(i) ? 1 : 0)+(review.fixes[key]==nil ? 0 : 1)
            guard group==1,used.insert(i).inserted else { throw bad }
            if review.drop.contains(i) { continue }
            let path=review.fixes[key] ?? line.path
            guard let offset=order.firstIndex(of:line.after) else { throw bad }
            var slot=offset+1
            while slot<order.count,order[slot]>=start { slot+=1 }
            order.insert(changed.paths.count,at:slot)
            changed.paths.append(path)
        }
        if changed.paths.count>start { changed.stackOrder=order }
        guard changed==final,used.count==review.keep.count+review.drop.count+review.fixes.count else { throw bad }
        approvedDetail=changed
        latestPen=nil
        reviewInkBytes=nil
        print("Online pen review · \(review.keep.count) kept · \(review.drop.count) withdrawn · \(review.fixes.count) repainted · rest of portrait and acting exact")
    }

    private var savedDetails=[DirectorDetail]()
    private var selectedBytes:Data?
    private var focusBytes,focusChoice:Data?
    private var approvedDetail:DirectorDetail? {
        didSet {
            if let approvedDetail { savedDetails.append(approvedDetail) }
            else { savedDetails=[];selectedBytes=nil }
        }
    }

    func confirmSelection(_ choice:DirectorDetail.Selection,options:[DirectorDetail],
                          studies:[DirectorDetail.Selection.Study],selected:DirectorDetail) throws {
        guard let data=selectedBytes,let raw=try JSONSerialization.jsonObject(with:data) as? [String:Any],
              Set(raw.keys).isSubset(of:["take","cleanup","eyeLayout","mouthLayout"]),let i=raw["take"] as? Int,i==choice.take,
              (raw["eyeLayout"] as? [[Int]])==choice.eyeLayout,
              (raw["mouthLayout"] as? [Int])==choice.mouthLayout,
              (raw["cleanup"] as? [String:String])==choice.cleanup,
              (2...4).contains(options.count),options.indices.contains(i),studies.count==options.count,
              options.allSatisfy({ savedDetails.contains($0) }) else { throw FilmRequestError.failed }
        let latest=approvedDetail==options[i]
        var copy=options[i]
        let shifts=choice.eyeLayout ?? []
        copy.eyeLayout=try Self.mergedEyes(copy.eyeLayout,shifts,count:copy.eyes.count)
        if let row=choice.mouthLayout {
            guard row.count==7,!copy.mouths.isEmpty else { throw FilmRequestError.failed }
            copy.mouthLayout=row
        }
        let changes=choice.cleanup ?? [:]
        guard changes.count<=4 else { throw FilmRequestError.failed }
        var removed=0
        for (name,path) in changes {
            guard studies[i].targets.contains(name),name.hasPrefix("paths#"),
                  let id=Int(name.dropFirst(6)),copy.paths.indices.contains(id),
                  !copy.withdrawn.contains(id),copy.jawInk?.contains(id) != true else { throw FilmRequestError.failed }
            for strand in copy.hair ?? [] {
                guard strand.count==7,!(strand[0]..<(strand[0]+strand[1])).contains(id) else { throw FilmRequestError.failed }
            }
            if path=="DROP" {
                guard studies[i].removable.contains(name),copy.faceSurface?.contains(id) != true else {
                    throw FilmRequestError.failed
                }
                copy.withdrawn.insert(id)
                copy.pigment?.removeValue(forKey:name)
                if copy.pigment?.isEmpty==true { copy.pigment=nil }
                removed+=1
            } else {
                guard path != copy.paths[id] else { throw FilmRequestError.failed }
                copy.paths[id]=try reviewedLine(path,source:copy.paths[id],address:name)
            }
        }
        guard selected==copy else { throw FilmRequestError.failed }
        print("Online portrait choice · \(i) of \(options.count) · \(latest ? "latest" : "earlier") · \(changes.count-removed) replacements · \(removed) withdrawals · \(shifts.count) group placements · exact source and bindings")
        approvedDetail=selected
        selectedBytes=nil
    }

    /// Read the newly added curves back through the *forward* eye
    /// registration. This is independent of the inverse used to store
    /// the model's crop in the original, still editable head.
    func confirmFocal(_ change:DirectorDetail.Focal,desk:DirectorDetail.Focal.Desk,
                      proposed:DirectorDetail,take:Int?,approved:DirectorDetail) throws {
        guard let bytes=focusBytes,let original=approvedDetail,
              try JSONDecoder().decode(DirectorDetail.Focal.self,from:bytes)==change,
              original.eyes.count==2,proposed.eyes.count==2,desk.boards.count==2,
              desk.boards[0].size==desk.boards[1].size else { throw FilmRequestError.failed }
        if let take {
            guard let data=focusChoice,let wire=try JSONSerialization.jsonObject(with:data) as? [String:Int],
                  wire==["take":take],(0...1).contains(take) else { throw FilmRequestError.failed }
        } else if focusChoice != nil { throw FilmRequestError.failed }
        var exact=original,seen=Set<Int>(),washes=original.pigment ?? [:]
        var added=0,checked=0,peak=0.0
        for group in change.eyes {
            let i=group.index
            guard seen.insert(i).inserted,original.eyes.indices.contains(i) else { throw FilmRequestError.failed }
            let prefix="eyes[\(i)].",grid=desk.boards[i],before=original.eyes[i],after=proposed.eyes[i]
            let rim=group.rim ?? [],mobile=group.mobile ?? []
            guard let aperture=before.fixed.last,after.fixed.last==aperture,after.iris.first==before.iris.first,
                  after.fixed.count==before.fixed.count+rim.count,after.iris.count==before.iris.count+mobile.count,
                  (group.fixes ?? [:]).keys.allSatisfy(grid.replaceable.contains) else { throw FilmRequestError.failed }
            let layout=try original.placements()[i]
            let last=before.fixed.count-1
            var addresses=[String:String]()
            func check(_ command:String,_ stored:String,reference:String) throws {
                let local=try DirectorInk.character.resolve(command,over:[reference],magnification:8)
                let posed=try layout?.apply(stored,upper:grid.upper) ?? stored
                let xy=local.split(separator:" ").dropFirst().compactMap { Double($0) }
                let mapped=posed.split(separator:" ").dropFirst().compactMap { Double($0) }
                let verbs=local.split(separator:" ").filter { Double($0)==nil }
                let result=posed.split(separator:" ").filter { Double($0)==nil }
                guard verbs==result,xy.count==mapped.count,!xy.isEmpty,xy.count%2==0 else { throw FilmRequestError.failed }
                for j in stride(from:0,to:xy.count,by:2) {
                    let target=grid.origin+Vec2(xy[j],xy[j+1])*(grid.size/960)
                    peak=max(peak,target.distance(to:Vec2(mapped[j],mapped[j+1])))
                    checked+=1
                }
            }
            guard let white=grid.fixed.last,let iris=grid.iris.first else { throw FilmRequestError.failed }
            for j in before.fixed.indices {
                let name="fixed#\(j)",slot=j==last ? j+rim.count : j
                addresses[name]="fixed#\(slot)"
                if let edit=group.fixes?[name] {
                    try check(edit,after.fixed[slot],reference:white)
                } else if before.fixed[j] != after.fixed[slot] { throw FilmRequestError.failed }
            }
            for j in before.iris.indices {
                let name="iris#\(j)"
                addresses[name]=name
                if let edit=group.fixes?[name] { try check(edit,after.iris[j],reference:iris) }
                else if before.iris[j] != after.iris[j] { throw FilmRequestError.failed }
            }
            for j in rim.indices {
                addresses["rim#\(j)"]="fixed#\(last+j)"
                try check(rim[j],after.fixed[last+j],reference:white)
            }
            for j in mobile.indices {
                let slot=j+before.iris.count
                addresses["mobile#\(j)"]="iris#\(slot)"
                try check(mobile[j],after.iris[slot],reference:iris)
            }
            if !rim.isEmpty {
                let ink=washes.removeValue(forKey:prefix+"fixed#\(last)")
                washes[prefix+"fixed#\(after.fixed.count-1)"]=ink
            }
            for (name,value) in group.glaze ?? [:] {
                guard let target=addresses[name] else { throw FilmRequestError.failed }
                washes[prefix+target]=value
            }
            added+=rim.count+mobile.count
            exact.eyes[i].fixed=after.fixed
            exact.eyes[i].iris=after.iris
        }
        if !washes.isEmpty { exact.pigment=washes }
        guard exact==proposed,peak<0.003,added<=desk.room,approved==(take==1 ? proposed : original) else {
            throw FilmRequestError.failed
        }
        print("Online focal proof · \(seen.count) groups · \(added) added strokes · \(checked) points · peak \(peak) · take \(take ?? 0) · other paint and motion locked")
        approvedDetail=approved
        focusBytes=nil
        focusChoice=nil
    }

    // Count choices on the actual wire before any registration, motion
    // or viewport transform. A copied centreline with changed pressure
    // is different from a freshly drawn contour and from an intact PEN.
    private static func registrationAudit(_ paths:[String],target:String,stage:String,scale:Double,shift:Vec2) throws {
        guard let paper=DirectorPencil.current,paper.board.target==target else { return }
        struct Centre:Hashable { let cubicOrStations:String,points:[Double] }
        func signature(_ words:[Substring]) -> Centre? {
            guard words.count>=3,["K","T"].contains(words[1]),
                  let values=try? DirectorInk.pressureColumns(words),values.count>5 else { return nil }
            let commands=values.dropFirst(2).compactMap { Double($0) }
            guard commands.count+2==values.count else { return nil }
            let points=values[1]=="K" ? Array(commands.dropLast(3)) :
                commands.indices.filter { $0%3 != 2 }.map { commands[$0] }
            return Centre(cubicOrStations:String(values[1]),points:points)
        }
        var source=[Centre:[Int]]()
        for (i,stroke) in paper.source.lines.enumerated() {
            let raw=stroke.split { $0.isWhitespace || $0=="," }
            if let key=signature(raw) { source[key,default:[]].append(i) }
        }
        var originals=Set<Int>(),reink=Set<Int>(),frames=Set<Int>()
        var pressure=0,copied=0,loops=0,cells=0,explicit=0,retipped=0
        for path in paths {
            var raw=path.split { $0.isWhitespace || $0=="," }
            guard raw.count>=3 else { continue }
            if raw[1]=="NIB" {
                guard raw.count>=6 else { throw FilmRequestError.failed }
                retipped+=1
                if raw[4]=="PEN" {
                    guard let id=Int(raw[5]),paper.strokes.indices.contains(id) else { throw FilmRequestError.failed }
                    explicit+=1
                    reink.insert(id)
                    continue
                }
                raw=[raw[0]]+raw.dropFirst(4)
            }
            switch raw[1] {
            case "PEN":
                guard let id=Int(raw[2]),paper.strokes.indices.contains(id) else { throw FilmRequestError.failed }
                explicit+=1
                if raw.count==3 { originals.insert(id) } else { reink.insert(id) }
            case "LOOP":
                loops+=1
                for id in try loopIndices(raw) {
                    guard paper.strokes.indices.contains(id) else { throw FilmRequestError.failed }
                    frames.insert(id)
                }
            case "CELL":
                cells+=1
                for field in raw.dropFirst(2) {
                    let id=try Self.verifiedCell(field,paper)
                    frames.formUnion(paper.cells[id].pens)
                }
            case "K","T":
                pressure+=1
                guard let key=signature(raw),let ids=source[key] else { continue }
                copied+=1
                let compiled=try? paper.board.medium.compile(path)
                let id=ids.first { paper.strokes[$0].paint.dropFirst(6)==compiled?.dropFirst(6) }
                if let id { originals.insert(id) }
                else if let first=ids.first { reink.insert(first) }
            default: break
            }
        }
        let intact=originals.count,weighted=reink.subtracting(originals).count
        let touched=frames.union(originals).union(reink)
        guard touched.isSubset(of:paper.strokes.indices) else { throw FilmRequestError.failed }
        print("Online source ink · \(stage) · \(touched.count)/\(paper.source.lines.count) distinct IDs · PEN \(explicit) · identical \(intact) · pressure or slice \(weighted) · reused centres \(copied)/\(pressure) K/T · LOOP \(loops) · CELL \(cells) · NIB \(retipped) · registration \(scale) [\(shift.x), \(shift.y)]")
    }

    // Keep the independent accounting in the host in original ID order.
    // A partial revision replaces only the IDs that the model mentioned.
    static func mergedEyes(_ previous:[[Int]]?,_ edits:[[Int]],count:Int) throws -> [[Int]]? {
        guard !edits.isEmpty else { return previous }
        let ids=edits.compactMap(\.first)
        guard Set(ids).count==edits.count,edits.allSatisfy({ row in
            row.count==8 && (0..<count).contains(row[0]) && (0...960).contains(row[1]) && (0...960).contains(row[2])
            && (40...220).contains(row[3]) && (40...220).contains(row[4]) && (-45...45).contains(row[5])
            && (-300...300).contains(row[6]) && (-300...300).contains(row[7])
        }) else { throw FilmRequestError.failed }
        let old=previous ?? [],map=Dictionary(uniqueKeysWithValues:zip(ids,edits))
        let held=Set(old.compactMap(\.first))
        return old.map { row in row.first.flatMap { map[$0] } ?? row } + edits.filter { !held.contains($0[0]) }
    }

    func confirmDetail(_ documents:[Data],detail:DirectorDetail) throws {
        let data=try localReceipt(documents,studyBytes)
        var expected=try JSONDecoder().decode(DirectorDetail.self,from:data)
        for item in documents.dropFirst() {
            guard let raw=try JSONSerialization.jsonObject(with:item) as? [String:Any] else { throw FilmRequestError.failed }
            if raw["eyes"] != nil { expected.eyeLayout=nil }
            if let rows=raw["eyeLayout"] as? [[Int]] {
                expected.eyeLayout=try Self.mergedEyes(expected.eyeLayout,rows,count:expected.eyes.count)
            }
            if let place=raw["place"] as? [Int] { expected.placement=place }
            if let patch=raw["plane"] as? [String:Any],let paths=patch["paths"] as? [String] {
                expected.addedPlanes+=paths.count
            }
            guard let edit=raw["motions"] as? [String:Any] else { continue }
            let changes=try JSONDecoder().decode([String:DirectorInk.Movement].self,
                                                   from:JSONSerialization.data(withJSONObject:edit))
            for (name,track) in changes { expected.motionRepairs[name]=track }
        }
        guard !detail.heldMouths,let object=try JSONSerialization.jsonObject(with:data) as? [String:Any],
              object["mouths"] as? [[String]]==detail.mouths,
              expected==detail else { throw FilmRequestError.failed }
        let issued=detail.paths+detail.foreground+detail.mouths.flatMap { $0 }
        let eyes=detail.eyes.flatMap { $0.fixed+$0.iris+$0.brow }
        try Self.registrationAudit(issued+eyes,target:"detail",stage:"head paint",scale:1,shift:.zero)
        studyBytes=[]
        approvedDetail=detail
    }

    private static func placedContacts(_ proof:DirectorInk.Proof) -> [[Int]?] {
        guard let fit=proof.registration else { return proof.contacts }
        return proof.contacts.map { points in
            points?.enumerated().map { i,v in
                guard (-9999...9999).contains(v) else { return v }
                return Int((Double(v)*fit.scale+(i%2==0 ? fit.dx : fit.dy)).rounded())
            }
        }
    }

    /// Rebuild the local contour point by point using Vec2 rotation,
    /// independently of the compiler's command visitor.
    private static func placedEye(_ path:String,_ command:[Int],ceiling:Int) throws -> String {
        let pivot=Vec2(Double(command[1]),Double(command[2]))
        let shift=Vec2(Double(command[6]),Double(command[7]))
        let rotation=Double(command[5])*Angle.deg2rad
        let ink=path.split(separator:" ").map(String.init)
        var result=ink
        let slots=ink.indices.dropFirst().filter { Double(ink[$0]) != nil }
        guard slots.count.isMultiple(of:2) else { throw FilmRequestError.failed }
        for i in stride(from:0,to:slots.count,by:2) {
            let a=slots[i],b=slots[i+1]
            guard let x=Double(ink[a]),let y=Double(ink[b]) else { throw FilmRequestError.failed }
            let d=Vec2(x,y)-pivot
            let scaled=Vec2(d.x*(Double(command[3])/100),d.y*(Double(command[4])/100))
            let value=(pivot+shift)+scaled.rotated(by:rotation)
            guard (0.0...960).contains(value.x),(Double(ceiling)...960).contains(value.y) else {
                throw FilmRequestError.failed
            }
            result[a]=DirectorInk.coordinate(value.x)
            result[b]=DirectorInk.coordinate(value.y)
        }
        return result.joined(separator:" ")
    }

    func checkDetail(_ area:DirectorDetail.Window,base:DirectorInk.Proof,final:DirectorInk.Proof) throws {
        guard let issue=approvedDetail else { throw FilmRequestError.failed }
        let command=issue.placement ?? [1000,0,0]
        guard command.count==3 else { throw FilmRequestError.failed }
        // Independently bound the untransformed source by flattening
        // its Béziers. A far tangent cannot enter the reference extent.
        guard area.source.pieces.indices.contains(area.index) else { throw FilmRequestError.failed }
        guard let originalPivot=try area.source.checked().parts.first(where:{ $0.joint=="头" })?.pivot,
              originalPivot==area.boundPivot,
              area.registeredPin+Vec2(0,Double(DirectorDrawing.stageOffset(area.source.pieces.flatMap(\.paths))))==originalPivot else {
            throw FilmRequestError.failed
        }
        let sourcePaths=area.source.pieces[area.index].paths
        let baseArt=DirectorPart("",0,0,sourcePaths.joined(separator:"\n")).art
        var samples=[Vec2]()
        for (i,shape) in baseArt.shapes.enumerated() where shape.opacity>0 {
            for curve in try BucketCurve.read(shape,shape:i,hide:false) {
                for chord in curve.chords(0.001) {
                    samples.append(chord.a)
                    samples.append(chord.b)
                }
            }
        }
        let occupied=Rect.bounding(points:samples)
        let residual=max(abs(occupied.minX-area.box.minX),abs(occupied.minY-area.box.minY),
                         abs(occupied.maxX-area.box.maxX),abs(occupied.maxY-area.box.maxY))
        guard !samples.isEmpty,residual<0.006 else { throw FilmRequestError.failed }
        let pad=[baseArt.bounds.width-area.box.width,baseArt.bounds.height-area.box.height]
        print("Online portrait paper · discarded handle padding \(pad) · measured extent error \(residual)")
        let width=max(area.box.width,area.box.height)
        let factor=width/800
        let zoom=Double(command[0])/1000
        var worst=0.0
        for p in [Vec2(0,0),Vec2(480,480),Vec2(960,0),Vec2(0,960),Vec2(960,960)] {
            let shift=Vec2(Double(command[1]),Double(command[2]))
            let local=(p-Vec2(480,480))*zoom+shift
            let goal=area.box.center+local*factor
            let actual=p*area.toStage.scale+Vec2(area.toStage.dx,area.toStage.dy)
            let back=goal*area.toLocal.scale+Vec2(area.toLocal.dx,area.toLocal.dy)
            worst=max(worst,actual.distance(to:goal),back.distance(to:p))
        }
        guard worst<1e-5 else { throw FilmRequestError.failed }
        print("Online portrait registration · \(command) · 5 probes forward and inverse · error \(worst)")
        let computed=try area.applied(issue)
        guard let actualPivot=try computed.checked().parts.first(where:{ $0.joint=="头" })?.pivot,
              actualPivot.distance(to:originalPivot)<=1.5 else { throw FilmRequestError.failed }
        print("Online head pin · original binding displacement \(actualPivot.distance(to:originalPivot))")
        let still=area.source.isSilent
        let lipCount=still ? issue.mouths.first?.count ?? 0 : 0
        let layers=issue.cels ?? []
        var stack=layers.filter { $0.after=="BACK" }.map(\.part)
        for name in base.partNames {
            stack.append(name)
            stack+=layers.filter { $0.after==name }.map(\.part)
        }
        guard let newHead=stack.firstIndex(of:"头"),computed.isSilent==still,issue.eyes.count==area.openEyes,
              base.medium == .character,final.medium == .character,stack==final.partNames,
              Set(stack).count==stack.count,Set(base.partNames).isSubset(of:Set(stack)),
              stack.count==final.rows.count,stack.count==final.movement.count,
              stack.count==final.ground.count,stack.count==final.contacts.count,
              stack.count==final.backing.count,stack.count==final.washes.count,
              accepted[.character]?.contains(where:{ $0.partNames==base.partNames && $0.contacts==base.contacts && $0.rows==base.rows && $0.mouths==base.mouths })==true,
              final.registration==nil,computed.pieces.map(\.paths)==final.rows,computed.mouths==final.mouths,
              final.rows.count==base.rows.count+layers.count,final.rows.indices.contains(newHead),
              area.source.pieces[area.index].part=="头",
              final.rows[newHead].count==issue.eyes.reduce(issue.paths.count-issue.withdrawn.count+lipCount+issue.foreground.count,{ $0+$1.fixed.count+$1.iris.count+$1.brow.count }) else {
            print("Online close drawing · registration mismatch")
            throw FilmRequestError.failed
        }
        let originalContacts=Self.placedContacts(base),placed=Self.placedContacts(final)
        guard Set(issue.motionRepairs.keys).isSubset(of:Set(base.partNames)) else { throw FilmRequestError.failed }
        for i in base.rows.indices {
            let old=base.movement[i].map { base.registration?.actorTrack($0) ?? $0 }
            let changed=issue.motionRepairs[base.partNames[i]]
            if let changed {
                guard let old,changed.opacity==old.opacity,changed.linear==old.linear,changed.timing==old.timing,
                      changed.overEyes==old.overEyes,
                      old.keys.count==changed.keys.count,
                      zip(old.keys,changed.keys).allSatisfy({ a,b in a.prefix(2)==b.prefix(2) }) else { throw FilmRequestError.failed }
                print("Online portrait motion · \(changed.keys.count) issued poses · timing, opacity and event intact")
            }
            guard let j=stack.firstIndex(of:base.partNames[i]),originalContacts[i]==placed[j],
                  (changed ?? old)==final.movement[j],
                  base.ground[i]?.placed(base.registration)==final.ground[j],
                  base.backing[i].map({ base.registration?.path($0) ?? $0 })==final.backing[j] else {
                throw FilmRequestError.failed
            }
            if i==area.index { continue }
            let expected=base.rows[i].map { base.registration?.path($0) ?? $0 }
            guard expected==final.rows[j] else { throw FilmRequestError.failed }
        }
        let rawHead=try DirectorInk.character.layer(issue.paths,magnification:area.toLocal.scale).map(area.toStage.path)
        var lifted=Set<Int>()
        for cel in layers {
            let axis=cel.pivot.map { positions in
                positions.enumerated().map { k,x -> Int in
                    let shift=k.isMultiple(of:2) ? area.toStage.dx : area.toStage.dy
                    return Int((Double(x)*area.toStage.scale+shift).rounded())
                }
            }
            guard let j=stack.firstIndex(of:cel.part),j != newHead,DirectorPartLayout.freeOwner(cel.part)=="头",
                  final.ground[j]==nil,placed[j]==nil,final.backing[j].isEmpty else {
                throw FilmRequestError.failed
            }
            if cel.keys.isEmpty {
                guard final.movement[j]==nil,computed.pieces[j].inkMovement==nil,axis==nil,
                      cel.linear==nil,cel.timing==nil,cel.overEyes==nil else { throw FilmRequestError.failed }
            } else {
                guard let motion=final.movement[j],motion.opacity==cel.keys.map({ $0[6] }),
                      motion.keys==cel.keys.map({ Array($0.prefix(6)) }),motion.linear==cel.linear,motion.timing==cel.timing,
                      motion.displacementUnit==area.toStage.scale,
                      motion.pivot==axis,motion.overEyes==cel.overEyes,motion.run==nil,motion.pins==nil else {
                    throw FilmRequestError.failed
                }
            }
            if let ids=cel.take {
                guard cel.paths.isEmpty,(1...8).contains(ids.count),ids.allSatisfy(rawHead.indices.contains),
                      ids.allSatisfy({ lifted.insert($0).inserted && issue.withdrawn.contains($0) }),
                      final.rows[j]==ids.map({ rawHead[$0] }) else { throw FilmRequestError.failed }
                let bands=ids.enumerated().compactMap { slot,id -> DirectorFinish.Band? in
                    guard let wash=issue.transferredWashes[id] else { return nil }
                    return .init(first:slot,count:1,wash:wash)
                }
                guard (final.washes[j] ?? [])==bands else { throw FilmRequestError.failed }
                print("Online cel transfer · \(ids) from head to \(cel.part) after \(cel.after) · \(bands.count) unchanged gradients")
                continue
            }
            guard final.washes[j]==nil else { throw FilmRequestError.failed }
            try Self.checkFills(cel.paths,medium:.character,magnification:area.toLocal.scale)
            try Self.checkBezierInk(cel.paths,medium:.character)
            let raw=try DirectorInk.character.layer(cel.paths,magnification:area.toLocal.scale)
            guard final.rows[j]==raw.map(area.toStage.path) else { throw FilmRequestError.failed }
            print("Online layered close drawing · \(cel.part) · \(raw.count) paths after \(cel.after) · \(cel.keys.count) poses · \(area.toStage.scale) actor units per step")
        }
        let lastPaint=issue.paintOrder.map { issue.paths[$0] }+issue.foreground+issue.mouths.flatMap { $0 }
        let eyePaths=issue.eyes.flatMap { $0.fixed+$0.iris+$0.brow }
        guard lifted.isSuperset(of:issue.transferredWashes.keys) else { throw FilmRequestError.failed }
        let extras=layers.flatMap { $0.paths }+lifted.sorted().map { issue.paths[$0] }
        try Self.registrationAudit(lastPaint+eyePaths+extras,target:"detail",stage:"head approved",
                                   scale:area.toStage.scale,shift:Vec2(area.toStage.dx,area.toStage.dy))
        var underpainting=0
        // Independently compare the unbound head and lip contours with
        // the raw provider paths through the recorded coordinate map.
        for paths in [issue.paths,issue.foreground]+issue.mouths+issue.eyes.flatMap({ [$0.fixed,$0.iris,$0.brow] }) {
            try Self.checkFills(paths,medium:.character,magnification:area.toLocal.scale)
            try Self.checkBezierInk(paths,medium:.character)
            let words=paths.map { $0.split(whereSeparator:{ $0.isWhitespace || $0=="," }) }
            for (i,original) in words.enumerated() where original.count>=3 && original[2]=="last" {
                var row=original
                guard i+1<paths.count,let last=paths.last,
                      let source=try DirectorInk.character.layer([last],magnification:area.toLocal.scale).first else {
                    throw FilmRequestError.failed
                }
                if row[0].hasPrefix("#") { row[0]=row[0].dropFirst() }
                row[2]="0"
                let flat=try DirectorInk.character.resolve(row.joined(separator:" "),over:[source],
                                                            magnification:area.toLocal.scale)
                guard try DirectorInk.character.layer(paths,magnification:area.toLocal.scale)[i]==flat else {
                    throw FilmRequestError.failed
                }
                underpainting+=1
            }
        }
        if underpainting>0 { print("Online underlying strokes · \(underpainting) forward references matched isolated contour") }
        var order=issue.stackOrder ?? Array(rawHead.indices)
        guard order.count==rawHead.count,Set(order)==Set(rawHead.indices) else { throw FilmRequestError.failed }
        for id in issue.withdrawn.sorted() {
            guard let j=order.firstIndex(of:id) else { throw FilmRequestError.failed }
            order.remove(at:j)
        }
        let head=order.map { rawHead[$0] }
        if issue.stackOrder != nil || !issue.withdrawn.isEmpty {
            let marks=issue.faceSurface ?? []
            let translated=marks.compactMap { order.firstIndex(of:$0) }
            guard translated.count==marks.count,final.faceMap?.faceSurface==translated else { throw FilmRequestError.failed }
            for row in issue.hair ?? [] {
                guard row.count==7,let start=order.firstIndex(of:row[0]),
                      let lock=computed.pieces[newHead].hair?.first(where:{ $0.first==start }),
                      lock.count==7,lock[1]==row[1],start+row[1]<=order.count,
                      Array(order[start..<(start+row[1])])==Array(row[0]..<(row[0]+row[1])) else {
                    throw FilmRequestError.failed
                }
            }
            if let jaw=issue.jawInk,!jaw.isEmpty {
                let expected=jaw.compactMap { order.firstIndex(of:$0) }
                guard expected.count==jaw.count,(try computed.checked()).guide?.jawInk==expected else { throw FilmRequestError.failed }
            }
            print("Online portrait depth · \(order.count) contours · registration and references verified")
        }
        let lips=try issue.mouths.map { strokes -> [String] in
            var lines=try DirectorInk.character.layer(strokes,magnification:area.toLocal.scale)
            if let row=issue.mouthLayout {
                guard row.count==7,(0...960).contains(row[0]),(0...960).contains(row[1]),
                      (40...220).contains(row[2]),(40...220).contains(row[3]),abs(Double(row[4]))<=45,
                      abs(Double(row[5]))<=300,abs(Double(row[6]))<=300 else { throw FilmRequestError.failed }
                lines=try lines.map { try Self.placedEye($0,[0]+row,ceiling:area.upper) }
            }
            return lines.map(area.toStage.path)
        }
        if issue.mouthLayout != nil {
            print("Online lip registration · \(lips.count) exposures · \(lips.flatMap { $0 }.count) transformed contours")
        }
        var expected=head
        for (i,eye) in issue.eyes.enumerated() {
            let mapping=issue.eyeLayout?.first(where:{ $0.first==i })
            for (k,part) in [eye.fixed,eye.iris,eye.brow].enumerated() {
                var lines=try DirectorInk.character.layer(part,magnification:area.toLocal.scale)
                if k==2,let delta=eye.browOffset {
                    guard delta.count==2,delta.allSatisfy({ (-300...300).contains($0) }) else { throw FilmRequestError.failed }
                    lines=try lines.map { try Self.placedEye($0,[i,0,0,100,100,0]+delta,ceiling:area.upper) }
                    print("Online brow position · eye \(i) · \(delta) · \(lines.count) contours")
                }
                if let mapping {
                    guard mapping.count==8 else { throw FilmRequestError.failed }
                    lines=try lines.map { try Self.placedEye($0,mapping,ceiling:area.upper) }
                }
                expected+=lines.map(area.toStage.path)
            }
            if let mapping {
                print("Online eye placement · group \(i) · \(mapping) · \(eye.fixed.count+eye.iris.count+eye.brow.count) contours")
            }
        }
        expected+=try DirectorInk.character.layer(issue.foreground,magnification:area.toLocal.scale).map(area.toStage.path)
        if still {
            guard lips.count<=1,base.mouths.isEmpty,final.mouths.isEmpty else { throw FilmRequestError.failed }
            expected+=lips.first ?? []
        } else if lips != final.mouths { throw FilmRequestError.failed }
        guard final.rows[newHead]==expected else { throw FilmRequestError.failed }
        print("Online portrait provenance · \(still ? "silent" : "switch") · \(issue.eyes.count) exact iris groups · \(lipCount) permanent lip contours")
        let actor=try computed.checked()
        guard let face=actor.parts.first(where:{ $0.joint=="头" }) else { throw FilmRequestError.failed }
        let groups=face.eyeGroups ?? face.profileEye.map{ [$0] } ?? []
        guard groups.count==issue.eyes.count,!groups.isEmpty,groups.allSatisfy({ $0.pupil>0 }),
              Set(area.acting?.accents?.keys.map { $0 } ?? []).isSubset(of:Set(actor.guide?.accents?.keys.map { $0 } ?? [])),
              area.acting?.jawInk==nil || actor.guide?.jawInk != nil else { throw FilmRequestError.failed }
        for group in groups where group.inkBounds==true {
            guard let (socket,_)=group.boxes(in:face.art),let span=group.range(in:face.art) else {
                throw FilmRequestError.failed
            }
            if socket.height>=3 { continue }
            let drawn=Array(face.art.shapes[span].prefix(group.eye))
            let start=drawn.count-group.pupil
            let white=DirectorScenery.ProductionContour(drawn[start-1])
            let pupil=DirectorScenery.ProductionContour(drawn[start])
            let box=DirectorInk.paintBox([drawn[start]])
            guard let travel=DirectorDrawing.Speaking.PupilTravel(art:VectorArt(shapes:drawn),count:group.pupil),
                  travel.radius>0,!box.isEmpty else { throw FilmRequestError.failed }
            var seen=0,held=0
            for y in 0..<23 {
                for x in 0..<29 {
                    let p=Vec2(box.minX+box.width*(Double(x)+0.5)/29,box.minY+box.height*(Double(y)+0.5)/23)
                    guard pupil.contains(p) else { continue }
                    seen+=1
                    if white.contains(p) { held+=1 }
                }
            }
            print("Online narrow opening · height \(socket.height) · visible iris \(held)/\(seen) · travel \(travel.radius)")
            guard seen>=12,held*5>=seen*2 else { throw FilmRequestError.failed }
        }
        var addresses=order.map { "paths#\($0)" }
        for (i,eye) in issue.eyes.enumerated() {
            addresses+=eye.fixed.indices.map { "eyes[\(i)].fixed#\($0)" }
            addresses+=eye.iris.indices.map { "eyes[\(i)].iris#\($0)" }
            addresses+=eye.brow.indices.map { "eyes[\(i)].brow#\($0)" }
        }
        addresses+=issue.foreground.indices.map { "foreground#\($0)" }
        let paint=issue.pigment ?? [:],bands=final.washes[newHead] ?? []
        guard bands.count==paint.count,addresses.count+lipCount==final.rows[newHead].count,
              Set(bands.map(\.first)).count==bands.count else { throw FilmRequestError.failed }
        for band in bands {
            guard band.count==1,addresses.indices.contains(band.first),
                  paint[addresses[band.first]]==band.wash,
                  face.art.shapes.indices.contains(band.first),face.art.shapes[band.first].gradient != nil else {
                throw FilmRequestError.failed
            }
        }
        print("Online foreground ink · \(issue.foreground.count) verified marks ahead of \(groups.count) moving eyes")
        print("Online close paint · \(issue.eyes.map{ $0.fixed.count+$0.iris.count }) contours · \(issue.eyes.map{ $0.iris.count }) mobile · \(bands.count) issued gradients")
        approvedDetail=nil
        accepted[.character,default:[]].append(final)
        print("Online close drawing · \(final.rows[newHead].count) registered paths · \(groups.count) movable eyes · \(base.rows.count-1) other layers unchanged · exact response")
    }

    private var issuedBoardBytes:Data?
    private var issuedBoard:DirectorBoard?

    // A semantic revision or a local joint repair is a new author decision.
    // The incoming sheet is captured before the app runs its legacy planner.
    func lockLayout(_ bytes:Data,issued:DirectorBoard,checked:DirectorBoard) throws {
        guard bytes==issuedBoardBytes else { throw FilmRequestError.failed }
        if let full=try? JSONDecoder().decode(DirectorBoard.self,from:bytes),full != issued {
            throw FilmRequestError.failed
        }
        try Self.compareLayout(issued,checked,additions:[])
        issuedBoard=issued
        approvedActions=[]
        balanceTake=nil
        contactPassBytes=nil
        postureBytes=nil
        balanceChanges=[]
        cameraHistory=[]
        signedCamera=nil
        handlingBytes=[]
        approvedHandling=nil
        signedHandling=[:]
        signedClasp=[:]
        claspBytes=nil
        gripInkBytes=nil
        expressionBytes=[]
        actingReadBytes=nil
        eyeBytes=nil
        registeredEyes=nil
        signedExpressions=[]
        balanceBytes=nil
        rehearsalSource=nil
        rehearsalTake=nil
        previousRehearsal=nil
        rehearsalBytes=nil
    }

    // The voice scheduler may set the weight of a shot containing
    // a line. Independently derive that change from local lengths.
    // No dialogue, attribution or provider text in this trace.
    func confirmPacing(_ source:DirectorBoard,_ paced:DirectorBoard,
                       beats:[Int],count:Int,lengths:[Int]) throws {
        guard !beats.isEmpty,beats.count==lengths.count,let issuedBoard,
              Set(beats).count==beats.count else { throw FilmRequestError.failed }
        if let previous=balanceTake { try Self.compareLayout(previous,source,additions:[]) }
        else { try Self.compareLayout(issuedBoard,source,additions:approvedActions) }
        var expected=source,changes=[Int]()
        for (beat,length) in zip(beats,lengths) {
            let i=count==1 ? beat+1 : beat
            guard (0..<count).contains(beat),expected.shots.indices.contains(i),length>0 else {
                throw FilmRequestError.failed
            }
            let duration=max(4,min(8,Int(ceil(Double(length)/4))+2))
            if duration != source.shots[i].weight { changes.append(i+1) }
            expected.shots[i].weight=duration
        }
        guard paced==expected else { throw FilmRequestError.failed }
        balanceTake=expected
        print("Online dialogue timing · \(beats.count) lines · weights changed on \(changes) · every other field unchanged")
    }

    private static func compareLayout(_ original:DirectorBoard,_ staged:DirectorBoard,
                                      additions:[DirectorGestures.Action]) throws {
        guard original.cast==staged.cast,original.shots.count==staged.shots.count,
              original.propDesigns==staged.propDesigns else { throw FilmRequestError.failed }
        let holds=try original.propHolders()
        for (i,shot) in original.shots.enumerated() {
            let check=staged.shots[i]
            var free=shot.freePerformance ?? []
            var moves=shot.moves,actions=shot.originalPerformance ?? []
            for entry in additions where entry.shot==i+1 {
                guard moves.indices.contains(entry.actor),!actions.contains(where:{ $0.actor==entry.actor }) else {
                    throw FilmRequestError.failed
                }
                let channels=shot.openJoints(entry.actor,holding:holds[i].values.contains(entry.actor) || shot.prop != nil,authoredGrip:staged.issuedBindings==true)
                if staged.novelLayout==true,!channels.isEmpty {
                    guard entry.curves.allSatisfy({ channels.contains($0.joint) }) else { throw FilmRequestError.failed }
                    free.append(.init(actor:entry.actor,curves:entry.curves))
                } else {
                    moves[entry.actor]="表情"
                    actions.append(.init(body:entry.body,steps:entry.steps,actor:entry.actor,curves:entry.curves,
                                         allowPelvisFit:entry.allowPelvisFit,bend:entry.bend))
                }
            }
            guard moves==check.moves,actions==(check.originalPerformance ?? []),free==(check.freePerformance ?? []),
                  shot.end==check.end,shot.inkStart==check.inkStart,shot.floorY==check.floorY,shot.weight==check.weight,
                  shot.lens==check.lens,shot.inkFrame==check.inkFrame,
                  shot.inkFocus==check.inkFocus,shot.eyeTracks==check.eyeTracks,shot.faceBeat==check.faceBeat,
                  shot.beat==check.beat,shot.cameraTiming==check.cameraTiming,shot.focusTiming==check.focusTiming,
                  shot.prop==check.prop,shot.carry==check.carry,shot.handoff==check.handoff,
                  shot.palmPath==check.palmPath,shot.palmAngles==check.palmAngles,shot.handshakeBeat==check.handshakeBeat,
                  shot.inkMeeting==check.inkMeeting,
                  shot.flight==check.flight,shot.throwArc==check.throwArc,
                  shot.floorInk==check.floorInk,shot.linkKeys==check.linkKeys,shot.inkEmbrace==check.inkEmbrace,
                  shot.footwork==check.footwork,shot.catchPerformance==check.catchPerformance,
                  shot.propAction==check.propAction,shot.actorView==check.actorView else {
                var groups=[String]()
                if moves != check.moves || actions != (check.originalPerformance ?? []) || free != (check.freePerformance ?? []) { groups.append("motion") }
                if shot.end != check.end || shot.inkStart != check.inkStart || shot.floorY != check.floorY { groups.append("marks") }
                if shot.weight != check.weight { groups.append("weight") }
                if shot.lens != check.lens || shot.inkFrame != check.inkFrame || shot.inkFocus != check.inkFocus { groups.append("lens") }
                if shot.eyeTracks != check.eyeTracks || shot.faceBeat != check.faceBeat { groups.append("face") }
                if shot.beat != check.beat || shot.cameraTiming != check.cameraTiming || shot.focusTiming != check.focusTiming { groups.append("beat") }
                if shot.footwork != check.footwork || shot.floorInk != check.floorInk { groups.append("support") }
                if shot.inkMeeting != check.inkMeeting || shot.inkEmbrace != check.inkEmbrace { groups.append("pair") }
                if shot.actorView != check.actorView { groups.append("view") }
                if groups.isEmpty { groups.append("other contact") }
                print("Online layout mismatch · shot \(i+1) · "+groups.joined(separator:", "))
                throw FilmRequestError.failed
            }
        }
    }

    // Reconstruct the permitted change from the response, separately
    // from the field-by-field decoder used by the app. No unaddressed
    // actor, shot, camera, key or mark can drift across the repair.
    func checkFields(_ bytes:Data,_ original:DirectorBoard,_ result:DirectorBoard,
                     _ unit:DirectorInk.Revision) throws {
        guard issuedBoardBytes==bytes,original != result,
              let raw=try JSONSerialization.jsonObject(with:bytes) as? [String:Any] else { throw FilmRequestError.failed }
        var expected=original
        let keys:[String]
        switch unit {
        case let .angles(indices):
            guard Set(raw.keys)==["yaw"],let values=raw["yaw"] as? [Int],
                  !indices.isEmpty,indices.count==values.count,Set(indices).count==indices.count else {
                throw FilmRequestError.failed
            }
            for (i,value) in zip(indices,values) {
                guard original.cast.indices.contains(i),(-90...90).contains(value),
                      original.cast[i].yaw.map({ (-90...90).contains($0) }) != true else { throw FilmRequestError.failed }
                expected.cast[i].yaw=value
            }
            keys=["yaw"]
        case .views:
            guard Set(raw.keys)==["visibleEyes"],let eyes=raw["visibleEyes"] as? [Int],
                  eyes.count==original.cast.count else { throw FilmRequestError.failed }
            for i in eyes.indices {
                if let old=original.cast[i].visibleEyes,(0...2).contains(old),eyes[i] != old { throw FilmRequestError.failed }
                expected.cast[i].visibleEyes=eyes[i]
            }
            keys=["visibleEyes"]
        case .attachments:
            guard Set(raw.keys)==["movingInk"],let rows=raw["movingInk"] as? [[String:Any]],
                  rows.count<=original.cast.count*4 else { throw FilmRequestError.failed }
            var seen=[Int:Set<String>]()
            let result=try JSONDecoder().decode([DirectorBoard.DrawingCue].self,from:JSONSerialization.data(withJSONObject:rows))
            for (index,entry) in result.enumerated() {
                if let interval=entry.visible {
                    guard DirectorPartLayout.freeOwner(entry.part) != nil,interval.count==2,
                          interval[0]>=1,interval[0]<=interval[1],interval[1]<=original.shots.count,
                          entry.shots.allSatisfy({ interval[0]<=$0 && $0<=interval[1] }) else { throw FilmRequestError.failed }
                }
                guard Set(rows[index].keys).subtracting(["visible"])==["actor","part","event","shots"],
                      original.cast.indices.contains(entry.actor),
                      DirectorPartLayout.freeOwner(entry.part) != nil || ["衣带","尾"].contains(entry.part),
                      (1...90).contains(entry.event.trimmingCharacters(in:.whitespacesAndNewlines).count),
                      !entry.shots.isEmpty,Array(Set(entry.shots)).sorted()==entry.shots,
                      entry.shots.allSatisfy({ $0>=1 && $0<=original.shots.count }),
                      seen[entry.actor,default:[]].insert(entry.part).inserted,
                      seen[entry.actor,default:[]].count<=4 else { throw FilmRequestError.failed }
            }
            expected.movingInk=result
            keys=["movingInk"]
            print("Online motion references · \(result.count) entries · cast and shots retained")
        case let .citations(required):
            guard Set(raw.keys)==["castLinks"],let rows=raw["castLinks"] as? [[String:Any]] else { throw FilmRequestError.failed }
            let list=try JSONDecoder().decode([DirectorBoard.CastLink].self,from:JSONSerialization.data(withJSONObject:rows))
            let names=original.cast.map(\.name),references=Set(list.map(\.citation))
            guard references.count==list.count,references.isSubset(of:Set(required)),
                  references.subtracting(names)==Set(required).subtracting(names) else { throw FilmRequestError.failed }
            for entry in list {
                if let i=names.firstIndex(of:entry.citation) {
                    guard entry.status == .samePerson,entry.actor==i else { throw FilmRequestError.failed }
                }
                if entry.status == .samePerson {
                    guard let index=entry.actor,original.cast.indices.contains(index) else { throw FilmRequestError.failed }
                } else if entry.actor != nil { throw FilmRequestError.failed }
            }
            expected.castLinks=list
            keys=["castLinks"]
            print("Online cast references · \(list.count) addressed · all performers and cuts unchanged")
        case .palette:
            guard Set(raw.keys)==["originalLook"],let paint=raw["originalLook"] as? [String:Any] else {
                throw FilmRequestError.failed
            }
            let art=try JSONDecoder().decode(DirectorBoard.OriginalLook.self,from:JSONSerialization.data(withJSONObject:paint))
            guard let submitted=(paint["style"] ?? paint["treatment"]) as? String,
                  art.name==submitted,art==result.originalLook,(1...36).contains(submitted.count),
                  submitted.utf8.count<=120,submitted.rangeOfCharacter(from:.controlCharacters)==nil,
                  submitted.rangeOfCharacter(from:.newlines)==nil else { throw FilmRequestError.failed }
            expected.originalLook=art
            directedStyle=submitted
            print("Online director · field revision · "+submitted)
            keys=["originalLook"]
        default:
            let target:Int?
            if case let .interaction(choices)=unit {
                guard let number=raw["shot"] as? Int,number>0,choices.contains(number-1) else { throw FilmRequestError.failed }
                target=number-1
                print("Online staged contact · shot \(number) selected from \(choices.count) · explicit fields")
            } else { target=unit.index }
            guard let i=target,original.shots.indices.contains(i),raw["shot"] as? Int==i+1,
                  let patch=raw["set"] as? [String:Any],Set(raw.keys)==["shot","set"],
                  Set(patch.keys).isSubset(of:unit.fields),!patch.isEmpty,
                  var shot=try JSONSerialization.jsonObject(with:JSONEncoder().encode(original.shots[i])) as? [String:Any]
            else { throw FilmRequestError.failed }
            for (field,value) in patch { shot[field]=value }
            expected.shots[i]=try JSONDecoder().decode(DirectorBoard.Shot.self,from:JSONSerialization.data(withJSONObject:shot))
            keys=patch.keys.sorted()
        }
        guard expected==result else { throw FilmRequestError.failed }
        print("Online field receipt · shot \(raw["shot"] as? Int ?? 0) · \(keys) · other fields retained")
    }

    func checkPlacement(_ bytes:Data,_ original:DirectorBoard,_ result:DirectorBoard,allowed:[Int]) throws {
        guard bytes==issuedBoardBytes,let raw=try JSONSerialization.jsonObject(with:bytes) as? [String:Any],
              raw.count==1,let entries=raw["placements"] as? [[String:Any]],!entries.isEmpty,entries.count<=allowed.count else {
            throw FilmRequestError.failed
        }
        var copy=original,seen=Set<Int>(),changed=0
        for entry in entries {
            guard let number=entry["shot"] as? Int,number>0,number<=copy.shots.count,
                  let marks=entry["end"] as? [Int],marks.count==copy.cast.count else { throw FilmRequestError.failed }
            var last=number
            if let through=entry["through"] as? Int {
                guard Set(entry.keys)==["shot","end","through"],through>number,through<=copy.shots.count,
                      Array((number-1)..<through)==allowed,original.issuedWalking==true else { throw FilmRequestError.failed }
                last=through
                for i in number..<through {
                    let cut=original.shots[i]
                    guard !original.startsPlace(at:i),!cut.airborneCatch,
                          cut.originalPerformance?.contains(where:{ $0.travel != nil }) != true,
                          !cut.moves.contains(where:{ DirectorBoard.isWalk($0) || $0=="扑跃" }) else { throw FilmRequestError.failed }
                }
                print("Online held position · \(number)…\(through) · explicit range in GLM response")
            } else if Set(entry.keys) != ["shot","end"] { throw FilmRequestError.failed }
            for n in number...last {
                guard allowed.contains(n-1),seen.insert(n).inserted else { throw FilmRequestError.failed }
                if copy.shots[n-1].end != marks { changed+=1 }
                copy.shots[n-1].end=marks
            }
        }
        guard copy==result,changed>0 else { throw FilmRequestError.failed }
        print("Online position repair · \(changed) cuts · all subjects, lenses and acting keys retained")
    }

    func checkObjectDesign(_ bytes:Data,_ original:DirectorBoard,_ result:DirectorBoard) throws {
        guard bytes==issuedBoardBytes,let raw=try JSONSerialization.jsonObject(with:bytes) as? [String:Any],
              raw.count==1,let replies=raw["propDesigns"] as? [String:String],
              Set(replies.keys)==Set(original.shots.compactMap(\.prop)) else { throw FilmRequestError.failed }
        var witness=original
        witness.propDesigns=replies.isEmpty ? nil : replies
        guard witness==result else { throw FilmRequestError.failed }
        print("Online object design · \(replies.count) descriptions · no changes to shots or cast")
    }

    private var poseBytes:Data?

    func checkPoseRevision(_ data:Data,_ input:DirectorBoard,_ revised:DirectorBoard,
                           actor:Int,indices:[Int]) throws {
        guard data==poseBytes,let poseBytes else { throw FilmRequestError.failed }
        let fix=try JSONDecoder().decode(DirectorPoseRevision.self,from:poseBytes)
        var witness=input,seen=Set<Int>()
        for row in fix.poses {
            guard row.actor==actor,row.shot>=1,row.shot<=input.shots.count,indices.contains(row.shot-1),
                  seen.insert(row.shot-1).inserted else { throw FilmRequestError.failed }
            let i=row.shot-1
            let free=input.shots[i].freePerformance?.contains(where:{ $0.actor==actor })==true
            let tracks=free ? input.shots[i].freePerformance : input.shots[i].originalPerformance
            guard let slot=tracks?.firstIndex(where:{ $0.actor==actor }),input.shots[i].moves.indices.contains(actor),
                  row.move==(free ? input.shots[i].moves[actor] : "表情") else { throw FilmRequestError.failed }
            let target:WritableKeyPath<DirectorBoard.Shot,[DirectorBoard.OriginalPerformance]?> =
                free ? \.freePerformance : \.originalPerformance
            witness.shots[i].moves[actor]=row.move
            if let links=row.links {
                guard row.curves==nil,!links.isEmpty,var prior=tracks?[slot].curves else {
                    throw FilmRequestError.failed
                }
                var n=0
                for j in prior.indices where links.contains(prior[j].joint) {
                    guard prior[j].link != true,prior[j].hasCutPose else { throw FilmRequestError.failed }
                    prior[j].link=true
                    n+=1
                }
                guard links.count==n else { throw FilmRequestError.failed }
                witness.shots[i][keyPath:target]?[slot].curves=prior
                print("Online link confirmation · shot \(row.shot) · \(n) linked joints · all keys unchanged")
            } else {
                guard let curves=row.curves else { throw FilmRequestError.failed }
                witness.shots[i][keyPath:target]?[slot].curves=curves
            }
        }
        guard seen==Set(indices),witness==revised else { throw FilmRequestError.failed }
        self.poseBytes=nil
        print("Online pose revision · actor \(actor) · \(fix.poses.map(\.shot)) · \(input.shots.count-indices.count) other shots and all scene data preserved")
    }

    private var gestureHistory=[Data]()
    private var keyProvenance=[Data:Data]()
    private var mountBytes:Data?

    func confirmMount(_ proposal:DirectorPropDrawing.Mount,base:DirectorPropDrawing,final:DirectorPropDrawing) throws {
        let bad=FilmRequestError.failed
        guard let data=mountBytes,try JSONDecoder().decode(DirectorPropDrawing.Mount.self,from:data)==proposal,
              let raw=try JSONSerialization.jsonObject(with:data) as? [String:Any],Set(raw.keys)==["links"],
              let commands=raw["links"] as? [[String:Any]],commands.count==proposal.links.count,
              !base.operates,!final.operates,base.grasp==final.grasp,base.grips==final.grips,
              base.exposure==final.exposure,base.contact==final.contact,base.washes==final.washes,
              accepted[.prop]?.contains(where:{ $0.rows==[base.paths] && $0.grasp==base.grasp && $0.grips==base.grips &&
                  $0.contact==base.contact && $0.washes==[base.washes] && $0.exposure==base.exposure })==true else { throw bad }
        var slots=Set<Int>(),expected=base.paths,unchanged=0,adjusted=0
        for command in commands {
            guard let group=command["members"] as? [Int],!group.isEmpty,command.count==2,
                  group.allSatisfy(base.paths.indices.contains),Set(group).count==group.count,
                  slots.isDisjoint(with:group) else { throw bad }
            slots.formUnion(group)
            if let d=command["by"] as? [Double],d.count==2 {
                for index in group {
                    let source=base.paths[index].split(separator:" ").map(String.init)
                    guard index<final.paths.count else { throw bad }
                    let target=final.paths[index].split(separator:" ").map(String.init)
                    guard source.count==target.count,source.first==target.first else { throw bad }
                    var n=0
                    for i in source.indices.dropFirst() {
                        if let x=Double(source[i]) {
                            guard let y=Double(target[i]),abs(y-x-d[n%2])<=0.00051 else { throw bad }
                            n+=1
                        } else if source[i] != target[i] { throw bad }
                    }
                    guard n>0,n%2==0 else { throw bad }
                    adjusted+=1
                    expected[index]=final.paths[index]
                }
            } else if let lines=command["add"] as? [String],(1...4).contains(lines.count) {
                expected+=try DirectorInk.prop.layer(lines)
            } else if command["separate"] as? Bool==true { unchanged+=1 }
            else { throw bad }
        }
        guard expected==final.paths else { throw bad }
        accepted[.prop,default:[]].append(try DirectorInk.prop.proof(final))
        mountBytes=nil
        print("Online object connections · \(adjusted) paths moved · \(final.paths.count-base.paths.count) added · \(unchanged) intentionally separate groups · grip and lighting locked")
    }

    private var reachBytes:Data?

    func confirmGrip(_ controls:DirectorGripRevision,base:DirectorPropDrawing,final:DirectorPropDrawing) throws {
        guard let data=reachBytes,
              let object=try JSONSerialization.jsonObject(with:data) as? [String:Any],Set(object.keys)==["grips","contact","exposure"],
              let display=object["exposure"] as? [String:Any],let exposure=final.exposure,
              display["depth"] as? String==exposure.depth,display["shots"] as? [Int]==exposure.shots,
              let measured=display["center"] as? [Int],measured.count==2,measured==exposure.center,
              display["conceal"] as? Bool==exposure.conceal,controls.exposure==exposure,base.exposure?.shots==exposure.shots,
              let grips=object["grips"] as? [Int],let contact=object["contact"] as? [[Int]],
              controls.grips==grips,controls.contact==contact,final.grips==grips,final.contact==contact,
              base.paths==final.paths,base.washes==final.washes,base.casework==nil,final.casework==nil,
              base.lid==nil,final.lid==nil,
              accepted[.prop]?.contains(where:{ $0.rows==[base.paths] && $0.lid==nil && $0.grips==base.grips &&
                  $0.contact==base.contact && $0.exposure==base.exposure && $0.washes==[base.washes] })==true else { throw FilmRequestError.failed }
        let proof=try DirectorInk.prop.proof(final)
        accepted[.prop,default:[]].append(proof)
        reachBytes=nil
        print("Online reach registered · \(grips[4]) px · \(contact.count) model keys · \(final.paths.count) paths unchanged")
    }

    private var eyeBytes:Data?
    private var registeredEyes:DirectorEyePass?

    func checkEyePatch(_ before:DirectorEyePass,_ after:DirectorEyePass,slots:[Int]) throws {
        struct Patch:Decodable { let retakes:[String:[[Int]]] }
        guard let bytes=eyeBytes,registeredEyes==before,
              let patch=try? JSONDecoder().decode(Patch.self,from:bytes),
              !slots.isEmpty,slots.allSatisfy(before.tracks.indices.contains),
              Set(patch.retakes.keys)==Set(slots.map(String.init)) else { throw FilmRequestError.failed }
        var rows=before.tracks
        for i in slots.sorted(by:>) {
            guard let keys=patch.retakes[String(i)] else { throw FilmRequestError.failed }
            if keys.isEmpty { rows.remove(at:i);continue }
            let pair=before.tracks[i]
            rows[i]=DirectorEyePass.Take(shot:pair.shot,actor:pair.actor,keys:keys)
        }
        guard after.tracks==rows else { throw FilmRequestError.failed }
        registeredEyes=after
        print("Online eye patch · \(slots.count) rows · \(before.tracks.count-rows.count) withdrawn · \(before.tracks.count-slots.count) retained")
    }
    func confirmEyes(_ take:DirectorEyePass,before:DirectorBoard,after:DirectorBoard) throws {
        guard eyeBytes != nil,let issuedBoard,registeredEyes==take else { throw FilmRequestError.failed }
        if let previous=balanceTake { try Self.compareLayout(previous,before,additions:[]) }
        else { try Self.compareLayout(issuedBoard,before,additions:approvedActions) }
        var expected=before
        for row in take.tracks {
            guard row.shot>=1,row.shot<=before.shots.count,before.cast.indices.contains(row.actor),
                  expected.shots[row.shot-1].eyeTrack(row.actor)==nil else { throw FilmRequestError.failed }
            let prior=expected.shots[row.shot-1].eyeTracks ?? []
            let channel=DirectorBoard.Shot.EyeTrack(actor:row.actor,keys:row.keys)
            expected.shots[row.shot-1].eyeTracks=prior+[channel]
        }
        guard after==expected else { throw FilmRequestError.failed }
        balanceTake=expected
        eyeBytes=nil
        registeredEyes=nil
        let count=take.tracks.reduce(0) { $0+$1.keys.count }
        print("Online eye direction · \(take.tracks.count) tracks · \(count) keys · earlier directions locked")
    }

    private var expressionBytes=[Data]()
    private var actingReadBytes:Data?
    private var signedExpressions=[DirectorExpression]()

    func confirmActingRead(_ review:DirectorExpression.Retake,shown:Int,
                           base:DirectorExpression,final:DirectorExpression) throws {
        guard let data=actingReadBytes,let source=try JSONSerialization.jsonObject(with:data) as? [String:Any],
              Set(source.keys)==Set(["pose","replace"]),let n=source["pose"] as? Int,n==shown,n==review.pose,
              let rows=source["replace"] as? [[Int]],rows==review.replace,
              let index=signedExpressions.firstIndex(of:base),base.poses.indices.contains(n-1),
              base.keys.contains(where:{ $0[2]==n }),final.actor==base.actor,
              final.rounded==base.rounded,final.keys==base.keys,final.poses.count==base.poses.count else {
            throw FilmRequestError.failed
        }
        for (i,pose) in final.poses.enumerated() {
            let expected=i==n-1 && !rows.isEmpty ? rows : base.poses[i]
            guard pose==expected else { throw FilmRequestError.failed }
        }
        signedExpressions[index]=final
        actingReadBytes=nil
        print("Online acting receipt · pose \(n) · \(rows.count) replacement rows · \(base.keys.count) keys unchanged")
    }

    /// Rebuild spacing from the delivered integers using de Casteljau,
    /// independently of the runtime polynomial. Include the frame before
    /// each held change so the lip sheet cannot report a false ramp.
    private static func spacingChart(_ track:DirectorBoard.Shot.EyeTrack,_ times:[Int]) -> Set<Int> {
        var visible=Set(times)
        for (i,key) in track.keys.dropLast().enumerated() where key.count>6 {
            let a=times[i],b=times[i+1]
            if [key[6],key[8],key[10]].contains(-1) { visible.insert(b-1) }
            if [key[6],key[8],key[10]].max() != -1 {
                let d=Int((Double(b-a)/3).rounded())
                visible.formUnion([a+d,b-d])
            }
        }
        return visible
    }
    private static func checkEyeSpacing(_ track:DirectorBoard.Shot.EyeTrack,frames:Range<Int>,times:[Int]) throws {
        let copy=try JSONDecoder().decode(DirectorBoard.Shot.EyeTrack.self,from:JSONEncoder().encode(track))
        let aiming=track.keys.contains { $0[2] != 0 || $0[3] != 0 }
        guard track==copy,track.valid,track.aims==aiming,track.landmarks(times)==spacingChart(track,times) else {
            throw FilmRequestError.failed
        }
        for f in frames {
            let i=times.lastIndex(where:{ $0<=f }) ?? 0,j=min(i+1,times.count-1)
            let first=track.keys[i],last=track.keys[j]
            let u=Double(f-times[i])/Double(max(1,times[j]-times[i]))
            func lerp(_ a:Double,_ b:Double) -> Double { a+(b-a)*u }
            func point(_ k:Int,_ pair:Int) -> Double {
                let a=Double(first[k]),b=Double(last[k])
                if i==j || (first.count>6 && first[pair] == -1) { return a }
                let p=first.count>6 ? a+(b-a)*Double(first[pair])/100 : a
                let q=first.count>6 ? a+(b-a)*Double(first[pair+1])/100 : b
                let mid=lerp(p,q)
                return lerp(lerp(lerp(a,p),mid),lerp(mid,lerp(q,b)))
            }
            let x=point(2,8),y=point(3,8),length=max(100,hypot(x,y)),open=point(1,6)/100
            for flip in [false,true] {
                let p=track.sample(f,times:times,mirrored:flip)
                let sign=flip ? -1.0 : 1.0
                guard let iris=p.aperture,abs(iris-open)<1e-9,abs(p.height-max(0.08,open))<1e-9,
                      abs(p.lids.closure-max(0,1-open))<1e-9,abs(p.lift-point(4,10)/100)<1e-9,
                      abs(p.tilt-point(5,10))<1e-9,abs(p.gaze-sign*x/length)<1e-9,abs(p.gazeY-y/length)<1e-9 else {
                    throw FilmRequestError.failed
                }
            }
        }
    }

    /// Read the actual expression request. Even if an interval starts
    /// part way through a blink, the local and shot clocks must agree.
    static func checkExpressionTiming(_ input:String,area:DirectorExpression.Window,
                                      board:DirectorBoard,cuts:[Range<Int>]) throws {
        guard let mark=input.range(of:"\nActor and visible shot data:\n",options:.backwards),
              let data=try JSONSerialization.jsonObject(with:Data(input[mark.upperBound...].utf8)) as? [String:Any],
              data["actor"] as? Int==area.data.actor,let notes=data["shots"] as? [[String:Any]],
              notes.count==area.data.shots.count,cuts.count==board.shots.count else { throw FilmRequestError.failed }
        let sent=input[..<mark.lowerBound].contains("eyeTiming rows give [local frame from zero, aperture %")
        var count=0,closed=0,keys=0
        for (note,raw) in zip(area.data.shots,notes) {
            guard raw["shot"] as? Int==note.shot,raw["frames"] as? Int==note.frames,
                  area.clock.indices.contains(note.shot-1) else { throw FilmRequestError.failed }
            let shown=raw["eyeTiming"] as? [[Int]]
            guard shown==(sent ? note.eyeTiming : nil) else { throw FilmRequestError.failed }
            guard let shown else { continue }
            let interval=area.clock[note.shot-1],index=(note.filmShot ?? note.shot)-1
            guard cuts.indices.contains(index),interval.count==note.frames,cuts[index].clamped(to:interval)==interval,
                  let track=board.shots[index].eyeTrack(area.data.actor) else { throw FilmRequestError.failed }
            let stamps=try track.frames(cuts[index])
            let positions=spacingChart(track,stamps).filter(interval.contains).union([interval.lowerBound,interval.upperBound-1]).sorted()
            guard shown.map(\.first)==positions.map({ Optional($0-interval.lowerBound) }) else { throw FilmRequestError.failed }
            for (frame,row) in zip(positions,shown) {
                let sample=track.sample(frame,times:stamps,mirrored:false)
                guard row.count==6,let open=sample.aperture,Int((open*100).rounded())==row[1] else {
                    throw FilmRequestError.failed
                }
                count+=1
                if row[1]==0 { closed+=1 }
                if let j=stamps.firstIndex(of:frame) {
                    let k=track.keys[j]
                    guard Array(row.dropFirst())==[k[1],k[4],k[5],k[2],k[3]] else { throw FilmRequestError.failed }
                    keys+=1
                }
            }
        }
        print("Online expression clock · \(count) received eye positions · \(keys) original keys · \(closed) closures")
    }

    func confirmExpression(_ issue:DirectorExpression,receipts:[Data]) throws {
        guard let first=receipts.first,receipts.last==expressionBytes.last,
              (1...3).contains(receipts.count),!signedExpressions.contains(where:{ $0.actor==issue.actor }) else {
            throw FilmRequestError.failed
        }
        var cursor=0
        for actual in expressionBytes where cursor<receipts.count {
            if actual==receipts[cursor] { cursor+=1 }
        }
        guard cursor==receipts.count else { throw FilmRequestError.failed }
        let original:DirectorExpression
        var consumed=1
        if let full=try? JSONDecoder().decode(DirectorExpression.self,from:first) { original=full }
        else {
            struct Locked:Decodable {
                let actor:Int
                let poses:[[[Int]]]
                let rounded:Int?
            }
            guard receipts.count>=2,let locked=try? JSONDecoder().decode(Locked.self,from:first),
                  let replacement=try? JSONDecoder().decode([String:[[Int]]].self,from:receipts[1]),
                  replacement.count==1,let keys=replacement["keys"],!keys.isEmpty else { throw FilmRequestError.failed }
            original=DirectorExpression(actor:locked.actor,poses:locked.poses,keys:keys,rounded:locked.rounded)
            consumed=2
            print("Online lip timing source · \(locked.poses.count) original poses · \(keys.count) separately issued keys")
        }
        var keys=original.keys,poses=original.poses
        var timed=0,replaced=Set<Int>()
        for bytes in receipts.dropFirst(consumed) {
            if let patch=try? JSONDecoder().decode([String:[String:[[Int]]]].self,from:bytes),
               patch.count==1,let changes=patch["poses"],!changes.isEmpty {
                for (name,pose) in changes {
                    guard let id=Int(name),name==String(id),id>0,id<=poses.count,pose != poses[id-1] else {
                        throw FilmRequestError.failed
                    }
                    poses[id-1]=pose
                    replaced.insert(id)
                }
            } else if let raw=try JSONSerialization.jsonObject(with:bytes) as? [String:Any],
                      let cuts=raw["timing"] as? [String:[String:Any]] {
                var byShot=[Int:[[Int]]](),total=0
                guard raw.count==1,!cuts.isEmpty else { throw FilmRequestError.failed }
                for key in keys {
                    guard let shot=key.first else { throw FilmRequestError.failed }
                    byShot[shot,default:[]].append(key)
                }
                for (id,control) in cuts {
                    guard let shot=Int(id),String(shot)==id,let old=byShot[shot],
                          let a=control["start"] as? Int,let b=control["end"] as? Int else { throw FilmRequestError.failed }
                    var first=[shot,0,a]
                    if let ease=control["ease"] as? Int { first.append(ease) }
                    let middle=(control["middle"] as? [[Int]]) ?? []
                    byShot[shot]=[first]+middle.map { [shot]+$0 }+[[shot,100,b]]
                    total+=old.count
                }
                let updated=byShot.keys.sorted().flatMap { byShot[$0] ?? [] }
                guard updated != keys else { throw FilmRequestError.failed }
                print("Online lip cut revision · \(cuts.count) shots · \(keys.count-total) other keys locked")
                keys=updated
                timed+=1
            } else {
                let raw=try JSONDecoder().decode([String:[[Int]]].self,from:bytes)
                guard raw.count==1,let changed=raw["keys"],changed != keys else { throw FilmRequestError.failed }
                keys=changed
                timed+=1
            }
        }
        guard issue.actor==original.actor,issue.poses==poses,issue.keys==keys,
              issue.rounded==original.rounded else { throw FilmRequestError.failed }
        if timed>0 {
            print("Online lip retiming · \(timed) revisions · \(poses.count) poses unchanged by timing")
        }
        if !replaced.isEmpty {
            print("Online lip redraw · \(replaced.sorted()) · \(poses.count-replaced.count) original poses locked")
        }
        signedExpressions.append(issue)
        expressionBytes=[]
        print("Online expression receipt · actor \(issue.actor) · \(issue.poses.count) poses · \(issue.keys.count) keys")
    }

    private var signedClasp=[Int:DirectorClasp]()
    private var claspBytes:Data?
    func confirmClasp(_ issue:DirectorClasp,study:DirectorClasp.Study) throws {
        guard let raw=claspBytes,try JSONDecoder().decode(DirectorClasp.self,from:raw)==issue,
              issue.shot==study.shot,signedClasp[study.shot]==nil,
              !study.held.isEmpty,issue.cels.count<=study.limit else { throw FilmRequestError.failed }
        for cel in issue.cels {
            try Self.checkFills(cel.paths,medium:.character,magnification:1/study.scale)
        }
        signedClasp[study.shot]=issue
        claspBytes=nil
        print("Online clasp receipt · shot \(study.shot) · \(study.held.count) held frames · actor \(study.front) in front · \(issue.cels.map { $0.paths.count }) contours · exact response")
    }

    private func verifyClasp(_ board:DirectorBoard) throws {
        guard board.shots.compactMap(\.inkClasp).count==signedClasp.count,
              board.shots.enumerated().allSatisfy({ i,row in row.inkClasp==signedClasp[i+1] }) else {
            throw FilmRequestError.failed
        }
    }

    private var gripInkBytes:Data?
    func confirmGripInk(_ issue:DirectorGripInk,object:String,exposures:Int) throws {
        guard let raw=gripInkBytes,try JSONDecoder().decode(DirectorGripInk.self,from:raw)==issue,
              exposures>0,let original=signedHandling[object],original.wrap==nil else { throw FilmRequestError.failed }
        try Self.checkFills(issue.paths,medium:.character,magnification:8)
        if let back=issue.under,!back.isEmpty {
            guard issue.split,!issue.paths.isEmpty,back.count+issue.paths.count<=28 else { throw FilmRequestError.failed }
            try Self.checkFills(back,medium:.character,magnification:8)
        }
        if let decisions=issue.reveal,!decisions.isEmpty {
            guard decisions.count<=exposures,Set(decisions.compactMap(\.first)).count==decisions.count,
                  decisions.allSatisfy({ row in
                      (2...7).contains(row.count) && (1...24).contains(row[0]) &&
                      row.dropFirst().allSatisfy({ (0..<48).contains($0) }) &&
                      Set(row.dropFirst()).count==row.count-1
                  }) else { throw FilmRequestError.failed }
            print("Online subject receipt · \(decisions.count) close views · \(decisions.map { $0.count-1 }) selected strokes")
        }
        signedHandling[object]?.wrap=issue
        gripInkBytes=nil
        print("Online hand ink · \(exposures) sampled exposures · \(issue.paths.count) paths · split \(issue.split) · exact response")
    }

    private var handlingBytes=[Data]()
    private var approvedHandling:DirectorHandling?

    func confirmTurns(_ issue:DirectorHandling,receipts:[Data]) throws {
        guard let first=receipts.first,receipts.last==handlingBytes.last,
              (1...3).contains(receipts.count),approvedHandling==nil else { throw FilmRequestError.failed }
        var cursor=0
        for data in handlingBytes where cursor<receipts.count && data==receipts[cursor] { cursor+=1 }
        guard cursor==receipts.count else { throw FilmRequestError.failed }
        var submitted=try JSONDecoder().decode(DirectorHandling.self,from:first)
        for bytes in receipts.dropFirst() {
            let raw=try JSONDecoder().decode([String:[[Int]]].self,from:bytes)
            guard submitted.turns != nil,raw.count==1,let turns=raw["turns"],turns != submitted.turns else {
                throw FilmRequestError.failed
            }
            submitted.turns=turns
        }
        guard submitted==issue else { throw FilmRequestError.failed }
        approvedHandling=submitted
        if receipts.count>1 {
            print("Online rotation receipt · \(receipts.count-1) revisions · size, angle, occlusion and palm locked")
        }
    }

    private var signedHandling=[String:DirectorHandling]()

    func confirmHandling(_ issue:DirectorHandling,window:DirectorHandling.Window,
                         base:DirectorPropDrawing,final:DirectorPropDrawing) throws {
        guard approvedHandling==issue,!handlingBytes.isEmpty,
              issue.sizes.count==2,issue.sizes[1]>0,issue.contact.count==2,
              let initial=base.grasp,initial==window.priorGrip,let output=final.grasp,
              base.paths==final.paths,base.washes==final.washes,
              base.grips==nil,final.grips==nil,base.lid==nil,final.lid==nil,
              base.casework==nil,final.casework==nil,
              accepted[.prop]?.contains(where:{
                  $0.rows==[base.paths] && $0.grasp==initial && $0.washes==[base.washes]
              })==true else { throw FilmRequestError.failed }
        let height=window.reference.height
        let span=Int((Double(height*issue.sizes[0])/Double(issue.sizes[1])).rounded())
        guard output==issue.contact+[span,issue.angle],signedHandling[window.object]==nil else {
            throw FilmRequestError.failed
        }
        signedHandling[window.object]=issue
        accepted[.prop,default:[]].append(try DirectorInk.prop.proof(final))
        handlingBytes=[]
        approvedHandling=nil
        print("Online relative size · \(issue.sizes) · figure \(height) · hand \(window.reference.wristToPalm) · \(initial[2]) to \(span) · \(issue.turns?.count ?? 0) turns · arm over \(issue.armOver) · ink locked")
    }

    private var cameraHistory=[Data]()
    private var signedCamera:DirectorCameraPlan?

    func confirmCameras(_ plan:DirectorCameraPlan,receipts:[Data]) throws {
        guard receipts.last==cameraHistory.last,let first=receipts.first else { throw FilmRequestError.failed }
        var seen=cameraHistory[...]
        var assembled=try JSONDecoder().decode(DirectorCameraPlan.self,from:first).camera
        for (n,reply) in receipts.enumerated() {
            guard let i=seen.firstIndex(of:reply) else { throw FilmRequestError.failed }
            seen=seen.suffix(from:i+1)
            if n==0 { continue }
            let patches=try JSONDecoder().decode(DirectorCameraPlan.self,from:reply).camera
            var changed=Set<Int>()
            for row in patches {
                guard changed.insert(row.shot).inserted,
                      let slot=assembled.firstIndex(where:{ $0.shot==row.shot }) else { throw FilmRequestError.failed }
                assembled[slot]=row
            }
            print("Online camera correction · \(changed.count) submitted · \(assembled.count-changed.count) shots unchanged")
        }
        guard assembled==plan.camera else { throw FilmRequestError.failed }
        if let earlier=signedCamera {
            var full=earlier.camera
            var last=0
            for row in assembled {
                guard row.shot>last,let i=full.firstIndex(where:{ $0.shot==row.shot }) else { throw FilmRequestError.failed }
                if let prior=full[i].window {
                    guard let next=row.window,row.keys==nil,next.count==5,(0...100).contains(next[4]),
                          next.prefix(4)==prior.prefix(4) else { throw FilmRequestError.failed }
                    print("Online follow receipt · shot \(row.shot) · \(next[4])% · original window retained")
                } else {
                    guard row.keys != nil,full[i].keys != nil,row.window==nil else { throw FilmRequestError.failed }
                }
                last=row.shot
                full[i]=row
            }
            signedCamera=DirectorCameraPlan(camera:full)
            print("Online measured camera receipt · \(assembled.count) decisions · \(full.count-assembled.count) original shots locked")
        } else { signedCamera=plan }
        cameraHistory=[]
        let count=plan.camera.reduce(0) { $0+($1.keys?.count ?? 0) }
        let windows=plan.camera.filter { $0.window != nil }.count
        print("Online camera receipt · \(count) keys · \(windows) measured detail windows · exact response")
    }

    private func checkFrames(_ p:Project,_ board:DirectorBoard,_ cuts:[Range<Int>]) throws {
        try verifyClasp(board)
        guard signedCamera==board.inkCamera,signedHandling==(board.inkHandling ?? [:]),
              signedExpressions==(board.inkActing ?? []) else {
            throw FilmRequestError.failed
        }
        guard let plan=signedCamera else { return }
        try plan.validate(board)
        var samples=0,protected=0
        var error=0.0
        for take in plan.camera {
            let i=take.shot-1,cut=cuts[i]
            guard let keys=take.keys else {
                guard board.inkWindow(i)==take.window else { throw FilmRequestError.failed }
                continue
            }
            let timing=board.shots[i].cameraTiming
            let span=timing?.window(cut) ?? (cut.lowerBound...(cut.upperBound-1))
            let adjusted=p.layers.contains { layer in layer.tags.contains(where:{
                $0.hasPrefix("director:ensemble-camera:\(take.shot):") ||
                $0.hasPrefix("director:contact-camera:\(take.shot):repaired:")
            }) }
            guard !board.exactCamera || !adjusted else { throw FilmRequestError.failed }
            var offset:Vec2?,scale:Double?
            for frame in cut {
                let raw=Double(frame-span.lowerBound)/Double(span.upperBound-span.lowerBound)
                let u=(timing?.curve ?? .linear).apply(raw)*100
                let j=keys.lastIndex(where:{ Double($0[0])<=u }) ?? 0
                let a=keys[j],b=keys[min(j+1,keys.count-1)]
                let x=a[0]==b[0] ? 0 : (u-Double(a[0]))/Double(b[0]-a[0])
                let controls:[Easing]=[.linear,.easeIn,.easeOut,.easeInOut]
                let t=controls[a.count==5 ? a[4] : 0].apply(x)
                func v(_ k:Int)->Double { (Double(a[k])*(1-t)+Double(b[k])*t)*0.01 }
                let zoom=v(1),inset=0.5/zoom
                let cx=min(1-inset,max(inset,v(2)))*p.canvasWidth
                let cy=min(1-inset,max(inset,v(3)))*p.canvasHeight
                let time=p.frameClock.seconds(frame)
                let actual=Vec2(p.camera.x.value(at:time),p.camera.y.value(at:time))
                let amount=p.camera.zoom.value(at:time)
                guard amount>0,actual.x.isFinite,actual.y.isFinite,amount.isFinite else { throw FilmRequestError.failed }
                if adjusted,offset==nil {
                    // The verified whole-shot containment solver is
                    // allowed one common shift and one uniform reduction.
                    offset=actual-Vec2(cx,cy)
                    scale=amount/zoom
                    guard amount<=zoom+0.000001 else { throw FilmRequestError.failed }
                    protected+=1
                }
                let delta=actual.distance(to:Vec2(cx,cy)+(offset ?? .zero))
                error=max(error,delta,abs(amount-zoom*(scale ?? 1)))
                samples+=1
            }
        }
        print("Online camera projection · \(samples) frame samples · \(protected) measured containment corrections · peak error \(error)")
        guard error<0.00001 else { throw FilmRequestError.failed }
    }

    private var contactPassBytes:Data?
    private var postureBytes:Data?
    func confirmMarks(_ decision:DirectorMeeting.Marks,before:DirectorBoard,after:DirectorBoard,
                      limits:DirectorMeeting.Marks.Limits) throws {
        guard let bytes=contactPassBytes,let issuedBoard,
              try JSONDecoder().decode(DirectorMeeting.Marks.self,from:bytes)==decision,
              decision.shot>0,decision.shot<=decision.through,decision.through<=before.shots.count,
              decision.end.count==2,decision.end.allSatisfy({ (12...88).contains($0) }),
              (12...18).contains(decision.end[1]-decision.end[0]),
              (decision.shot-1)...(decision.through-1)==before.markSpan(at:limits.contact),
              limits.arms.count==2 else { throw FilmRequestError.failed }
        if let prior=balanceTake { try Self.compareLayout(prior,before,additions:[]) }
        else { try Self.compareLayout(issuedBoard,before,additions:approvedActions) }
        let first=limits.arms[0],second=limits.arms[1]
        let previous=before.shots[limits.contact].end
        let reach=(first.lengths+second.lengths).reduce(0,+)
        let x=second.shoulder[0]-first.shoulder[0],y=second.shoulder[1]-first.shoulder[1]
        let moved=Double(decision.end[1]-previous[1]-decision.end[0]+previous[0])*19.2
        guard hypot(x,y)>=reach-2e-5,hypot(x+moved,y)<reach-2e-5 else { throw FilmRequestError.failed }
        var expected=before
        for i in (decision.shot-1)..<decision.through { expected.shots[i].end=decision.end }
        guard expected==after else { throw FilmRequestError.failed }
        print("Online contact marks · \(decision.shot)…\(decision.through) · \(previous) to \(decision.end) · \(hypot(x,y)) to \(hypot(x+moved,y)) of \(reach) · all other directions intact")
        balanceTake=after
        contactPassBytes=nil
    }

    func confirmMeeting(_ plan:DirectorMeeting,before:DirectorBoard,after:DirectorBoard,review:Bool=false) throws {
        guard let bytes=contactPassBytes,let issuedBoard,
              try JSONDecoder().decode(DirectorMeeting.self,from:bytes)==plan,
              !before.issuedElbows || (plan.elbowSides?.count==2 && plan.elbowSides?.allSatisfy({ [-1,1].contains($0) })==true),
              plan.shot>0,before.shots.indices.contains(plan.shot-1),
              (before.shots[plan.shot-1].inkMeeting != nil)==review,before.shots[plan.shot-1].palmPath != nil else {
            throw FilmRequestError.failed
        }
        if let last=balanceTake { try Self.compareLayout(last,before,additions:[]) }
        else { try Self.compareLayout(issuedBoard,before,additions:approvedActions) }
        var expected=before
        expected.shots[plan.shot-1].inkMeeting=plan
        guard expected==after else { throw FilmRequestError.failed }
        if review {
            print("Online posed meeting receipt · shot \(plan.shot) · revised \(before != after) · other directions locked")
        }
        print("Online meeting receipt · shot \(plan.shot) · reoriented \(plan.palmAngles != nil) · redrawn offsets \(plan.offsets != nil) · timing locked")
        balanceTake=expected
        contactPassBytes=nil
    }

    func confirmEmbrace(_ plan:DirectorEmbrace,before:DirectorBoard,after:DirectorBoard) throws {
        var arms=plan
        arms.bodies=nil
        if before.articulatedContact {
            guard let data=postureBytes,let posture=plan.bodies,posture.shot==plan.shot,
                  try JSONDecoder().decode(DirectorEmbrace.Posture.self,from:data)==posture,
                  let raw=try JSONSerialization.jsonObject(with:data) as? [String:Any],
                  Set(raw.keys)==["shot","intent","keys"] else { throw FilmRequestError.failed }
            print("Online body receipt · shot \(plan.shot) · \(posture.intent.rawValue) · \(posture.keys.count) torso and head keys")
            postureBytes=nil
        } else if plan.bodies != nil { throw FilmRequestError.failed }
        guard let bytes=contactPassBytes,let issuedBoard,
              try JSONDecoder().decode(DirectorEmbrace.self,from:bytes)==arms,
              plan.shot>0,before.shots.indices.contains(plan.shot-1),
              before.shots[plan.shot-1].inkEmbrace==nil,before.shots[plan.shot-1].linkKeys != nil else {
            throw FilmRequestError.failed
        }
        if let last=balanceTake { try Self.compareLayout(last,before,additions:[]) }
        else { try Self.compareLayout(issuedBoard,before,additions:approvedActions) }
        var expected=before
        expected.shots[plan.shot-1].inkEmbrace=plan
        guard expected==after else { throw FilmRequestError.failed }
        print("Online embrace receipt · shot \(plan.shot) · \(plan.hands.count) authored hands · \(plan.hands.filter { $0.count>=6 }.count) arcs")
        balanceTake=expected
        contactPassBytes=nil
    }

    func confirmContact(_ proposal:DirectorContactPass,before:DirectorBoard,after:DirectorBoard,review:Bool=false) throws {
        guard let bytes=contactPassBytes,let issuedBoard,
              try JSONDecoder().decode(DirectorContactPass.self,from:bytes)==proposal else { throw FilmRequestError.failed }
        if let last=balanceTake { try Self.compareLayout(last,before,additions:[]) }
        else { try Self.compareLayout(issuedBoard,before,additions:approvedActions) }
        let i=proposal.shot-1
        var expected=before
        guard expected.shots.indices.contains(i),expected.cast.indices.contains(proposal.actor) else {
            throw FilmRequestError.failed
        }
        if review {
            guard expected.issuedWalking==true,let existing=expected.shots[i].footworkFor(proposal.actor)?.walk,
                  !existing.isEmpty,proposal.floorInk==nil else { throw FilmRequestError.failed }
            if proposal.keep==true {
                guard proposal.footwork==nil,before==after else { throw FilmRequestError.failed }
                contactPassBytes=nil
                print("Online stride retained · shot \(proposal.shot) · \(existing.count) steps · exact issued decision")
                return
            }
            guard proposal.footwork?.walk?.isEmpty==false else { throw FilmRequestError.failed }
        }
        guard proposal.keep==nil else { throw FilmRequestError.failed }
        if let floor=proposal.floorInk {
            guard proposal.actor==0,expected.shots[i].authoredSupport,proposal.footwork==nil,
                  floor.forward==expected.shots[i].floorInk?.forward,floor.hands?.count==2 else { throw FilmRequestError.failed }
            expected.shots[i].floorInk=floor
        } else {
            guard let item=proposal.footwork,item.actor==proposal.actor else { throw FilmRequestError.failed }
            if let slot=expected.shots[i].footwork?.firstIndex(where:{ $0.actor==item.actor }) {
                expected.shots[i].footwork?[slot]=item
            } else {
                guard expected.issuedWalking==true,expected.walkRegistration(expected.shots[i].moves[item.actor]),
                      item.walk?.isEmpty==false else { throw FilmRequestError.failed }
                expected.shots[i].footwork=(before.shots[i].footwork ?? [])+[item]
            }
        }
        guard before != expected,expected==after else { throw FilmRequestError.failed }
        print("Online revised contact · shot \(i+1) · actor \(proposal.actor) · existing drawings and other fields retained")
        balanceTake=expected
        contactPassBytes=nil
    }

    private var balanceTake:DirectorBoard?
    private var balanceChanges=[DirectorBalanceRevision]()
    private var balanceBytes:Data?

    func confirmBalance(_ change:DirectorBalanceRevision,before:DirectorBoard,after:DirectorBoard) throws {
        guard let data=balanceBytes,let issuedBoard,
              try JSONDecoder().decode(DirectorBalanceRevision.self,from:data)==change else { throw FilmRequestError.failed }
        if let prior=balanceTake { try Self.compareLayout(prior,before,additions:[]) }
        else { try Self.compareLayout(issuedBoard,before,additions:approvedActions) }
        var witness=before
        let i=change.shot-1
        guard witness.shots.indices.contains(i),
              let slot=before.shots[i].originalPerformance?.firstIndex(where:{ $0.actor==change.actor }),
              let was=before.shots[i].originalPerformance?[slot],was.body != nil,
              was.body != change.body || was.steps != change.steps,
              was.steps?.map(\.foot)==change.steps?.map(\.foot) else { throw FilmRequestError.failed }
        witness.shots[i].originalPerformance?[slot].body=change.body
        witness.shots[i].originalPerformance?[slot].steps=change.steps
        guard witness==after else { throw FilmRequestError.failed }
        print("Online balance · shot \(change.shot) · actor \(change.actor) · \(change.body.count) keys · \(change.steps?.count ?? 0) steps · all other controls intact")
        balanceTake=after
        balanceChanges.append(change)
        balanceBytes=nil
    }

    private var previousRehearsal:Data?
    private var rehearsalBytes:Data?
    func confirmRehearsalPatch(_ draft:DirectorRehearsal.Repair,reply:Data,final:Data) throws {
        guard previousRehearsal==draft.original,rehearsalBytes==reply else { throw FilmRequestError.failed }
        let old=try JSONDecoder().decode(DirectorRehearsal.self,from:draft.original)
        let delta=try JSONDecoder().decode(DirectorRehearsal.self,from:reply)
        let now=try JSONDecoder().decode(DirectorRehearsal.self,from:final)
        guard delta.edits.count==draft.slots.count,old.edits.count==now.edits.count else { throw FilmRequestError.failed }
        for i in now.edits.indices {
            let target=old.edits[i]
            if draft.slots.contains(i) {
                let rows=delta.edits.filter { $0.actor==target.actor && $0.shot==target.shot }
                guard rows.count==1,now.edits[i]==rows[0] else { throw FilmRequestError.failed }
            } else if now.edits[i] != target { throw FilmRequestError.failed }
        }
        rehearsalBytes=final
        print("Online rehearsal patch · \(delta.edits.count) reissued · \(now.edits.count-delta.edits.count) unchanged")
    }
    private var rehearsalSource:DirectorBoard?
    private var rehearsalTake:DirectorBoard?

    func confirmRehearsal(_ note:DirectorRehearsal,sheet:DirectorRehearsal.Sheet,before:DirectorBoard,after:DirectorBoard) throws {
        guard let data=rehearsalBytes,try JSONDecoder().decode(DirectorRehearsal.self,from:data)==note else {
            throw FilmRequestError.failed
        }
        var witness=before,edited=0
        for item in note.edits {
            let i=item.shot-1
            guard witness.shots.indices.contains(i),var performance=witness.shots[i].originalPerformance,
                  let a=performance.firstIndex(where:{ $0.actor==item.actor }) else { throw FilmRequestError.failed }
            for curve in item.curves {
                guard curve.joint != .head,let j=performance[a].curves.firstIndex(where:{ $0.joint==curve.joint }),
                      curve != performance[a].curves[j] else { throw FilmRequestError.failed }
                performance[a].curves[j]=curve
                edited+=1
            }
            if let rest=item.rest {
                let old=performance[a].curves.filter { $0.joint.part==rest }
                guard ["近臂","远臂"].contains(rest),!old.isEmpty,!old.contains(where:\.directsFingers),
                      let pins=item.pins,!pins.isEmpty,pins.allSatisfy({ $0.hand != rest }),
                      !item.curves.contains(where:{ $0.joint.part==rest }) else { throw FilmRequestError.failed }
                performance[a].curves.removeAll { $0.joint.part==rest }
                print("Online arm release · shot \(item.shot) · \(rest) · \(old.count) tracks removed by model")
            }
            // Resolve the raw row addresses independently. No call to
            // the production pin expander or original-pose generator.
            for pin in item.pins ?? [] {
                guard let beat=sheet.beats.first(where:{ $0.shot==item.shot && $0.actor==item.actor }),
                      let staged=after.shots[i].originalPerformance?.first(where:{ $0.actor==item.actor }) else {
                    throw FilmRequestError.failed
                }
                let played=staged.curves.filter { $0.joint.part==pin.hand }
                var keys=[[Int]]()
                for row in pin.keys {
                    if row.count==2,let point=beat.surface.first(where:{ $0.id==row[1] && $0.hand==pin.hand }) {
                        keys.append([row[0]]+point.angles)
                    } else if row.count==4 { keys.append(row) }
                    else { throw FilmRequestError.failed }
                }
                guard !keys.isEmpty,!played.isEmpty else { throw FilmRequestError.failed }
                for segment in 0..<3 {
                    let degrees=keys.map { $0[segment+1] }
                    let test=played.first(where:{ $0.joint.segment==segment })
                    if degrees.allSatisfy({ $0==0 }) {
                        guard test==nil else { throw FilmRequestError.failed }
                    } else {
                        let linked=degrees.first != 0 || degrees.last != 0
                        guard let test,test.link==linked,test.phrasing==(pin.phrasing ?? .precise),
                              test.keys.map(\.degrees)==degrees,test.keys.map(\.at)==keys.map({ $0[0] }),
                              test.keys.allSatisfy({ $0.fingers==nil && $0.ease==nil }) else { throw FilmRequestError.failed }
                        edited+=1
                    }
                }
                performance[a].curves.removeAll { $0.joint.part==pin.hand }
                performance[a].curves+=played
                let strikes=pin.keys.filter { $0.count==2 }.map { $0[1] }
                let positions=strikes.map { beat.surface[$0].uv }
                print("Online surface receipt · shot \(item.shot) · \(pin.hand) · \(positions) · \(keys.count) poses match raw commands")
            }
            witness.shots[i].originalPerformance=performance
        }
        guard edited>0,witness==after else { throw FilmRequestError.failed }
        rehearsalSource=before
        rehearsalTake=after
        rehearsalBytes=nil
        print("Online rehearsal registered · \(edited) model curves · all other instructions unchanged")
    }

    private var approvedActions:[DirectorGestures.Action]=[]
    static func jointSummary(_ board:DirectorBoard) -> String {
        let all=board.shots.flatMap(\.stagedMotion).flatMap(\.curves)
        return "\(all.count) curves · \(all.reduce(0){ $0+$1.keys.count }) keys"
    }

    func confirmKeyDraft(_ draft:DirectorGestures.KeyDraft,reply:Data,final:Data) throws {
        guard gestureHistory.last==reply,gestureHistory.dropLast().contains(draft.source),
              let changes=try JSONSerialization.jsonObject(with:reply) as? [String:Any],
              let keyed=changes["keys"] as? [String:Any],changes.count==1,
              let source=try JSONSerialization.jsonObject(with:draft.source) as? [String:Any],
              var actions=source["actions"] as? [[String:Any]],
              let result=try JSONSerialization.jsonObject(with:final) as? [String:Any] else { throw FilmRequestError.failed }
        var replaced=Set<String>(),retained=0
        for i in actions.indices {
            guard var curves=actions[i]["curves"] as? [[String:Any]] else { throw FilmRequestError.failed }
            for j in curves.indices {
                guard var rows=curves[j]["keys"] as? [Any] else { throw FilmRequestError.failed }
                for k in rows.indices {
                    let id="a\(i).c\(j).k\(k)"
                    if let pose=keyed[id] {
                        guard replaced.insert(id).inserted else { throw FilmRequestError.failed }
                        rows[k]=pose
                    } else { retained+=1 }
                }
                curves[j]["keys"]=rows
            }
            actions[i]["curves"]=curves
        }
        var expected=source
        expected["actions"]=actions
        guard replaced==Set(keyed.keys),replaced==Set(draft.faults.map(\.id)),
              try JSONSerialization.data(withJSONObject:expected,options:.sortedKeys) ==
                  JSONSerialization.data(withJSONObject:result,options:.sortedKeys) else { throw FilmRequestError.failed }
        keyProvenance[final]=reply
        print("Online joint rows · \(replaced.count) corrected · \(retained) preserved · exact curve addresses")
    }

    func confirmAction(_ doc:Data,issue:DirectorGestures,receipts:[Data]) throws {
        guard (keyProvenance[doc] ?? doc)==gestureHistory.last,receipts.last==doc,let initial=receipts.first else { throw FilmRequestError.failed }
        var witness=try JSONDecoder().decode(DirectorGestures.self,from:initial).actions
        var wires=gestureHistory[...]
        for (n,reply) in receipts.enumerated() {
            guard let i=wires.firstIndex(of:keyProvenance[reply] ?? reply) else { throw FilmRequestError.failed }
            wires=wires.suffix(from:i+1)
            guard n>0 else { continue }
            if let edges=try? JSONDecoder().decode([String:[String:[Int]]].self,from:reply)["edges"] {
                var pending=Set(edges.keys),interior=0
                for a in witness.indices {
                    let old=witness[a]
                    for (j,curve) in old.curves.enumerated() {
                        let key="\(old.shot).\(old.actor)."+curve.joint.rawValue
                        guard let values=edges[key] else { continue }
                        guard pending.remove(key) != nil,values.count==3,(0...1).contains(values[2]),
                              let start=curve.keys.first,let end=curve.keys.last,start.at==0,end.at==100 else {
                            throw FilmRequestError.failed
                        }
                        let inside=Array(curve.keys.dropFirst().dropLast())
                        var keys=[DirectorBoard.OriginalPerformance.Key(at:0,degrees:values[0],fingers:start.fingers,ease:start.ease)]
                        keys+=inside
                        keys.append(.init(at:100,degrees:values[1],fingers:end.fingers,ease:end.ease))
                        witness[a].curves[j] = .init(joint:curve.joint,keys:keys,phrasing:curve.phrasing,link:values[2]==1)
                        interior+=inside.count
                    }
                }
                guard !edges.isEmpty,pending.isEmpty else { throw FilmRequestError.failed }
                print("Online cut edge receipt · \(edges.count) tracks · \(interior) interior poses and all spacing locked")
                continue
            }
            if let joins=try? JSONDecoder().decode([String:[DirectorGestures.Join]].self,from:reply)["joins"] {
                let total=witness.reduce(0) { $0+$1.curves.count }
                guard !joins.isEmpty,Set(joins.map(\.id)).count==joins.count else { throw FilmRequestError.failed }
                for edit in joins {
                    guard let actor=witness.firstIndex(where:{ $0.actor==edit.actor && $0.shot==edit.shot }),
                          let curve=witness[actor].curves.firstIndex(where:{ $0.joint==edit.curve.joint }) else {
                        throw FilmRequestError.failed
                    }
                    witness[actor].curves[curve]=edit.curve
                }
                print("Online cut pose revision · \(joins.count) curves submitted · \(total-joins.count) curves locked")
                continue
            }
            let patches=try JSONDecoder().decode(DirectorGestures.self,from:reply).actions
            var seen=Set<Int>()
            for patch in patches {
                guard let index=witness.firstIndex(where:{ $0.actor==patch.actor && $0.shot==patch.shot }),
                      seen.insert(index).inserted else { throw FilmRequestError.failed }
                witness[index]=patch
            }
            print("Online gesture repair · \(seen.count) submitted · \(witness.count-seen.count) actions unchanged")
        }
        guard witness==issue.actions else { throw FilmRequestError.failed }
        gestureHistory=[]
        keyProvenance=[:]
        approvedActions=issue.actions
        let all=issue.actions.flatMap(\.curves)
        print("Online gesture commission · \(issue.actions.count) actions · \(all.count) curves · \(all.reduce(0){ $0+$1.keys.count }) keys · exact response")
    }

    /// Check the registered pigment separately from the resolved visible
    /// contour. A perfect clip of a flattened pupil still fails the shape
    /// invariant on the independent speaking profile.
    private static func checkLids(_ layer:Layer,project p:Project,cuts:[Range<Int>]) throws {
        guard let source=layer.art,source.hasLiquidShapes else { throw FilmRequestError.failed }
        if !layer.hasPointKeys {
            guard layer.pointAnimation==nil,let resting=try? source.resolvingLiquidShapes(),
                  resting.shapes.count==source.shapes.count else { throw FilmRequestError.failed }
            print("Online aperture · static · no generated blink keys")
        }
        var pairs=[(white:Int,pigment:Int)]()
        for i in source.shapes.indices where source.shapes[i].liquidMode == .clip {
            var slot=i
            while slot>0 && source.shapes[slot].liquidMode == .clip { slot-=1 }
            guard source.shapes[slot].liquidMode == .normal else { throw FilmRequestError.failed }
            pairs.append((slot,i))
        }
        guard !pairs.isEmpty else { throw FilmRequestError.failed }
        var sampled=0,hidden=0,maxDrift=0.0
        var eligible=0,retained=0,uncut=0,trimmed=0
        func curved(_ path:[PathCommand]) -> Bool {
            path.contains { element in
                switch element { case .quad,.cubic: return true; default: return false }
            }
        }
        let speaking=layer.tags.contains("film-eyes")
        for cut in cuts {
            for frame in cut {
                try Task.checkCancellation()
                let t=p.frameClock.seconds(frame)
                guard let placed=layer.vectorArt(at:t) else { throw FilmRequestError.failed }
                let rendered=try placed.resolvingLiquidShapes(at:t)
                guard rendered.shapes.count==source.shapes.count else { throw FilmRequestError.failed }
                for (socket,slot) in pairs {
                    let before=LiveCloth.polygon(placed.shapes[slot])
                    let after=LiveCloth.polygon(rendered.shapes[slot])
                    let white=VectorArt(shapes:[placed.shapes[socket]])
                    let within=DirectorDrawing.Retouch.paintCoverage(white,tolerance:0.62)
                    guard after.allSatisfy(within) else { throw FilmRequestError.failed }
                    let height=Rect.bounding(points:before).height
                    let scale=layer.anim.scaleY.value(at:t)
                    if speaking {
                        let base=Rect.bounding(points:LiveCloth.polygon(source.shapes[slot])).height
                        maxDrift=max(maxDrift,abs(height*scale-base))
                    }
                    let cropped=after.isEmpty || Rect.bounding(points:after).height < 0.97*height
                    if cropped { hidden+=1 }
                    if !after.isEmpty,curved(placed.shapes[slot].commands) {
                        eligible+=1
                        if curved(rendered.shapes[slot].commands) {
                            retained+=1
                            if cropped { trimmed+=1 }
                        }
                        if placed.shapes[slot].commands==rendered.shapes[slot].commands { uncut+=1 }
                    }
                    sampled+=1
                }
            }
        }
        print("Online eyelids · \(sampled) pigment samples · \(hidden) vertically cropped · \(maxDrift) px profile height drift")
        print("Online curve clipping · \(retained)/\(eligible) visible curved pigments · \(uncut) uncut · \(trimmed) curved after vertical crop")
        guard sampled>0,maxDrift<0.001 else { throw FilmRequestError.failed }
    }

    /// Read back the edited eye layer, not the director's prose or
    /// the registration tag alone. A fully open request may be capped by
    /// available room, but a narrowed aperture has no such ambiguity.
    private static func checkEyeKeys(_ board:DirectorBoard,in p:Project,cuts:[Range<Int>]) throws {
        guard board.issuedExpressions==true else { return }
        var closed=0
        var authored=0,exposures=0,holds=0
        var poses=0,measured=0,tilted=0,error=0.0
        for (i,shot) in board.shots.enumerated() {
            guard shot.faceBeat==nil,shot.listenerReaction==nil,shot.gestureTiming?.isEmpty != false,
                  shot.handBeat==nil,shot.duel==nil,shot.moves.allSatisfy(DirectorBoard.inkMoves.contains) else {
                throw FilmRequestError.failed
            }
            for channel in shot.eyeTracks ?? [] {
                let layers=p.layers.filter { $0.tags.contains("director:eye-keys:\(channel.actor)") }
                guard layers.count==1,let face=layers.first,let art=face.art else {
                    print("Online eye binding absent · actor \(channel.actor) · shot \(i+1)")
                    throw FilmRequestError.failed
                }
                let times=try channel.frames(cuts[i])
                try checkEyeSpacing(channel,frames:cuts[i],times:times)
                exposures+=cuts[i].count
                authored+=channel.keys.filter { $0.count==12 }.count
                holds+=channel.keys.filter { $0.dropFirst(6).contains(-1) }.count
                for (f,key) in zip(times,channel.keys) {
                    let t=p.frameClock.seconds(f)
                    poses+=1
                    let wanted=Double(key[1])/100
                    guard wanted<=1 else { continue }
                    if key[5] != 0 { tilted+=1 }
                    let profile=face.tags.contains("film-eyes")
                    let scale=profile ? face.anim.scaleY.value(at:t) : 1.0
                    if profile {
                        error=max(error,abs(scale-max(0.08,wanted)))
                        measured+=1
                    }
                    guard let at=face.vectorArt(at:t),at.shapes.count==art.shapes.count else {
                        throw FilmRequestError.failed
                    }
                    let exposure=wanted==0 ? try at.resolvingLiquidShapes(at:t) : nil
                    for j in art.shapes.indices.dropFirst() where art.shapes[j].liquidMode == .clip {
                        if let exposure {
                            guard exposure.shapes[j].commands.isEmpty else { throw FilmRequestError.failed }
                            closed+=1
                        }
                        guard art.shapes[j-1].liquidMode == .normal else { continue }
                        let rest=DirectorInk.paintBox([art.shapes[j-1]]).height
                        let value=DirectorInk.paintBox([at.shapes[j-1]]).height*scale
                        guard rest>0 else { throw FilmRequestError.failed }
                        let drift=abs(value/rest-wanted)
                        if drift>=0.001 {
                            print("Online eye deviation · actor \(channel.actor) · frame \(f) · slot \(j-1) · height \(rest) to \(value) · requested \(wanted)")
                        }
                        error=max(error,drift)
                        measured+=1
                    }
                }
            }
        }
        print("Online eye spacing · \(authored) authored intervals · \(holds) with holds · \(exposures) frames in both orientations")
        print("Online full closure · \(closed) iris and glint contours fully hidden on zero keys")
        print("Online issued eyes · \(poses) poses · \(measured) aperture samples · \(tilted) with brow tilt · maximum error \(error)")
        guard error<0.001 else { throw FilmRequestError.failed }
    }

    func checkAction(_ p:Project,board:DirectorBoard,cuts:[Range<Int>]) throws {
        guard board.shots.count==cuts.count else { throw FilmRequestError.failed }
        if let issuedBoard {
            if let take=balanceTake { try Self.compareLayout(take,rehearsalSource ?? board,additions:[]) }
            else { try Self.compareLayout(issuedBoard,rehearsalSource ?? board,additions:approvedActions) }
            if let take=rehearsalTake { try Self.compareLayout(take,board,additions:[]) }
            print("Online authored layout · \(board.shots.count) shots · marks, lenses, acquisitions and keys unchanged")
        }
        if board.issuedExpressions==true {
            for (i,shot) in board.shots.enumerated() {
                for action in shot.originalPerformance ?? [] {
                    guard let body=action.body else { continue }
                    let begin=p.frameClock.seconds(cuts[i].lowerBound)
                    guard let root=p.layers.first(where:{ $0.parentID==nil && $0.order==30+action.actor*50 &&
                            $0.name==board.cast[action.actor].name }) else { throw FilmRequestError.failed }
                    let frames=try DirectorBoard.OriginalPerformance.bodyFrames(body,cut:cuts[i],travel:action.travel ?? 0)
                    var peak=0.0,fit=0.0
                    for (raw,f) in zip(body,frames) {
                        let t=p.frameClock.seconds(f)
                        let x=root.anim.x.value(at:t)-root.anim.x.value(at:begin)
                        let y=root.anim.y.value(at:t)-root.anim.y.value(at:begin)
                        let dy=y-Double(raw.y)
                        peak=max(peak,abs(x-Double(raw.x)*action.travelScale),abs(root.anim.rotation.value(at:t)-Double(raw.lean)))
                        if action.allowPelvisFit==true {
                            guard dy>=(-0.001),dy<=8.001 else { throw FilmRequestError.failed }
                            fit=max(fit,dy)
                        } else { peak=max(peak,abs(dy)) }
                    }
                    print("Online weight proof · \(body.count) keys · maximum error \(peak) · support allowance \(fit)")
                    guard peak<0.001 else { throw FilmRequestError.failed }
                }
            }
        }
        try checkFrames(p,board,cuts)
        try Self.checkEyeKeys(board,in:p,cuts:cuts)
        for layer in p.layers where layer.tags.contains(DirectorInk.eyeClip) {
            try Self.checkLids(layer,project:p,cuts:cuts)
        }
        for i in board.cast.indices {
            if board.issuedViews==true,board.originalLook != nil,
               board.shots.allSatisfy({ $0.actorView?.actor != i && (!$0.forwardCatch || (board.issuedContacts==true && $0.authoredSupport)) }) {
                guard let signed=board.cast[i].yaw,signed==board.inkYaw(i) else { throw FilmRequestError.failed }
            }
            guard let yaw=board.inkYaw(i),board.originalLook != nil else { continue }
            guard let root=p.layers.first(where:{ $0.parentID==nil && $0.order==30+i*50 && $0.name==board.cast[i].name }),
                  root.tags.contains(DirectorStage.yawTag+String(yaw)),
                  cuts.allSatisfy({ cut in
                      cut.allSatisfy { root.anim.scaleX.value(at:p.frameClock.seconds($0))>0 }
                  }) else {
                print("Online orientation · unexpected reflection")
                throw FilmRequestError.failed
            }
            let moving=board.shots.filter { shot in
                let move=shot.moves[i]
                return DirectorFootwork.walks(move) || DirectorFootwork.needs(move)
            }.count
            print("Online orientation · actor \(i) · \(yaw) degrees · \(moving) travel shots · original handedness")
        }
        for (s,shot) in board.shots.enumerated() {
            if let credit=shot.speaker {
                if board.cast.indices.contains(credit) { print("Online novel credit · shot \(s+1) · actor \(credit)") }
            }
            for i in board.cast.indices where shot.moves.indices.contains(i) && shot.moves[i]=="鞠躬" {
                guard let root=p.layers.first(where:{ $0.parentID==nil && $0.order==30+i*50 && $0.name==board.cast[i].name }),
                      root.tags.contains("director:ink-support") else { continue }
                let cut=cuts[s],children=root.childIDs.compactMap { p.layer($0) }
                var peak=0.0,checks=0
                for name in ["近腿","远腿"] {
                    guard let leg=children.first(where:{ $0.name==root.name+" · "+name }) else { throw FilmRequestError.failed }
                    var original=[Vec2](),indices=[Int]()
                    for f in cut {
                        let pose=Pose(project:p,time:p.frameClock.seconds(f))
                        guard let ink=VectorPointPose(layer:leg,pose:pose)?.canvas else { throw FilmRequestError.failed }
                        let points=ink.shapes.flatMap(LiveCloth.polygon)
                        if original.isEmpty {
                            original=points
                            indices=Array(points.indices.sorted { points[$0].y>points[$1].y }.prefix(3))
                        }
                        guard !indices.isEmpty,original.count==points.count else { throw FilmRequestError.failed }
                        for j in indices {
                            peak=max(peak,original[j].distance(to:points[j]))
                            checks+=1
                        }
                    }
                }
                print("Online planted lean · \(checks) vertices · \(peak) px maximum drift")
                guard peak<1 else { throw FilmRequestError.failed }
            }
        }
        var passed=0,missing=0
        for item in approvedActions {
            guard board.shots.indices.contains(item.shot-1),board.cast.indices.contains(item.actor) else { throw FilmRequestError.failed }
            let row=(rehearsalSource ?? board).shots[item.shot-1].stagedMotion.first { $0.actor==item.actor }
            // The balance author can replace a supplemental action's
            // body and steps after seeing the actual leg lengths. Compare
            // against the last *verified wire issue* for precisely this
            // actor/cut. Never read back the staged board as its own proof.
            let replacement=balanceChanges.last(where:{ $0.shot==item.shot && $0.actor==item.actor })
            let expectedBody=replacement?.body ?? item.body
            let expectedSteps=replacement==nil ? item.steps : replacement?.steps
            guard row?.body==expectedBody,row?.steps==expectedSteps,row?.allowPelvisFit==item.allowPelvisFit,row?.bend==item.bend else {
                print("Online weight receipt mismatch · shot \(item.shot) · actor \(item.actor)")
                throw FilmRequestError.failed
            }
            if replacement != nil {
                print("Online revised support · shot \(item.shot) · actor \(item.actor) · amended weight and original curves checked")
            }
            for curve in item.curves {
                if let saved=row?.curves.first(where:{ $0.joint==curve.joint }) {
                    guard saved==curve else { throw FilmRequestError.failed }
                    passed+=1
                } else { missing+=1 }
            }
        }
        print("Online joint keys · stage · "+Self.jointSummary(board)+" · additional retained \(passed) omitted \(missing)")
        guard missing==0 else { throw FilmRequestError.failed }
        if board.novelLayout==true {
            try Self.checkUnboundJoints(board,project:p,cuts:cuts)
            try Self.checkFloorKeys(board,project:p,cuts:cuts)
            try Self.checkFootwork(board,project:p,cuts:cuts)
            try Self.checkJointPlanes(board,project:p,cuts:cuts)
        }
        for (n,shot) in board.shots.enumerated() {
            for move in shot.stagedMotion where !move.curves.isEmpty {
                let prefix="director:original-performance:\(n+1):\(move.curves.count):"
                guard let root=p.layers.first(where:{ $0.parentID==nil && $0.order==30+move.actor*50 && $0.name==board.cast[move.actor].name }),
                      let tag=root.tags.first(where:{ $0.hasPrefix(prefix) }),
                      let times=Int(tag.dropFirst(prefix.count)),times>0 else { throw FilmRequestError.failed }
                if shot.freePerformance?.contains(move)==true {
                    guard root.tags.contains("director:independent-joints:\(n+1)") else { throw FilmRequestError.failed }
                    print("Online unbound joints · shot \(n+1) · actor \(move.actor) · \(move.curves.count) curves on constrained action")
                }
                let fit="director:native-arm-avoidance:\(n+1):"
                var motion=move
                if let report=root.tags.first(where:{ $0.hasPrefix(fit) }),let percent=Int(report.dropFirst(fit.count)) {
                    guard move.allowOverlapRepair==true,[85,90].contains(percent) else { throw FilmRequestError.failed }
                    motion=try move.avoidingOverlap(percent:percent)
                }
                let children=root.childIDs.compactMap { p.layer($0) }
                var span=0,matched=0
                var error=0.0
                for curve in motion.curves {
                    let track:Track
                    if curve.joint == .head {
                        guard let head=children.first(where:{ $0.name==root.name+" · 面部" || $0.name==root.name+" · 头" }) else {
                            throw FilmRequestError.failed
                        }
                        track=head.anim.rotation
                    } else {
                        let joint=curve.joint
                        guard let arm=children.first(where:{ $0.name==root.name+" · "+joint.part }),
                              arm.boundBoneIDs.indices.contains(joint.segment),
                              let bone=p.bone(arm.boundBoneIDs[joint.segment]) else { throw FilmRequestError.failed }
                        track=bone.anim.rotation
                    }
                    let issued=try curve.frames(cuts[n])
                    for last in [false,true] {
                        guard let pose=last ? issued.last : issued.first,pose.angle != 0 else { continue }
                        guard curve.link==true else { throw FilmRequestError.failed }
                        let other=last ? n+1 : n-1
                        guard cuts.indices.contains(other) else {
                            print("Online joint boundary · shot \(n+1) · \(curve.joint.rawValue) · \(pose.angle) degrees")
                            continue
                        }
                        // Check the adjacent issued key and both ends of
                        // the same *installed* joint, across the shutter.
                        let partner=board.shots[other].stagedMotion.first(where:{ $0.actor==move.actor })?
                            .curves.first(where:{ $0.joint==curve.joint })
                        let peer=last ? partner?.keys.first : partner?.keys.last
                        guard let peer,partner?.link==true,Double(peer.degrees)==pose.angle,
                              peer.at==(last ? 0 : 100) else { throw FilmRequestError.failed }
                        if last {
                            guard cuts[n].upperBound==cuts[other].lowerBound else { throw FilmRequestError.failed }
                            for q in 0...8 {
                                let t=(Double(pose.frame)+Double(q)/8)/p.frameClock.rate
                                guard abs(track.value(at:t)-pose.angle)<0.0001 else { throw FilmRequestError.failed }
                            }
                            print("Online joint bridge · shots \(n+1)/\(other+1) · \(curve.joint.rawValue) · 9 samples · \(pose.angle) degrees")
                        }
                    }
                    var controls=0
                    for j in curve.keys.indices.dropLast() {
                        guard let v=curve.keys[j].ease else { continue }
                        let t=p.frameClock.seconds(issued[j].frame)
                        let a=Vec2(Double(v[0])/100,Double(v[1])/100)
                        let b=Vec2(Double(v[2])/100,Double(v[3])/100)
                        guard let key=track.keys.first(where:{ abs($0.time-t)<1e-8 }),key.easing == .bezier,
                              key.cp1==a,key.cp2==b else { throw FilmRequestError.failed }
                        // Check the actual sampled trajectory between the
                        // poses, independently of the curve compiler.
                        let delta=Double(issued[j+1].frame-issued[j].frame)/p.frameClock.rate
                        for f in [0.125,0.375,0.625,0.875] {
                            let u=CubicBezier(cp1:a,cp2:b).value(x:f)
                            let goal=issued[j].angle+(issued[j+1].angle-issued[j].angle)*u
                            guard abs(track.value(at:t+f*delta)-goal)<1e-4 else { throw FilmRequestError.failed }
                        }
                        controls+=1
                    }
                    if controls>0 { print("Online directed spacing · \(controls) segments · \(4*controls) subframes") }
                    for key in try curve.motion(cuts[n]) {
                        let angle=track.value(at:p.frameClock.seconds(key.frame))
                        guard angle.isFinite,cuts[n].contains(key.frame) else { throw FilmRequestError.failed }
                        span=max(span,abs(Int(key.angle)))
                        error=max(error,abs(angle-key.angle))
                        matched+=1
                    }
                }
                print("Online joint tracks · \(matched) motion poses · maximum angle error \(error)")
                guard error<0.0001,matched>0 else { throw FilmRequestError.failed }
                print("Online joint action · shot \(n+1) · actor \(move.actor) · \(times) baked samples · peak \(span) degrees · \(move.curves.map { $0.joint.rawValue })")
            }
        }
    }

    private var passBytes:Data?
    private var passHistory=[Data]()
    private var approvedPass:DirectorFinish?
    private var pending=[DirectorInk:Data]()
    private var recentSheets=[Data]()
    // Independent checks of each original and online patch are kept apart
    // from the app's decoder and the unmodified wire-response history.
    private var checkedRows=[Data:Data]()
    private var addressedRows=[Data:Set<String>]()

    // Prove that every row in the combined actor came from the named
    // live messages and that the second reply cannot modify prior ink.
    func confirmLayerPages(_ page:DirectorInk.LayerPage,reply:Data,final:Data) throws {
        let fault=FilmRequestError.failed
        guard pending[.character]==reply,recentSheets.last==reply,recentSheets.dropLast().contains(page.document),
              let first=try JSONSerialization.jsonObject(with:page.document) as? [String:Any],
              let second=try JSONSerialization.jsonObject(with:reply) as? [String:Any],
              var joined=try JSONSerialization.jsonObject(with:final) as? [String:Any],
              Set(first.keys)==["pieces","remaining"],second["remaining"]==nil,
              let before=first["pieces"] as? [[String:Any]],let after=second["pieces"] as? [[String:Any]],
              let combined=joined.removeValue(forKey:"pieces") as? [[String:Any]],
              let requested=first["remaining"] as? [String],!before.isEmpty,!after.isEmpty,
              combined.count==before.count+after.count,requested.count==after.count,
              requested==after.compactMap({ $0["part"] as? String }),requested==page.remaining else { throw fault }
        var metadata=second
        metadata.removeValue(forKey:"pieces")
        guard (metadata as NSDictionary).isEqual(to:joined) else { throw fault }
        for i in combined.indices {
            let exact=i<before.count ? before[i] : after[i-before.count]
            guard (exact as NSDictionary).isEqual(to:combined[i]) else { throw fault }
        }
        if checkedRows.count>=20 { checkedRows.removeAll();addressedRows.removeAll() }
        checkedRows[final]=reply
        print("Online layer page receipt · \(before.count) retained · \(after.count) issued · exact command order and bindings")
    }

    func confirmLights(_ draft:DirectorInk.LightDraft,reply:Data,final:Data) throws {
        let bad=FilmRequestError.failed
        guard pending[.scenery]==reply,recentSheets.last==reply,
              recentSheets.dropLast().contains(draft.original),
              var before=try JSONSerialization.jsonObject(with:draft.original) as? [String:Any],
              var after=try JSONSerialization.jsonObject(with:final) as? [String:Any],
              let response=try JSONSerialization.jsonObject(with:reply) as? [String:Any],
              Set(response.keys)==["glazes"],let records=response["glazes"] as? [String:[String:Any]],
              records.count==draft.sites.count,!records.isEmpty,
              let first=before.removeValue(forKey:"pieces") as? [[String:Any]],
              let last=after.removeValue(forKey:"pieces") as? [[String:Any]],
              first.count==last.count,(before as NSDictionary).isEqual(to:after) else { throw bad }
        var applied=Set<String>(),strokes=0
        for (layer,var piece) in first.enumerated() {
            var changed=last[layer]
            let left=piece.removeValue(forKey:"lights") as? [[String:Any]] ?? []
            let right=changed.removeValue(forKey:"lights") as? [[String:Any]] ?? []
            guard (piece as NSDictionary).isEqual(to:changed),left.count==right.count,
                  let ink=piece["paths"] as? [String] else { throw bad }
            strokes+=ink.count
            for i in left.indices {
                let name="\(layer)#\(i)"
                let issued=records[name] ?? left[i]
                guard (issued as NSDictionary).isEqual(to:right[i]) else { throw bad }
                if records[name] != nil {
                    let json=try JSONSerialization.data(withJSONObject:left[i])
                    guard (try? JSONDecoder().decode(DirectorScenery.Piece.Light.self,from:json))==nil ||
                            !Set(left[i].keys).isSubset(of:["path","to","angle","axis","radial","ramp","alpha","end"]) else {
                        throw bad
                    }
                    if let old=left[i]["path"] as? Int,ink.indices.contains(old) {
                        guard issued["path"] as? Int==old else { throw bad }
                    }
                    applied.insert(name)
                }
            }
        }
        guard applied==Set(records.keys),applied==Set(draft.sites.map(\.name)) else { throw bad }
        if checkedRows.count>=20 { checkedRows.removeAll();addressedRows.removeAll() }
        checkedRows[final]=reply
        print("Online light syntax receipt · \(applied.count) supplied records · \(strokes) original paths and all remaining metadata unchanged")
    }

    func confirmStrokes(_ draft:DirectorInk.StrokeDraft,reply:Data,final:Data) throws {
        let first=checkedRows[draft.original] ?? draft.original
        guard pending[draft.medium]==reply,recentSheets.last==reply,recentSheets.dropLast().contains(first),
              let root=try JSONSerialization.jsonObject(with:reply) as? [String:Any],root.count==1,
              (1...DirectorInk.StrokeDraft.capacity).contains(draft.faults.count) else { throw FilmRequestError.failed }
        var fixes=[String:String]()
        if let numbered=root["byNumber"] as? [String:String] {
            guard numbered.count==draft.faults.count else { throw FilmRequestError.failed }
            var colors=0
            for (n,line) in draft.faults.enumerated() {
                guard let received=numbered[String(n)] else { throw FilmRequestError.failed }
                if received.utf8.count==6,received.allSatisfy({ $0.isASCII && $0.isHexDigit }) {
                    let tokens=line.line.split(maxSplits:1,whereSeparator:{ $0.isWhitespace })
                    guard let first=tokens.first else { throw FilmRequestError.failed }
                    let verbs:Set<String>=["M","m","T","K","W","WX","N","NIB","B","P","A","S","E","R","I","F","D","AT","CELL","PEN","LOOP"]
                    let body:Substring
                    if verbs.contains(String(first.prefix(while:{ $0 != "," }))) { body=line.line[first.startIndex...] }
                    else {
                        guard tokens.count==2 else { throw FilmRequestError.failed }
                        body=tokens[1].drop(while:{ $0.isWhitespace })
                    }
                    fixes[line.address]=received+" "+String(body)
                    colors+=1
                } else { fixes[line.address]=received }
            }
            print("Online numbered pen repair · \(colors) colour-only · \(numbered.count-colors) whole commands")
        } else if let named=root["fixes"] as? [String:String] { fixes=named }
        guard Set(fixes.keys)==Set(draft.faults.map(\.address)) else { throw FilmRequestError.failed }
        // Visit the original array positions in order. This intentionally
        // does not use the app's address parser or patch application.
        var found=Set<String>()
        func compare(_ old:Any,_ new:Any,_ name:String) throws {
            if let object=old as? [String:Any] {
                guard let update=new as? [String:Any],Set(object.keys)==Set(update.keys) else { throw FilmRequestError.failed }
                for (key,value) in object {
                    guard let next=update[key] else { throw FilmRequestError.failed }
                    try compare(value,next,name.isEmpty ? key : name+"."+key)
                }
            } else if let list=old as? [Any] {
                guard let next=new as? [Any],list.count==next.count else { throw FilmRequestError.failed }
                for i in list.indices {
                    let label=name+(list[i] is String ? "#" : ".")+String(i)
                    if let replacement=fixes[label],let row=list[i] as? String {
                        guard found.insert(label).inserted,next[i] as? String==replacement,
                              draft.faults.contains(where:{ $0.address==label && $0.line==row }) else { throw FilmRequestError.failed }
                    } else { try compare(list[i],next[i],label) }
                }
            } else {
                let a=try JSONSerialization.data(withJSONObject:[old])
                let b=try JSONSerialization.data(withJSONObject:[new])
                guard a==b else { throw FilmRequestError.failed }
            }
        }
        try compare(JSONSerialization.jsonObject(with:draft.original),JSONSerialization.jsonObject(with:final),"")
        guard found==Set(fixes.keys) else { throw FilmRequestError.failed }
        let prior=addressedRows[draft.original] ?? []
        let repeated=prior.intersection(found)
        if !prior.isEmpty {
            print("Online local addresses · \(found.count-repeated.count) new · \(repeated.count) repeated · \(prior.count) previous")
        }
        if checkedRows.count>=20 { checkedRows.removeAll();addressedRows.removeAll() }
        checkedRows[final]=reply
        addressedRows[final]=prior.union(found)
        print("Online local pen repair · \(found.count) addresses · every other command and binding unchanged")
    }

    /// Look for *unrequested* rotations too. A matching instructed elbow
    /// must not mask an old walk solver swaying a different shoulder.
    /// Reopen the actual generated animation tracks. Compute the projected
    /// lateral component from triangle area without calling the IK solver.
    private static func checkJointPlanes(_ board:DirectorBoard,project p:Project,cuts:[Range<Int>]) throws {
        guard board.projectedJoints,board.shots.contains(where:{ $0.authoredSupport || $0.footwork?.isEmpty==false || $0.originalPerformance?.contains(where:{ $0.body != nil })==true }) else { return }
        let data=try JSONEncoder().encode(p.bones)
        var saved=p
        saved.bones=try JSONDecoder().decode([Bone].self,from:data)
        for (i,shot) in board.shots.enumerated() {
            for actor in board.cast.indices {
                let steps=shot.footworkFor(actor)
                let hands=actor==0 && shot.authoredSupport ? shot.floorInk : nil
                let weight=shot.originalPerformance?.first { $0.actor==actor && $0.body != nil }
                guard steps != nil || hands != nil || weight != nil else { continue }
                guard let planes=steps?.bend ?? hands?.bend ?? weight?.bend,planes.count==2,
                      let root=saved.layers.first(where:{ $0.parentID==nil && $0.order==30+actor*50 }) else {
                    throw FilmRequestError.failed
                }
                var chains=[[Bone]]()
                for name in ["近腿","远腿"] {
                    guard let layer=saved.layers.first(where:{ $0.parentID==root.id && $0.name==root.name+" · "+name }) else {
                        throw FilmRequestError.failed
                    }
                    let bones=layer.boundBoneIDs.compactMap { saved.bone($0) }
                    guard bones.count==3,bones[0].independentLength==true,bones[1].independentLength==true else {
                        throw FilmRequestError.failed
                    }
                    chains.append(bones)
                }
                var shortest=1.0,peak=0.0,poses=0
                for frame in cuts[i] {
                    let time=saved.frameClock.seconds(frame)
                    let pose=Pose.unprojected(project:saved,time:time)
                    for (j,chain) in chains.enumerated() {
                        let a=chain[0],b=chain[1],c=chain[2]
                        let hip=pose.boneHead(a),knee=pose.boneHead(b),ankle=pose.boneHead(c)
                        let rh=pose.restHead(a),rk=pose.restHead(b),ra=pose.restHead(c)
                        let n=(ankle-hip).normalized,v=(ra-rh).normalized
                        let actual=(knee-hip).dot(Vec2(n.y,-n.x))
                        let rest=(rk-rh).dot(Vec2(v.y,-v.x))
                        let d=hip.distance(to:ankle)
                        let s=(a.length+b.length+d)/2
                        guard d>0.0001,d<=a.length+b.length+0.0001 else { throw FilmRequestError.failed }
                        let radius=2*sqrt(max(0,s*(s-a.length)*(s-b.length)*(s-d)))/d
                        let base=max(-radius,min(radius,rest))
                        let target=base+max(0,radius-abs(base))*Double(planes[j])/100
                        let visibleA=knee.distance(to:hip),visibleB=knee.distance(to:ankle)
                        peak=max(peak,abs(target-actual),pose.boneTail(a).distance(to:knee),pose.boneTail(b).distance(to:ankle))
                        peak=max(peak,abs(pose.boneTail(c).distance(to:ankle)-c.length),max(0,visibleA-a.length,visibleB-b.length))
                        shortest=min(shortest,visibleA/a.length,visibleB/b.length)
                        poses+=1
                    }
                }
                print("Online knee projection · shot \(i+1) · actor \(actor) · planes \(planes) · lead \(steps?.lead ?? -1) · \(poses) reopened poses · shortest ratio \(shortest) · peak error \(peak)")
                guard peak<0.002,shortest>=0.119 else { throw FilmRequestError.failed }
            }
        }
    }

    private static func checkFootwork(_ board:DirectorBoard,project p:Project,cuts:[Range<Int>]) throws {
        for (i,shot) in board.shots.enumerated() {
            for record in shot.footwork ?? [] {
                let actor=record.actor,cut=cuts[i]
                guard board.issuedFootwork==true,let root=p.layers.first(where:{
                    $0.parentID==nil && $0.order==30+actor*50 && $0.name==board.cast[actor].name
                }) else { throw FilmRequestError.failed }
                let duration=Double(cut.count-1)/24
                var floorY=[String:Double](),bottomChecks=0
                var low=0.0,offset=0.0
                func toes(_ percent:Double) throws -> [Vec2] {
                    let time=Double(cut.lowerBound)/24+duration*percent/100
                    let pose=Pose.unprojected(project:p,time:time)
                    return try ["近腿","远腿"].map { name in
                        guard let layer=p.layers.first(where:{ $0.parentID==root.id && $0.name==root.name+" · "+name }),
                              let transform=pose.layerTransform[layer.id],
                              let foot=layer.boundBoneIDs.last.flatMap(p.bone) else { throw FilmRequestError.failed }
                        let toe=transform.apply(pose.boneTail(foot))
                        if record.walk != nil || record.steps != nil {
                            guard let canvas=VectorPointPose.reference(layer,in:pose)?.canvas,
                                  let exact=DirectorInk.paintBottom(canvas.shapes) else { throw FilmRequestError.failed }
                            // Probe a separate presentation mesh and the HTML
                            // renderer's polyline approximation on the same
                            // live curves. The path must enclose every sample.
                            var bottom = -Double.infinity
                            for path in canvas.shapes where path.opacity>0 {
                                let pad=path.strokeHex==nil ? 0 : max(0,path.strokeWidth/2)
                                for ring in HTMExport.flatten(path.commands) {
                                    for v in ring { bottom=max(bottom,v.y+pad) }
                                }
                            }
                            if percent==0 { floorY[name]=toe.y }
                            guard let ground=floorY[name],bottom.isFinite,bottom<=exact+1e-5,
                                  exact-ground<3.001,abs(exact-toe.y)<10.001 else {
                                print("Online sole failure · pose \(percent) · leg \(name) · y \(exact) / \(toe.y) · sampled \(bottom)")
                                throw FilmRequestError.failed
                            }
                            low=max(low,exact-ground)
                            offset=max(offset,abs(exact-toe.y))
                            bottomChecks+=1
                        }
                        return toe
                    }
                }
                let rest=try toes(0)
                if let walk=record.walk {
                    guard board.issuedWalking==true,root.tags.contains("director:walk-keys:\(i+1):\(walk.count)") else {
                        throw FilmRequestError.failed
                    }
                    let first=Double(cut.lowerBound)/24
                    let x=root.anim.x.value(at:first),span=root.anim.x.value(at:first+duration)-x
                    guard abs(span)>1 else { throw FilmRequestError.failed }
                    var peak=0.0,last=rest
                    for row in walk {
                        let moving=row[0],fixed=1-moving
                        let start=try toes(Double(row[1])),high=try toes(Double(row[2])),land=try toes(Double(row[3]))
                        let goal=rest[moving]+Vec2(span*Double(row[4])/100,0)
                        for j in rest.indices { peak=max(peak,start[j].distance(to:last[j])) }
                        peak=max(peak,last[fixed].distance(to:high[fixed]),last[fixed].distance(to:land[fixed]))
                        peak=max(peak,goal.distance(to:land[moving]),abs(rest[moving].y-high[moving].y-Double(row[5])))
                        last[moving]=goal
                    }
                    for key in record.loads {
                        let time=first+duration*Double(key[0])/100
                        let goal=x+span*Double(key[1])/100
                        peak=max(peak,abs(root.anim.x.value(at:time)-goal))
                    }
                    guard peak<0.001 else { throw FilmRequestError.failed }
                    print("Online ordered steps · \(walk.count) footfalls · \(record.loads.count) root stations · peak drift \(peak)")
                }
                var commits=0,flights=0,peak=0.0
                if let steps=record.steps {
                    guard root.tags.contains("director:sprint:\(i+1):\(shot.moves[actor]):\(steps.count-1):shutter") else {
                        throw FilmRequestError.failed
                    }
                    for (a,b) in zip(steps,steps.dropFirst()) {
                        let planted=try toes(Double(a))
                        let delta=zip(planted,rest).map { abs($0.y-$1.y) }
                        guard (delta.min() ?? .infinity)<0.0001 else { throw FilmRequestError.failed }
                        if board.projectedJoints {
                            guard let lead=record.lead,(0...1).contains(lead) else { throw FilmRequestError.failed }
                            let expected=(lead+commits)%2
                            guard delta[expected]<0.0001,(a==0 || delta[1-expected]>0.0001) else {
                                throw FilmRequestError.failed
                            }
                        }
                        let free=try toes(Double(a+b)/2)
                        guard zip(free,rest).allSatisfy({ $1.y>$0.y+0.0001 }) else { throw FilmRequestError.failed }
                        commits+=1
                        flights+=1
                    }
                }
                if let air=record.air {
                    let start=try toes(Double(air[0])),end=try toes(Double(air[1]))
                    let top=try toes(Double(air[0]+air[1])/2)
                    let dt=duration*Double(air[1]-air[0])/100
                    let minimum=0.125*DirectorStage.LeapEnvelope.gravity*dt*dt
                    for j in rest.indices {
                        peak=max(peak,abs(start[j].y-rest[j].y),abs(end[j].y-rest[j].y))
                        guard rest[j].y-top[j].y>=minimum-0.001 else { throw FilmRequestError.failed }
                    }
                    guard peak<0.001 else { throw FilmRequestError.failed }
                    commits+=2
                    flights+=1
                }
                if bottomChecks>0 {
                    print("Online soles · \(bottomChecks) bounds compared · max penetration \(low) · max toe separation \(offset)")
                }
                print("Online footwork · \(record.loads.count) loads · \(commits) contacts · \(flights) flights · landing drift \(peak)")
            }
        }
    }

    private static func checkFloorKeys(_ board:DirectorBoard,project p:Project,cuts:[Range<Int>]) throws {
        for (i,shot) in board.shots.enumerated() where shot.authoredSupport {
            guard let source=shot.floorInk,shot.catchPerformance==nil,let clock=shot.catchClock(cuts[i]),
                  let root=p.layers.first(where:{ $0.parentID==nil && $0.order==30 }),
                  let head=p.layers.first(where:{ $0.parentID==root.id && $0.tags.contains("director:body:头") }),
                  let torso=p.layers.first(where:{ $0.parentID==root.id && $0.tags.contains("director:body:躯干") }) else {
                throw FilmRequestError.failed
            }
            let cut=cuts[i]
            func at(_ t:Int) -> Int { cut.lowerBound+((cut.count-1)*t+50)/100 }
            let dates=source.palms.map(at)
            let sign=Double(source.forward ?? 1)
            if board.issuedContacts==true {
                guard source.forward != nil,abs(sign)==1,source.hands?.count==2,
                      clock.contact==max(dates[0],dates[1]),clock.release==max(dates[2],dates[3]),
                      clock.push==min(dates[2],dates[3]),
                      cut.allSatisfy({ abs(root.anim.scaleX.value(at:p.frameClock.seconds($0))-1)<1e-7 }) else {
                    throw FilmRequestError.failed
                }
            }
            guard clock.hold(near:false)==(dates[0]...dates[2]),clock.hold(near:true)==(dates[1]...dates[3]),
                  root.tags.contains(where:{ $0.hasPrefix("director:palm-plant:\(dates[1]):\(dates[3]):") }),
                  root.tags.contains(where:{ $0.hasPrefix("director:dual-plant:\(dates[0]):\(dates[2]):") }) else {
                throw FilmRequestError.failed
            }
            for row in source.poses {
                let t=p.frameClock.seconds(at(row[0]))
                guard abs(head.anim.rotation.value(at:t)-Double(row[4])*sign)<1e-5,
                      abs(torso.anim.rotation.value(at:t)-Double(row[3])*sign)<1e-5 else { throw FilmRequestError.failed }
            }
            if let hands=source.hands {
                guard hands.count==2 else { throw FilmRequestError.failed }
                for (j,key) in hands.enumerated() {
                    let pose=Pose.unprojected(project:p,time:p.frameClock.seconds(dates[j]))
                    let name=j==0 ? "远臂" : "近臂"
                    guard let arm=p.layers.first(where:{ $0.name==root.name+" · "+name }),
                          let map=pose.layerTransform[arm.id],arm.boundBoneIDs.count==3,
                          let upper=p.bone(arm.boundBoneIDs[0]),let forearm=p.bone(arm.boundBoneIDs[1]),
                          let hand=p.bone(arm.boundBoneIDs[2]) else { throw FilmRequestError.failed }
                    let shoulder=map.apply(pose.boneHead(upper))
                    let wrist=map.apply(pose.boneHead(hand)),tip=map.apply(pose.boneTail(hand))
                    if board.issuedContacts==true {
                        guard key.count==5 else { throw FilmRequestError.failed }
                        for frame in dates[j]...dates[j+2] {
                            let pose=Pose.unprojected(project:p,time:p.frameClock.seconds(frame))
                            guard let m=pose.layerTransform[arm.id] else { throw FilmRequestError.failed }
                            let a=m.apply(pose.boneHead(upper)),b=m.apply(pose.boneHead(forearm))
                            let c=m.apply(pose.boneHead(hand))
                            let cross=(c.x-a.x)*(b.y-a.y)-(c.y-a.y)*(b.x-a.x)
                            guard Double(key[4])*cross>0 else { throw FilmRequestError.failed }
                        }
                        print("Online arm turn · \(name) · \(key[4]) · \(dates[j+2]-dates[j]+1) samples")
                    }
                    let direction=sign*(map.a<0 ? -1.0 : 1.0)
                    guard (tip.x-wrist.x)*direction>0 else { throw FilmRequestError.failed }
                    let advance=(wrist.x-shoulder.x)*direction
                    let angle=atan2(tip.y-wrist.y,abs(tip.x-wrist.x))*Angle.rad2deg
                    guard abs(advance/(upper.length+forearm.length)*100-Double(key[0]))<0.001,
                          abs(angle-Double(key[1]))<0.001 else { throw FilmRequestError.failed }
                }
                print("Online palm placement · 2 signed wrist coordinates and inclinations matched")
            }
            print("Online floor support · axis \(sign) · \(source.poses.count) poses · \(dates) · ink and contact intervals matched")
        }
    }

    private static func checkUnboundJoints(_ board:DirectorBoard,project p:Project,cuts:[Range<Int>]) throws {
        let hands=try board.propHolders()
        var checks=0
        for (n,shot) in board.shots.enumerated() {
            for actor in board.cast.indices {
                let held=hands[n].values.contains(actor) || shot.prop != nil
                let channels=shot.openJoints(actor,holding:held,authoredGrip:board.issuedBindings==true)
                guard !channels.isEmpty else { continue }
                let keys=shot.freePerformance?.first { $0.actor==actor }?.curves ?? []
                guard let root=p.layers.first(where:{
                    $0.parentID==nil && $0.order==30+actor*50 && $0.name==board.cast[actor].name
                }) else { throw FilmRequestError.failed }
                let parts=root.childIDs.compactMap { p.layer($0) }
                for joint in channels where !keys.contains(where:{ $0.joint==joint }) {
                    let control:Track
                    if joint == .head {
                        guard let head=parts.first(where:{ $0.name==root.name+" · 面部" || $0.name==root.name+" · 头" }) else { continue }
                        control=head.anim.rotation
                    } else {
                        guard let arm=parts.first(where:{ $0.name==root.name+" · "+joint.part }) else { continue }
                        if arm.boundBoneIDs.indices.contains(joint.segment),let bone=p.bone(arm.boundBoneIDs[joint.segment]) {
                            control=bone.anim.rotation
                        } else if joint.segment==0 { control=arm.anim.rotation }
                        else { continue }
                    }
                    for f in cuts[n] {
                        let angle=control.value(at:p.frameClock.seconds(f))
                        guard abs(angle)<0.0001 else {
                            print("Online unissued rotation · shot \(n+1) · actor \(actor) · \(joint.rawValue) · frame \(f) · \(angle)")
                            throw FilmRequestError.failed
                        }
                        checks+=1
                    }
                }
            }
        }
        if checks>0 { print("Online unbound holds · \(checks) joint frames · no extra rotation") }
    }

    /// Sample a second polygonal approximation at a finer tolerance.
    /// This does not use the arc-to-parameter inversion or the splitting
    /// routine of F. Also check the independent artist-drawn return edge.
    /// Check stencil semantics with winding samples on the two original
    /// uncut input contours. This deliberately does not call the Boolean
    /// solver to calculate the expected inside/outside decision.
    private static func checkIntersections(_ commands:[String],medium:DirectorInk,magnification:Double) throws {
        let selected=commands.indices.filter { i in
            let text=commands[i].trimmingCharacters(in:.whitespacesAndNewlines)
            return text.dropFirst(text.hasPrefix("#") ? 7 : 6).drop(while:{ $0.isWhitespace }).first=="I"
        }
        guard !selected.isEmpty else { return }
        let actual=try medium.layer(commands,magnification:magnification)
        func outline(_ row:String) throws -> [Vec2] {
            guard let form=DirectorPart("",0,0,row).art.shapes.first else { throw FilmRequestError.failed }
            return try DirectorInk.measuredLoop(form,tolerance:0.06).line
        }
        func contains(_ p:Vec2,_ line:[Vec2]) -> Bool {
            var winding=0
            for (a,b) in zip(line,line.dropFirst()) where (a.y>p.y) != (b.y>p.y) {
                if a.x+(p.y-a.y)*(b.x-a.x)/(b.y-a.y)>p.x { winding+=b.y>a.y ? 1 : -1 }
            }
            return winding != 0
        }
        var hits=0,probes=0,rejected=0
        for i in selected {
            try Task.checkCancellation()
            let row=commands[i].trimmingCharacters(in:.whitespacesAndNewlines)
            let raw=row.hasPrefix("#") ? row.dropFirst() : row[...]
            let words=raw.dropFirst(6).split(maxSplits:2,whereSeparator:{ $0.isWhitespace || $0=="," })
            guard words.count==3,let j=Int(words[1]),(0..<i).contains(j) else { throw FilmRequestError.failed }
            let inner=String(raw.prefix(6))+" "+String(words[2])
            let source=try medium.layer([inner],magnification:magnification)[0]
            guard source.prefix(6)==actual[i].prefix(6) else { throw FilmRequestError.failed }
            let mask=try outline(actual[j]),paint=try outline(source),cut=try outline(actual[i])
            let box=Rect.bounding(points:paint+cut)
            guard !box.isEmpty else { throw FilmRequestError.failed }
            for y in 0..<32 {
                for x in 0..<32 {
                    let p=Vec2(box.minX+box.width*(Double(x)+0.5)/32,box.minY+box.height*(Double(y)+0.5)/32)
                    let on=contains(p,paint),expected=on && contains(p,mask),shown=contains(p,cut)
                    if shown != expected {
                        let tolerance=medium == .scenery ? 0.45 : 0.24
                        guard [mask,paint,cut].contains(where:{ edge in
                            zip(edge,edge.dropFirst()).contains { a,b in p.distanceToSegment(a,b)<=tolerance }
                        }) else { throw FilmRequestError.failed }
                        continue
                    }
                    probes+=1
                    if shown { hits+=1 } else if on { rejected+=1 }
                }
            }
        }
        print("Online intersection ink · \(selected.count) cuts · \(probes) confirmed samples · \(hits) retained · \(rejected) outside")
    }

    private static func checkFills(_ commands:[String],medium:DirectorInk,plates:[String]?=nil,
                                   magnification:Double=1) throws {
        if plates==nil { try checkIntersections(commands,medium:medium,magnification:magnification) }
        func fields(_ row:String) -> [Substring] {
            row.split(whereSeparator:{ $0.isWhitespace || $0=="," })
        }
        let rows=commands.indices.filter { i in
            let w=fields(commands[i])
            return w.count>1 && w[1]=="F"
        }
        if rows.isEmpty { return }
        let local=try plates ?? medium.layer(commands,magnification:magnification)
        var peak=0.0
        typealias Loop=(line:[Vec2],distance:[Double],length:Double)
        func point(_ track:Loop,_ at:Double) -> Vec2 {
            let p=min(track.length,max(0,at))
            guard let n=track.distance.firstIndex(where:{ $0>=p }),n>0 else { return track.line[0] }
            let start=track.distance[n-1]
            return track.line[n-1].lerp(track.line[n],(p-start)/(track.distance[n]-start))
        }
        for i in rows {
            let row=commands[i],w=fields(row)
            guard w.count==7 || w.count==9 else { throw FilmRequestError.failed }
            let forward=plates==nil && w[2]=="last" && i+1<commands.count
            guard let slot=forward ? Optional(commands.count-1) : Int(w[2]),
                  local.indices.contains(slot),forward || plates != nil || slot<i,
                  let a=Double(w[3]),let b=Double(w[4]),
                  let source=DirectorPart("",0,0,local[slot]).art.shapes.first else { throw FilmRequestError.failed }
            let result=try plates==nil ? local[i] : medium.resolve(row,over:local)
            guard var fill=DirectorPart("",0,0,result).art.shapes.first,fill.commands.count>=4,
                  case let .move(first)?=fill.commands.first,case .close?=fill.commands.last else {
                throw FilmRequestError.failed
            }
            fill.commands.removeLast()
            let expected=w.dropFirst(5).compactMap { Double($0) }
            let handles:[Double],end:Vec2
            switch fill.commands.removeLast() {
            case let .quad(handle,q): handles=[handle.x,handle.y];end=q
            case let .cubic(c,d,q): handles=[c.x,c.y,d.x,d.y];end=q
            default: throw FilmRequestError.failed
            }
            guard first.distance(to:end)<0.002,handles.count==expected.count,
                  zip(handles,expected).allSatisfy({ abs($0-$1)<0.002 }) else { throw FilmRequestError.failed }
            fill.commands.append(.close)
            let base=try DirectorInk.measuredLoop(source,tolerance:0.04)
            let section=try DirectorInk.measuredLoop(fill,tolerance:0.04)
            guard section.distance.count>=3,base.length>0 else { throw FilmRequestError.failed }
            let arc=section.distance[section.distance.count-2]
            let span=(b>a ? b-a : 100-a+b)*0.01*base.length
            let tolerance=0.27+0.00035*base.length
            guard abs(arc-span)<tolerance else { throw FilmRequestError.failed }
            for sample in 0...16 {
                let u=Double(sample)/16
                let at=(a*0.01*base.length+span*u).truncatingRemainder(dividingBy:base.length)
                let delta=point(base,at).distance(to:point(section,arc*u))
                guard delta<=tolerance else { throw FilmRequestError.failed }
                peak=max(peak,delta)
            }
        }
        print("Online joined pigment · \(rows.count) contours · \(17*rows.count) independent probes · peak \(peak)")
    }

    // Independent of PatchProjection. Diagonals intersect at the
    // image of the square centre, so each diagonal pair determines its
    // homogeneous weights. Check all original end points after fitting.
    private static func convergencePlane(_ v:[Double]) throws -> [Vec2] {
        guard v.count==7,v.allSatisfy({ $0.isFinite && abs($0)<=65536 }),
              (1...99).contains(v[2]) else { throw FilmRequestError.failed }
        let near=[Vec2(v[3],v[4]),Vec2(v[5],v[6])]
        let far=near.map { (Vec2(v[0],v[1])*(100-v[2])+$0*v[2])/100 }
        return [far[0],far[1],near[1],near[0]]
    }

    // Independent cross-check on compiled, receipt-matched paths. A
    // rectangular grid over the painted aperture weights area rather than
    // columns. Leave tolerance for narrow ends of oblique cartoon lids.
    private static func checkBaseOpenings(_ paths:[String],rows:[[Int]],map:DirectorDrawing.FaceMap) throws {
        guard rows.contains(where:{ $0.count==4 && $0[3]>0 }) else { return }
        let art=DirectorPart("",0,0,paths.joined(separator:"\n")).art
        guard art.shapes.count==paths.count else { throw FilmRequestError.failed }
        let shapes=art.shapes.map { DirectorScenery.ProductionContour($0) }
        var ignore=Set(map.lips)
        for row in rows {
            guard row.count==4,paths.indices.contains(row[0]),(1...16).contains(row[1]),
                  (1...2).contains(row[2]),(0..<row[1]).contains(row[3]),
                  row[1]+row[2]<=paths.count-row[0] else { throw FilmRequestError.failed }
            ignore.formUnion(row[0]..<(row[0]+row[1]+row[2]))
        }
        for row in rows where row[3]>0 {
            let idx=row[0]+row[1]-row[3]-1
            let opening=shapes[idx],b=DirectorInk.paintBox([art.shapes[idx]])
            let under=(0..<row[0]).reversed().filter { !ignore.contains($0) }
            var seen=0,held=0
            for y in 0..<13 {
                for x in 0..<23 {
                    let p=Vec2(b.minX+(Double(x)+0.5)*b.width/23,b.minY+(Double(y)+0.5)*b.height/13)
                    guard opening.contains(p) else { continue }
                    seen+=1
                    if let id=under.first(where:{ shapes[$0].contains(p) }),map.faceSurface.contains(id) { held+=1 }
                }
            }
            print("Online aperture area · opening \(idx) · \(held)/\(seen) samples on submitted surface")
            guard seen<16 || held*5>=seen else { throw FilmRequestError.failed }
        }
    }
    private static func checkProjectedInk(_ rows:[String],_ paths:[String]) throws {
        let bad=FilmRequestError.failed
        func cross(_ x:Vec2,_ y:Vec2) -> Double { x.x*y.y-x.y*y.x }
        func vertices(_ row:String) throws -> [Vec2] {
            guard let shape=DirectorPart("",0,0,row).art.shapes.first else { throw bad }
            return shape.commands.compactMap { item in
                switch item {
                case let .move(p),let .line(p),let .quad(_,p),let .cubic(_,_,p):return p
                case .close:return nil
                }
            }
        }
        var n=0,peak=0.0
        for (index,raw) in rows.enumerated() {
            let line=raw.trimmingCharacters(in:.whitespacesAndNewlines)
            let code=line.first=="#" ? line.dropFirst() : line[...]
            let operands=code.dropFirst(6).split(maxSplits:2,whereSeparator:{ $0.isWhitespace || $0=="," })
            let q:[Vec2],source:String
            if operands.first=="VP" {
                let fields=code.dropFirst(6).split(maxSplits:8,whereSeparator:{ $0.isWhitespace || $0=="," })
                guard fields.count==9 else { throw bad }
                q=try convergencePlane(fields[1...7].compactMap { Double($0) })
                source=String(fields[8])
                print("Online authored perspective · \(fields[1]) \(fields[2]) · \(fields[3])% · path \(index)")
            } else {
                guard operands.first=="U" else { continue }
                guard operands.count==3,let k=Int(operands[1]),(0..<index).contains(k) else { throw bad }
                q=try vertices(paths[k])
                source=String(operands[2])
            }
            guard q.count==4 else { throw bad }
            let x=q[2]-q[0],y=q[3]-q[1],v=q[1]-q[0],d=cross(x,y)
            guard abs(d)>1e-9 else { throw bad }
            let t=cross(v,y)/d,u=cross(v,x)/d
            guard t>0,t<1,u>0,u<1 else { throw bad }
            let local=try DirectorInk.scenery.resolve(String(code.prefix(6))+" "+source,over:[],magnification:8)
            let emitted=try vertices(paths[index])
            var cursor=0
            for p in try vertices(local) {
                let s=p.x/960,r=p.y/960
                let weights=[(1-s)*(1-r)*(1-t),s*(1-r)*(1-u),s*r*t,(1-s)*r*u]
                var expected=Vec2.zero
                for j in 0..<4 { expected=expected+q[j]*weights[j] }
                expected=expected/weights.reduce(0,+)
                while cursor<emitted.count,emitted[cursor].distance(to:expected)>0.001 { cursor+=1 }
                guard cursor<emitted.count else { throw bad }
                peak=max(peak,emitted[cursor].distance(to:expected))
                cursor+=1
                n+=1
            }
            guard cursor==emitted.count else { throw bad }
        }
        if n>0 { print("Online perspective ink · \(n) projected vertices · peak error \(peak)") }
    }

    /// Recover both edges of each deposited ribbon at every authored
    /// pressure knot. Check the implied softness and source-over alpha
    /// before applying the independently checked projection and clip.
    private static func nibStations(_ line:String) throws -> ([Vec2],[Vec2],[Double]) {
        let bad=FilmRequestError.failed
        let words=try pressureTerms(line)
        guard words.count>=3 else { throw bad }
        let points:[Vec2],directions:[Vec2],diameters:[Double]
        let numbers=words.dropFirst(2).compactMap { Double($0) }
        if words[1]=="T" {
            let p:[Vec2]
            if let k=words.firstIndex(of:"W") {
                let n=(k-2)/2
                guard n>=2,numbers.count>2*n else { throw bad }
                let vertices=(0..<n).map { Vec2(numbers[2*$0],numbers[2*$0+1]) }
                let ds=Array(numbers.dropFirst(2*n))
                if n==2,ds.count==3 {
                    p=[vertices[0],vertices[0].lerp(vertices[1],0.5),vertices[1]]
                } else { p=vertices }
                diameters=ds.count==1 ? Array(repeating:ds[0],count:n) : ds
            } else {
                let n=numbers.count/3
                guard n>=2 else { throw bad }
                p=(0..<n).map { Vec2(numbers[3*$0],numbers[3*$0+1]) }
                diameters=(0..<n).map { numbers[3*$0+2] }
            }
            points=p
            let tangents=zip(p,p.dropFirst()).map { ($0.1-$0.0).normalized }
            directions=p.indices.map { i in
                let before=tangents[max(0,i-1)],after=tangents[min(tangents.count-1,i)]
                return (before+after).normalized
            }
        } else {
            let n=words.firstIndex(of:"W").map { $0-2 } ?? (numbers.count-3)
            guard words[1]=="K",n==6 || n==8,numbers.count>n else { throw bad }
            let ds=Array(numbers.dropFirst(n))
            diameters=ds.count==1 ? Array(repeating:ds[0],count:3) : ds
            let a=Vec2(numbers[0],numbers[1]),b=Vec2(numbers[2],numbers[3]),c=Vec2(numbers[4],numbers[5])
            if n==6 {
                points=[a,(a+b*2+c)/4,c]
                directions=[b-a,c-a,c-b]
            } else {
                let d=Vec2(numbers[6],numbers[7])
                points=[a,(a+b*3+c*3+d)/8,d]
                directions=[b-a,c+d-a-b,d-c]
            }
        }
        guard points.count==diameters.count else { throw bad }
        return (points,directions,diameters)
    }

    /// Invert each issued placement independently of the compiler's two
    /// basis vectors. Check all anchors AND handles before projection,
    /// then match the final clipped and serialised marks in paint order.
    private static func checkImpressions(_ run:DirectorFinish.Run,source:DirectorFinish.LayerInfo,
                                         pen:DirectorInk,rows:ArraySlice<String>) throws {
        guard let pins=run.prints,let layout=try DirectorFinish.Impressions(run),
              rows.count==pins.count*run.paths.count,run.offsets==nil,run.at==nil,run.brush==nil else {
            throw FilmRequestError.failed
        }
        let surface=try DirectorFinish.Surface(run.quad,on:source,pen:pen)
        let largest=pins.map { max($0[2],$0[3]) }.max() ?? 0
        let marks=try pen.layer(run.paths,magnification:(surface?.zoom ?? 1)*max(1,960/largest))
        let expanded=try layout.expand(marks,pen:pen)
        var count=0,peak=0.0
        for (i,drawn) in rows.enumerated() {
            let v=pins[i/marks.count],local=marks[i%marks.count],world=expanded[i]
            guard local.prefix(6)==world.prefix(6),
                  let before=pen.coordinates(local,withinCanvas:false),
                  let after=pen.coordinates(world,withinCanvas:false),before.count==after.count else {
                throw FilmRequestError.failed
            }
            for k in stride(from:0,to:after.count,by:2) {
                let a=Vec2(after[k]-v[0],after[k+1]-v[1]).rotated(by:-v[4]*Angle.deg2rad)
                let b=Vec2((before[k]-480)*v[2]/960,(before[k+1]-480)*v[3]/960)
                peak=max(peak,a.distance(to:b))
                count+=1
            }
            var expected=try surface?.project(world) ?? world
            if let clip=run.clip {
                guard source.paths.indices.contains(clip),
                      let mask=DirectorPart("",0,0,source.paths[clip]).art.shapes.first else {
                    throw FilmRequestError.failed
                }
                expected=try pen.stencil(expected,inside:mask)
            }
            guard expected==drawn else { throw FilmRequestError.failed }
        }
        guard count>0,peak<0.00071 else { throw FilmRequestError.failed }
        print("Online impressions · \(marks.count) originals × \(pins.count) placements · \(count) points · max error \(peak)")
    }

    /// Compare the exact three pressure stations with the closed rails
    /// in the assembled command stream, before any further projection.
    private static func checkCurvedNib(_ run:DirectorFinish.Run,ink:DirectorFinish.Brush.Paint) throws {
        let bad=FilmRequestError.failed
        guard let tip=run.brush,tip.tip != .soft else { throw bad }
        let radians=(tip.angle ?? 0)*Angle.deg2rad
        var peak=0.0,probes=0
        for (i,line) in run.paths.enumerated() {
            let words=try pressureTerms(line)
            if words.count<2 || words[1] != "K" {
                guard ink.curveRows[i]==nil else { throw bad }
                continue
            }
            guard let range=ink.curveRows[i],range.lowerBound>=0,range.upperBound<=ink.rows.count,
                  range.count==(tip.tip == .bristle ? 8 : 1) else { throw bad }
            let (points,axes,widths)=try nibStations(line)
            guard points.count==3 else { throw bad }
            var rng=SeededRandom(seed:((tip.seed ?? 1)+i)%1_000_001)
            for (strand,row) in range.enumerated() {
                guard let shape=DirectorPart("",0,0,ink.rows[row]).art.shapes.first else { throw bad }
                let anchors:[Vec2]=shape.commands.compactMap {
                    switch $0 {
                    case .move(let p),.line(let p),.cubic(_,_,let p):return p
                    default:return nil
                    }
                }
                let split=tip.tip == .bristle ? VectorBrush.Strand(strand,count:3,rng:&rng) : nil
                for k in points.indices {
                    var mid=points[k]
                    let radius=widths[k]/2
                    let edge:Vec2
                    if let split {
                        let n=axes[k].normalized.perpendicular
                        mid=mid+n.rotated(by:radians)*(radius*split.offset[k])
                        edge=n*(radius*split.radius*split.gain[k])
                    } else {
                        // Ellipse support at the normal of this tangent.
                        let angle=radians-0.68
                        let n=axes[k].normalized.perpendicular.rotated(by:-angle)
                        let q=Vec2(n.x,n.y*0.29).normalized
                        edge=Vec2(q.x,q.y*0.29).rotated(by:angle)*radius
                    }
                    for expected in [mid+edge,mid-edge] {
                        guard let distance=anchors.map({ $0.distance(to:expected) }).min(),distance<=0.0016 else { throw bad }
                        peak=max(peak,distance)
                        probes+=1
                    }
                }
            }
        }
        if probes>0 { print("Online curved nib · \(probes) rail anchors · peak error \(peak) px") }
    }

    private static func checkSoftPressure(_ run:DirectorFinish.Run,ink:DirectorFinish.Brush.Paint) throws {
        let bad=FilmRequestError.failed
        guard let tip=run.brush,let hard=tip.hardness,let opacity=tip.opacity else { throw bad }
        let count=tip.levels ?? 6
        guard (3...10).contains(count),ink.rows.count==count*run.paths.count,ink.bands.count==ink.rows.count else { throw bad }
        var peak=0.0,delta=0.0,probes=0
        for (s,line) in run.paths.enumerated() {
            let (points,directions,diameters)=try nibStations(line)
            var remaining=1.0
            for level in 0..<count {
                let slot=s*count+level,band=ink.bands[slot]
                guard let alpha=band.wash.alpha,band.first==slot,band.count==1,
                      let shape=DirectorPart("",0,0,ink.rows[slot]).art.shapes.first else { throw bad }
                let endpoints:[Vec2]=shape.commands.compactMap {
                    switch $0 {
                    case .move(let p),.line(let p),.cubic(_,_,let p),.quad(_,let p):return p
                    case .close:return nil
                    }
                }
                let t=2*asin(sqrt(Double(level)/Double(count)))/Double.pi
                let factor=1-t*(1-Double(hard)/100)
                for k in points.indices {
                    let r=directions[k].normalized.perpendicular*(factor*diameters[k]/2)
                    for p in [points[k]-r,points[k]+r] {
                        guard let distance=endpoints.map({ $0.distance(to:p) }).min(),distance<=0.0016 else { throw bad }
                        peak=max(peak,distance)
                        probes+=1
                    }
                }
                remaining*=1-Double(alpha)/100
                let target=Double(opacity*(level+1))/Double(count)
                let error=abs(100*(1-remaining)-target)
                guard error<=0.50001 else { throw bad }
                delta=max(delta,error)
            }
        }
        print("Online soft pressure · \(probes) edge samples · max drift \(peak) · max alpha error \(delta)%")
    }

    /// Read labelled centreline verbs independently from the artist's
    /// command. Keep the raw string for the actual drawing and compare
    /// coordinates, widths and tangents on that drawing below.
    private static func pressureTerms(_ raw:String) throws -> [Substring] {
        let fields=raw.split { $0.isWhitespace || $0=="," }
        guard fields.count>=3,fields[1]=="T" || fields[1]=="K",let w=fields.firstIndex(of:"W"),w>2 else { return fields }
        var stations=Array(fields[2..<w])
        if stations.first=="M" { stations.removeFirst() }
        let tags=stations.indices.filter { Double(stations[$0])==nil }
        var verb=fields[1]
        if let first=tags.first {
            guard first==2 else { throw FilmRequestError.failed }
            switch stations[first] {
            case "Q","C":
                guard tags.count==1,stations.count==(stations[first]=="Q" ? 7 : 9) else { throw FilmRequestError.failed }
                verb="K"
            case "L":
                guard verb=="T",tags.allSatisfy({ stations[$0]=="L" }),
                      tags==Array(stride(from:2,to:stations.count,by:3)),
                      stations.count==tags.count*3+2 else { throw FilmRequestError.failed }
            default: throw FilmRequestError.failed
            }
            for i in tags.reversed() { stations.remove(at:i) }
        }
        return [fields[0],verb]+stations+Array(fields[w...])
    }

    /// Use the non-uniform divided difference at each *submitted* knot.
    /// The two rails are oppositely wound. Averaging their corresponding
    /// controls must yield the same centreline for every pressure profile.
    private static func checkSpine(_ points:[Vec2],path:String) throws -> Double {
        let edges=DirectorPart("",0,0,path).art.shapes.first?.commands.compactMap { row -> [Vec2]? in
            if case let .cubic(a,b,_)=row { return [a,b] }
            return nil
        } ?? []
        guard points.count>=2,edges.count==2*(points.count-1) else { throw FilmRequestError.failed }
        func handle(_ i:Int,_ step:Double) -> Vec2 {
            let p=points[i]
            let a=i==0 ? p*2-points[1] : points[i-1]
            let b=i==points.count-1 ? p*2-points[i-1] : points[i+1]
            let u=sqrt(a.distance(to:p)),v=sqrt(b.distance(to:p))
            let slope=(p-a)/u-(b-a)/(u+v)+(b-p)/v
            return p+slope*(step/3)
        }
        var peak=0.0
        for i in 0..<(points.count-1) {
            let h=sqrt(points[i].distance(to:points[i+1]))
            let a=edges[i],b=edges[edges.count-i-1]
            let p=(a[0]+b[1])/2,q=(a[1]+b[0])/2
            peak=max(peak,p.distance(to:handle(i,h)),q.distance(to:handle(i+1,-h)))
        }
        guard peak<0.00072 else { throw FilmRequestError.failed }
        return peak
    }

    /// Recover the pressure from points on the two ink edges. For a
    /// partial K, evaluate the unsplit polynomial at the model's three
    /// parameters without using the editor's subdivision.
    private static func checkReink(_ words:[Substring],_ stroke:DirectorPencil.Stroke,_ path:String) throws {
        guard let marker=words.firstIndex(of:"W"),marker==3 || marker==5,let first=stroke.spine.first,
              let commands=DirectorPart("",0,0,path).art.shapes.first?.commands else { throw FilmRequestError.failed }
        let widths=words.dropFirst(marker+1).compactMap { Double($0) }
        let points=commands.compactMap(\.endPoint)
        let n=stroke.spine.count+1
        if marker==3,widths.count==n,points.count==2*n-(widths.last==0 ? 1 : 0) {
            let knots=[first.from]+stroke.spine.map(\.to)
            _=try checkSpine(knots,path:path)
            for i in knots.indices {
                let p=points[i],q=points[points.count-1-i]
                guard ((p+q)*0.5).distance(to:knots[i])<0.0016,
                      abs(p.distance(to:q)-widths[i])<0.0016 else { throw FilmRequestError.failed }
            }
        } else {
            let low=marker==3 ? 0 : (Double(words[3]) ?? -100)/100
            let high=marker==3 ? 1 : (Double(words[4]) ?? -100)/100
            guard stroke.spine.count==1,widths.count==3,low>=0,low<high,high<=1 else { throw FilmRequestError.failed }
            for (i,t) in [low,(low+high)/2,high].enumerated() {
                let u=1-t,p=first.from,q=first.to,a=first.a
                let centre:Vec2
                if let b=first.b { centre=p*(u*u*u)+a*(3*u*u*t)+b*(3*u*t*t)+q*(t*t*t) }
                else { centre=p*(u*u)+a*(2*u*t)+q*(t*t) }
                let matched=points.contains { v in
                    abs((v-centre).length*2-widths[i])<0.003 &&
                    points.contains { w in ((v+w)*0.5).distance(to:centre)<0.0016 }
                }
                guard matched else { throw FilmRequestError.failed }
            }
        }
        print("Online pencil pressure · \(widths.count) registered widths · cropped \(marker==5)")
    }

    private static func verifiedCell(_ requested:Substring,_ paper:DirectorPencil.Sheet) throws -> Int {
        let approved=requested.first=="G"
        guard let n=Int(requested.dropFirst(approved ? 1 : 0)),paper.cells.indices.contains(n),
              requested==(approved ? "G" : "")+String(n),
              approved==paper.cells[n].edges.contains(where:{ $0.shape<0 }) else { throw FilmRequestError.failed }
        return n
    }

    private static func checkCell(_ words:[Substring],_ path:String,_ paper:DirectorPencil.Sheet) throws {
        let bad=FilmRequestError.failed
        var edges=[BucketCurve](),used=Set<Int>()
        for value in words.dropFirst(2) {
            let id=try verifiedCell(value,paper)
            guard used.insert(id).inserted else { throw bad }
            edges+=paper.cells[id].edges
        }
        guard (1...6).contains(used.count),let shape=DirectorPart("",0,0,path).art.shapes.first,
              case .move(let first)?=shape.commands.first,case .close?=shape.commands.last else { throw bad }
        var here=first,gaps=0
        for cmd in shape.commands.dropFirst().dropLast() {
            let points:[Vec2]
            switch cmd {
            case .line(let p): points=[here,p];gaps+=1
            case .quad(let c,let p): points=[here,c,p]
            case .cubic(let a,let b,let p): points=[here,a,b,p]
            default: throw bad
            }
            guard let j=edges.firstIndex(where:{ edge in
                let issued=[edge.a]+edge.handles+[edge.b]
                return issued.count==points.count && zip(issued,points).allSatisfy { $0.distance(to:$1)<0.00072 }
            }) else { throw bad }
            edges.remove(at:j)
            here=points[points.count-1]
        }
        guard here==first else { throw bad }
        let shared=edges.count/2
        while let last=edges.popLast() {
            guard let other=edges.firstIndex(where:{
                $0.a==last.b && $0.b==last.a && $0.handles.elementsEqual(last.handles.reversed()) &&
                $0.command==last.command && $0.shape==last.shape
            }) else { throw bad }
            edges.remove(at:other)
        }
        print("Online cell fill · \(used.count) regions · \(shape.commands.count-2-gaps) perimeter arcs · \(gaps) approved gap joins · \(shared) shared arcs removed")
    }

    /// Measure the actual two rails using the support function of the
    /// requested ellipse. This works in paper space, independently of the
    /// compiler's inverse transform and adaptive curve subdivision.
    private static func checkNib(_ words:[Substring],raw:String,medium:DirectorInk) throws {
        let bad=FilmRequestError.failed
        guard words.count>=6,let degrees=Double(words[2]),let ratio=Double(words[3]),
              (20...100).contains(ratio) else { throw bad }
        let angle=degrees*Double.pi/180,short=ratio/100
        let major=Vec2(cos(angle),sin(angle)),minor=major.perpendicular
        let profile:[Substring]
        if words[4]=="PEN" {
            guard words.count==6,let paper=DirectorPencil.current,let index=Int(words[5]),
                  paper.source.lines.indices.contains(index) else { throw bad }
            profile=try pressureTerms(paper.source.lines[index])
        } else { profile=try pressureTerms(([words[0]]+words.dropFirst(4)).joined(separator:" ")) }
        let row=try DirectorInk.pressureColumns(profile)
        let values=row.dropFirst(2).compactMap { Double($0) }
        guard values.count+2==row.count else { throw bad }
        let line=try medium.resolve(raw,over:[],magnification:8)
        guard let shape=DirectorPart("",0,0,line).art.shapes.first else { throw bad }
        var nodes=[Vec2](),arcs=[[Vec2]]()
        for command in shape.commands {
            switch command {
            case let .move(p): nodes.append(p)
            case let .cubic(a,b,p): nodes.append(p);arcs.append([a,b,p])
            case .close: break
            default: throw bad
            }
        }
        let points,derivatives:[Vec2],diameters:[Double]
        if row[1]=="K" {
            guard [9,11].contains(values.count) else { throw bad }
            let a=Vec2(values[0],values[1]),b=Vec2(values[2],values[3]),c=Vec2(values[4],values[5])
            if values.count==9 {
                points=[a,(a+b*2+c)/4,c]
                derivatives=[b-a,c-a,c-b]
            } else {
                let d=Vec2(values[6],values[7])
                points=[a,(a+b*3+c*3+d)/8,d]
                derivatives=[b-a,b-a+(c-b)*2+(d-c),d-c]
            }
            diameters=Array(values.suffix(3))
        } else {
            guard row[1]=="T",values.count>=6,values.count%3==0 else { throw bad }
            let knots=stride(from:0,to:values.count,by:3).map { Vec2(values[$0],values[$0+1]) }
            points=knots
            diameters=stride(from:2,to:values.count,by:3).map { values[$0] }
            derivatives=knots.indices.map { i in
                let p=knots[i]
                let a=i==0 ? p*2-knots[1] : knots[i-1]
                let b=i==knots.count-1 ? p*2-knots[i-1] : knots[i+1]
                let u=sqrt(a.distance(to:p)),v=sqrt(b.distance(to:p))
                return (p-a)/u-(b-a)/(u+v)+(b-p)/v
            }
        }
        let last=points.count-1
        let begin=diameters[0]>0 ? 2 : 0,end=diameters[last]>0 ? 2 : 0
        let length=arcs.count-begin-end,sections=length/2
        guard nodes.count==arcs.count+1,sections>0,length==2*sections,
              row[1]=="K" || sections==last else { throw bad }
        for i in points.indices {
            let tangent=derivatives[i].normalized,normal=tangent.perpendicular,r=diameters[i]*0.5
            let x=normal.dot(major),y=normal.dot(minor)
            let support=(major*x+minor*(short*short*y))*(r/sqrt(x*x+y*y*short*short))
            for edge in [points[i]+support,points[i]-support] {
                guard nodes.contains(where:{ $0.distance(to:edge)<0.0016 }) else { throw bad }
            }
            if r>0,i==0 || i==last {
                // Check the outward half, its extremity and both joins,
                // including when the opposite end has zero pressure.
                let first=i==0 ? arcs.count-2 : sections
                guard arcs.indices.contains(first),arcs.indices.contains(first+1) else { throw bad }
                let u=tangent.dot(major),v=tangent.dot(minor)/short
                let front=tangent*((i==0 ? -r : r)/sqrt(u*u+v*v))
                let tip=points[i]+front,offset=i==0 ? support*(-1) : support
                let k=0.5522847498307936
                let actual=[nodes[first]]+arcs[first]+arcs[first+1]
                let start=points[i]+offset,finish=points[i]-offset
                let wanted=[start,start+front*k,tip+offset*k,tip,tip-offset*k,finish+front*k,finish]
                guard zip(actual,wanted).allSatisfy({ $0.distance(to:$1)<0.007 }) else { throw bad }
            }
        }
        print("Online nib · \(profile[1]) · \(points.count) verified pressure stations · \((begin+end)/2) elliptic caps")
    }

    private static func loopIndices(_ terms:[Substring]) throws -> [Int] {
        var index=2,result=[Int]()
        while index<terms.count-1 {
            if terms[index]=="C" { index+=5;continue }
            if terms[index]=="Q" { index+=3;continue }
            let fields=terms[index].dropFirst(terms[index].first=="~" ? 1 : 0).split(separator:":",omittingEmptySubsequences:false)
            guard fields.count==1 || fields.count==3,let id=Int(fields[0]) else { throw FilmRequestError.failed }
            if fields.count==3 {
                guard let a=Double(fields[1]),let b=Double(fields[2]),a>=0,b>a,b<=100 else { throw FilmRequestError.failed }
            }
            result.append(id)
            index+=1
        }
        guard index==terms.count-1,terms.last=="Z",(1...8).contains(result.count) else { throw FilmRequestError.failed }
        return result
    }

    /// Parse the rendered shape as segments. Every old handle and every
    /// newly submitted connector must land at its exact position.
    private static func checkLoop(_ words:[Substring],_ path:String,_ paper:DirectorPencil.Sheet) throws {
        let ids=try loopIndices(words)
        let tokens=path.split(separator:" ")
        let bad=FilmRequestError.failed
        var next=1
        func read(_ op:Substring,_ points:[Vec2]) throws {
            guard next<tokens.count,tokens[next]==op else { throw bad }
            next+=1
            for p in points {
                guard next+1<tokens.count,let x=Double(tokens[next]),let y=Double(tokens[next+1]),
                      Vec2(x,y).distance(to:p)<0.0008 else { throw bad }
                next+=2
            }
        }
        var last:Vec2?,start:Vec2?,cursor=2,segments=0,joins=0
        for i in 0...ids.count {
            var controls=[Vec2]()
            if words[cursor]=="Q" || words[cursor]=="C" {
                let n=words[cursor]=="C" ? 2 : 1
                cursor+=1
                for _ in 0..<n {
                    guard cursor+1<words.count,let x=Double(words[cursor]),let y=Double(words[cursor+1]) else { throw bad }
                    controls.append(.init(x,y))
                    cursor+=2
                }
            }
            let closing=i==ids.count
            let id=closing ? ids[0] : ids[i]
            guard paper.strokes.indices.contains(id),cursor<words.count else { throw bad }
            let reverse=words[cursor].first=="~"
            var curves=paper.strokes[id].spine.map { [$0.from,$0.a]+[$0.b].compactMap { $0 }+[$0.to] }
            if !closing,words[cursor].contains(":") {
                let range=words[cursor].split(separator:":")
                guard range.count==3,let a=Double(range[1]),let b=Double(range[2]) else { throw bad }
                let n=Double(curves.count)
                var spans=[[Vec2]]()
                for (k,source) in curves.enumerated() {
                    let u=max(0,a*n/100-Double(k)),v=min(1,b*n/100-Double(k))
                    if u>=v { continue }
                    // Reconstruct subcurve handles from endpoint jets.
                    // The encoder uses two de Casteljau cuts instead.
                    func ends(_ t:Double) -> (Vec2,Vec2) {
                        let s=1-t
                        let p=source[0]*s+source[1]*t,q=source[1]*s+source[2]*t
                        var left=p,right=q
                        if source.count==4 {
                            let r=source[2]*s+source[3]*t
                            left=p*s+q*t
                            right=q*s+r*t
                        }
                        return (left*s+right*t,(right-left)*(v-u))
                    }
                    let (p,d)=ends(u),(q,e)=ends(v)
                    spans.append(source.count==4 ? [p,p+d,q-e,q] : [p,p+d,q])
                }
                curves=spans
                print("Online colour edge · pen \(id) · \(a)…\(b) · \(curves.count) spans · reverse \(reverse)")
            }
            if reverse { curves=curves.reversed().map { Array($0.reversed()) } }
            guard let landing=closing ? start : curves.first?.first else { throw bad }
            if let last {
                if !controls.isEmpty {
                    try read(controls.count==2 ? "C" : "Q",controls+[landing])
                    joins+=1
                } else if closing ? segments==1 : last.distance(to:landing)>0.0005 {
                    try read("L",[landing])
                }
            } else {
                try read("M",[landing])
                start=landing
            }
            if closing { break }
            for curve in curves {
                try read(curve.count==4 ? "C" : "Q",Array(curve.dropFirst()))
                segments+=1
                last=curve.last
            }
            cursor+=1
        }
        guard next==tokens.count-1,tokens.last=="Z" else { throw bad }
        if joins>0 { print("Online curved loop · \(segments) pencil segments · \(joins) explicit connectors") }
    }

    private static func checkBezierInk(_ commands:[String],medium:DirectorInk) throws {
        var count=0,quadratic=0,peak=0.0
        var separated=0,stations=0,maxDiameterError=0.0,maxCentreError=0.0
        for raw in commands {
            let words=try pressureTerms(raw)
            guard words.count>=2 else { continue }
            if words[1]=="A" {
                let v=words.dropFirst(2).compactMap { Double($0) }
                let path=try medium.resolve(raw,over:[],magnification:8)
                guard v.count==6,let shape=DirectorPart("",0,0,path).art.shapes.first,
                      shape.commands.count==4,case .move(let p)=shape.commands[0],
                      case .cubic(let a,let b,let q)=shape.commands[1],
                      case .cubic(let c,let d,let r)=shape.commands[2],p==r,
                      p.distance(to:Vec2(v[0],v[1]))<0.00072,q.distance(to:Vec2(v[2],v[3]))<0.00072 else {
                    throw FilmRequestError.failed
                }
                let mid=p.lerp(q,0.5)
                let upper=(p+q+(a+b)*3)/8,lower=(p+q+(c+d)*3)/8
                guard upper.distance(to:mid-Vec2(0,v[4]))<0.0011,lower.distance(to:mid+Vec2(0,v[5]))<0.0011 else {
                    throw FilmRequestError.failed
                }
                if v[2]-v[0]<4 || min(v[4],v[5])<1 {
                    print("Online precision lens · both ends and both measured heights match the issued stroke")
                }
                continue
            }
            if words[1]=="NIB" {
                try checkNib(words,raw:raw,medium:medium)
                continue
            }
            if words[1]=="AT" {
                guard words.count>=5,let source=DirectorPencil.current,source.board.medium==medium,
                      let id=Int(words[2]),source.localFields.indices.contains(id) else { throw FilmRequestError.failed }
                var terms=words
                if terms[0].hasPrefix("#") { terms[0]=terms[0].dropFirst() }
                let resolved=try source.fieldCommand(terms)
                try checkField(source.localFields[id].field,raw:[terms[0]]+terms.dropFirst(3),landed:resolved)
                guard try medium.compile(raw)==medium.compile(resolved) else { throw FilmRequestError.failed }
                try checkBezierInk([resolved],medium:medium)
                print("Online pressure field · \(source.board.target) · \(id) · local \(words[3]) reproduces issued path")
                continue
            }
            if words[1]=="PEN" || words[1]=="LOOP" || words[1]=="CELL" {
                guard let sheet=DirectorPencil.current,medium==sheet.board.medium else { throw FilmRequestError.failed }
                let path=try medium.compile(raw)
                guard path.prefix(6)==words[0].suffix(6),medium.coordinates(path,withinCanvas:!sheet.board.head) != nil else {
                    throw FilmRequestError.failed
                }
                if words[1]=="CELL" {
                    try checkCell(words,path,sheet)
                } else if words[1]=="PEN" {
                    guard words.count>=3,let id=Int(words[2]),sheet.strokes.indices.contains(id) else {
                        throw FilmRequestError.failed
                    }
                    if words.count>3 { try checkReink(words,sheet.strokes[id],path) }
                    else if path.dropFirst(6) != sheet.strokes[id].paint.dropFirst(6) { throw FilmRequestError.failed }
                } else {
                    try checkLoop(words,path,sheet)
                }
                print("Online pencil transfer · \(sheet.board.target) · \(words[1]) · registered")
            }
            if words[1]=="N" {
                try checkKnots(words,medium.compile(raw))
                continue
            }
            if words[1]=="T",let marker=words.firstIndex(of:"W") {
                // Independently recover both ink edges at each submitted
                // knot. Check the measured centre and full chord width.
                var coords=words[2..<marker].compactMap { Double($0) }
                let widths=words.dropFirst(marker+1).compactMap { Double($0) }
                let inputPoints=coords.count/2
                guard (2...12).contains(inputPoints),coords.count==inputPoints*2,
                      marker==2+inputPoints*2,marker+1+widths.count==words.count else { throw FilmRequestError.failed }
                if inputPoints==2,widths.count==3 {
                    let x=((coords[0]+coords[2])*500).rounded()/1000
                    let y=((coords[1]+coords[3])*500).rounded()/1000
                    coords.insert(contentsOf:[x,y],at:2)
                    print("Online midpoint pressure · two endpoints · three widths")
                }
                let n=coords.count/2
                guard widths.count==1 || widths.count==n else { throw FilmRequestError.failed }
                let path=try medium.resolve(raw,over:[],magnification:8)
                let knots=(0..<n).map { Vec2(coords[2*$0],coords[2*$0+1]) }
                maxCentreError=max(maxCentreError,try checkSpine(knots,path:path))
                let tokens=path.split(separator:" ")
                var vertices=[Vec2](),index=1
                while index<tokens.count-1 {
                    let size=tokens[index]=="C" ? 6 : 2
                    guard index+size<tokens.count,let x=Double(tokens[index+size-1]),
                          let y=Double(tokens[index+size]) else { throw FilmRequestError.failed }
                    vertices.append(Vec2(x,y))
                    index+=size+1
                }
                guard vertices.count==2*n-(widths.last==0 ? 1 : 0) else { throw FilmRequestError.failed }
                for i in 0..<n {
                    let a=vertices[i],b=vertices[vertices.count-i-1]
                    let center=Vec2(coords[2*i],coords[2*i+1])
                    let error=abs(a.distance(to:b)-widths[widths.count==1 ? 0 : i])
                    guard (a+b).distance(to:center*2)<0.0016,error<0.0016 else { throw FilmRequestError.failed }
                    maxDiameterError=max(maxDiameterError,error)
                }
                separated+=1
                stations+=n
                continue
            }
            guard words[1]=="K" else { continue }
            var v=words.dropFirst(2).compactMap { Double($0) }
            if let marker=words.firstIndex(of:"W") {
                guard marker==8 || marker==10,words.count==v.count+3 else { throw FilmRequestError.failed }
                if marker+2==words.count,let width=v.last { v+=[width,width] }
                else if marker+4 != words.count { throw FilmRequestError.failed }
            } else if v.count+2 != words.count { throw FilmRequestError.failed }
            guard [9,11].contains(v.count) else { throw FilmRequestError.failed }
            let tokens=try medium.resolve(raw,over:[],magnification:8).split(separator:" ")
            guard tokens.count>6,tokens[1]=="M",tokens.last=="Z" else { throw FilmRequestError.failed }
            let a=Vec2(v[0],v[1]),b=Vec2(v[2],v[3]),c=Vec2(v[4],v[5])
            let centres,tangent:[Vec2]
            if v.count==9 {
                quadratic+=1
                centres=[a,(a+b*2+c)/4,c]
                tangent=[b-a,c-a,c-b]
            } else {
                let d=Vec2(v[6],v[7])
                centres=[a,(a+b*3+c*3+d)/8,d]
                tangent=[b-a,b-a+(c-b)*2+(d-c),d-c]
            }
            var nodes=[Vec2](),j=1
            while j<tokens.count-1 {
                let n=tokens[j]=="C" ? 6 : 2
                guard j+n<tokens.count,let x=Double(tokens[j+n-1]),let y=Double(tokens[j+n]) else {
                    throw FilmRequestError.failed
                }
                nodes.append(Vec2(x,y))
                j+=n+1
            }
            for i in 0..<3 {
                for sign in [-0.5,0.5] {
                    let edge=centres[i]+tangent[i].normalized.perpendicular*(v[v.count-3+i]*sign)
                    guard let deviation=nodes.map({ $0.distance(to:edge) }).min(),deviation<0.001 else {
                        throw FilmRequestError.failed
                    }
                    peak=max(peak,deviation)
                }
            }
            count+=1
        }
        if separated>0 {
            print("Online line width · \(separated) strokes · \(stations) pairs · max diameter error \(maxDiameterError)")
            print("Online line centre · \(2*(stations-separated)) cubic handles · max drift \(maxCentreError)")
        }
        if count>0 { print("Online pressure ink · \(quadratic) quadratic · \(count-quadratic) cubic · \(count*6) pressure endpoints · max error \(peak)") }
    }

    // Reconstruct the model's field-level revisions independently
    // against the submitted version. Check omissions in original order.
    private static func revisedRuns(_ source:[DirectorFinish.Run],changes:[[String:Any]],
                                    permitted:Set<Int>?=nil) throws -> [DirectorFinish.Run] {
        let ids=changes.compactMap { $0["run"] as? Int }
        guard ids.count==changes.count,(1...12).contains(ids.count),Set(ids).count==ids.count,
              ids.allSatisfy(source.indices.contains),permitted==nil || Set(ids)==permitted else { throw FilmRequestError.failed }
        var result=[DirectorFinish.Run]()
        for (i,original) in source.enumerated() {
            guard let offset=ids.firstIndex(of:i) else { result.append(original);continue }
            let row=changes[offset]
            if Set(row.keys)==["run","omit"],row["omit"] as? Bool==true { continue }
            if Set(row.keys)==["run","keep"],row["keep"] as? Bool==true { result.append(original);continue }
            guard Set(row.keys)==["run","set"],let values=row["set"] as? [String:Any],!values.isEmpty,
                  let old=try JSONSerialization.jsonObject(with:JSONEncoder().encode(original)) as? [String:Any] else {
                throw FilmRequestError.failed
            }
            let new=old.merging(values) { _,b in b }
            let bytes=try JSONSerialization.data(withJSONObject:new)
            let proposal=try JSONDecoder().decode(DirectorFinish.Run.self,from:bytes)
            guard proposal != original,
                  let actual=try JSONSerialization.jsonObject(with:JSONEncoder().encode(proposal)) as? [String:Any],
                  try JSONSerialization.data(withJSONObject:actual,options:.sortedKeys) ==
                      JSONSerialization.data(withJSONObject:new.filter { !($0.value is NSNull) },options:.sortedKeys) else {
                throw FilmRequestError.failed
            }
            result.append(proposal)
        }
        guard !result.isEmpty else { throw FilmRequestError.failed }
        return result
    }
    func checkRevisionBatch(_ doc:Data,prior:DirectorFinish,final:DirectorFinish,issues:[DirectorFinish.RunFault]) throws {
        guard let raw=try JSONSerialization.jsonObject(with:doc) as? [String:Any],Set(raw.keys)==["revisions"],
              let edits=raw["revisions"] as? [[String:Any]] else { throw FilmRequestError.failed }
        let retained=edits.filter { $0["keep"] != nil }.compactMap { $0["run"] as? Int }
        let choices=Set(issues.filter(\.choice).map(\.run))
        guard Set(retained).isSubset(of:choices) else { throw FilmRequestError.failed }
        if !choices.isEmpty { print("Online artist assessment · \(choices.count) reviewed · \(retained.count) expressly kept") }
        var witness=prior
        witness.runs=try Self.revisedRuns(prior.runs,changes:edits,permitted:Set(issues.map(\.run)))
        guard witness==final else { throw FilmRequestError.failed }
        print("Online finish batch · \(edits.count) targeted · \(prior.runs.count-final.runs.count) withdrawn · \(prior.runs.count-edits.count) locked")
    }
    func confirmPass(_ doc:Data,extra:DirectorFinish,receipts:[Data],removed:[Int]=[],restoring:Bool=false) throws {
        guard (doc==passBytes || !removed.isEmpty || restoring),receipts.last==doc,(1...6).contains(receipts.count),let source=receipts.first else {
            throw FilmRequestError.failed
        }
        var cursor=0
        for actual in passHistory where cursor<receipts.count {
            if actual==receipts[cursor] { cursor+=1 }
        }
        guard cursor==receipts.count else { throw FilmRequestError.failed }
        var recorded=try JSONDecoder().decode(DirectorFinish.self,from:source)
        for data in receipts.dropFirst() {
            guard let object=try JSONSerialization.jsonObject(with:data) as? [String:Any] else {
                throw FilmRequestError.failed
            }
            if Set(object.keys)==["changes"],let rows=object["changes"] as? [[String:Any]] {
                let data=try JSONSerialization.data(withJSONObject:rows)
                let updates=try JSONDecoder().decode([DirectorFinish.Change].self,from:data)
                guard var changes=recorded.changes,!updates.isEmpty,Set(updates.map(\.on)).count==updates.count else {
                    throw FilmRequestError.failed
                }
                for edit in updates {
                    guard let i=changes.firstIndex(where:{ $0.on==edit.on }),changes[i] != edit else { throw FilmRequestError.failed }
                    changes[i]=edit
                }
                recorded.changes=changes
                print("Online finish retiming · \(updates.count) changes · \(recorded.runs.count) painted groups retained")
                continue
            }
            if Set(object.keys)==["tone"] {
                let packet=try JSONDecoder().decode([String:DirectorFinish.Tone].self,from:data)
                guard let item=packet["tone"] else { throw FilmRequestError.failed }
                var ranges=recorded.tones ?? []
                if let i=ranges.firstIndex(where:{ $0.on==item.on && $0.first==item.first && $0.count==item.count }) {
                    guard ranges[i] != item else { throw FilmRequestError.failed }
                    ranges[i]=item
                } else {
                    guard ranges.count<16 else { throw FilmRequestError.failed }
                    ranges.append(item)
                }
                recorded.tones=ranges
                print("Online surface revision · first \(item.first) count \(item.count) · \(recorded.runs.count) groups retained")
                continue
            }
            if Set(object.keys)==["tones"],let edits=object["tones"] as? [[String:Any]] {
                let bytes=try JSONSerialization.data(withJSONObject:edits)
                let ranges=try JSONDecoder().decode([DirectorFinish.Tone].self,from:bytes)
                guard let old=recorded.tones,old != ranges,ranges.count<=16 else { throw FilmRequestError.failed }
                recorded.tones=ranges
                print("Online gradient revision · \(old.count) to \(ranges.count) · \(recorded.runs.count) groups retained")
                continue
            }
            if Set(object.keys)==["revisions"],let edits=object["revisions"] as? [[String:Any]] {
                recorded.runs=try Self.revisedRuns(recorded.runs,changes:edits)
                continue
            }
            if Set(object.keys)==["run","omit"],let i=object["run"] as? Int,
               recorded.runs.count>1,recorded.runs.indices.contains(i),object["omit"] as? Bool==true {
                recorded.runs.remove(at:i)
                print("Online finish withdrawal · artist removed run \(i) · \(recorded.runs.count) groups retained")
                continue
            }
            if Set(object.keys)==["run","paint"],let i=object["run"] as? Int,recorded.runs.indices.contains(i),
               let paint=object["paint"] as? [String:Any] {
                let bytes=try JSONSerialization.data(withJSONObject:paint)
                let fresh=try JSONDecoder().decode(DirectorFinish.Run.self,from:bytes)
                guard (1...24).contains(fresh.paths.count),fresh != recorded.runs[i] else { throw FilmRequestError.failed }
                recorded.runs[i]=fresh
                print("Online finish group · run \(i) · \(fresh.paths.count) marks · \(recorded.runs.count-1) other runs retained")
                continue
            }
            guard Set(object.keys)==["fixes"],let patches=object["fixes"] as? [[String:Any]],
                  (1...32).contains(patches.count) else { throw FilmRequestError.failed }
            var changed=Set<[Int]>()
            for patch in patches {
                guard let i=patch["run"] as? Int,let j=patch["row"] as? Int,let value=patch["stroke"] as? String,
                      recorded.runs.indices.contains(i),recorded.runs[i].paths.indices.contains(j),
                      changed.insert([i,j]).inserted,recorded.runs[i].paths[j] != value else { throw FilmRequestError.failed }
                if value=="DROP" {
                    let run=recorded.runs[i]
                    guard run.on=="头",run.quad==nil,run.toward==nil,run.at==nil,run.brush==nil,
                          run.prints==nil,run.offsets?.isEmpty != false else { throw FilmRequestError.failed }
                }
                recorded.runs[i].paths[j]=value
            }
            let deleted=patches.filter { $0["stroke"] as? String=="DROP" }.count
            if deleted>0 {
                let old=recorded.runs.reduce(0) { $0+$1.paths.count }
                for i in recorded.runs.indices { recorded.runs[i].paths.removeAll { $0=="DROP" } }
                recorded.runs.removeAll { $0.paths.isEmpty }
                let kept=recorded.runs.reduce(0) { $0+$1.paths.count }
                guard !recorded.runs.isEmpty,old==kept+deleted else { throw FilmRequestError.failed }
                print("Online finish withdrawal · \(deleted) explicit static duplicate drops · \(kept) other marks")
            }
            print("Online finish redraw · \(patches.count) corrected strokes · original bindings and all other paths retained")
        }
        if restoring {
            guard removed.isEmpty,receipts.count==1 else { throw FilmRequestError.failed }
            print("Online finish recovery · prior valid edit verified from live history")
        }
        if !removed.isEmpty {
            guard recorded.independent==true,Set(removed).count==removed.count,
                  removed.allSatisfy(recorded.runs.indices.contains),removed.count<recorded.runs.count else { throw FilmRequestError.failed }
            for i in removed.sorted(by:>) { recorded.runs.remove(at:i) }
            print("Online independent finish · signed permission · \(recorded.runs.count) retained · \(removed) failed")
        }
        guard recorded==extra else { throw FilmRequestError.failed }
        passHistory.removeAll()
        passBytes=nil
        approvedPass=extra
    }

    // Read the flat archive independently of the surface writer, using
    // only the submitted indices. Check every index on both hinge faces.
    private func objectRows(_ proof:DirectorInk.Proof,names:[String]) throws -> [[String]] {
        guard proof.rows.count==1,let flat=proof.rows.first,!flat.isEmpty else { throw FilmRequestError.failed }
        var which=["body"],cuts=[0]
        if let lid=proof.lid {
            cuts+=[lid.wall,lid.inside,lid.cover]
            which+=["wall","inside","cover"]
            if let end=lid.fixed {
                guard end<=flat.count else { throw FilmRequestError.failed }
                if end<flat.count { cuts.append(end);which.append("fixed") }
            }
        }
        cuts.append(flat.count)
        guard names==which,zip(cuts,cuts.dropFirst()).allSatisfy({ $0<$1 }) else { throw FilmRequestError.failed }
        return zip(cuts,cuts.dropFirst()).map { a,b in Array(flat[a..<b]) }
    }

    func checkAddition(_ canvas:DirectorFinish.Canvas,base:DirectorInk.Proof,final:DirectorInk.Proof) throws {
        guard let issued=approvedPass,base.medium==canvas.ink,final.medium==base.medium,
              base.partNames==final.partNames,Self.placedContacts(base)==Self.placedContacts(final),
              accepted[canvas.ink]?.contains(where:{ $0.partNames==base.partNames && $0.contacts==base.contacts && $0.rows==base.rows })==true else { throw FilmRequestError.failed }
        approvedPass=nil
        var rows=base.rows.map { layer in layer.map { base.registration?.path($0) ?? $0 } }
        var finalRows=final.rows
        if canvas.ink == .prop {
            let names=canvas.layers.map(\.name)
            if let colors=base.washes.first ?? nil {
                guard base.lid==nil,names.count==1,canvas.layers[0].lockedPigment==colors,
                      let painted=final.washes.first ?? nil,painted.starts(with:colors) else {
                    throw FilmRequestError.failed
                }
            }
            rows=try objectRows(base,names:names)
            finalRows=try objectRows(final,names:names)
            guard base.contact==final.contact,base.grasp==final.grasp,base.exposure==final.exposure,base.grips==final.grips,base.lid?.axis==final.lid?.axis,base.lid?.thickness==final.lid?.thickness,
                  base.lid?.minute==final.lid?.minute,base.lid?.hands==final.lid?.hands,
                  (base.lid?.fixed==nil)==(final.lid?.fixed==nil) else { throw FilmRequestError.failed }
        }
        guard rows==canvas.layers.map(\.paths),base.ground.map({ $0?.placed(base.registration) })==final.ground,
              base.mouths.map({ layer in layer.map { base.registration?.path($0) ?? $0 } })==final.mouths,
              base.backing.map({ layer in layer.map { base.registration?.path($0) ?? $0 } })==final.backing else {
            print("Online second pass · changed source")
            throw FilmRequestError.failed
        }
        let computed=try issued.compile(on:canvas)
        if canvas.ink == .character {
            guard base.count<=DirectorDrawing.finishedInkLimit-DirectorDrawing.figureReserve,
                  final.count<=DirectorDrawing.finishedInkLimit,computed.count<=canvas.allowance,
                  canvas.allowance<=64 else { throw FilmRequestError.failed }
            print("Online drawing capacity · \(base.count) current · \(canvas.allowance) available · \(computed.count) issued · \(final.count) final")
        }
        // A split or flat native nib has its own strand topology. It
        // cannot be checked as if it were a single circular ribbon.
        let round=issued.runs.filter { $0.brush==nil || $0.brush?.tip == .soft }
        try Self.checkBezierInk(round.flatMap(\.paths),medium:canvas.ink)
        for run in issued.runs {
            guard let layer=computed.canvas.layers.first(where:{ $0.name==run.on }) else { throw FilmRequestError.failed }
            try Self.checkFills(run.paths,medium:canvas.ink,plates:layer.paths)
        }
        if canvas.ink == .prop {
            var flat=[DirectorFinish.Band](),before=0
            for i in finalRows.indices {
                for band in computed.washes[i] ?? [] {
                    _=try band.indices(finalRows[i].count)
                    flat.append(.init(first:before+band.first,count:band.count,wash:band.wash))
                }
                before+=finalRows[i].count
            }
            guard final.washes==[flat.isEmpty ? nil : flat],final.movement.isEmpty,
                  computed.tracks.allSatisfy({ $0==nil }) else { throw FilmRequestError.failed }
            print("Online object surfaces · \(rows.map(\.count)) to \(finalRows.map(\.count)) · \(flat.count) washes · registration matched")
        } else {
            guard final.washes==computed.washes,final.movement==computed.tracks else { throw FilmRequestError.failed }
        }
        guard finalRows==computed.compiledRows(),final.count==base.count+computed.count,final.registration==nil,
              final.medium != .scenery || (final.inserts==base.inserts && final.gaze==base.gaze &&
                  final.planes==base.planes && final.lights==base.lights && final.landmark==base.landmark) else {
            print("Online second pass · compiled geometry mismatch")
            throw FilmRequestError.failed
        }
        if final.medium == .character {
            guard final.cel.count==canvas.layers.count,base.cel.count==canvas.layers.count,
                  base.cel==canvas.layers.map(\.cel),
                  DirectorDrawing.stageOffset(rows.flatMap { $0 })==DirectorDrawing.stageOffset(final.rows.flatMap { $0 }) else {
                throw FilmRequestError.failed
            }
            for (i,layer) in canvas.layers.enumerated() {
                if let hand=layer.hand {
                    // Re-select from the final recorded rows independently
                    // of the compiler's run/clone/clip branches.
                    let before=layer.before,added=finalRows[i].count-rows[i].count
                    guard layer.name=="近臂",before>=0,added>=0,before<=rows[i].count else {
                        throw FilmRequestError.failed
                    }
                    var delta=Array(finalRows[i][before..<(before+added)])
                    for k in 0..<before where finalRows[i][k] != rows[i][k] {
                        delta.append(finalRows[i][k])
                    }
                    try hand.check(delta,"online")
                    print("Online hand perimeter · \(delta.count) new or replaced distal candidates · \(hand.wrist) to \(hand.palm) · within original outline")
                }
                var cel=base.cel[i]
                if let k=cel?.first,k>=layer.before,k<layer.paths.count {
                    cel?[0]=k+final.rows[i].count-layer.paths.count
                }
                let original=base.movement[i].map { base.registration?.actorTrack($0) ?? $0 }
                let addition=issued.changes?.first(where:{ $0.on==layer.name })?.movement
                guard cel==final.cel[i],original==layer.movement,
                      original==nil || (addition==nil && finalRows[i]==rows[i]),
                      (addition ?? original)==final.movement[i] else {
                    throw FilmRequestError.failed
                }
            }
        }
        if final.medium == .scenery {
            guard final.attachment.count==canvas.layers.count else { throw FilmRequestError.failed }
            for (i,plate) in canvas.layers.enumerated() {
                var next=plate.paths.count,expected=[Int]()
                guard let motion=plate.movement,final.rows[i].count>next else {
                    guard final.attachment[i]==nil else { throw FilmRequestError.failed }
                    continue
                }
                for run in issued.runs where run.on==plate.name {
                    let samples=(run.at?.count).map { $0+2 } ?? 1
                    let nib=try run.brush?.paint(run,using:canvas.ink)
                    let placements=run.prints?.count ?? (1+(run.offsets?.count ?? 0))
                    let size=nib?.rows.count ?? (run.paths.count*samples*placements)
                    guard motion.run==nil || run.follow != nil else { throw FilmRequestError.failed }
                    if motion.run==nil || run.follow==true { expected+=Array(next..<(next+size)) }
                    next+=size
                }
                guard let pinned=final.attachment[i],pinned.base==plate.paths.count,
                      pinned.moving==expected,next==final.rows[i].count else { throw FilmRequestError.failed }
                print("Online paint binding · \(pinned.base) original · \(expected.count) attached · \(next-pinned.base-expected.count) stationary")
            }
        }
        var clips=0,projected=0
        var revisions=0,unchanged=0
        for (i,source) in computed.canvas.layers.enumerated() {
            let old=canvas.layers[i].paths
            guard old.count==source.paths.count else { throw FilmRequestError.failed }
            for (j,path) in old.enumerated() {
                guard let edit=issued.edits?.first(where:{ $0.on==source.name && $0.row==j }) else {
                    guard source.paths[j]==path else { throw FilmRequestError.failed }
                    unchanged+=1
                    continue
                }
                guard j<source.before,let prior=DirectorPart("",0,0,path).art.shapes.first else {
                    throw FilmRequestError.failed
                }
                let expected:String
                if edit.local==true {
                    let b=DirectorInk.paintBox([prior]),unit=max(b.width,b.height)/800
                    guard let local=try canvas.ink.layer([edit.path],magnification:max(1,1/unit)).first else {
                        throw FilmRequestError.failed
                    }
                    let world=DirectorInk.Registration(scale:unit,dx:b.center.x-480*unit,dy:b.center.y-480*unit)
                    expected=world.path(local)
                } else { expected=try canvas.ink.compile(edit.path) }
                guard expected==source.paths[j],finalRows[i][j]==expected else { throw FilmRequestError.failed }
                revisions+=1
            }
            var mark=source.before
            var newSkin=[Int]()
            for run in issued.runs where run.on==source.name {
                let brush=try run.brush?.paint(run,using:canvas.ink)
                let placements=run.prints?.count ?? (1+(run.offsets?.count ?? 0))
                let samples=(run.at?.count).map { $0+2 } ?? 1
                let span=brush?.rows.count ?? (run.paths.count*samples*placements)
                defer { mark+=span }
                if run.prints != nil {
                    guard mark+span<=finalRows[i].count else { throw FilmRequestError.failed }
                    try Self.checkImpressions(run,source:source,pen:canvas.ink,rows:finalRows[i][mark..<(mark+span)])
                }
                if run.onFace==true {
                    guard canvas.ink == .character,source.name=="头",let id=run.clip,
                          id>=0,id<source.before,base.faceMap?.faceSurface.contains(id)==true else {
                        throw FilmRequestError.failed
                    }
                    newSkin.append(contentsOf:mark..<(mark+span))
                }
                if let brush,let request=run.brush {
                    if request.tip == .soft { try Self.checkSoftPressure(run,ink:brush) }
                    else { try Self.checkCurvedNib(run,ink:brush) }
                    let plane=try DirectorFinish.Surface(run.quad,on:source,pen:canvas.ink)
                    var expected=brush.rows
                    if let plane { expected=try expected.map(plane.project) }
                    if let clip=run.clip {
                        guard source.paths.indices.contains(clip),
                              let mask=DirectorPart("",0,0,source.paths[clip]).art.shapes.first else { throw FilmRequestError.failed }
                        expected=try expected.map { try canvas.ink.stencil($0,inside:mask) }
                    }
                    guard mark+span<=finalRows[i].count,
                          Array(finalRows[i][mark..<mark+span])==expected else { throw FilmRequestError.failed }
                    for band in brush.bands {
                        let deposited=DirectorFinish.Band(first:mark+band.first,count:band.count,wash:band.wash)
                        guard computed.washes[i]?.contains(deposited)==true else { throw FilmRequestError.failed }
                    }
                    print("Online native brush · \(request.tip.rawValue) · \(run.paths.count) gestures · \(span) paths · \(brush.bands.count) opacity bands")
                }
                if let surface=try DirectorFinish.Surface(run.quad,on:source,pen:canvas.ink) {
                    guard mark+span<=finalRows[i].count else { throw FilmRequestError.failed }
                    // Independent half-plane test of the resulting painted
                    // curves in world space (including repeated/interpolated
                    // rows), after final decimal serialization and clipping.
                    let corners=surface.corners
                    if let v=run.quad,v.count==7 {
                        let measured=try Self.convergencePlane(v)
                        guard canvas.ink == .scenery,zip(measured,corners).allSatisfy({ $0.0.distance(to:$0.1)<1e-7 }) else {
                            throw FilmRequestError.failed
                        }
                        print("Online authored convergence · \(v[0]) \(v[1]) · \(v[2])% · \(span) contours")
                    }
                    for row in finalRows[i][mark..<(mark+span)] {
                        guard let paint=DirectorPart("",0,0,row).art.shapes.first else { throw FilmRequestError.failed }
                        let ring=LiveCloth.polygon(paint)
                        guard ring.count>=3 else { throw FilmRequestError.failed }
                        for q in corners.indices {
                            let a=corners[q],edge=corners[(q+1)%4]-a
                            guard ring.allSatisfy({ p in
                                let d=p-a
                                return edge.x*d.y-edge.y*d.x >= -edge.length*0.12
                            }) else { throw FilmRequestError.failed }
                        }
                        projected+=1
                    }
                }
                guard let j=run.clip else { continue }
                guard source.paths.indices.contains(j),mark+span<=finalRows[i].count else { throw FilmRequestError.failed }
                let mask=DirectorPart("",0,0,source.paths[j]).art
                let inside=DirectorDrawing.Retouch.paintCoverage(mask,tolerance:canvas.ink == .scenery ? 0.8 : 0.5)
                for row in finalRows[i][mark..<(mark+span)] {
                    guard let paint=DirectorPart("",0,0,row).art.shapes.first,
                          LiveCloth.polygon(paint).allSatisfy(inside) else {
                        print("Online stencil overflow · layer \(i) · source \(j)")
                        throw FilmRequestError.failed
                    }
                    clips+=1
                }
            }
            if canvas.ink == .character,source.name=="头" {
                if let prior=base.faceMap {
                    let n=mark-source.before
                    let ids=prior.faceSurface.map { $0<source.before ? $0 : $0+n }
                    let lips=prior.lips.map { $0<source.before ? $0 : $0+n }
                    guard final.faceMap?.faceSurface==ids+newSkin,final.faceMap?.lips==lips else {
                        throw FilmRequestError.failed
                    }
                    if !newSkin.isEmpty {
                        print("Online skin paint · \(newSkin.count) masked · \(ids.count) original surfaces · \(lips.count) lips reindexed")
                    }
                } else if final.faceMap != nil || !newSkin.isEmpty { throw FilmRequestError.failed }
            }
        }
        if projected>0 { print("Online projected ink · \(projected) contours inside artist-selected planes") }
        if clips>0 { print("Online confined ink · \(clips) marks inside selected paths") }
        guard revisions==(issued.edits?.count ?? 0) else { throw FilmRequestError.failed }
        print("Online contour edits · \(revisions) redrawn · \(unchanged) unchanged")
        let deposited=computed.bands.values.joined().reduce(0){ $0+$1.count }
        let tweened=issued.runs.reduce(0){ $0+($1.at?.count ?? 0)*$1.paths.count }
        print("Online finish operations · \(deposited) glazed · \(tweened) between")
        let edges=issued.runs.flatMap(\.paths).filter { $0.contains(" R ") }.count
        let copies=issued.runs.reduce(0) { $0+($1.offsets?.count ?? 0)*$1.paths.count }
        print("Online second pass · \(canvas.ink.rawValue) · \(base.count)+\(computed.count) paths · \(edges) edges · \(copies) translated · exact response")
        accepted[canvas.ink,default:[]].append(final)
    }
    private var accepted=[DirectorInk:[DirectorInk.Proof]]()

    // Byte match the exact reply and recompile every row in the same order.
    // A record of measurements can never pass the online test.
    func confirm(_ document:Data,proof:DirectorInk.Proof,receipts:[Data]) throws {
        let medium=proof.medium
        guard pending.removeValue(forKey:medium)==(checkedRows[document] ?? document),let first=receipts.first,receipts.last==document,
              (1...(medium == .scenery ? 9 : 17)).contains(receipts.count),medium != .prop || receipts.count<=5,
              let raw=try JSONSerialization.jsonObject(with:first) as? [String:Any],
              raw["layout"]==nil,raw["figure"]==nil,raw["casework"]==nil else { throw FilmRequestError.failed }
        if medium == .scenery,receipts.count>6 {
            // Independently identify each scope from the actual response,
            // including a retarget which GLM chose over changing a stroke.
            var seen=Set<String>()
            for (index,sheet) in receipts.enumerated().dropFirst() {
                guard let unit=try JSONSerialization.jsonObject(with:sheet) as? [String:Any] else { throw FilmRequestError.failed }
                let name:String
                switch unit.keys.sorted() {
                case ["targets"],["layer","row","stroke"]: name="visibility"
                case ["glazes"],["selectLights"]: name="lights"
                case ["strokes"],["tracks"],["paint"],["order"],["landmark","planes"],["layer","paths"]:
                    name=unit.keys.sorted().joined(separator:"+")
                default: throw FilmRequestError.failed
                }
                let fresh=seen.insert(name).inserted
                if index>=6 && !fresh { throw FilmRequestError.failed }
            }
        }
        var groups=medium == .prop ? [raw] : raw["pieces"] as? [[String:Any]] ?? []
        var jointInk=[Int:[String]]()
        var facialInk=[Int:[Int:String]]()
        var eyeMoves=[Int:[Int:[Vec2]]]()
        if medium == .prop {
            if let display=raw["exposure"] as? [String:Any] {
                guard let verified=proof.exposure,display["depth"] as? String==verified.depth,
                      display["shots"] as? [Int]==verified.shots,display["center"] as? [Int]==verified.center,display["conceal"] as? Bool==verified.conceal else {
                    throw FilmRequestError.failed
                }
            } else if proof.exposure != nil { throw FilmRequestError.failed }
            guard (raw["grasp"] as? [Int])==proof.grasp,(raw["grips"] as? [Int])==proof.grips,(raw["contact"] as? [[Int]])==proof.contact else { throw FilmRequestError.failed }
        }
        if medium == .prop,let binding=raw["lid"] as? [String:Any] {
            guard let lid=proof.lid,lid.axis==binding["axis"] as? [Int],
                  lid.thickness==binding["thickness"] as? Int,
                  lid.minute==(binding["minute"] as? Int),lid.hands==(binding["hands"] as? [Int]),
                  var all=raw["paths"] as? [String] else { throw FilmRequestError.failed }
            if lid.axis.count==2 {
                let lines=try medium.layer(all)
                guard let first=lines.first,let shape=DirectorPart("",0,0,first).art.shapes.first else { throw FilmRequestError.failed }
                let direction=Vec2(Double(lid.axis[0]),Double(lid.axis[1])).normalized
                let polygon=LiveCloth.polygon(shape)
                let prop=DirectorPropDrawing(paths:proof.rows[0],lid:lid)
                let rig=try prop.mechanism()
                let at=rig.hinge.dot(direction)
                guard !polygon.isEmpty,polygon.allSatisfy({ $0.dot(direction)<=at+0.011 }),
                      polygon.contains(where:{ abs($0.dot(direction)-at)<0.011 }),
                      direction.dot(rig.normal)<(-0.999) else { throw FilmRequestError.failed }
                print("Online hinge contact · \(polygon.count) contour samples inside authored axis")
            }
            if binding["wall"] is [Any] {
                let order=[("wall",lid.wall),("inside",lid.inside),("cover",lid.cover),("fixed",lid.fixed ?? proof.count)]
                for (key,start) in order {
                    guard start==all.count else { throw FilmRequestError.failed }
                    if key=="fixed" && lid.fixed==nil { continue }
                    guard let section=binding[key] as? [String],!section.isEmpty else { throw FilmRequestError.failed }
                    all+=section
                }
                groups[0]["paths"]=all
                print("Online surface groups · \(lid.wall) base · \(lid.inside-lid.wall) edge · \(lid.cover-lid.inside) inner · \((lid.fixed ?? all.count)-lid.cover) cover")
            } else {
                let bytes=try JSONSerialization.data(withJSONObject:binding)
                guard try JSONDecoder().decode(DirectorPropDrawing.Lid.self,from:bytes)==lid else { throw FilmRequestError.failed }
            }
        } else if proof.lid != nil { throw FilmRequestError.failed }
        var subject=raw["landmark"] as? String ?? groups.first(where:{ $0["landmark"] as? Bool == true })?["name"] as? String
        var mouthSource=raw
        var index=0
        for sheet in recentSheets where index<receipts.count {
            let target=receipts[index]
            if sheet==(checkedRows[target] ?? target) { index+=1 }
        }
        checkedRows.removeAll()
        addressedRows.removeAll()
        recentSheets.removeAll()
        guard index==receipts.count else { throw FilmRequestError.failed }
        if medium == .prop,receipts.count>1 {
            // Reconstruct the response sequence from raw payloads. Re-use
            // only the first sheet's geometry, contacts and exposure.
            guard proof.lid==nil,groups.count==1,let paths=raw["paths"] as? [String] else { throw FilmRequestError.failed }
            for data in receipts.dropFirst() {
                guard let change=try JSONSerialization.jsonObject(with:data) as? [String:Any],
                      Set(change.keys)==["shading"],let rows=change["shading"] as? [[String:Any]],
                      (1...8).contains(rows.count) else { throw FilmRequestError.failed }
                for row in rows {
                    guard Set(row.keys)==["first","count","wash"],let paint=row["wash"] as? [String:Any],
                          Set(paint.keys).isSubset(of:["to","angle","radial","via","peak","ramp","alpha","end"]) else {
                        throw FilmRequestError.failed
                    }
                }
                groups[0]["shading"]=rows
            }
            print("Online object shading receipt · \(receipts.count-1) revisions · \(paths.count) contours and grip registration locked")
        }
        if medium == .scenery {
            // Verify corrections from the raw wire receipts. The app's
            // stored set, its failed-layer indices and its merge procedure
            // are not inputs to this independent reconstruction.
            for data in receipts.dropFirst() {
                guard let change=try JSONSerialization.jsonObject(with:data) as? [String:Any] else { throw FilmRequestError.failed }
                if Set(change.keys)==["layer","row","stroke"] {
                    guard let layer=change["layer"] as? Int,groups.indices.contains(layer),
                          let paths=groups[layer]["paths"] as? [String],let row=change["row"] as? Int,
                          paths.indices.contains(row),let line=change["stroke"] as? String else { throw FilmRequestError.failed }
                    // References to earlier paths have already been issued.
                    // Freeze them before changing the one signed row.
                    var before=try medium.layer(paths)
                    let ink=try medium.compile(line)
                    guard before[row] != ink else { throw FilmRequestError.failed }
                    before[row]=ink
                    groups[layer]["paths"]=before
                    print("Online occlusion revision · layer \(layer) · row \(row) · other contours retained")
                    continue
                }
                if Set(change.keys)==["targets"] {
                    guard let slots=change["targets"] as? [String:[Int]] else { throw FilmRequestError.failed }
                    for i in groups.indices {
                        groups[i]["inserts"]=nil
                        groups[i]["gaze"]=nil
                    }
                    var shots=0,glances=0
                    for label in slots.keys.sorted() {
                        if label.first=="G",slots[label]?.isEmpty==true {
                            guard label.dropFirst().split(separator:"_").compactMap({ Int($0) }).count==2 else {
                                throw FilmRequestError.failed
                            }
                            print("Online withdrawn fixation · \(label)")
                            continue
                        }
                        guard let row=slots[label],row.count==3,groups.indices.contains(row[0]),
                              let paint=groups[row[0]]["paths"] as? [String],
                              row[1]>=0,row[2]>0,row[1]<=paint.count-row[2] else { throw FilmRequestError.failed }
                        let ids=label.dropFirst().split(separator:"_").compactMap { Int($0) }
                        let key:String
                        if label.first=="I",ids.count==1 { key="inserts";shots+=1 }
                        else if label.first=="G",ids.count==2 { key="gaze";glances+=1 }
                        else { throw FilmRequestError.failed }
                        let old=groups[row[0]][key] as? [[Int]] ?? []
                        groups[row[0]][key]=old+[ids+Array(row.dropFirst())]
                    }
                    print("Online target correction · \(shots) inserts · \(glances) gaze references · all paths retained")
                    continue
                }
                if Set(change.keys)==["selectLights"] {
                    guard medium == .scenery,let choices=change["selectLights"] as? [String],!choices.isEmpty,
                          Set(choices).count==choices.count else { throw FilmRequestError.failed }
                    var used=Set<String>(),replaced=0
                    for i in groups.indices {
                        guard let original=groups[i]["lights"] as? [[String:Any]] else { continue }
                        var kept=[Int:Int]()
                        for j in original.indices where choices.contains("\(i)#\(j)") {
                            guard let id=original[j]["path"] as? Int,
                                  original.filter({ $0["path"] as? Int==id }).count>1,
                                  kept.updateValue(j,forKey:id)==nil else { throw FilmRequestError.failed }
                            used.insert("\(i)#\(j)")
                        }
                        var output=[[String:Any]]()
                        for (j,entry) in original.enumerated() {
                            if let path=entry["path"] as? Int,let pick=kept[path],j != pick { replaced+=1;continue }
                            output.append(entry)
                        }
                        groups[i]["lights"]=output
                    }
                    guard used==Set(choices),replaced>=used.count else { throw FilmRequestError.failed }
                    print("Online light choice · \(choices.count) signed · \(replaced) competing entries withdrawn · original colours retained")
                    continue
                }
                if Set(change.keys)==["paint"] {
                    guard medium == .scenery,let entries=change["paint"] as? [String:[String:Any]],
                          (1...8).contains(entries.count) else { throw FilmRequestError.failed }
                    for label in entries.keys.sorted() {
                        let parts=label.split(separator:"#").compactMap { Int($0) }
                        guard parts.count==2,groups.indices.contains(parts[0]),
                              let ink=groups[parts[0]]["paths"] as? [String],ink.indices.contains(parts[1]),
                              var layer=entries[label],layer["path"]==nil else { throw FilmRequestError.failed }
                        var lights=groups[parts[0]]["lights"] as? [[String:Any]] ?? []
                        guard !lights.contains(where:{ $0["path"] as? Int==parts[1] }) else { throw FilmRequestError.failed }
                        layer["path"]=parts[1]
                        lights.append(layer)
                        groups[parts[0]]["lights"]=lights
                    }
                    print("Online set pigments · \(entries.count) new light records · painter order and source paths retained")
                    continue
                }
                if Set(change.keys)==["glazes"] {
                    guard medium == .scenery,let table=change["glazes"] as? [String:Any],!table.isEmpty else {
                        throw FilmRequestError.failed
                    }
                    var used=Set<String>()
                    for i in groups.indices {
                        guard let old=groups[i]["lights"] as? [[String:Any]] else { continue }
                        var revised=[[String:Any]]()
                        for (j,entry) in old.enumerated() {
                            let key="\(i)#\(j)"
                            guard let correction=table[key] else { revised.append(entry);continue }
                            used.insert(key)
                            if correction is NSNull { continue }
                            guard let new=correction as? [String:Any] else { throw FilmRequestError.failed }
                            if let fields=new["amend"] as? [String:Any] {
                                guard new.count==1 else { throw FilmRequestError.failed }
                                let accepted=entry.merging(fields) { _,b in b }.filter { !($0.value is NSNull) }
                                revised.append(accepted)
                                print("Online light amendment · \(key) · \(fields.count) fields · other fields retained")
                            } else { revised.append(new) }
                        }
                        groups[i]["lights"]=revised
                    }
                    guard used==Set(table.keys) else { throw FilmRequestError.failed }
                    print("Online light repair · \(table.count) addressed · all contours and other light records retained")
                    continue
                }
                if Set(change.keys)==["planes","landmark"] {
                    guard let rows=change["planes"] as? [[String:Any]],let chosen=change["landmark"] as? Int,
                          groups.indices.contains(chosen),rows.count==groups.count else { throw FilmRequestError.failed }
                    subject=groups[chosen]["name"] as? String
                    var seen=Set<Int>(),revised=[[String:Any]]()
                    for row in rows {
                        guard let i=row["layer"] as? Int,groups.indices.contains(i),seen.insert(i).inserted else { throw FilmRequestError.failed }
                        var plate=groups[i]
                        for key in ["depth","foreground","opacity"] { plate[key]=row[key] }
                        revised.append(plate)
                    }
                    groups=revised
                    print("Online depth correction · \(groups.count) planes · all paths retained")
                    continue
                }
                if Set(change.keys)==["layer","paths"] {
                    guard medium == .scenery,let i=change["layer"] as? Int,groups.indices.contains(i),
                          let base=groups[i]["paths"] as? [String],let lines=change["paths"] as? [String],
                          (1...10).contains(lines.count),base.count+lines.count<=40 else { throw FilmRequestError.failed }
                    let added=try DirectorInk.scenery.layer(lines)
                    groups[i]["paths"]=base+added
                    print("Online added surface · layer \(i) · \(base.count) original + \(added.count) issued paths")
                    continue
                }
                if Set(change.keys)==["tracks"] {
                    guard let fixes=change["tracks"] as? [[String:Any]],!fixes.isEmpty else { throw FilmRequestError.failed }
                    var seen=Set<Int>()
                    for row in fixes {
                        guard Set(row.keys)==["layer","movement"] || Set(row.keys)==["layer","movement","support"],
                              let i=row["layer"] as? Int,
                              groups.indices.contains(i),seen.insert(i).inserted,groups[i]["movement"] != nil,
                              let move=row["movement"] as? [String:Any] else { throw FilmRequestError.failed }
                        if let old=groups[i]["movement"] as? [String:Any],old["mount"] as? Bool==true,
                           move["mount"] as? Bool != true { throw FilmRequestError.failed }
                        if let support=row["support"],(support as? [String])?.isEmpty != true {
                            guard let extra=row["support"] as? [String],(1...4).contains(extra.count),
                                  let prior=groups[i]["paths"] as? [String],move["mount"] as? Bool==true,
                                  let run=move["run"] as? [Int],run.count==2,run[0]>=0,run[0]<prior.count,
                                  run[1]>0,run[1]<=prior.count-run[0] else { throw FilmRequestError.failed }
                            groups[i]["paths"]=prior+extra
                            print("Online mounting receipt · \(prior.count) preserved · \(extra.count) model support paths")
                        }
                        groups[i]["movement"]=move
                    }
                    print("Online movement redraw · layers \(seen.sorted()) · paths retained")
                    continue
                }
                if Set(change.keys)==["order"] {
                    guard let indices=change["order"] as? [Int],indices.sorted()==Array(groups.indices) else { throw FilmRequestError.failed }
                    groups=indices.map { groups[$0] }
                    print("Online model paint order · \(indices.count) layers · paths retained")
                    continue
                }
                guard Set(change.keys)==["strokes"],let fresh=change["strokes"] as? [String],
                      (1...12).contains(fresh.count) else { throw FilmRequestError.failed }
                var cursor=0
                for i in groups.indices {
                    guard var rows=groups[i]["paths"] as? [String] else { throw FilmRequestError.failed }
                    var prior=[String]()
                    for (j,row) in rows.enumerated() {
                        if let next=try? medium.resolve(row,over:prior),DirectorScenery.usableContour(next) {
                            prior.append(next)
                            continue
                        }
                        let v=row.split(whereSeparator:{ $0.isWhitespace || $0=="," })
                        let deferred=v.count>=3 && (v[1]=="D" || v[1]=="R" || v[1]=="F") && Int(v[2]).map { prior.indices.contains($0) && prior[$0].isEmpty }==true
                        prior.append("")
                        if deferred { continue }
                        guard cursor<fresh.count else { throw FilmRequestError.failed }
                        rows[j]=fresh[cursor]
                        cursor+=1
                    }
                    groups[i]["paths"]=rows
                }
                guard cursor==fresh.count else { throw FilmRequestError.failed }
                print("Online local scenery redraw · \(cursor) corrected strokes · remaining rows and order retained")
            }
        }
        if medium == .character {
            // Resolve the latest author of each named part without calling
            // the app's merge routine. Rejected drafts don't get a vote.
            for data in receipts.dropFirst() {
                guard let patch=try JSONSerialization.jsonObject(with:data) as? [String:Any],
                      patch["figure"]==nil,patch["layout"]==nil else { throw FilmRequestError.failed }
                if let indices=patch["insert"] as? [Int] {
                    guard Set(patch.keys)==["insert","pieces"],let additions=patch["pieces"] as? [[String:Any]],
                          indices.count==additions.count,(1...4).contains(indices.count),
                          zip(indices,indices.dropFirst()).allSatisfy({ $0<$1 }) else { throw FilmRequestError.failed }
                    let retained=groups.count
                    for (slot,layer) in zip(indices,additions) {
                        guard let name=layer["part"] as? String,
                              ["近臂","远臂","近腿","远腿","衣带","尾"].contains(name) || DirectorPartLayout.freeOwner(name) != nil,
                              groups.allSatisfy({ $0["part"] as? String != name }),
                              (0...groups.count).contains(slot) else { throw FilmRequestError.failed }
                        // Previous seam and lip receipts still address the
                        // same original layer after the insertion.
                        for j in (slot..<groups.count).reversed() {
                            jointInk[j+1]=jointInk.removeValue(forKey:j)
                            facialInk[j+1]=facialInk.removeValue(forKey:j)
                            eyeMoves[j+1]=eyeMoves.removeValue(forKey:j)
                        }
                        groups.insert(layer,at:slot)
                    }
                    print("Online articulated layers · \(indices) new · \(retained) unchanged")
                    continue
                }
                if let address=patch["features"] as? [String:Any] {
                    guard patch.count==1,Set(address.keys).isSubset(of:["faceSurface","lips","redraw"]),
                          let head=groups.firstIndex(where:{ $0["part"] as? String=="头" }),
                          let original=groups[head]["paths"] as? [String],
                          let ids=address["lips"] as? [Int],let planes=address["faceSurface"] as? [Int],
                          (ids+planes).allSatisfy(original.indices.contains),
                          Set(ids+planes).count==ids.count+planes.count else { throw FilmRequestError.failed }
                    var count=0
                    if let rows=address["redraw"] as? [String] {
                        guard rows.count==ids.count,(1...6).contains(rows.count) else { throw FilmRequestError.failed }
                        for (slot,line) in zip(ids,rows) { facialInk[head,default:[:]][slot]=try medium.compile(line) }
                        count=rows.count
                    }
                    groups[head]["faceSurface"]=planes
                    groups[head]["lips"]=ids
                    print("Online base face receipt · \(planes.count) planes · \(ids.count) lip marks · \(count) redrawn")
                    continue
                }
                if let repairs=patch["seams"] as? [[String:Any]] {
                    guard patch.count==1,(1...5).contains(repairs.count) else { throw FilmRequestError.failed }
                    for row in repairs {
                        guard Set(row.keys)==["on","paths"],let name=row["on"] as? String,
                              ["躯干","近臂","远臂","近腿","远腿"].contains(name),
                              let slot=groups.firstIndex(where:{ $0["part"] as? String==name }),
                              jointInk[slot]==nil,let marks=row["paths"] as? [String],
                              (1...4).contains(marks.count) else { throw FilmRequestError.failed }
                        // Compile each receipt separately. Original R/D
                        // references are relative to the old ink, not to
                        // the new paint beneath it.
                        jointInk[slot]=try medium.layer(marks)
                        if var cel=groups[slot]["cel"] as? [Int],let first=cel.first {
                            guard (0..<144).contains(first) else { throw FilmRequestError.failed }
                            cel[0]+=marks.count
                            groups[slot]["cel"]=cel
                        }
                        if var dyes=groups[slot]["shading"] as? [[String:Any]] {
                            for k in dyes.indices {
                                guard let first=dyes[k]["first"] as? Int,(0..<144).contains(first) else { throw FilmRequestError.failed }
                                dyes[k]["first"]=first+marks.count
                            }
                            groups[slot]["shading"]=dyes
                        }
                        print("Online structural paint · \(name) · \(marks.count) model contours below the original ink")
                    }
                    continue
                }
                if let item=patch["shade"] as? [String:Any] {
                    guard patch.count==1,Set(item.keys)==["on","path","wash"],
                          let name=item["on"] as? String,let path=item["path"] as? Int,
                          let slot=groups.firstIndex(where:{ $0["part"] as? String==name }),
                          let rows=groups[slot]["paths"] as? [String],
                          (0..<(rows.count+(jointInk[slot]?.count ?? 0))).contains(path),
                          let wash=item["wash"] as? [String:Any] else { throw FilmRequestError.failed }
                    var list=groups[slot]["shading"] as? [[String:Any]] ?? []
                    if let previous=list.firstIndex(where:{ ($0["first"] as? Int)==path && ($0["count"] as? Int)==1 }) {
                        list[previous]["wash"]=wash
                        print("Online pigment revision · \(name) · path \(path) · \(list.count-1) other bands unchanged")
                    } else { list.append(["first":path,"count":1,"wash":wash]) }
                    groups[slot]["shading"]=list
                    print("Online pigment receipt · layer \(slot) · path \(path) · contours and registration unchanged")
                    continue
                }
                if patch.count==1,let plate=patch["ground"] {
                    guard medium == .character,let i=groups.firstIndex(where:{ $0["part"] as? String=="躯干" }),
                          groups[i]["ground"] != nil else { throw FilmRequestError.failed }
                    if plate is NSNull {
                        groups[i].removeValue(forKey:"ground")
                        print("Online ground revision · artist withdrawal · body locked")
                    } else {
                        guard let next=plate as? [String:Any],Set(next.keys).isSubset(of:["paths","opacity","detached"]),
                              let paths=next["paths"] as? [String],(1...6).contains(paths.count) else { throw FilmRequestError.failed }
                        groups[i]["ground"]=next
                        print("Online ground revision · \(paths.count) paths · body locked")
                    }
                    continue
                }
                if let motion=patch["trails"] as? [String:[String:Any]] {
                    guard patch.count==1,(1...2).contains(motion.count) else { throw FilmRequestError.failed }
                    for (part,record) in motion {
                        guard ["衣带","尾"].contains(part),let idx=groups.firstIndex(where:{ $0["part"] as? String==part }),
                              let keys=record["keys"] as? [[Int]],!keys.isEmpty,
                              Set(record.keys).isSubset(of:["keys","points"]) else { throw FilmRequestError.failed }
                        let locked=groups[idx]["trail"] as? [String:Any]
                        guard let points=(record["points"] ?? locked?["points"]) as? [Int],
                              [4,6].contains(points.count),keys.allSatisfy({ $0.count==points.count/2+2 }) else {
                            throw FilmRequestError.failed
                        }
                        groups[idx]["trail"]=["points":points,"keys":keys] as [String:Any]
                        print("Online flexible receipt · layer \(idx) · \(keys.count) keys · fixed points \(record["points"]==nil) · contours locked")
                    }
                    continue
                }
                if let motion=patch["motions"] as? [String:[String:Any]] {
                    guard patch.count==1,(1...4).contains(motion.count) else { throw FilmRequestError.failed }
                    for (part,record) in motion {
                        guard DirectorPartLayout.freeOwner(part) != nil,
                              let idx=groups.firstIndex(where:{ $0["part"] as? String==part }),
                              let keys=record["keys"] as? [[Int]],!keys.isEmpty else { throw FilmRequestError.failed }
                        groups[idx]["movement"]=record
                        print("Online movement receipt · layer \(idx) · \(keys.count) keys · contours locked")
                    }
                    continue
                }
                if let eyes=patch["eyeGroups"] as? [[Int]],patch["part"]==nil {
                    guard Set(patch.keys).isSubset(of:["eyeGroups","retouch","shiftEyes","underlay"]),
                          let head=groups.firstIndex(where:{ $0["part"] as? String=="头" }),
                          (1...2).contains(eyes.count),eyes.allSatisfy({ $0.count==4 }) else { throw FilmRequestError.failed }
                    if let edits=patch["underlay"] {
                        let bad=FilmRequestError.failed
                        guard let changes=edits as? [String:String],(1...4).contains(changes.count),
                              let prior=groups[head]["eyeGroups"] as? [[Int]],
                              let rows=groups[head]["paths"] as? [String] else { throw bad }
                        let lips=groups[head]["lips"] as? [Int] ?? []
                        let moving=groups[head]["hair"] as? [[Int]] ?? []
                        let cover=prior+eyes
                        let previous=try medium.layer(rows)
                        for (key,line) in changes {
                            guard let id=Int(key),rows.indices.contains(id),String(id)==key,!lips.contains(id),
                                  !moving.contains(where:{ $0.count>1 && $0[0]>=0 && $0[0]<=id && id-$0[0]<$0[1] }),
                                  cover.allSatisfy({ g in
                                      g.count==4 && g[0]>=0 && (1...16).contains(g[1]) && (1...2).contains(g[2]) &&
                                      (id<g[0] || id-g[0]>=g[1]+g[2])
                                  }),line.split(whereSeparator:{ $0.isWhitespace }).dropFirst().first=="M" else { throw bad }
                            let changed=try medium.compile(line),old=facialInk[head]?[id] ?? previous[id]
                            guard changed != old,changed.prefix(6).lowercased()==old.prefix(6).lowercased() else { throw bad }
                            facialInk[head,default:[:]][id]=changed
                        }
                        print("Online eye underlay · \(changes.count) addressed · source hues, lips, eye and moving lock ranges preserved")
                    }
                    if let edits=patch["retouch"] {
                        guard let map=edits as? [String:String],(1...10).contains(map.count),
                              let previous=groups[head]["eyeGroups"] as? [[Int]],
                              let rows=groups[head]["paths"] as? [String] else { throw FilmRequestError.failed }
                        let skin=groups[head]["faceSurface"] as? [Int] ?? []
                        let lips=groups[head]["lips"] as? [Int] ?? []
                        let locks=groups[head]["hair"] as? [[Int]] ?? []
                        for (key,line) in map {
                            guard let k=Int(key),rows.indices.contains(k),!skin.contains(k),!lips.contains(k),
                                  !locks.contains(where:{ $0.count>=2 && $0[0]>=0 && $0[0]<=k && k-$0[0]<$0[1] }) else {
                                throw FilmRequestError.failed
                            }
                            for list in [previous,eyes] {
                                guard list.contains(where:{ r in
                                    r.count==4 && r[0]>=0 && r[0]<=k && (1...16).contains(r[1]) &&
                                        (1...2).contains(r[2]) && k-r[0]<r[1]+r[2]
                                }) else { throw FilmRequestError.failed }
                            }
                            facialInk[head,default:[:]][k]=try medium.compile(line)
                            eyeMoves[head]?[k]=nil
                        }
                        print("Online eye ink receipt · \(map.count) addressed · \(rows.count-map.count) other head paths preserved")
                    } else if patch["shiftEyes"]==nil,patch["underlay"]==nil {
                        print("Online binding receipt · \(eyes.count) eye groups · all paths unchanged")
                    }
                    if let shifts=patch["shiftEyes"] {
                        guard let changes=shifts as? [[Double]],!changes.isEmpty,changes.count<=eyes.count,
                              let previous=groups[head]["eyeGroups"] as? [[Int]],
                              let paths=groups[head]["paths"] as? [String] else { throw FilmRequestError.failed }
                        var used=Set<Int>()
                        let protected=(groups[head]["faceSurface"] as? [Int] ?? [])+(groups[head]["lips"] as? [Int] ?? [])
                        let hair=groups[head]["hair"] as? [[Int]] ?? []
                        for shift in changes {
                            guard shift.count==3,let id=Int(exactly:shift[0]),eyes.indices.contains(id),
                                  previous.indices.contains(id),eyes[id].prefix(3)==previous[id].prefix(3),
                                  abs(shift[1])<=480,abs(shift[2])<=520 else { throw FilmRequestError.failed }
                            let f=eyes[id][0],e=eyes[id][1],b=eyes[id][2]
                            guard paths.indices.contains(f),(1...16).contains(e),(1...2).contains(b),e+b<=paths.count-f else {
                                throw FilmRequestError.failed
                            }
                            for k in f..<(f+e+b) {
                                guard !protected.contains(k),used.insert(k).inserted,
                                      !hair.contains(where:{ $0.count>=2 && $0[0]>=0 && $0[0]<=k && k-$0[0]<$0[1] })
                                else { throw FilmRequestError.failed }
                                eyeMoves[head,default:[:]][k,default:[]].append(Vec2(shift[1],shift[2]))
                            }
                        }
                        print("Online base eye shift · \(changes.count) groups · \(used.count) contours")
                    }
                    groups[head]["eyeGroups"]=eyes
                    continue
                }
                let changes=patch["part"] != nil ? [patch] : patch["pieces"] as? [[String:Any]] ?? []
                var seen=Set<String>()
                for layer in changes {
                    guard let name=layer["part"] as? String,seen.insert(name).inserted,
                          let slot=groups.firstIndex(where:{ $0["part"] as? String==name }) else {
                        throw FilmRequestError.failed
                    }
                    groups[slot]=layer
                    jointInk[slot]=nil
                    facialInk[slot]=nil
                    eyeMoves[slot]=nil
                }
                let bank=patch["mouths"] != nil
                if bank { mouthSource=patch }
                print("Online local redraw · \(changes.count) layers · mouth bank \(bank) · \(groups.count-changes.count) untouched")
            }
        }
        guard !groups.isEmpty,groups.count==proof.rows.count,groups.count==proof.washes.count else {
            throw FilmRequestError.failed
        }
        for i in groups.indices {
            if let raw=groups[i]["shading"],!(raw is NSNull) {
                guard medium == .character || (medium == .prop && proof.lid==nil),let list=raw as? [[String:Any]],list.count<=8 else { throw FilmRequestError.failed }
                let issued=try JSONDecoder().decode([DirectorFinish.Band].self,from:JSONSerialization.data(withJSONObject:list))
                guard (proof.washes[i] ?? [])==issued else { throw FilmRequestError.failed }
                var samples=Set<Int>()
                for tone in issued {
                    let range=try tone.indices(proof.rows[i].count)
                    guard samples.isDisjoint(with:range),tone.wash.to != nil,
                          (tone.wash.alpha ?? 100)==100,(tone.wash.end ?? 100)==100 else { throw FilmRequestError.failed }
                    samples.formUnion(range)
                }
                print("Online initial shading · \(i) · \(issued.count) bands · \(samples.count) paths")
            } else if proof.washes[i] != nil { throw FilmRequestError.failed }
        }
        if medium == .character {
            let labels=groups.compactMap { $0["part"] as? String }
            guard let head=groups.first(where:{ $0["part"] as? String=="头" }),
                  (head["eyeGroups"] as? [[Int]])==proof.eyeGroups,
                  labels.count==groups.count,labels==proof.partNames,proof.cel.count==groups.count,
                  proof.movement.count==groups.count else { throw FilmRequestError.failed }
            for i in groups.indices {
                if let cel=groups[i]["cel"] as? [Int],cel != proof.cel[i] { throw FilmRequestError.failed }
                guard proof.trails.count==groups.count else { throw FilmRequestError.failed }
                if let raw=groups[i]["trail"],!(raw is NSNull) {
                    guard let strip=raw as? [String:Any],let trail=proof.trails[i],
                          ["尾","衣带"].contains(labels[i]),strip["points"] as? [Int]==trail.points,
                          let keys=trail.keys,strip["keys"] as? [[Int]]==keys,strip["flex"]==nil,
                          trail.flex==nil else { throw FilmRequestError.failed }
                    print("Online initial strip · layer \(i) · \(keys.count) signed poses")
                } else if proof.trails[i] != nil { throw FilmRequestError.failed }
                if let raw=groups[i]["movement"],!(raw is NSNull) {
                    guard let dict=raw as? [String:Any],DirectorPartLayout.freeOwner(labels[i]) != nil,
                          let move=proof.movement[i],move.displacementUnit==nil,dict["keys"] as? [[Int]]==move.keys,
                          dict["opacity"] as? [Int]==move.opacity,dict["pivot"] as? [Int]==move.pivot,
                          dict["pins"] as? [[Int]]==move.pins,dict["linear"] as? Bool==move.linear,
                          dict["overEyes"] as? [Int]==move.overEyes,
                          (proof.registration?.actorTrack(move) ?? move).overEyes==move.overEyes,
                          dict["mount"]==nil,move.mount==nil,dict["joins"]==nil,move.joins==nil,
                          move.run==nil else { throw FilmRequestError.failed }
                    print("Online initial actor movement · layer \(i) · \(move.keys.count) issued poses · \(move.opacity?.count ?? 0) exposures")
                } else if proof.movement[i] != nil { throw FilmRequestError.failed }
            }
        }
        if medium == .character || medium == .scenery {
            let paths=groups.flatMap { $0["paths"] as? [String] ?? [] }
            let fit=proof.registration
            try Self.registrationAudit(paths,target:medium.rawValue,stage:medium.rawValue,
                                       scale:fit?.scale ?? 1,shift:Vec2(fit?.dx ?? 0,fit?.dy ?? 0))
        }
        for (i,g) in groups.enumerated() {
            guard g["paint"]==nil,g["portrait"]==nil,let paths=g["paths"] as? [String],!paths.isEmpty else {
                throw FilmRequestError.failed
            }
            var marks=try medium.layer(paths)
            if medium == .character,let sheet=DirectorRough.sheet {
                var refs=[Int]()
                for (j,command) in paths.enumerated() {
                    let words=command.split(whereSeparator:{ $0.isWhitespace || $0=="," })
                    guard words.count>1,words[1]=="G" else { continue }
                    guard words.count==3,let source=Int(words[2]),sheet.compiled.indices.contains(source),
                          marks[j].dropFirst(6)==sheet.compiled[source].dropFirst(6),
                          marks[j].prefix(6)==words[0].suffix(6) else { throw FilmRequestError.failed }
                    refs.append(source)
                }
                if !refs.isEmpty {
                    guard approvedRough==sheet.source else {
                        throw FilmRequestError.failed
                    }
                    print("Online rough trace · layer \(i) · \(refs) exact silhouettes and chosen colours")
                }
            }
            if medium == .scenery { try Self.checkProjectedInk(paths,marks) }
            try Self.checkBezierInk(paths,medium:medium)
            try Self.checkFills(paths,medium:medium)
            if let revisions=facialInk[i] {
                for (slot,line) in revisions {
                    guard marks.indices.contains(slot) else { throw FilmRequestError.failed }
                    marks[slot]=line
                }
            }
            for (slot,moves) in eyeMoves[i] ?? [:] {
                guard marks.indices.contains(slot) else { throw FilmRequestError.failed }
                for delta in moves {
                    var words=marks[slot].split(separator:" ").map(String.init)
                    let ids=words.indices.dropFirst().filter { Double(words[$0]) != nil }
                    guard ids.count.isMultiple(of:2) else { throw FilmRequestError.failed }
                    for j in stride(from:0,to:ids.count,by:2) {
                        let ix=ids[j],iy=ids[j+1]
                        guard let x=Double(words[ix]),let y=Double(words[iy]) else { throw FilmRequestError.failed }
                        let next=Vec2(x,y)+delta
                        words[ix]=DirectorInk.coordinate(next.x)
                        words[iy]=DirectorInk.coordinate(next.y)
                    }
                    let shifted=words.joined(separator:" ")
                    guard shifted != marks[slot] else { throw FilmRequestError.failed }
                    marks[slot]=shifted
                }
            }
            if medium == .character,g["part"] as? String=="头",let chart=proof.faceMap {
                guard chart.faceSurface==g["faceSurface"] as? [Int],chart.lips==g["lips"] as? [Int] else {
                    throw FilmRequestError.failed
                }
                try Self.checkBaseOpenings(marks,rows:g["eyeGroups"] as? [[Int]] ?? [],map:chart)
                print("Online base face · \(chart.faceSurface.count) planes · \(chart.lips.count) lip marks · exact indices")
            }
            guard (jointInk[i] ?? [])+marks==proof.rows[i] else { throw FilmRequestError.failed }
            let traced=paths.filter { $0.contains(" R ") }.count
            if traced>0 { print("Online authored edge accents · layer \(i+1) · \(traced) registered strokes") }
            let used=paths.filter { $0.contains(" D ") }.count
            if used>0 { print("Online contour reuse · layer \(i+1) · \(used) within submitted geometry") }
        }
        if medium == .scenery {
            guard proof.landmark==subject,proof.planes.count==groups.count,proof.lights.count==groups.count,
                  proof.movement.count==groups.count,proof.gaze.count==groups.count,proof.inserts.count==groups.count,
                  proof.attachment.count==groups.count,proof.attachment.allSatisfy({ $0==nil }) else {
                throw FilmRequestError.failed
            }
            for (i,group) in groups.enumerated() {
                var movement:DirectorInk.Movement?
                if let item=group["movement"],!(item is NSNull) {
                    let body=try JSONSerialization.data(withJSONObject:item)
                    movement=try JSONDecoder().decode(DirectorInk.Movement.self,from:body)
                    guard let raw=item as? [String:Any],raw["mount"] as? Bool==movement?.mount,
                          raw["joins"] as? [String:[Int]]==movement?.joins else { throw FilmRequestError.failed }
                }
                if let items=group["lights"] as? [[String:Any]] {
                    guard let list=proof.lights[i],items.count==list.count else { throw FilmRequestError.failed }
                    for (item,mark) in zip(items,list) {
                        let explicit=item.keys.contains("angle")
                        let specified=(mark.axis != nil) != (mark.radial != nil)
                        let matches=explicit ? (item["angle"] as? Int)==mark.angle : (specified && mark.angle==0)
                        if !explicit,matches {
                            guard let pigment=try mark.pigment(),pigment.angle==nil,pigment.axis==mark.axis,
                                  pigment.radial==mark.radial else { throw FilmRequestError.failed }
                        }
                        guard let raw=item["to"] as? String,mark.to==(raw.hasPrefix("#") ? String(raw.dropFirst()) : raw),
                              mark.field==nil,item["path"] as? Int==mark.path,matches,
                              item["alpha"] as? Int==mark.alpha,item["end"] as? Int==mark.end,
                              item["axis"] as? [Int]==mark.axis,item["radial"] as? [Int]==mark.radial else {
                            throw FilmRequestError.failed
                        }
                        if let stops=item["ramp"] as? [[String:Any]] {
                            guard let keys=mark.ramp,keys.count==stops.count else { throw FilmRequestError.failed }
                            for (stop,key) in zip(stops,keys) {
                                guard stop["at"] as? Int==key.at,stop["rgb"] as? String==key.rgb,stop["alpha"] as? Int==key.alpha else { throw FilmRequestError.failed }
                            }
                        } else if mark.ramp != nil { throw FilmRequestError.failed }
                    }
                    let extended=list.filter { $0.ramp != nil || $0.axis != nil || $0.radial != nil }
                    let placed=items.filter { !$0.keys.contains("angle") }.count
                    if placed>0 { print("Online measured lights · \(placed) geometries without an angle · axis or radius preserved") }
                    if !extended.isEmpty {
                        print("Online initial light · layer \(i) · \(extended.count) marked surfaces · \(extended.reduce(0){ $0+($1.ramp?.count ?? 0) }) colour stops · exact response")
                    }
                } else if proof.lights[i] != nil { throw FilmRequestError.failed }
                let plate=proof.planes[i]
                guard plate.name==group["name"] as? String,plate.depth==group["depth"] as? String,
                      plate.front==(group["foreground"] as? Bool ?? false),plate.alpha==(group["opacity"] as? Int ?? 100),
                      movement==proof.movement[i],(group["gaze"] as? [[Int]])==proof.gaze[i],
                      (group["inserts"] as? [[Int]])==proof.inserts[i] else { throw FilmRequestError.failed }
            }
        }
        if medium == .character {
            guard proof.backing.count==groups.count,proof.ground.count==groups.count,
                  proof.contacts.count==groups.count else { throw FilmRequestError.failed }
            for (i,group) in groups.enumerated() {
                guard group["embrace"] as? [Int]==proof.contacts[i] else { throw FilmRequestError.failed }
                if let plate=group["ground"] as? [String:Any] {
                    guard let issued=proof.ground[i],group["part"] as? String=="躯干",
                          let strokes=plate["paths"] as? [String],
                          try medium.layer(strokes)==issued.paths,plate["detached"] as? Bool==issued.detached else { throw FilmRequestError.failed }
                    let amounts:[Int]
                    if let percent=plate["opacity"] as? Int {
                        amounts=Array(repeating:percent,count:strokes.count)
                    } else if let list=plate["opacity"] as? [Int] {
                        amounts=list
                    } else { throw FilmRequestError.failed }
                    guard amounts.count==strokes.count,amounts==issued.alphas,
                          amounts.allSatisfy({ (1...100).contains($0) }) else { throw FilmRequestError.failed }
                    print("Online floor pigments · \(amounts.count) paths · \(Set(amounts).count) opacity levels")
                } else if proof.ground[i] != nil { throw FilmRequestError.failed }
                let rows=group["underpaint"] as? [String] ?? []
                guard try rows.map(medium.compile)==proof.backing[i] else { throw FilmRequestError.failed }
            }
            if !proof.mouths.isEmpty {
                guard let banks=mouthSource["mouths"] as? [[String]],
                      try banks.map({ try $0.map(medium.compile) })==proof.mouths else { throw FilmRequestError.failed }
            }
            let scale=proof.registration?.scale ?? 1
            print("Online drawing registration · scale \(scale) · \(proof.mouths.count) mouth cels · \(proof.backing.flatMap { $0 }.count) underpaint")
        }
        accepted[medium,default:[]].append(proof)
        print("Online source match · \(medium.rawValue) · \(proof.count) compiled paths · exact response")
    }

    /// Exclude bone and point indexing. Compare the actual pigment and
    /// curve in the cel, including absence of any unrequested gradient.
    private struct Pigment:Hashable {
        let path:[PathCommand]
        let fill:String
        let stroke:String?
        let width,alpha:Double
        let shade:Gradient?
        func disagreement(_ other:Self) -> String {
            var changed=[String]()
            if path != other.path { changed.append("path") }
            if fill != other.fill { changed.append("fill") }
            if stroke != other.stroke { changed.append("stroke") }
            if width != other.width { changed.append("width") }
            if alpha != other.alpha { changed.append("alpha") }
            if shade != other.shade { changed.append("gradient") }
            return changed.joined(separator:",")
        }
        init(_ shape:VectorShape) {
            path=shape.commands;fill=shape.fillHex;alpha=shape.opacity
            stroke=shape.strokeHex;width=shape.strokeWidth;shade=shape.gradient
        }
    }

    func checkDraftDirection(_ board:DirectorBoard,props:[String:DirectorPropDrawing]) throws {
        guard board.issuedBindings==true else { return }
        try verifyClasp(board)
        guard signedCamera==board.inkCamera,signedHandling==(board.inkHandling ?? [:]),
              signedExpressions==(board.inkActing ?? []) else {
            print("Online draft mismatch · camera \(signedCamera==board.inkCamera) · handling \(signedHandling==(board.inkHandling ?? [:])) · acting \(signedExpressions==(board.inkActing ?? []))")
            throw FilmRequestError.failed
        }
        try board.inkCamera?.validate(board)
        if let expected=balanceTake ?? issuedBoard,expected.issuedFootwork==true {
            guard board.issuedFootwork==true,board.issuedWalking==expected.issuedWalking,board.issuedViews==expected.issuedViews,
                  board.issuedContacts==expected.issuedContacts,board.drawingVersion==expected.drawingVersion,
                  board.shots.map(\.inkStart)==expected.shots.map(\.inkStart),
                  board.shots.map(\.floorY)==expected.shots.map(\.floorY),
                  board.shots.map(\.end)==expected.shots.map(\.end),
                  board.shots.map(\.floorInk)==expected.shots.map(\.floorInk),
                  board.shots.map(\.linkKeys)==expected.shots.map(\.linkKeys),
                  board.shots.map(\.inkEmbrace)==expected.shots.map(\.inkEmbrace),
                  board.castLinks==expected.castLinks,board.movingInk==expected.movingInk,
                  board.shots.map(\.palmPath)==expected.shots.map(\.palmPath),
                  board.shots.map(\.inkMeeting)==expected.shots.map(\.inkMeeting),
                  board.shots.map(\.palmAngles)==expected.shots.map(\.palmAngles),
                  board.shots.map(\.footwork)==expected.shots.map(\.footwork) else { throw FilmRequestError.failed }
        }
        if board.issuedContacts==true {
            for slot in board.shots.indices where board.shots[slot].moves.contains("共同搬运") {
                let shot=board.shots[slot]
                let sequence=board.shots.indices.filter { row in
                    let other=board.shots[row]
                    return other.prop==shot.prop && other.moves.contains { ["共同搬运","共同推拉","共同抬举"].contains($0) }
                }
                guard let i=sequence.firstIndex(of:slot) else { throw FilmRequestError.failed }
                let factor=board.issuedSeries ? 1 : sequence.count
                guard let name=shot.prop,let path=props[name]?.contact,
                      let begin=path.first?.first,let end=path.last?.first,
                      let a=shot.footworkFor(0),let b=shot.footworkFor(1),
                      a.loads.map({ $0.prefix(2) })==b.loads.map({ $0.prefix(2) }) else {
                    throw FilmRequestError.failed
                }
                let start=max(0,begin*factor-i*100),stop=min(100,end*factor-i*100)
                for feet in [a,b] {
                    guard let rows=feet.walk,!rows.isEmpty,
                          rows.allSatisfy({ $0.count==7 && $0[1]>=start && $0[3]<=stop }),
                          feet.loads.allSatisfy({ $0.count==3 }),
                          let first=feet.loads.last(where:{ $0[1]==0 })?.first,first>=start,
                          let last=feet.loads.first(where:{ $0[1]==100 })?.first,last<=stop else {
                        throw FilmRequestError.failed
                    }
                }
                print("Online shared motion · \(a.loads.count) shared stations · independent feet inside \(start)…\(stop)")
            }
        }
        for (name,take) in signedHandling {
            guard let grasp=props[name]?.grasp,grasp.count==4,
                  take.contact==Array(grasp.prefix(2)),take.angle==grasp.last else { throw FilmRequestError.failed }
        }
        print("Online saved direction · \(signedCamera?.camera.count ?? 0) camera takes · \(signedHandling.count) prop controls · \(signedExpressions.count) expressions")
    }

    // Read the actual stored gradient independently of the pigment
    // compiler. Stop order matters even where two positions coincide.
    private static func checkRamp(_ wash:DirectorFinish.Wash,_ shape:VectorShape) throws {
        guard let steps=wash.ramp else { return }
        guard let stops=shape.gradient?.stops,stops.count==steps.count+2 else { throw FilmRequestError.failed }
        let a=wash.alpha ?? 100,b=wash.end ?? a
        var edges=0
        for (k,step) in steps.enumerated() {
            let item=stops[k+1],colour=HexColor.parse(item.hex)
            let raw=HexColor.parse(step.rgb)
            let alpha=step.alpha ?? ((a*(100-step.at)+b*step.at+50)/100)
            guard abs(item.offset*100-Double(step.at))<1e-8,
                  abs(colour.r-raw.r)<1e-6,abs(colour.g-raw.g)<1e-6,abs(colour.b-raw.b)<1e-6,
                  abs(colour.a-Double(alpha)/100)<=0.5/255+1e-8 else { throw FilmRequestError.failed }
            if k>0,step.at==steps[k-1].at { edges+=1 }
        }
        print("Online subject colour ramp · \(stops.count) stops · \(edges) sharp boundaries · RGB and opacity matched")
    }

    func checkArchive(scenery:[DirectorScenery],props:[DirectorPropDrawing],actors:[[DirectorPart]]) throws {
        for set in scenery {
            guard set.issuedInk==true,accepted[.scenery]?.contains(where:{ $0.rows==set.pieces.map(\.paths) &&
                $0.movement==set.pieces.map(\.movement) && $0.attachment==set.pieces.map(\.attachment) &&
                $0.planes==set.pieces.map(DirectorInk.Plane.init) && $0.landmark==set.landmark &&
                $0.lights==set.pieces.map(\.lights) &&
                $0.gaze==set.pieces.map(\.gaze) &&
                $0.washes==set.pieces.map(\.washes) && $0.inserts==set.pieces.map(\.inserts) })==true else {
                print("Online scene provenance mismatch")
                throw FilmRequestError.failed
            }
        }
        for drawing in props {
            let issued=accepted[.prop]?.contains(where:{ $0.rows==[drawing.paths] && $0.lid==drawing.lid && $0.grasp==drawing.grasp && $0.grips==drawing.grips && $0.contact==drawing.contact && $0.exposure==drawing.exposure && $0.washes==[drawing.washes] })==true
            let samePlate = !issued && drawing.lid==nil && drawing.washes==nil && scenery.contains { set in
                guard let plate=set.pieces.first(where:{ $0.name==set.landmark }),
                      let prop=try? DirectorPropDrawing.archivedProp(from:plate) else { return false }
                return prop.paths==drawing.paths
            }
            if let bands=drawing.washes {
                var rows=DirectorPart("",0,0,drawing.paths.joined(separator:"\n")).art.shapes
                for band in bands {
                    for j in try band.indices(rows.count) { try band.wash.paint(&rows[j]) }
                }
                let art=try drawing.art()
                guard rows.map(Pigment.init)==art.shapes.map(Pigment.init) else { throw FilmRequestError.failed }
                for band in bands where band.wash.ramp != nil {
                    for j in try band.indices(art.shapes.count) { try Self.checkRamp(band.wash,art.shapes[j]) }
                }
            }
            guard drawing.casework==nil,issued || samePlate else {
                print("Online prop provenance mismatch")
                throw FilmRequestError.failed
            }
        }
        var count=0
        for actor in actors {
            guard !actor.isEmpty,actor.allSatisfy({ $0.portrait==nil }) else { throw FilmRequestError.failed }
            let bounds=VectorArt(shapes:actor.flatMap { $0.art.shapes }).bounds
            let projected=bounds.width*520/min(520,bounds.height)
            guard bounds.height>=250,bounds.maxY >= -36,projected.isFinite,projected>=80-1e-8 else {
                throw FilmRequestError.failed
            }
            print("Online actor span · \(bounds.width) by \(bounds.height) · full board width \(projected) · below prior fixed width \(bounds.width<80)")
            let actual=actor.map { $0.art.shapes.map(Pigment.init) }
            var discrepancy="ledger size or part order"
            let matches=(accepted[.character] ?? []).contains { proof in
                guard proof.rows.map(\.count)==actual.map(\.count),proof.partNames==actor.map(\.joint),
                      actor.indices.allSatisfy({ actor[$0].inkIndex==$0 }) else { return false }
                let rows=proof.rows.map { layer in layer.map { proof.registration?.path($0) ?? $0 } }
                let y=DirectorDrawing.stageOffset(rows.flatMap { $0 })
                discrepancy="missing pigment or movement record"
                guard proof.washes.count==rows.count,proof.ground.count==actor.count,
                      proof.cel.count==rows.count,proof.movement.count==rows.count else { return false }
                do {
                    for (i,group) in rows.enumerated() {
                        let paths=group.map { DirectorDrawing.moved($0,by:y) }.joined(separator:"\n")
                        let base=DirectorPart(actor[i].joint,0,0,paths)
                        var expected=DirectorCelPaint.apply(proof.cel[i],to:base).art.shapes
                        discrepancy="face registration"
                        if actor[i].joint=="头",proof.faceMap != actor[i].inkFace { return false }
                        discrepancy="layer \(i) strip"
                        guard proof.trails.count==actor.count else { return false }
                        if let issued=proof.trails[i] {
                            let xy=proof.registration?.anchors(issued.points) ?? issued.points
                            guard let strip=actor[i].trail,strip.flex==nil,strip.keys==issued.keys else { return false }
                            let points=[strip.chain.hinge,strip.chain.tip]+[strip.chain.end].compactMap { $0 }
                            guard points.count*2==xy.count,points.enumerated().allSatisfy({ j,q in
                                q==Vec2(Double(xy[2*j]),Double(xy[2*j+1]+y))
                            }) else { return false }
                        } else if actor[i].trail != nil { return false }
                        discrepancy="layer \(i) movement"
                        let motion=proof.movement[i].map { proof.registration?.actorTrack($0) ?? $0 }
                        guard try motion?.onActor(actor[i].art,dy:y)==actor[i].inkMovement else { return false }
                        discrepancy="layer \(i) wash"
                        for band in proof.washes[i] ?? [] {
                            for j in try band.indices(expected.count) {
                                try band.wash.paint(&expected[j])
                                guard actor[i].art.shapes.indices.contains(j) else { return false }
                                try Self.checkRamp(band.wash,actor[i].art.shapes[j])
                            }
                        }
                        discrepancy="layer \(i) path count"
                        guard expected.count==actual[i].count else { return false }
                        for j in expected.indices {
                            let ink=Pigment(expected[j])
                            guard ink==actual[i][j] else {
                                discrepancy="layer \(i) row \(j) \(ink.disagreement(actual[i][j]))"
                                return false
                            }
                        }
                    }
                } catch { return false }
                discrepancy="floor ink"
                for (i,part) in actor.enumerated() {
                    if let plate=proof.ground[i] {
                        let placed=plate.placed(proof.registration)
                        guard let ink=part.floorInk,ink.shapes.count==placed.paths.count else { return false }
                        let levels=plate.alphas
                        guard levels.count==ink.shapes.count,placed.alphas==levels else { return false }
                        for (j,shape) in ink.shapes.enumerated() {
                            guard let path=DirectorPart("",0,0,placed.paths[j]).art.shapes.first,
                                  path.commands==shape.commands,path.fillHex==shape.fillHex,
                                  abs(shape.opacity-Double(levels[j])/100)<1e-9 else { return false }
                        }
                    } else if part.floorInk != nil { return false }
                }
                discrepancy="drawn contact registration"
                let contacts=Self.placedContacts(proof)
                guard contacts.count==actor.count else { return false }
                for (i,part) in actor.enumerated() {
                    guard let pair=part.embrace else { continue }
                    guard let rows=contacts[i],rows.count==4,pair.count==2 else { return false }
                    for j in 0...1 {
                        guard Double(rows[j*2])==pair[j].x,Double(rows[j*2+1])+Double(y)==pair[j].y else { return false }
                    }
                }
                discrepancy="occluded ink"
                for (i,part) in actor.enumerated() where !proof.backing[i].isEmpty {
                    let paths=proof.backing[i].map { DirectorDrawing.moved(proof.registration?.path($0) ?? $0,by:y) }
                    let plate=DirectorPart("",0,0,paths.joined(separator:"\n"))
                    guard part.hiddenInk?.shapes.map(\.commands)==plate.art.shapes.map(\.commands) else { return false }
                }
                return true
            }
            guard matches else {
                print("Online actor provenance mismatch · \(discrepancy) · saved counts \(actual.map(\.count))")
                throw FilmRequestError.failed
            }
            count+=actual.reduce(0){ $0+$1.count }
        }
        print("Online archive match · \(scenery.count) sets · \(props.count) props · \(actors.count) actors · \(count) actor contours checked")
    }

    /// Read the final sampled point track, including any fixed vertices of
    /// partial runs. Compare all controls at the model's own fractional times.
    // Use an independent polygon sampler on the final animation track.
    // Include intermediate samples, since the path renderer interpolates
    // keyed vertex positions while the solver reasons about rigid motion.
    private static func inspectMount(_ art:VectorArt,track:VectorPointAnimation,origin:Vec2,
                                     moving:Range<Int>,issued:Int,external:Bool) throws {
        guard issued<=art.shapes.count,moving.upperBound<=issued,external || moving.count<issued,
              !track.keys.isEmpty else { throw FilmRequestError.failed }
        func inside(_ poly:[Vec2]) -> Bool {
            guard var previous=poly.last,poly.count>=3 else { return false }
            var odd=false
            for p in poly {
                if (previous.y>origin.y) != (p.y>origin.y) {
                    let t=(origin.y-previous.y)/(p.y-previous.y)
                    if previous.x+t*(p.x-previous.x)>origin.x { odd.toggle() }
                }
                previous=p
            }
            return odd
        }
        var times=track.keys.map(\.time)
        times+=zip(track.keys,track.keys.dropFirst()).map { ($0.time+$1.time)/2 }
        for t in times {
            guard let points=track.positions(at:t),let material=art.replacingPositions(points) else {
                throw FilmRequestError.failed
            }
            for spins in [true,false] where spins || !external {
                let joined=(0..<issued).contains { i in
                    let shape=material.shapes[i]
                    return moving.contains(i)==spins && shape.opacity>0 && inside(LiveCloth.polygon(shape))
                }
                guard joined else {
                    print("Online mount lost · moving \(spins) · time \(t)")
                    throw FilmRequestError.failed
                }
            }
        }
        let sides=external ? "turning paint at registered external bearing" : "both bearing surfaces overlap"
        print("Online mounting proof · \(times.count) positions · "+sides)
    }

    private static func checkStageJoins(_ joins:[String:[Int]],layer:Layer,at local:[Range<Int>],
                                        in p:Project,place:String) throws {
        var samples=0
        for (target,point) in joins {
            guard let peer=p.layers.first(where:{ $0.tags.contains("film-set:"+place) &&
                      $0.tags.contains("film-direct-ink") && $0.name==place+" · "+target }),
                  peer.id != layer.id,point.count==2 else { throw FilmRequestError.failed }
            let site=Vec2(Double(point[0]),Double(point[1]))
            for cut in local where !cut.isEmpty {
                for f in Set([cut.lowerBound,cut.lowerBound+cut.count/2,cut.upperBound-1]) {
                    let time=p.frameClock.seconds(f),pose=Pose(project:p,time:time)
                    guard let a=pose.layerTransform[layer.id],let b=pose.layerTransform[peer.id],
                          a.apply(site).distance(to:b.apply(site))<0.001 else { throw FilmRequestError.failed }
                    for source in [peer,layer] {
                        guard let rest=source.art else { throw FilmRequestError.failed }
                        let art:VectorArt
                        if let track=source.pointAnimation {
                            guard let points=track.positions(at:time),let posed=rest.replacingPositions(points) else {
                                throw FilmRequestError.failed
                            }
                            art=posed
                        } else { art=rest }
                        guard DirectorDrawing.Retouch.paintCoverage(art,tolerance:0)(site) else {
                            throw FilmRequestError.failed
                        }
                    }
                    samples+=1
                }
            }
        }
        guard samples>0 else { throw FilmRequestError.failed }
        print("Online joins · \(joins.count) contacts · \(samples) posed world positions verified")
    }

    private static func checkStrip(_ strip:DirectorPart.Trail,layer:Layer,cuts:[Range<Int>],in p:Project) throws {
        guard strip.flex==nil,let rows=strip.keys,layer.anim.rotation.keys.isEmpty,
              layer.boundBoneIDs.count==(strip.chain.end==nil ? 2 : 3) else { throw FilmRequestError.failed }
        var error=0.0,samples=0
        for (j,id) in layer.boundBoneIDs.enumerated() {
            guard let bone=p.bone(id),bone.tags.contains("director:trail:keys") else { throw FilmRequestError.failed }
            let track=bone.anim.rotation
            var expected=0
            for (k,cut) in cuts.enumerated() {
                let keys=rows.filter { $0[0]==k+1 }
                expected+=max(2,keys.count)
                func compare(_ position:Double,_ target:Double) {
                    let nearest=position.rounded()
                    let t=position==nearest ? p.frameClock.seconds(Int(nearest)) : position/p.frameClock.rate
                    let actual=track.value(at:t)
                    error=max(error,abs(actual-target))
                    samples+=1
                }
                if keys.isEmpty {
                    for f in cut { compare(Double(f),0) }
                    continue
                }
                for row in keys {
                    let f=Double(cut.lowerBound)+Double((cut.count-1)*row[1])/100
                    compare(f,Double(row[2+j]))
                }
                for (a,b) in zip(keys,keys.dropFirst()) {
                    let f=Double(cut.lowerBound)+Double((cut.count-1)*(a[1]+b[1]))/200
                    compare(f,Double(a[2+j]+b[2+j])/2)
                }
            }
            guard track.keys.count==expected else { throw FilmRequestError.failed }
        }
        guard samples>0,error<1e-6 else { throw FilmRequestError.failed }
        print("Online authored strip · \(rows.count) poses · \(samples) rotation samples · peak error \(error)")
    }

    static func checkInkMotion(_ move:DirectorInk.Movement,attachment:DirectorInk.Attachment?,layer:Layer,
                               shots:[Range<Int>],rate:Double) throws {
        guard let art=layer.art,let track=layer.pointAnimation,rate>0,
              layer.tags.contains("director:ink-movement") else { throw FilmRequestError.failed }
        try track.validate(for:art)
        let chosen=try move.indices(attachment?.base ?? art.shapes.count)
        let linked=Set(attachment?.moving ?? [])
        let points=PointEditing.points(in:art)
        let origin:Vec2,axis:Vec2?
        if let p=move.pivot {
            origin=Vec2(Double(p[0]),Double(p[1]))
            if p.count==4 { axis=Vec2(Double(p[2]),Double(p[3]))-origin }
            else { axis=nil }
        } else {
            origin=VectorArt(shapes:Array(art.shapes[chosen])).bounds.center
            axis=nil
        }
        if move.mount==true {
            guard axis==nil,move.pivot?.count==2,move.pins==nil,
                  move.keys.allSatisfy({ $0.count==6 && $0[2]==0 && $0[3]==0 }) else {
                throw FilmRequestError.failed
            }
            let cross=move.joins?.values.contains(where:{ $0==move.pivot })==true
            try inspectMount(art,track:track,origin:origin,moving:chosen,issued:attachment?.base ?? art.shapes.count,
                             external:cross)
        }
        let pins=move.pins ?? []
        if !pins.isEmpty {
            guard layer.tags.contains("director:ink-pins:\(pins.count)") else { throw FilmRequestError.failed }
        }
        var largest=0.0,error=0.0,flex=0.0
        for (entry,k) in move.keys.enumerated() {
            let cut=shots[k[0]-1]
            let time=(Double(cut.lowerBound)+Double(cut.count-1)*Double(k[1])/100)/rate
            if let opacity=move.opacity {
                guard opacity.indices.contains(entry),abs(layer.anim.opacity.value(at:time)*100-Double(opacity[entry]))<1e-5 else {
                    throw FilmRequestError.failed
                }
            }
            guard let view=track.positions(at:time),view.count==points.count,
                  track.keys.contains(where:{ abs($0.time-time)<1e-7 }) else { throw FilmRequestError.failed }
            for (j,pt) in points.enumerated() {
                let d=pt.position-origin
                var weight=(chosen.contains(pt.ref.shape) || linked.contains(pt.ref.shape)) ? 1.0 : 0
                if let axis {
                    let u=min(1,max(0,d.dot(axis)/axis.dot(axis)))
                    weight*=u*u*(3-2*u)
                }
                let angle=Double(k[4])*weight*Double.pi/180
                let size=1+weight*(Double(k[5])-100)/100
                var dx=d.x,dy=d.y
                for (q,pin) in pins.enumerated() {
                    let u=min(1,hypot(pt.position.x-Double(pin[0]),pt.position.y-Double(pin[1]))/Double(pin[2]))
                    let factor=weight*(1-3*u*u+2*u*u*u)
                    dx+=factor*Double(k[6+2*q])
                    dy+=factor*Double(k[7+2*q])
                }
                flex=max(flex,hypot(dx-d.x,dy-d.y))
                let x=(dx*cos(angle)-dy*sin(angle))*size+origin.x+weight*Double(k[2])*(move.displacementUnit ?? 1)
                let y=(dx*sin(angle)+dy*cos(angle))*size+origin.y+weight*Double(k[3])*(move.displacementUnit ?? 1)
                error=max(error,view[j].distance(to:Vec2(x,y)))
                largest=max(largest,view[j].distance(to:pt.position))
            }
        }
        guard error<0.0001 else { throw FilmRequestError.failed }
        try checkInkClock(move,layer:layer,track:track,shots:shots,rate:rate)
        if !pins.isEmpty { print("Online flex points · \(pins.count) pins · \(flex) maximum local displacement · \(error) placement error") }
        print("Online directed motion · \(move.keys.count) author keys · \(track.keys.count) time samples · \(points.count) points · reach \(Int(largest.rounded())) px · error below 0.0001")
    }

    /// Compare the saved point clock with the artist's requested phase
    /// independently of the compiler. Key-only tests miss speed changes
    /// from joining straight chords at evenly spaced time steps.
    private static func checkInkClock(_ move:DirectorInk.Movement,layer:Layer,track:VectorPointAnimation,
                                      shots:[Range<Int>],rate:Double) throws {
        var probes=0,segments=0,analytic=0,peak=0.0
        for i in move.keys.indices.dropFirst() {
            let a=move.keys[i-1],b=move.keys[i]
            guard a[0]==b[0] else { continue }
            let cut=shots[a[0]-1]
            let start=Double(cut.lowerBound)+Double((cut.count-1)*a[1])/100
            let stop=Double(cut.lowerBound)+Double((cut.count-1)*b[1])/100
            let code=move.timing?.first { $0.prefix(2)==a.prefix(2) }?.last ?? (move.linear==true ? 0 : 3)
            func phase(_ frame:Double) -> Double {
                let x=min(1,max(0,(frame-start)/(stop-start)))
                switch code {
                case 0: return x
                case 1: return x*x*x
                case 2: return x*(3-x*(3-x))
                default: return 3*x*x-2*x*x*x
                }
            }
            let nodes=track.keys.filter { $0.time*rate>=start-1e-7 && $0.time*rate<=stop+1e-7 }
            let straight=a[4]==b[4] && (a[5]==b[5] || a.dropFirst(6)==b.dropFirst(6))
            guard nodes.count>=2, !straight || nodes.count==2 else { throw FilmRequestError.failed }
            segments+=1
            if straight { analytic+=1 }
            // Every displayed frame plus off-grid exposures inside short
            // sections, including rotations split into several chords.
            for (left,right) in zip(nodes,nodes.dropFirst()) {
                let lo=left.time*rate,hi=right.time*rate
                let p=phase(lo),q=phase(hi)
                guard !left.hold,hi>lo,q>p else { throw FilmRequestError.failed }
                var positions=[lo+(hi-lo)*0.28,lo+(hi-lo)*0.73]
                if ceil(lo)<=floor(hi) {
                    for frame in Int(ceil(lo))...Int(floor(hi)) { positions.append(Double(frame)) }
                }
                for frame in positions {
                    let u=phase(frame),s=(u-p)/(q-p)
                    guard let drawn=track.positions(at:frame/rate),
                          drawn.count==left.positions.count else { throw FilmRequestError.failed }
                    for j in drawn.indices {
                        let delta=right.positions[j]-left.positions[j]
                        let expected=left.positions[j]+delta*s
                        peak=max(peak,drawn[j].distance(to:expected))
                    }
                    if let alpha=move.opacity {
                        let level=Double(alpha[i-1])+Double(alpha[i]-alpha[i-1])*u
                        guard abs(layer.anim.opacity.value(at:frame/rate)*100-level)<0.0001 else {
                            throw FilmRequestError.failed
                        }
                    }
                    probes+=1
                }
            }
        }
        guard probes>0,peak<0.0001 else { throw FilmRequestError.failed }
        print("Online ink clock · \(analytic)/\(segments) exact affine intervals · \(move.timing?.count ?? 0) explicit curves · \(probes) exposures · peak deviation from authored phase \(peak)")
    }

    /// Read the native rig back at the original GLM timestamps. The
    /// support pivots come from the drawing, independent of the bake.
    private static func checkBodyKeys(_ plan:DirectorEmbrace.Posture,_ actors:[[DirectorPart]],
                                      _ p:Project,_ first:Double,_ last:Double) throws {
        var error=0.0,checks=0
        for k in 0..<2 {
            func bone(_ tag:String) throws -> Bone {
                guard let b=p.bones.first(where:{
                    $0.tags.contains("director:actor:\(k)") && $0.tags.contains(tag)
                }) else { throw FilmRequestError.failed }
                return b
            }
            let root=try bone("director:drawn-root"),head=try bone("director:part:头")
            let legs=try ["近腿","远腿"].map { name -> DirectorPart in
                guard let leg=actors[k].first(where:{ $0.joint==name }) else { throw FilmRequestError.failed }
                return leg
            }
            let hip=(legs[0].pivot+legs[1].pivot)*0.5
            for row in plan.keys {
                guard row.count==5 else { throw FilmRequestError.failed }
                let t=first+(last-first)*Double(row[0])/100
                let pose=Pose.unprojected(project:p,time:t)
                let a=Double(row[1+k])*Angle.deg2rad,b=Double(row[3+k])*Angle.deg2rad
                let lean=pose.skinMatrix(forBone:root.id)
                let nod=pose.skinMatrix(forBone:head.id)
                error=max(error,hip.distance(to:lean.apply(hip)),abs(Angle.difference(lean.rotation,a)))
                error=max(error,abs(Angle.difference(nod.rotation,a+b)))
                let neck=pose.restHead(head)
                error=max(error,lean.apply(neck).distance(to:pose.boneHead(head)))
                for member in legs {
                    let joint=try bone("director:part:"+member.joint)
                    let m=pose.skinMatrix(forBone:joint.id)
                    error=max(error,m.apply(member.pivot).distance(to:member.pivot),abs(m.rotation))
                }
                checks+=1
            }
        }
        print("Online body playback · \(checks) original poses · hip, neck, head and leg error \(error)")
        guard checks==plan.keys.count*2,error<0.0001 else { throw FilmRequestError.failed }
    }

    /// Check the delivered frame transforms, including root translation
    /// and independent head animation. No timing curve is evaluated here.
    private static func checkExposure(_ board:DirectorBoard,_ actors:[[DirectorPart]],
                                      _ p:Project,_ cut:Range<Int>) throws {
        typealias Figure=DirectorEmbrace.Posture.Figure
        let back=try Figure(actors[0],at:.zero),front=try Figure(actors[1],at:.zero)
        func layer(_ index:Int,_ part:String) throws -> Layer {
            let name=board.cast[index].name+" · "+part
            guard let item=p.layers.first(where:{ $0.name==name }) else { throw FilmRequestError.failed }
            return item
        }
        let rear=try layer(0,"头"),near=try layer(1,"头"),coat=try layer(1,"躯干")
        guard rear.order<near.order,rear.order<coat.order else { throw FilmRequestError.failed }
        var worst=100,frame=cut.lowerBound
        for f in cut {
            try Task.checkCancellation()
            let pose=Pose.unprojected(project:p,time:p.frameClock.seconds(f))
            func placement(_ layer:Layer) throws -> AffineTransform {
                guard let m=pose.layerTransform[layer.id],let root=layer.boundBoneIDs.first else {
                    throw FilmRequestError.failed
                }
                return m*pose.skinMatrix(forBone:root)
            }
            let free=try back.uncovered(front,face:placement(rear),bodyFront:placement(coat),headFront:placement(near))
            if free<worst { worst=free;frame=f }
        }
        print("Online head playback · \(cut.count) frames · minimum \(worst)% clear at frame \(frame)")
        guard worst>=40 else { throw FilmRequestError.failed }
    }

    /// Read actual project transforms at the fractional times in the
    /// model response. No contact solver or score interpolation is used.
    private static func checkHandLinks(_ board:DirectorBoard,_ actors:[[DirectorPart]],
                                       _ p:Project,_ cuts:[Range<Int>]) throws {
        guard board.issuedContacts==true else { return }
        for (k,shot) in board.shots.enumerated() where shot.linkKeys != nil {
            guard let rows=shot.linkKeys,actors.count==2,shot.moves==["拥抱","拥抱"],
                  rows.allSatisfy({ $0.count==5 }),cuts.indices.contains(k) else { throw FilmRequestError.failed }
            let cut=cuts[k]
            let first=p.frameClock.seconds(cut.lowerBound),last=p.frameClock.seconds(cut.upperBound-1)
            if board.articulatedContact {
                guard let posture=shot.inkEmbrace?.bodies else { throw FilmRequestError.failed }
                try checkBodyKeys(posture,actors,p,first,last)
                if (board.drawingVersion ?? 0)>=11 {
                    try checkExposure(board,actors,p,cut)
                    if board.shots.indices.contains(k+1),!board.startsPlace(at:k+1) {
                        guard rows.last==[100,0,0,0,0],posture.keys.last==[100,0,0,0,0] else {
                            throw FilmRequestError.failed
                        }
                    }
                }
            }
            var peak=0.0
            for i in 0..<4 {
                let owner=i/2,other=1-owner,limb=i%2==0 ? "近臂" : "远臂"
                let target:Vec2
                let heading:Double?
                var via=Vec2.zero
                if board.issuedEmbraces {
                    guard let plan=shot.inkEmbrace,plan.shot==k+1,plan.hands.count==4,
                          [4,6,7].contains(plan.hands[i].count) else { throw FilmRequestError.failed }
                    let cue=plan.hands[i]
                    target=Vec2(Double(cue[0]),Double(cue[1]))
                    heading=Double(cue[2])*Angle.deg2rad
                    if cue.count>=6 { via=Vec2(Double(cue[4]),Double(cue[5])) }
                } else {
                    guard let marks=actors[other].first(where:{ $0.joint=="躯干" })?.embrace,marks.count==2 else {
                        throw FilmRequestError.failed
                    }
                    target=marks[i%2]
                    heading=nil
                }
                guard let arm=p.layers.first(where:{ $0.name==board.cast[owner].name+" · "+limb }),
                      let body=p.layers.first(where:{ $0.name==board.cast[other].name+" · 躯干" }),
                      arm.boundBoneIDs.count==3,let hand=p.bone(arm.boundBoneIDs[2]),
                      let on=rows.firstIndex(where:{ $0[i+1]==100 }) else { throw FilmRequestError.failed }
                if let row=shot.inkEmbrace?.hands[i],row.count==7 {
                    let plane=row[6]
                    guard [-1,0,1].contains(plane),plane==0 || (plane>0 ? arm.order>body.order : arm.order<body.order),
                          let paint=body.art,DirectorDrawing.Retouch.paintCoverage(paint,tolerance:0.05)(target) else {
                        throw FilmRequestError.failed
                    }
                    print("Online arm projection · hand \(i+1) · depth \(plane) · order \(arm.order) / \(body.order)")
                }
                var wrists=[Vec2]()
                var projected=0,planeError=0.0
                for row in rows {
                    let t=first+(last-first)*Double(row[0])/100
                    let pose=Pose.unprojected(project:p,time:t)
                    guard let m=pose.layerTransform[arm.id],let b=pose.layerTransform[body.id] else {
                        throw FilmRequestError.failed
                    }
                    guard let targetID=body.boundBoneIDs.first,let upperID=arm.boundBoneIDs.first,
                          let parent=p.bone(upperID)?.parentID else { throw FilmRequestError.failed }
                    let targetSpace=pose.skinMatrix(forBone:targetID)
                    let originSpace=pose.skinMatrix(forBone:parent)
                    if row[i+1]==100 && wrists.count==on {
                        via=via.rotated(by:targetSpace.rotation-originSpace.rotation)
                    }
                    wrists.append(m.apply(originSpace.inverted.apply(pose.boneHead(hand))))
                    if let record=shot.inkEmbrace,let upper=p.bone(arm.boundBoneIDs[0]),
                       let lower=p.bone(arm.boundBoneIDs[1]) {
                        let from=abs(lower.restAngle)<1e-5 ? 0 : lower.restAngle>0 ? -1 : 1
                        if from != 0,from != record.hands[i][3] {
                            let t=Double(row[i+1])/100
                            let root=m.apply(pose.boneHead(upper))
                            let u=m.apply(pose.boneHead(lower))-root
                            let v=m.apply(pose.boneHead(hand))-root
                            let a=upper.length,b=lower.length,c=v.length
                            guard u.length<=a+0.0001,(v-u).length<=b+0.0001,c>1e-5 else {
                                throw FilmRequestError.failed
                            }
                            // Heron's formula provides an independent
                            // check of the circle of possible hinges.
                            let h=(a+b+c)/2
                            let radius=2*sqrt(max(0,h*(h-a)*(h-b)*(h-c)))/c
                            let aim=Double(from)*radius*cos(Double.pi*t)
                            let actual=(v.x*u.y-v.y*u.x)/c
                            planeError=max(planeError,abs(actual-aim))
                            projected+=1
                        }
                    }
                    if row[i+1]==100 {
                        let tip=m.apply(pose.boneTail(hand))
                        peak=max(peak,b.apply(targetSpace.apply(target)).distance(to:tip))
                        if let heading {
                            let axis=tip-m.apply(pose.boneHead(hand))
                            guard abs(Angle.difference(axis.angle,heading+targetSpace.rotation))<0.00001,
                                  let upper=p.bone(arm.boundBoneIDs[0]),let side=shot.inkEmbrace?.hands[i][3] else {
                                throw FilmRequestError.failed
                            }
                            let pivot=m.apply(pose.boneHead(upper))
                            let delta=m.apply(pose.boneHead(hand))-pivot
                            let elbow=m.apply(pose.boneTail(upper))-pivot
                            guard (delta.x*elbow.y-delta.y*elbow.x)*Double(side)>0 else { throw FilmRequestError.failed }
                        }
                    }
                }
                if projected>0 {
                    print("Online elbow depth · arm \(i) · \(projected) signed projections · error \(planeError) px")
                    guard projected==rows.count,planeError<0.001 else { throw FilmRequestError.failed }
                }
                for j in rows.indices {
                    let u=Double(rows[j][i+1])/100
                    let control=(wrists[0]+wrists[on])*0.5+via*2
                    let expected=wrists[0].lerp(control,u).lerp(control.lerp(wrists[on],u),u)
                    peak=max(peak,expected.distance(to:wrists[j]))
                }
            }
            print("Online hand links · \(rows.count*4) independent wrist samples · peak \(peak)")
            guard peak<0.001 else { throw FilmRequestError.failed }
        }
    }

    /// Camera pan and zoom are not evidence of acting. Track the
    /// original painted anchors, first in actor space without optical
    /// depth, then in the drawing's local space before rig rotation.
    /// All samples come from the untouched production timeline.
    private static func actingTravel(_ p:Project,cuts:[Range<Int>],index:Int,root:Layer,
                                     parts:[DirectorPart],layers:[Layer]) throws {
        struct Probe {
            let body,local:Vec2
        }
        func rounded(_ x:Double) -> String { String(format:"%.3f",x) }
        for (k,cut) in cuts.enumerated() where cut.count>1 {
            let intervals=min(cut.count-1,max(2,min(16,192/max(1,cuts.count))))
            let times=(0...intervals).map { cut.lowerBound+((cut.count-1)*$0+intervals/2)/intervals }
            var first=[UUID:[PointRef:Probe]]()
            var center:Vec2?,start:Vec2?,lo=Double.infinity,hi=0.0
            var pan=0.0,travel=0.0,face=0.0,head=0.0,arms=0.0,legs=0.0,other=0.0
            var count=0,samples=0
            for frame in times {
                try Task.checkCancellation()
                let pose=Pose(project:p,time:p.frameClock.seconds(frame))
                func removePlane(_ layer:Layer) -> AffineTransform {
                    pose.depthPlanes?[layer.id]?.projection.inverted ?? .identity
                }
                guard pose.isVisible(root),let basis=pose.layerTransform[root.id] else { continue }
                let original=removePlane(root)*basis
                let anchor=original.apply(root.pivot)
                if start==nil { start=anchor;center=pose.camera.center }
                travel=max(travel,anchor.distance(to:start ?? anchor))
                pan=max(pan,pose.camera.center.distance(to:center ?? pose.camera.center))
                lo=min(lo,pose.camera.zoom)
                hi=max(hi,pose.camera.zoom)
                samples+=1
                for (part,layer) in zip(parts,layers) where pose.isVisible(layer) {
                    guard let drawing=VectorPointPose(layer:layer,pose:pose) else { throw FilmRequestError.failed }
                    let undo=original.inverted*removePlane(layer)
                    let local=PointEditing.points(in:drawing.local)
                    let world=PointEditing.points(in:drawing.canvas)
                    guard local.count==world.count else { throw FilmRequestError.failed }
                    let previous=first[layer.id]
                    var initial=[PointRef:Probe]()
                    for n in local.indices {
                        let ref=local[n].ref
                        guard ref.role == .anchor,drawing.local.shapes[ref.shape].opacity>0 else { continue }
                        guard world[n].ref==ref else { throw FilmRequestError.failed }
                        let a=undo.apply(world[n].position),b=local[n].position
                        guard a.x.isFinite,a.y.isFinite,b.x.isFinite,b.y.isFinite else { throw FilmRequestError.failed }
                        guard let origin=previous?[ref] else {
                            if previous==nil { initial[ref]=Probe(body:a,local:b) }
                            continue
                        }
                        let d=origin.body.distance(to:a)
                        switch part.joint {
                        case "头":
                            head=max(head,d)
                            face=max(face,origin.local.distance(to:b))
                        case "近臂","远臂": arms=max(arms,d)
                        case "近腿","远腿": legs=max(legs,d)
                        default: other=max(other,d)
                        }
                        count+=1
                    }
                    if previous==nil { first[layer.id]=initial }
                }
            }
            guard samples>0 else { continue }
            print("Online optical travel · actor \(index) · shot \(k+1) · \(samples) times · camera \(rounded(pan)) · zoom \(rounded(lo))…\(rounded(hi)) · root \(rounded(travel))")
            print("Online painted travel · actor \(index) · shot \(k+1) · \(count) anchor comparisons · head \(rounded(head)) · head local \(rounded(face)) · arms \(rounded(arms)) · legs \(rounded(legs)) · other \(rounded(other))")
        }
    }

    /// Rebuild available spans from the two production clocks, independently
    /// of DirectorExpression.Window. Compare to the original model addresses.
    /// Evaluate the exact rows received from the painter. Use Bernstein
    /// weights for comparison with the engine's two linear blends.
    private static func registeredLips(_ plan:DirectorExpression,points:[Vec2],bounds:Rect) throws -> [[Vec2]] {
        guard !bounds.isEmpty,bounds.width>0 else { throw FilmRequestError.failed }
        var poses=[points],fields=0,affected=0
        for pose in plan.poses {
            var drawing=points,seen=Set<Int>()
            for row in pose {
                guard [3,4,8].contains(row.count) else { throw FilmRequestError.failed }
                let a=row[0],b=row.count==3 ? row[0] : row[1]
                guard a<=b,points.indices.contains(a),points.indices.contains(b) else { throw FilmRequestError.failed }
                let bend=row.count==8
                if bend { fields+=1;affected+=b-a+1 }
                for i in a...b {
                    guard seen.insert(i).inserted else { throw FilmRequestError.failed }
                    let x=min(1,max(0,0.5+(points[i].x-bounds.center.x)/bounds.width)),s=1-x
                    func component(_ n:Int) -> Double {
                        if !bend { return Double(row[row.count-2+n]) }
                        return s*s*Double(row[n+2])+2*s*x*Double(row[n+4])+x*x*Double(row[n+6])
                    }
                    drawing[i]+=Vec2(component(0),component(1))*(bounds.width/1000)
                }
            }
            poses.append(drawing)
        }
        print("Online lip bends · \(fields) authored fields · \(affected) points")
        return poses
    }

    func checkPauses(_ p:Project,board:DirectorBoard,cuts:[Range<Int>],banks:[Int:[[VectorShape]]],
                     slots:[FilmAgentStory.VoicePlan.Slot],picture:[FilmAgentStory.VoicePlan.Slot],
                     roles:[Int:Int],voice:FilmAgentStory.VoicePlan,overlap:Set<Int>) throws {
        for (actor,ranges) in board.inkSpeech ?? [:] {
            let invalid=FilmRequestError.failed
            guard let plan=signedExpressions.first(where:{ $0.actor==actor }),
                  let bank=banks[actor],bank.count==4,board.cast.indices.contains(actor),
                  slots.count==picture.count,
                  let owner=p.layers.first(where:{ $0.kind == .switchLayer && $0.name==board.cast[actor].name+" · 口型" }),
                  owner.childIDs.count==4,owner.anim.switchIndex.isDiscrete else { throw invalid }
            if let id=plan.rounded {
                guard (1...3).contains(id),let original=p.layer(owner.childIDs[id]),
                      original.art?.shapes==bank[id] else { throw invalid }
                print("Online rounded vowel · actor \(actor) · selected existing cel \(id) · original contours")
            }
            var locked=Set<Int>()
            for i in slots.indices where roles[i]==actor {
                let audio=slots[i].frames
                if voice.novelSpeakers,voice.speakingBeats.indices.contains(i),!overlap.contains(i),
                   audio==picture[i].frames {
                    let shot=FilmAgentStory.authoredShotIndex(voice.speakingBeats[i],count:voice.beatCount)
                    guard cuts.indices.contains(shot),cuts[shot].lowerBound==audio.lowerBound else { throw invalid }
                    let keep=audio.filter { cuts[shot].contains($0) }
                    locked.formUnion(keep)
                    print("Online dialogue clock · actor \(actor) · \(keep.count) in shot · \(audio.count-keep.count) additional frames available to record")
                } else {
                    locked.formUnion(audio)
                    locked.formUnion(picture[i].frames)
                }
            }
            guard Set(ranges.flatMap { Array($0) })==locked else { throw invalid }
            var spans=[Range<Int>]()
            for cut in cuts {
                var start=cut.lowerBound
                for f in cut.dropFirst() where locked.contains(f) != locked.contains(f-1) {
                    spans.append(start..<f)
                    start=f
                }
                spans.append(start..<cut.upperBound)
            }
            for j in 0..<4 {
                guard let child=p.layer(owner.childIDs[j]),child.parentID==owner.id,
                      child.art?.shapes==bank[j],j==0 || child.pointAnimation==nil else { throw invalid }
            }
            guard let cel=p.layer(owner.childIDs[0]) else { throw invalid }
            if plan.poses.isEmpty {
                guard cel.pointAnimation==nil else { throw invalid }
                print("Online dialogue rests · actor \(actor) · explicit hold · \(locked.count) protected frames")
                continue
            }
            guard cel.tags.contains("director:authored-lips:\(actor)"),let motion=cel.pointAnimation else { throw invalid }
            let base=PointEditing.points(in:VectorArt(shapes:bank[0])).map(\.position)
            for f in locked {
                for t in [p.frameClock.seconds(f),(Double(f)+0.5)/p.frameClock.rate] {
                    guard let actual=motion.positions(at:t),actual==base else { throw invalid }
                }
            }
            let drawings=try Self.registeredLips(plan,points:base,bounds:DirectorInk.paintBox(bank[0]))
            var peak=0.0,checked=0,travel=0.0
            for key in plan.keys {
                guard key.count>=3,spans.indices.contains(key[0]-1) else { throw invalid }
                let cut=spans[key[0]-1]
                let f=cut.lowerBound+Int((Double(cut.count-1)*Double(key[1])/100).rounded())
                guard !locked.contains(f),let actual=motion.positions(at:p.frameClock.seconds(f)),
                      actual.count==base.count else { throw invalid }
                guard drawings.indices.contains(key[2]) else { throw invalid }
                let expected=drawings[key[2]]
                for j in expected.indices {
                    peak=max(peak,actual[j].distance(to:expected[j]))
                    travel=max(travel,actual[j].distance(to:base[j]))
                    checked+=1
                }
            }
            guard checked>0,peak<0.0001,travel>0 else { throw invalid }
            print("Online dialogue pauses · actor \(actor) · \(locked.count) protected frames and half frames · 3 vowel cels intact · \(checked) points · travel \(travel) · peak error \(peak)")
        }
    }

    func checkStage(_ p:Project,board:DirectorBoard,sources:[DirectorStage.Source],sets:[String:DirectorScenery],
                    places:[String],cuts:[Range<Int>]) throws {
        let actors=sources.compactMap { source -> [DirectorPart]? in
            if case let .drawing(parts)=source { return parts }
            return nil
        }
        guard actors.count==sources.count,board.cast.count==actors.count else { throw FilmRequestError.failed }
        try Self.checkHandLinks(board,actors,p,cuts)
        var retired=[Int:Set<Int>]()
        for (index,actor) in actors.enumerated() {
            if board.measuredGrips,!board.boundObjects(index).isEmpty {
                guard let arm=actor.first(where:{ $0.joint=="近臂" }),let chain=arm.limb,let end=chain.end else {
                    throw FilmRequestError.failed
                }
                let delta=end-chain.tip,center=chain.tip+delta*0.65,limit=1.6*delta.length
                var samples=0,extent=0.0
                for (slot,shape) in arm.art.shapes.enumerated() {
                    if (arm.fingers ?? []).contains(where:{ $0.slots(in:arm.art)?.contains(slot)==true }) { continue }
                    for q in LiveCloth.polygon(shape) where (q-chain.tip).dot(delta)>0 {
                        guard chain.weights(at:q,from:arm.pivot)[2]>=0.999 else { continue }
                        let d=q-center
                        extent=max(extent,max(abs(d.x),abs(d.y)))
                        samples+=1
                    }
                }
                guard extent<=limit+0.0001 else { throw FilmRequestError.failed }
                print("Online palm extent · actor \(index) · \(samples) terminal points · \(extent)/\(limit)")
            }
            // Independently compare the primary project layers with submitted
            // names AND order. An identical stroke on a different part cannot
            // mask a reordered or missing layer.
            guard let root=p.layers.first(where:{ layer in
                layer.parentID==nil && layer.kind == .group && layer.order==30+index*50 &&
                layer.name==board.cast[index].name && !layer.tags.contains { $0.hasPrefix("director:angle:") }
            }) else { throw FilmRequestError.failed }
            // A mouth bank wraps the very same painted head in a face
            // group. Compare its inherited position in BOTH childIDs and
            // paint depth. Never count a mouth cel or a second copy.
            var drawn=[Layer]()
            for id in root.childIDs {
                guard let child=p.layer(id),child.parentID==root.id else { throw FilmRequestError.failed }
                if child.tags.contains("director:issued-layer") {
                    guard child.kind == .vector else { throw FilmRequestError.failed }
                    drawn.append(child)
                } else if child.kind == .group,child.name==root.name+" · 面部" {
                    guard let first=child.childIDs.first,let head=p.layer(first),
                          head.parentID==child.id,head.kind == .vector,head.name==root.name+" · 头",
                          head.order==child.order,head.tags.contains("director:issued-layer") else {
                        throw FilmRequestError.failed
                    }
                    drawn.append(head)
                }
            }
            let all=Set(p.descendants(ofLayer:root.id).filter { p.layer($0)?.tags.contains("director:issued-layer")==true })
            guard drawn.count==actor.count,Set(drawn.map(\.id))==all,drawn.map(\.name)==actor.map({ root.name+" · "+$0.joint }),
                  zip(drawn,drawn.dropFirst()).allSatisfy({ $0.order<$1.order }) else {
                print("Online layer order mismatch · actor \(index) · \(drawn.count)/\(actor.count)")
                throw FilmRequestError.failed
            }
            guard let floor=p.layers.first(where:{ $0.tags.contains("director:issued-floor:\(index)") }) else {
                throw FilmRequestError.failed
            }
            guard !p.layers.contains(where:{ $0.tags.contains("film-accent-drop") }) else {
                print("Online unissued drawing · actor overlay")
                throw FilmRequestError.failed
            }
            for (part,layer) in zip(actor,drawn) {
                if part.joint=="头",board.inkSpeech?[index]==nil,
                   let plan=signedExpressions.first(where:{ $0.actor==index }),!plan.poses.isEmpty {
                    guard layer.tags.contains("director:authored-lips:\(index)"),let motion=layer.pointAnimation,
                          let map=part.inkFace,!map.lips.isEmpty else { throw FilmRequestError.failed }
                    let points=PointEditing.points(in:part.art)
                    let addresses=points.indices.filter { map.lips.contains(points[$0].ref.shape) }
                    let bounds=DirectorInk.paintBox(map.lips.map { part.art.shapes[$0] })
                    let base=addresses.map { points[$0].position }
                    let drawings=try Self.registeredLips(plan,points:base,bounds:bounds)
                    var peak=0.0,checked=0
                    for key in plan.keys {
                        let cut=cuts[key[0]-1]
                        let f=cut.lowerBound+Int((Double(cut.count-1)*Double(key[1])/100).rounded())
                        guard let actual=motion.positions(at:p.frameClock.seconds(f)) else { throw FilmRequestError.failed }
                        for (index,slot) in addresses.enumerated() {
                            peak=max(peak,actual[slot].distance(to:drawings[key[2]][index]))
                            checked+=1
                        }
                    }
                    guard checked>0,peak<0.0001 else { throw FilmRequestError.failed }
                    print("Online expression projection · \(checked) points · peak error \(peak)")
                }
                if part.joint=="近臂",let name=board.boundObjects(index).first,
                   let commands=signedHandling[name]?.wrap,let slots=commands.replace,!slots.isEmpty {
                    guard board.boundObjects(index)==[name],commands==board.inkHandling?[name]?.wrap,
                          commands.split,commands.under?.isEmpty==false,Set(slots).count==slots.count,
                          let placed=layer.art,placed.shapes.count==part.art.shapes.count,
                          let limb=part.limb,let tip=limb.end else { throw FilmRequestError.failed }
                    let sent=Set(slots)
                    guard sent.isSubset(of:Set(part.art.shapes.indices)) else { throw FilmRequestError.failed }
                    let axis=tip-limb.tip,centre=limb.tip+axis*0.65
                    for (id,source) in part.art.shapes.enumerated() {
                        var expected=source
                        if sent.contains(id) {
                            let ring=LiveCloth.polygon(source)
                            guard !(part.fingers ?? []).contains(where:{ $0.slots(in:part.art)?.contains(id)==true }),
                                  !ring.isEmpty,ring.allSatisfy({ sample in
                                      max(abs(sample.x-centre.x),abs(sample.y-centre.y))<=axis.length*1.6+1e-6 &&
                                      (sample-limb.tip).dot(axis)>=(-0.4*axis.dot(axis)-1e-6)
                                  }) else { throw FilmRequestError.failed }
                            expected.opacity=0
                        }
                        guard Pigment(placed.shapes[id])==Pigment(expected) else { throw FilmRequestError.failed }
                    }
                    retired[index]=sent
                    print("Online hand retake · \(sent.count) withdrawn · \(placed.shapes.count-sent.count) exact marks preserved")
                }
                if let strip=part.trail {
                    try Self.checkStrip(strip,layer:layer,cuts:cuts,in:p)
                } else if part.joint=="衣带" || part.joint=="尾" {
                    guard layer.anim.rotation.keys.allSatisfy({ abs($0.value)<1e-8 }) else { throw FilmRequestError.failed }
                }
                if let local=part.inkMovement {
                    guard let owner=DirectorPartLayout.freeOwner(part.joint),layer.tags.contains("director:detail-of:"+owner) else {
                        throw FilmRequestError.failed
                    }
                    try Self.checkInkMotion(local,attachment:nil,layer:layer,shots:cuts,rate:p.frameClock.rate)
                    var exposed=[Int]()
                    let opacity=layer.anim.opacity
                    for (i,cut) in cuts.enumerated() {
                        let start=p.frameClock.seconds(cut.lowerBound)
                        let end=p.frameClock.seconds(cut.upperBound-1)
                        // The entire baked channel has only step and linear
                        // segments, so extrema must be endpoints or keys.
                        if opacity.value(at:start)>1e-7 || opacity.value(at:end)>1e-7 ||
                            opacity.keys.contains(where:{ $0.time>=start && $0.time<=end && $0.value>1e-7 }) {
                            exposed.append(i+1)
                        }
                    }
                    let cue=board.movingInk?.first(where:{ $0.actor==index && $0.part==part.joint })
                    if let range=cue?.visible {
                        guard range.count==2,range[0]==exposed.first,range[1]==exposed.last else {
                            throw FilmRequestError.failed
                        }
                    }
                    print("Online actor layer · \(local.keys.count) poses · \(local.opacity?.count ?? 0) exposure keys")
                    print("Online attachment timing · \(exposed) exposed · directed range \(cue?.visible ?? []) · motion starts in shot \(local.keys.first?.first ?? 0)")
                }
            }
            for cue in board.movingInk ?? [] where cue.actor==index {
                guard let piece=actor.first(where:{ $0.joint==cue.part }),
                      let keys=piece.inkMovement?.keys ?? piece.trail?.keys else { throw FilmRequestError.failed }
                let alpha=piece.inkMovement?.opacity ?? Array(repeating:100,count:keys.count)
                guard alpha.count==keys.count else { throw FilmRequestError.failed }
                for shot in cue.shots {
                    let indices=keys.indices.filter { keys[$0].first==shot }
                    guard let a=indices.first,let b=indices.last,keys[a].count>=4,keys[b].count>=4,
                          keys[a][1]==0,keys[b][1]==100,indices.contains(where:{ alpha[$0]>0 }),
                          indices.contains(where:{ alpha[$0] != alpha[a] || keys[$0].dropFirst(2) != keys[a].dropFirst(2) })
                    else { throw FilmRequestError.failed }
                }
                print("Online moving paint match · actor \(index) · \(piece.joint) · \(cue.shots) · \(keys.count) verified keys")
            }
            try Self.actingTravel(p,cuts:cuts,index:index,root:root,parts:actor,layers:drawn)
            let submitted=actor.first { $0.joint=="躯干" }?.floorInk
            let owner="director:foot-shadow-owner:"+root.id.uuidString
            guard floor.art?.shapes==submitted?.shapes,floor.pivot == .zero,
                  floor.kind == (submitted==nil ? .group : .vector),
                  !p.layers.contains(where:{ $0.tags.contains(owner) }) else { throw FilmRequestError.failed }
            print("Online ground match · actor \(index) · \(submitted?.shapes.count ?? 0) authored paths · no added contact stamps")
            let free=actor.filter { DirectorPartLayout.freeOwner($0.joint) != nil }.count
            print("Online layer order · actor \(index) · \(drawn.count) submitted layers · \(free) numbered attachments")
            guard let expected=board.cast[index].visibleEyes else { continue }
            let head=actor.first { $0.joint=="头" }
            let groups=head?.eyeGroups ?? head?.profileEye.map { [$0] } ?? []
            let moving=groups.filter { $0.pupil>0 }.count
            print("Online exposure · actor \(index) · \(expected) planned · \(groups.count) drawn · \(moving) articulated pupils")
            guard groups.count==expected else { throw FilmRequestError.failed }
        }
        try checkArchive(scenery:Array(sets.values),props:[],actors:actors)
        // A facial rig may split the eye bank onto its own layer. Compare
        // curves on the actual layers independently of any bone transforms.
        try board.requireInkProps()
        let floating=p.layers.filter { layer in
            layer.tags.contains("prop") && !layer.tags.contains("director:shared-lift") &&
                !layer.tags.contains(where:{ $0.hasPrefix("film-prop:") })
        }
        guard floating.isEmpty else {
            print("Online stage · \(floating.count) unassigned props")
            throw FilmRequestError.failed
        }
        print("Online objects · \(Set(board.shots.compactMap(\.prop)).count) physical props · no decorative animation")
        var plates=0,ink=0,glazed=0,opacityKeys=0
        var axisProbes=0,colourKeys=0,axisDrift=0.0
        for (name,set) in sets {
            let original=try set.layers()
            for piece in set.pieces {
                guard let layer=p.layers.first(where:{ $0.tags.contains("film-set:"+name) &&
                      $0.tags.contains("film-original-set") && $0.tags.contains("film-direct-ink") && $0.name==name+" · "+piece.name }),
                      let shapes=layer.art?.shapes,
                      shapes.map(\.commands)==DirectorPart("",0,0,piece.paths.joined(separator:"\n")).art.shapes.map(\.commands) else {
                    print("Online stage · scenery geometry mismatch")
                    throw FilmRequestError.failed
                }
                guard let model=original.first(where:{ $0.name==piece.name }),
                      let colours=model.art?.shapes,colours.count==shapes.count else {
                    print("Online stage · missing paint ledger")
                    throw FilmRequestError.failed
                }
                // layers() creates new UUIDs even for a single held exposure.
                // Compare time, opacity and all interpolation / track state
                // exactly. Key identity is local to an assembly.
                let actual=layer.anim.opacity
                var expected=model.anim.opacity
                guard expected.keys.count==actual.keys.count else {
                    print("Online stage · changed opacity key count")
                    throw FilmRequestError.failed
                }
                for j in expected.keys.indices { expected.keys[j].id=actual.keys[j].id }
                guard actual==expected,
                      abs(actual.value(at:0)-Double(piece.opacity ?? 100)/100)<1e-9 else {
                    print("Online stage · changed opacity")
                    throw FilmRequestError.failed
                }
                opacityKeys+=actual.keys.count
                for j in shapes.indices {
                    let pigment=Pigment(colours[j]),applied=Pigment(shapes[j])
                    guard pigment==applied else {
                        print("Online stage · changed scene paint · layer \(plates) row \(j) · \(pigment.disagreement(applied))")
                        throw FilmRequestError.failed
                    }
                }
                // Decode the *stored* stops independently of the
                // generator including the 8-bit opacity quantisation.
                func verifyOpacity(_ wash:DirectorFinish.Wash,_ slot:Int) throws {
                    let ramp=wash.ramp ?? []
                    guard wash.alpha != nil || wash.end != nil || ramp.contains(where:{ $0.alpha != nil }) else { return }
                    let a=wash.alpha ?? 100,b=wash.end ?? a
                    var levels=[a]
                    for key in ramp {
                        let t=Double(key.at)/100
                        let linear=Int(floor(Double(a)+(Double(b)-Double(a))*t+0.50000001))
                        levels.append(key.alpha ?? linear)
                    }
                    levels.append(b)
                    guard let stops=shapes[slot].gradient?.stops else {
                        guard levels.allSatisfy({ $0==a }),abs(shapes[slot].opacity*100-Double(a))<1e-6 else {
                            throw FilmRequestError.failed
                        }
                        return
                    }
                    guard stops.count==levels.count else { throw FilmRequestError.failed }
                    for (stop,pct) in zip(stops,levels) {
                        let stored=HexColor.parse(stop.hex).a
                        let expected=Double((pct*255+50)/100)/255
                        guard abs(stored-expected)<1e-6 else { throw FilmRequestError.failed }
                    }
                    if ramp.contains(where:{ $0.alpha != nil }) {
                        print("Online opacity stops · path \(slot) · \(levels) percent · matched")
                    }
                }
                for light in piece.lights ?? [] {
                    if let wash=try light.pigment() { try verifyOpacity(wash,light.path) }
                }
                for band in piece.washes ?? [] {
                    for index in try band.indices(shapes.count) {
                        if band.wash.via==nil,band.wash.peak==nil { try verifyOpacity(band.wash,index) }
                        var issued=DirectorPart("",0,0,piece.paths[index]).art.shapes
                        guard issued.count==1 else { throw FilmRequestError.failed }
                        try band.wash.paint(&issued[0],scene:true)
                        if let line=band.wash.axis {
                            guard line.count==4,let field=shapes[index].gradient,!field.isRadial,
                                  let start=field.start,let end=field.end else { throw FilmRequestError.failed }
                            let box=DirectorInk.paintBox([shapes[index]])
                            let origin=Vec2(Double(line[0]),Double(line[1]))
                            let physical=Vec2(Double(line[2]),Double(line[3]))-origin
                            let axis=end-start
                            guard physical.length>0,axis.length>0 else { throw FilmRequestError.failed }
                            for uv in [Vec2(0,0),Vec2(1,0),Vec2(0,1),Vec2(1,1),Vec2(0.5,0.5)] {
                                let xy=Vec2(box.minX+box.width*uv.x,box.minY+box.height*uv.y)
                                let target=(xy-origin).dot(physical)/physical.dot(physical)
                                let actual=(uv-start).dot(axis)/axis.dot(axis)
                                axisDrift=max(axisDrift,abs(actual-target))
                                guard actual.isFinite,axisDrift<=1e-6 else { throw FilmRequestError.failed }
                                axisProbes+=1
                            }
                        }
                        if let steps=band.wash.ramp {
                            guard let stops=shapes[index].gradient?.stops,stops.count==steps.count+2 else {
                                throw FilmRequestError.failed
                            }
                            for (i,step) in steps.enumerated() {
                                let actual=stops[i+1]
                                let hex=String(actual.hex.dropFirst().prefix(6)).uppercased()
                                guard abs(actual.offset*100-Double(step.at))<1e-6,
                                      hex==step.rgb.trimmingCharacters(in:CharacterSet(charactersIn:"#")).uppercased() else {
                                    throw FilmRequestError.failed
                                }
                                colourKeys+=1
                            }
                        }
                        guard issued[0].opacity==shapes[index].opacity,
                              issued[0].gradient==shapes[index].gradient else {
                            print("Online stage · glaze mismatch")
                            throw FilmRequestError.failed
                        }
                        glazed+=1
                    }
                }
                if let motion=piece.movement {
                    let local=places.indices.compactMap { places[$0]==name ? cuts[$0] : nil }
                    try Self.checkInkMotion(motion,attachment:piece.attachment,layer:layer,shots:local,rate:p.frameClock.rate)
                    if let joins=motion.joins,!joins.isEmpty {
                        try Self.checkStageJoins(joins,layer:layer,at:local,in:p,place:name)
                    }
                }
                plates+=1
                ink+=shapes.count
            }
        }
        let visibleBanks=p.layers.compactMap { $0.art?.shapes }.flatMap { $0 }
        var available=[Pigment:Int]()
        for shape in visibleBanks { available[Pigment(shape),default:0]+=1 }
        var count=0,toned=0
        for (index,actor) in actors.enumerated() {
            for part in actor {
                var matched=0
                for (id,original) in part.art.shapes.enumerated() {
                    var shape=original
                    if part.joint=="近臂",retired[index]?.contains(id)==true { shape.opacity=0 }
                    let key=Pigment(shape)
                    guard let left=available[key],left>0 else {
                        let witness=available.keys.first { $0.path==key.path && available[$0,default:0]>0 }
                        let detail=witness.map { key.disagreement($0) } ?? "no unclaimed path"
                        print("Online stage · layer \(part.inkIndex ?? -1) row \(matched) · \(detail)")
                        break
                    }
                    available[key]=left-1
                    if shape.gradient != nil || shape.opacity != 1 { toned+=1 }
                    matched+=1
                }
                guard matched==part.art.shapes.count else {
                    print("Online stage · character pigment or geometry mismatch · \(matched)/\(part.art.shapes.count)")
                    throw FilmRequestError.failed
                }
                count+=matched
            }
        }
        print("Online exposures · \(opacityKeys) scenery opacity keys · exact time, value, interpolation")
        print("Online pigment · \(ink) scenery · \(count) character · \(toned) shaded actor strokes · exact through assembly")
        if axisProbes>0 || colourKeys>0 {
            print("Online canvas light · \(axisProbes) axis samples · \(colourKeys) colour keys · maximum error \(axisDrift)")
        }
        print("Online stage match · \(plates) background layers · \(ink) background paths · \(glazed) washes · \(count) character paths")
    }

    func complete() -> Bool {
        !stages.contains("preset") && stages.isSuperset(of:["adaptation","director","review","scenery","character"]) &&
            accepted[.scenery] != nil && accepted[.character] != nil && (!stages.contains("prop") || accepted[.prop] != nil)
    }

    /// Report only fixed categories, never the trace itself. A correction
    /// can contain the director's own field names and production notes.
    static func drawingFailure(_ detail:String,notes:String) {
        let codes=["movement 归属错误","movement 格式不符","movement.mount","movement.joins","转轴","foreground","景深","inserts","gaze","ground","opacity","light","landmark","镂空","图层","上限","重复","透明度","可见眼眉","两眼","分组","精绘","虹膜","主景特写","movement","盖面","铰链","路径","口型","板层","轮廓","颈部","眼球","膝","画幅","交接","肢体","手指","接缝",
                   "色面","投影","RGB","字段","关节","角色","布景","道具","服饰","笔触","T 须","旧格式字段","空层","超过 1200","轴点","承托面","折返","遮挡","近景","景层","原画","JSON"]
        let flags=codes.filter(detail.contains).joined(separator:" / ")
        let count=notes.components(separatedBy:"paths[").count-1
        print("Online drawing rejection · \(flags) · bad rows \(count)")
        for line in notes.split(separator:"\n") where line.hasPrefix("layer ") {
            let words=line.split(separator:" ")
            if words.count>3 {
                let n=words.count>5 && words[5]=="numbers" ? String(words[4]) : "-"
                print("Online row · \(words[1]) \(words[2]) \(words[3]) · numbers \(n)")
            }
        }
    }

    static func rejection(_ detail:String) {
        if let opening=detail.range(of:"字段 \""),
           let closing=detail[opening.upperBound...].firstIndex(of:"\"") {
            let fields=["flight","release","arrival","rise","spin","freePerformance","grasp","eyeTracks","inkFocus","exposure","center","grips","body","steps","contact","actions","shot","actor","curves","joint","keys","at","link","edits","local","alpha","end","radial","angle","via","tones","first","count","fixed","eyes","brow","paths","mouths","runs","to","on","wash","slot","size","skin","iris","features","hair","degrees","coat","trousers","accent","metal",
                        "build","stance","hem","fabric","position","face","thread","shape","length","jaw","noseTip",
                        "cheek","chin","midface","bridge","age","maturity","templeSilver","brows","eyelids",
                        "garment","emblem","collar","neckwear","footwear","upper","sole","kind","tint","boards","form","turn","lean","ease","taper","upperArm","view",
                        "portrait","threeQuarter","bangs","part","fringe","locks","color","figure",
                        "mood","detail","peak","reaction","held","casework","noun","actor","paint","layout"]
            let path=detail[opening.upperBound..<closing]
            let segments=path.split { !$0.isLetter }.map(String.init)
            if let field=segments.last(where:{ fields.contains($0) }) {
                let kind=detail.contains("必需的字段") ? "missing" : "invalid"
                print("Online \(kind) field · \(field)")
            }
        }
        let known=["重心复核","原创身体曲线","flight","freePerformance","抛接时钟","brush 第","笔尖越界","brush 一笔","固定转轴没有静止支点","固定转轴需要 pivot","固定转轴不能平移","固定转轴的运动","grasp","单人持物","support 需要","support 仅用于","support 超出容量","实际填色没有可靠","转轴只允许","复核只提交","exposure.center","exposure.depth","复核时请保留","仍不可达","个握点落在","原稿物件","遮住角色头部","共同抬举","共同推拉","需要保持已有接触","动作与已有","actions 只能","动作数超出","eyeTracks","inkFocus","特写复核","身体轨迹","空闲关节","独立的近臂","双人接触","faceSurface","落在可见脸面","接切姿势","相邻关键帧","原创动作","原创表演","双人道具交互","共同握点轨迹","握点落在","双人道具请","contact 需要","向上的位移","共同搬运需要","共同抬举只支持","步幅","手掌 IK","没有持有人","值为单行字符串","一一对应","仅提交 propDesigns","修订后的 movement","未覆盖选中笔画","选中的笔迹都落在","场景层不能在","movement.run","movement.pivot",
                   "movement.pins","movement.keys","movement 本场","场景 movement","局部画板","层的动作","局部特写坐标","brush 只接受","笔刷色阶","关节曲线","接切与场地","动作在","镜头时长","关节动作","演员的完整关节","相邻关键帧","pose","wash.radial","wash 仅画单色","wash 颜色","wash 范围越界","wash 需标明","edit","接切姿势","link=true","tones","wash","quad","选区引用","特写原画","未能对准模型","未锁定","原色","独立层","精绘眼白","虹膜移动","精绘需要","精绘不能","精绘眼眉","精绘第","精绘需","特写与已定稿","特写需有","轴长","盖面须","lid.","局部重画","T 参数","R 需要","精描第","精描需要","精描","changes","口型","开口","主景特写","场景 movement","运动色层","T 笔画","请绘制 4 个","请直接逐层绘制","T 须","角色第","笔触指令","x -240","开合动作需要模型","盖面索引","铰链","笔起的盖面","基础形体","肩颈","可见面积","掌面","可见明暗面","头部","重心动作无法执行","拉上拉链，与","拉上拉链","衣物拉片","局部返修","返修必须","首镜 location","手持物","propDesigns","timeout","auth","request-cancelled","configuration","connection","tls","response-limit",
                   "HTTP 400","HTTP 404","HTTP 408","HTTP 413","HTTP 429","HTTP 500","HTTP 502","HTTP 503","HTTP 504",
                   "HTTP 4","HTTP 5","剧情成片的总片长","模型输出参数缺失",
                   "response-format","output-limit","transport","输出上限","合法的 JSON","完整 JSON",
                   "必需的字段","字段","可见填色过碎","指根落在掌面","手指的外轮廓","无法够到指定脚踝位置","骨盆无法平顺补偿","角色图形不完整","角色轮廓过密","新增服饰和发型层","角色比例","全身绘制","全身原画","量体 features","量体颜色","人像眼眶","人像参数","眼眉范围","虹膜超出","人像超出","斜侧人像","threeQuarter.maturity","threeQuarter.templeSilver","上衣的宽松量","地标","近臂","手指",
                   "演员站位","景深缺失","layout.vanish","layout.horizon","layout.lightX","layout.wetness",
                   "layout.shadow","layout.air","layout.light","layout.accent","paint.x","paint.y","paint.size","paint.rise",
                   "paint.ticks","paint.minute","paint.tiers","paint.tint","paint.trim","paint.roofs","paint.watch",
                   "paint.kind","paint.clouds","paint.stone","paint.boards","paint.overhead","paint.sconces","paint.source","paint.opacity","须引用前面",
                   "仰视的悬挂物","岸边缺少","主景缺少","只画在","景层顺序","分镜遗漏了","转身","灯的光晕",
                   "演员动作","镜头的移动","拍摄时长","总帧数","不应改动","需要带","叙事顺序","必须使用原文",
                   "倒影需引用","分层过密","透视布景超过","铺装的远端","拱廊近端","绑定","轮廓","景层名称","中景标志","三种景层","中景 landmark",
                   "鞋子特写需要角色","鞋子特写只拍","双脚固定时骨盆","原创身体动作需要","paint.mark","远灯 beacon 被遮住","远灯 beacon 参数不符","远灯 beacon 要用独立","远灯 beacon","材质细节","痕迹","paint.ignite","主钟的表盘","主景缺少悬挂空间","局部特写只用于","双人表演特写","主灯玻璃","主灯需要","可见远/中/近景","手机校核预算","可见承托面","遮住表演区域","光晕需要独立图层",
                   "特写窗口","特写选区","特写精绘","可见眼眉","visibleEyes","精绘眼眉","精绘眼白","精绘需保留","头部尺寸","局部画板","口型","头缺少相接的宽亮暗面","躯干缺少相接的宽亮暗面","缺少相接的宽亮暗面","缺少必选角色","players","人物反应","手持物","propAction","faceBeat.settle","faceBeat","originalLook","标记的眼睛或可动瞳孔","颈部在轴点","肢体轴点","骨节之间","没有可核对的体积","原画精制","眼眉分组","头身","发型分层","角色绘制",
                   "paint.travel","车船运动","渡轮需要","站台需要","轨道、列车","先画 lake","handPace","handBeat","逐指动作","手部特写","视角切换","静候角色","保持站位","局部特写","机位 lens","cameraTiming","gestureTiming","原创动作","时长权重","片名、场景","句号分镜","分镜缺少","总帧数","描述 beat","原创场景名","镜头长度","演员数量",
                   "移焦","景层核验","图层、路径或画幅","台词角色未在分镜中找到","镜头数量与对白不一致",
                   "局部特写","物件特写","手部特写","道具互动","需要按角色顺序","机位 lens","角色顺序",
                   "机位仅支持","站位不能","时长权重","分镜需要","镜头需要","不能改变","角色人数","每个镜头",
                   "分镜必须恰好","分镜与","镜头必须","actorView","turnIntoView","listenerReaction","originalPerformance","镜头顺序",
                   "台词角色与表演提示有歧义","分镜讲的是另一个故事","没有可说台词的角色","请在对白前写明说话角色",
                   "axes","resize","SPAN","movement.timing","成组","眼部","校验失败"]
        if let marker=detail.range(of:"当前约 "),detail.contains("中景标志") {
            let digits=detail[marker.upperBound...].prefix(6).prefix { $0.isASCII && $0.isNumber }
            if let n=Int(digits),(0...432).contains(n) { print("Online landmark · \(n) cells") }
        }
        if let marker=detail.range(of:"实际可见远/中/近景格数 ") {
            let numbers=detail[marker.upperBound...].prefix(12).prefix { $0=="/" || $0.isASCII && $0.isNumber }
            let layers=numbers.split(separator:"/").compactMap { Int($0) }
            if layers.count==3,layers.allSatisfy({ (0...432).contains($0) }) {
                print("Online coverage · far mid near \(layers) · minimum [24, 24, 8]")
            }
        }
        guard let code=known.first(where:detail.contains) else { return }
        print("Online diagnostic · \(code)")
    }

    // The four-arc white has two lower cubics. A smile can make their
    // common tangent oblique. Compare turns along the contour, independent
    // of the projected eye's direction and of the head's vertical motion.
    private static func lowerTurn(_ shape:VectorShape) -> Double? {
        let path=shape.commands
        guard path.count==6,case .cubic(_,_,let a)=path[2],
              case .cubic(let b,let c,let d)=path[3],
              case .cubic(let e,let f,let g)=path[4] else { return nil }
        let line=[a,b,c,d,e,f,g]
        let sign=a.x>g.x ? 1.0 : -1.0
        var least=1.0
        for i in 1..<6 {
            let x=(line[i]-line[i-1]).normalized
            let y=(line[i+1]-line[i]).normalized
            least=min(least,sign*(x.x*y.y-x.y*y.x))
        }
        return least
    }

    /// Inspect the point keys staged by the app, including in-betweens
    /// that do not happen to be among the director's preview samples.
    /// A shot with no blink is legitimate and supplies no closure evidence.
    static func inspectLids(_ project:Project) throws {
        let clock=project.frameClock
        var eyes=0,closed=0,columns=0,transitions=0,frames=Set<Int>()
        var pairedGlints=0,joins=0
        var arcs=0,narrowed=0
        var tightest=1.0,coverage=0.0,advance=0.0
        var narrowest:Double?
        for head in project.layers where head.tags.contains(DirectorStage.eyeTag) {
            guard let art=head.art,let track=head.pointAnimation else { continue }
            let refs=PointEditing.points(in:art)
            for index in art.shapes.indices where index>=3 &&
                art.shapes[index].gradient?.stops?.map(\.offset)==DirectorPortrait.archedLid {
                let group=DirectorPart.EyeGroup(first:index-1,eye:5,brow:1,pupil:3)
                guard let aperture=DirectorPortrait.IrisShutter(art:art,eye:group),
                      DirectorPortrait.LidContact(art:art,group:group,shutter:aperture) != nil else { continue }
                eyes+=1
                let glint=VectorArt(shapes:[art.shapes[index+3]])
                let paired=["MCLQQLCCZ","MCLLLQQLCCZ"].contains(glint.pointTopology[0])
                if paired { pairedGlints+=1 }
                let white=refs.indices.filter { refs[$0].ref.shape==index }
                let restWhite=VectorArt(shapes:[art.shapes[index]])
                let path=art.shapes[index].commands
                if path.count==6,case .cubic(_,_,let a)=path[2],case .cubic(_,_,let b)=path[3],
                   case .cubic(_,_,let c)=path[4] {
                    let span=a.distance(to:c)
                    guard span>0.5 else { throw FilmRequestError.failed }
                    let sag=b.distanceToSegment(a,c)
                    print("Online lower rim · span \(span) · rise \(sag) · relative \(sag/span)")
                }
                let smooth=(lowerTurn(art.shapes[index]) ?? -1) > -1e-7
                let open=aperture.opening.bounds.height
                let base=Rect.bounding(points:LiveCloth.polygon(art.shapes[index+1]))
                if smooth,let first=track.keys.first,let last=track.keys.last {
                    let start=Int((first.time*clock.rate*2).rounded())
                    let end=Int((last.time*clock.rate*2).rounded())
                    for tick in start...end {
                        guard let row=track.positions(at:Double(tick)/(2*clock.rate)),
                              let ink=restWhite.replacingPositions(white.map { row[$0] }),
                              let turn=lowerTurn(ink.shapes[0]) else { throw FilmRequestError.failed }
                        if turn < -0.0001 {
                            print("Online lower lid · reversed bend at half frame \(tick) · \(turn)")
                            throw FilmRequestError.failed
                        }
                        tightest=min(tightest,turn)
                        arcs+=1
                    }
                }
                var neighbors=Set<Int>()
                for key in track.keys {
                    let bounds=Rect.bounding(points:white.map { key.positions[$0] })
                    guard bounds.height<1e-6 else { continue }
                    let frame=Int((key.time*clock.rate).rounded())
                    frames.insert(frame)
                    neighbors.formUnion((2*frame-4)...(2*frame+4))
                    guard let pose=art.replacingPositions(key.positions) else { throw FilmRequestError.failed }
                    let lines=(index-3...index-1).map { LiveCloth.polygon(pose.shapes[$0]) }
                    // Sample the central stroke away from the terminal
                    // flicks. Two hits delimit the upper and lower edges.
                    for step in 4...8 {
                        let x=bounds.minX+bounds.width*Double(step)/12
                        let hits=lines.map { line -> [Double] in
                            var values=[Double]()
                            guard var a=line.last else { return [] }
                            for b in line {
                                if (a.x<=x) != (b.x<=x) {
                                    values.append(a.y+(x-a.x)*(b.y-a.y)/(b.x-a.x))
                                }
                                a=b
                            }
                            return values.sorted()
                        }
                        guard hits[2].count==2,let upper=hits[0].last,let lower=hits[1].first,
                              upper<hits[2][0],hits[2][0]<hits[2][1],hits[2][1]<lower else {
                            print("Online eyelids · intersecting ink at frame \(frame)")
                            throw FilmRequestError.failed
                        }
                        columns+=1
                    }
                    closed+=1
                }
                for tick in neighbors.sorted() where tick>=0 {
                    let time=Double(tick)/(clock.rate*2)
                    guard let points=track.positions(at:time),
                          Rect.bounding(points:white.map { points[$0] }).height>1e-6,
                          let pose=art.replacingPositions(points) else { continue }
                    let visible=DirectorDrawing.Retouch.paintCoverage(.init(shapes:[pose.shapes[index]]),tolerance:0)
                    let disk=DirectorDrawing.Retouch.paintCoverage(.init(shapes:[pose.shapes[index+1]]),tolerance:0)
                    let pigments=VectorArt(shapes:Array(pose.shapes[(index+1)...(index+3)]))
                    let glint=VectorArt(shapes:[pose.shapes[index+3]])
                    guard PointEditing.points(in:pigments).allSatisfy({ visible($0.position) }),
                          PointEditing.points(in:glint).allSatisfy({ disk($0.position) }) else {
                        print("Online eyelids · exposed ink outside eye at half frame \(tick)")
                        throw FilmRequestError.failed
                    }
                    let height=Rect.bounding(points:LiveCloth.polygon(pose.shapes[index])).height
                    if height>0.12*open,height<0.62*open {
                        let rim=Rect.bounding(points:LiveCloth.polygon(pose.shapes[index+1]))
                        let pigment=LiveCloth.polygon(pose.shapes[index+2])
                        guard pigment.allSatisfy(disk) else {
                            print("Online iris · pigment crossed the limbal ring at half frame \(tick)")
                            throw FilmRequestError.failed
                        }
                        // Uniformly squashing both shapes leaves this
                        // fraction unchanged. A cropped iris fills more
                        // of the remaining gap at partial closure.
                        let fraction=rim.height/height
                        coverage=max(coverage,fraction)
                        advance=max(advance,fraction-base.height/open)
                        narrowed+=1
                    }
                    if paired {
                        // The two patches share a retraced edge. Its
                        // endpoints must coincide even between keys.
                        let path=glint.shapes[0].commands
                        guard case .move(let a)=path[0],case .quad(_,let b)=path[path.count-5],
                              case .line(let c)=path[path.count-4],case .cubic(_,_,let d)=path[path.count-2],
                              a.distance(to:b)<1e-6,c.distance(to:d)<1e-6 else { throw FilmRequestError.failed }
                        joins+=1
                    }
                    // Read the upper rim at the white's own apex. An
                    // inner tip or flick can falsely enlarge a bounds test.
                    if Rect.bounding(points:white.map { points[$0] }).height<aperture.opening.bounds.height*0.80,
                       case .cubic(_,_,let peak)=pose.shapes[index].commands[1] {
                        let line=LiveCloth.polygon(pose.shapes[index-1])
                        var upper=Double.infinity
                        for (a,b) in zip(line,line.dropFirst()) where (a.x<=peak.x) != (b.x<=peak.x) {
                            upper=min(upper,a.y+(peak.x-a.x)*(b.y-a.y)/(b.x-a.x))
                        }
                        guard upper.isFinite,upper<peak.y else {
                            print("Online eyelids · upper rim lost at half frame \(tick) · separation \(peak.y-upper)")
                            throw FilmRequestError.failed
                        }
                        let width=(peak.y-upper)/aperture.opening.bounds.height
                        narrowest=min(narrowest ?? width,width)
                    }
                    transitions+=1
                }
            }
        }
        guard eyes>0 else { return }
        print("Online eyelids · \(eyes) eyes · \(closed) closed · \(columns) sections · \(transitions) transitions")
        if arcs>0 { print("Online lower lid · \(arcs) samples · minimum signed turn \(tightest)") }
        if narrowed>0 {
            print("Online partial blink · \(narrowed) samples · peak fill \(coverage) · largest increase over rest \(advance)")
        }
        if pairedGlints>0 { print("Online catchlights · \(pairedGlints) pairs · \(joins) moving joins") }
        if let narrowest {
            print("Online eyelids · minimum rim per 1000 open height · \(Int((1000*narrowest).rounded()))")
        }
        // Retain only unaltered engine output. Do not enqueue additional
        // previews or change the number required for the online pass.
        if let frame=frames.min(),let path=ProcessInfo.processInfo.environment["ANIMUSE_GLM54_PREVIEWS"],!path.isEmpty {
            let folder=URL(fileURLWithPath:path,isDirectory:true).appendingPathComponent("eyes")
            try FileManager.default.createDirectory(at:folder,withIntermediateDirectories:true)
            // Save both the descent and the first fully reopened frame.
            let candidates=Set(frames.sorted().prefix(4).flatMap { ($0-2)...($0+3) })
            for f in candidates.sorted() where f>=max(0,frame-2) && clock.seconds(f)<project.duration {
                let data=try StandaloneSVG.encode(project,time:clock.seconds(f))
                let file=folder.appendingPathComponent("frame-\(f)-\(UUID().uuidString).svg")
                try data.write(to:file,options:.withoutOverwriting)
            }
        }
    }

    // Check the finished native layers. The fixture, the masked skin
    // wash and the inverse shadow must share one exposure at subframes.
    static func inspectReceivers(_ p:Project,lamp:Layer) throws {
        guard lamp.tags.contains("film-design-landmark"),let halo=lamp.art?.shapes.first else { return }
        let source="director:lamp-source:"+lamp.id.uuidString
        let fills=p.layers.filter { $0.tags.contains(source) && $0.tags.contains("director:lamp-fill") }
        let dark=p.layers.filter { $0.tags.contains(source) && $0.tags.contains("director:lamp-dim") }
        let rising=lamp.tags.contains("film-lamp-rise")
        let target=Rect.bounding(points:LiveCloth.polygon(halo)).center
        var faces=0,palms=0,checks=0,directions=0
        for layer in fills {
            guard let parent=layer.parentID,let part=p.layer(parent),let bone=layer.boundBoneIDs.first,
                  part.boundBoneIDs.last==bone,layer.maskStencils.map(\.source)==[parent],
                  layer.timelineBlock==lamp.timelineBlock,layer.blendMode == .screen,
                  let paint=layer.art?.shapes.first,let base=paint.gradient else { throw FilmRequestError.failed }
            if part.tags.contains("director:body:头") { faces+=1 }
            let hand=part.boundBoneIDs.count==3
            if hand { palms+=1 }
            let dim=dark.first { $0.parentID==parent }
            if rising {
                guard dim?.blendMode == .multiply,dim?.maskStencils.map(\.source)==[parent],
                      dim?.timelineBlock==lamp.timelineBlock else { throw FilmRequestError.failed }
            }
            for key in paint.paintStyle?.keys ?? [PaintKey(time:0,gradient:base)] {
                let pose=Pose(project:p,time:key.time)
                guard let m=pose.layerTransform[parent],let start=key.gradient.start,let end=key.gradient.end else {
                    throw FilmRequestError.failed
                }
                let world=m * pose.skinMatrix(forBone:bone) * (part.rigidBindOffset ?? .identity)
                let box=hand ? layer.bounds : part.bounds
                let axis=hand ? start-Vec2(0.5,0.5) : start-end
                let dx=Vec2(box.width*axis.x,box.height*axis.y)
                let centre=world.apply(box.center)
                guard (world.apply(box.center+dx)-centre).dot(target-centre)>0,
                      HexColor.parse(key.gradient.fromHex).a>HexColor.parse(key.gradient.toHex).a else {
                    print("Online receivers · illumination faces away from lamp")
                    throw FilmRequestError.failed
                }
                directions+=1
            }
            let rate=p.frameClock.rate
            let first=lamp.anim.opacity.keys.dropLast().last?.time ?? 0
            let last=lamp.anim.opacity.keys.last?.time ?? first
            for tick in Int((2*first*rate).rounded())...Int((2*last*rate).rounded()) {
                let time=Double(tick)/(2*rate),amount=lamp.anim.opacity.value(at:time)
                guard abs(layer.anim.opacity.value(at:time)-amount)<1e-6,
                      !rising || abs((dim?.anim.opacity.value(at:time) ?? 0)+amount-1)<1e-6 else {
                    print("Online receivers · mistimed light")
                    throw FilmRequestError.failed
                }
                checks+=1
            }
        }
        print("Online receivers · \(faces) heads · \(fills.count-faces-palms) garments · \(palms) hands · \(dark.count) dark · \(directions) directions · \(checks) light samples")
        if p.layers.contains(where:{ $0.tags.contains("director:body:头") && $0.bindingMode == .rigid }),
           faces==0 { throw FilmRequestError.failed }
    }

    /// Follow the actual edited timing, including a delayed shot
    /// entrance. Evaluate half frames as well as the hold on the last cut.
    /// Verify the split against the exact, persisted wall and compare
    /// the exposure ramps on both sides of every rendered frame.
    static func inspectQuay(_ p:Project,facade:Layer,wall:DirectorScenery.Piece.Building,
                            place:String,exposures:[Range<Int>]) throws {
        guard let line=wall.shore else { return }
        let layers=p.layers.filter { $0.tags.contains("film-quay:"+facade.id.uuidString) }
        guard layers.count==5,let stone=layers.first(where:{ $0.tags.contains("film-quay-stone") }),
              let body=facade.art,let ledge=stone.art?.shapes.first,
              let contact=stone.art?.shapes.dropFirst(4).first,
              let water=p.layers.first(where:{ $0.name==place+" · "+line.water }),
              stone.order>max(facade.order,water.order),
              let top=LiveCloth.polygon(ledge).map(\.y).min(),
              let edge=LiveCloth.polygon(contact).map(\.y).max(),
              top<Double(line.horizon),edge>Double(line.horizon),edge<Double(line.edge),
              layers.allSatisfy({ $0.planeDistance==facade.planeDistance }) else {
            print("Online quay mismatch · missing footing, depth or water")
            throw FilmRequestError.failed
        }
        var total=0,drift=0.0,minY=Double.infinity,maxY=0.0,delta=0.0
        for k in wall.panes {
            guard let ribbon=layers.first(where:{ $0.tags.contains("film-quay-ray:\(k)") }),
                  let ink=ribbon.art,ribbon.order>stone.order,
                  let keys=ribbon.pointAnimation?.keys,!keys.isEmpty else {
                print("Online quay mismatch · missing ripple \(k)")
                throw FilmRequestError.failed
            }
            let box=Rect.bounding(points:LiveCloth.polygon(body.shapes[k]))
            let source=p.layers.first { $0.tags.contains("film-set:"+place) && $0.tags.contains("film-window-path:\(k)") }
            guard wall.ignite==nil || source != nil else { throw FilmRequestError.failed }
            for cut in exposures {
                for f in 2*cut.lowerBound...2*(cut.upperBound-1) {
                    let t=Double(f)/(2*p.frameClock.rate)
                    let lit=source?.anim.opacity.value(at:t) ?? 1
                    delta=max(delta,abs(lit-ribbon.anim.opacity.value(at:t)))
                    total+=1
                }
            }
            let rest=PointEditing.points(in:ink).map(\.position)
            for key in keys {
                let frame=Rect.bounding(points:key.positions)
                minY=min(minY,frame.minY)
                maxY=max(maxY,frame.maxY)
                guard frame.minX>box.minX-0.18*box.width,frame.maxX<box.maxX+0.18*box.width else {
                    print("Online quay mismatch · outside bay \(k)")
                    throw FilmRequestError.failed
                }
                for (r,x) in zip(rest,key.positions) { drift=max(drift,r.distance(to:x)) }
            }
        }
        print("Online quay · 4 reflected bays · \(Int(edge)) < \(Int(minY))–\(Int(maxY)) < \(line.edge) · ripple \(drift) · \(total) exposures · light error \(delta)")
        guard minY>=edge,maxY<Double(line.edge),delta<0.00001,drift>0.15,drift<15 else {
            throw FilmRequestError.failed
        }
    }

    static func inspectWindows(_ p:Project,sets:[String:DirectorScenery],places:[String],cuts:[Range<Int>]) throws {
        for (place,set) in sets where set.pieces.contains(where:{ $0.building != nil }) {
            let records=try JSONDecoder().decode(DirectorScenery.self,from:JSONEncoder().encode(set))
            let exposures=cuts.indices.filter { places[$0]==place }.map { cuts[$0] }
            for item in set.pieces {
                guard let wall=item.building else { continue }
                guard records.pieces.first(where:{ $0.name==item.name })?.building==wall,
                      let sheet=p.layers.first(where:{ $0.name==place+" · "+item.name }),
                      let art=sheet.art,sheet.tags.contains("film-design-building:"+wall.kind.rawValue),
                      wall.panes.count==4,wall.panes.allSatisfy(art.shapes.indices.contains) else {
                    throw FilmRequestError.failed
                }
                let panes=wall.panes.map { art.shapes[$0] }
                let corners=panes.map { Rect.bounding(points:LiveCloth.polygon($0)) }
                guard zip(corners,corners.dropFirst()).allSatisfy({ $0.maxX<$1.minX }),
                      corners.allSatisfy({ $0.width>=38 && $0.height>=30 && $0.minX>0 && $0.maxX<1920 }),
                      panes.allSatisfy({ $0.gradient != nil }) else {
                    print("Online facade · glazing outside canvas or overlapping")
                    throw FilmRequestError.failed
                }
                print("Online glazing · \(wall.kind.rawValue) · 4 bays · centres \(corners.map { Int($0.center.x) })")
                try inspectQuay(p,facade:sheet,wall:wall,place:place,exposures:exposures)
                guard let number=wall.ignite else { continue }
                let lit=p.layers.filter { $0.tags.contains("film-set:"+place) && $0.tags.contains("film-window-light") }
                    .sorted { $0.order<$1.order }
                guard lit.count==4,exposures.indices.contains(number-1) else { throw FilmRequestError.failed }
                let cut=exposures[number-1],clock=p.frameClock
                var rises=[Int](),frames=Set<Int>(),checked=0,last=cut.lowerBound-1
                let order=wall.reverse ? Array(wall.panes.reversed()) : wall.panes
                for (j,light) in lit.enumerated() {
                    let track=light.anim.opacity,slot=order[j]
                    guard light.tags.contains("film-window-path:\(slot)"),light.order==sheet.order+j+1,
                          light.planeDistance==sheet.planeDistance,let glass=light.art?.shapes.first,
                          art.shapes[slot].commands==glass.commands,glass.fillHex != art.shapes[slot].fillHex,
                          let on=track.keys.dropLast().last?.time,let full=track.keys.last?.time,
                          on<full,track.value(at:0)==0,track.value(at:p.duration)==1 else {
                        print("Online windows · position or cue mismatch \(j)")
                        throw FilmRequestError.failed
                    }
                    // Reconstruct the original panes before testing
                    // the lit interior. Every shape must be inside
                    // just one of the four islands of glass.
                    let rim=LiveCloth.polygon(art.shapes[slot])
                    guard rim.count>=20,let details=light.art?.shapes.dropFirst(),
                          details.count>=(wall.kind == .workshop ? 16 : 10),
                          glass.gradient?.stops?.count==5 else { throw FilmRequestError.failed }
                    let quads=(0..<4).map { m in Array(rim[m*5..<(m*5+4)]) }
                    for shape in details {
                        let corners=LiveCloth.polygon(shape)
                        let valid=quads.filter { polygon in
                            corners.allSatisfy { q in
                                (0..<4).allSatisfy { a in
                                    let u=polygon[(a+1)%4]-polygon[a],v=q-polygon[a]
                                    return u.x*v.y-u.y*v.x >= -0.001
                                }
                            }
                        }
                        guard corners.count>=3,valid.count==1 else { throw FilmRequestError.failed }
                    }
                    if j==0 { print("Online lit bay · \(details.count) projected shapes per bay") }
                    let a=Int((on*clock.rate).rounded()),b=Int((full*clock.rate).rounded())
                    guard a>last,cut.contains(a),cut.contains(b) else { throw FilmRequestError.failed }
                    rises.append(a)
                    last=a
                    var previous=0.0
                    for tick in 2*cut.lowerBound...2*(cut.upperBound-1) {
                        let time=Double(tick)/(2*clock.rate)
                        let alpha=track.value(at:time)
                        guard alpha>=previous,alpha<=1,tick>2*a || alpha==0,tick<2*b || alpha==1 else {
                            throw FilmRequestError.failed
                        }
                        previous=alpha
                        checked+=1
                    }
                    frames.formUnion([a,b])
                }
                print("Online windows · shot \(number) · \(rises) · \(checked) half exposures · reverse \(wall.reverse)")
                if let path=ProcessInfo.processInfo.environment["ANIMUSE_GLM54_PREVIEWS"],!path.isEmpty {
                    let folder=URL(fileURLWithPath:path,isDirectory:true).appendingPathComponent("windows")
                    try FileManager.default.createDirectory(at:folder,withIntermediateDirectories:true)
                    for f in frames.sorted() {
                        try Task.checkCancellation()
                        let svg=try StandaloneSVG.encode(p,time:clock.seconds(f))
                        try svg.write(to:folder.appendingPathComponent("frame-\(f)-\(UUID().uuidString).svg"),options:.withoutOverwriting)
                    }
                }
            }
        }
    }

    static func inspectLightRise(_ project:Project,lamp:Layer) throws {
        guard lamp.tags.contains("film-lamp-rise"),
              let set=lamp.tags.first(where:{ $0.hasPrefix("film-set:") }) else { return }
        let clock=project.frameClock
        let opacity=lamp.anim.opacity
        let linked=project.layers.filter { $0.tags.contains(set) && $0.tags.contains("film-lamp-rise") }
        let base=project.layers.first(where:{ $0.tags.contains(set) && $0.tags.contains("film-lamp-housing") })
        if lamp.tags.contains("film-design-beacon") {
            guard base==nil else { throw FilmRequestError.failed }
        } else {
            guard let base,base.order+1==lamp.order,base.planeDistance==lamp.planeDistance,
                  base.art?.shapes.contains(where:{ $0.gradient?.isRadial==true })==false else {
                throw FilmRequestError.failed
            }
        }
        guard opacity.keys.count>=2,let start=opacity.keys.dropLast().last?.time,let end=opacity.keys.last?.time,
              start<end,opacity.value(at:0)==0,opacity.value(at:project.duration)==1 else {
            print("Online ignition · invalid housing or timing")
            throw FilmRequestError.failed
        }
        let a=Int((start*clock.rate).rounded()),b=Int((end*clock.rate).rounded())
        var previous=0.0
        guard a>=0,a<b,b<=FrameClock.maxProductionFrames else { throw FilmRequestError.failed }
        for tick in (2*a)...(2*b) {
            let seconds=Double(tick)/(2*clock.rate)
            let current=opacity.value(at:seconds)
            guard current>=previous,current<=1,linked.allSatisfy({ layer in
                let track=layer.anim.opacity,peak=track.value(at:project.duration)
                return peak>0 && track.value(at:0)==0 && abs(track.value(at:seconds)/peak-current)<1e-6
            }) else {
                print("Online ignition · mismatched reflection")
                throw FilmRequestError.failed
            }
            previous=current
        }
        print("Online ignition · frames \(a)–\(b) · \(linked.count-1) synchronized layers · \(2*(b-a)+1) samples")
        if let path=ProcessInfo.processInfo.environment["ANIMUSE_GLM54_PREVIEWS"],!path.isEmpty {
            let folder=URL(fileURLWithPath:path,isDirectory:true).appendingPathComponent("light")
            try FileManager.default.createDirectory(at:folder,withIntermediateDirectories:true)
            for f in Set([a,(a+b)/2,b]).sorted() {
                let data=try StandaloneSVG.encode(project,time:clock.seconds(f))
                try data.write(to:folder.appendingPathComponent("frame-\(f)-\(UUID().uuidString).svg"),options:.withoutOverwriting)
            }
        }
    }

    static func postCount(_ metal:VectorArt) -> Int? {
        guard (6...26).contains(metal.shapes.count) else { return nil }
        let topology=metal.pointTopology
        let n=topology.prefix { $0=="MLLLLLLLZ" }.count
        let beams=topology.reversed().prefix { $0=="MLLLZ" }.count
        guard n>0,n<=16,beams==4 || beams==8,n+beams<metal.shapes.count else { return nil }
        return n
    }

    // Check the built geometry even when the wall or the jamb is off
    // camera. Measure post feet and horizontal bars independently.
    static func inspectGallery(_ set:DirectorScenery,marks:[Int]) throws {
        let walls=set.pieces.filter { piece in
            piece.depth == .mid && piece.paths.count>=36 &&
                piece.lights?.filter({ $0.field == .glass }).count==4
        }
        guard walls.count==1,let wall=walls.first else { return }
        let surface=DirectorPart("墙",0,0,wall.paths[1]).art
        guard let facade=surface.shapes.first else { throw FilmRequestError.failed }
        let span=Rect.bounding(points:LiveCloth.polygon(facade))
        if facade.commands.count>=4,case .move(let foot)=facade.commands.first,case .line(let roof)=facade.commands[3] {
            print("Online facade staged · foot \(Int(foot.x)),\(Int(foot.y)) · height \(Int(foot.y-roof.y))")
        }
        let panes=wall.lights?.filter { $0.field == .glass }.map(\.path) ?? []
        let painted=DirectorPart("窗",0,0,wall.paths.joined(separator:"\n")).art
        let topology=painted.pointTopology
        var open=[Int](),gaps=[Int]()
        for (i,j) in panes.enumerated() where j>=0 && j+3<topology.count {
            guard Array(topology[(j+1)...(j+3)])==["MLQQLZ","MLQQLLLZ","MLQQLZ"] else { continue }
            open.append(i+1)
            // Sample the actual returns and reflected streak along the
            // aperture. A tangent outside the aperture still counts.
            let trim=painted.shapes[(j+1)...(j+3)].flatMap { LiveCloth.polygon($0) }
            for mark in Set(marks) {
                let x=19.2*Double(mark)
                if let gap=trim.map({ max(abs($0.x-x)-92,abs($0.y-413)-98) }).min() {
                    gaps.append(Int(gap.rounded()))
                }
            }
        }
        print("Online glazing · clear panes \(open) · nearest trim \(gaps.min().map(String.init) ?? "-")")
        let base=DirectorPart("墙裙",0,0,wall.paths[0]).art
        guard let plinth=base.shapes.first else { throw FilmRequestError.failed }
        // Probe the negative space in each opening of a waterfront
        // arcade. A differently coloured panel would still be opaque.
        let bends=plinth.commands.indices.filter { i in
            if case .quad=plinth.commands[i] { return true }
            return false
        }
        if !bends.isEmpty {
            guard bends.count<=8,bends.count%2==0 else { throw FilmRequestError.failed }
            let floor=Rect.bounding(points:LiveCloth.polygon(plinth)).maxY
            let stone=DirectorDrawing.Retouch.paintCoverage(base,tolerance:0)
            var clear=0
            for j in stride(from:0,to:bends.count,by:2) {
                let k=bends[j]
                guard bends[j+1]==k+2,case .quad(_,let l)=plinth.commands[k],
                      case .line(let r)=plinth.commands[k+1] else { throw FilmRequestError.failed }
                let mid=(l+r)*0.5
                guard mid.y<floor-6,!stone(Vec2(mid.x,(mid.y+floor)*0.5)),
                      stone(Vec2(mid.x,mid.y-3)) else { throw FilmRequestError.failed }
                clear+=Int(abs(r.x-l.x))
            }
            print("Online quay · \(bends.count/2) open spans · \(clear) px between arch shoulders")
        }
        // The return is optional on a clipped jamb or a full set. If
        // present its arris must run from the roof to the base, and the
        // shadow must begin one pixel inside both ends of the foot.
        if topology.count>36,topology[36]=="M"+String(repeating:"L",count:13)+"Z" {
            let pier=painted.shapes[36]
            guard case .move(let heel)=pier.commands[0],case .line(let top)=pier.commands[1],
                  case .line(let end)=pier.commands[13],case .line(let roof)=facade.commands[3],
                  case .move(let start)=plinth.commands.first,
                  heel.x==start.x,heel.x==top.x,top==roof,end.y==heel.y,
                  heel.y==Rect.bounding(points:LiveCloth.polygon(plinth)).maxY,
                  (end.x-heel.x)*(span.center.x-heel.x)<0 else { throw FilmRequestError.failed }
            var contact=0
            if topology.count>37 {
                let shade=painted.shapes[37]
                guard case .move(let outer)=shade.commands.first,case .line(let inner)=shade.commands[1],
                      outer==end-Vec2(0,1),inner==heel-Vec2(0,1) else { throw FilmRequestError.failed }
                contact=Int(Rect.bounding(points:LiveCloth.polygon(shade)).maxY-heel.y)
                guard contact>0 else { throw FilmRequestError.failed }
            }
            print("Online arcade return · width \(Int(abs(end.x-heel.x))) · foot \(Int(heel.y)) · contact \(contact) px")
        }
        for piece in set.pieces where piece.depth == .mid && (6...26).contains(piece.paths.count) {
            let metal=DirectorPart("栏杆",0,0,piece.paths.joined(separator:"\n")).art
            guard let n=postCount(metal) else { continue }
            let bars=metal.pointTopology.reversed().prefix { $0=="MLLLZ" }.count
            let panels=metal.shapes.prefix(n)+metal.shapes.suffix(bars)
            let frames=panels.map { Rect.bounding(points:LiveCloth.polygon($0)) }
            let overlap=frames.map { max(0,min(span.maxX,$0.maxX)-max(span.minX,$0.minX)) }.max() ?? 0
            let traditional=n==16 && metal.shapes.count==24 && bars==4
            print("Online gallery · \(n) posts · \(bars/4) spans · \(Int(overlap)) px shared width · \(wall.paths.count-36) trim paths")
            if !traditional {
                let foot=frames[0].maxY
                guard frames.prefix(n).allSatisfy({ $0.maxY==foot }) else { throw FilmRequestError.failed }
                if overlap>0 {
                    // A near railing can obscure distant bays but must
                    // end on the actual slope of the painted plinth.
                    guard case .move(let a)=plinth.commands.first,plinth.commands.count>=2,
                          case .line(let b)=plinth.commands[1],a.y>foot,foot>b.y else {
                        throw FilmRequestError.failed
                    }
                    let edge=a.x+(b.x-a.x)*(a.y-foot)/(a.y-b.y)
                    let lo=min(edge,a.x),hi=max(edge,a.x)
                    let crossed=frames.map { min(hi,$0.maxX)-max(lo,$0.minX) }.max() ?? 0
                    let gap=frames.suffix(bars).map { min(abs($0.minX-edge),abs($0.maxX-edge)) }.min() ?? .infinity
                    guard crossed<=1.5,gap<=1.5 else { throw FilmRequestError.failed }
                    print("Online gallery · meets plinth at \(Int(edge)),\(Int(foot)) · gap \(gap)")
                }
            }
        }
    }

    /// A linked reflection has a fixed pool and moving streaks. Read
    /// the staged geometry, separately from the roles in the response.
    static func inspectLanterns(_ project:Project) throws {
        let lamps=project.layers.filter { $0.tags.contains("film-design-lantern") || $0.tags.contains("film-design-beacon") }
        guard !lamps.isEmpty else { return }
        var centres=[Double]()
        for layer in lamps {
            guard let art=layer.art,let aura=art.shapes.first,let falloff=aura.gradient,falloff.isRadial,
                  let stops=falloff.stops,stops.count>=3,let end=stops.last,HexColor.parse(end.hex).a==0,
                  zip(stops,stops.dropFirst()).allSatisfy({ HexColor.parse($0.hex).a>HexColor.parse($1.hex).a }),
                  let core=art.shapes.dropFirst().first(where:{ $0.gradient?.isRadial==true }) else {
                print("Online lamp · invalid light falloff")
                throw FilmRequestError.failed
            }
            let pool=Rect.bounding(points:LiveCloth.polygon(aura))
            let centre=Rect.bounding(points:LiveCloth.polygon(core)).center
            guard (centre-pool.center).length<1,abs(pool.width-pool.height)<1 else {
                print("Online lamp · displaced light")
                throw FilmRequestError.failed
            }
            if layer.tags.contains("film-design-beacon") {
                guard art.shapes.count==5,let hot=art.shapes.last,
                      !layer.tags.contains("film-design-landmark"),!layer.tags.contains("film-design-lantern"),
                      !project.layers.contains(where:{ $0.tags.contains("director:lamp-source:"+layer.id.uuidString) })
                    else { throw FilmRequestError.failed }
                let disk=Rect.bounding(points:LiveCloth.polygon(hot))
                guard (disk.center-centre).length<1,(7.9...24.1).contains(disk.width) else {
                    throw FilmRequestError.failed
                }
                print("Online beacon · core \(disk.width) · x \(centre.x) · y \(centre.y) · no local spill")
            } else {
                try inspectReceivers(project,lamp:layer)
            }
            try inspectLightRise(project,lamp:layer)
            centres.append(centre.x)
            print("Online lamp · \(art.shapes.count) shapes · \(stops.count) falloff stops · radius \(Int(pool.width/2)) · centre x \(Int(centre.x.rounded())) y \(Int(centre.y.rounded()))")
        }
        for layer in project.layers where layer.tags.contains("film-weather:shimmer") {
            guard let art=layer.art,let surface=art.shapes.first,let track=layer.pointAnimation,
                  let first=track.keys.first else { throw FilmRequestError.failed }
            let x=Rect.bounding(points:LiveCloth.polygon(surface)).center.x
            let nearest=centres.map { abs($0-x) }.min() ?? .infinity
            let pool=PointEditing.points(in:art).prefix { $0.ref.shape==0 }.map(\.position)
            // Measure the original post geometry and the entire
            // point track. Different floors can have unrelated rails.
            let set=layer.tags.first { $0.hasPrefix("film-set:") }
            let feet=project.layers.compactMap { rail -> Double? in
                guard let set,rail.tags.contains(set),rail.tags.contains("film-design-depth:mid"),
                      let metal=rail.art,postCount(metal) != nil else { return nil }
                return LiveCloth.polygon(metal.shapes[0]).map(\.y).max()
            }
            var top=Double.infinity,varies=false
            for key in track.keys {
                for point in key.positions { top=min(top,point.y) }
                guard !pool.isEmpty,key.positions.prefix(pool.count).elementsEqual(pool) else {
                    print("Online lamp · drifting reflection pool")
                    throw FilmRequestError.failed
                }
                if key.positions != first.positions { varies=true }
            }
            if let foot=feet.max(),top.isFinite {
                print("Online reflection · \(feet.count) railings · posts y \(Int(foot)) · \(Int((top-foot).rounded())) px below feet")
            }
            // A reflection can refer to a different light. Report its
            // registration without assuming GLM chose the focal lamp.
            print("Online reflection · \(Int(nearest.rounded())) px to nearest focal lamp · \(track.keys.count) keys · moving highlights \(varies)")
        }
    }

    // Measure a side glance relative to its *resting* iris, which
    // already sits forward of the centre of the asymmetric sclera.
    static func profileGlance(_ p:Project,head:Layer,art:VectorArt,socket:Int,cut:Range<Int>,target:Vec2) throws {
        guard let bone=head.boundBoneIDs.first,let track=head.pointAnimation,
              head.tags.contains("director:profile-fixation") else {
            print("Online profile · no target motion")
            throw FilmRequestError.failed
        }
        let disk=LiveCloth.polygon(art.shapes[socket+1])
        let opening=Rect.bounding(points:LiveCloth.polygon(art.shapes[socket]))
        let rest=Rect.bounding(points:disk).center
        var toward=0,measured=0,narrow=0,containment=0
        var peak=0.0
        for tick in ((cut.lowerBound+3)*2)..<max((cut.lowerBound+3)*2,cut.upperBound*2-1) {
            let time=Double(tick)/(2*p.frameClock.rate)
            guard let positions=track.positions(at:time),let pose=art.replacingPositions(positions) else {
                throw FilmRequestError.failed
            }
            let white=Rect.bounding(points:LiveCloth.polygon(pose.shapes[socket]))
            if white.height>1e-5 {
                let inside=DirectorDrawing.Retouch.paintCoverage(.init(shapes:[pose.shapes[socket]]),tolerance:0)
                let pupils=VectorArt(shapes:Array(pose.shapes[(socket+1)...(socket+3)]))
                guard PointEditing.points(in:pupils).allSatisfy({ inside($0.position) }) else {
                    print("Online profile · ink outside white at half frame \(tick)")
                    throw FilmRequestError.failed
                }
                containment+=1
            }
            guard white.height>=0.55*opening.height else { narrow+=1;continue }
            let scene=Pose(project:p,time:time)
            guard let matrix=scene.layerTransform[head.id] else { throw FilmRequestError.failed }
            let world=matrix * scene.skinMatrix(forBone:bone) * (head.rigidBindOffset ?? .identity)
            let ray=world.inverted.apply(target)-opening.center
            let iris=Rect.bounding(points:LiveCloth.polygon(pose.shapes[socket+1])).center
            // Undo lid squash before comparing the offsets of the iris
            // and white, so a blink cannot count as looking upwards.
            let y=(iris.y-white.center.y)*opening.height/white.height
            let change=Vec2(iris.x-rest.x,y-(rest.y-opening.center.y))
            peak=max(peak,change.length)
            measured+=1
            if change.dot(ray)>0 { toward+=1 }
        }
        print("Online profile · \(toward)/\(measured) toward · \(narrow) narrow · \(containment) contained · peak shift \(Int((peak*1000).rounded())) per 1000 px")
        if measured>0,toward*2<measured { throw FilmRequestError.failed }
    }

    static func profileMouth(_ p:Project,head:Layer,art:VectorArt,board:DirectorBoard,
                             cuts:[Range<Int>],fitted:Bool) throws {
        let prefix="director:profile-expression:"
        guard let tag=head.tags.first(where:{ $0.hasPrefix(prefix) }),
              let i=Int(tag.dropFirst(prefix.count)),art.shapes.indices.contains(i),
              case .move(let corner)=art.shapes[i].commands.first,
              case .quad(_,let contact)=art.shapes[i].commands[1],let motion=head.pointAnimation else { return }
        var low=0.0,high=0.0,end=0.0
        for key in motion.keys {
            guard let live=art.replacingPositions(key.positions),
                  case .move(let at)=live.shapes[i].commands.first,
                  case .quad(_,let front)=live.shapes[i].commands[1],
                  contact.distance(to:front)<1e-6 else { throw FilmRequestError.failed }
            end=corner.y-at.y
            low=min(low,end)
            high=max(high,end)
        }
        print("Online profile · lip corner lift \(Int((low*100).rounded()))...\(Int((high*100).rounded())) final \(Int((end*100).rounded())) per 100 px")
        guard fitted else { return }
        // The three quadratic bands share the same x and endpoints.
        // Ordered handles prove containment along the entire arc. With
        // linear key blending this also holds between adjacent keys.
        func read(_ sample:VectorArt) throws -> (Double,Double) {
            var spans=[(Double,Double)](),back=Vec2.zero,centre=0.0
            for j in i...i+2 {
                guard sample.shapes.indices.contains(j) else { throw FilmRequestError.failed }
                let row=sample.shapes[j].commands
                guard row.count==4,case .move(let a)=row[0],case .quad(let b,let c)=row[1],
                      case .quad(let d,let e)=row[2],c.distance(to:contact)<1e-6,
                      e.distance(to:a)<1e-6,b.y<d.y,abs(b.x-d.x)<1e-6 else { throw FilmRequestError.failed }
                if j==i { back=a;centre=b.x }
                guard a.distance(to:back)<1e-6,abs(centre-b.x)<1e-6 else { throw FilmRequestError.failed }
                spans.append((b.y,d.y))
            }
            let width=abs(contact.x-back.x)
            guard width>1,spans[0].0<spans[1].0,spans[1].1<=spans[2].0+1e-6,
                  spans[2].1<spans[0].1 else { throw FilmRequestError.failed }
            return ((spans[0].1-spans[0].0)/(2*width),(spans[1].1-spans[1].0)/(2*width))
        }
        let resting=try read(art)
        var count=0
        for (n,cut) in cuts.enumerated() {
            var gape=0.0,enamel=0.0
            for tick in (2*cut.lowerBound)...(2*(cut.upperBound-1)) {
                let time=Double(tick)/(2*p.frameClock.rate)
                guard let posed=head.vectorArt(at:time) else { throw FilmRequestError.failed }
                let v=try read(posed)
                gape=max(gape,v.0)
                enamel=max(enamel,v.1)
                count+=1
            }
            if let beat=board.shots[n].faceBeat,let style=beat.smile,
               !head.tags.contains("director:profile-voice:\(n+1)"),
               let marks=DirectorBoard.Shot.FaceBeat.landmarks(cut,peak:beat.peak) {
                let frame=beat.mood=="开心" ? marks.peak : marks.settle
                let pose=Pose(project:p,time:p.frameClock.seconds(frame))
                // A keyed but inactive drawing is not a visible smile.
                if let owner=p.layer(head.parentID),owner.kind == .switchLayer {
                    guard pose.isVisible(head),pose.activeSwitchChild(owner)?.id==head.id else {
                        print("Online profile mismatch · closed cel is hidden in shot \(n+1)")
                        throw FilmRequestError.failed
                    }
                }
                guard let live=head.vectorArt(at:p.frameClock.seconds(frame)) else { throw FilmRequestError.failed }
                (gape,enamel)=try read(live)
                print("Online profile grin · shot \(n+1) · \(style.rawValue) · gap \(gape) · enamel \(enamel) · rest \(resting.0)")
                switch style {
                case .bright: guard gape>0.10,enamel>0.04 else { throw FilmRequestError.failed }
                case .laugh: guard gape>0.17,enamel>0.04 else { throw FilmRequestError.failed }
                case .small: break
                }
            }
        }
        print("Online profile bands · \(count) half-frame samples inside")
    }

    // Inspect the final editable scene, after any detached speaking eyes
    // and later camera passes. Re-measure posed contours, not rest boxes.
    /// Reconstruct both palm tips from the actual project. Read the keys
    /// on the model's own clock, including poses between display frames.
    private static func inspectFlights(_ p:Project,_ board:DirectorBoard,_ cuts:[Range<Int>]) throws {
        guard board.issuedBindings==true else { return }
        for (i,shot) in board.shots.enumerated() where shot.moves.contains("抛出") || shot.flight != nil {
            guard let flight=shot.flight,let id=shot.prop,let a=shot.moves.firstIndex(of:"抛出"),
                  let b=shot.moves.firstIndex(of:"接住"),shot.throwArc==nil,cuts.indices.contains(i),
                  let object=p.layers.first(where:{ $0.tags.contains("film-prop:"+id) }) else { throw FilmRequestError.failed }
            let cut=cuts[i]
            let start=cut.lowerBound+Int((Double(flight.release)*Double(cut.count-1)/100).rounded())
            let stop=cut.lowerBound+Int((Double(flight.arrival)*Double(cut.count-1)/100).rounded())
            guard start+4<=stop,object.tags.contains("director:issued-flight:\(i+1):\(start):\(stop)") else {
                throw FilmRequestError.failed
            }
            func point(_ actor:Int,_ frame:Int) throws -> Vec2 {
                guard let arm=p.layers.first(where:{ $0.name==board.cast[actor].name+" · 近臂" }),
                      let pos=FilmPropFoley.Grip.layer(arm.id).point(in:p,pose:Pose(project:p,time:p.frameClock.seconds(frame)))
                else { throw FilmRequestError.failed }
                return pos
            }
            let pa=try point(a,start),pb=try point(b,stop)
            let initial=object.anim.rotation.value(at:p.frameClock.seconds(start))
            var worst=0.0,turn=0.0
            for frame in start...stop {
                let t=p.frameClock.seconds(frame),u=Double(frame-start)/Double(stop-start)
                let anchor=pa.lerp(pb,u)-Vec2(0,Double(flight.rise)*4*u*(1-u))
                let pose=Pose(project:p,time:t)
                guard let m=pose.layerTransform[object.id] else { throw FilmRequestError.failed }
                worst=max(worst,m.apply(object.pivot).distance(to:anchor))
                turn=max(turn,abs(object.anim.rotation.value(at:t)-initial-u*Double(flight.spin)))
            }
            print("Online authored throw · \(flight.release) to \(flight.arrival)% · \(flight.rise) px rise · \(flight.spin)° · \(stop-start+1) samples · max error \(worst) px \(turn)°")
            guard worst<0.001,turn<0.001 else { throw FilmRequestError.failed }
        }
    }

    private static func inspectHandInk(_ p:Project,_ issue:DirectorGripInk,_ front:Layer,
                                       _ arm:Layer,_ cuts:[Range<Int>],rearPaths:[String]?=nil) throws {
        let marks=rearPaths ?? issue.paths
        guard let boneID=arm.boundBoneIDs.last,let hand=p.bone(boneID),
              hand.tags.contains("director:hand"),arm.parentID==front.parentID,
              front.boundBoneIDs==[boneID],front.bindingMode == .rigid,
              let art=front.art,art.shapes.count==marks.count else { throw FilmRequestError.failed }
        let rest=Pose(project:p,time:0)
        let origin=rest.restHead(hand).lerp(rest.restTail(hand),0.65)
        let factor=hand.length*3.2/960
        let lines=try DirectorInk.character.layer(marks,magnification:1/factor)
        let enlarged=DirectorPart("",0,0,lines.joined(separator:"\n")).art
        let points=PointEditing.points(in:enlarged).map { origin+($0.position-Vec2(480,480))*factor }
        let actual=PointEditing.points(in:art).map(\.position)
        guard !points.isEmpty,points.count==actual.count,
              zip(points,actual).allSatisfy({ $0.distance(to:$1)<0.001 }),
              enlarged.shapes.map(\.fillHex)==art.shapes.map(\.fillHex) else { throw FilmRequestError.failed }
        var peak=0.0,samples=0
        for cut in cuts {
            for frame in [cut.lowerBound,cut.lowerBound+cut.count/2,cut.upperBound-1] {
                let pose=Pose(project:p,time:p.frameClock.seconds(frame))
                guard pose.isVisible(arm) else { continue }
                guard pose.isVisible(front),let transform=pose.layerTransform[arm.id],
                      let posed=VectorPointPose(layer:front,pose:pose)?.canvas else { throw FilmRequestError.failed }
                let map=transform * pose.skinMatrix(forBone:boneID)
                let rendered=PointEditing.points(in:posed)
                guard rendered.count==actual.count else { throw FilmRequestError.failed }
                for (a,b) in zip(actual,rendered) { peak=max(peak,map.apply(a).distance(to:b.position)) }
                samples+=rendered.count
            }
        }
        guard samples>0,peak<0.0001 else { throw FilmRequestError.failed }
        if issue.extend==true {
            guard issue.split,let existing=arm.art else { throw FilmRequestError.failed }
            let covers=DirectorDrawing.Retouch.paintCoverage(existing,tolerance:0.04)
            let outside=actual.filter { !covers($0) }.count
            print("Online hand contour · \(outside)/\(actual.count) anchors and handles outside previous paint · artist extended")
        }
        print("Online wrist projection · \(samples) positions · max error \(peak) px")
    }

    private static func inspectGrasp(_ p:Project,_ board:DirectorBoard,_ cuts:[Range<Int>],
                                     _ props:[String:DirectorPropDrawing]?) throws {
        let names=Set(board.shots.compactMap(\.prop)).filter(board.requiresGrasp)
        for name in names {
            guard let drawing=props?[name],let g=drawing.grasp,g.count==4,
                  let object=p.layers.first(where:{ $0.tags.contains("film-prop:"+name) }),
                  object.tags.contains("director:ink-grasp"),object.pivot == .zero,
                  let presented=object.art,board.shots.count==cuts.count else { throw FilmRequestError.failed }
            let original=try drawing.art()
            let scale=Double(g[2])/max(1,original.bounds.width,original.bounds.height)
            let point=Vec2(Double(g[0]),Double(g[1]))
            let offset=(original.bounds.center-point)*scale
            let map=AffineTransform.translation(offset)*AffineTransform.scale(scale,scale)*AffineTransform.translation(-original.bounds.center)
            let expected=original.transformed(by:map)
            guard map.apply(point).length<0.001,
                  expected.shapes.map(\.commands)==presented.shapes.map(\.commands) else { throw FilmRequestError.failed }
            if let plan=board.inkHandling?[name] {
                guard object.tags.contains("director:measured-grasp"),Array(g.prefix(2))==plan.contact,
                      g[3]==plan.angle else { throw FilmRequestError.failed }
                let overlays=p.layers.filter { $0.tags.contains(DirectorGripInk.tag+name) }
                let rear=p.layers.filter { $0.tags.contains(DirectorGripInk.rearTag+name) }
                guard rear.count==((plan.wrap?.under ?? []).isEmpty ? 0 : 1) else { throw FilmRequestError.failed }
                let painted=plan.wrap?.paths.isEmpty==false
                guard overlays.count==(painted ? 1 : 0) else { throw FilmRequestError.failed }
                if plan.armOver || painted {
                    guard let k=board.shots.firstIndex(where:{ $0.prop==name && $0.carry != nil }),
                          let actor=board.shots[k].carry,
                          let arm=p.layers.first(where:{ $0.name==board.cast[actor].name+" · 近臂" }) else {
                        throw FilmRequestError.failed
                    }
                    if let front=overlays.first,let issue=plan.wrap {
                        try inspectHandInk(p,issue,front,arm,cuts)
                        if let backing=rear.first {
                            guard let paths=issue.under,!paths.isEmpty,issue.split,
                                  arm.order<backing.order,backing.order<front.order,backing.order<object.order,
                                  let rootID=arm.parentID,let root=p.layer(rootID),
                                  let start=root.childIDs.firstIndex(of:arm.id),start+2<root.childIDs.count,
                                  root.childIDs[start+1]==backing.id,root.childIDs[start+2]==front.id else {
                                throw FilmRequestError.failed
                            }
                            try inspectHandInk(p,issue,backing,arm,cuts,rearPaths:paths)
                            print("Online hand stack · \(paths.count) behind · \(issue.paths.count) in front · both palm-bound")
                        }
                    }
                    let source=plan.wrap?.split==true ? overlays.first : (plan.armOver && plan.wrap?.objectOver != true ? arm : nil)
                    let stack=source.map { [MaskStencil(source:$0.id,inverted:true,excludeStrokes:true)] } ?? []
                    guard object.maskStencils==stack else { throw FilmRequestError.failed }
                } else if !object.maskStencils.isEmpty { throw FilmRequestError.failed }
                var spin=0,checked=0
                for (i,cut) in cuts.enumerated() {
                    let action=board.shots[i]
                    for key in plan.turns ?? [] where key[0]==i+1 {
                        let t=(Double(cut.lowerBound)+Double(cut.count-1)*Double(key[1])/100)/p.frameClock.rate
                        let theta=object.anim.rotation.value(at:t)
                        guard abs(theta-Double(g[3]+spin+key[2]))<0.0001 else { throw FilmRequestError.failed }
                        checked+=1
                    }
                    if action.prop==name,let airborne=action.flight { spin+=airborne.spin }
                }
                guard checked==(plan.turns?.count ?? 0) else { throw FilmRequestError.failed }
                print("Online measured prop · \(checked) exact rotations · \(object.maskStencils.count) arm stencils")
            }
            var count=0,worst=0.0
            var owner:Int?
            for (i,cut) in cuts.enumerated() {
                let shot=board.shots[i]
                if shot.prop==name {
                    owner=shot.moves.firstIndex(of:"抛出") ?? shot.carry ?? owner
                }
                guard let holder=owner else { continue }
                if shot.lens==DirectorBoard.DetailLens.fixture.rawValue {
                    // Clean-plate exposure is checked at every half frame
                    // in inspectDetails. The next shot must restore grip.
                    continue
                }
                if count==0 {
                    let angle=object.anim.rotation.value(at:p.frameClock.seconds(cut.lowerBound))
                    guard abs(angle-Double(g[3]))<0.001 else { throw FilmRequestError.failed }
                }
                let receiver=shot.prop==name ? shot.receivingActor : nil
                let first=cut.lowerBound,last=cut.upperBound-1
                let middle=(first+last)/2
                let samples=receiver == nil && shot.handoff==nil ? [first,middle,last] : [first,last]
                for frame in samples {
                    let actor=frame==last ? receiver ?? holder : holder
                    guard board.cast.indices.contains(actor),let arm=p.layers.first(where:{
                        $0.name==board.cast[actor].name+" · 近臂"
                    }) else { throw FilmRequestError.failed }
                    let pose=Pose(project:p,time:p.frameClock.seconds(frame))
                    guard let matrix=pose.layerTransform[object.id],
                          let hand=FilmPropFoley.Grip.layer(arm.id).point(in:p,pose:pose) else { throw FilmRequestError.failed }
                    worst=max(worst,matrix.apply(map.apply(point)).distance(to:hand))
                    count+=1
                }
                owner=receiver ?? holder
            }
            print("Online local grasp · \(g) · \(presented.shapes.count) paths · \(count) palms · maximum error \(worst) px")
            guard count>0,worst<0.001 else { throw FilmRequestError.failed }
        }
    }

    // Compare the emitted screen vector, including any reflection,
    // with the two independent directions on the signed storyboard.
    private static func palmError(_ pose:Pose,_ m:AffineTransform,_ bone:Bone,actor:Int,
                                  angles:[Int]?,required:Bool) throws -> Double {
        guard let angles else {
            if required { throw FilmRequestError.failed }
            return 0
        }
        guard angles.count==2,angles.indices.contains(actor),(-180...180).contains(angles[actor]) else {
            throw FilmRequestError.failed
        }
        let reach=m.apply(pose.boneTail(bone))-m.apply(pose.boneHead(bone))
        guard reach.length>0.001 else { throw FilmRequestError.failed }
        let goal=Double(angles[actor])*Angle.deg2rad
        let error=abs(Angle.difference(atan2(reach.y,reach.x),goal))*Angle.rad2deg
        guard error.isFinite,error<0.001 else { throw FilmRequestError.failed }
        return error
    }

    private static func inspectClasp(_ issue:DirectorClasp?,shot:Int,cut:Range<Int>,path:[[Int]],
                                     hands:[(Layer,Bone)],project p:Project) throws {
        let prefix=DirectorClasp.tag+String(shot)+":"
        let layers=p.layers.filter { $0.tags.contains { $0.hasPrefix(prefix) } }
        guard layers.count==(issue?.cels.count ?? 0) else { throw FilmRequestError.failed }
        guard let issue,!issue.cels.isEmpty else { return }
        guard issue.shot==shot,let first=path.first,let last=path.last,hands.count==2 else { throw FilmRequestError.failed }
        let held=cut.filter {
            let x=($0-cut.lowerBound)*100
            return x >= first[0]*(cut.count-1) && x <= last[0]*(cut.count-1)
        }
        guard !held.isEmpty else { throw FilmRequestError.failed }
        let front=hands[0].0.order>hands[1].0.order ? 0 : 1
        let scale=hands.map { $0.1.length }.max()!*3.2/960
        var expected=[VectorArt]()
        for (j,cel) in issue.cels.enumerated() {
            guard layers[j].tags==[prefix+String(j)],layers[j].parentID==hands[front].0.parentID,
                  layers[j].boundBoneIDs==[hands[front].1.id],layers[j].order>hands[front].0.order else {
                throw FilmRequestError.failed
            }
            let raw=try DirectorInk.character.layer(cel.paths,magnification:1/scale)
            expected.append(DirectorPart("",0,0,raw.joined(separator:"\n")).art)
        }
        func anchors(_ shape:VectorShape) -> [Vec2] {
            var result=[Vec2]()
            for command in shape.commands {
                switch command {
                case .move(let a),.line(let a):result.append(a)
                case .quad(let a,let b):result+=[a,b]
                case .cubic(let a,let b,let c):result+=[a,b,c]
                case .close:break
                }
            }
            return result
        }
        var samples=0,worst=0.0
        var shown=Set<Int>()
        for f in cut {
            try Task.checkCancellation()
            let time=p.frameClock.seconds(f)
            let visible=layers.indices.filter { layers[$0].anim.opacity.value(at:time)>0.5 }
            guard let h=held.firstIndex(of:f) else {
                guard visible.isEmpty else { throw FilmRequestError.failed }
                continue
            }
            guard let i=issue.cels.lastIndex(where:{ $0.at*held.count<=h*100 }),
                  visible==[i] else { throw FilmRequestError.failed }
            shown.insert(i)
            let pose=Pose.unprojected(project:p,time:time)
            let (arm,bone)=hands[front]
            guard let place=pose.layerTransform[arm.id],pose.isVisible(layers[i]),
                  let ink=VectorPointPose(layer:layers[i],pose:pose)?.canvas,
                  ink.shapes.count==expected[i].shapes.count else { throw FilmRequestError.failed }
            let center=place.apply(pose.boneTail(bone))
            for (a,b) in zip(expected[i].shapes,ink.shapes) {
                let source=anchors(a),actual=anchors(b)
                guard source.count==actual.count,a.fillHex==b.fillHex else { throw FilmRequestError.failed }
                for (u,v) in zip(source,actual) {
                    let intended=center+(u-Vec2(480,480))*scale
                    worst=max(worst,intended.distance(to:v))
                    samples+=1
                }
            }
        }
        print("Online clasp playback · \(shown.count) cels · \(held.count) frames · \(samples) control points · error \(worst) px")
        guard samples>0,worst<0.01,shown.count==issue.cels.count else { throw FilmRequestError.failed }
    }

    private static func inspectPalmPath(_ p:Project,_ board:DirectorBoard,_ cuts:[Range<Int>]) throws {
        guard board.novelLayout==true else { return }
        for (i,shot) in board.shots.enumerated() where shot.moves.contains("握手") {
            guard cuts.indices.contains(i),board.cast.count==2,shot.handshakeBeat==nil,
                  var rows=shot.palmPath,(2...9).contains(rows.count),rows.allSatisfy({ $0.count==3 }) else {
                throw FilmRequestError.failed
            }
            var axes=shot.palmAngles,issuedOrigin:Vec2?
            if board.issuedMeetings {
                guard let plan=shot.inkMeeting,plan.shot==i+1,plan.center.count==2 else { throw FilmRequestError.failed }
                if let edited=plan.offsets {
                    guard edited.count==rows.count,edited.allSatisfy({ $0.count==2 }) else { throw FilmRequestError.failed }
                    for n in rows.indices {
                        rows[n][1]=edited[n][0]
                        rows[n][2]=edited[n][1]
                    }
                }
                axes=plan.palmAngles ?? shot.palmAngles
                issuedOrigin=Vec2(Double(plan.center[0]-rows[0][1]),Double(plan.center[1]-rows[0][2]))
            }
            guard let first=rows.first,let last=rows.last else { throw FilmRequestError.failed }
            var hands=[(Layer,Bone)]()
            for actor in board.cast {
                guard let arm=p.layers.first(where:{ $0.name==actor.name+" · 近臂" && $0.boundBoneIDs.count==3 }),
                      let tip=p.bone(arm.boundBoneIDs[2]),tip.tags.contains("director:hand") else { throw FilmRequestError.failed }
                hands.append((arm,tip))
            }
            let a=p.frameClock.seconds(cuts[i].lowerBound),b=p.frameClock.seconds(cuts[i].upperBound-1)
            var origin=issuedOrigin,worst=0.0,samples=0,turn=0.0
            let sides=shot.inkMeeting?.elbowSides
            var heights=[[Double](),[Double]()]
            guard !board.issuedElbows || sides?.count==2 else { throw FilmRequestError.failed }
            func read(_ percent:Double,_ offset:Vec2) throws {
                let pose=Pose(project:p,time:a+(b-a)*percent/100)
                for (actor,pair) in hands.enumerated() {
                    let (arm,tip)=pair
                    guard pose.isVisible(arm),let m=pose.layerTransform[arm.id] else { throw FilmRequestError.failed }
                    let error=try palmError(pose,m,tip,actor:actor,angles:axes,required:board.issuedPalmAngles)
                    turn=max(turn,error)
                    if let sides {
                        guard sides.count==2,let upper=p.bone(arm.boundBoneIDs[0]),
                              let forearm=p.bone(arm.boundBoneIDs[1]) else { throw FilmRequestError.failed }
                        let pivot=m.apply(pose.boneHead(upper))
                        let elbow=m.apply(pose.boneHead(forearm))-pivot
                        let wrist=m.apply(pose.boneTail(forearm))-pivot
                        let signed=wrist.x*elbow.y-wrist.y*elbow.x
                        guard signed.isFinite,signed*Double(sides[actor])>0 else { throw FilmRequestError.failed }
                        heights[actor].append(elbow.y)
                    }
                    let actual=m.apply(pose.boneTail(tip))-offset
                    if let origin { worst=max(worst,actual.distance(to:origin)) }
                    else { origin=actual }
                    samples+=1
                }
            }
            for row in rows { try read(Double(row[0]),Vec2(Double(row[1]),Double(row[2]))) }
            for frame in cuts[i] {
                let percent=Double(frame-cuts[i].lowerBound)*100/Double(cuts[i].count-1)
                guard percent>=Double(first[0]),percent<=Double(last[0]) else { continue }
                guard let j=rows.indices.dropFirst().first(where:{ percent<=Double(rows[$0][0]) }) else {
                    throw FilmRequestError.failed
                }
                let x=rows[j-1],y=rows[j]
                let u=(percent-Double(x[0]))/Double(y[0]-x[0]),t=u*u*(3-2*u)
                let offset=Vec2(Double(x[1])+Double(y[1]-x[1])*t,Double(x[2])+Double(y[2]-x[2])*t)
                try read(percent,offset)
            }
            guard samples>=2*rows.count,worst<0.01 else { throw FilmRequestError.failed }
            if let sides {
                let ranges=heights.map { [Int(($0.min() ?? 0).rounded()),Int(($0.max() ?? 0).rounded())] }
                print("Online elbow proof · \(sides) · \(samples) signed areas · elbow Y relative to shoulder \(ranges) px")
            }
            if let angles=axes { print("Online meeting axes · \(angles) · maximum error \(turn) degrees") }
            print("Online palm path · \(rows.count) authored keys · \(samples) palms · maximum error \(worst) px")
            try inspectClasp(shot.inkClasp,shot:i+1,cut:cuts[i],path:rows,hands:hands,project:p)
        }
    }

    private static func inspectShared(_ p:Project,_ board:DirectorBoard,_ cuts:[Range<Int>],
                                      _ props:[String:DirectorPropDrawing]?) throws {
        let names=Set(board.shots.compactMap(\.prop)).filter(board.requiresSharedGrips)
        guard !names.isEmpty else { return }
        guard let props,board.cast.count==2,cuts.count==board.shots.count else { throw FilmRequestError.failed }
        for id in names {
            let references=board.shots.indices.filter { board.shots[$0].prop==id }
            let indices=references.filter { i in
                board.shots[i].moves.contains { ["共同抬举","共同搬运","共同推拉"].contains($0) }
            }
            guard let first=indices.first,let last=indices.last,let drawing=props[id],
                  let grips=drawing.grips,grips.count==5,
                  let object=p.layers.first(where:{ $0.tags.contains("director:shared-object:"+id) }),
                  object.tags.contains("director:ink-grips"),let presented=object.art else { throw FilmRequestError.failed }
            let source=try drawing.art()
            let scale=Double(grips[4])/max(1,source.bounds.width,source.bounds.height)
            let map=AffineTransform.scale(scale,scale) * AffineTransform.translation(-source.bounds.center)
            guard presented.shapes.map(\.commands)==source.transformed(by:map).shapes.map(\.commands) else {
                throw FilmRequestError.failed
            }
            guard let exposure=drawing.exposure,exposure.shots.count==2,
                  exposure.shots[0]>=1,exposure.shots[0]<=first+1,
                  exposure.shots[1]>last,exposure.shots[1]<=cuts.count else { throw FilmRequestError.failed }
            let visibleShots=exposure.shots[0]...exposure.shots[1]
            guard references.allSatisfy({ visibleShots.contains($0+1) }),
                  p.layers.filter({ $0.tags.contains("director:shared-object:"+id) }).count==1,
                  !p.layers.contains(where:{ $0.tags.contains("film-prop:"+id) }) else { throw FilmRequestError.failed }
            print("Online shared use · \(indices.count) contact shots · \(references.count-indices.count) other references · single layer")
            let ahead=exposure.depth=="front"
            guard ahead || exposure.depth=="behind",ahead ? object.order>80 : object.order<30,
                  object.tags.contains(ahead ? "director:shared-front" : "director:shared-behind"),
                  object.tags.contains("director:intentional-cover")==((exposure.conceal ?? false)) else {
                throw FilmRequestError.failed
            }
            let start=cuts[first].lowerBound,end=cuts[last].upperBound-1
            var holds=0
            func centre(_ time:Double) -> Vec2 { Vec2(object.anim.x.value(at:time),object.anim.y.value(at:time)) }
            if let key=exposure.center {
                guard key.count==2 else { throw FilmRequestError.failed }
                let placed=centre(p.frameClock.seconds(start))+object.pivot
                let discrepancy=placed.distance(to:Vec2(Double(key[0]),Double(key[1])))
                print("Online absolute placement · \(key) · initial centre error \(discrepancy) px")
                guard discrepancy<0.001 else { throw FilmRequestError.failed }
            } else if board.issuedExpressions==true {
                throw FilmRequestError.failed
            }
            for (index,segment) in cuts.enumerated() {
                for frame in segment {
                    let t=p.frameClock.seconds(frame)
                    let present=visibleShots.contains(index+1)
                    guard abs(object.anim.opacity.value(at:t)-(present ? 1 : 0))<1e-6 else {
                        throw FilmRequestError.failed
                    }
                    if present,frame<start || frame>end {
                        let reference=centre(p.frameClock.seconds(frame<start ? start : end))
                        guard centre(t).distance(to:reference)<0.0001 else { throw FilmRequestError.failed }
                        holds+=1
                    }
                }
            }
            print("Online shared exposure · \(exposure.depth) · shots \(visibleShots) · \(holds) exact held frames")
            let visible=DirectorDrawing.Retouch.paintCoverage(presented,tolerance:0.01)
            guard let keys=drawing.contact,let firstKey=keys.first,let lastKey=keys.last else { throw FilmRequestError.failed }
            guard Array(first...last)==indices else { throw FilmRequestError.failed }
            let series=board.issuedSeries && indices.count>1
            let units=Double(series ? 100*indices.count : 100)
            let lo=Double(firstKey[0])/units,hi=Double(lastKey[0])/units
            let from=p.frameClock.seconds(start),to=p.frameClock.seconds(end)
            let seam=last==first ? nil : p.frameClock.seconds(cuts[last].lowerBound)
            guard keys.allSatisfy({ $0.count==3 && (0...Int(units)).contains($0[0]) }) else { throw FilmRequestError.failed }
            let authored=keys.map { key -> Double in
                if series {
                    let j=max(0,key[0]-1)/100
                    let segment=cuts[first+j]
                    let f=Double(segment.lowerBound)+Double(segment.count-1)*Double(key[0]-100*j)/100
                    return f/p.frameClock.rate
                }
                let u=Double(key[0])/100
                if let seam {
                    if u<=0.5 { return from+2*u*(seam-from-1/24.0) }
                    return seam+(2*u-1)*(to-seam)
                }
                return from+(to-from)*u
            }
            let axes=board.shots[first].palmAngles
            guard indices.allSatisfy({ board.shots[$0].palmAngles==axes }) else { throw FilmRequestError.failed }
            var worst=0.0,samples=0,turn=0.0
            var motion=[Vec2](repeating:.zero,count:authored.count)
            let walk=indices.contains { board.shots[$0].moves.contains("共同搬运") }
            if series {
                var jump=0.0
                for i in indices.dropFirst() {
                    let pre=p.frameClock.seconds(cuts[i].lowerBound-1),post=p.frameClock.seconds(cuts[i].lowerBound)
                    let current=centre(pre)
                    for time in [(pre+post)*0.5,post] { jump=max(jump,current.distance(to:centre(time))) }
                }
                print("Online shared sequence · \(indices.count) shots · \(indices.count-1) held seams · centre gap \(jump) px")
                guard jump<0.001,firstKey[0]<100,lastKey[0]>(indices.count-1)*100 else {
                    throw FilmRequestError.failed
                }
            }
            var sharedEvents=[Double]()
            if walk,board.issuedContacts==true {
                let roots=board.cast.indices.compactMap { actor in p.layers.first {
                    $0.parentID==nil && $0.order==30+actor*50 && $0.name==board.cast[actor].name
                } }
                guard roots.count==2 else { throw FilmRequestError.failed }
                for i in indices {
                    let a=p.frameClock.seconds(cuts[i].lowerBound)
                    let duration=Double(cuts[i].count-1)/p.frameClock.rate
                    for step in board.shots[i].footwork ?? [] {
                        for mark in step.loads { sharedEvents.append(a+duration*Double(mark[0])/100) }
                        for stride in step.walk ?? [] {
                            for event in stride[1...3] { sharedEvents.append(a+duration*Double(event)/100) }
                        }
                    }
                }
                sharedEvents=Set(sharedEvents).sorted()
                let times=Set(roots.flatMap { $0.anim.x.keys.map(\.time) }.filter { $0>=from && $0<=to }+sharedEvents+authored).sorted()
                var drift=0.0
                let tracks=roots.map { $0.anim.x }
                for time in times {
                    let dist=tracks.map { $0.value(at:time)-$0.value(at:from) }
                    drift=max(drift,abs(dist[0]-dist[1]))
                }
                print("Online paired displacement · \(times.count) samples · peak \(drift) px")
                guard !sharedEvents.isEmpty,drift<1e-6 else { throw FilmRequestError.failed }
            }
            for actor in board.cast.indices {
                let slot=actor*2
                let point=map.apply(Vec2(Double(grips[slot]),Double(grips[slot+1])))
                guard visible(point),let arm=p.layers.first(where:{
                    $0.name==board.cast[actor].name+" · 近臂" && $0.boundBoneIDs.count==3
                }),let tip=p.bone(arm.boundBoneIDs[2]),tip.tags.contains("director:hand") else {
                    throw FilmRequestError.failed
                }
                guard let initial=Pose(project:p,time:from).layerTransform[arm.id] else { throw FilmRequestError.failed }
                let frames=(start...end).map { p.frameClock.seconds($0) }
                for (n,time) in (authored+frames+sharedEvents).enumerated() {
                    let u:Double
                    if series {
                        let frame=time*p.frameClock.rate
                        let slot=indices.last(where:{ Double(cuts[$0].lowerBound)<=frame+1e-8 }) ?? first
                        let fraction=(frame-Double(cuts[slot].lowerBound))/Double(cuts[slot].count-1)
                        u=(Double(slot-first)+min(1,max(0,fraction)))/Double(indices.count)
                    } else {
                        u=DirectorStage.sharedCarryPhase(time,first:from,last:to,seam:seam)
                    }
                    guard u>=lo-1e-8,u<=hi+1e-8 else { continue }
                    let pose=Pose(project:p,time:time)
                    guard pose.isVisible(arm),pose.isVisible(object),
                          let palm=pose.layerTransform[arm.id],let item=pose.layerTransform[object.id] else {
                        throw FilmRequestError.failed
                    }
                    let error=try palmError(pose,palm,tip,actor:actor,angles:axes,required:board.issuedPalmAngles)
                    turn=max(turn,error)
                    worst=max(worst,item.apply(point).distance(to:palm.apply(pose.boneTail(tip))))
                    if walk,n<authored.count {
                        motion[n]=motion[n]+(palm.translation-initial.translation)*0.5
                    }
                    samples+=1
                }
            }
            // Read back the model's actual displacement between every
            // pair of written poses. Any common placement cancels.
            var registration:Vec2?
            for (i,t) in authored.enumerated() {
                let pose=Pose(project:p,time:t)
                guard let transform=pose.layerTransform[object.id],
                      object.anim.x.keys.contains(where:{ abs($0.time-t)<1e-6 }),
                      object.anim.y.keys.contains(where:{ abs($0.time-t)<1e-6 }) else { throw FilmRequestError.failed }
                let expected=Vec2(Double(keys[i][1]),Double(keys[i][2]))
                let origin=transform.apply(object.pivot)-motion[i]-expected
                if let registration { worst=max(worst,origin.distance(to:registration)) }
                else { registration=origin }
            }
            if let axes { print("Online support axes · \(axes) · maximum error \(turn) degrees") }
            print("Online shared grips · \(samples) samples · \(keys.count) authored keys · maximum error \(worst) px · ink matched")
            guard samples>=2*keys.count,worst<0.01 else { throw FilmRequestError.failed }
        }
    }

    // Some legacy cases exercise a specific stock rig, e.g. measuring a
    // known switch or emblem by slot. They remain tests of that rig.
    // A live artist receives only prose. Its layer order, colour, motion,
    // camera, body and object identity are checked from its own receipts.
    private static func legacyRigCase(_ project:Project) -> String? {
        guard !project.layers.contains(where:{ $0.tags.contains("director:issued-layer") }) else { return nil }
        return ProcessInfo.processInfo.environment["ANIMUSE_GLM54_STORY"]
    }

    private static func inspectHeld(_ p:Project,_ board:DirectorBoard,_ cuts:[Range<Int>],
                                    _ props:[String:DirectorPropDrawing]?) throws {
        let story=ProcessInfo.processInfo.environment["ANIMUSE_GLM54_STORY"]
        let events=board.shots.compactMap(\.propAction)
        if story=="cornflower" || story=="losttime" {
            guard events == [.open,.close],legacyRigCase(p)==nil || board.shots.contains(where:{ $0.lens==DirectorBoard.DetailLens.held.rawValue }) else {
                print("Online case · missing opening, closing or insert")
                throw FilmRequestError.failed
            }
        }
        guard let name=board.heldInsert,let first=events.first else { return }
        if let story=legacyRigCase(p),story=="cornflower" || story=="losttime" {
            guard let end=board.shots.lastIndex(where:{ $0.propAction != nil }),
                  let reveal=board.shots.indices.first(where:{ i in
                      let shot=board.shots[i]
                      guard i>end,let face=shot.faceBeat,(face.settle ?? face.mood)=="开心" else { return false }
                      return ["推进","拉远",DirectorBoard.DetailLens.face.rawValue].contains(shot.lens)
                  }),let first=board.shots.firstIndex(where:{ $0.prop==name && $0.carry==0 }),
                  (story != "cornflower" || first==0) else {
                print("Online held ending · missing initial grip or visible smile")
                throw FilmRequestError.failed
            }
            guard let skull=p.layers.first(where:{ $0.tags.contains("director:body:头") }),
                  skull.tags.contains("director:portrait-push:\(reveal+1)") ||
                  skull.tags.contains("director:portrait-pull:\(reveal+1)") ||
                  skull.tags.contains("director:detail:\(reveal+1):"+DirectorBoard.DetailLens.face.rawValue)
            else { throw FilmRequestError.failed }
            print("Online held ending · first possession \(first+1) · last action \(end+1) · visible smile \(reveal+1)")
            guard let start=board.shots.firstIndex(where:{ $0.propAction == .open }),
                  let response=board.shots.indices.first(where:{ i in
                      guard start<i,i<end,let face=board.shots[i].faceBeat,
                            face.actor==0 else { return false }
                      return story=="cornflower" ? face.lowersHead : face.mood=="惊讶"
                  }) else {
                print("Online held interval · missing performance between operations")
                throw FilmRequestError.failed
            }
            print("Online held order · open \(start+1) · response \(response+1) · close \(end+1) · smile \(reveal+1)")
        }
        let objects=p.layers.filter { $0.tags.contains("film-prop:"+name) }
        guard objects.count==1,let object=objects.first,let rest=object.art,
              let label=object.tags.first(where:{ $0.hasPrefix("director:case:") }),
              let arm=p.layers.first(where:{ $0.tags.contains("director:body:近臂") }),
              let begin=board.shots.firstIndex(where:{ $0.prop==name }),object.pointAnimation != nil else {
            throw FilmRequestError.failed
        }
        let indices=label.split(separator:":").compactMap { Int($0) }
        guard indices.count==3,indices.allSatisfy(rest.shapes.indices.contains) else { throw FilmRequestError.failed }
        let body=indices[0],outside=indices[1],inside=indices[2]
        if let dial=object.tags.first(where:{ $0.hasPrefix("director:dial:") }) {
            let a=dial.split(separator:":").compactMap { Int($0) }
            guard a.count==3,(0..<720).contains(a[0]),
                  story != "losttime" || a[0]==4*60+35 else { throw FilmRequestError.failed }
            for (index,turn) in [(a[1],Double(a[0])/720),(a[2],Double(a[0]%60)/60)] {
                guard rest.shapes.indices.contains(index) else { throw FilmRequestError.failed }
                let ring=LiveCloth.polygon(rest.shapes[index])
                guard ring.count>=4 else { throw FilmRequestError.failed }
                let reference=Vec2(0,-1).rotated(by:turn*2*Double.pi)
                let ray=ring[0]-ring[2]
                guard ray.length>2,ray.dot(reference)/ray.length>0.99999 else { throw FilmRequestError.failed }
            }
            if legacyRigCase(p)=="losttime" {
                guard rest.shapes.indices.contains(body+8),
                      let face=DirectorCelPaint.rgb(rest.shapes[body+8].fillHex),
                      let ink=DirectorCelPaint.rgb(rest.shapes[a[1]].fillHex) else { throw FilmRequestError.failed }
                print("Online dial paint · face \(face) · hands \(ink)")
                guard face[0]>=201,face[1]>=195,face[2]>=155,face[0]>=face[2],
                      (face.max() ?? 255)-(face.min() ?? 0)<=70,(ink.max() ?? 255)<90,
                      rest.shapes[a[1]].fillHex==rest.shapes[a[2]].fillHex else { throw FilmRequestError.failed }
            }
            print("Online case · dial · \(a[0]) minutes · two hands aligned")
        } else if story=="losttime" { throw FilmRequestError.failed }
        if legacyRigCase(p)=="cornflower",!object.tags.contains("director:emblem:flower:6") {
            print("Online case · six-petal flower missing")
            throw FilmRequestError.failed
        }
        let front=p.layers.filter { $0.tags.contains(where:{ $0.hasPrefix("director:thumb-over:") }) }
        let hasFingers=arm.tags.contains(DirectorStage.fingerTag)
        guard front.count<=1,!hasFingers || front.count==1 else { throw FilmRequestError.failed }
        if let thumb=front.first,let mark=thumb.tags.first(where:{ $0.hasPrefix("director:thumb-over:") }) {
            let slots=mark.split(separator:":").compactMap { Int($0) }
            guard thumb.order>object.order,slots.count==2,slots[0]>=0,(1...3).contains(slots[1]) else {
                throw FilmRequestError.failed
            }
            let range=slots[0]..<(slots[0]+slots[1])
            var samples=0,covered=0,maxDistance=0.0
            for i in begin..<cuts.count {
                let cut=cuts[i]
                for f in Set([cut.lowerBound,cut.lowerBound+cut.count/2,cut.upperBound-1]) {
                    let pose=Pose(project:p,time:p.frameClock.seconds(f))
                    guard pose.isVisible(thumb),let hand=VectorPointPose(layer:arm,pose:pose)?.canvas,
                          let face=VectorPointPose(layer:thumb,pose:pose)?.canvas,
                          let prop=VectorPointPose(layer:object,pose:pose)?.canvas,
                          range.upperBound<=hand.shapes.count,face.shapes.count==range.count else {
                        throw FilmRequestError.failed
                    }
                    let raw=VectorArt(shapes:Array(hand.shapes[range]))
                    let a=PointEditing.points(in:raw),b=PointEditing.points(in:face)
                    guard raw.pointTopology==face.pointTopology,a.count==b.count else { throw FilmRequestError.failed }
                    for (u,v) in zip(a,b) {
                        maxDistance=max(maxDistance,u.position.distance(to:v.position))
                    }
                    if board.shots[i].lens==DirectorBoard.DetailLens.held.rawValue {
                        let hull=VectorArt(shapes:[prop.shapes[body]])
                        let inside=DirectorDrawing.Retouch.paintCoverage(hull,tolerance:0.02)
                        let finger=LiveCloth.polygon(face.shapes[0])
                        if finger.contains(where:inside),finger.contains(where:{ !inside($0) }) { covered+=1 }
                        samples+=1
                    }
                }
            }
            print("Online case · thumb crosses rim \(covered)/\(samples) · registration \(maxDistance) px")
            guard maxDistance<0.01,samples==0 || covered==samples else { throw FilmRequestError.failed }
        }
        for i in board.shots.indices where board.continuesGrip(at:i) {
            let shot=board.shots[i]
            guard i>begin,shot.prop==name,shot.propAction==nil,shot.carry==nil || shot.carry==0,
                  shot.faceBeat==nil || FilmAgentStory.FacePhrase(actor:0,shot:shot,cut:cuts[i],cue:"") != nil,
                  let holder=p.layer(arm.parentID),holder.tags.contains("director:cradle:\(i+1)") else {
                throw FilmRequestError.failed
            }
            print("Online continued grip · shot \(i+1) · face \(shot.faceBeat != nil) · single object")
        }
        // Evaluate foreshortening perpendicular to the *submitted* axis.
        // The artist may draw an oblique hinge or faces of different sizes.
        // Use neither the legacy lid orientation nor a common width.
        let normal:Vec2
        var surfaces=[outside..<outside+1,inside..<inside+1]
        if let drawing=props?[name],let lid=drawing.lid {
            let a=lid.axis
            guard label.hasSuffix(":drawn"),a.count==2 || a.count==4,
                  outside==lid.cover,inside==lid.inside,lid.inside<lid.cover,
                  lid.cover<(lid.fixed ?? drawing.paths.count),
                  rest.shapes.count==drawing.paths.count else { throw FilmRequestError.failed }
            if a.count==2 { normal=Vec2(Double(a[0]),Double(a[1])).normalized }
            else { normal=Vec2(Double(a[2]-a[0]),Double(a[3]-a[1])).perpendicular.normalized }
            guard normal.length>0.999 else { throw FilmRequestError.failed }
            surfaces=[lid.cover..<(lid.fixed ?? drawing.paths.count),lid.inside..<lid.cover]
            print("Online case · measured along submitted normal · \(surfaces.map(\.count)) face paths")
        } else {
            guard !label.hasSuffix(":drawn") else { throw FilmRequestError.failed }
            normal=label.hasSuffix(":top") ? Vec2(0,1) : Vec2(1,0)
        }
        func extent(_ art:VectorArt,_ range:Range<Int>) -> Double {
            var low=Double.infinity,high = -Double.infinity
            for i in range {
                for q in LiveCloth.polygon(art.shapes[i]) {
                    let d=q.dot(normal)
                    low=min(low,d);high=max(high,d)
                }
            }
            return high-low
        }
        let outerSize=extent(rest,surfaces[0]),innerSize=extent(rest,surfaces[1])
        guard outerSize>1,innerSize>1 else { throw FilmRequestError.failed }
        var open=first == .close
        var error=0.0,controls=0,edge=0,drift=0.0
        let clock=p.frameClock
        for i in begin..<cuts.count {
            let action=board.shots[i].propAction
            let cut=cuts[i],last=cut.upperBound-1
            var previous:Double?
            var crossing=Double.infinity,at=0
            for tick in 2*cut.lowerBound...2*last {
                try Task.checkCancellation()
                let t=Double(tick)/(2*clock.rate),pose=Pose(project:p,time:t)
                guard pose.isVisible(object),let m=pose.layerTransform[object.id],
                      let grip=FilmPropFoley.Grip.layer(arm.id).point(in:p,pose:pose),
                      let art=object.vectorArt(at:t,samplingPaint:false),
                      art.shapes[body].commands==rest.shapes[body].commands else { throw FilmRequestError.failed }
                let delta=m.apply(.zero).distance(to:grip)
                if tick.isMultiple(of:2) { error=max(error,delta) }
                else { drift=max(drift,delta) }
                let outer=extent(art,surfaces[0])/outerSize,inner=extent(art,surfaces[1])/innerSize
                let state=inner-outer
                if let previous {
                    if action == .open && state<previous-0.0001 { throw FilmRequestError.failed }
                    if action == .close && state>previous+0.0001 { throw FilmRequestError.failed }
                }
                previous=state
                if min(outer,inner)>0.001 { edge+=1 }
                if outer+inner<crossing { crossing=outer+inner;at=tick/2 }
                if action==nil || tick==2*cut.lowerBound || tick==2*last {
                    let expected=action != nil && tick==2*last ? !open : open
                    guard expected ? inner>0.89 && outer<0.001 : outer>0.99 && inner<0.001 else {
                        print("Online case · discontinuity at half frame \(tick) · expected open \(expected) · fractions \(outer) \(inner)")
                        throw FilmRequestError.failed
                    }
                }
                controls+=1
            }
            if let action {
                guard crossing<0.55 else { throw FilmRequestError.failed }
                print("Online case · \(action.rawValue) · shot \(i+1) · edge at \(at) · ratio \(crossing)")
                open.toggle()
            }
            if action != nil || board.shots[i].lens==DirectorBoard.DetailLens.held.rawValue,
               let path=ProcessInfo.processInfo.environment["ANIMUSE_GLM54_PREVIEWS"],!path.isEmpty {
                let folder=URL(fileURLWithPath:path,isDirectory:true).appendingPathComponent("case")
                try FileManager.default.createDirectory(at:folder,withIntermediateDirectories:true)
                for f in Set([cut.lowerBound,(cut.lowerBound+at)/2,at,(at+last)/2,last]).sorted() {
                    let data=try StandaloneSVG.encode(p,time:clock.seconds(f))
                    let target=folder.appendingPathComponent("frame-\(f)-\(UUID().uuidString).svg")
                    try data.write(to:target,options:.withoutOverwriting)
                }
            }
        }
        print("Online case · \(controls) samples · grip error \(error) · in-betweens \(drift) · overlapping faces \(edge)")
        guard error<0.01,drift<1,edge==0 else { throw FilmRequestError.failed }
    }

    static func inspectDetails(_ p:Project,board:DirectorBoard,cuts:[Range<Int>],places:[String],
                               sets:[String:DirectorScenery]?) throws {
        let direct=p.layers.contains { $0.tags.contains("director:issued-layer") }
        if direct,board.shots.contains(where:{ $0.lens==DirectorBoard.DetailLens.fixture.rawValue }) {
            let bodies=p.layers.filter { $0.tags.contains("director:issued-layer") }
            let floors=p.layers.filter { $0.tags.contains(where:{ $0.hasPrefix("director:issued-floor:") }) }
            let grips=p.layers.filter { $0.tags.contains("director:ink-grasp") }
            guard !bodies.isEmpty,floors.count==board.cast.count else {
                throw FilmRequestError.failed
            }
            var isolated=0,returned=0
            for (i,cut) in cuts.enumerated() {
                let clean=board.shots[i].lens==DirectorBoard.DetailLens.fixture.rawValue
                let frames=clean ? Array((2*cut.lowerBound)...(2*(cut.upperBound-1))) :
                    [2*cut.lowerBound,2*(cut.upperBound-1)]
                for tick in frames {
                    try Task.checkCancellation()
                    let pose=Pose(project:p,time:Double(tick)/(2*p.frameClock.rate))
                    if clean {
                        guard !bodies.contains(where:{ pose.isVisible($0) }),
                              floors.allSatisfy({ pose.effectiveOpacity($0)<=0.001 }),
                              grips.allSatisfy({ !pose.isVisible($0) }) else {
                            print("Online clean plate · exposed actor or ground · half frame \(tick)")
                            throw FilmRequestError.failed
                        }
                        isolated+=1
                    } else {
                        guard bodies.contains(where:{ pose.isVisible($0) }) else { throw FilmRequestError.failed }
                        returned+=1
                    }
                }
            }
            print("Online clean plate · \(isolated) isolated samples · \(returned) actor boundaries")
        }
        for (i,cut) in cuts.enumerated() {
            guard let request=DirectorBoard.DetailLens(rawValue:board.shots[i].lens) else { continue }
            let prefix="director:detail:\(i+1):"
            let entry=Pose(project:p,time:p.frameClock.seconds(cut.lowerBound))
            let alternate=p.layers.first { layer in
                layer.tags.contains(where:{ $0.hasPrefix("director:glance-angle:") }) &&
                    layer.tags.contains(where:{ $0.hasPrefix(prefix) }) && entry.isVisible(layer)
            }
            guard let layer=alternate ?? p.layers.first(where:{ $0.tags.contains(where:{ $0.hasPrefix(prefix) }) }),
                  let lens=DirectorBoard.DetailLens.allCases.first(where:{ layer.tags.contains(prefix+$0.rawValue) }) else {
                print("Online detail · shot \(i+1) · \(request.rawValue) · ordinary framing")
                if direct || request == .button || request == .held || request == .shoes { throw FilmRequestError.failed }
                continue
            }
            if direct,request != lens {
                print("Online direct detail · requested \(request.rawValue), tagged \(lens.rawValue) in shot \(i+1)")
                throw FilmRequestError.failed
            }
            let window=direct && (lens == .eyes || lens == .face || lens == .fixture || (lens == .held && board.issuedBindings==true))
            if direct,board.issuedViews==true,lens == .eyes || lens == .face {
                let selected=board.cast.count==1 ? 0 : (board.shots[i].inkFocus ?? -1)
                guard board.cast.indices.contains(selected),layer.tags.contains("director:body:头"),
                      layer.name.hasPrefix(board.cast[selected].name+" · ") else { throw FilmRequestError.failed }
                print("Online portrait selection · \(board.cast.count) actors · \(selected) registered head · shot \(i+1)")
            }
            let cue=board.inkWindow(i) ?? [74,74,50,50]
            let tracking=window && cue.count==5 ? cue[4] : 0
            var followOrigin:Vec2?,followError=0.0,panDistance=0.0
            var priorZoom:Double?
            let target:Layer,paths:[Int]
            var metal=[Int](),eyelets=[Int]()
            var low=Double.infinity,spacing=Double.infinity,buttonSamples=0
            if request == .button && lens != request { throw FilmRequestError.failed }
            switch lens {
            case .held:
                guard request==lens,let key=board.shots[i].prop,
                      layer.tags.contains("film-prop:"+key),layer.art != nil else { throw FilmRequestError.failed }
                target=layer
                paths=[]
            case .button:
                guard request==lens,layer.tags.contains("director:body:躯干"),let art=layer.art,
                      let tag=layer.tags.first(where:{ $0.hasPrefix("director:button:") })
                else { throw FilmRequestError.failed }
                let indices=tag.split(separator:":").compactMap { Int($0) }
                guard indices.count==2,let first=indices.first,let last=indices.last,
                      first>=0,last<=art.shapes.count,last>first+16 else { throw FilmRequestError.failed }
                let circles=(first..<last).filter { art.pointTopology[$0]=="MCCCCZ" }
                guard circles.count==13,circles.first==first else { throw FilmRequestError.failed }
                eyelets=[6,8,10,12].map { circles[$0] }
                target=layer
                paths=[first]
                print("Online sewn button · \(last-first) contours · four eyelets · \(art.shapes[first+2].fillHex) · \(art.shapes[last-3].fillHex)")
            case .shoes:
                guard request==lens,layer.tags.contains("director:body:近腿"),let art=layer.art,
                      let mark=layer.tags.first(where:{ $0.hasPrefix("director:shoe-start:") }),
                      let first=Int(mark.dropFirst("director:shoe-start:".count)),first>0,
                      art.shapes.count>=first+10 else { throw FilmRequestError.failed }
                target=layer
                paths=Array(first..<art.shapes.count)
            case .hand:
                guard request==lens,layer.tags.contains("director:body:近臂"),
                      let art=layer.art,art.shapes.count>=20 else { throw FilmRequestError.failed }
                target=layer
                paths=Array(art.shapes.indices.suffix(20))
            case .weld,.scratch,.crack:
                guard request==lens,let kind=lens.mark,let set=sets?[places[i]],
                      let patch=set.pieces.first(where:{ $0.surface?.kind==kind }),
                      layer.tags.contains("film-design-surface:"+kind.rawValue),
                      layer.name==places[i]+" · "+patch.name else { throw FilmRequestError.failed }
                target=layer
                paths=[0]
            case .fixture,.dial,.lamp:
                guard request==lens else { throw FilmRequestError.failed }
                let number=places.prefix(i+1).filter { $0==places[i] }.count
                if lens == .fixture,let detail=sets?[places[i]]?.focusInk(shot:number) {
                    guard layer.tags.contains("film-ink-detail"),layer.name==places[i]+" · "+detail.piece,
                          let art=layer.art,detail.box(art) != nil else { throw FilmRequestError.failed }
                    target=layer
                    paths=Array(detail.paths)
                    print("Online detail · direct insert · \(paths.count) authored paths")
                    break
                }
                guard let set=sets?[places[i]],let item=set.pieces.first(where:{ $0.name==set.landmark }),
                      let plate=p.layers.first(where:{ $0.name==places[i]+" · "+item.name && $0.tags.contains("film-design-landmark") }),
                      let path=item.lights?.first(where:{ $0.field == .glass || $0.field == .dial })?.path,
                      let shapes=plate.art?.shapes,shapes.indices.contains(path) else { throw FilmRequestError.failed }
                let lamp=item.lights?.first?.field == .lantern
                guard request == .fixture || request == (lamp ? .lamp : .dial) else { throw FilmRequestError.failed }
                target=layer
                if layer.id==plate.id { paths=[path] }
                else {
                    guard plate.tags.contains("film-lamp-rise"),layer.tags.contains("film-set:"+places[i]),
                          layer.tags.contains("film-lamp-housing"),layer.order+1==plate.order,
                          let pane=layer.art?.shapes.firstIndex(where:{ $0.commands==shapes[path].commands }) else {
                        throw FilmRequestError.failed
                    }
                    paths=[pane]
                }
                if !lamp,let ink=target.vectorArt(at:p.frameClock.seconds(cut.upperBound-1),samplingPaint:false) {
                    // Read the hand tips on the projected dial. Native
                    // hands share a blade topology regardless of any sky
                    // reflections inserted ahead of the minute divisions.
                    let axle=Rect.bounding(points:LiveCloth.polygon(ink.shapes[path])).center
                    let types=ink.pointTopology
                    let hands=types.indices.filter { types[$0]=="MLLQLLQLZ" }
                    if hands.count==2 {
                        var degrees=[Int]()
                        for i in hands {
                            guard let tip=ink.shapes[i].commands[4].endPoint else { throw FilmRequestError.failed }
                            let d=tip-axle
                            degrees.append((Int((atan2(d.x,-d.y)*180/Double.pi).rounded())+360)%360)
                        }
                        print("Online dial · clockwise degrees from twelve \(degrees)")
                    }
                }
                if lamp,shapes.count==30,let ink=target.art {
                    // Locate each piece of the permanent casing by its
                    // actual paths. The unlit backing omits radial light.
                    for shape in shapes.dropFirst(3) where shape.gradient?.isRadial != true {
                        guard let id=ink.shapes.firstIndex(where:{ $0.commands==shape.commands }) else {
                            throw FilmRequestError.failed
                        }
                        metal.append(id)
                    }
                    guard metal.count>=20 else { throw FilmRequestError.failed }
                    let panes=(item.lights ?? []).filter { $0.field == .glass }
                    guard panes.count==3 else { throw FilmRequestError.failed }
                    var facets=0
                    for pane in panes {
                        guard shapes.indices.contains(pane.path),
                              let glass=ink.shapes.first(where:{ $0.commands==shapes[pane.path].commands }),
                              let stops=glass.gradient?.stops,!stops.isEmpty else {
                            print("Online housing · missing pane")
                            throw FilmRequestError.failed
                        }
                        if target.id != plate.id {
                            guard stops.count==7,stops[0].offset==0,stops[6].offset==1,
                                  stops[3].offset<stops[4].offset,stops[4].offset-stops[3].offset<0.02,
                                  stops[3].hex != stops[4].hex else {
                                print("Online housing · reflection boundary missing")
                                throw FilmRequestError.failed
                            }
                        }
                        facets+=1
                    }
                    print("Online housing · \(metal.count) contours · \(facets) shaded · permanent \(target.id != plate.id)")
                }
            case .eyes:
                target=p.layers.first { $0.tags.contains("film-eyes") && $0.parentID==layer.parentID } ?? layer
                guard let art=target.art else { throw FilmRequestError.failed }
                let eyes=target.tags.filter { $0.hasPrefix("director:ink-eye:") }
                if target.tags.contains("film-eyes") {
                    guard DirectorPart.EyeGroup.eyeCounts.contains(art.shapes.count) else {
                        print("Online eye insert · invalid separated group · \(art.shapes.count) paths")
                        throw FilmRequestError.failed
                    }
                    paths=Array(art.shapes.indices)
                } else if !eyes.isEmpty {
                    guard (1...2).contains(eyes.count) else { throw FilmRequestError.failed }
                    var visible=[Int]()
                    for eye in eyes {
                        let pair=eye.split(separator:":").suffix(2).compactMap { Int($0) }
                        guard pair.count==2,pair[0]>=0,DirectorPart.EyeGroup.eyeCounts.contains(pair[1]),
                              pair[0]<=art.shapes.count-pair[1] else {
                            print("Online eye insert · incorrect source range · \(pair) · \(art.shapes.count) available")
                            throw FilmRequestError.failed
                        }
                        visible+=Array(pair[0]..<(pair[0]+pair[1]))
                    }
                    guard Set(visible).count==visible.count else { throw FilmRequestError.failed }
                    paths=visible
                    print("Online direct eye insert · \(eyes.count) eyes · \(visible.count) paths")
                } else {
                    paths=art.shapes.indices.filter {
                        let stops=art.shapes[$0].gradient?.stops?.map(\.offset)
                        return stops==DirectorPortrait.archedLid || stops==DirectorPortrait.classicLid
                    }
                    guard (1...2).contains(paths.count) else { throw FilmRequestError.failed }
                }
            case .face:
                target=layer
                paths=[]
            }
            let actor=lens.isInsert && lens != .held ? p.layers.filter { layer in
                layer.tags.contains(where:{ $0.hasPrefix("director:body:") || $0.hasPrefix("director:glance-angle:") })
            } : []
            if lens.isInsert && lens != .held && actor.isEmpty { throw FilmRequestError.failed }
            var width=0.0,height=0.0,start:CameraState?
            let closed:Layer?
            if direct,lens == .face,let focus=DirectorBoard.focusIndex(board.shots[i],count:board.cast.count),
               board.cast.indices.contains(focus) {
                closed=p.layers.first { $0.name==board.cast[focus].name+" · 闭合" }
            } else { closed=nil }
            var lips=0,least=Double.infinity,peak=0.0
            let opposite=lens == .hand ? p.layers.first { $0.tags.contains("director:body:远臂") } : nil
            var margin=Double.infinity
            let grip=lens == .hand ? DirectorFigure.HandAct.plan(board,cuts)[i] : nil
            let garment=lens == .hand ? p.layers.first {
                $0.parentID==target.parentID && $0.tags.contains("director:body:躯干")
            } : nil
            let tab=garment?.tags.first { $0.hasPrefix(DirectorFigure.Fastening.tag) }?
                .split(separator:":").compactMap { Int($0) }.first
            var pullRoom=Double.infinity,pullSamples=0
            var lastCentre:Vec2?,lastDelta:Vec2?,step=0.0,acceleration=0.0
            var horizontal=0.0,handRoom=Double.infinity
            let shoePair=lens == .shoes ? p.layers.filter { candidate in
                candidate.parentID==target.parentID && (candidate.tags.contains("director:body:近腿") ||
                    candidate.tags.contains("director:body:远腿"))
            } : []
            var soleWidth=Double.infinity,footRoom=Double.infinity,shoeSamples=0
            var gapToFloor=0.0
            let floorLayer=lens == .shoes ? p.layers.first { $0.name.hasPrefix("投影 · ") && $0.parentID==nil } : nil
            let sheetFloor=board.issuedFloors ? places.firstIndex(of:places[i]).flatMap { board.shots[$0].floorY?.first } : nil
            var edge=Double.infinity,checks=0
            for tick in (2*cut.lowerBound)...(2*(cut.upperBound-1)) {
                try Task.checkCancellation()
                let pose=Pose(project:p,time:Double(tick)/(2*p.frameClock.rate))
                let camera=pose.camera
                if start==nil { start=camera }
                if let closed,pose.isVisible(closed),let paint=VectorPointPose(layer:closed,pose:pose) {
                    let thickness=DirectorInk.meanWidth(paint.canvas.shapes)*camera.zoom
                    least=min(least,thickness);peak=max(peak,thickness);lips+=1
                }
                guard pose.isVisible(target),let first=start,
                      lens == .hand ? abs(first.zoom-camera.zoom)<0.001 : (tracking>0 || first.center.distance(to:camera.center)<0.01),
                      window || (camera.zoom>=first.zoom-0.001 && camera.zoom<=first.zoom*1.05),
                      let art=VectorPointPose(layer:target,pose:pose)?.canvas,
                      paths.allSatisfy(art.shapes.indices.contains) else { throw FilmRequestError.failed }
                let box=paths.isEmpty ? art.bounds : Rect.bounding(points:paths.flatMap { LiveCloth.polygon(art.shapes[$0]) })
                if window {
                    let dx=p.canvasWidth/(2*camera.zoom),dy=p.canvasHeight/(2*camera.zoom)
                    guard (4...5).contains(cue.count),(0...100).contains(tracking),
                          camera.center.x>=dx-0.01,camera.center.x<=p.canvasWidth-dx+0.01,
                          camera.center.y>=dy-0.01,camera.center.y<=p.canvasHeight-dy+0.01 else {
                        print("Online ink framing · outside canvas at half frame \(tick)")
                        throw FilmRequestError.failed
                    }
                    if tracking>0 {
                        panDistance=max(panDistance,camera.center.distance(to:first.center))
                        // Independent half-frame measurements. Opening lids
                        // and pupil poses do not move a registered eye box.
                        if lens == .held || lens == .fixture {
                            if followOrigin==nil { followOrigin=box.center }
                            guard let origin=followOrigin else { throw FilmRequestError.failed }
                            let expected=first.center+(box.center-origin)*(Double(tracking)/100)
                            followError=max(followError,expected.distance(to:camera.center))
                        }
                    }
                    if let priorZoom {
                        if cue[1]<=cue[0],camera.zoom>priorZoom+0.0001 { throw FilmRequestError.failed }
                        if cue[1]>=cue[0],camera.zoom<priorZoom-0.0001 { throw FilmRequestError.failed }
                    }
                    priorZoom=camera.zoom
                }
                if lens == .shoes {
                    guard shoePair.count==2,let floorLayer,
                          let floor=pose.layerTransform[floorLayer.id]?.apply(.zero).y,
                          abs(floor-Double(sheetFloor ?? 869))<0.01 else { throw FilmRequestError.failed }
                    // Derive the shoe from the sole on the leg drawing
                    // without reading the camera's selected path range.
                    for leg in shoePair {
                        guard let foot=p.bone(leg.boundBoneIDs.last),pose.isVisible(leg),
                              let m=pose.layerTransform[leg.id],let rest=leg.art,
                              let ink=VectorPointPose.reference(leg,in:pose)?.canvas else { throw FilmRequestError.failed }
                        let sole=m.apply(pose.boneTail(foot))
                        let feet=rest.shapes.indices.filter { j in
                            let bound=Rect.bounding(points:LiveCloth.polygon(rest.shapes[j]))
                            return bound.minY>rest.bounds.maxY-0.17*rest.bounds.height
                        }
                        guard feet.count>=10 else { throw FilmRequestError.failed }
                        let points=feet.flatMap { LiveCloth.polygon(ink.shapes[$0]) }
                        let area=Rect.bounding(points:points)
                        guard points.contains(where:{ $0.distance(to:sole)<0.75 }),
                              DirectorStage.ensembleFits(area,centre:camera.center,zoom:camera.zoom,
                                width:p.canvasWidth,height:p.canvasHeight,safeFraction:0.94) else { throw FilmRequestError.failed }
                        soleWidth=min(soleWidth,area.width*camera.zoom)
                        footRoom=min(footRoom,p.canvasHeight/2-(area.maxY-camera.center.y)*camera.zoom)
                        gapToFloor=max(gapToFloor,abs(area.maxY-floor)*camera.zoom)
                        shoeSamples+=1
                    }
                }
                if lens == .button {
                    guard eyelets.allSatisfy(art.shapes.indices.contains) else { throw FilmRequestError.failed }
                    let centres=eyelets.map { Rect.bounding(points:LiveCloth.polygon(art.shapes[$0])).center }
                    for j in centres.indices {
                        let a=centres[j],b=centres[(j+1)%4]
                        let axis=centres[(j+2)%4].lerp(a,0.5)
                        guard box.contains(a),axis.distance(to:box.center)<box.height*0.03 else {
                            throw FilmRequestError.failed
                        }
                        spacing=min(spacing,a.distance(to:b)*camera.zoom)
                    }
                    low=min(low,box.height*camera.zoom)
                    buttonSamples+=1
                    guard low>=360,spacing>=38 else { throw FilmRequestError.failed }
                }
                if lens == .hand {
                    let center=camera.center
                    let edgeX=p.canvasWidth*0.5-max(box.maxX-center.x,center.x-box.minX)*camera.zoom
                    let edgeY=p.canvasHeight*0.5-max(box.maxY-center.y,center.y-box.minY)*camera.zoom
                    handRoom=min(handRoom,edgeX,edgeY)
                    if tick%2==0 {
                        if let lastCentre {
                            let delta=(center-lastCentre)*camera.zoom
                            horizontal=max(horizontal,abs(delta.x))
                            step=max(step,delta.length)
                            if let lastDelta { acceleration=max(acceleration,delta.distance(to:lastDelta)) }
                            lastDelta=delta
                        }
                        lastCentre=center
                    }
                }
                if let grip,grip.pullsSlider || grip.holdsSlider || grip.dropsSlider,
                   grip.sample(tick/2).press>0 || grip.sample((tick+1)/2).press>0 {
                    guard let seam=garment,let j=tab,j>=4,pose.isVisible(seam),
                          let metal=VectorPointPose.reference(seam,in:pose)?.canvas,
                          j<metal.shapes.count-2 else { throw FilmRequestError.failed }
                    for k in (j-4)...(j+2) {
                        for v in LiveCloth.polygon(metal.shapes[k]) {
                            let dx=p.canvasWidth/2-abs(v.x-camera.center.x)*camera.zoom
                            let dy=p.canvasHeight/2-abs(v.y-camera.center.y)*camera.zoom
                            pullRoom=min(pullRoom,dx,dy)
                        }
                    }
                    pullSamples+=1
                }
                if let opposite,pose.isVisible(opposite),
                   let ink=VectorPointPose(layer:opposite,pose:pose)?.canvas,ink.shapes.count>=20 {
                    let far=Rect.bounding(points:ink.shapes.suffix(20).flatMap { LiveCloth.polygon($0) })
                    let x=max(far.minX-camera.center.x,camera.center.x-far.maxX)*camera.zoom-p.canvasWidth/2
                    let y=max(far.minY-camera.center.y,camera.center.y-far.maxY)*camera.zoom-p.canvasHeight/2
                    margin=min(margin,max(x,y))
                }
                if !metal.isEmpty {
                    let shell=Rect.bounding(points:metal.flatMap { LiveCloth.polygon(art.shapes[$0]) })
                    let horizontal=max(camera.center.x-shell.minX,shell.maxX-camera.center.x)*camera.zoom
                    let vertical=max(camera.center.y-shell.minY,shell.maxY-camera.center.y)*camera.zoom
                    edge=min(edge,p.canvasWidth/2-horizontal,p.canvasHeight/2-vertical)
                    guard edge>=0 else { throw FilmRequestError.failed }
                    checks+=1
                }
                for part in actor where pose.isVisible(part) {
                    let c=camera.center,w=p.canvasWidth/(2*camera.zoom),h=p.canvasHeight/(2*camera.zoom)
                    guard let bounds=EvaluatedFraming.bounds(part.id,pose:pose),
                          bounds.minX>=c.x+w || bounds.maxX<=c.x-w || bounds.minY>=c.y+h || bounds.maxY<=c.y-h else {
                        print("Online detail · actor intrudes at half frame \(tick)")
                        throw FilmRequestError.failed
                    }
                }
                if lens == .crack {
                    guard DirectorStage.ensembleFits(art.bounds,centre:camera.center,zoom:camera.zoom,width:p.canvasWidth,
                                                     height:p.canvasHeight,safeFraction:0.99) else {
                        print("Online detail · clipped stone branch at half frame \(tick)")
                        throw FilmRequestError.failed
                    }
                }
                // A completely shut lid has no exposed white.
                if lens == .eyes && box.height<0.001 { continue }
                guard DirectorStage.ensembleFits(box,centre:camera.center,zoom:camera.zoom,width:p.canvasWidth,
                                                 height:p.canvasHeight,safeFraction:0.98) else {
                    print("Online detail · \(lens.rawValue) clipped at half frame \(tick)")
                    throw FilmRequestError.failed
                }
                width=max(width,box.width*camera.zoom)
                height=max(height,box.height*camera.zoom)
            }
            if lips>0 {
                print("Online projected mouth · \(lips) half frames · mean stroke \(least)…\(peak) px")
                guard peak.isFinite,peak>=0.8 else { throw FilmRequestError.failed }
            }
            print("Online detail · shot \(i+1) · \(lens.rawValue) · \(cut) · peak \(Int(width)) × \(Int(height)) · zoom \(start?.zoom ?? 0)")
            if tracking>0 {
                print("Online detail tracking · shot \(i+1) · \(tracking)% · pan \(panDistance) pixels")
                if followOrigin != nil {
                    print("Online tracking error · \(2*cut.count-1) half-frame samples · \(followError) pixels")
                    guard followError<0.01 else { throw FilmRequestError.failed }
                }
            }
            if window,let first=start,let last=priorZoom {
                print("Online ink framing · \(i+1) · \(board.inkWindow(i) == nil ? "hold" : "authored") \(cue) · zoom \(first.zoom) to \(last)")
            }
            if lens == .hand,i>0,let start,let previous=cuts[i-1].last,
               layer.tags.contains(where:{ $0.hasPrefix("director:hand-take:") &&
                   $0.hasSuffix(":\(i+1)") && $0 != "director:hand-take:\(i+1):\(i+1)" }) {
                let before=Pose(project:p,time:p.frameClock.seconds(previous)).camera
                let pan=before.center.distance(to:start.center)*start.zoom
                print("Online continuous hand · shot \(i+1) · zoom difference \(abs(before.zoom-start.zoom)) · pan \(pan) px")
                guard abs(before.zoom-start.zoom)<0.00001 else { throw FilmRequestError.failed }
            }
            if lens == .button,i>0,let start,let previous=cuts[i-1].last,
               layer.tags.contains(where:{ $0.hasPrefix("director:button-take:") &&
                   $0.hasSuffix(":\(i+1)") && $0 != "director:button-take:\(i+1):\(i+1)" }) {
                let before=Pose(project:p,time:p.frameClock.seconds(previous)).camera
                let half=Pose(project:p,time:(Double(previous)+0.5)/p.frameClock.rate).camera
                let drift=max(before.center.distance(to:start.center),half.center.distance(to:start.center))*start.zoom
                let growth=100*(start.zoom/before.zoom-1)
                print("Online continuous button · shot \(i+1) · zoom change \(growth)% · pan \(drift) px")
                guard drift<0.01,half.zoom>=before.zoom-1e-6,half.zoom<=start.zoom+1e-6,
                      abs(half.zoom-(before.zoom+start.zoom)/2)<1e-5 else { throw FilmRequestError.failed }
            }
            if lens == .shoes {
                print("Online sole to floor · \(gapToFloor) px at lens scale")
                guard shoeSamples>=2,soleWidth>=360,footRoom>=55,gapToFloor<1 else { throw FilmRequestError.failed }
                print("Online shoe insert · \(shoeSamples) feet · minimum \(Int(soleWidth)) px · floor margin \(Int(footRoom)) px")
            }
            if buttonSamples>0 {
                print("Online closure · \(buttonSamples) samples · min height \(Int(low)) · min spacing \(Int(spacing))")
            }
            if let grip,grip.pullsSlider || grip.holdsSlider || grip.dropsSlider {
                print("Online slider in frame · \(pullSamples) contacts · minimum border \(pullRoom) px")
                guard pullSamples>0,pullRoom>42 else { throw FilmRequestError.failed }
            }
            if lens == .hand {
                print("Online hand move · step \(step) px · horizontal \(horizontal) · acceleration \(acceleration) · border \(handRoom)")
                guard handRoom>42,step.isFinite,acceleration.isFinite else { throw FilmRequestError.failed }
            }
            if margin.isFinite {
                let isolated=layer.tags.contains("director:hand-isolated:\(cut.lowerBound)")
                print("Online opposite hand · minimum clearance \(margin) px · isolated \(isolated)")
                if isolated,margin<23.8 { throw FilmRequestError.failed }
            }
            if checks>0 { print("Online housing · \(checks) samples · minimum border \(Int(edge)) px") }
            if lens.isFixture,let art=target.art,let path=paths.first {
                let x=Rect.bounding(points:LiveCloth.polygon(art.shapes[path])).center.x
                print("Online insert · pane centre x \(Int(x.rounded())) · camera x \(Int(start?.center.x ?? 0))")
            }
            // Judge a narrow seam by its length across the screen.
            // Its thickness comes from the material, not the framing.
            let span = lens == .hand || lens == .held || lens == .shoes || lens == .fixture ? max(width,height) : (lens == .eyes || lens.mark != nil ? width : height)
            guard span>=360 else { throw FilmRequestError.failed }
        }
    }

    /// Re-open the actual expanded drawing. Verify that its local
    /// detail paths survive storage and track the supporting shape
    /// before, during and after the close shot, even when off camera.
    static func inspectSurfaces(_ p:Project,set:DirectorScenery,place:String,
                                places:[String],cuts:[Range<Int>]) throws {
        guard set.pieces.contains(where:{ $0.surface != nil }) else { return }
        let data=try JSONEncoder().encode(set)
        let restored=try JSONDecoder().decode(DirectorScenery.self,from:data)
        let native=try restored.layers()
        for piece in set.pieces {
            guard let point=piece.surface else { continue }
            func layer(_ name:String) -> Layer? {
                p.layers.first { $0.tags.contains("film-set:"+place) && $0.name==place+" · "+name }
            }
            guard let skin=layer(point.source),let subject=layer(piece.name),
                  subject.order>skin.order,let stroke=subject.art,
                  let actual=native.first(where:{ $0.name==piece.name })?.art,
                  restored.pieces.first(where:{ $0.name==piece.name })?.surface==point,
                  actual.shapes.map(\.commands)==stroke.shapes.map(\.commands),
                  stroke.shapes.count==piece.paths.count,stroke.shapes.count>=4 else { throw FilmRequestError.failed }
            if point.kind == .crack {
                // Three continuous ribbons, one set of three contours
                // per fork, five chipped facets and eight grain marks.
                let extra=stroke.shapes.count-31
                guard (0...9).contains(extra),extra%3==0 else { throw FilmRequestError.failed }
                let contains=DirectorDrawing.Retouch.paintCoverage(.init(shapes:[stroke.shapes[0]]),tolerance:0.07)
                for i in stride(from:3,to:3+extra,by:3) {
                    guard case .move(let root)=stroke.shapes[i].commands.first,contains(root) else {
                        throw FilmRequestError.failed
                    }
                }
                print("Online stone · \(extra/3) branches registered")
            }
            var count=0
            for (i,cut) in cuts.enumerated() where places[i]==place {
                for f in [cut.lowerBound,(cut.lowerBound+cut.upperBound-1)/2,cut.upperBound-1] {
                    try Task.checkCancellation()
                    let pose=Pose(project:p,time:p.frameClock.seconds(f))
                    guard pose.isVisible(subject),pose.isVisible(skin),
                          let t=pose.layerTransform[subject.id],
                          let support=VectorPointPose(layer:skin,pose:pose)?.canvas,support.shapes.indices.contains(point.support),
                          let ink=VectorPointPose(layer:subject,pose:pose)?.canvas else { throw FilmRequestError.failed }
                    let centre=t.apply(point.origin)
                    for shape in [support.shapes[point.support],ink.shapes[0]] {
                        guard DirectorDrawing.Retouch.paintCoverage(.init(shapes:[shape]),tolerance:0)(centre) else {
                            throw FilmRequestError.failed
                        }
                    }
                    count+=1
                }
            }
            guard count>0 else { throw FilmRequestError.failed }
            print("Online surface · \(point.kind.rawValue) · x \(point.x) y \(point.y) · \(stroke.shapes.count) paths · \(count) contacts · reopened")
        }
    }

    /// Sample the actual teeth after all bone and point animation.
    /// Their spacing belongs to the tape, never to the moving slider.
    static func inspectTape(_ p:Project,coat:Layer,arm:Layer,band:Layer,frames:ClosedRange<Int>) throws {
        guard let id=coat.tags.first(where:{ $0.hasPrefix("director:teeth:") }) else { return }
        let pair=id.split(separator:":").compactMap { Int($0) }
        guard pair.count==2,pair[0]>=0,pair[0]<pair[1],let rest=coat.art,
              pair[1]+3<rest.shapes.count else { throw FilmRequestError.failed }
        func centres(_ art:VectorArt) throws -> [Vec2] {
            var out=[Vec2]()
            for i in pair[0]..<pair[1] {
                let path=art.shapes[i].commands
                guard path.count>=7,(path.count-3).isMultiple(of:4) else { throw FilmRequestError.failed }
                for j in stride(from:1,to:path.count-2,by:4) {
                    guard case .line(let a)=path[j],case .line(let b)=path[j+1],
                          case .line(let c)=path[j+2],case .line(let d)=path[j+3] else { throw FilmRequestError.failed }
                    out.append((a+b+c+d)*0.25)
                }
            }
            return out
        }
        let base=try centres(rest)
        var drift=0.0,start=0,last=0,best=0,least=Int.max,backward=0
        let anchor=rest.bounds.minY+0.32*rest.bounds.height
        var samples=0
        for f in frames {
            try Task.checkCancellation()
            let pose=Pose(project:p,time:p.frameClock.seconds(f))
            guard let m=pose.layerTransform[coat.id],
                  let ink=VectorPointPose.reference(coat,in:pose)?.canvas,
                  let fingers=VectorPointPose.reference(arm,in:pose)?.canvas,
                  let cuff=VectorPointPose.reference(band,in:pose)?.canvas else { throw FilmRequestError.failed }
            let current=try centres(ink)
            let cover=DirectorDrawing.Retouch.paintCoverage(.init(shapes:Array(ink.shapes[(pair[1]+3)...])),tolerance:0)
            let hand=DirectorDrawing.Retouch.paintCoverage(.init(shapes:fingers.shapes+cuff.shapes),tolerance:0)
            var fixed=0,clear=0
            for (q,s) in zip(current,base) {
                if s.y<anchor {
                    drift=max(drift,s.distance(to:m.inverted.apply(q)))
                    samples+=1
                }
                if !cover(q) {
                    fixed+=1
                    if !hand(q) { clear+=1 }
                }
            }
            if f==frames.lowerBound { start=fixed }
            backward=max(backward,last-fixed)
            last=fixed;best=max(best,clear);least=min(least,clear)
        }
        print("Online teeth · \(base.count) cast · uncovered \(start) to \(last) · hands clear \(least)...\(best) · back \(backward) · \(samples) anchors · \(drift) px")
        guard best>0,last>start,backward<=2,samples>0,drift<0.005 else { throw FilmRequestError.failed }
    }

    // Follow the staged near hand in jacket coordinates. Inspect the
    // exposed knuckles rather than the bone length, which is identical
    // in a fist and an open palm. Cut boundaries include the release.
    static func inspectHandAct(_ p:Project,board:DirectorBoard,cuts:[Range<Int>]) throws {
        let plan=DirectorFigure.HandAct.plan(board,cuts)
        let story=legacyRigCase(p) ?? ""
        let jacket=["fasten","platformnote","sailcloth","relaycoat","zipwait"].contains(story)
        if jacket,plan.values.filter({ $0.pullsSlider }).count != 1 {
            print("Online zip mismatch · novel's jacket action missing")
            throw FilmRequestError.failed
        }
        guard !plan.isEmpty else { return }
        guard let root=p.layers.first(where:{ $0.tags.contains(DirectorFigure.Wave.tag) && $0.kind == .group }) else {
            print("Online hand acting · custom figure")
            if jacket { throw FilmRequestError.failed }
            return
        }
        let parts=p.layers.filter { $0.parentID==root.id }
        guard let arm=parts.first(where:{ $0.tags.contains("director:body:近臂") }),
              let coat=parts.first(where:{ $0.tags.contains("director:body:躯干") }),
              let band=parts.first(where:{ $0.name.hasSuffix(" · 近袖口") }),
              let hand=p.bone(arm.boundBoneIDs.last),hand.tags.contains("director:hand"),
              let still=arm.art,still.shapes.count>=15,arm.order>coat.order,
              arm.pointAnimation != nil,arm.tags.contains(DirectorStage.fingerTag) else { throw FilmRequestError.failed }
        let shadow=p.layers.first { $0.parentID==arm.id && $0.tags.contains("director:arm-shadow") }
        var last:Vec2?,seam=0.0
        for (i,cut) in cuts.enumerated() {
            guard let act=plan[i] else { last=nil;continue }
            guard root.tags.contains("director:hand-act:\(i+1):"+act.end.rawValue) else {
                print("Online hand mismatch · shot \(i+1) missing pose")
                throw FilmRequestError.failed
            }
            let first=cut.lowerBound,end=cut.upperBound-1
            var origin:Vec2?,seat:Vec2?,travel=0.0,drift=0.0,reach=[Double](),locked=0,clipped=0
            var castGap=0.0,freeGap=0.0
            var lengths=[[Double]]()
            let fastening=act.pullsSlider
            let lettingGo=act.dropsSlider
            let retained=act.holdsSlider
            let far=parts.first { $0.tags.contains("director:body:远臂") }
            var held:Vec2?,slip=0.0,stretch=0.0
            var path=[(frame:Int,wrist:Vec2,elbow:Vec2)]()
            var sleeveCrossings=0
            let locator=coat.tags.first(where:{ $0.hasPrefix(DirectorFigure.Fastening.tag) })
            let slots=locator?.split(separator:":").compactMap { Int($0) } ?? []
            var slide=[(frame:Int,pos:Vec2)](),gap=0.0,width=Double.greatestFiniteMagnitude
            var readable=0,exposed=0,closest=Double.greatestFiniteMagnitude
            let samples=act.pace == nil && !fastening && !lettingGo && !retained ? Set((0...18).map { first+($0*(end-first)+9)/18 }).sorted() : Array(cut)
            for f in samples {
                try Task.checkCancellation()
                let t=p.frameClock.seconds(f),pose=Pose(project:p,time:t)
                guard let local=pose.layerTransform[arm.id],let jacket=pose.layerTransform[coat.id],
                      let sleeve=VectorPointPose(layer:band,pose:pose)?.canvas,
                      let ink=VectorPointPose(layer:arm,pose:pose)?.canvas,
                      let chest=VectorPointPose(layer:coat,pose:pose)?.canvas else { throw FilmRequestError.failed }
                let wrist=local.apply(pose.boneHead(hand)),palm=local.apply(pose.boneTail(hand))
                let point=jacket.inverted.apply(palm)
                if let origin { travel=max(travel,origin.distance(to:point)) } else { origin=point }
                if f==first,let last { seam=max(seam,last.distance(to:point)) }
                if f==end { last=point }
                guard DirectorDrawing.Retouch.paintCoverage(sleeve,tolerance:0.1)(wrist) else {
                    print("Online wrist detached · shot \(i+1) frame \(f)")
                    throw FilmRequestError.failed
                }
                let tips=ink.shapes.suffix(15).flatMap { LiveCloth.polygon($0) }
                let axis=(palm-wrist).normalized
                reach.append(tips.map { ($0-palm).dot(axis) }.max() ?? 0)
                if act.pace != nil,act.start == .fist || act.end == .fist {
                    guard ink.shapes.count>=15 else { throw FilmRequestError.failed }
                    let base=ink.shapes.count-15
                    lengths.append((1...4).map { digit in
                        let polygon=LiveCloth.polygon(ink.shapes[base+digit*3])
                        return polygon.map { ($0-palm).dot(axis) }.max() ?? 0
                    })
                }
                let pressure=act.sample(f).press
                if fastening || lettingGo {
                    guard let elbow=p.bone(hand.parentID),let far else { throw FilmRequestError.failed }
                    path.append((f,jacket.inverted.apply(wrist),jacket.inverted.apply(local.apply(pose.boneHead(elbow)))))
                    if act.sample(f).lead>0.08,let farInk=VectorPointPose.reference(far,in:pose)?.canvas {
                        let sleeve=DirectorDrawing.Retouch.paintCoverage(farInk,tolerance:0)
                        if tips.contains(where:sleeve) { sleeveCrossings+=1 }
                    }
                }
                if let shadow {
                    guard let plate=VectorPointPose(layer:shadow,pose:pose)?.canvas,
                          plate.shapes.count==7 else { throw FilmRequestError.failed }
                    // Compare all five posed outlines after both layer transforms.
                    let digits=ink.shapes.count-15
                    for j in 0..<5 {
                        let a=LiveCloth.polygon(ink.shapes[digits+3*j])
                        let b=LiveCloth.polygon(plate.shapes[2+j])
                        guard !a.isEmpty,a.count==b.count else { throw FilmRequestError.failed }
                        let offset=b[0]-a[0]
                        guard zip(a,b).allSatisfy({ ($1-$0).distance(to:offset)<0.001 }) else {
                            print("Online finger shadow mismatch · shot \(i+1) frame \(f)")
                            throw FilmRequestError.failed
                        }
                        if pressure>=0.999999 { castGap=max(castGap,offset.length) }
                        if pressure==0 { freeGap=max(freeGap,offset.length) }
                    }
                }
                if fastening || lettingGo || retained {
                    guard slots.count==3,chest.shapes.indices.contains(slots[0]),
                          ink.shapes.count>=15,let motion=coat.pointAnimation,!motion.keys.isEmpty else {
                        print("Online zip mismatch · missing tab or track")
                        throw FilmRequestError.failed
                    }
                    let inverse=jacket.inverted
                    let tab=LiveCloth.polygon(chest.shapes[slots[0]]).map { inverse.apply($0) }
                    let pin=Rect.bounding(points:tab)
                    guard !pin.isEmpty else { throw FilmRequestError.failed }
                    slide.append((f,pin.center))
                    if retained {
                        // The palm is rigid. Inverse mapping into a jacket
                        // that breathes will stretch it in the opposite
                        // direction. Compare its lever from the moving tab
                        // with the actual chest scale restored. The tab
                        // itself is checked in pattern space below.
                        let d=point-pin.center
                        let sx=coat.anim.scaleX.value(at:t),sy=coat.anim.scaleY.value(at:t)
                        let lever=Vec2(d.x*sx,d.y*sy)
                        guard lever.x.isFinite,lever.y.isFinite,sx>0,sy>0 else { throw FilmRequestError.failed }
                        if let held { slip=max(slip,held.distance(to:lever)) } else { held=lever }
                        stretch=max(stretch,abs(1-sx),abs(1-sy))
                    }
                    if pressure>=0.999999 {
                        let finger=ink.shapes.count-15
                        func centre(_ j:Int) -> Vec2 {
                            let shape=ink.shapes[finger+j*3+1]
                            return Rect.bounding(points:LiveCloth.polygon(shape).map { inverse.apply($0) }).center
                        }
                        let pinch:Vec2
                        if arm.tags.contains("director:pinching") {
                            guard let pads=DirectorFigure.Fastening.pads(ink) else { throw FilmRequestError.failed }
                            pinch=inverse.apply(pads.thumb.lerp(pads.index,0.5))
                            // Measure the opening after skinning. The cuff,
                            // sleeve and the other three fingers can cover
                            // the tab even if two mathematical points touch.
                            let metal=DirectorDrawing.Retouch.paintCoverage(.init(shapes:[chest.shapes[slots[0]]]),tolerance:0)
                            let blocked=DirectorDrawing.Retouch.paintCoverage(ink,tolerance:0)
                            let cover=DirectorDrawing.Retouch.paintCoverage(sleeve,tolerance:0)
                            var clear=0
                            for t in [0.30,0.50,0.70] {
                                let mark=pads.thumb.lerp(pads.index,t)
                                if metal(mark),!blocked(mark),!cover(mark) { clear+=1 }
                            }
                            let distance=pads.thumb.distance(to:pads.index)
                            closest=min(closest,distance*pose.camera.zoom)
                            if clear>=2 { readable+=1 }
                            exposed+=clear
                        } else { pinch=centre(0).lerp(centre(1),0.60) }
                        gap=max(gap,pinch.distance(to:pin.center))
                        width=min(width,pin.width)
                        locked+=1
                    }
                } else if pressure>=0.999999 {
                    guard DirectorDrawing.Retouch.paintCoverage(chest,tolerance:0)(palm) else {
                        print("Online palm missed jacket · shot \(i+1) frame \(f)")
                        throw FilmRequestError.failed
                    }
                    if let seat { drift=max(drift,seat.distance(to:point)) } else { seat=point }
                    locked+=1
                }
                if board.shots[i].lens=="推进",board.shots[i].cameraTiming==nil {
                    let box=Rect.bounding(points:tips+[wrist])
                    if !DirectorStage.ensembleFits(box,centre:pose.camera.center,zoom:pose.camera.zoom,
                        width:p.canvasWidth,height:p.canvasHeight,safeFraction:0.99) { clipped+=1 }
                }
            }
            if shadow != nil,locked>0 {
                print("Online hand shadow · shot \(i+1) · on cloth \(castGap) · free \(freeGap)")
                guard castGap>0,castGap<1.2,freeGap==0 || freeGap>3 else { throw FilmRequestError.failed }
            }
            // Measure each long finger in the rendered palm's local axis.
            // The thumb crosses that axis, so its apparent length isn't
            // monotonic. Compare finger order independently of arm motion.
            var detailFrames=[Int]()
            if retained {
                print("Online rigid hold · shot \(i+1) · chest stretch \(stretch) · inverse travel \(travel) · palm slip \(slip) · pinch gap \(gap) px")
                guard held != nil,let a=slide.first,plan[i-1]?.keepGrip==true,act.keepGrip,
                      slide.count==cut.count,locked==cut.count,readable==locked,slip<0.1,
                      closest>0.5,gap<0.1,slide.allSatisfy({ a.pos.distance(to:$0.pos)<0.1 }) else {
                    print("Online held slider mismatch · \(locked) held · \(travel) px · \(readable) clear")
                    throw FilmRequestError.failed
                }
                print("Online held slider · shot \(i+1) · \(locked) held · \(slip) px · seam \(seam)")
                detailFrames=[(first+end)/2]
            }
            if lettingGo {
                guard let a=slide.first,let b=slide.last,locked>0,locked<cut.count,
                      act.sample(first).press==1,act.sample(end).press==0,travel>20,
                      slide.allSatisfy({ a.pos.distance(to:$0.pos)<0.1 }),
                      plan[i-1]?.keepGrip==true,readable==locked,closest>0.5,gap<0.1 else {
                    print("Online release mismatch · \(locked) grip samples · \(readable) readable · \(gap) px")
                    throw FilmRequestError.failed
                }
                print("Online release · shot \(i+1) · seam \(seam) · \(locked) held · reach \(travel) · tab \(a.pos.distance(to:b.pos))")
                detailFrames=[first,first+locked,min(end,first+locked+2)]+(act.releaseFrames ?? [])
            }
            if fastening {
                guard let drop=slide.first,let collar=slide.last,slots.count==3,
                      let rest=coat.art,rest.shapes.indices.contains(slots[0]),
                      let track=coat.pointAnimation else { throw FilmRequestError.failed }
                let target=Rect.bounding(points:LiveCloth.polygon(rest.shapes[slots[0]])).center
                let dy=drop.pos.y-collar.pos.y
                var moved=0,backtrack=0.0,loose=0
                for (a,b) in zip(slide,slide.dropFirst()) {
                    let rise=a.pos.y-b.pos.y
                    backtrack=max(backtrack,-rise)
                    if rise>0.01 {
                        moved+=1
                        if act.sample(a.frame).press<0.98 || act.sample(b.frame).press<0.98 { loose+=1 }
                    }
                }
                // Read the saved keys outside the gesture as well. A
                // delayed wind or a walk must not reopen the jacket.
                for t in [0,p.frameClock.seconds((cuts.last?.upperBound ?? cut.upperBound)-1)] {
                    guard let points=track.positions(at:t),let posed=rest.replacingPositions(points) else {
                        throw FilmRequestError.failed
                    }
                    let at=Rect.bounding(points:LiveCloth.polygon(posed.shapes[slots[0]])).center
                    drift=max(drift,at.distance(to:t==0 ? drop.pos : collar.pos))
                }
                print("Online zip · shot \(i+1) · frames \(slots[1])…\(slots[2]) · travel \(dy) · moving \(moved) · locked \(locked) · missed \(loose) · pinch gap \(gap) / width \(width) · backtrack \(backtrack) · drift \(drift) · stop \(target.distance(to:collar.pos))")
                if arm.tags.contains("director:pinching") {
                    print("Online pinch · visible \(readable)/\(locked) · metal \(exposed)/\(3*locked) · gap \(closest) px")
                    guard readable==locked,closest>0.5,gap<0.1 else { throw FilmRequestError.failed }
                }
                guard dy>16,backtrack<0.01,loose==0,moved>=6,locked>=moved,
                      gap<width*0.5,drift<0.1,target.distance(to:collar.pos)<0.1 else { throw FilmRequestError.failed }
                detailFrames=[slots[1],(slots[1]+slots[2])/2,slots[2],min(end,slots[2]+5)]
                try inspectTape(p,coat:coat,arm:arm,band:band,frames:slots[1]...slots[2])
            }
            if let start=path.first,let finish=path.last {
                var step=0.0,bend=0.0,maxFrame=start.frame
                for (a,b) in zip(path,path.dropFirst()) {
                    let dx=a.wrist.distance(to:b.wrist)
                    if dx>step { step=dx;maxFrame=b.frame }
                    bend=max(bend,a.elbow.distance(to:b.elbow))
                }
                let coords=path.map { $0.wrist.x }
                let sweep=(coords.max() ?? 0)-(coords.min() ?? 0)
                print("Online wrist arc · shot \(i+1) · x \(sweep) · peak step \(step) F\(maxFrame) · elbow \(bend) · at far sleeve \(sleeveCrossings)")
                guard step.isFinite,bend.isFinite,start.frame==first,finish.frame==end else { throw FilmRequestError.failed }
                for j in (max(first,maxFrame-2))...min(end,maxFrame+2) { detailFrames.append(j) }
            }
            if let pace=act.pace,let a=lengths.first,let b=lengths.last {
                var crossings=[Int]()
                var progress=Array(repeating:0.0,count:lengths.count)
                for digit in 0..<4 {
                    let change=b[digit]-a[digit]
                    guard abs(change)>1 else { throw FilmRequestError.failed }
                    let fraction=lengths.map { ($0[digit]-a[digit])/change }
                    guard let half=fraction.firstIndex(where:{ $0>=0.5 }) else { throw FilmRequestError.failed }
                    crossings.append(half)
                    for j in progress.indices { progress[j]+=fraction[j]/4 }
                }
                var peak=0.0,reversal=0.0
                for value in progress {
                    peak=max(peak,value)
                    reversal=max(reversal,peak-value)
                }
                let finish=progress.firstIndex(where:{ $0>=0.9 }) ?? progress.count-1
                print("Online hand rhythm · shot \(i+1) · \(pace.rawValue) · half \(crossings) · 90% \(finish) · recoil \(reversal)")
                if pace == .sequential {
                    let order=act.end == .fist ? crossings.sorted(by:>) : crossings.sorted()
                    guard crossings==order,cut.count<12 || Set(crossings).count>=3 else { throw FilmRequestError.failed }
                    detailFrames=crossings.map { first+$0 }
                } else if pace == .hesitant {
                    detailFrames=[first+finish/3,first+finish/2,first+finish]
                }
            }
            let entry=reach.first ?? 0,exit=reach.last ?? 0
            print("Online hand acting · shot \(i+1) · \(act.start.rawValue)→\(act.end.rawValue) · \(cut) · travel \(travel) · pad \(entry)/\(exit) · jacket \(locked) · drift \(drift) · seam \(seam) · clipped \(clipped)")
            if let path=ProcessInfo.processInfo.environment["ANIMUSE_GLM54_PREVIEWS"],!path.isEmpty {
                let folder=URL(fileURLWithPath:path,isDirectory:true).appendingPathComponent("hand")
                try FileManager.default.createDirectory(at:folder,withIntermediateDirectories:true)
                let middle=first+min(10,(end-first)/3)
                let frames=act.start==act.end ? [first,end] : [first,(first+middle)/2,middle,(first+end)/2,end]
                for f in Set(frames+detailFrames).sorted() {
                    let data=try StandaloneSVG.encode(p,time:p.frameClock.seconds(f))
                    try data.write(to:folder.appendingPathComponent("frame-\(f)-\(UUID().uuidString).svg"),options:.withoutOverwriting)
                }
            }
            guard drift<0.2,seam<0.3,clipped==0,act.end != .chest || locked>0,
                  act.start != .release || act.end != .fist || exit<entry*0.7 else { throw FilmRequestError.failed }
        }
    }

    /// Read back the feet, shoulder rotations and lowest shoe pixels
    /// independently. A visible walk has both a planted and a free foot.
    static func inspectFreeWalk(_ p:Project,cuts:[Range<Int>]) throws {
        let clock=p.frameClock
        var sampled=Set<Int>()
        for root in p.layers where root.tags.contains(DirectorFigure.Wave.tag) && root.parentID==nil {
            for cut in cuts where root.tags.contains("director:free-walk:\(cut.lowerBound):\(cut.upperBound-1)") {
                let legs=["近腿","远腿"].compactMap { name in p.layers.first { $0.parentID==root.id &&
                    $0.tags.contains("director:body:"+name) } }
                let feet=legs.compactMap { p.bone($0.boundBoneIDs.last) }
                let shoulders=["近臂","远臂"].compactMap { name -> Bone? in
                    let arm=p.layers.first { $0.parentID==root.id && $0.tags.contains("director:body:"+name) }
                    return p.bone(arm?.boundBoneIDs.first)
                }
                guard legs.count==2,feet.count==2,shoulders.count==2 else { throw FilmRequestError.failed }
                let first=clock.seconds(cut.lowerBound),end=clock.seconds(cut.upperBound-1)
                let origin=Pose(project:p,time:first)
                var sole=[Vec2](),heading=[Double]()
                for j in 0..<2 {
                    guard let m=origin.layerTransform[legs[j].id],let bone=origin.boneWorld[feet[j].id] else {
                        throw FilmRequestError.failed
                    }
                    sole.append(m.apply(origin.boneTail(feet[j])))
                    heading.append(bone.rotation)
                }
                var hold=[Vec2?](repeating:nil,count:2),pitches=[0.0,0.0]
                var contacts=0,flight=0,paired=0,opposed=0,samples=0
                var drift=0.0,below=0.0,rise=0.0,peak=0.0
                var apex=cut.lowerBound
                let facing=root.anim.scaleX.value(at:first)<0 ? -1.0 : 1.0
                for t in try DirectorStage.drawnWalkSampleTimes(cut,in:p,shutter:true) {
                    try Task.checkCancellation()
                    let pose=Pose(project:p,time:t)
                    var planted=0,gap=0.0
                    let f=t*clock.rate
                    for j in 0..<2 {
                        guard let m=pose.layerTransform[legs[j].id],let bone=pose.boneWorld[feet[j].id] else {
                            throw FilmRequestError.failed
                        }
                        let tip=m.apply(pose.boneTail(feet[j]))
                        let lift=sole[j].y-tip.y
                        let pitch=Angle.difference(bone.rotation,heading[j])*Angle.rad2deg
                        gap+=(j==0 ? 1 : -1)*(tip.x-sole[j].x)
                        guard lift>=(-0.02) else { throw FilmRequestError.failed }
                        if lift<1e-5 {
                            guard abs(pitch)<0.001 else { throw FilmRequestError.failed }
                            if let mark=hold[j] { drift=max(drift,mark.distance(to:tip)) }
                            else { contacts+=1;hold[j]=tip }
                            planted+=1
                        } else {
                            if lift>rise { rise=lift;apex=Int(f.rounded()) }
                            hold[j]=nil;flight+=1
                            pitches[0]=min(pitches[0],pitch)
                            pitches[1]=max(pitches[1],pitch)
                        }
                        if abs(2*f-(2*f).rounded())<1e-5 {
                            guard let paint=VectorPointPose.reference(legs[j],in:pose)?.canvas else {
                                throw FilmRequestError.failed
                            }
                            let low=paint.shapes.flatMap { LiveCloth.polygon($0) }.map(\.y).max() ?? .infinity
                            below=max(below,low-sole[j].y)
                            samples+=1
                        }
                    }
                    guard planted>0 else { throw FilmRequestError.failed }
                    let near=shoulders[0].anim.rotation.value(at:t)*facing
                    let far=shoulders[1].anim.rotation.value(at:t)*facing
                    peak=max(peak,abs(near),abs(far))
                    if abs(gap)>15,abs(near)>1.5 {
                        paired+=1
                        if near*gap>0,far*gap<0 { opposed+=1 }
                    }
                }
                print("Online roll · \(cut) · \(contacts) plants · \(flight) free · pitch \(pitches) · \(rise) px · \(drift) drift · \(below) below")
                print("Online counter · \(opposed)/\(paired) opposite · \(peak) degrees · \(samples) soles")
                guard contacts>=2,drift<0.05,below<2.1,paired==0 || opposed*10>=paired*9,
                      shoulders.allSatisfy({ abs($0.anim.rotation.value(at:first))<0.01 &&
                          abs($0.anim.rotation.value(at:end))<0.01 }) else { throw FilmRequestError.failed }
                if let path=ProcessInfo.processInfo.environment["ANIMUSE_GLM54_PREVIEWS"],!path.isEmpty,sampled.count<15 {
                    let folder=URL(fileURLWithPath:path,isDirectory:true).appendingPathComponent("feet")
                    try FileManager.default.createDirectory(at:folder,withIntermediateDirectories:true)
                    for f in (apex-4)...(apex+4) where cut.contains(f) && sampled.insert(f).inserted {
                        let data=try StandaloneSVG.encode(p,time:clock.seconds(f))
                        try data.write(to:folder.appendingPathComponent("frame-\(f)-\(UUID().uuidString).svg"),options:.withoutOverwriting)
                    }
                }
            }
        }
    }

    /// Compare a real ball-of-foot anchor with the skin on the
    /// finished shoe. A correct bone tail can still have a detached sole.
    static func inspectShoes(_ p:Project,cuts:[Range<Int>]) throws {
        for root in p.layers where root.tags.contains(where:{ $0.hasPrefix("director:footwear:") }) {
            let legs=p.layers.filter { $0.parentID==root.id &&
                ($0.tags.contains("director:body:近腿") || $0.tags.contains("director:body:远腿")) }
            guard legs.count==2 else { throw FilmRequestError.failed }
            let boots=root.tags.contains("director:footwear:boot") || root.tags.contains("director:footwear:workboot")
            var peak=0.0,samples=0,frames=Set<Int>()
            for leg in legs {
                guard let foot=p.bone(leg.boundBoneIDs.last),let rest=leg.art,
                      foot.tags.contains("director:foot") else { throw FilmRequestError.failed }
                let original=PointEditing.points(in:rest)
                guard let bottom=original.map(\.position.y).max() else { throw FilmRequestError.failed }
                let toe=original.filter { abs($0.position.y-bottom)<1e-6 }
                guard !toe.isEmpty else { throw FilmRequestError.failed }
                if boots {
                    guard let tag=leg.tags.first(where:{ $0.hasPrefix("director:shoe-start:") }),
                          let first=Int(tag.dropFirst("director:shoe-start:".count)),first>0,rest.shapes.count>=first+10 else {
                        print("Online boot · no registered ankle detail")
                        throw FilmRequestError.failed
                    }
                    let shoe=rest.shapes.dropFirst(first)
                    let area=Rect.bounding(points:shoe.flatMap { LiveCloth.polygon($0) })
                    let floor=shoe.flatMap { LiveCloth.polygon($0) }.filter { abs($0.y-bottom)<0.01 }.map(\.x)
                    let span=(floor.max() ?? 0)-(floor.min() ?? 0)
                    guard area.height>15,span>0.24*area.width else {
                        print("Online boot · incomplete contact \(span) / \(area.width)")
                        throw FilmRequestError.failed
                    }
                    print("Online boot welt · \(shoe.count) contours · contact span \(span) of \(area.width)")
                }
                for cut in cuts where !cut.isEmpty {
                    let last=cut.upperBound-1
                    for i in Set([cut.lowerBound,(cut.lowerBound+last)/2,last]) {
                        try Task.checkCancellation()
                        let t=p.frameClock.seconds(i)
                        let pose=Pose(project:p,time:t)
                        guard pose.isVisible(leg) else { continue }
                        guard let m=pose.layerTransform[leg.id],let ink=VectorPointPose(layer:leg,pose:pose) else {
                            throw FilmRequestError.failed
                        }
                        let tip=m.apply(pose.boneTail(foot))
                        let points=PointEditing.points(in:ink.canvas)
                        let anchors=points.filter { pt in toe.contains { $0.ref==pt.ref } }
                        guard let gap=anchors.map({ $0.position.distance(to:tip) }).min(),
                              gap.isFinite,gap<0.75 else { throw FilmRequestError.failed }
                        peak=max(peak,gap);samples+=1;frames.insert(i)
                    }
                }
            }
            if samples>0 {
                print("Online shoes · \(legs.count) soles · \(samples) contacts · \(frames.count) frames · max registration gap \(peak) px")
            }
        }
    }

    /// Work from the *installed* legs. A successful commission-time
    /// reach trial alone does not demonstrate that the keys survived
    /// binding, shot changes or face animation. Measure the painted
    /// soles separately from the bone endpoints, in world coordinates.
    static func inspectStanding(_ p:Project,board:DirectorBoard,cuts:[Range<Int>],primary:DirectorPortrait?) throws {
        guard let root=p.layers.first(where:{ $0.parentID==nil && $0.order==30 &&
            $0.tags.contains("director:drawn-rig") }) else { return }
        let legs=["近腿","远腿"].compactMap { name in p.layers.first { $0.parentID==root.id &&
            $0.tags.contains("director:body:"+name) } }
        let feet=legs.compactMap { p.bone($0.boundBoneIDs.last) }
        let retained=board.shots.indices.filter { n in
            board.shots[n].originalPerformance?.contains(where:{ $0.actor==0 && $0.body != nil })==true
        }
        let installed=retained.filter { i in
            root.tags.contains(where:{ $0.hasPrefix("director:original-body-support:\(i+1):") })
        }
        print("Online body support · retained \(retained.map { $0+1 }) · installed \(installed.map { $0+1 })")
        guard retained==installed else { throw FilmRequestError.failed }
        let flex=primary?.figure?.kneeReserve ?? 0
        let rear=primary?.figure?.farKneeReserve ?? flex
        var shots=0
        for (i,cut) in cuts.enumerated() where board.shots.indices.contains(i) {
            guard let motion=board.shots[i].originalPerformance?.first(where:{ $0.actor==0 }),
                  motion.body != nil,!motion.automaticWalk,(motion.travel ?? 0)==0,
                  motion.steps?.isEmpty != false,motion.requiresLegs,
                  root.tags.contains(where:{ $0.hasPrefix("director:original-body-support:\(i+1):") }) else { continue }
            guard legs.count==2,feet.count==2 else { throw FilmRequestError.failed }
            let samples=try DirectorStage.drawnWalkSampleTimes(cut,in:p,shutter:true)
            var toes=[Vec2](),ankles=[Vec2](),soles=[Double](),drift=0.0,contact=0.0,rise=0.0
            var pelvis:Vec2?,peak=cut.lowerBound,count=0
            for (index,t) in samples.enumerated() {
                try Task.checkCancellation()
                let pose=Pose(project:p,time:t)
                guard let base=pose.layerTransform[root.id]?.apply(.zero) else { throw FilmRequestError.failed }
                let start=pelvis ?? base
                pelvis=start
                if start.distance(to:base)>rise { rise=start.distance(to:base);peak=Int((t*p.frameClock.rate).rounded()) }
                for j in 0..<2 {
                    let l=legs[j],shoe=feet[j]
                    guard let m=pose.layerTransform[l.id],pose.boneWorld[shoe.id] != nil,
                          !pose.inactiveBoneIDs.contains(shoe.id),
                          let ink=VectorPointPose.reference(l,in:pose)?.canvas,
                          let floor=ink.shapes.flatMap({ LiveCloth.polygon($0) }).map(\.y).max(),floor.isFinite else {
                        throw FilmRequestError.failed
                    }
                    let toe=m.apply(pose.boneTail(shoe)),ankle=m.apply(pose.boneHead(shoe))
                    if index==0 { toes.append(toe);ankles.append(ankle);soles.append(floor) }
                    drift=max(drift,toe.distance(to:toes[j]),ankle.distance(to:ankles[j]))
                    contact=max(contact,abs(floor-soles[j]))
                    count+=1
                }
            }
            shots+=1
            print("Online planted · shot \(i+1) · reserve \(flex)/\(rear) · \(count) soles · peak F\(peak) · pelvis \(rise) px · locks \(drift) px · ink \(contact) px")
            guard count>0,drift<0.0002,contact<0.75 else { throw FilmRequestError.failed }
            if let path=ProcessInfo.processInfo.environment["ANIMUSE_GLM54_PREVIEWS"],!path.isEmpty {
                let folder=URL(fileURLWithPath:path,isDirectory:true).appendingPathComponent("stance")
                try FileManager.default.createDirectory(at:folder,withIntermediateDirectories:true)
                for f in Set([cut.lowerBound,peak,cut.upperBound-1]).sorted() where cut.contains(f) {
                    let data=try StandaloneSVG.encode(p,time:p.frameClock.seconds(f))
                    try data.write(to:folder.appendingPathComponent("frame-\(f)-\(UUID().uuidString).svg"),options:.withoutOverwriting)
                }
            }
        }
        if max(flex,rear)>0,shots==0 { print("Online planted · reserve \(flex)/\(rear) · no stationary body keys retained") }
    }

    static func inspectBows(_ p:Project,board:DirectorBoard,cuts:[Range<Int>]) throws {
        for actor in board.cast.indices {
            guard let root=p.layers.first(where:{ $0.parentID==nil && $0.order==30+actor*50 &&
                      $0.tags.contains(DirectorFigure.Wave.tag) }),
                  let axis=DirectorFigure.Bow.Projection.axis(root) else { continue }
            let family=Set(p.descendants(ofLayer:root.id))
            func member(_ label:String) -> Layer? {
                p.layers.first { family.contains($0.id) && $0.tags.contains("director:body:"+label) }
            }
            guard let front=member("近臂"),let rear=member("远臂"),let leg=member("近腿"),
                  let other=member("远腿"),let torso=member("躯干"),let head=member("头") else { continue }
            let bank=p.layers.first { $0.parentID==head.parentID && $0.tags.contains("mouth") && $0.kind == .switchLayer }
            for (i,cut) in cuts.enumerated() where cut.count>=7 && board.shots.indices.contains(i) {
                let shot=board.shots[i]
                guard shot.moves.indices.contains(actor),shot.moves[actor]=="鞠躬",shot.actorView==nil,
                      shot.originalPerformance?.contains(where:{ $0.actor==actor }) != true else { continue }
                let registered=head.tags.contains("director:bow-cel:\(i)")
                var planted=[UUID:Vec2](),feet=0.0,sleeve=0.0,collar=0.0,drift=0.0
                var seen=0,depth=0.0,turn=0.0,normal=0.0,shift=0.0,held=0
                var neck=1.0,projectionError=0.0,eyeDrop=0.0,measuredSockets=0
                let timed=shot.gestureTiming?.first { $0.actor==actor }
                let window=timed?.window(cut) ?? cut.lowerBound...(cut.upperBound-1)
                let mid=(window.upperBound+window.lowerBound)/2
                let stances=Set([cut.lowerBound,window.lowerBound+window.count/4,mid,
                                 window.lowerBound+window.count*3/4,cut.upperBound-1])
                for f in cut {
                    try Task.checkCancellation()
                    let t=p.frameClock.seconds(f),pose=Pose(project:p,time:t)
                    guard pose.isVisible(torso),let body=pose.layerTransform[torso.id],
                          let face=pose.layerTransform[head.id] else { continue }
                    seen+=1
                    let a=abs(root.anim.rotation.value(at:t))*Angle.deg2rad
                    let h=torso.anim.scaleY.value(at:t)
                    // Reconstruct the unprojected spine from both channels.
                    normal=max(normal,abs(h*hypot(sin(a)/axis,cos(a))-1))
                    depth=max(depth,1-h)
                    turn=max(turn,a*Angle.rad2deg)
                    if a>1e-4,abs(a-abs(root.anim.rotation.value(at:p.frameClock.seconds(mid)))*Angle.deg2rad)<1e-6 { held+=1 }
                    collar=max(collar,face.apply(head.pivot).distance(to:body.apply(head.pivot)))
                    let zero=face.apply(.zero)
                    let localY=face.apply(.unitY).distance(to:zero)
                    let localX=face.apply(.unitX).distance(to:zero)
                    guard localX>1e-6 else { throw FilmRequestError.failed }
                    // Observe the composed transform of the head (and
                    // any parent mouth switch), not just its own track.
                    let ratio=localY/localX
                    neck=min(neck,ratio)
                    projectionError=max(projectionError,abs(ratio-(1-0.43*min(0.30,1-h))))
                    if f==mid,let base=head.art,let ink=head.vectorArt(at:t,samplingPaint:false) {
                        for j in base.shapes.indices where base.shapes[j].gradient?.stops?.map(\.offset)==DirectorPortrait.archedLid {
                            let initial=Rect.bounding(points:LiveCloth.polygon(base.shapes[j]))
                            let lowered=Rect.bounding(points:LiveCloth.polygon(ink.shapes[j]))
                            guard !initial.isEmpty else { continue }
                            measuredSockets+=1
                            eyeDrop=max(eyeDrop,(lowered.center.y-initial.center.y)/initial.width)
                        }
                    }
                    for leg in [leg,other] {
                        guard let foot=p.bone(leg.boundBoneIDs.last),
                              let m=pose.layerTransform[leg.id] else { throw FilmRequestError.failed }
                        let pos=m.apply(pose.boneTail(foot))
                        if let rest=planted[leg.id] { feet=max(feet,pos.distance(to:rest)) }
                        else { planted[leg.id]=pos }
                    }
                    for arm in [front,rear] {
                        guard let first=p.bone(arm.boundBoneIDs.first),
                              let m=pose.layerTransform[arm.id] else { throw FilmRequestError.failed }
                        let pos=m.apply(pose.boneHead(first))
                        sleeve=max(sleeve,pos.distance(to:body.apply(arm.pivot)))
                    }
                    if registered,let bank,bank.childIDs.count==4 {
                        var delta:Vec2?
                        for id in bank.childIDs {
                            guard let cel=p.layer(id),let art=cel.art,
                                  let positions=cel.pointAnimation?.positions(at:t) else { throw FilmRequestError.failed }
                            let base=PointEditing.points(in:art)
                            guard positions.count==base.count else { throw FilmRequestError.failed }
                            for j in positions.indices {
                                let d=positions[j]-base[j].position
                                if let delta { drift=max(drift,d.distance(to:delta)) } else { delta=d }
                                shift=max(shift,d.length)
                            }
                        }
                    }
                    if stances.contains(f),let path=ProcessInfo.processInfo.environment["ANIMUSE_GLM54_PREVIEWS"],!path.isEmpty {
                        let folder=URL(fileURLWithPath:path,isDirectory:true).appendingPathComponent("bows")
                        try FileManager.default.createDirectory(at:folder,withIntermediateDirectories:true)
                        let data=try StandaloneSVG.encode(p,time:t)
                        try data.write(to:folder.appendingPathComponent("frame-\(f)-\(UUID().uuidString).svg"),options:.withoutOverwriting)
                    }
                }
                guard seen>0 else { continue }
                print("Online bow · shot \(i+1) · \(seen) frames · hold \(held) · peak F\(mid) · angle \(turn) · shortening \(depth) · length error \(normal)")
                print("Online bow seams · feet \(feet) · shoulders \(sleeve) · collar \(collar) · linked \(registered) · lip shift \(shift) · layer drift \(drift)")
                print("Online neck projection · height \(neck) · error \(projectionError) · \(measuredSockets) eyes · travel \(eyeDrop) eye widths")
                guard neck<1,projectionError<0.002,
                      !registered || measuredSockets==0 || eyeDrop>0.055,
                      depth>0,turn>0,normal<0.012,feet<0.75,collar<0.3,sleeve<0.3,
                      !registered || (shift>0.05 && drift<1e-5) else { throw FilmRequestError.failed }
            }
        }
    }

    // A valid chain alone does not show whether the wrist is readable.
    // Sample the actual posed sleeve against the jacket, including the
    // middle of the gesture where a resting hand used to vanish.
    static func inspectRestArms(_ p:Project,cuts:[Range<Int>]) throws {
        let roots=p.layers.filter { $0.tags.contains(where:{ $0.hasPrefix("director:rest-arms:") }) }
        for (actor,root) in roots.enumerated() {
            try inspectCuffs(p,root:root,actor:actor,cuts:cuts)
        }
    }

    private static func inspectCuffs(_ p:Project,root:Layer,actor:Int,cuts:[Range<Int>]) throws {
        let children=p.layers.filter { $0.parentID==root.id }
        guard let far=children.first(where:{ $0.tags.contains("director:body:远臂") }),
              let hand=p.bone(far.boundBoneIDs.last),hand.tags.contains("director:hand"),
              let coat=children.first(where:{ $0.tags.contains("director:body:躯干") }),
              let cuff=children.first(where:{ $0.name.hasSuffix(" · 远袖口") }),
              cuff.boundBoneIDs==far.boundBoneIDs,
              let near=children.first(where:{ $0.tags.contains("director:body:近臂") }),
              let hem=children.first(where:{ $0.name.hasSuffix(" · 近袖口") }),
              let palm=p.bone(near.boundBoneIDs.last),palm.tags.contains("director:hand"),
              let lower=p.bone(palm.parentID),let upper=p.bone(lower.parentID),
              near.order>coat.order,hem.boundBoneIDs==near.boundBoneIDs else { throw FilmRequestError.failed }
        var count=0,hidden=0,detached=0,holds=0,performed=0
        var gap=0.0,quiet=[Double](),nearLoose=0
        var shift=0.0
        for (i,cut) in cuts.enumerated() where root.tags.contains("director:rest-arms:\(i+1)") {
            holds+=1
            if root.tags.contains(where:{ $0.hasPrefix("director:original-performance:\(i+1):") }) { performed+=1 }
            var first:Vec2?
            for frame in Set((0...12).map { cut.lowerBound+($0*(cut.count-1)+6)/12 }).sorted() {
                try Task.checkCancellation()
                let pose=Pose(project:p,time:p.frameClock.seconds(frame))
                guard pose.isVisible(far),pose.isVisible(coat),pose.isVisible(cuff),
                      let place=pose.layerTransform[far.id],
                      let jacket=VectorPointPose(layer:coat,pose:pose)?.canvas,
                      let band=VectorPointPose(layer:cuff,pose:pose)?.canvas else { throw FilmRequestError.failed }
                let wrist=place.apply(pose.boneHead(hand))
                if let first { shift=max(shift,first.distance(to:wrist)) } else { first=wrist }
                if DirectorDrawing.Retouch.paintCoverage(jacket,tolerance:0)(wrist) { hidden+=1 }
                if !DirectorDrawing.Retouch.paintCoverage(band,tolerance:0)(wrist) { detached+=1 }
                guard pose.isVisible(near),pose.isVisible(hem),let world=pose.layerTransform[near.id],
                      let paint=VectorPointPose(layer:hem,pose:pose)?.canvas else { throw FilmRequestError.failed }
                let s=world.apply(pose.boneHead(upper)),e=world.apply(pose.boneHead(lower)),w=world.apply(pose.boneHead(palm))
                if !DirectorDrawing.Retouch.paintCoverage(paint,tolerance:0)(w) { nearLoose+=1 }
                gap=max(gap,w.distance(to:world.apply(pose.boneTail(lower))),e.distance(to:world.apply(pose.boneTail(upper))))
                if !root.tags.contains(where:{ $0.hasPrefix("director:hand-act:\(i+1):") || $0=="director:cradle:\(i+1)" }) {
                    quiet.append(acos(min(1,max(-1,(e-s).normalized.dot((w-e).normalized))))*Angle.rad2deg)
                }
                count+=1
            }
        }
        print("Online cuffs · \(holds) holds · \(performed) authored · \(count) wrist samples · \(hidden) covered · \(detached) outside cuff · \(shift) px travel")
        let flex=quiet.isEmpty ? 0 : quiet.sorted()[quiet.count/2]
        print("Online leading wrist · actor \(actor) · \(nearLoose) loose · gap \(gap) · median bend \(flex) degrees · \(quiet.count) at rest")
        guard count>0,hidden==0,detached==0,nearLoose==0,gap<0.3 else { throw FilmRequestError.failed }
    }

    /// Read assembled tracks, including the optional speaker group.
    /// Compare to the registered coat in posed coordinates, not to the
    /// motion sampler. Check the joints halfway between keys as well.
    static func inspectReactions(_ p:Project,cuts:[Range<Int>],board:DirectorBoard) throws {
        for root in p.layers where root.tags.contains(where:{ $0.hasPrefix("director:reaction:") }) {
            guard let actor=board.cast.firstIndex(where:{ $0.name==root.name }) else { throw FilmRequestError.failed }
            try inspectReaction(p,cuts:cuts,board:board,root:root,actor:actor)
        }
    }

    private static func inspectReaction(_ p:Project,cuts:[Range<Int>],board:DirectorBoard,root:Layer,actor:Int) throws {
        let parts=p.layers.filter { $0.parentID==root.id }
        let arms=parts.filter { $0.tags.contains("director:body:近臂") || $0.tags.contains("director:body:远臂") }
        guard arms.count==2,
              let coat=parts.first(where:{ $0.tags.contains("director:body:躯干") }),
              let collar=parts.first(where:{ $0.name.hasSuffix(" · 衣领") }),
              let skull=p.layers.first(where:{ $0.tags.contains("director:body:头") &&
                  $0.name==board.cast[actor].name+" · 头" }),
              let parent=p.layer(skull.parentID) else { throw FilmRequestError.failed }
        let head=parent.id==root.id ? skull : parent
        let clock=p.frameClock
        for (i,cut) in cuts.enumerated() where root.tags.contains("director:reaction:\(i+1)") {
            let held=root.tags.contains("director:reaction-hold:\(i+1)")
            let joined=root.tags.contains("director:smile-link:\(i+1)")
            let start=cut.lowerBound,end=cut.upperBound-1
            let a=clock.seconds(start),b=clock.seconds(end)
            if held || joined {
                guard i>0,let previous=cuts[i-1].last else { throw FilmRequestError.failed }
                for layer in [head,coat] {
                    for track in [layer.anim.x,layer.anim.y,layer.anim.rotation,layer.anim.scaleY] {
                        let last=track.value(at:clock.seconds(previous))
                        guard abs(last-track.value(at:a))<0.001,joined || abs(last-track.value(at:b))<0.001 else {
                            throw FilmRequestError.failed
                        }
                    }
                }
            } else {
                guard let beat=board.shots[i].faceBeat,!beat.lowersGaze,beat.actor==actor,
                      abs(head.anim.rotation.value(at:a))<0.001,
                      abs(coat.anim.scaleY.value(at:a)-1)<0.0001 else { throw FilmRequestError.failed }
                if i+1<cuts.count,!root.tags.contains("director:reaction-hold:\(i+2)"),
                   !root.tags.contains("director:smile-link:\(i+2)") {
                    guard abs(head.anim.rotation.value(at:b))<0.001,
                          abs(coat.anim.scaleY.value(at:b)-1)<0.0001 else { throw FilmRequestError.failed }
                }
            }
            var gap=0.0,bend=0.0,breath=0.0,lean=0.0,neckTime:Int?,bodyTime:Int?
            let ticks=2*start...2*end
            for tick in ticks {
                try Task.checkCancellation()
                let t=Double(tick)/(clock.rate*2)
                let pose=Pose(project:p,time:t)
                guard let torso=pose.layerTransform[coat.id],let face=pose.layerTransform[skull.id],
                      let band=pose.layerTransform[collar.id] else { throw FilmRequestError.failed }
                let seat=torso.apply(skull.pivot)
                gap=max(gap,face.apply(skull.pivot).distance(to:seat),band.apply(skull.pivot).distance(to:seat))
                for arm in arms {
                    guard let joint=p.bone(arm.boundBoneIDs.first),let m=pose.layerTransform[arm.id] else {
                        throw FilmRequestError.failed
                    }
                    gap=max(gap,m.apply(pose.boneHead(joint)).distance(to:torso.apply(arm.pivot)))
                }
                let angle=coat.anim.rotation.value(at:t)
                let nod=abs(head.anim.rotation.value(at:t)-angle)
                let rise=abs(coat.anim.scaleY.value(at:t)-1)
                if neckTime==nil,nod>0.00001 { neckTime=tick }
                if bodyTime==nil,rise>0.0000001 { bodyTime=tick }
                bend=max(bend,nod)
                breath=max(breath,rise)
                lean=max(lean,abs(angle))
            }
            guard let neckTime,let bodyTime else { throw FilmRequestError.failed }
            let lag=Double(bodyTime-neckTime)/2
            print("Online reaction · shot \(i+1) · \(board.shots[i].faceBeat?.mood ?? "held") · \(ticks.count) samples · nod \(bend) · lean \(lean) · breath \(breath) · lag \(lag) · gap \(gap) · actor \(actor)")
            guard gap<0.10,bend>0.05,lean>0.02,breath>0.001,
                  held || joined || (lag>0 && lag<=5) else { throw FilmRequestError.failed }
            if !held,let beat=board.shots[i].faceBeat,
               let marks=DirectorBoard.Shot.FaceBeat.landmarks(cut,peak:beat.peak),
               let path=ProcessInfo.processInfo.environment["ANIMUSE_GLM54_PREVIEWS"],!path.isEmpty {
                let folder=URL(fileURLWithPath:path,isDirectory:true).appendingPathComponent("reaction")
                try FileManager.default.createDirectory(at:folder,withIntermediateDirectories:true)
                let hit=marks.peak
                for f in Set([start,hit-1,hit,hit+1,hit+Int(lag),marks.settle,end]).sorted() where cut.contains(f) {
                    let data=try StandaloneSVG.encode(p,time:clock.seconds(f))
                    let file=folder.appendingPathComponent("frame-\(f)-\(UUID().uuidString).svg")
                    try data.write(to:file,options:.withoutOverwriting)
                }
            }
        }
    }

    // Recover the new fringe from the paint actually delivered to the
    // editor. For each half frame compare its highlight with its outline
    // and its lowest point with the opening of the two animated eyes.
    // Read the actual journey and the baked actor channels on the project
    // clock. Check both edges against the world mark, independently of
    // the size or motion of the camera.
    static func inspectDraft(_ p:Project,board:DirectorBoard,cuts:[Range<Int>],places:[String]) throws {
        if board.issuedFloors {
            guard places.count==cuts.count,board.shots.count==cuts.count else { throw FilmRequestError.failed }
            var bySet=[String:[Int]](),samples=0
            for (i,cut) in cuts.enumerated() {
                let place=places[i]
                if let previous=bySet[place] {
                    if let ys=board.shots[i].floorY,ys != previous { throw FilmRequestError.failed }
                } else {
                    guard let ys=board.shots[i].floorY,ys.count==board.cast.count,
                          ys.allSatisfy({ (520...1079).contains($0) }) else { throw FilmRequestError.failed }
                    bySet[place]=ys
                    print("Online floor positions · shot \(i+1) · pixels \(ys)")
                }
                guard let ys=bySet[place],!cut.isEmpty else { throw FilmRequestError.failed }
                for (actor,y) in ys.enumerated() {
                    let plates=p.layers.filter { $0.tags.contains("director:issued-floor:\(actor)") }
                    guard plates.count==1,let plate=plates.first,plate.parentID==nil else { throw FilmRequestError.failed }
                    for tick in (2*cut.lowerBound)...(2*(cut.upperBound-1)) {
                        let t=Double(tick)/(2*p.frameClock.rate)
                        guard abs(plate.anim.y.value(at:t)-Double(y))<0.001 else { throw FilmRequestError.failed }
                        samples+=1
                    }
                }
            }
            print("Online floor hold · \(bySet.count) sets · \(samples) half-frame samples")
        }
        if board.issuedWalking==true {
            guard places.count==board.shots.count else { throw FilmRequestError.failed }
            var changed=0,held=0
            for (i,s) in board.shots.enumerated() {
                let enters=i==0 || places[i] != places[i-1]
                let start=enters ? (s.inkStart ?? s.end) : board.shots[i-1].end
                guard (enters || s.inkStart==nil || s.inkStart==start),
                      start.count==board.cast.count,s.end.count==start.count,s.moves.count==start.count else {
                    throw FilmRequestError.failed
                }
                for j in start.indices where s.moves[j] != "扑跃" {
                    let travel=DirectorBoard.isWalk(s.moves[j]) || s.airborneCatch
                    guard (start[j] != s.end[j])==travel else { throw FilmRequestError.failed }
                    if travel { changed+=1 } else { held+=1 }
                }
            }
            print("Online stage marks · \(changed) travelling · \(held) held · all cut boundaries verified")
        }
        let cars=p.layers.filter { $0.tags.contains("film-transit:train") && $0.tags.contains("film-journey:pass") }
        let napes=p.layers.filter { $0.tags.contains(where:{ $0.hasPrefix(DirectorStage.napeTag) }) }
        guard !cars.isEmpty || !napes.isEmpty else { return }
        guard let torso=p.layers.first(where:{ $0.tags.contains("director:body:躯干") }),
              let root=p.layer(torso.parentID),let frames=cuts.last?.upperBound else { throw FilmRequestError.failed }
        let clock=p.frameClock
        let weather=DirectorStage.Wind(board,places:places,cuts:cuts,clock:clock)
        let wind=DirectorStage.Wind.atActor(weather,body:root,places:places,cuts:cuts,in:p)
        var previews=Set<Int>()
        var passage=[Int]()
        var direction=0.0
        if !cars.isEmpty {
            let fills=p.layers.filter { $0.tags.contains("director:coach-fill") }
            var peak=0.0,at=0,lit=0
            for layer in fills {
                guard let parent=p.layer(layer.parentID),parent.childIDs.contains(layer.id),
                      layer.maskStencils.count==1,layer.maskStencils.first?.source==parent.id,
                      layer.maskStencils.first?.excludeStrokes==true,layer.blendMode == .screen,
                      layer.boundBoneIDs==parent.boundBoneIDs,layer.art?.shapes.count==1,
                      layer.anim.opacity.keys.count<=512 else { throw FilmRequestError.failed }
                for key in layer.anim.opacity.keys {
                    guard (0...0.59).contains(key.value) else { throw FilmRequestError.failed }
                    if key.value>0.02 { lit+=1 }
                    if key.value>peak { peak=key.value;at=Int((key.time*clock.rate).rounded()) }
                }
            }
            print("Online coach fill · \(fills.count) mattes · \(lit) keys above 2% · peak \(peak) at \(at)")
            guard peak>0.02,lit>1 else { throw FilmRequestError.failed }
            previews.insert(at)
        }
        if cars.count==1,let car=cars.first,let hull=car.art?.bounds,let wind {
            var front:Int?,back:Int?,peak=0.0,lag=0.0,peakAt=0,lagAt=0
            var before=0.0,after=0.0
            let travel=car.anim.x
            let sign=travel.value(at:0)>travel.value(at:clock.seconds(frames-1)) ? -1.0 : 1.0
            for i in cuts.indices where car.tags.contains("film-set:"+places[i]) {
                for frame in cuts[i] {
                    let time=clock.seconds(frame)
                    let mark=root.anim.x.value(at:time)+root.pivot.x
                    let centre=hull.center.x+travel.value(at:time)
                    let distance=sign*(centre-mark)
                    if distance >= -0.5*hull.width,front==nil { front=frame }
                    if distance >=  0.5*hull.width,back==nil { back=frame }
                    let rush=sign*wind.rush(frame),reaction=sign*wind.lag(frame)
                    if rush>peak { peak=rush;peakAt=frame }
                    if reaction>lag { lag=reaction;lagAt=frame }
                    if distance < -0.5*hull.width-800 { before=max(before,abs(rush)) }
                    if let back,frame>back { after=max(after,abs(reaction)) }
                }
            }
            print("Online passage · nose \(front ?? -1) · rear \(back ?? -1) · sign \(sign) · gust \(peak) at \(peakAt) · lag \(lag) at \(lagAt) · before \(before) · after \(after)")
            guard let front,let back,front<back,peak>0.005,lag>0.001,before<0.0001,
                  after>0.0001,lagAt>=front else { throw FilmRequestError.failed }
            direction=sign
            passage=[max(0,front-14),front,peakAt,lagAt,back,back+6,back+13,back+24].filter { $0<frames }
            previews.formUnion(passage)
            print("Online gust frames · \(passage) · pressure \(passage.map { wind.pressure($0) })")
        } else if !cars.isEmpty,wind==nil {
            throw FilmRequestError.failed
        }
        func travel(_ name:String,_ layer:Layer,_ rest:[Vec2],_ indices:[Int]) throws {
            guard !passage.isEmpty,let parent=p.layer(layer.parentID),
                  let track=layer.pointAnimation else { return }
            var values=[Double]()
            for frame in passage {
                let t=clock.seconds(frame)
                guard let current=track.positions(at:t),current.count==rest.count else { throw FilmRequestError.failed }
                let sign=parent.anim.scaleX.value(at:t)<0 ? -1.0 : 1.0
                var dx=0.0
                for j in indices {
                    let change=(current[j].x-rest[j].x)*sign
                    if abs(change)>abs(dx) { dx=change }
                }
                values.append(dx)
            }
            let offsets=values.map { String(format:"%.3f",$0) }.joined(separator:"/")
            print("Online gust \(name) · signed travel \(offsets)")
            if board.shots.allSatisfy({ ($0.wind ?? 0)==0 }),parent.id==root.id,
               name=="nape",p.layers.filter({ $0.tags.contains("director:drawn-rig") }).count==1 {
                guard values.contains(where:{ $0*direction>0.01 }) else { throw FilmRequestError.failed }
            }
        }
        if torso.tags.contains(DirectorStage.windHemTag),let art=torso.art {
            let rest=PointEditing.points(in:art).map(\.position)
            try travel("coat",torso,rest,Array(rest.indices))
        }
        for head in napes {
            guard let id=head.tags.first(where:{ $0.hasPrefix(DirectorStage.napeTag) }),
                  let art=head.art,let track=head.pointAnimation else { throw FilmRequestError.failed }
            let endpoints=id.dropFirst(DirectorStage.napeTag.count).split(separator:":").compactMap { Int($0) }
            guard endpoints.count==2,endpoints[0]>=0,endpoints[1]<=art.shapes.count,endpoints[0]<endpoints[1] else {
                throw FilmRequestError.failed
            }
            let range=endpoints[0]..<endpoints[1]
            let points=PointEditing.points(in:art)
            let sites=points.indices.filter { range.contains(points[$0].ref.shape) }
            try travel("nape",head,points.map(\.position),sites)
            let bounds=Rect.bounding(points:sites.map { points[$0].position })
            let seam=bounds.minY+0.46*bounds.height
            var slip=0.0,peak=0.0,height=0.0,at=0,checked=0
            for key in track.keys {
                let t=key.time
                let sign=root.anim.scaleX.value(at:t)<0 ? -1.0 : 1.0
                for i in sites {
                    let rest=points[i].position
                    let delta=key.positions[i]-rest
                    if rest.y<=seam { slip=max(slip,delta.length) }
                    if abs(delta.x)>abs(peak) {
                        peak=sign*delta.x
                        height = -delta.y
                        at=Int((t*clock.rate).rounded())
                    }
                    guard delta.y<0.0001 else { throw FilmRequestError.failed }
                    checked+=1
                }
            }
            print("Online nape · \(range.count) shapes · \(checked) sites · root \(slip) · signed dx \(peak) · lift \(height) at \(at)")
            guard checked>0,slip<1e-6,abs(peak)<28,height>=0 else { throw FilmRequestError.failed }
            if abs(peak)>0.01 { previews.insert(at) }
        }
        if let path=ProcessInfo.processInfo.environment["ANIMUSE_GLM54_PREVIEWS"],!path.isEmpty,!previews.isEmpty {
            let folder=URL(fileURLWithPath:path,isDirectory:true).appendingPathComponent("draft")
            try FileManager.default.createDirectory(at:folder,withIntermediateDirectories:true)
            for f in previews.sorted() {
                let data=try StandaloneSVG.encode(p,time:p.frameClock.seconds(f))
                try data.write(to:folder.appendingPathComponent("frame-\(f)-\(UUID().uuidString).svg"),options:.withoutOverwriting)
            }
        }
    }

    // Inspect the authored keys, including turnarounds and settle.
    // A translated collar or a single rigid swing cannot pass as two
    // cloth lengths. Measure each end relative to its own length.
    static func inspectKnit(_ art:VectorArt,_ track:VectorPointAnimation,
                            _ tails:Range<Int>,_ split:Int) throws {
        guard tails.count==8,split==tails.lowerBound+4 else { throw FilmRequestError.failed }
        let guide=PointEditing.points(in:art)
        var drift=0.0,motion=[Double](),history=[[Double]](),strain=0.0
        for group in [tails.lowerBound..<split,split..<tails.upperBound] {
            let ids=guide.indices.filter { group.contains(guide[$0].ref.shape) }
            let box=Rect.bounding(points:ids.map { guide[$0].position })
            let top=box.minY+box.height*0.21
            let seam=ids.filter { guide[$0].position.y<=top }
            let fringe=ids.filter { guide[$0].ref.shape==group.upperBound-1 }
            guard !seam.isEmpty,fringe.count>1,box.height>0 else { throw FilmRequestError.failed }
            let left=fringe.min(by:{ guide[$0].position.x<guide[$1].position.x })!
            let right=fringe.max(by:{ guide[$0].position.x<guide[$1].position.x })!
            let width=guide[left].position.distance(to:guide[right].position)
            guard width>0 else { throw FilmRequestError.failed }
            var path=[Double](),peak=0.0
            for key in track.keys {
                for j in seam { drift=max(drift,key.positions[j].distance(to:guide[j].position)) }
                var lateral=0.0
                for j in fringe { lateral+=key.positions[j].x-guide[j].position.x }
                lateral/=Double(fringe.count)
                path.append(lateral/box.height)
                peak=max(peak,abs(lateral))
                let hem=key.positions[left].distance(to:key.positions[right])
                strain=max(strain,abs(hem/width-1))
            }
            motion.append(peak)
            history.append(path)
        }
        var delta=0.0
        for (a,b) in zip(history[0],history[1]) { delta+=(a-b)*(a-b) }
        let rms=sqrt(delta/Double(max(1,track.keys.count)))
        print("Online knitted ends · lateral \(motion) · normalized difference \(rms) · seam drift \(drift) · hem strain \(strain)")
        guard motion.allSatisfy({ $0>0 }),drift<1e-6,rms>0,strain<0.08 else { throw FilmRequestError.failed }
    }

    static func inspectWind(_ p:Project,board:DirectorBoard,cuts:[Range<Int>],primary:DirectorPortrait?) throws {
        let closing=DirectorFigure.HandAct.plan(board,cuts).values.first { $0.pullsSlider }
        guard closing != nil || board.shots.contains(where:{ $0.wind != nil }) ||
              p.layers.contains(where:{ $0.tags.contains("film-transit:train") }) else { return }
        for layer in p.layers {
            let hem=layer.tags.contains(DirectorStage.windHemTag)
            let hair=layer.tags.contains(DirectorStage.hairTag)
            let water=layer.tags.contains("film-weather:wind-water")
            let pine=layer.tags.contains("film-weather:wind-pine")
            let cords=layer.tags.contains(DirectorStage.windCordTag)
            let cloth=layer.tags.contains(DirectorStage.windNeckTag)
            let taped=layer.tags.contains { $0.hasPrefix(DirectorFigure.Fastening.tag) }
            guard taped || hem || pine || water || hair || cords || cloth else { continue }
            guard let art=layer.art,let track=layer.pointAnimation else { throw FilmRequestError.failed }
            try track.validate(for:art)
            let points=PointEditing.points(in:art)
            let root=p.layer(layer.parentID)
            let kind=water ? "water" : pine ? "pine" : cords ? "drawstrings" : cloth ? "neckwear" : "coat"
            let endOfCollar=layer.tags.first(where:{ $0.hasPrefix("director:neckwear:") })?
                .split(separator:":").last.flatMap { Int($0) } ?? art.shapes.count
            var ends=0..<0
            if cloth {
                let limits=layer.tags.first(where:{ $0.hasPrefix("director:wind-ends:") })?
                    .split(separator:":").compactMap { Int($0) } ?? []
                guard limits.count==2,limits[0]>=endOfCollar,limits[0]<limits[1],limits[1]<art.shapes.count else {
                    throw FilmRequestError.failed
                }
                ends=limits[0]..<limits[1]
                if let split=layer.tags.first(where:{ $0.hasPrefix("director:wind-knit:") })?
                    .split(separator:":").last.flatMap({ Int($0) }) {
                    try inspectKnit(art,track,ends,split)
                }
            }
            if cords {
                guard endOfCollar>=8,endOfCollar<=art.shapes.count else { throw FilmRequestError.failed }
                var stretch=0.0,travel=0.0
                for slot in [endOfCollar-8,endOfCollar-4] {
                    let centre=Rect.bounding(points:LiveCloth.polygon(art.shapes[slot])).center
                    let cap=points.indices.filter { points[$0].ref.shape==slot+3 }
                    for key in track.keys {
                        for i in cap {
                            let rest=points[i].position
                            let delta=key.positions[i].distance(to:centre)-rest.distance(to:centre)
                            stretch=max(stretch,abs(delta))
                            travel=max(travel,key.positions[i].distance(to:rest))
                        }
                    }
                }
                let shadow=p.layers.first { $0.parentID==layer.id && $0.name.hasSuffix(" · 投影") }
                if let shadow {
                    guard let cast=shadow.pointAnimation,cast.keys.count==track.keys.count,
                          zip(cast.keys,track.keys).allSatisfy({ $0.time==$1.time && $0.positions==$1.positions }) else {
                        throw FilmRequestError.failed
                    }
                }
                print("Online drawstrings · travel \(travel) · length change \(stretch) · shadow \(shadow != nil)")
                guard travel>0,stretch<1e-6 else { throw FilmRequestError.failed }
            }
            // A deliberate jacket pull shares the torso track with
            // flutter. Subtract only the registered slider and tape
            // displacements from the original drawing. The same drift
            // threshold applies to every point, including the tape.
            var opening=[Int:Vec2]()
            if taped {
                guard let primary,closing != nil else { throw FilmRequestError.failed }
                let seam=try DirectorFigure.Fastening.register(primary,rest:art)
                for (i,d) in seam.offsets { opening[i]=d }
            }
            var signed=[String](),slip=0.0,tail=0.0,samples=0
            if pine { print("Online canopy · separated \(layer.tags.contains("film-design-pine-haze"))") }
            for cut in cuts {
                var peak=0.0
                for key in track.keys where cut.contains(Int((key.time*p.frameClock.rate).rounded())) {
                    tail=0
                    let sign=(root?.anim.scaleX.value(at:key.time) ?? 1)<0 ? -1.0 : 1.0
                    let f=Int((key.time*p.frameClock.rate).rounded())
                    let remaining=taped ? 1-(closing?.sample(f).fastened ?? 0) : 0
                    for j in points.indices {
                        var d=key.positions[j]-points[j].position
                        if taped,let shift=opening[j] {
                            d=d-shift*remaining
                            samples+=1
                        }
                        tail=max(tail,d.length)
                        if abs(d.x)>abs(peak) { peak=d.x*sign }
                        let slot=points[j].ref.shape
                        let string=cords && ((endOfCollar-7)..<(endOfCollar-4)).contains(slot)
                        let tip=cords && ((endOfCollar-3)..<endOfCollar).contains(slot)
                        if ((cloth || cords) && !string && !tip && !ends.contains(slot))
                            || (water && points[j].ref.shape==0) || (pine && points[j].ref.shape<4)
                            || ((taped || hem) && points[j].position.y<art.bounds.minY+art.bounds.height*0.32) {
                            slip=max(slip,d.length)
                        }
                    }
                }
                signed.append(String(format:"%.3f",peak))
            }
            if taped {
                print("Online zip residual · \(samples) measurements · \(slip) anchor drift · wind \(hem)")
                guard samples>0 else { throw FilmRequestError.failed }
            }
            // Eyes and lips can share the hair track. Only inspectFringe
            // below isolates one lock and checks the root of that lock.
            if hair {
                print("Online head (all features) · signed dx "+signed.joined(separator:"/")+" · final \(tail)")
            } else {
                print("Online wind \(kind) · signed dx "+signed.joined(separator:"/")+" · anchor drift \(slip) · final \(tail)")
            }
            guard slip<1e-6 else { throw FilmRequestError.failed }
        }
    }

    // Count the new directional glints after *later* ink in the same
    // head cel. A strand fully covered by an opaque cap can't be seen.
    private static func inspectParting(_ art:VectorArt) throws {
        let marks=art.shapes.indices.filter {
            art.shapes[$0].gradient?.stops?.map(\.offset)==DirectorPortrait.partingStops
        }
        guard !marks.isEmpty else { return }
        var ratios=[Int]()
        for slot in marks {
            let mark=art.shapes[slot]
            let bounds=Rect.bounding(points:LiveCloth.polygon(mark))
            guard bounds.width>0,bounds.height>0 else { throw FilmRequestError.failed }
            let hit=DirectorDrawing.Retouch.paintCoverage(.init(shapes:[mark]),tolerance:0)
            let over=VectorArt(shapes:Array(art.shapes.dropFirst(slot+1)))
            let covered=DirectorDrawing.Retouch.paintCoverage(over,tolerance:0)
            var samples=0,visible=0
            for y in 0..<17 {
                for x in 0..<17 {
                    let p=Vec2(bounds.minX+bounds.width*(Double(x)+0.5)/17,
                               bounds.minY+bounds.height*(Double(y)+0.5)/17)
                    if hit(p) {
                        samples+=1
                        if !covered(p) { visible+=1 }
                    }
                }
            }
            ratios.append(visible*1000/max(1,samples))
        }
        print("Online parting · \(art.shapes.count) paths · uncovered per 1000 \(ratios)")
        let arcs=marks.filter { i in
            guard let axis=art.shapes[i].gradient?.start else { return false }
            return abs(axis.x-0.5)>0.06
        }
        if !arcs.isEmpty {
            let shapes=arcs.map { art.shapes[$0] }
            var areas=[Double](),weights=[Int]()
            for shape in shapes {
                let pts=LiveCloth.polygon(shape)
                guard pts.count>2,let stops=shape.gradient?.stops,stops.count==5 else { throw FilmRequestError.failed }
                var sum=0.0
                for i in pts.indices {
                    let a=pts[i],b=pts[(i+1)%pts.count]
                    sum+=a.x*b.y-a.y*b.x
                }
                areas.append(abs(sum)*0.5)
                weights.append(Int((HexColor.parse(stops[2].hex).a*255).rounded()))
            }
            print("Online hair arcs · \(arcs.count) spans · areas ×100 \(areas.map { Int(($0*100).rounded()) }) · peak opacity \(weights)")
            guard arcs.count==marks.count,areas.allSatisfy({ $0.isFinite && $0>0.001 }) else { throw FilmRequestError.failed }
        }
        guard ratios.count.isMultiple(of:2),ratios.contains(where:{ $0>0 }) else { throw FilmRequestError.failed }
    }

    /// Compare both edges of each painted band to the moving outside
    /// contour in head space. Camera movement is not hair movement.
    static func inspectSidePart(_ head:Layer,slot:Int) throws {
        guard let art=head.art,let track=head.pointAnimation,slot>=0,slot+2<art.shapes.count,
              art.pointTopology[slot...slot+2].allSatisfy({ $0=="MCCZ" }) else { throw FilmRequestError.failed }
        let points=PointEditing.points(in:art),base=points.map(\.position)
        guard let start=points.firstIndex(where:{ $0.ref.shape==slot }),start+20<base.count else { throw FilmRequestError.failed }
        func cubic(_ v:[Vec2],_ index:Int,_ t:Double,_ inner:Bool) -> Vec2 {
            let u=1-t
            let b=v[index+(inner ? 5 : 3)],c=v[index+(inner ? 6 : 2)]
            let begin=v[index]*(u*u*u)+b*(3*u*u*t)
            let end=c*(3*u*t*t)+v[index+1]*(t*t*t)
            return begin+end
        }
        var gap=0.0,swing=0.0,bleed=0.0,pairs=0,tip=0.0
        for key in track.keys {
            let v=key.positions
            guard v.count==base.count else { throw FilmRequestError.failed }
            let root=v[start],end=v[start+1]
            let delta=end-root-(base[start+1]-base[start])
            swing=max(swing,delta.length)
            tip=max(tip,end.distance(to:base[start+1]))
            for n in [7,14] {
                gap=max(gap,root.distance(to:v[start+n]),end.distance(to:v[start+1+n]),root.distance(to:v[start+4+n]))
            }
            for n in 1..<10 {
                let t=Double(n)/10
                let a=cubic(v,start,t,false),b=cubic(v,start,t,true)
                let axis=b-a
                if axis.length<0.05 { continue }
                for pigment in [start+7,start+14] {
                    for side in [false,true] {
                        let spot=cubic(v,pigment,t,side)
                        let h=(spot-a).dot(axis)/axis.length
                        bleed=max(bleed,-h,h-axis.length)
                        pairs+=1
                    }
                }
            }
        }
        print("Online temple · \(slot) · \(track.keys.count) poses · local tip \(tip) · relative \(swing) · join \(gap) · \(pairs) inlay samples · excess \(bleed)")
        guard gap<0.001,bleed<0.22,pairs>0 else { throw FilmRequestError.failed }
    }

    static func inspectFringe(_ p:Project,cuts:[Range<Int>]) throws {
        for head in p.layers where head.tags.contains("director:body:头") {
            guard let art=head.art else { continue }
            try inspectParting(art)
            for tag in head.tags where tag.hasPrefix("director:side-part:") {
                guard let i=tag.split(separator:":").last.flatMap({ Int($0) }) else { throw FilmRequestError.failed }
                try inspectSidePart(head,slot:i)
            }
            let gleams=art.shapes.indices.filter { i in
                guard let offsets=art.shapes[i].gradient?.stops?.map(\.offset) else { return false }
                return offsets==[0.0,0.49,0.61,0.73,1.0] || offsets==[0.0,0.29,0.30,0.53,0.54,1]
            }
            guard let last=gleams.last else { continue }
            let eyes=art.shapes.indices.filter { art.shapes[$0].gradient?.stops?.map(\.offset)==DirectorPortrait.archedLid }
            let slot=last-2
            guard eyes.count==2,slot>=0,last+1<art.shapes.count,
                  art.pointTopology[slot...last+1].allSatisfy({ $0=="MCCZ" }),
                  case .move(let root)=art.shapes[slot].commands[0],
                  case .cubic(_,_,let tip)=art.shapes[slot].commands[1] else { throw FilmRequestError.failed }
            let shadow=p.layers.first { $0.parentID==head.id && $0.name==head.name+" · 发束投影" }
            var anchors=0,reach=0.0,clearance=Double.infinity,exposed=0,drift=0.0
            let cast=shadow?.art?.shapes.firstIndex { shape in
                shape.gradient?.stops?.map(\.offset)==[0.0,0.48,0.68,0.88,1.0]
            }
            var stayed=0,carried=0,edits=0,shadowError=0.0
            var previous:Vec2?,jump=0.0
            let body=p.layer(head.parentID)
            var peaks=[String]()
            for cut in cuts where !cut.isEmpty {
                var peak=0.0
                for tick in (2*cut.lowerBound)...(2*(cut.upperBound-1)) {
                    try Task.checkCancellation()
                    let t=Double(tick)/(2*p.frameClock.rate)
                    guard let ink=head.vectorArt(at:t,samplingPaint:false),
                          case .move(let a)=ink.shapes[slot].commands[0],
                          case .cubic(_,_,let b)=ink.shapes[slot].commands[1] else { throw FilmRequestError.failed }
                    drift=max(drift,a.distance(to:root))
                    let displacement=(b-a)-(tip-root)
                    reach=max(reach,displacement.length)
                    let sign=(body?.anim.scaleX.value(at:t) ?? 1)<0 ? -1.0 : 1.0
                    if abs(displacement.x)>abs(peak) { peak=sign*displacement.x }
                    if tick==cut.lowerBound*2,let previous {
                        edits+=1
                        if min(previous.length,displacement.length)>1e-6 { carried+=1 }
                        jump=max(jump,previous.distance(to:displacement))
                    }
                    if tick==2*(cut.upperBound-1) { previous=displacement }
                    if let cast,let shadow {
                        guard let shade=shadow.vectorArt(at:t,samplingPaint:false),
                              case .cubic(_,_,let projected)=shade.shapes[cast].commands[1] else { throw FilmRequestError.failed }
                        shadowError=max(shadowError,projected.distance(to:b))
                    }
                    let line=DirectorDrawing.Retouch.paintCoverage(.init(shapes:[ink.shapes[slot]]),tolerance:0.03)
                    for q in LiveCloth.polygon(ink.shapes[last]) {
                        guard line(q) else {
                            print("Online forelock · glint outside at half frame \(tick)")
                            throw FilmRequestError.failed
                        }
                        stayed+=1
                    }
                    for i in eyes {
                        let white=Rect.bounding(points:LiveCloth.polygon(ink.shapes[i]))
                        guard white.height>1e-6 else { continue }
                        clearance=min(clearance,white.minY-b.y)
                        exposed+=1
                    }
                    anchors+=1
                }
                peaks.append(String(format:"%.3f",peak))
            }
            print("Online inset binding · \(head.tags.contains("director:fringe-inset"))")
            print("Online forelock · signed dx "+peaks.joined(separator:"/"))
            let motion=head.tags.contains(DirectorStage.hairTag)
            print("Online forelock · \(gleams.count) lights · \(anchors) samples · root \(drift) · tip \(reach) · \(stayed) inset · \(exposed) eyes · gap \(clearance) · hair motion \(motion) · cast \(shadow != nil)")
            print("Online fringe cuts · moving on both sides \(carried)/\(edits) · largest step \(jump) · cast tip \(cast != nil) · error \(shadowError)")
            guard stayed>0,exposed>0,clearance>0,drift<=1e-6,shadowError<=0.080001,
                  !motion || reach>1e-6 else { throw FilmRequestError.failed }
        }
    }

    // Recover each hand's direction independently of the face projection.
    // Invert the two axes of the posed ellipse, including far-eye shear.
    static func reflectedHands(source:VectorArt,dial:Int,paint:VectorArt,eyes:Int) throws -> [Int] {
        let centre=Rect.bounding(points:LiveCloth.polygon(source.shapes[dial])).center
        let hands=source.pointTopology.indices.filter { source.pointTopology[$0]=="MLLQLLQLZ" }
        guard hands.count==2,paint.shapes.count==19*eyes else { throw FilmRequestError.failed }
        func bearing(_ d:Vec2) -> Int {
            (Int((atan2(d.x,-d.y)*1800/Double.pi).rounded())+3600)%3600
        }
        let scene=hands.compactMap { source.shapes[$0].commands[4].endPoint }.map { bearing($0-centre) }
        guard scene.count==2 else { throw FilmRequestError.failed }
        var angles=scene
        for eye in 0..<eyes {
            let base=eye*19
            let path=paint.shapes[base].commands.compactMap(\.endPoint)
            guard path.count==5 else { throw FilmRequestError.failed }
            let x=path[1]-path[3],y=path[2]-path[0],axis=(path[0]+path[2])*0.5
            guard abs(x.x*y.y-x.y*y.x)>1e-6 else { throw FilmRequestError.failed }
            for n in 0..<2 {
                guard let end=paint.shapes[base+13+n].commands[2].endPoint else { throw FilmRequestError.failed }
                let d=end-axis
                let reflected=bearing(Vec2(d.x*y.y-d.y*y.x,x.x*d.y-x.y*d.x))
                angles.append(reflected)
                let error=(reflected+scene[n])%3600
                guard min(error,3600-error)<45 else {
                    print("Online cornea · wrong hand direction \(angles)")
                    throw FilmRequestError.failed
                }
            }
        }
        return angles
    }

    // Read the final rig in canvas space. A matching number of control
    // points on a hidden layer is not evidence of a visible reflection.
    static func inspectCornea(_ p:Project,board:DirectorBoard,cuts:[Range<Int>],places:[String],
                              sets:[String:DirectorScenery]?) throws {
        guard let head=p.layers.first(where:{ $0.tags.contains("director:body:头") &&
                                              $0.tags.contains(DirectorStage.eyeTag) }),
              let rest=head.art else { return }
        let sockets=rest.shapes.indices.filter {
            rest.shapes[$0].gradient?.stops?.map(\.offset)==DirectorPortrait.archedLid
        }
        guard (1...2).contains(sockets.count) else { return }
        let clock=p.frameClock
        let fibres=p.layers.filter { $0.tags.contains("director:iris-fibres") }
        let images=p.layers.filter { $0.tags.contains(where:{ $0.hasPrefix("director:cornea:") }) }
        let details=fibres+images
        let banks=p.layers.filter { $0.tags.contains("director:glance") }
        let plates=Set([head.id]+banks.flatMap(\.childIDs))
        guard details.allSatisfy({ layer in
            guard let owner=layer.parentID else { return false }
            return plates.contains(owner) && layer.pointAnimation != nil &&
                layer.boundBoneIDs==head.boundBoneIDs && layer.bindingMode == .rigid
        }) else {
            throw FilmRequestError.failed
        }
        let watched=DirectorStage.watchedFixtures(board,locations:places,sets:sets,in:p)
        for (i,cut) in cuts.enumerated() where !cut.isEmpty {
            let close=[DirectorBoard.DetailLens.eyes,.face].contains {
                head.tags.contains("director:detail:\(i+1):"+$0.rawValue)
            }
            let watch=watched[i] != nil ? sets?[places[i]]?.watchedPiece : nil
            let lamp=watch.flatMap { item in p.layers.first { $0.name==places[i]+" · "+item.name } }
            let field=watch?.lights?.first { $0.field == .dial || $0.field == .lantern || $0.field == .beacon }?.field
            var samples=0,views=0,contained=0,shut=0,expected=false,lit=false
            var visibleHeights=[Double](),visibleWidths=[Double](),pigmentPoints=0
            var peak=0.0,top=0.0
            var chosen:Int?,first:Int?,angles:[Int]?
            for tick in (2*cut.lowerBound)...(2*(cut.upperBound-1)) {
                let t=Double(tick)/(2*clock.rate)
                let litLayers=details.filter { $0.anim.opacity.value(at:t)>0.001 }
                guard close || !litLayers.isEmpty else { continue }
                try Task.checkCancellation()
                let pose=Pose(project:p,time:t)
                let turn=banks.compactMap { pose.activeSwitchChild($0) }.first { pose.isVisible($0) }
                let current=turn ?? head
                let active=litLayers.filter { $0.parentID==current.id }
                guard let drawing=VectorPointPose(layer:current,pose:pose) else { throw FilmRequestError.failed }
                let ink=drawing.canvas
                let sockets=ink.shapes.indices.filter {
                    ink.shapes[$0].gradient?.stops?.map(\.offset)==DirectorPortrait.archedLid
                }
                guard (1...2).contains(sockets.count) else {
                    if !close,active.isEmpty { continue }
                    throw FilmRequestError.failed
                }
                let boxes=sockets.map { Rect.bounding(points:LiveCloth.polygon(ink.shapes[$0+1])) }
                let diameter=boxes[0].width*p.camera.zoom.value(at:t)
                peak=max(peak,diameter)
                let closed=sockets.contains { j in
                    Rect.bounding(points:LiveCloth.polygon(drawing.local.shapes[j])).height<1e-6
                }
                if close,sockets.count==2 {
                    for slot in sockets {
                        let local=drawing.local.shapes
                        let white=Rect.bounding(points:LiveCloth.polygon(local[slot]))
                        guard white.height>0.001,white.width>0.001,slot+3<local.count else { continue }
                        let inside=DirectorDrawing.Retouch.paintCoverage(.init(shapes:[local[slot]]),tolerance:0.002)
                        let moving=VectorArt(shapes:Array(local[(slot+1)...(slot+3)]))
                        let points=PointEditing.points(in:moving)
                        guard points.allSatisfy({ inside($0.position) }) else {
                            print("Online globe · outside at half frame \(tick) · slot \(slot)")
                            throw FilmRequestError.failed
                        }
                        pigmentPoints+=points.count
                        guard white.height>white.width*0.25 else { continue }
                        let disk=Rect.bounding(points:LiveCloth.polygon(local[slot+1]))
                        visibleHeights.append(disk.height/white.height)
                        visibleWidths.append(disk.width/white.width)
                    }
                }
                if closed {
                    shut+=1
                    guard active.isEmpty else { throw FilmRequestError.failed }
                }
                let power=lamp?.anim.opacity.value(at:t) ?? 0
                if close,diameter>30,boxes[0].height>boxes[0].width*0.71 {
                    expected=true
                    if power>0.2,field != nil { lit=true }
                }
                for layer in active {
                    guard pose.isVisible(layer),let art=VectorPointPose(layer:layer,pose:pose)?.canvas,
                          !art.shapes.isEmpty,art.shapes.count%sockets.count==0 else { throw FilmRequestError.failed }
                    let count=art.shapes.count/sockets.count
                    if layer.tags.contains("director:iris-fibres") { samples+=1 }
                    else {
                        guard power>0,board.shots[i].faceBeat?.lowersGaze != true else { throw FilmRequestError.failed }
                        if let wall=watch?.building {
                            guard let k=wall.panes.first(where:{ layer.tags.contains("director:cornea:window-\($0)") })
                            else { throw FilmRequestError.failed }
                            if wall.ignite != nil {
                                guard let glass=p.layers.first(where:{ $0.tags.contains("film-set:"+places[i]) &&
                                    $0.tags.contains("film-window-path:\(k)") }),
                                      glass.anim.opacity.value(at:t)>0 else { throw FilmRequestError.failed }
                            }
                        } else {
                            guard let field,layer.tags.contains("director:cornea:"+field.rawValue) else {
                                throw FilmRequestError.failed
                            }
                        }
                        views+=1
                        let alpha=layer.anim.opacity.value(at:t)
                        if tick%2==0,field == .dial {
                            guard let lamp,let source=VectorPointPose(layer:lamp,pose:pose)?.canvas,
                                  let dial=watch?.lights?.first(where:{ $0.field == .dial })?.path else {
                                throw FilmRequestError.failed
                            }
                            let result=try reflectedHands(source:source,dial:dial,paint:art,eyes:sockets.count)
                            if alpha>top { angles=result }
                        }
                        if tick%2==0,alpha>top {
                            top=alpha
                            chosen=tick/2
                        }
                        if first==nil,tick%2==0 { first=tick/2 }
                    }
                    for (j,slot) in sockets.enumerated() {
                        let white=DirectorDrawing.Retouch.paintCoverage(.init(shapes:[ink.shapes[slot]]),tolerance:0)
                        let iris=DirectorDrawing.Retouch.paintCoverage(.init(shapes:[ink.shapes[slot+1]]),tolerance:0)
                        let part=VectorArt(shapes:Array(art.shapes[(j*count)..<((j+1)*count)]))
                        let marks=PointEditing.points(in:part)
                        guard marks.allSatisfy({ white($0.position) && iris($0.position) }) else {
                            print("Online cornea · escaped paint at half frame \(tick) · eye \(j)")
                            throw FilmRequestError.failed
                        }
                        contained+=marks.count
                    }
                }
            }
            guard samples>0 || close else { continue }
            let label=field?.rawValue ?? watch?.building?.kind.rawValue ?? "none"
            print("Online cornea · shot \(i+1) · \(label) · \(sockets.count) eyes · \(samples) detail · \(views) reflection · \(contained) inside · \(shut) shut · \(Int(peak)) px · max \(top)")
            if !visibleHeights.isEmpty {
                func median(_ a:[Double]) -> Int { Int((1000*a.sorted()[a.count/2]).rounded()) }
                print("Online globe · shot \(i+1) · median height \(median(visibleHeights)) · width \(median(visibleWidths)) per 1000 · \(pigmentPoints) controls inside")
            }
            if let angles { print("Online reflected hands · scene then eyes in tenths of a degree \(angles)") }
            guard (!expected || samples>0),(!lit || views>0) else {
                // Distinguish absent artwork from an opacity/timing problem
                // without logging the story or any free-form reply text.
                let supported=sockets.filter { j in
                    guard rest.shapes.indices.contains(j+1),rest.pointTopology[j+1]=="MQQLQQQQQQZ" else { return false }
                    let rim=Rect.bounding(points:LiveCloth.polygon(rest.shapes[j+1]))
                    return rim.width>1 && rim.height>1
                }.count
                let rigid=head.bindingMode == .rigid && head.boundBoneIDs.count==1
                let view=board.shots[i].actorView != nil
                let plain=board.omitsLinework(0,brief:"")
                print("Online cornea missing · fibres \(fibres.count) · images \(images.count) · supported \(supported) · rigid \(rigid) · view \(view) · plain \(plain)")
                throw FilmRequestError.failed
            }
            if let chosen,let path=ProcessInfo.processInfo.environment["ANIMUSE_GLM54_PREVIEWS"],!path.isEmpty {
                let folder=URL(fileURLWithPath:path,isDirectory:true).appendingPathComponent("cornea")
                try FileManager.default.createDirectory(at:folder,withIntermediateDirectories:true)
                for frame in Set([first ?? chosen,chosen,(cut.upperBound+chosen-1)/2]).sorted() {
                    let data=try StandaloneSVG.encode(p,time:clock.seconds(frame))
                    let dest=folder.appendingPathComponent("frame-\(frame)-\(UUID().uuidString).svg")
                    try data.write(to:dest,options:.withoutOverwriting)
                }
            }
        }
    }

    // Check the delivered point tracks in canvas space, after skinning
    // and subframe interpolation. A rotating head must not lose the glint.
    static func inspectWetRim(_ p:Project,board:DirectorBoard,cuts:[Range<Int>]) throws {
        let drops=p.layers.filter { $0.tags.contains("director:wet-drop") }
        let rims=p.layers.filter { $0.tags.contains("director:wet-rim") }
        guard let rim=rims.first else {
            guard drops.isEmpty else { throw FilmRequestError.failed }
            let planned=board.shots.contains { shot in
                guard shot.actorView==nil else { return false }
                let lens=DirectorBoard.DetailLens(rawValue:shot.lens)
                return shot.faceBeat?.detail=="含泪" || shot.faceBeat?.detail=="落泪" ||
                    (board.originalLook?.style != .comic && (lens == .face || lens == .eyes))
            }
            if planned,p.layers.contains(where:{ layer in
                layer.tags.contains(DirectorStage.eyeTag) && layer.tags.contains("director:eyes:2") &&
                layer.art?.shapes.filter { $0.gradient?.stops?.map(\.offset)==DirectorPortrait.archedLid }.count==2
            }) {
                print("Online tear film · lost paired layer")
                throw FilmRequestError.failed
            }
            print("Online tear film · no paired layer")
            return
        }
        guard rims.count==1,drops.count<=1,let head=p.layer(rim.parentID),let art=head.art,
              rim.boundBoneIDs==head.boundBoneIDs,rim.pointAnimation != nil,rim.art?.shapes.count==6,
              drops.allSatisfy({ $0.parentID==head.id && $0.boundBoneIDs==head.boundBoneIDs &&
                                 $0.art?.shapes.count==4 && $0.pointAnimation != nil }) else { throw FilmRequestError.failed }
        let sockets=art.shapes.indices.filter { art.shapes[$0].gradient?.stops?.map(\.offset)==DirectorPortrait.archedLid }
        guard sockets.count==2 else { throw FilmRequestError.failed }
        var ratios=[Int](),coverageRatios=[Int]()
        for i in sockets {
            guard i>=3,i+3<art.shapes.count else { throw FilmRequestError.failed }
            let disk=Rect.bounding(points:LiveCloth.polygon(art.shapes[i+1]))
            guard disk.width>0,disk.height>0 else { throw FilmRequestError.failed }
            ratios.append(Int((disk.width/disk.height*1000).rounded()))
            let ink=VectorArt(shapes:Array(art.shapes[(i-1)...(i+3)]))
            typealias Travel=DirectorDrawing.Speaking.PupilTravel
            guard let window=Travel.Aperture(art:ink,count:3),let travel=Travel(art:ink,count:3),
                  window.bounds.height>0,travel.radius>=window.measuredTravel,
                  window.edges.allSatisfy({ $0.room+1e-8>=window.fittedInset+travel.radius }) else {
                print("Online iris · inadequate clearance for a moving disc")
                throw FilmRequestError.failed
            }
            coverageRatios.append(Int((disk.height/window.bounds.height*1000).rounded()))
            if board.originalLook?.style != .comic {
                guard art.shapes[i+1].gradient?.stops?.count==8,art.shapes[i+3].gradient?.stops?.count==4 else {
                    print("Online tear film · missing iris paint")
                    throw FilmRequestError.failed
                }
            }
        }
        print("Online iris · rest width / height × 1000 \(ratios)")
        print("Online iris · rest height per 1000 opening \(coverageRatios)")
        let clock=p.frameClock
        let coverage=DirectorDrawing.Retouch.paintCoverage(art,tolerance:0)
        var contacts=0,released=0,travel=0.0,worst=0.0
        for (index,cut) in cuts.enumerated() where !cut.isEmpty {
            let shot=board.shots[index],detail=shot.faceBeat?.detail
            let wet=detail=="落泪" || detail=="含泪"
            let lens=DirectorBoard.DetailLens(rawValue:shot.lens)
            let close=lens == .eyes || lens == .face
            var first:Int?,last:Int?,previous=0.0
            var filled=false
            for tick in (2*cut.lowerBound)...(2*(cut.upperBound-1)) {
                try Task.checkCancellation()
                let time=Double(tick)/(2*clock.rate)
                let shine=rim.anim.opacity.value(at:time)
                let tear=drops.first?.anim.opacity.value(at:time) ?? 0
                guard wet || shine<=(close ? 0.420001 : 0.0),
                      detail=="落泪" || tear==0 else { throw FilmRequestError.failed }
                guard shine>0 || tear>0 else { continue }
                let pose=Pose(project:p,time:time)
                if shine>0 {
                    if shine>0.42 { filled=true }
                    guard let ink=VectorPointPose(layer:head,pose:pose),
                          let glass=VectorPointPose(layer:rim,pose:pose)?.canvas else { throw FilmRequestError.failed }
                    let canvas=ink.canvas
                    for (j,i) in sockets.enumerated() {
                        let path=glass.shapes[3*j].commands
                        guard let lid=DirectorPortrait.LowerLid(canvas.shapes[i]),
                              let local=DirectorPortrait.LowerLid(ink.local.shapes[i]),local.height>1e-8,
                              path.count>6,case .move(let a)=path[0],case .line(let b)=path[6] else {
                            print("Online tear film · visible during closure at tick \(tick)")
                            throw FilmRequestError.failed
                        }
                        worst=max(worst,a.distance(to:lid.at(0.11)),b.distance(to:lid.at(0.84)))
                        contacts+=2
                    }
                }
                if tear>0,let drop=drops.first {
                    guard let trail=VectorPointPose(layer:drop,pose:pose)?.local.shapes.first?.commands,
                          trail.count==4,case .move(let a)=trail[0],case .cubic(_,_,let b)=trail[1],
                          coverage(a),coverage(b),b.y-a.y>=previous-1e-6 else {
                        print("Online tear film · broken trail at tick \(tick)")
                        throw FilmRequestError.failed
                    }
                    previous=b.y-a.y
                    travel=max(travel,previous)
                    released+=1
                    if tick.isMultiple(of:2) { first=first ?? tick/2; last=tick/2 }
                }
            }
            if wet && shot.actorView==nil {
                guard filled,detail != "落泪" || cut.count<24 || (first != nil && previous>0) else {
                    print("Online tear film · missed beat in shot \(index+1)")
                    throw FilmRequestError.failed
                }
                if let first,let last { print("Online tear film · shot \(index+1) · F\(first)–\(last)") }
            }
            if let a=first,let b=last,let path=ProcessInfo.processInfo.environment["ANIMUSE_GLM54_PREVIEWS"],!path.isEmpty {
                let folder=URL(fileURLWithPath:path,isDirectory:true).appendingPathComponent("tears")
                try FileManager.default.createDirectory(at:folder,withIntermediateDirectories:true)
                for f in Set([a,(a+b)/2,b]).sorted() {
                    let data=try StandaloneSVG.encode(p,time:clock.seconds(f))
                    try data.write(to:folder.appendingPathComponent("frame-\(f)-\(UUID().uuidString).svg"),options:.withoutOverwriting)
                }
            }
        }
        print("Online tear film · \(contacts) anchors · max drift \(worst) · \(released) falling samples · descent \(travel)")
        guard contacts>0,worst<1e-5,drops.isEmpty || travel>0 else { throw FilmRequestError.failed }
    }

    // Measure the vertical relation after the body, skull and eyes
    // have moved. A correct left/right glance can still look down at
    // an object that the story says is above the actor.
    static func inspectLift(_ p:Project,skull:Layer,head:Layer,sockets:[Int],
                            target:Vec2,shot:Int,cut:Range<Int>,expectsRise:Bool) throws {
        guard let parent=p.layer(skull.parentID),!cut.isEmpty else { return }
        let nested=parent.kind == .group && parent.name.hasSuffix(" · 面部") &&
            parent.childIDs.first==skull.id && skull.anim.rotation.keys.isEmpty
        let driver=nested ? parent : skull
        guard let root=p.layer(driver.parentID) else { return }
        let active=root.tags.contains("director:raise-head:\(shot+1)")
        guard active || expectsRise else { return }
        let clock=p.frameClock
        let parts=p.layers.filter { $0.parentID==root.id }
        let coat=parts.first { $0.tags.contains("director:body:躯干") }
        let collar=parts.first { $0.name.hasSuffix(" · 衣领") }
        var clearance=Double.infinity,peak=0.0,gap=0.0,angle=0.0
        var count=0,at=cut.lowerBound
        var observed=0,up=0,checked=0,amount=0.0
        let first=clock.seconds(cut.lowerBound),last=clock.seconds(cut.upperBound-1)
        for tick in (2*cut.lowerBound)...(2*(cut.upperBound-1)) {
            try Task.checkCancellation()
            let t=Double(tick)/(2*clock.rate),pose=Pose(project:p,time:t)
            guard let drawing=VectorPointPose(layer:head,pose:pose),
                  let turn=pose.layerTransform[skull.id] else { throw FilmRequestError.failed }
            let centres=sockets.map { Rect.bounding(points:LiveCloth.polygon(drawing.canvas.shapes[$0])).center }
            let centre=centres.reduce(Vec2.zero,+)/Double(centres.count)
            clearance=min(clearance,centre.y-target.y)
            if active {
                guard let coat,let collar,let torso=pose.layerTransform[coat.id],
                      let band=pose.layerTransform[collar.id] else { throw FilmRequestError.failed }
                let seat=torso.apply(skull.pivot)
                gap=max(gap,turn.apply(skull.pivot).distance(to:seat),band.apply(skull.pivot).distance(to:seat))
                let x=turn.apply(Vec2(1,0))-turn.apply(.zero)
                let sign=x.x*(target.x-centre.x)<0 ? -1.0 : 1.0
                let tilt=atan2(-sign*x.y,abs(x.x))/Angle.deg2rad
                // Measure the ocular component before the skull turn.
                // Ignore the squeeze of a blink in the direction test.
                for j in sockets {
                    let shapes=drawing.local.shapes
                    let white=Rect.bounding(points:LiveCloth.polygon(shapes[j]))
                    guard white.height>0.001 else { continue }
                    let inside=DirectorDrawing.Retouch.paintCoverage(.init(shapes:[shapes[j]]),tolerance:0)
                    let pigment=VectorArt(shapes:Array(shapes[(j+1)...(j+3)]))
                    let points=PointEditing.points(in:pigment)
                    guard points.allSatisfy({ inside($0.position) }) else {
                        print("Online lift · iris escaped at half frame \(tick)")
                        throw FilmRequestError.failed
                    }
                    checked+=points.count
                    guard tilt>0.5,white.height>0.21*white.width else { continue }
                    let iris=Rect.bounding(points:LiveCloth.polygon(shapes[j+1]))
                    let shift=(white.center.y-iris.center.y)/white.height
                    observed+=1
                    if shift>0 { up+=1 }
                    amount+=shift
                }
                if tilt>peak {
                    peak=tilt
                    at=tick/2
                    angle=atan2(centre.y-target.y,abs(centre.x-target.x))/Angle.deg2rad
                }
            }
            count+=1
        }
        let start=driver.anim.rotation.value(at:first),end=driver.anim.rotation.value(at:last)
        print("Online lift · shot \(shot+1) · \(count) samples · clearance \(clearance) · rise \(angle) · neck \(peak) · joint \(gap) · start \(start) end \(end)")
        guard clearance>0,!active || (peak>0.5 && gap<0.01 && angle>0) else { throw FilmRequestError.failed }
        guard active else { return }
        print("Online lift · \(up)/\(observed) iris above centre · mean fraction \(amount/Double(max(1,observed))) · \(checked) controls inside")
        guard observed==0 || up*2>=observed else { throw FilmRequestError.failed }
        if shot>0,root.tags.contains("director:raise-head:\(shot)") {
            let previous=driver.anim.rotation.value(at:clock.seconds(cut.lowerBound-1))
            print("Online lift cut · shot \(shot+1) · change \(abs(start-previous))")
            guard abs(start-previous)<3 else { throw FilmRequestError.failed }
        }
        if let path=ProcessInfo.processInfo.environment["ANIMUSE_GLM54_PREVIEWS"],!path.isEmpty {
            let folder=URL(fileURLWithPath:path,isDirectory:true).appendingPathComponent("lift")
            try FileManager.default.createDirectory(at:folder,withIntermediateDirectories:true)
            for f in Set([cut.lowerBound,min(cut.lowerBound+3,cut.upperBound-1),at,cut.upperBound-1]).sorted() {
                let data=try StandaloneSVG.encode(p,time:clock.seconds(f))
                let file=folder.appendingPathComponent("frame-\(f)-\(UUID().uuidString).svg")
                try data.write(to:file,options:.withoutOverwriting)
            }
        }
    }

    /// Measure the actual animated skeleton in set coordinates. A camera
    /// move changes screen x even when both boots are firmly planted.
    // Compare the live bone origins to the corresponding jacket
    // landmarks. A tag alone does not prove the sleeves stayed attached.
    static func inspectHeadTurns(_ p:Project,board:DirectorBoard,cuts:[Range<Int>]) throws {
        guard board.shots.contains(where:{ $0.faceBeat?.lowersHead==true }),
              let skull=p.layers.first(where:{ $0.tags.contains("director:body:头") }),
              let parent=p.layer(skull.parentID) else { return }
        // prepareSpeaker moves head keys up to a face group. Measure
        // that track and check the actual ink below it against the coat.
        let nested=parent.kind == .group && parent.name.hasSuffix(" · 面部") &&
            parent.childIDs.first==skull.id && skull.anim.rotation.keys.isEmpty
        let driver=nested ? parent : skull
        guard let root=p.layer(driver.parentID) else { throw FilmRequestError.failed }
        print("Online head driver · "+(nested ? "facial group" : "head plate"))
        let parts=p.layers.filter { $0.parentID==root.id }
        let clock=p.frameClock
        for (i,cut) in cuts.enumerated() {
            let active=root.tags.contains("director:lower-head:\(i+1)")
            let recovering=root.tags.contains("director:head-recovery:\(i+1)")
            let continuing=root.tags.contains("director:head-hold:\(i+1)")
            if continuing {
                let detail=DirectorBoard.DetailLens(rawValue:board.shots[i].lens)
                let offscreen=board.shots[i].faceBeat==nil && (detail == .button || detail == .shoes || detail?.isInsert==true)
                if offscreen {
                    guard cuts.indices.contains(i+1),root.tags.contains("director:head-hold:\(i+2)") else {
                        throw FilmRequestError.failed
                    }
                    print("Online hidden gaze · shot \(i+1) · \(board.shots[i].lens)")
                }
                guard i>0,!active,!recovering,offscreen || board.shots[i].faceBeat?.lowersGaze==true,
                      root.tags.contains("director:lower-head:\(i)") || root.tags.contains("director:head-hold:\(i)") else {
                    throw FilmRequestError.failed
                }
            }
            let requested=board.shots[i].faceBeat?.lowersHead==true
            guard requested==active else {
                print("Online inclination · shot \(i+1) · requested \(requested) staged \(active)")
                if active || root.tags.contains(DirectorFigure.Wave.tag) { throw FilmRequestError.failed }
                continue
            }
            guard active || recovering || continuing else { continue }
            let arms=parts.filter { $0.tags.contains("director:body:近臂") || $0.tags.contains("director:body:远臂") }
            guard arms.count==2,let coat=parts.first(where:{ $0.tags.contains("director:body:躯干") }),
                  let collar=parts.first(where:{ $0.name.hasSuffix(" · 衣领") }) else { throw FilmRequestError.failed }
            var gap=0.0,turn=0.0,drop=0.0,headAt=cut.lowerBound*2,chestAt=headAt
            let first=clock.seconds(cut.lowerBound),last=clock.seconds(cut.upperBound-1)
            let ticks=2*cut.lowerBound...2*(cut.upperBound-1)
            for tick in ticks {
                try Task.checkCancellation()
                let t=Double(tick)/(clock.rate*2)
                let pose=Pose(project:p,time:t)
                guard let torso=pose.layerTransform[coat.id],let head=pose.layerTransform[skull.id],
                      let band=pose.layerTransform[collar.id] else { throw FilmRequestError.failed }
                let seat=torso.apply(skull.pivot)
                gap=max(gap,head.apply(skull.pivot).distance(to:seat),band.apply(skull.pivot).distance(to:seat))
                for arm in arms {
                    guard let joint=p.bone(arm.boundBoneIDs.first),let m=pose.layerTransform[arm.id] else {
                        throw FilmRequestError.failed
                    }
                    gap=max(gap,m.apply(pose.boneHead(joint)).distance(to:torso.apply(arm.pivot)))
                }
                let rotation=driver.anim.rotation.value(at:t)-coat.anim.rotation.value(at:t)
                if rotation>turn { turn=rotation;headAt=tick }
                let shift=driver.anim.y.value(at:t)
                if shift>drop { drop=shift;chestAt=tick }
            }
            let start=driver.anim.rotation.value(at:first),end=driver.anim.rotation.value(at:last)
            print("Online inclination · shot \(i+1) · \(ticks.count) samples · neck \(turn) degrees at \(Double(headAt)/2) · seat \(drop) px at \(Double(chestAt)/2) · gap \(gap) · angle \(start) to \(end)")
            guard gap<0.10,drop>0,turn>0 else { throw FilmRequestError.failed }
            if active {
                guard abs(start)<0.001,headAt<=chestAt else { throw FilmRequestError.failed }
                // Compare the two sockets with an independent ear
                // contour, before the camera and the skull transform.
                // A sideways hinge rotation cannot produce this change.
                if let original=skull.art,let start=skull.vectorArt(at:first,samplingPaint:false),
                   let peak=skull.vectorArt(at:Double(headAt)/(2*clock.rate),samplingPaint:false) {
                    let topology=original.pointTopology
                    let ears=topology.indices.filter { j in
                        topology[j]=="MCCQCQZ" && j+1<topology.count && topology[j+1]==topology[j]
                    }
                    let eyes=original.shapes.indices.filter {
                        original.shapes[$0].gradient?.stops?.map(\.offset)==DirectorPortrait.archedLid
                    }
                    func centre(_ ink:VectorArt,_ j:Int) -> Vec2 {
                        Rect.bounding(points:LiveCloth.polygon(ink.shapes[j])).center
                    }
                    if eyes.count==2,!nested,root.tags.contains(DirectorFigure.Wave.tag),
                       let jaw=topology.indices.first(where:{ j in
                           j+3<topology.count && topology[j]==topology[j+1] &&
                               ["MCCCCCCCCCZ","MCCLLLLLLCZ"].contains(topology[j])
                       }) {
                        // The first two contours are the outer ink and
                        // skin. The nose starts after the cheek shadow.
                        func bottom(_ art:VectorArt,_ shape:Int) -> Double {
                            Rect.bounding(points:LiveCloth.polygon(art.shapes[shape])).maxY
                        }
                        let chin=bottom(peak,jaw)-bottom(start,jaw)
                        let nose=bottom(peak,jaw+3)-bottom(start,jaw+3)
                        let near=centre(peak,eyes[0])-centre(start,eyes[0])
                        let far=centre(peak,eyes[1])-centre(start,eyes[1])
                        let height=bottom(start,jaw)-centre(start,eyes[0]).y
                        let shorter=near.y-chin
                        print("Online pitch · nose \(nose) · chin \(chin) · eyes x \(near.x) \(far.x) · eye to chin \(height) to \(height-shorter)")
                        guard height>shorter,shorter>0.5,chin>0,nose>chin,abs(near.x)>0.01,near.x*far.x>0 else {
                            throw FilmRequestError.failed
                        }
                    }
                    if eyes.count==2,let ear=ears.first {
                        let anchor=centre(peak,ear)-centre(start,ear)
                        let descent=eyes.map { centre(peak,$0).y-centre(start,$0).y-anchor.y }
                        print("Online face depth · ear \(anchor.length) px · eyes \(descent) px relative to ear")
                        guard anchor.length<0.01 else { throw FilmRequestError.failed }
                        if !nested,root.tags.contains(DirectorFigure.Wave.tag) {
                            guard descent.allSatisfy({ $0>0.5 }) else { throw FilmRequestError.failed }
                        }
                    }
                }
            } else {
                guard i>0,let before=cuts[i-1].last,start>0,
                      !recovering || abs(end)<0.001 else { throw FilmRequestError.failed }
                let then=clock.seconds(before)
                for layer in [driver,coat] {
                    for track in [layer.anim.x,layer.anim.y,layer.anim.rotation,layer.anim.scaleY] {
                        guard abs(track.value(at:then)-track.value(at:first))<0.001 else { throw FilmRequestError.failed }
                    }
                }
                print("Online inclination · pose carried over cut \(i) · continued gaze \(continuing)")
            }
            if active || continuing,let path=ProcessInfo.processInfo.environment["ANIMUSE_GLM54_PREVIEWS"],!path.isEmpty {
                let folder=URL(fileURLWithPath:path,isDirectory:true).appendingPathComponent("incline")
                try FileManager.default.createDirectory(at:folder,withIntermediateDirectories:true)
                for frame in Set([cut.lowerBound,headAt/2,chestAt/2,cut.upperBound-1]).sorted() {
                    let data=try StandaloneSVG.encode(p,time:clock.seconds(frame))
                    let file=folder.appendingPathComponent("frame-\(frame)-\(UUID().uuidString).svg")
                    try data.write(to:file,options:.withoutOverwriting)
                }
            }
        }
    }

    // Read the actual staged districts. Check the return, the dark glazing,
    // parapets and lit rooms separately against the roof that supports them.
    // Do not test the transparent retraces between distinct buildings as ink.
    static func inspectForecourt(_ p:Project,sets:[String:DirectorScenery]) throws {
        for (place,set) in sets {
            for (index,stone) in set.pieces.enumerated() where stone.name.hasSuffix(" · 近处铺石") {
                guard let base=set.pieces[..<index].last(where:{ $0.pavingWetness != nil }),
                      String(base.name.prefix(40))+" · 近处铺石"==stone.name else { continue }
                let restored=try JSONDecoder().decode(DirectorScenery.self,from:JSONEncoder().encode(set))
                guard let layer=p.layers.first(where:{ $0.name==place+" · "+stone.name }),
                      let deck=p.layers.first(where:{ $0.name==place+" · "+base.name }),layer.order>deck.order,
                      stone.foreground != true,stone.depth == .near,stone.pavingWetness==nil,
                      let paint=layer.art,let fresh=try restored.layers().first(where:{ $0.name==stone.name })?.art,
                      fresh.pointTopology==paint.pointTopology,
                      PointEditing.points(in:fresh).map(\.position)==PointEditing.points(in:paint).map(\.position)
                else { throw FilmRequestError.failed }
                let all=paint.shapes.flatMap(LiveCloth.polygon)
                guard let back=all.map(\.y).min(),back>900 else { throw FilmRequestError.failed }
                var faces=0,rows=Set<Double>()
                // Bevelled faces come before the three- and four-sided
                // chips. Five corners followed by a retrace per tile.
                for shape in paint.shapes {
                    let points=LiveCloth.polygon(shape)
                    guard (points.count+2)%7==0 else { break }
                    let count=(points.count+2)/7
                    guard points[1].x>points[0].x,points[0].y==points[1].y,points[2].y>points[0].y+5 else { break }
                    for i in 0..<count {
                        let k=i*6
                        guard points[k].y==points[k+1].y,points[k+2].y==points[k+3].y,
                              points[k+3].y>points[k+4].y,points[k+4].y>points[k].y else {
                            throw FilmRequestError.failed
                        }
                        rows.insert(points[k].y)
                        faces+=1
                    }
                }
                guard faces>0 else { throw FilmRequestError.failed }
                print("Online forecourt · \(faces) stones · \(rows.count) rows · back \(back) · \(paint.shapes.count) paths · reopened")
            }
        }
    }

    static func inspectWaterfront(_ p:Project,sets:[String:DirectorScenery],places:[String],cuts:[Range<Int>]) throws {
        for (place,set) in sets {
            for (index,water) in set.pieces.enumerated() where water.motion == .cityWater {
                let restored=try JSONDecoder().decode(DirectorScenery.self,from:JSONEncoder().encode(set))
                guard let towers=set.pieces[..<index].last(where:{ $0.lights?.first?.field == .towers }),
                      let building=p.layers.first(where:{ $0.name==place+" · "+towers.name }),
                      let walls=building.art,walls.shapes.count==35,
                      let lake=p.layers.first(where:{ $0.name==place+" · "+water.name }),
                      lake.tags.contains("film-weather:city-water"),
                      let art=lake.art,let track=lake.pointAnimation,art.shapes.count==35,
                      restored.pieces[index].motion == .cityWater,
                      let reopened=try restored.layers().first(where:{ $0.name==water.name })?.art,
                      reopened.pointTopology==art.pointTopology else { throw FilmRequestError.failed }
                try track.validate(for:art)
                let points=PointEditing.points(in:art)
                let rest=points.map(\.position)
                guard let line=rest.first?.y,rest==PointEditing.points(in:reopened).map(\.position),
                      let first=(1...5).first(where:{ position in
                          (0..<7).allSatisfy { j in
                              LiveCloth.polygon(art.shapes[position+j]).count==(j<3 ? 8 : 7)*6-2
                          }
                      }) else { throw FilmRequestError.failed }
                var fronts=0
                for panel in 0..<7 {
                    let sides=LiveCloth.polygon(walls.shapes[panel*5+1])
                    let shadows=LiveCloth.polygon(art.shapes[first+panel])
                    guard sides.count==shadows.count else { throw FilmRequestError.failed }
                    for plot in 0..<(panel<3 ? 8 : 7) {
                        let i=5*plot
                        let x=shadows[i].x,r=shadows[i+1].x
                        let toe=sides[i+3],corner=sides[i+2]
                        guard toe.y==line,corner.y==line,shadows[i].y==line,shadows[i+1].y==line,
                              r>x,corner.x>x,corner.x<r,abs(toe.x-x)==1 || abs(toe.x-r)==1,
                              shadows[i+2].y>line else { throw FilmRequestError.failed }
                        fronts+=1
                    }
                }
                var glints=0
                for i in 0..<4 {
                    let rooms=LiveCloth.polygon(walls.shapes[(i+3)*5+4])
                    let streaks=LiveCloth.polygon(art.shapes[first+8+i*2])
                    guard rooms.count==streaks.count else { throw FilmRequestError.failed }
                    for k in 0..<(streaks.count+2)/6 {
                        let offset=k*5
                        let glint=streaks[offset..<(offset+4)]
                        let low=glint.map(\.y).min()!,high=glint.map(\.y).max()!
                        let a=streaks[offset],b=streaks[offset+2]
                        let light=rooms[offset..<(offset+4)].map(\.x)
                        let dx=abs(a.x+b.x-light.min()!-light.max()!)/2
                        guard low>line,high-low<=5,b.x-a.x>=10,dx<=3 else {
                            print("Online glint mismatch · panel \(i) · offset \(dx) · height \(high-low)")
                            throw FilmRequestError.failed
                        }
                        glints+=1
                    }
                }
                print("Online glints · \(glints) matched to lit windows")
                let roots=points.indices.filter { (first..<(first+7)).contains(points[$0].ref.shape) && rest[$0].y==line }
                let free=points.indices.filter { (first..<(first+15)).contains(points[$0].ref.shape) && rest[$0].y>line }
                var peak=0.0,step=0.0,samples=0,joins=0
                var previous:[Vec2]?,last=Int.min
                for i in places.indices where places[i]==place {
                    let cut=cuts[i]
                    for tick in (cut.lowerBound*2)..<(2*cut.upperBound) {
                        if tick+1==cut.upperBound*2 && (i+1==places.count || places[i+1] != place) { break }
                        try Task.checkCancellation()
                        guard let pose=track.positions(at:Double(tick)/(2*p.frameClock.rate)),
                              pose.count==points.count,roots.allSatisfy({ pose[$0]==rest[$0] }) else {
                            throw FilmRequestError.failed
                        }
                        let adjacent=last==tick-1
                        if adjacent,tick==cut.lowerBound*2 { joins+=1 }
                        for j in free {
                            guard pose[j].y>line else { throw FilmRequestError.failed }
                            peak=max(peak,rest[j].distance(to:pose[j]))
                            if adjacent,let old=previous { step=max(step,old[j].distance(to:pose[j])) }
                        }
                        samples+=1
                        last=tick
                        previous=pose
                    }
                }
                print("Online waterfront · \(fronts) aligned · y \(line) · \(samples) samples · \(joins) cuts · peak \(peak) · half-step \(step)")
                guard fronts==52,roots.count>=104,peak>0.01,step>0,step<3 else { throw FilmRequestError.failed }
            }
        }
    }

    /// Compare the graded district with the actual archived brush
    /// silhouettes, not with the numbers reported by the paint pass.
    static func inspectDistrict(_ p:Project,sets:[String:DirectorScenery],cuts:[Range<Int>],places:[String]) throws {
        for (place,set) in sets {
            for item in set.pieces where item.lights?.first?.field == .district {
                let copy=try JSONDecoder().decode(DirectorScenery.self,from:JSONEncoder().encode(set))
                guard let native=try copy.layers().first(where:{ $0.name==item.name })?.art,
                      let layer=p.layers.first(where:{ $0.name==place+" · "+item.name }),
                      let art=layer.art,[35,40].contains(native.shapes.count),
                      layer.tags.contains("film-design-district") else { throw FilmRequestError.failed }
                guard layer.tags.contains("film-district-ink") else {
                    guard native.shapes.map(\.commands)==art.shapes.map(\.commands) else { throw FilmRequestError.failed }
                    print("Online neighborhood · retained unembellished skyline")
                    continue
                }
                var cursor=0,patches=0,inside=0,owner=0,points=0,centres=[(Int,Vec2)]()
                let pitch=native.shapes.count==40 ? 4 : 3
                let owners=Set(Array(0..<7)+(0..<6).map{7+2*$0}+(0..<5).map{19+pitch*$0})
                var blocked=[Int:(Vec2)->Bool]()
                var coverage=DirectorDrawing.Retouch.paintCoverage(VectorArt(shapes:[]),tolerance:0.02)
                for (i,shape) in art.shapes.enumerated() {
                    if cursor<native.shapes.count,shape.commands==native.shapes[cursor].commands {
                        if owners.contains(cursor) {
                            owner=cursor
                            coverage=DirectorDrawing.Retouch.paintCoverage(VectorArt(shapes:[shape]),tolerance:0.02)
                            blocked[i]=coverage
                        }
                        cursor+=1
                        continue
                    }
                    let inset=cursor-owner
                    guard cursor<native.shapes.count,inset==(owner<7 ? 1 : owner<19 ? 2 : pitch-1),
                          shape.opacity>0,shape.opacity<=1 else { throw FilmRequestError.failed }
                    for ring in HTMExport.flatten(shape.commands) {
                        guard (5...6).contains(ring.count),ring.first==ring.last else { throw FilmRequestError.failed }
                        for (a,b) in zip(ring,ring.dropFirst()) {
                            guard coverage(a),coverage(a.lerp(b,0.5)) else {
                                print("Online neighborhood · outside roof panel \(owner) near \(a)")
                                throw FilmRequestError.failed
                            }
                            inside+=2
                        }
                        let box=Rect.bounding(points:ring)
                        if box.width>=2,box.height>=2 { centres.append((i,box.center)) }
                        points+=ring.count
                        patches+=1
                    }
                }
                guard cursor==native.shapes.count,blocked.count==18,patches>0 else { throw FilmRequestError.failed }
                // Conservative geometric sample. Drop centres hidden by
                // closer roofs, opaque scenery or the animated actors.
                // This cannot predict optical blur or pixel colour.
                let clear=centres.filter { i,q in !blocked.contains { $0.key>i && $0.value(q) } }
                var exposed=0,frame=0
                for (i,cut) in cuts.enumerated() where places.indices.contains(i) && places[i]==place {
                    try Task.checkCancellation()
                    let f=cut.lowerBound+cut.count/2,t=p.frameClock.seconds(f)
                    let pose=Pose(project:p,time:t)
                    guard pose.isVisible(layer),let m=pose.layerTransform[layer.id] else { continue }
                    let half=Vec2(p.canvasWidth,p.canvasHeight)/(2*pose.camera.zoom)
                    var queries=clear.map { m.apply($0.1) }.filter { q in
                        let v=q-pose.camera.center
                        return abs(v.x)<half.x && abs(v.y)<half.y
                    }
                    for other in p.layers where other.id != layer.id && !queries.isEmpty &&
                        (other.order>layer.order || other.parentID != nil) && pose.isVisible(other) &&
                        pose.effectiveOpacity(other)>0.96 && other.art != nil {
                        guard let plate=VectorPointPose.reference(other,in:pose)?.canvas else { continue }
                        let cover=DirectorDrawing.Retouch.paintCoverage(VectorArt(shapes:plate.shapes.filter { $0.opacity>0.96 }),tolerance:0)
                        queries.removeAll(where:cover)
                    }
                    if queries.count>exposed { exposed=queries.count;frame=f }
                }
                print("Online neighborhood · \(cursor) masters · \(patches) facets · \(inside) inside · \(points) controls · \(exposed)/\(clear.count) clear centres at F\(frame)")
            }
        }
    }

    static func inspectHouse(_ p:Project,sets:[String:DirectorScenery]) throws {
        for (place,set) in sets {
            for item in set.pieces where item.lights?.first?.field == .auditorium {
                let copy=try JSONDecoder().decode(DirectorScenery.self,from:JSONEncoder().encode(set))
                let mark="film-design-auditorium"
                let light=item.lights?.first { $0.path==19 && ($0.field == .sconces || $0.field == .inlay) }
                let lit=light?.field == .sconces
                let expected=light==nil ? 40 : (lit ? 70 : 46)
                guard item.depth == .far,item.paths.count==40,
                      let house=p.layers.first(where:{ $0.name==place+" · "+item.name && $0.tags.contains(mark) }),
                      let art=house.art,art.shapes.count==expected,
                      let saved=try copy.layers().first(where:{ $0.tags.contains(mark) && $0.name==item.name })?.art,
                      saved.pointTopology==art.pointTopology,
                      PointEditing.points(in:saved).map(\.position)==PointEditing.points(in:art).map(\.position)
                else { throw FilmRequestError.failed }
                var seats=0,aisles=[Int](),last=0.0
                for row in 0..<4 {
                    let index=24+row*4
                    let left=VectorArt(shapes:[art.shapes[index]]).bounds
                    let right=VectorArt(shapes:[art.shapes[index+2]]).bounds
                    let width=right.minX-left.maxX
                    guard width>last,left.minX<=0,right.maxX>=p.canvasWidth else { throw FilmRequestError.failed }
                    last=width
                    aisles.append(Int(width))
                    for part in [index,index+2] {
                        let arches=art.shapes[part].commands.filter {
                            if case .cubic = $0 { return true }
                            return false
                        }.count
                        guard (12...28).contains(arches),arches.isMultiple(of:2),
                              art.pointTopology[part]==art.pointTopology[part+1] else { throw FilmRequestError.failed }
                        seats+=arches/2
                    }
                }
                if light != nil {
                    guard house.tags.contains("film-design-velvet"),
                          house.tags.contains("film-design-sconces")==lit,
                          (24..<40).allSatisfy({ (art.shapes[$0].gradient?.stops?.count ?? 0)>=3 }),
                          (40...43).allSatisfy({ !art.shapes[$0].commands.isEmpty }) else { throw FilmRequestError.failed }
                    let anchors=art.shapes[19].commands.compactMap(\.endPoint)
                    var bulbs=0
                    if lit {
                        guard anchors.count==31 else { throw FilmRequestError.failed }
                        for k in 0..<4 {
                            let i=46+6*k,insert=art.shapes[i+2]
                            let shade=Rect.bounding(points:LiveCloth.polygon(insert))
                            let axis=anchors[k*7].x
                            let wall=art.shapes[i]
                            let halo=Rect.bounding(points:LiveCloth.polygon(wall))
                            guard abs(shade.center.x-axis)<1,abs(halo.center.x-axis)<1,
                                  shade.width<=42,shade.height<63,halo.width>=shade.width*4,
                                  wall.gradient?.isRadial==true,let stops=wall.gradient?.stops,stops.count==5,
                                  stops.last.map({ HexColor.parse($0.hex).a==0 })==true,
                                  zip(stops,stops.dropFirst()).allSatisfy({ HexColor.parse($0.hex).a>HexColor.parse($1.hex).a })
                            else { throw FilmRequestError.failed }
                            bulbs+=1
                        }
                    }
                    print("Online balcony · \(art.shapes.count) paths · \(bulbs) frosted sconces · 16 cloth ramps · 4 stitched banks")
                }
                let soft=house.effects?.keys?.count ?? 0
                print("Online auditorium · \(seats) seats · aisle widths \(aisles) · \(soft) focus keys · reopened")
            }
        }
    }

    static func inspectTowers(_ p:Project,sets:[String:DirectorScenery]) throws {
        for (place,set) in sets {
            let cities=set.pieces.filter { $0.depth == .far && $0.lights?.first?.field == .towers }
            guard !cities.isEmpty else { continue }
            let restored=try JSONDecoder().decode(DirectorScenery.self,from:JSONEncoder().encode(set))
            let native=try restored.layers()
            for piece in cities {
                let name=place+" · "+piece.name
                guard let staged=p.layers.first(where:{ $0.name==name && $0.tags.contains("film-design-towers") }),
                      let art=staged.art,art.shapes.count==35,
                      let copy=native.first(where:{ $0.name==piece.name && $0.tags.contains("film-design-towers") }),
                      let plate=copy.art,plate.pointTopology==art.pointTopology else { throw FilmRequestError.failed }
                var counts=[0,0,0,0],samples=0,curtains=0
                for panel in 0..<7 {
                    let i=5*panel
                    let inside=DirectorDrawing.Retouch.paintCoverage(VectorArt(shapes:[art.shapes[i]]),tolerance:0.02)
                    if (art.shapes[i+2].gradient?.stops?.count ?? 0)>4 { curtains+=1 }
                    for j in 1...4 {
                        let ink=LiveCloth.polygon(art.shapes[i+j])
                        guard !ink.isEmpty,ink==LiveCloth.polygon(plate.shapes[i+j]),
                              ink.count%6==4 else { throw FilmRequestError.failed }
                        let n=(ink.count+2)/6
                        let buildings=panel<3 ? 8 : 7
                        let valid=j==2 ? (buildings...buildings*12).contains(n) :
                            j==4 ? (1...8).contains(n) : n==buildings
                        guard valid else {
                            print("Online towers · missing plane · \(panel) / \(j) · \(n)")
                            throw FilmRequestError.failed
                        }
                        counts[j-1]+=n
                        for k in 0..<n {
                            let start=k*5
                            let corners=Array(ink[start..<(start+4)])
                            if k>0 {
                                let end=(n-1)*5+4+(n-1-k)
                                guard ink[start]==ink[end],ink[start]==ink[start+4] else {
                                    print("Online towers · unpaired return · \(panel) / \(j)")
                                    throw FilmRequestError.failed
                                }
                            }
                            for edge in 0..<4 {
                                let a=corners[edge],b=corners[(edge+1)%4]
                                for q in [a,a.lerp(b,0.5)] {
                                    guard inside(q) else {
                                        print("Online towers · exterior paint · \(panel) / \(j) / \(k) · \(q)")
                                        throw FilmRequestError.failed
                                    }
                                    samples+=1
                                }
                            }
                        }
                    }
                }
                print("Online towers · returns/glass/trim/rooms \(counts) · \(samples) inside · \(curtains) banded · reopened")
            }
        }
    }

    // Measure the painted cornice against posed eyes, independently
    // of the staging corridor. Check outgoing and incoming frames too.
    static func inspectPortraitSet(_ p:Project,board:DirectorBoard,cuts:[Range<Int>],places:[String],
                                   sets:[String:DirectorScenery]) throws {
        guard let head=p.layers.first(where:{ $0.tags.contains("director:body:头") }) else { return }
        let bank=p.layers.first { $0.tags.contains("director:glance") }
        let backgrounds=p.layers.filter { $0.tags.contains("film-original-set") && $0.effects?.keys != nil }
        for layer in p.layers where layer.tags.contains("film-design-depth:mid") {
            guard let metal=layer.art,postCount(metal) != nil else { continue }
            print("Online rail staged · top \(Int(metal.bounds.minY)) · foot \(Int(metal.bounds.maxY)) · focus \(backgrounds.contains { $0.id==layer.id })")
        }
        let towers=p.layers.filter { $0.tags.contains("film-design-towers") }
        var towerSharp=0,towerSoft=0,towerPeak=0.0
        var checked=0,peak=0.0,clear=0
        for (i,cut) in cuts.enumerated() where !cut.isEmpty {
            guard let set=sets[places[i]] else { continue }
            let nearHand=p.layers.first {
                $0.tags.contains("director:body:近臂") &&
                    $0.tags.contains("director:detail:\(i+1):"+DirectorBoard.DetailLens.hand.rawValue)
            }
            let fastening=p.layers.first {
                $0.tags.contains("director:body:躯干") &&
                    $0.tags.contains("director:detail:\(i+1):"+DirectorBoard.DetailLens.button.rawValue)
            }
            let shoes=p.layers.first {
                $0.tags.contains("director:body:近腿") &&
                    $0.tags.contains("director:detail:\(i+1):"+DirectorBoard.DetailLens.shoes.rawValue)
            }
            let pull=head.tags.contains("director:portrait-pull:\(i+1)")
            let close=board.shots[i].lens=="推进" || pull || shoes != nil || nearHand != nil || fastening != nil || [DirectorBoard.DetailLens.eyes,.face].contains {
                head.tags.contains("director:detail:\(i+1):"+$0.rawValue)
            }
            let shot=board.shots[i]
            if close,shot.faceBeat?.actor==0,shot.actorView==nil,shot.handBeat==nil,
               shot.moves==["静候"] || shot.moves==["表情"],
               pull || head.tags.contains("director:portrait-push:\(i+1)") ||
                head.tags.contains("director:detail:\(i+1):"+DirectorBoard.DetailLens.face.rawValue) {
                let ticks=2*cut.lowerBound...2*(cut.upperBound-1)
                var low=Double.infinity,high=0.0,start=0.0,end=0.0
                for k in ticks {
                    try Task.checkCancellation()
                    let t=Double(k)/(p.frameClock.rate*2),pose=Pose(project:p,time:t)
                    let camera=pose.camera
                    guard pose.isVisible(head),let box=EvaluatedFraming.bounds(head.id,pose:pose),
                          DirectorStage.ensembleFits(box,centre:camera.center,zoom:camera.zoom,
                            width:p.canvasWidth,height:p.canvasHeight,safeFraction:0.98) else {
                        throw FilmRequestError.failed
                    }
                    low=min(low,box.height*camera.zoom)
                    high=max(high,box.height*camera.zoom)
                    if k==ticks.lowerBound { start=camera.zoom }
                    if pull,k>ticks.lowerBound,camera.zoom>end+0.00001 { throw FilmRequestError.failed }
                    end=camera.zoom
                }
                print("Online reaction framing · shot \(i+1) · \(shot.lens) · \(ticks.count) samples · height \(Int(low)) to \(Int(high)) px · zoom \(start) to \(end)")
                guard low>=p.canvasHeight/5,!pull || end<start else { throw FilmRequestError.failed }
            }
            let wall=set.pieces.first { item in
                item.depth == .mid && item.paths.count>=36 && item.lights?.filter({ $0.field == .glass }).count==4
            }
            let facade=wall.flatMap { item in p.layers.first { $0.name==places[i]+" · "+item.name } }
            let ridges=p.layers.filter { $0.tags.contains("film-design-mountain") && $0.tags.contains("film-set:"+places[i]) }
            var gap=Double.infinity,extent=0.0,ridgeGap=Double.infinity,edgeGap=Double.infinity
            for f in Set([cut.lowerBound,(cut.lowerBound+cut.upperBound)/2,cut.upperBound-1]).sorted() {
                try Task.checkCancellation()
                let t=p.frameClock.seconds(f),pose=Pose(project:p,time:t)
                let current=bank.flatMap { pose.activeSwitchChild($0) }.flatMap { pose.isVisible($0) ? $0 : nil } ?? head
                let z=p.camera.zoom.value(at:t)
                let blur=backgrounds.map { pose.evaluatedEffects($0).blur*z }.max() ?? 0
                let handBlur=nearHand.map { pose.evaluatedEffects($0).blur } ?? 0
                let coatBlur=fastening.map { pose.evaluatedEffects($0).blur } ?? 0
                guard blur<=37,close || blur==0,pose.evaluatedEffects(current).blur==0,handBlur==0,coatBlur==0,shoes.map({ pose.evaluatedEffects($0).blur==0 }) ?? true else {
                    print("Online focus mismatch · shot \(i+1) frame \(f) · close \(close) · set \(blur) · hand \(handBlur) · coat \(coatBlur)")
                    throw FilmRequestError.failed
                }
                for city in towers where city.tags.contains("film-set:"+places[i]) {
                    let amount=pose.evaluatedEffects(city).blur*z
                    guard amount<=37,close || amount==0 else { throw FilmRequestError.failed }
                    if amount>0 { towerSoft+=1; towerPeak=max(towerPeak,amount) }
                    else if !close { towerSharp+=1 }
                }
                if blur>0 { checked+=1; peak=max(peak,blur) }
                else if !close { clear+=1 }
                if pose.isVisible(current),let box=EvaluatedFraming.bounds(current.id,pose:pose) {
                    // The first four panels run from the valley to
                    // the crest, across the ridge, then back down.
                    for ridge in ridges {
                        guard let hills=VectorPointPose(layer:ridge,pose:pose)?.canvas else { continue }
                        for shape in hills.shapes.prefix(4) {
                            let points=LiveCloth.polygon(shape)
                            for (a,b) in zip(points,points.dropFirst()) where abs(a.x-b.x)>0.01 && abs(a.x-b.x)<=14.01 {
                                // Measure the whole hair silhouette, including
                                // a small margin for the next exposure.
                                let x0=max(box.minX-10,min(a.x,b.x))
                                let x1=min(box.maxX+10,max(a.x,b.x))
                                if x0<=x1 {
                                    for x in [x0,x1] {
                                        let y=a.y+(x-a.x)/(b.x-a.x)*(b.y-a.y)
                                        edgeGap=min(edgeGap,max(box.minY-y,y-box.maxY))
                                    }
                                }
                                let t=(box.center.x-a.x)/(b.x-a.x)
                                if (0...1).contains(t) {
                                    let y=a.y+t*(b.y-a.y)
                                    ridgeGap=min(ridgeGap,max(box.minY-y,y-box.maxY))
                                }
                            }
                        }
                    }
                }
                guard let facade,pose.isVisible(current),
                      let shape=VectorPointPose(layer:facade,pose:pose)?.canvas.shapes.dropFirst().first,
                      shape.commands.count>=4,
                      case .line(let b)=shape.commands[2],case .line(let a)=shape.commands[3],
                      let ink=VectorPointPose(layer:current,pose:pose)?.canvas else { continue }
                let eyes=ink.shapes.indices.filter { ink.shapes[$0].gradient?.stops?.map(\.offset)==DirectorPortrait.archedLid }
                extent=abs(a.x-b.x)
                let d=b-a
                for index in eyes where ink.shapes.indices.contains(index) {
                    let eye=Rect.bounding(points:LiveCloth.polygon(ink.shapes[index])).center
                    let u=((eye.x-a.x)*d.x+(eye.y-a.y)*d.y)/max(1,d.x*d.x+d.y*d.y)
                    gap=min(gap,eye.distance(to:a+d*min(1,max(0,u))))
                }
            }
            if ridgeGap.isFinite,edgeGap.isFinite {
                print("Online skyline · shot \(i+1) · vertical gap at head centre \(Int(ridgeGap)) · whole head \(Int(edgeGap))")
            }
            if gap.isFinite { print("Online cornice · shot \(i+1) · span \(Int(extent)) · eye distance \(Int(gap))") }
        }
        if !towers.isEmpty {
            print("Online city focus · \(towerSoft) soft · \(towerSharp) sharp outside portraits · peak \(towerPeak)")
        }
        print("Online portrait focus · \(backgrounds.count) layers · \(checked) soft samples · peak \(peak) · \(clear) sharp samples outside portraits")
    }

    // In head coordinates check the air just beyond the bridge, tip,
    // nostril and upper lip. A back lock can poke through the silhouette
    // without covering a single pixel of the foreground mouth drawing.
    static func inspectProfileEdge(_ layer:Layer,contour:Int) throws {
        let times=layer.pointAnimation?.keys.map(\.time) ?? [0]
        var checks=0
        for time in times {
            guard let art=layer.vectorArt(at:time),art.shapes.indices.contains(contour) else {
                throw FilmRequestError.failed
            }
            let path=art.shapes[contour].commands
            guard path.count==14,case .cubic(_,_,let bridge)=path[2],
                  case .quad(_,let tip)=path[3],case .quad(_,let wing)=path[4],
                  case .line(let lip)=path[6] else { throw FilmRequestError.failed }
            let offset=Vec2((tip.x-bridge.x)*0.25,0)
            let covered=DirectorDrawing.Retouch.paintCoverage(art,tolerance:0)
            for q in [bridge,tip,wing,lip] {
                if covered(q+offset) {
                    let masks=art.shapes.indices.filter { i in
                        DirectorDrawing.Retouch.paintCoverage(.init(shapes:[art.shapes[i]]),tolerance:0)(q+offset)
                    }
                    print("Online profile · blocked silhouette at \(time) near \(q) by \(masks)")
                    throw FilmRequestError.failed
                }
                checks+=1
            }
        }
        print("Online profile · \(checks) clear nose and lip samples")
    }

    // Read the actual painted near/far contours, independently of
    // the model's numbers. A wide chin must still meet both slopes
    // smoothly on the inside and the outside of the line.
    // Measure actual pigment on the staged head and every drawing in
    // a turn. Count only the shaped fill, excluding its thin highlights.
    static func inspectTemples(_ p:Project) throws {
        func pigments(_ art:VectorArt) -> [VectorShape] {
            art.shapes.filter { $0.gradient?.stops?.map(\.offset)==DirectorPortrait.templeStops }
        }
        let turns=p.layers.filter { $0.tags.contains("director:glance") }
        let heads=p.layers.filter { $0.tags.contains("director:body:头") }
        for head in heads {
            guard let source=head.art,!pigments(source).isEmpty else { continue }
            let others=heads.count==1 ? turns.flatMap(\.childIDs).compactMap { p.layer($0) } : []
            var pairs=[String](),clearance=Double.infinity
            for view in [head]+others {
                guard let art=view.art else { throw FilmRequestError.failed }
                let locks=pigments(art).map { Rect.bounding(points:LiveCloth.polygon($0)) }
                    .sorted { $0.center.x<$1.center.x }
                let eyes=art.shapes.filter { $0.gradient?.stops?.map(\.offset)==DirectorPortrait.archedLid }
                    .map { Rect.bounding(points:LiveCloth.polygon($0)) }
                    .sorted { $0.center.x<$1.center.x }
                guard locks.count==2,locks.allSatisfy({ $0.width>0.1 && $0.height>0.1 }) else {
                    throw FilmRequestError.failed
                }
                if eyes.count==2 {
                    guard locks[0].center.x<eyes[0].center.x,locks[1].center.x>eyes[1].center.x else {
                        throw FilmRequestError.failed
                    }
                    for i in 0...1 {
                        let x=i==0 ? eyes[i].minX-locks[i].maxX : locks[i].minX-eyes[i].maxX
                        let y=eyes[i].minY-locks[i].maxY
                        clearance=min(clearance,max(x,y))
                    }
                }
                pairs.append(locks.map { String(Int(($0.width*100).rounded())) }.joined(separator:"/"))
            }
            let gap=clearance.isFinite ? String(Int((clearance*100).rounded())) : "n/a"
            print("Online temples · \(pairs.count) drawings · widths \(pairs.joined(separator:" ")) · min eye box gap \(gap) hundredths")
        }
    }

    static func inspectBoneStructure(_ p:Project,board:DirectorBoard,cuts:[Range<Int>],
                                     places:[String],sets:[String:DirectorScenery]?) throws {
        for layer in p.layers where layer.tags.contains("director:body:头") {
            guard let art=layer.art else { continue }
            let types=art.pointTopology
            if let profile=types.firstIndex(of:"MCCQQQLQCCQQQZ") {
                try inspectProfileEdge(layer,contour:profile)
                continue
            }
            let eyes=art.shapes.indices.filter { art.shapes[$0].gradient?.stops?.map(\.offset)==DirectorPortrait.archedLid }
            guard eyes.count==2,let index=types.indices.first(where:{
                $0>0 && types[$0]=="MCCCCCCCCCZ" && types[$0-1]==types[$0]
            }) else { continue }
            var flow=1.0
            for shape in art.shapes[(index-1)...index] {
                let curve=shape.commands
                for k in 3...7 {
                    guard case .cubic(_,let a,let b)=curve[k],
                          case .cubic(let c,_,_)=curve[k+1] else { throw FilmRequestError.failed }
                    flow=min(flow,(b-a).normalized.dot((c-b).normalized))
                }
            }
            var discs=0
            for i in eyes where types.indices.contains(i+1) && types[i+1]=="MQQLQQQQQQZ" {
                let disc=art.shapes[i+1]
                guard let g=disc.gradient,!g.isRadial else { continue }
                guard let stops=g.stops,stops.count==8,
                      DirectorDrawing.sampledInk(disc,at:Vec2(0.5,0.5))==stops[4].hex,
                      DirectorDrawing.sampledInk(disc,at:Vec2(0.49,0.25))==stops[2].hex else {
                    print("Online pupil · ink did not match projected eye \(i)")
                    throw FilmRequestError.failed
                }
                discs+=1
            }
            let skin=art.shapes[index]
            func point(_ j:Int) throws -> Vec2 {
                guard case .cubic(_,_,let p)=skin.commands[j] else { throw FilmRequestError.failed }
                return p
            }
            let cheek=try point(2).distance(to:point(8))
            let jaw=try point(3).distance(to:point(7))
            let chin=try point(4).distance(to:point(6))
            // Use each posed drawing's own horizontal direction, also
            // when it is mirrored. Ordered control columns imply ordered
            // points throughout each cubic, including between samples.
            let right=try point(2),left=try point(8),tip=try point(5)
            let across=(left-right).normalized
            var under=Vec2(-across.y,across.x)
            if under.dot(tip-right)<0 { under=under*(-1) }
            var jawSteps=0
            for face in art.shapes[(index-1)...index] {
                guard case .cubic(_,_,let start)=face.commands[2] else { throw FilmRequestError.failed }
                var previous=start
                for k in 3...8 {
                    guard case .cubic(let a,let b,let c)=face.commands[k] else { throw FilmRequestError.failed }
                    for point in [a,b,c] {
                        let d=point-previous
                        let descent=d.dot(under)*(k<6 ? 1 : -1)
                        guard d.dot(across) >= -0.0001,descent >= -0.0001 else {
                            print("Online jaw reversal · section \(k) · run \(d.dot(across)) · descent \(descent)")
                            throw FilmRequestError.failed
                        }
                        previous=point
                        jawSteps+=1
                    }
                }
            }
            let depth=try (tip-point(4)).dot(under)
            print("Online jaw sweep · \(jawSteps) ordered steps · depth/width \(depth/chin) · joint \(jaw/cheek) · chin \(chin/cheek)")
            guard depth>0 else { throw FilmRequestError.failed }
            let inside=DirectorDrawing.Retouch.paintCoverage(.init(shapes:[skin]),tolerance:0)
            let boxes=eyes.map { Rect.bounding(points:LiveCloth.polygon(art.shapes[$0])) }
            // Measure final projected geometry, independent of the prompt.
            // Endpoints define a signed span even on a mirrored view.
            for (i,box) in zip(eyes,boxes) {
                let path=art.shapes[i].commands
                guard types[i]=="MCCCCZ",i>0,
                      case .move(let root)=path[0],
                      case .cubic(_,_,let peak)=path[1],
                      case .cubic(_,_,let corner)=path[2],
                      case .cubic(_,_,let trough)=path[3] else { continue }
                let span=corner.x-root.x
                guard abs(span)>0.001,box.height>0.001 else { throw FilmRequestError.failed }
                let crest=(peak.x-root.x)/span,low=(trough.x-root.x)/span
                let fan=LiveCloth.polygon(art.shapes[i-1]).map { ($0.x-corner.x)/span }.max() ?? 0
                guard crest>0,crest<1,low>0,low<1,
                      peak.y<min(root.y,corner.y),trough.y>max(root.y,corner.y) else {
                    print("Online eye outline · folded aperture")
                    throw FilmRequestError.failed
                }
                let marks=[box.height/abs(span),crest,low,(root.y-corner.y)/abs(span),fan]
                print("Online eye outline · height, crest, trough, rise, wing per 1000 span \(marks.map { Int(($0*1000).rounded()) })")
            }
            guard cheek>jaw,jaw>chin,chin>0,flow>0.9999,
                  eyes.allSatisfy({ LiveCloth.polygon(art.shapes[$0]).allSatisfy(inside) }) else {
                print("Online construction failed · cheek \(cheek) · jaw \(jaw) · chin \(chin) · tangent \(flow)")
                throw FilmRequestError.failed
            }
            let widths=([jaw,chin]+boxes.map(\.width)).map { Int((1000*$0/cheek).rounded()) }
            print("Online construction · jaw, chin, eyes per 1000 cheek \(widths) · tangent \(flow) · both eyes inside · sampled discs \(discs)")
            let nasalPlanes=index+5<eyes[0] && art.shapes[index+2].gradient?.stops?.map(\.offset)==[0,0.40,0.92,1]
            var nasalSamples=0,nasalPoints=0
            if nasalPlanes {
                guard art.shapes[index+3].gradient?.stops?.map(\.offset)==[0,0.52,0.83,1] else { throw FilmRequestError.failed }
                let underside=Rect.bounding(points:LiveCloth.polygon(art.shapes[index+3]))
                guard !underside.isEmpty,underside.width<0.33*cheek else { throw FilmRequestError.failed }
                print("Online nose shadow · width per 1000 cheek \(Int((1000*underside.width/cheek).rounded()))")
            }
            // Expression cels can own the lips even without dialogue.
            // When they do, the same four paths ahead of the eye can
            // be cheek wash and hatching, also four closed cubics.
            let bank=p.layers.first { $0.parentID==layer.parentID && $0.kind == .switchLayer && $0.tags.contains("mouth") }
            let lip=eyes[0]-7
            let embedded=bank==nil && lip>=0 && types[lip..<(lip+4)].allSatisfy { $0=="MCCCCZ" }
            guard embedded || bank != nil else { continue }
            if !embedded,let bank,let i=cuts.indices.last,let end=cuts[i].last,
               !bank.tags.contains("film-drawn-dialogue"),let beat=board.shots[i].faceBeat,
               layer.tags.contains("director:eyes:2"),
               let phrase=FilmAgentStory.FacePhrase(actor:0,shot:board.shots[i],cut:cuts[i],cue:""),
               phrase.last == .happy,
               (beat.mood=="开心" && DirectorStage.watchedFixtures(board,locations:places,sets:sets,in:p)[i] != nil) ||
               (board.cast.count==1 && board.shots[i].actorView==nil &&
                (DirectorBoard.lenses.contains(board.shots[i].lens) || board.shots[i].lens==DirectorBoard.DetailLens.face.rawValue)),
               let closed=bank.childIDs.first,let cel=p.layer(closed),
               let track=cel.pointAnimation,let base=cel.art {
                let rest=PointEditing.points(in:base).map(\.position)
                guard let settled=track.positions(at:p.frameClock.seconds(phrase.settle)),
                      let last=track.positions(at:p.frameClock.seconds(end)),
                      last.count==rest.count,last.count==settled.count else { throw FilmRequestError.failed }
                let lift=zip(rest,last).map { $0.distance(to:$1) }.max() ?? 0
                let drift=zip(settled,last).map { $0.distance(to:$1) }.max() ?? 0
                print("Online smile · final lip offset \(lift) · drift after settling \(drift) · F\(phrase.settle)–\(end)")
                guard lift>0.001,drift<0.001 else { throw FilmRequestError.failed }
            }
            if board.cast.count==1,let tail=cuts.indices.last,tail>0,let end=cuts[tail].last,
               bank?.tags.contains("film-drawn-dialogue") != true {
                let root=p.layers.first { $0.kind == .group && $0.tags.contains(DirectorFigure.Wave.tag) }
                func drawing(_ f:Int) -> [Vec2]? {
                    let t=p.frameClock.seconds(max(f,0))
                    if let bank {
                        guard let id=bank.childIDs.first,let cel=p.layer(id) else { return nil }
                        if f<0 { return cel.art.map { PointEditing.points(in:$0).map(\.position) } }
                        return cel.pointAnimation?.positions(at:t)
                    }
                    guard let art=f<0 ? layer.art : layer.vectorArt(at:t,samplingPaint:false),embedded else { return nil }
                    return PointEditing.points(in:VectorArt(shapes:Array(art.shapes[lip..<(lip+4)]))).map(\.position)
                }
                let closed=bank?.childIDs.first.flatMap { p.layer($0) }
                let source=closed ?? layer
                for mark in source.tags where mark.hasPrefix("director:lip-lead:") {
                    let frames=mark.split(separator:":").compactMap { Int($0) }
                    guard frames.count==2,frames[1]-frames[0]>=5 else { throw FilmRequestError.failed }
                    let mid=frames[0]+(frames[1]-frames[0]+1)/2
                    guard let a=drawing(frames[0]),let b=drawing(frames[1]),let m=drawing(mid),
                          a.count==52,b.count==52,m.count==52 else { throw FilmRequestError.failed }
                    // Work in the moving lip frame. Subtract the same
                    // centre from both corners, including a head tilt.
                    func progress(_ i:Int) throws -> Double {
                        // In the stored point order the endpoints of
                        // consecutive cubics are at 1, 4, 7 and 10.
                        let start=a[i]-a[1],d=b[i]-b[1]-start,p=m[i]-m[1]-start
                        guard d.length>0.001 else { throw FilmRequestError.failed }
                        let t=p.dot(d)/d.dot(d)
                        guard (p-d*t).length<0.015,(0...1).contains(t) else { throw FilmRequestError.failed }
                        return t
                    }
                    let near=try progress(0),far=try progress(4)
                    print("Online corner lead · F\(frames[0])…\(frames[1]) · F\(mid) · near \(near) · far \(far) · embedded \(embedded)")
                    guard near-far>0.07,near-far<0.31 else { throw FilmRequestError.failed }
                }
                let phrases=Dictionary(uniqueKeysWithValues:cuts.indices.compactMap { i -> (Int,FilmAgentStory.FacePhrase)? in
                    guard let phrase=FilmAgentStory.FacePhrase(actor:0,shot:board.shots[i],cut:cuts[i],cue:"") else { return nil }
                    return (i,phrase)
                })
                let holds=FilmAgentStory.SmileHold.plan(board.shots,cuts:cuts,phrases:phrases)
                if let hold=holds[tail],layer.tags.contains("director:eyes:2") {
                    // The shot can have either an embedded or detached lip
                    // drawing. Check all exposures through the last wide.
                    let start=hold.source.settle
                    guard let rest=drawing(-1),let first=drawing(start),
                          first.count==rest.count else { throw FilmRequestError.failed }
                    // A lowered head can rise after the smile
                    // settles. Only the embedded lip bank shares that
                    // displacement. Verify its translation against the
                    // nose and independently measure *every* anchor
                    // and Bezier handle of the settled mouth.
                    let carried=cuts.firstIndex(of:hold.source.cut).map { i in
                        root?.tags.contains("director:head-hold:\(i+1)")==true ||
                        root?.tags.contains("director:lower-head:\(i+1)")==true
                    } ?? false
                    let rising=carried && embedded && nasalPlanes
                    func nose(_ f:Int) throws -> Vec2 {
                        guard let posed=layer.vectorArt(at:p.frameClock.seconds(f),samplingPaint:false),
                              posed.shapes.indices.contains(index+2) else { throw FilmRequestError.failed }
                        let vertices=LiveCloth.polygon(posed.shapes[index+2])
                        guard let tip=vertices.max(by:{ $0.y<$1.y }) else { throw FilmRequestError.failed }
                        return tip
                    }
                    guard let anchor=first.first,let blank=rest.first else { throw FilmRequestError.failed }
                    let noseAtStart=rising ? try nose(start) : .zero
                    let offset=rising ? anchor-blank : .zero
                    let lift=zip(rest,first).map { ($0+offset).distance(to:$1) }.max() ?? 0
                    var drift=0.0,travel=0.0
                    for frame in start...end {
                        guard let points=drawing(frame),points.count==first.count,let now=points.first else { throw FilmRequestError.failed }
                        let delta=rising ? now-anchor : .zero
                        if rising {
                            let reference=try nose(frame)-noseAtStart
                            // During recovery the nose recedes farther
                            // than the mouth. A moving mouth on a fixed
                            // nose, an opposite move, or divergent corners
                            // cannot pass as head travel.
                            let sign=reference.y<0 ? -1.0 : 1.0
                            let dy=sign*delta.y,limit=abs(reference.y)
                            guard dy>=0.45*limit-0.01,dy<=1.07*limit+0.01,
                                  abs(delta.x)<=0.45*limit+0.01 else {
                                print("Online lip following · F\(frame) · tip \(reference) · lip \(delta)")
                                throw FilmRequestError.failed
                            }
                            travel=max(travel,delta.length)
                        }
                        drift=max(drift,zip(first,points).map { ($0+delta).distance(to:$1) }.max() ?? 0)
                    }
                    if rising { print("Online lip following · \(end-start+1) frames · \(travel) px head travel · \(drift) residual") }
                    let count=cuts.filter { $0.lowerBound>=hold.source.cut.upperBound }.count
                    print("Online pullback · F\(start)–\(end) · lip offset \(lift) · max drift \(drift) · \(count) cuts · embedded \(embedded)")
                    guard lift>0.001,drift<0.001 else { throw FilmRequestError.failed }
                } else if board.shots[tail].lens=="拉远",phrases[tail-1]?.last == .happy {
                    print("Online pullback · separate performance")
                }
                for i in cuts.indices where i>0 && root?.tags.contains("director:smile-link:\(i+1)")==true {
                    let a=cuts[i-1].upperBound-1,b=cuts[i].lowerBound
                    guard let rest=drawing(-1),let last=drawing(a),let first=drawing(b),
                          rest.count==last.count,last.count==first.count else { throw FilmRequestError.failed }
                    let lift=zip(rest,last).map { $0.distance(to:$1) }.max() ?? 0
                    let gap=zip(last,first).map { $0.distance(to:$1) }.max() ?? 0
                    print("Online smile join · F\(a) to \(b) · lift \(lift) · gap \(gap)")
                    guard lift>0.01,gap<0.001 else { throw FilmRequestError.failed }
                    if let bank {
                        var largest=gap
                        guard bank.childIDs.count==4 else { throw FilmRequestError.failed }
                        for id in bank.childIDs {
                            guard let cel=p.layer(id),let keys=cel.pointAnimation,
                                  let left=keys.positions(at:p.frameClock.seconds(a)),
                                  let right=keys.positions(at:p.frameClock.seconds(b)),
                                  left.count==right.count,!left.isEmpty else { throw FilmRequestError.failed }
                            largest=max(largest,zip(left,right).map { $0.distance(to:$1) }.max() ?? 0)
                        }
                        let defaultEntry=board.shots[i-1].faceBeat?.smile==nil
                        print("Online smile bank · 4 exposures · implicit \(defaultEntry) · maximum gap \(largest)")
                        guard largest<0.001 else { throw FilmRequestError.failed }
                    }
                    if let path=ProcessInfo.processInfo.environment["ANIMUSE_GLM54_PREVIEWS"],!path.isEmpty {
                        let folder=URL(fileURLWithPath:path,isDirectory:true).appendingPathComponent("joins")
                        try FileManager.default.createDirectory(at:folder,withIntermediateDirectories:true)
                        for f in (a-1)...(b+1) {
                            let data=try StandaloneSVG.encode(p,time:p.frameClock.seconds(f))
                            try data.write(to:folder.appendingPathComponent("frame-\(f)-\(UUID().uuidString).svg"),options:.withoutOverwriting)
                        }
                    }
                }
            }
            var spans=[Int](),visible=0,checked=0,contacts=0
            var peakCavity=0.0,continuity=1.0
            var joins=0
            var grins=[Int:(opening:Double,enamel:Double,gap:Double,span:Double,frame:Int)]()
            func inspectBands(_ mouth:[VectorShape],shot:Int,tick:Int) throws {
                guard mouth.count==4,["#D57578","#C66C69"].contains(mouth[2].fillHex.uppercased()) else { return }
                let bands=mouth.map { shape -> [Vec2] in
                    var row=[Vec2]()
                    for command in shape.commands {
                        switch command {
                        case .move(let point): row.append(point)
                        case .cubic(let a,let b,let c): row += [a,b,c]
                        default: break
                        }
                    }
                    return row
                }
                guard bands.allSatisfy({ $0.count==13 }) else { throw FilmRequestError.failed }
                // Both seams must flow through their centre in posed
                // space, including half frames across a change of mood.
                for band in bands {
                    // This is the actual drawing order (c1, c2, end),
                    // independent of point animation's storage order.
                    guard band[0].distance(to:band[12])<0.0001,
                          band[0].distance(to:bands[0][0])<0.0001,
                          band[6].distance(to:bands[0][6])<0.0001 else {
                        print("Online lip corner split · shot \(shot+1) · tick \(tick)")
                        throw FilmRequestError.failed
                    }
                    for j in [3,9] {
                        let before=band[j]-band[j-1],after=band[j+1]-band[j]
                        guard before.length>1e-6,after.length>1e-6 else { throw FilmRequestError.failed }
                        continuity=min(continuity,before.normalized.dot(after.normalized))
                        joins+=1
                    }
                }
                for col in 1...5 {
                    let a=bands[1][col],z=bands[1][12-col]
                    let axis=z-a
                    guard axis.length>1e-6 else { throw FilmRequestError.failed }
                    let enamel=bands[3][12-col],tongue=bands[2][col]
                    let registration=max(a.distance(to:bands[3][col]),z.distance(to:bands[2][12-col]))
                    let order=[a,enamel,tongue,z].map { ($0-a).dot(axis.normalized) }
                    guard registration<0.0001,zip(order,order.dropFirst()).allSatisfy({ $0.0<=$0.1+0.0001 }) else {
                        print("Online mouth · shot \(shot+1) · tick \(tick) · crossed interior at column \(col) · offsets \(order) · registration \(registration)")
                        throw FilmRequestError.failed
                    }
                    contacts+=1
                    peakCavity=max(peakCavity,axis.length)
                    if col==3,tick%2==0,let beat=board.shots[shot].faceBeat,beat.smile != nil,
                       let marks=DirectorBoard.Shot.FaceBeat.landmarks(cuts[shot],peak:beat.peak),
                       tick/2==(beat.mood=="开心" ? marks.peak : marks.settle) {
                        grins[shot]=(axis.length,order[1],order[2]-order[1],bands[1][0].distance(to:bands[1][6]),tick/2)
                    }
                }
            }
            for (i,cut) in cuts.enumerated() where !cut.isEmpty {
                let last=cut.upperBound-1
                let step=board.shots[i].faceBeat?.smile==nil ? 5 : 1
                for tick in stride(from:2*cut.lowerBound,through:2*last,by:step) {
                    try Task.checkCancellation()
                    let pose=Pose(project:p,time:Double(tick)/(2*p.frameClock.rate))
                    guard pose.isVisible(layer),let face=VectorPointPose(layer:layer,pose:pose)?.canvas,
                          face.pointTopology==types else { continue }
                    visible+=1
                    let mouth:[VectorShape]
                    if embedded { mouth=Array(face.shapes[lip..<(lip+4)]) }
                    else if let bank,let cel=pose.activeSwitchChild(bank),pose.isVisible(cel),
                            let drawing=VectorPointPose(layer:cel,pose:pose)?.canvas { mouth=drawing.shapes }
                    else { continue }
                    try inspectBands(mouth,shot:i,tick:tick)
                    let painted=DirectorDrawing.Retouch.paintCoverage(.init(shapes:[face.shapes[index]]),tolerance:0)
                    if nasalPlanes {
                        let nose=face.shapes[(index+2)...(index+5)].flatMap { LiveCloth.polygon($0) }
                        guard !nose.isEmpty,nose.allSatisfy(painted) else {
                            print("Online nose · outside cheek at tick \(tick)")
                            throw FilmRequestError.failed
                        }
                        nasalSamples+=1;nasalPoints+=nose.count
                    }
                    let points=mouth.flatMap { LiveCloth.polygon($0) }
                    guard !points.isEmpty,points.allSatisfy(painted) else {
                        print("Online lips · outside posed cheek at half frame \(tick)")
                        throw FilmRequestError.failed
                    }
                    checked+=1
                    // Both lip bands meet at their two endpoints.
                    if let first=mouth.first,first.commands.count==6,
                       case .move(let a)=first.commands[0],case .cubic(_,_,let b)=first.commands[2],
                       case .cubic(_,_,let c)=face.shapes[index].commands[2],
                       case .cubic(_,_,let d)=face.shapes[index].commands[8],c.distance(to:d)>0 {
                        spans.append(Int((1000*a.distance(to:b)/c.distance(to:d)).rounded()))
                    }
                }
            }
            if board.cast.count==1,bank?.tags.contains("film-drawn-dialogue") != true {
                for i in grins.keys.sorted() {
                    guard let art=grins[i],let smile=board.shots[i].faceBeat?.smile,art.span>0 else {
                        throw FilmRequestError.failed
                    }
                    let ratio=art.opening/art.span
                    print("Online smile drawing · shot \(i+1) · \(smile.rawValue) · F\(art.frame) · opening \(art.opening) · enamel \(art.enamel) · gap \(art.gap) · ratio \(ratio)")
                    switch smile {
                    case .small: guard ratio<0.10 else { throw FilmRequestError.failed }
                    case .bright: guard ratio>0.06,art.enamel>art.gap else { throw FilmRequestError.failed }
                    case .laugh: guard ratio>0.13,art.gap>0.1 else { throw FilmRequestError.failed }
                    }
                    if let path=ProcessInfo.processInfo.environment["ANIMUSE_GLM54_PREVIEWS"],!path.isEmpty {
                        let folder=URL(fileURLWithPath:path,isDirectory:true).appendingPathComponent("smiles")
                        try FileManager.default.createDirectory(at:folder,withIntermediateDirectories:true)
                        for f in [art.frame-1,art.frame,art.frame+1] where cuts[i].contains(f) {
                            let data=try StandaloneSVG.encode(p,time:p.frameClock.seconds(f))
                            try data.write(to:folder.appendingPathComponent("frame-\(f)-\(UUID().uuidString).svg"),options:.withoutOverwriting)
                        }
                    }
                }
                if legacyRigCase(p)=="encore",
                   !grins.keys.contains(where:{ board.shots[$0].faceBeat?.smile == .laugh }) {
                    print("Online smile drawing · missing open laugh")
                    throw FilmRequestError.failed
                }
            }
            if nasalPlanes {
                guard nasalSamples==checked else { throw FilmRequestError.failed }
                print("Online nose · \(nasalSamples) poses · \(nasalPoints) surface samples inside cheek")
            }
            if visible>0,checked==0 {
                print("Online lips · no active drawing for visible head")
                throw FilmRequestError.failed
            }
            if let lo=spans.min(),let hi=spans.max() {
                if contacts>0 { print("Online mouth · \(contacts) matched bands · maximum opening \(peakCavity)") }
                if joins>0 {
                    print("Online lip tangents · \(joins) joins · minimum dot \(continuity)")
                    guard continuity>0.999 else { throw FilmRequestError.failed }
                }
                print("Online lips · \(spans.count) poses inside · span per 1000 cheek \(lo)...\(hi) · embedded \(embedded)")
            }
        }
    }

    // Check the deformed ink, including turns and cuts that swap views.
    // A shared pivot alone cannot catch a gap between the painted panels.
    // Sample the assembled pose on both sides of a switch. Count actual
    // drawings, not switch indices. A misplaced parent can expose two heads.
    static func inspectGlances(_ p:Project,board:DirectorBoard,cuts:[Range<Int>]) throws {
        guard board.shots.contains(where:{ $0.moves.contains("回望") }) else { return }
        guard let bank=p.layers.first(where:{ $0.tags.contains("director:glance") }) else {
            print("Online glance · retained original performance")
            return
        }
        let cels=bank.childIDs.compactMap { p.layer($0) },clock=p.frameClock
        guard let source=p.layers.first(where:{ $0.tags.contains("director:body:头") }),
              let coat=p.layers.first(where:{ $0.tags.contains("director:body:躯干") }),
              let collar=p.layers.first(where:{ $0.name.hasSuffix(" · 衣领") }) else { throw FilmRequestError.failed }
        let arms=p.layers.filter { $0.tags.contains("director:body:近臂") || $0.tags.contains("director:body:远臂") }
        for (i,cut) in cuts.enumerated() where !cut.isEmpty {
            let start=cut.lowerBound,end=cut.upperBound-1
            guard bank.anim.opacity.value(at:clock.seconds(start))>0 else { continue }
            var seen=Set<UUID>(),samples=[Int](),offsets=[Double](),gap=0.0,peak=0.0
            let push=source.tags.contains("director:portrait-push:\(i+1)")
            var gaze=[Double](),height=0.0,firstShoulder:Int?
            for tick in max(0,start*2-1)...min(2*end+2,2*((cuts.last?.upperBound ?? 1)-1)) {
                let t=Double(tick)/(2*clock.rate),pose=Pose(project:p,time:t)
                let visible=([source]+cels).filter { pose.isVisible($0) }
                guard visible.count==1,let head=visible.first else {
                    print("Online glance · \(visible.count) drawings at \(Double(tick)/2)")
                    throw FilmRequestError.failed
                }
                if tick<start*2 || tick>2*end { continue }
                guard pose.activeSwitchChild(bank)?.id==head.id,
                      let skull=pose.layerTransform[head.id],let torso=pose.layerTransform[coat.id],
                      let band=pose.layerTransform[collar.id] else { throw FilmRequestError.failed }
                let seat=torso.apply(source.pivot)
                gap=max(gap,skull.apply(head.pivot).distance(to:seat),band.apply(source.pivot).distance(to:seat))
                for arm in arms {
                    guard let joint=p.bone(arm.boundBoneIDs.first),let m=pose.layerTransform[arm.id] else { throw FilmRequestError.failed }
                    gap=max(gap,m.apply(pose.boneHead(joint)).distance(to:torso.apply(arm.pivot)))
                }
                peak=max(peak,abs(coat.anim.rotation.value(at:t)))
                if firstShoulder==nil,peak>0.01 { firstShoulder=tick }
                if push {
                    guard let bounds=EvaluatedFraming.bounds(head.id,pose:pose),
                          DirectorStage.ensembleFits(bounds,centre:pose.camera.center,zoom:pose.camera.zoom,
                            width:p.canvasWidth,height:p.canvasHeight,safeFraction:0.96) else { throw FilmRequestError.failed }
                    height=max(height,bounds.height*pose.camera.zoom)
                }
                if tick%2==0,tick<=2*(start+3),let art=VectorPointPose(layer:head,pose:pose)?.local {
                    let shifts=art.shapes.indices.compactMap { j -> Double? in
                        let pattern=art.shapes[j].gradient?.stops?.map(\.offset)
                        guard j+1<art.shapes.count,pattern==DirectorPortrait.archedLid || pattern==DirectorPortrait.classicLid
                        else { return nil }
                        let lid=Rect.bounding(points:LiveCloth.polygon(art.shapes[j]))
                        let iris=Rect.bounding(points:LiveCloth.polygon(art.shapes[j+1]))
                        guard lid.width>0.01,lid.height>0.1 else { return nil }
                        return (iris.center.x-lid.center.x)/lid.width
                    }
                    if !shifts.isEmpty { gaze.append(shifts.reduce(0,+)/Double(shifts.count)) }
                }
                if tick%2==0,seen.insert(head.id).inserted {
                    guard let ink=VectorPointPose(layer:head,pose:pose)?.canvas else { throw FilmRequestError.failed }
                    let eyes=ink.shapes.filter { shape in
                        let offsets=shape.gradient?.stops?.map(\.offset)
                        return offsets==DirectorPortrait.archedLid || offsets==DirectorPortrait.classicLid
                    }
                    let x=eyes.map { skull.inverted.apply(VectorArt(shapes:[$0]).bounds.center).x-head.pivot.x }
                    guard !x.isEmpty else { throw FilmRequestError.failed }
                    offsets.append(x.reduce(0,+)/Double(x.count))
                    samples.append(tick/2)
                }
            }
            let sequence=offsets.map { String(format:"%.2f",$0) }.joined(separator:"/")
            let lead=gaze.map { String(format:"%.3f",$0) }.joined(separator:"/")
            print("Online glance lead · shot \(i+1) · irises \(lead) · shoulder \(Double(firstShoulder ?? -1)/2) · push \(Int(height)) px")
            print("Online glance · shot \(i+1) · frames \(samples) · eye centre \(sequence) · jacket \(peak)° · gap \(gap) px")
            if let path=ProcessInfo.processInfo.environment["ANIMUSE_GLM54_PREVIEWS"],!path.isEmpty {
                let folder=URL(fileURLWithPath:path,isDirectory:true).appendingPathComponent("turn")
                try FileManager.default.createDirectory(at:folder,withIntermediateDirectories:true)
                for f in Set(samples+[min(end,start+3),(start+end)/2,end]).sorted() {
                    let data=try StandaloneSVG.encode(p,time:clock.seconds(f))
                    try data.write(to:folder.appendingPathComponent("frame-\(f)-\(UUID().uuidString).svg"),options:.withoutOverwriting)
                }
            }
            guard gap<0.10 else { throw FilmRequestError.failed }
            if board.shots[i].moves.contains("回望") {
                guard seen.count>=3,peak>0.2,(offsets.min() ?? 0) < -1,(offsets.max() ?? 0)>1 else {
                    throw FilmRequestError.failed
                }
            }
        }
    }

    // Check the painted armholes after the shoulder correction and
    // limb skinning. A matching rig socket can still leave a gap.
    static func inspectShoulders(_ p:Project,cuts:[Range<Int>]) throws {
        for root in p.layers where root.kind == .group && root.tags.contains(DirectorFigure.Wave.tag) {
            let parts=p.layers.filter { $0.parentID==root.id }
            func part(_ label:String) -> Layer? { parts.first { $0.tags.contains("director:body:"+label) } }
            guard let body=part("躯干"),let near=part("近臂"),let far=part("远臂"),
                  let leg=part("近腿"),let other=part("远腿") else { throw FilmRequestError.failed }
            // Compare the painted dye, not the outline or boot. Profile
            // views may turn the far leg away from the key, but neither
            // leg can be filled with the deep occlusion ink.
            guard let front=leg.art?.shapes,let rear=other.art?.shapes,
                  front.count>=3,rear.count>=3 else { throw FilmRequestError.failed }
            func distance(_ a:VectorShape,_ b:VectorShape) -> Int {
                let x=HexColor.parse(a.fillHex),y=HexColor.parse(b.fillHex)
                return Int((255*max(abs(x.r-y.r),abs(x.g-y.g),abs(x.b-y.b))).rounded())
            }
            let dye=distance(front[1],rear[1]),fold=distance(front[1],front[2])
            print("Online trousers · base delta \(dye) · fold delta \(fold) / 255")
            guard dye<=32 else { throw FilmRequestError.failed }
            let sockets=abs(near.pivot.x-far.pivot.x)
            // In the rounded draft, three consecutive cubics take
            // the cap from the armpit across the shoulder to the
            // outer edge. Check both silhouettes after mirroring.
            var outlines=0
            for (arm,mate) in [(near,far),(far,near)] {
                guard let path=arm.art?.shapes.first?.commands,path.count>=4,
                      case .move(let inside)=path[0],case .cubic=path[1],
                      case .cubic=path[2],case .cubic(_,_,let outside)=path[3] else { continue }
                let width=(outside.x-inside.x)*(arm.pivot.x-mate.pivot.x)
                guard width>0 else {
                    print("Online reversed sleeve · near \(arm.id==near.id)")
                    throw FilmRequestError.failed
                }
                outlines+=1
            }
            guard outlines==0 || outlines==2 else { throw FilmRequestError.failed }
            if outlines>0 { print("Online sleeve heads · \(outlines) outward arcs") }
            // The throat is drafted at x=0. A glance or expression may
            // move the portrait into a nested group, away from the limbs.
            let shift=root.pivot.x-(leg.pivot.x+other.pivot.x)/2
            let slope=near.pivot.y-far.pivot.y
            var pairs=0,least=Int.max
            for cut in cuts where !cut.isEmpty {
                for f in Set((0...8).map { cut.lowerBound+($0*(cut.count-1)+4)/8 }).sorted() {
                    try Task.checkCancellation()
                    let pose=Pose(project:p,time:p.frameClock.seconds(f))
                    guard pose.isVisible(body) else { continue }
                    guard let coat=VectorPointPose(layer:body,pose:pose)?.canvas.shapes.first else {
                        throw FilmRequestError.failed
                    }
                    let jacket=DirectorDrawing.Retouch.paintCoverage(.init(shapes:[coat]),tolerance:0)
                    for arm in [near,far] {
                        guard pose.isVisible(arm),let first=p.bone(arm.boundBoneIDs.first),
                              let place=pose.layerTransform[arm.id],
                              let cap=VectorPointPose(layer:arm,pose:pose)?.canvas.shapes.first else {
                            throw FilmRequestError.failed
                        }
                        let sleeve=DirectorDrawing.Retouch.paintCoverage(.init(shapes:[cap]),tolerance:0)
                        let socket=place.apply(pose.boneHead(first))
                        let unit=socket.distance(to:place.apply(pose.boneTail(first)))*0.05
                        var hits=0
                        for u in -3...3 {
                            for v in -3...3 {
                                let q=socket+Vec2(Double(u),Double(v))*unit
                                if sleeve(q) && jacket(q) { hits+=1 }
                            }
                        }
                        guard hits>0 else {
                            print("Online shoulder gap · frame \(f) · near \(arm.id==near.id)")
                            throw FilmRequestError.failed
                        }
                        pairs+=1
                        least=min(least,hits)
                    }
                }
            }
            if pairs>0 {
                print("Online shoulders · span \(sockets) · slope \(slope) · throat to hips \(shift) · \(pairs) caps · minimum overlap \(least)/49")
            }
        }
    }

    static func inspectGarments(_ p:Project,cuts:[Range<Int>]) throws {
        for torso in p.layers where torso.tags.contains("director:body:躯干") {
            let parts=p.layers.filter { $0.parentID==torso.parentID }
            guard let collar=parts.first(where:{ $0.name.hasSuffix(" · 衣领") }),
                  let waist=parts.first(where:{ $0.name.hasSuffix(" · 腰封") }) else { continue }
            var samples=0,neck=Int.max,belt=Int.max
            for cut in cuts where !cut.isEmpty {
                for frame in Set((0...4).map { cut.lowerBound+$0*(cut.count-1)/4 }).sorted() {
                    try Task.checkCancellation()
                    let pose=Pose(project:p,time:p.frameClock.seconds(frame))
                    guard pose.isVisible(torso) else { continue }
                    guard let body=VectorPointPose(layer:torso,pose:pose)?.canvas else { throw FilmRequestError.failed }
                    let inside=DirectorDrawing.Retouch.paintCoverage(.init(shapes:Array(body.shapes.prefix(2))),tolerance:0)
                    func overlap(_ layer:Layer) throws -> Int {
                        guard pose.isVisible(layer),let art=VectorPointPose(layer:layer,pose:pose)?.canvas else {
                            throw FilmRequestError.failed
                        }
                        let box=art.bounds,painted=DirectorDrawing.Retouch.paintCoverage(art,tolerance:0)
                        var hits=0
                        for y in 0..<9 {
                            for x in 0..<13 {
                                let point=Vec2(box.minX+(Double(x)+0.5)*box.width/13,
                                               box.minY+(Double(y)+0.5)*box.height/9)
                                if painted(point) && inside(point) { hits+=1 }
                            }
                        }
                        guard hits>0 else {
                            print("Online outfit gap · \(layer.name) · frame \(frame)")
                            throw FilmRequestError.failed
                        }
                        return hits
                    }
                    neck=min(neck,try overlap(collar))
                    belt=min(belt,try overlap(waist))
                    samples+=1
                }
            }
            if samples>0 {
                print("Online outfit fit · \(samples) poses · minimum overlaps \(neck) collar · \(belt) waist")
            }
        }
    }

    // Integrate tip travel from the posed contours, including subframes.
    // Endpoints alone cannot distinguish a full revolution from a hold.
    static func inspectDialMotion(_ p:Project,cuts:[Range<Int>],places:[String],sets:[String:DirectorScenery]) throws {
        let story=legacyRigCase(p)
        var changes=[Int]()
        for (place,set) in sets {
            guard let item=set.pieces.first(where:{ $0.name==set.landmark }),
                  let path=item.lights?.first(where:{ $0.field == .dial })?.path else { continue }
            let events=item.ticks ?? []
            let bytes=try JSONEncoder().encode(set)
            let saved=try JSONDecoder().decode(DirectorScenery.self,from:bytes)
            guard saved.pieces.first(where:{ $0.name==item.name })?.ticks==item.ticks,
                  let plate=p.layers.first(where:{ $0.name==place+" · "+item.name }),
                  let base=plate.art,base.shapes.indices.contains(path),
                  plate.tags.contains("film-dial-motion") == !events.isEmpty else { throw FilmRequestError.failed }
            let centre=Rect.bounding(points:LiveCloth.polygon(base.shapes[path])).center
            let types=base.pointTopology,indices=types.indices.filter { types[$0]=="MLLQLLQLZ" }
            guard indices.count==2 else { throw FilmRequestError.failed }
            func read(_ art:VectorArt) throws -> [Vec2] {
                guard art.shapes.count==types.count else { throw FilmRequestError.failed }
                return try indices.map { i in
                    guard art.shapes[i].commands.count>4,let end=art.shapes[i].commands[4].endPoint else {
                        throw FilmRequestError.failed
                    }
                    return end-centre
                }
            }
            let rest=try read(base),clock=p.frameClock
            var total=0,previous=rest
            let keys=plate.pointAnimation?.keys ?? []
            let points=PointEditing.points(in:base)
            let fixed=points.indices.filter { i in
                let shape=points[i].ref.shape
                return !indices.contains(shape) && !(plate.tags.contains("film-weather:clockGlass") && (6...7).contains(shape))
            }
            for key in keys {
                guard key.positions.count==points.count,fixed.allSatisfy({ points[$0].position==key.positions[$0] })
                else { throw FilmRequestError.failed }
            }
            let local=places.indices.filter { places[$0]==place }
            for (j,i) in local.enumerated() {
                let cut=cuts[i],delta=events.first { $0.shot==j+1 }?.minutes ?? 0
                let first=clock.seconds(cut.lowerBound),last=clock.seconds(cut.upperBound-1)
                let times=Set([first,last]+keys.map(\.time).filter { $0>=first && $0<=last }).sorted()
                var sample=times
                for (a,b) in zip(times,times.dropFirst()) { sample.append((a+b)/2) }
                var travel=[0.0,0.0],radial=0.0,peak=0.0,hit=first,active=0
                for t in sample.sorted() {
                    try Task.checkCancellation()
                    let pose=Pose(project:p,time:t)
                    guard pose.isVisible(plate),let art=VectorPointPose(layer:plate,pose:pose)?.local else {
                        throw FilmRequestError.failed
                    }
                    let now=try read(art)
                    for n in 0..<2 {
                        let a=previous[n],b=now[n]
                        let step=atan2(a.x*b.y-a.y*b.x,a.dot(b))*180/Double.pi
                        if n==1,abs(step)>0.0001 { active+=1 }
                        travel[n]+=step
                        radial=max(radial,abs(b.length/rest[n].length-1))
                        if t==first || delta==0 { guard abs(step)<0.00001 else { throw FilmRequestError.failed } }
                    }
                    if abs(travel[1])>peak { peak=abs(travel[1]);hit=t }
                    previous=now
                }
                guard abs(travel[0]-Double(delta)*0.5)<0.0001,abs(travel[1]-Double(delta)*6)<0.0001,
                      radial<0.003 else {
                    print("Online dial error · shot \(i+1) · travel \(travel) · radius drift \(radial)")
                    throw FilmRequestError.failed
                }
                if delta==0 { continue }
                changes.append(delta)
                total+=delta
                let f=Int((hit*clock.rate).rounded())
                print("Online dial motion · shot \(i+1) · \(cut) · hour \(travel[0]) · minute \(travel[1]) · peak \(peak) at \(f) · radius drift \(radial) · moving \(active)")
                guard active>=2 else { throw FilmRequestError.failed }
                if let path=ProcessInfo.processInfo.environment["ANIMUSE_GLM54_PREVIEWS"],!path.isEmpty {
                    let folder=URL(fileURLWithPath:path,isDirectory:true).appendingPathComponent("dial")
                    try FileManager.default.createDirectory(at:folder,withIntermediateDirectories:true)
                    let frames=[cut.lowerBound,max(cut.lowerBound,f-2),f,min(f+2,cut.upperBound-1),cut.upperBound-1]
                    for frame in Set(frames).sorted() {
                        let data=try StandaloneSVG.encode(p,time:clock.seconds(frame))
                        try data.write(to:folder.appendingPathComponent("frame-\(frame)-\(UUID().uuidString).svg"),options:.withoutOverwriting)
                    }
                }
            }
            print("Online dial continuity · \(local.count) shots · \(total) minutes · sky \(plate.tags.contains("film-weather:clockGlass"))")
        }
        let expected:[String:[Int]]=["clockwork":[1],"rewind":[-2],"minutehand":[],"clockglass":[]]
        if let story,let motion=expected[story],changes != motion {
            print("Online dial story mismatch · \(changes)")
            throw FilmRequestError.failed
        }
    }

    // Check the registered drawing after storage, and the actual plate on
    // the project clock. An insert or a cut between two long shots must not
    // restart a journey. Frame numbering here is independent of the board.
    static func inspectTransit(_ p:Project,set:DirectorScenery,place:String,
                               places:[String],cuts:[Range<Int>]) throws {
        let items=set.pieces.filter { $0.transit != nil }
        guard !items.isEmpty else { return }
        let shots=places.indices.filter { places[$0]==place }.map { cuts[$0] }
        let data=try JSONEncoder().encode(set)
        let saved=try JSONDecoder().decode(DirectorScenery.self,from:data)
        try saved.checkSetCues(shots:shots.count)
        let native=try saved.layers()
        var previews=Set<Int>()
        for item in items {
            guard let lane=item.transit,
                  let plate=p.layers.first(where:{ $0.name==place+" · "+item.name }),
                  plate.tags.contains("film-transit:"+lane.kind.rawValue),
                  let base=plate.art,let opened=native.first(where:{ $0.name==item.name })?.art,
                  saved.pieces.first(where:{ $0.name==item.name })?.transit==lane,
                  opened.shapes.map(\.commands)==base.shapes.map(\.commands),
                  base.shapes.count==item.paths.count,base.shapes.count>=20 else { throw FilmRequestError.failed }
            print("Online transit · \(lane.kind.rawValue) · \(base.shapes.count) paths · contact \(lane.contact) · reopened")
            let ground=Double(lane.contact)
            if lane.kind == .tracks {
                // computeBounds adds a rendering margin on every side.
                // Compare ink contours at the wheel contact instead.
                let head=base.shapes.map { Rect.bounding(points:LiveCloth.polygon($0)) }
                guard head.contains(where:{ $0.width>1920 && $0.minY==ground && $0.height==3 }) else {
                    throw FilmRequestError.failed
                }
                continue
            }
            if lane.kind == .train {
                guard let rails=items.first(where:{ $0.transit?.kind == .tracks }),
                      rails.transit?.contact==lane.contact,
                      let road=p.layers.first(where:{ $0.name==place+" · "+rails.name }),
                      road.order<plate.order else { throw FilmRequestError.failed }
                for i in stride(from:0,to:8,by:2) {
                    let wheel=Rect.bounding(points:LiveCloth.polygon(base.shapes[i]))
                    guard abs(wheel.maxY-ground)<0.01 else { throw FilmRequestError.failed }
                }
            }
            guard let first=shots.first?.lowerBound,let limit=shots.last?.upperBound,limit>first else {
                throw FilmRequestError.failed
            }
            var minY=0.0,maxY=0.0
            for frame in shots.joined() {
                let time=p.frameClock.seconds(frame)
                let rise=plate.anim.y.value(at:time)
                minY=min(minY,rise);maxY=max(maxY,rise)
                guard abs(rise)<=(lane.kind == .ferry ? 2.51 : 0.001) else { throw FilmRequestError.failed }
            }
            print("Online transit lift · \(lane.kind.rawValue) · \(maxY-minY) px")
            guard let journey=lane.travel else {
                guard plate.anim.x.keys.allSatisfy({ abs($0.value)<0.01 }) else { throw FilmRequestError.failed }
                previews.insert(first)
                continue
            }
            let start=shots[journey.first-1].lowerBound
            let last=shots[(journey.last ?? journey.first)-1].upperBound-1
            let sign=journey.direction == .right ? 1.0 : -1.0
            func offset(_ f:Int) -> Double { plate.anim.x.value(at:p.frameClock.seconds(f)) }
            let a=offset(start),b=offset(last)
            var prior=a,step=0.0
            for f in first..<limit {
                let now=offset(f)
                guard sign*(now-prior)>=(-0.001),f>=start || abs(now-a)<0.001,
                      f<=last || abs(now-b)<0.001 else { throw FilmRequestError.failed }
                step=max(step,abs(now-prior));prior=now
            }
            func outside(_ dx:Double) -> Bool { base.bounds.minX+dx>=2219 || base.bounds.maxX+dx<=(-299) }
            guard (journey.action == .depart ? abs(a)<0.001 : outside(a)),
                  (journey.action == .arrive ? abs(b)<0.001 : outside(b)),
                  sign*(b-a)>100,step<abs(b-a)*0.45 else { throw FilmRequestError.failed }
            if lane.kind == .train,let keys=plate.pointAnimation,plate.tags.contains("film-transit-glass") {
                guard let panes=item.lights?.last(where:{ $0.field == .glass })?.path else { throw FilmRequestError.failed }
                let refs=PointEditing.points(in:base)
                let windows=refs.filter { $0.ref.shape==panes }.map(\.position)
                let shine=refs.indices.filter { refs[$0].ref.shape==panes+1 }
                guard windows.count==35,shine.count==35,let origin=keys.keys.first else { throw FilmRequestError.failed }
                var shift=0.0
                for key in keys.keys {
                    for j in 0..<30 {
                        let index=shine[j],bay=j/5
                        let bounds=Rect.bounding(points:Array(windows[5*bay..<(5*bay+4)]))
                        let at=key.positions[index]
                        guard at.x>=bounds.minX,at.x<=bounds.maxX,at.y>=bounds.minY,at.y<=bounds.maxY else {
                            throw FilmRequestError.failed
                        }
                        shift=max(shift,abs(at.x-origin.positions[index].x))
                    }
                    for j in 0..<5 where key.positions[shine[30+j]] != key.positions[shine[(4-j)*5]] {
                        throw FilmRequestError.failed
                    }
                }
                print("Online rail glass · \(keys.keys.count) poses · six bays · shift \(shift)")
                guard shift>1 else { throw FilmRequestError.failed }
            }
            if lane.kind == .ferry,let foam=p.layers.first(where:{
                $0.name==place+" · 航迹 · "+item.name && $0.tags.contains("film-transit-wake")
            }),let keys=foam.pointAnimation,let art=foam.art {
                try keys.validate(for:art)
                guard foam.order<plate.order,let first=keys.keys.first,let tail=keys.keys.last,
                      first.time==p.frameClock.seconds(start),art.shapes.count==20 else { throw FilmRequestError.failed }
                func front(_ points:[Vec2]) -> Double {
                    stride(from:0,to:points.count,by:8).map { points[$0].distance(to:points[$0+3]) }.max() ?? 0
                }
                let peak=keys.keys.map { front($0.positions) }.max() ?? 0
                let after=keys.keys.filter { $0.time>p.frameClock.seconds(last) && front($0.positions)>1 }
                print("Online ferry wake · \(keys.keys.count) poses · peak \(peak) · \(after.count) trailing · final \(front(tail.positions))")
                guard peak>1,front(first.positions)<0.001 else { throw FilmRequestError.failed }
                if tail.time>=p.frameClock.seconds(last)+1.75 {
                    guard front(tail.positions)<0.001 else { throw FilmRequestError.failed }
                }
                if last+10<limit { previews.insert(last+10) }
            }
            var shown=0
            let frames=Set((0...8).map { start+($0*(last-start)+4)/8 })
            for f in frames.sorted() {
                let pose=Pose(project:p,time:p.frameClock.seconds(f))
                guard let ink=VectorPointPose(layer:plate,pose:pose)?.canvas,
                      abs(ink.bounds.minX-base.bounds.minX-offset(f))<0.01,
                      abs(ink.bounds.width-base.bounds.width)<0.01 else { throw FilmRequestError.failed }
                if ink.bounds.maxX>0,ink.bounds.minX<1920 { shown+=1 }
                previews.insert(f)
            }
            print("Online journey · \(lane.kind.rawValue) · \(journey.action.rawValue) \(journey.direction.rawValue) · \(start)...\(last) · x \(a) to \(b) · peak step \(step) · on stage \(shown)")
            guard shown>0 else { throw FilmRequestError.failed }
        }
        if let path=ProcessInfo.processInfo.environment["ANIMUSE_GLM54_PREVIEWS"],!path.isEmpty,!previews.isEmpty {
            let folder=URL(fileURLWithPath:path,isDirectory:true).appendingPathComponent("transit")
            try FileManager.default.createDirectory(at:folder,withIntermediateDirectories:true)
            for f in previews.sorted() {
                let data=try StandaloneSVG.encode(p,time:p.frameClock.seconds(f))
                try data.write(to:folder.appendingPathComponent("frame-\(f)-\(UUID().uuidString).svg"),options:.withoutOverwriting)
            }
        }
    }

    /// Check the final two actors in camera space. The director may
    /// choose shot/reverse shot, and a new angle may hide a base rig.
    /// Read the posed skull and iris paths instead of trusting end marks.
    static func inspectPartners(_ project:Project,board:DirectorBoard,cuts:[Range<Int>]) throws {
        guard board.cast.count==2,board.shots.count==cuts.count else { return }
        let actors=board.cast.map { role in
            project.layers.filter {
                $0.tags.contains("director:body:头") && $0.name.hasPrefix(role.name+" · ")
            }
        }
        let half=Vec2(project.canvasWidth/2,project.canvasHeight/2)
        let viewport=Rect(minX:0,minY:0,maxX:project.canvasWidth,maxY:project.canvasHeight)
        struct Face {
            let position:Vec2
            let onScreen:Bool
            let shift:Double?
            let width:Double
        }
        var shared=0,observed=Set<Int>(),toward=0,samples=0,singles=0
        var noses=[0,0],inside=0
        var details=0
        var seen=Set<Int>(),minimum=Double.infinity
        for i in cuts.indices {
            let shot=board.shots[i],cut=cuts[i]
            guard !cut.isEmpty else { throw FilmRequestError.failed }
            let expression=shot.faceBeat
            let direct=board.issuedExpressions==true
            let subjectActor=direct ? shot.inkFocus : expression?.actor
            let response=expression.flatMap { DirectorBoard.Shot.FaceBeat.landmarks(cut,peak:$0.peak) }
            let f=response?.peak ?? (cut.lowerBound+cut.upperBound)/2
            let frames=Set([cut.lowerBound,f,(cut.lowerBound+cut.upperBound)/2,cut.upperBound-1])
            let lens=DirectorBoard.DetailLens(rawValue:shot.lens)
            if lens == .face || lens == .eyes {
                guard let actor=subjectActor,actors.indices.contains(actor),
                      DirectorBoard.focusIndex(shot,count:2)==actor else { throw FilmRequestError.failed }
                let tag="director:detail:\(i+1):"+shot.lens
                guard !actors[1-actor].contains(where:{ $0.tags.contains(tag) }) else { throw FilmRequestError.failed }
                if actors[actor].contains(where:{ $0.tags.contains(tag) }) { details+=1 }
                print("Online pair close · shot \(i+1) · actor \(actor) · \(shot.lens) · F\(f) · measured \(actors[actor].contains { $0.tags.contains(tag) })")
            }
            let tag="director:single:\(i+1)"
            let solo=actors.indices.filter { k in actors[k].contains { $0.tags.contains(tag) } }
            if let actor=solo.first {
                guard solo.count==1,DirectorBoard.focusIndex(shot,count:2)==actor,
                      lens==nil,["主角","对手"].contains(shot.lens) else { throw FilmRequestError.failed }
                singles+=1
            }
            for frame in frames.sorted() {
                try Task.checkCancellation()
                let t=project.frameClock.seconds(frame),pose=Pose(project:project,time:t)
                func face(_ index:Int) throws -> Face? {
                    guard let head=actors[index].first(where:{ pose.isVisible($0) }),
                          let source=head.art,let art=head.vectorArt(at:t,samplingPaint:false),
                          var matrix=pose.layerTransform[head.id] else { return nil }
                    if let bone=head.boundBoneIDs.first {
                        matrix=matrix * pose.skinMatrix(forBone:bone) * (head.rigidBindOffset ?? .identity)
                    }
                    func screen(_ p:Vec2) -> Vec2 {
                        half+(matrix.apply(p)-pose.camera.center)*pose.camera.zoom
                    }
                    let sockets=direct ? [] : source.shapes.indices.filter {
                        source.shapes[$0].gradient?.stops?.map(\.offset)==DirectorPortrait.archedLid
                    }
                    var eyes=[Vec2](),offsets=[Double]()
                    for slot in sockets where art.shapes.indices.contains(slot+1) && source.shapes.indices.contains(slot+1) {
                        func box(_ drawing:VectorArt,_ k:Int) -> Rect {
                            Rect.bounding(points:LiveCloth.polygon(drawing.shapes[k]))
                        }
                        let rest=box(source,slot),now=box(art,slot)
                        eyes.append(screen(now.center))
                        guard now.height>rest.height*0.48 else { continue }
                        let iris=box(art,slot+1).center,base=box(source,slot+1).center
                        let dx=(iris.x-now.center.x)-(base.x-rest.center.x)
                        let projected=screen(now.center+Vec2(dx,0))-screen(now.center)
                        offsets.append(projected.x)
                    }
                    if direct {
                        for tag in head.tags where tag.hasPrefix("director:ink-eye:") {
                            let pair=tag.split(separator:":").suffix(2).compactMap { Int($0) }
                            guard pair.count==2,pair[0]>=0,DirectorPart.EyeGroup.eyeCounts.contains(pair[1]),
                                  pair[0]<=art.shapes.count-pair[1] else { throw FilmRequestError.failed }
                            let aperture=LiveCloth.polygon(art.shapes[pair[0]])
                            guard !aperture.isEmpty else { throw FilmRequestError.failed }
                            eyes.append(screen(Rect.bounding(points:aperture).center))
                        }
                        if lens == .eyes,subjectActor==index,eyes.isEmpty { throw FilmRequestError.failed }
                    } else if let nose=art.shapes.indices.first(where:{ j in
                        j>=2 && j+3<art.shapes.count && art.shapes[j].gradient?.stops?.map(\.offset)==[0,0.40,0.92,1] &&
                        art.shapes[j+1].gradient?.stops?.map(\.offset)==[0,0.52,0.83,1]
                    }) {
                        let skin=DirectorDrawing.Retouch.paintCoverage(.init(shapes:[art.shapes[nose-2]]),tolerance:0)
                        let points=art.shapes[nose...nose+3].flatMap { LiveCloth.polygon($0) }
                        guard !points.isEmpty,points.allSatisfy(skin) else { throw FilmRequestError.failed }
                        noses[index]+=1
                        inside+=points.count
                    }
                    let position=eyes.isEmpty ? screen(art.bounds.center) : eyes.reduce(Vec2.zero,+)/Double(eyes.count)
                    let shift=offsets.isEmpty ? nil : offsets.reduce(0,+)/Double(offsets.count)
                    let r=art.bounds
                    let span=screen(Vec2(r.minX,r.center.y)).distance(to:screen(Vec2(r.maxX,r.center.y)))
                    return Face(position:position,onScreen:viewport.contains(position),shift:shift,width:span)
                }
                let pair=try [face(0),face(1)]
                if let actor=solo.first {
                    guard let subject=pair[actor],let listener=pair[1-actor],subject.onScreen,!listener.onScreen,
                          subject.width>145 else { throw FilmRequestError.failed }
                    let lead=(half.x-subject.position.x)*(listener.position.x>subject.position.x ? 1 : -1)
                    guard lead>0 else { throw FilmRequestError.failed }
                    if frame==f {
                        print("Online single · \(i+1) · actor \(actor) · F\(frame) · head \(Int(subject.width)) px · nose room \(Int(lead)) px")
                    }
                }
                if lens == .face || lens == .eyes,let actor=subjectActor,
                   actors[actor].contains(where:{ $0.tags.contains("director:detail:\(i+1):"+shot.lens) }) {
                    guard let subject=pair[actor],subject.onScreen,subject.width>300,
                          pair[1-actor]?.onScreen != true else { throw FilmRequestError.failed }
                }
                for index in pair.indices where pair[index]?.onScreen==true { seen.insert(index) }
                guard let a=pair[0],let b=pair[1] else { continue }
                let distance=b.position.x-a.position.x
                guard distance.isFinite,a.width.isFinite,b.width.isFinite else { throw FilmRequestError.failed }
                if a.onScreen && b.onScreen {
                    observed.insert(i)
                    shared+=1
                    minimum=min(minimum,abs(distance))
                }
                if frame==f {
                    print("Online two shot · \(i+1) · F\(f) · x \(Int(a.position.x.rounded()))/\(Int(b.position.x.rounded())) · head widths \(Int(a.width.rounded()))/\(Int(b.width.rounded()))")
                }
                if frame==f,let beat=expression,let other=beat.toward,other != beat.actor,
                   pair.indices.contains(beat.actor),pair.indices.contains(other),
                   let from=pair[beat.actor],let to=pair[other],let shift=from.shift,from.onScreen {
                    samples+=1
                    let signed=(to.position.x>from.position.x ? shift : -shift)
                    if signed>0 { toward+=1 }
                    print("Online partner · \(i+1) · \(beat.actor) to \(other) · projected iris change \(signed) px")
                }
            }
        }
        let separation=minimum.isFinite ? Int(minimum.rounded()) : 0
        if inside>0 { print("Online nose pair · \(noses) poses · \(inside) samples inside cheek") }
        print("Online pair · \(seen.count) visible actors · \(observed.count) shots together · \(shared) joint samples · smallest spacing \(separation) px · gaze \(toward)/\(samples) · measured \(details) · singles \(singles)")
        if ProcessInfo.processInfo.environment["ANIMUSE_GLM54_STORY"]=="reunion" {
            guard seen.count==2,shared>0,separation>0 else { throw FilmRequestError.failed }
        }
    }

    static func inspectAccessories(_ p:Project) throws {
        let required=legacyRigCase(p)
        let active=p.layers.filter { $0.tags.contains(where:{ $0.hasPrefix("director:neckwear:") }) }
        var found=Set<String>()
        for layer in active {
            guard let tag=layer.tags.first(where:{ $0.hasPrefix("director:neckwear:") }),
                  let art=layer.art,let parent=p.layer(layer.parentID) else { throw FilmRequestError.failed }
            let items=tag.split(separator:":")
            guard items.count==4,let kind=DirectorFigure.Garment.Neckwear.Kind(rawValue:String(items[2])),
                  let start=Int(items[3]),art.shapes.indices.contains(start),start>0,
                  art.shapes.count-start<=16 else { throw FilmRequestError.failed }
            let fabric=VectorArt(shapes:Array(art.shapes[start...]))
            let box=fabric.bounds
            let collar=VectorArt(shapes:Array(art.shapes[..<start]))
            let inside=DirectorDrawing.Retouch.paintCoverage(collar,tolerance:0.2)
            let touches=fabric.shapes.flatMap(LiveCloth.polygon).filter(inside).count
            let count=Set(fabric.shapes.map(\.fillHex)).count
            print("Online collar · \(kind.rawValue) · \(fabric.shapes.count) paths · \(count) swatches · \(touches) overlaps · \(Int(box.width))×\(Int(box.height)) · wind \(layer.tags.contains(DirectorStage.windNeckTag))")
            guard parent.kind == .group,!box.isEmpty,touches>=2,count>=3 else { throw FilmRequestError.failed }
            found.insert(kind.rawValue)
        }
        if required=="reunion" && !found.contains("kerchief") || required=="usher" && !found.contains("tie") ||
           required=="evergreen" && !found.contains("scarf") {
            print("Online missing costume detail")
            throw FilmRequestError.failed
        }
    }

    /// Check all five contour groups in the final hand. The resting
    /// pose may curl the pads, never translate a cuff or a sleeve.
    static func inspectRelaxedHands(_ p:Project) throws {
        var hands=0,checks=0,retained=0
        var least=Double.infinity,most=0.0
        for arm in p.layers where arm.tags.contains("director:relaxed-fingers") {
            guard let ink=arm.art,arm.boundBoneIDs.count==3,
                  let track=arm.pointAnimation,let key=track.keys.first,
                  track.keys.count==1,key.hold,let after=track.positions(at:p.duration),
                  key.positions==after else { throw FilmRequestError.failed }
            let slots=ink.shapes.indices.filter { ink.shapes[$0].pointRig != nil }
            let points=PointEditing.points(in:ink)
            guard slots.count==15,slots==Array(ink.shapes.indices.suffix(15)),
                  points.count==after.count else { throw FilmRequestError.failed }
            var delta=[Double](repeating:0,count:5)
            for (index,point) in points.enumerated() {
                let gap=point.position.distance(to:after[index])
                guard gap.isFinite else { throw FilmRequestError.failed }
                if let slot=slots.firstIndex(of:point.ref.shape) {
                    delta[slot/3]=max(delta[slot/3],gap)
                } else {
                    guard gap<1e-8 else { throw FilmRequestError.failed }
                    retained+=1
                }
            }
            guard delta.allSatisfy({ $0>0.09 && $0<16 }) else { throw FilmRequestError.failed }
            least=min(least,delta.min() ?? 0);most=max(most,delta.max() ?? 0)
            hands+=1;checks+=delta.count
        }
        if hands>0 {
            print("Online resting hands · \(hands) held · \(checks) curled digits · \(least) to \(most) · \(retained) other points unchanged")
        }
    }

    private static func inspectInkGaze(_ project:Project,board:DirectorBoard,cuts:[Range<Int>],places:[String],
                                       sets:[String:DirectorScenery]?) throws {
        for actor in board.cast.indices {
            let targets=DirectorStage.inkTargets(board,actor:actor,locations:places,sets:sets,in:project)
            guard !targets.isEmpty else { continue }
            let drivers=project.layers.filter {
                $0.tags.contains("director:ink-gaze") && $0.tags.contains("director:ink-gaze-owner:\(actor)")
            }
            for (i,target) in targets where cuts.indices.contains(i) {
                var samples=0,active=0,span=0.0
                var first:Vec2?
                for frame in cuts[i] {
                    try Task.checkCancellation()
                    let pose=Pose(project:project,time:project.frameClock.seconds(frame))
                    guard let spot=target.center(pose,in:project),spot.x.isFinite,spot.y.isFinite else { continue }
                    samples+=1
                    if let first { span=max(span,spot.distance(to:first)) } else { first=spot }
                    var driven=false
                    for driver in drivers where pose.isVisible(driver) {
                        guard let art=driver.art,let track=driver.pointAnimation,
                              let points=track.positions(at:pose.time),points.count==PointEditing.points(in:art).count else {
                            throw FilmRequestError.failed
                        }
                        driven=true
                    }
                    if driven { active+=1 }
                }
                print("Online gaze target · actor \(actor) · shot \(i+1) · \(samples) visible frames · travel \(Int(span)) px · \(active) rig samples")
            }
        }
    }

    static func inspectActing(_ project:Project,board:DirectorBoard,cuts:[Range<Int>],places:[String],
                              sets:[String:DirectorScenery]?,primary:DirectorPortrait?,props:[String:DirectorPropDrawing]?) throws {
        // Verify shared geometry before the two-person review returns.
        // The previous placement only visited single-actor projects.
        try inspectFlights(project,board,cuts)
        try inspectGrasp(project,board,cuts,props)
        try DirectorGripInk.verifyDepth(in:project,board:board,cuts:cuts)
        try inspectPalmPath(project,board,cuts)
        try inspectShared(project,board,cuts,props)
        try inspectInkGaze(project,board:board,cuts:cuts,places:places,sets:sets)
        try inspectAccessories(project)
        try inspectBounds(project,cuts:cuts)
        try inspectShoes(project,cuts:cuts)
        try inspectFreeWalk(project,cuts:cuts)
        try inspectRelaxedHands(project)
        try inspectBows(project,board:board,cuts:cuts)
        try inspectStanding(project,board:board,cuts:cuts,primary:primary)
        if let sets {
            try inspectHouse(project,sets:sets)
            try inspectDistrict(project,sets:sets,cuts:cuts,places:places)
            try inspectWindows(project,sets:sets,places:places,cuts:cuts)
        }
        if ProcessInfo.processInfo.environment["ANIMUSE_GLM54_STORY"]=="reunion",board.cast.count != 2 {
            print("Online two actors missing")
            throw FilmRequestError.failed
        }
        if board.cast.count>1 {
            try inspectShoulders(project,cuts:cuts)
            try inspectFringe(project,cuts:cuts)
            try inspectRestArms(project,cuts:cuts)
            try inspectWind(project,board:board,cuts:cuts,primary:primary)
            try inspectPartners(project,board:board,cuts:cuts)
            try inspectReactions(project,cuts:cuts,board:board)
            if board.novelLayout==true {
                try inspectDetails(project,board:board,cuts:cuts,places:places,sets:sets)
            }
            return
        }
        guard board.cast.count==1,cuts.count==board.shots.count,places.count==cuts.count else { return }
        if let sets {
            for (place,set) in sets {
                let positions=places.indices.filter { places[$0]==place }.compactMap { board.shots[$0].end.first }
                try inspectGallery(set,marks:positions)
                if let name=set.landmark,let plate=project.layers.first(where:{ $0.name==place+" · "+name }),
                   let art=plate.art,art.bounds.width>=960,art.bounds.width>=5*art.bounds.height {
                    let marks=places.indices.filter { places[$0]==place }.compactMap { board.shots[$0].end.first }
                    let sheetFloor=board.issuedFloors ? places.firstIndex(of:place).flatMap { board.shots[$0].floorY?.first } : nil
                    let ground=sheetFloor.map { y in marks.map { DirectorScenery.FootProbe(tenths:$0*192,y:y) } } ?? []
                    if let measurement=try? set.productionEvidence(marks:marks,ground:ground) {
                        print("Online wide landmark · \(art.shapes.count) contours · \(art.shapes.filter { $0.gradient != nil }.count) washes · \(measurement.landmark) visible cells")
                    }
                }
                try inspectSurfaces(project,set:set,place:place,places:places,cuts:cuts)
                try inspectTransit(project,set:set,place:place,places:places,cuts:cuts)
            }
        }
        // Expectations are read only after directing and drawing. A
        // successful render of a station without the requested action
        // is not a successful exercise of the journey.
        if let story=legacyRigCase(project) {
            typealias Trip=DirectorScenery.Piece.Transit.Travel
            let expected:[String:(DirectorScenery.Piece.Transit.Kind,Trip.Action,Trip.Direction)]=[
                "concourse":(.train,.pass,.left),
                "express":(.train,.pass,.left),"railwind":(.train,.pass,.right),"localtrain":(.train,.arrive,.right),
                "landing":(.ferry,.arrive,.left),"outbound":(.ferry,.depart,.right)]
            if let (kind,action,direction)=expected[story] {
                let lanes=sets?.values.flatMap { $0.pieces.compactMap(\.transit) } ?? []
                let effect=kind == .train ? "film-transit-glass" : "film-transit-wake"
                guard lanes.contains(where:{ $0.kind==kind && $0.travel?.action==action && $0.travel?.direction==direction }),
                      project.layers.contains(where:{ $0.tags.contains(effect) && $0.pointAnimation != nil }) else {
                    print("Online transit story mismatch · \(story)")
                    throw FilmRequestError.failed
                }
            }
        }
        if legacyRigCase(project)=="concourse" {
            guard let scene=sets?.first(where:{ $0.value.pieces.contains(where:{ $0.transit?.kind == .tracks }) }),
                  let hall=scene.value.pieces.first(where:{ $0.lights?.filter({ $0.field == .glass }).count==4 }),
                  let track=scene.value.pieces.first(where:{ $0.transit?.kind == .tracks }),
                  let rail=track.transit?.contact,
                  let building=project.layers.first(where:{ $0.name==scene.key+" · "+hall.name }),
                  let road=project.layers.first(where:{ $0.name==scene.key+" · "+track.name }),
                  let surface=building.art?.shapes.dropFirst().first else {
                print("Online missing station arcade")
                throw FilmRequestError.failed
            }
            let foot=Rect.bounding(points:LiveCloth.polygon(surface)).maxY
            print("Online station arcade · foot \(foot) · rail \(rail) · building \(building.order) · tracks \(road.order)")
            guard foot<Double(rail),building.order<road.order else { throw FilmRequestError.failed }
        }
        if let path=ProcessInfo.processInfo.environment["ANIMUSE_GLM54_PREVIEWS"] {
            for (i,cut) in cuts.enumerated() where board.shots[i].lens==DirectorBoard.DetailLens.button.rawValue {
                let folder=URL(fileURLWithPath:path,isDirectory:true).appendingPathComponent("placket")
                try FileManager.default.createDirectory(at:folder,withIntermediateDirectories:true)
                let frames=[cut.lowerBound-1,cut.lowerBound,cut.lowerBound+cut.count/2,cut.upperBound-1,cut.upperBound]
                for frame in Set(frames).sorted() where frame>=0 && frame<(cuts.last?.upperBound ?? 0) {
                    let data=try StandaloneSVG.encode(project,time:project.frameClock.seconds(frame))
                    let file=folder.appendingPathComponent("frame-\(frame)-\(UUID().uuidString).svg")
                    try data.write(to:file,options:.withoutOverwriting)
                }
            }
        }
        try inspectHandAct(project,board:board,cuts:cuts)
        if let sets {
            try inspectDialMotion(project,cuts:cuts,places:places,sets:sets)
            try inspectTowers(project,sets:sets)
            try inspectWaterfront(project,sets:sets,places:places,cuts:cuts)
            try inspectForecourt(project,sets:sets)
            try inspectPortraitSet(project,board:board,cuts:cuts,places:places,sets:sets)
        }
        try inspectGlances(project,board:board,cuts:cuts)
        try inspectDraft(project,board:board,cuts:cuts,places:places)
        try inspectWind(project,board:board,cuts:cuts,primary:primary)
        try inspectFringe(project,cuts:cuts)
        try inspectWetRim(project,board:board,cuts:cuts)
        try inspectCornea(project,board:board,cuts:cuts,places:places,sets:sets)
        try inspectRestArms(project,cuts:cuts)
        try inspectReactions(project,cuts:cuts,board:board)
        try inspectShoulders(project,cuts:cuts)
        try inspectGarments(project,cuts:cuts)
        try inspectTemples(project)
        try inspectBoneStructure(project,board:board,cuts:cuts,places:places,sets:sets)
        if let shot=board.shots.last,let beat=shot.faceBeat {
            print("Online expression · \(shot.lens) · \(beat.mood) → \(beat.settle ?? beat.mood) · \(beat.detail ?? "-")")
        }
        try inspectHeld(project,board,cuts,props)
        try inspectHeadTurns(project,board:board,cuts:cuts)
        try inspectDetails(project,board:board,cuts:cuts,places:places,sets:sets)
        if let story=legacyRigCase(project),
           ["inheritance","redthread","seaglass","lastbutton"].contains(story),
           !board.shots.contains(where:{ $0.lens==DirectorBoard.DetailLens.button.rawValue }) {
            print("Online detail · button not selected")
            throw FilmRequestError.failed
        }
        let feet=["近腿","远腿"].compactMap { label -> (Layer,Bone)? in
            guard let leg=project.layers.first(where:{ $0.tags.contains("director:body:"+label) }),
                  let foot=project.bone(leg.boundBoneIDs.last),foot.tags.contains("director:foot") else { return nil }
            return (leg,foot)
        }
        let still=["静候","表情","点头","摇头","挥手"]
        let marks=board.shots.compactMap { $0.end.first }
        if let root=feet.first.flatMap({ project.layer($0.0.parentID) }),let first=marks.first {
            let x=root.anim.x.value(at:0)+root.pivot.x
            print("Online marks · board \(marks) · opening x \(x)")
            if let move=board.shots.first?.moves.first,still.contains(move),
               marks.allSatisfy({ $0==first }),board.shots.first?.originalPerformance==nil {
                guard abs(x-Double(first)*19.2)<0.1 else { throw FilmRequestError.failed }
            }
        }
        var samples=0,holds=0,walking=0
        var worst=0.0,travel=0.0
        for (i,cut) in cuts.enumerated() where !cut.isEmpty {
            let shot=board.shots[i]
            guard let action=shot.moves.first,shot.actorView==nil,shot.originalPerformance==nil,
                  shot.handoff==nil,shot.duel==nil,shot.carry==nil ||
                  (board.heldInsert != nil && shot.prop==board.heldInsert && shot.carry==0) else { continue }
            let moving=DirectorBoard.isWalk(action)
            guard moving || still.contains(action) else { continue }
            guard feet.count==2 else {
                print("Online support · no articulated pair")
                break
            }
            var first=[Vec2]()
            for tick in (cut.lowerBound*2)...((cut.upperBound-1)*2) {
                try Task.checkCancellation()
                let pose=Pose(project:project,time:Double(tick)/(2*project.frameClock.rate))
                var points=[Vec2]()
                for (leg,foot) in feet {
                    guard let place=pose.layerTransform[leg.id],!pose.inactiveBoneIDs.contains(foot.id) else {
                        throw FilmRequestError.failed
                    }
                    points += [place.apply(pose.boneHead(foot)),place.apply(pose.boneTail(foot))]
                }
                if first.isEmpty { first=points }
                let distance=zip(points,first).map { $0.distance(to:$1) }.max() ?? 0
                guard distance.isFinite else { throw FilmRequestError.failed }
                if moving { travel=max(travel,distance) }
                else {
                    samples+=1
                    worst=max(worst,distance)
                }
            }
            if moving { walking+=1 } else { holds+=1 }
        }
        print("Online support · \(holds) holds · \(samples) samples · max drift \(worst) · \(walking) travelling shots · peak excursion \(travel)")
        guard worst<0.1 else { throw FilmRequestError.failed }
        guard let sets,let skull=project.layers.first(where:{ $0.tags.contains("director:body:头") }) else { return }
        let detached=project.layers.first { $0.tags.contains("film-eyes") && $0.parentID==skull.parentID }
        let head=detached ?? skull
        guard let art=head.art else { return }
        let sockets=art.shapes.indices.filter { i in
            i>=1 && i+3<art.shapes.count && art.shapes[i].gradient?.stops?.map(\.offset)==DirectorPortrait.archedLid
        }
        guard (1...2).contains(sockets.count) else { return }
        if sockets.count==1 {
            print(detached == nil ? "Online profile · embedded" : "Online profile · separate")
            if let mouth=project.layers.first(where:{ $0.tags.contains(where:{ $0.hasPrefix("director:profile-expression:") }) }),
               let lips=mouth.art {
                try profileMouth(project,head:mouth,art:lips,board:board,cuts:cuts,
                                 fitted:primary?.profileRevision==1)
            } else if primary?.profileRevision==1,board.shots.contains(where:{
                $0.faceBeat?.smile != nil && FilmAgentStory.FacePhrase.eligible(actor:0,shot:$0)
            }) {
                print("Online profile mismatch · no smile track")
                throw FilmRequestError.failed
            }
        }
        // Compare the iris against its aperture before head rotation.
        // A nod, camera move or dimmer lamp cannot substitute for this.
        for (i,cut) in cuts.enumerated() where board.shots[i].faceBeat?.lowersGaze==true {
            guard let beat=board.shots[i].faceBeat,
                  let marks=DirectorBoard.Shot.FaceBeat.landmarks(cut,peak:beat.peak) else {
                throw FilmRequestError.failed
            }
            typealias Level=(offset:Double,white:Rect,scale:Double,aspect:Double)
            let clock=project.frameClock
            func levels(_ tick:Int) throws -> [Level] {
                let time=Double(tick)/(clock.rate*2)
                let pose=Pose(project:project,time:time)
                guard let ink=VectorPointPose(layer:head,pose:pose)?.local else { throw FilmRequestError.failed }
                let scale=detached==nil ? 1.0 : abs(head.anim.scaleY.value(at:time))
                return try sockets.map { j in
                    let white=Rect.bounding(points:LiveCloth.polygon(ink.shapes[j]))
                    let iris=Rect.bounding(points:LiveCloth.polygon(ink.shapes[j+1]))
                    guard white.height>0.001,!iris.isEmpty,scale>0 else { throw FilmRequestError.failed }
                    let inside=DirectorDrawing.Retouch.paintCoverage(.init(shapes:[ink.shapes[j]]),tolerance:0)
                    let disk=DirectorDrawing.Retouch.paintCoverage(.init(shapes:[ink.shapes[j+1]]),tolerance:0)
                    let pigments=VectorArt(shapes:Array(ink.shapes[(j+1)...(j+3)]))
                    let glint=VectorArt(shapes:[ink.shapes[j+3]])
                    guard PointEditing.points(in:pigments).allSatisfy({ inside($0.position) }),
                          PointEditing.points(in:glint).allSatisfy({ disk($0.position) }) else {
                        print("Online lowered gaze · exposed ink at half frame \(tick)")
                        throw FilmRequestError.failed
                    }
                    return ((iris.center.y-white.center.y)/white.height,white,scale,iris.height*scale/iris.width)
                }
            }
            let ticks=2*cut.lowerBound...2*marks.peak
            let samples=try ticks.map(levels)
            guard let before=samples.first,let after=samples.last else { throw FilmRequestError.failed }
            let early=samples[min(6,samples.count-1)]
            func delta(_ end:[Level]) -> [Double] { zip(before,end).map { $1.offset-$0.offset } }
            func permille(_ a:[Double]) -> [Int] { a.map { Int(($0*1000).rounded()) } }
            func height(_ end:[Level]) -> [Int] {
                permille(zip(before,end).map { ($1.white.height*$1.scale)/($0.white.height*$0.scale) })
            }
            let shifts=delta(after)
            if after.count==1,let start=before.first,let last=after.first {
                print("Online profile lid · iris h/w \(start.aspect) to \(last.aspect) · exposed height ‰ \(height(after))")
            }
            // A sustained look must not repeat the acquisition on the
            // second shot. Compare the last exposed frame across the cut
            // and require the same descent from the original neutral pose.
            var onset=i
            while onset>0,project.layers.contains(where:{ $0.tags.contains("director:head-hold:\(onset+1)") }) {
                onset-=1
            }
            if onset<i {
                var previous=i-1
                while previous>onset,board.shots[previous].faceBeat==nil { previous-=1 }
                let edge=try levels(2*(cuts[previous].upperBound-1))
                if previous<i-1 {
                    // Inspect the hidden actor too, so the continuity
                    // survives reframing in the editable project.
                    for frame in cuts[previous].upperBound..<cut.lowerBound {
                        let held=try levels(2*frame)
                        guard zip(edge,held).allSatisfy({ abs($0.offset-$1.offset)<0.015 }) else {
                            throw FilmRequestError.failed
                        }
                    }
                    print("Online held through insert · shots \(previous+1) to \(i+1) · \(cut.lowerBound-cuts[previous].upperBound) frames")
                }
                let rest=try levels(2*cuts[onset].lowerBound)
                let jump=zip(edge,before).map { abs($1.offset-$0.offset) }
                let retained=zip(rest,after).map { $1.offset-$0.offset }
                print("Online sustained gaze · shot \(i+1) · jump \(permille(jump)) · retained \(permille(retained))")
                guard jump.allSatisfy({ $0<0.015 }),retained.allSatisfy({ $0>0 }) else {
                    throw FilmRequestError.failed
                }
            }
            print("Online lowered gaze · shot \(i+1) · F\(cut.lowerBound)–\(marks.peak) · per 1000 opening \(permille(shifts))")
            print("Online lower phases · \(ticks.count) samples · first three frames \(permille(delta(early))) · height \(height(early)) to \(height(after))")
            if detached==nil {
                let top=zip(before,after).map { ($1.white.minY-$0.white.minY)/$0.white.height }
                let bottom=zip(before,after).map { ($1.white.maxY-$0.white.maxY)/$0.white.height }
                print("Online lid descent · per 1000 · upper \(permille(top)) · lower \(permille(bottom))")
            }
            if onset==i {
                guard shifts.allSatisfy({ $0>0 }) else { throw FilmRequestError.failed }
            }
            if let path=ProcessInfo.processInfo.environment["ANIMUSE_GLM54_PREVIEWS"],!path.isEmpty {
                let folder=URL(fileURLWithPath:path,isDirectory:true).appendingPathComponent("descent")
                try FileManager.default.createDirectory(at:folder,withIntermediateDirectories:true)
                for frame in Set([cut.lowerBound,min(cut.lowerBound+3,marks.peak),marks.peak]).sorted() {
                    let data=try StandaloneSVG.encode(project,time:clock.seconds(frame))
                    let file=folder.appendingPathComponent("frame-\(frame)-\(UUID().uuidString).svg")
                    try data.write(to:file,options:.withoutOverwriting)
                }
            }
        }
        for (name,set) in sets {
            guard let item=set.watchedPiece,let watch=item.watch,
                  let path=item.lights?.first(where:{ $0.field == .lantern || $0.field == .dial || $0.field == .beacon })?.path ?? item.building?.panes.first,
                  let fixture=project.layers.first(where:{ $0.tags.contains("film-set:"+name) && $0.name==name+" · "+item.name }),
                  let shapes=fixture.art?.shapes,shapes.indices.contains(path) else { continue }
            let paths=item.building?.panes ?? [path]
            let target=Rect.bounding(points:paths.flatMap { LiveCloth.polygon(shapes[$0]) }).center
            let local=places.indices.filter { places[$0]==name }
            let resolved=DirectorStage.watchedFixtures(board,locations:places,sets:sets,in:project)
            let carried=local.enumerated().compactMap { n,k in
                resolved[k]==target && !watch.contains(n+1) ? k : nil
            }
            for i in carried {
                guard DirectorBoard.DetailLens(rawValue:board.shots[i].lens)?.isFixture==true,
                      board.shots[i].faceBeat==nil,board.shots[i].moves==["静候"] else {
                    throw FilmRequestError.failed
                }
                print("Online lift · maintaining focus offscreen through insert \(i+1)")
                try inspectLift(project,skull:skull,head:head,sockets:sockets,target:target,shot:i,cut:cuts[i],expectsRise:false)
            }
            for number in watch where number>0 && number<=local.count {
                let i=local[number-1],shot=board.shots[i],cut=cuts[i]
                guard let action=shot.moves.first,["静候","表情","点头","摇头","前行"].contains(action),
                      shot.actorView==nil,shot.faceBeat?.toward==nil,shot.faceBeat?.lowersGaze != true,
                      shot.originalPerformance==nil,
                      shot.carry==nil,shot.handoff==nil,shot.listenerReaction==nil,shot.duel==nil else { continue }
                let story=legacyRigCase(project) ?? ""
                let above=["clockglass","minutehand","glasslight","gallery"].contains(story) &&
                    item.lights?.contains(where:{ $0.field == .dial || $0.field == .lantern })==true
                try inspectLift(project,skull:skull,head:head,sockets:sockets,target:target,shot:i,cut:cut,expectsRise:above)
                if sockets.count==1 {
                    try profileGlance(project,head:head,art:art,socket:sockets[0],cut:cut,target:target)
                    continue
                }
                // Read the animated white and iris independently. Exclude
                // the acquisition, narrowing and complete blink frames.
                var measured=0,toward=0
                for frame in cut.dropFirst(3) {
                    let pose=Pose(project:project,time:project.frameClock.seconds(frame))
                    let bank=project.layers.first { $0.tags.contains("director:glance") }
                    let alternate=bank.flatMap { pose.activeSwitchChild($0) }
                    let actual=alternate.flatMap { pose.isVisible($0) ? $0 : nil } ?? head
                    guard let ink=VectorPointPose(layer:actual,pose:pose) else { throw FilmRequestError.failed }
                    let picture=ink.canvas.shapes
                    let aperture=actual.id==head.id ? sockets : picture.indices.filter { j in
                        picture[j].gradient?.stops?.map(\.offset)==DirectorPortrait.archedLid
                    }
                    guard aperture.count==2 else { throw FilmRequestError.failed }
                    for j in aperture {
                        let white=Rect.bounding(points:LiveCloth.polygon(picture[j]))
                        let iris=Rect.bounding(points:LiveCloth.polygon(picture[j+1]))
                        let dx=target.x-white.center.x
                        guard white.height>0.19*white.width,abs(dx)>120 else { continue }
                        measured+=1
                        if (iris.center.x-white.center.x)*dx>0 { toward+=1 }
                    }
                }
                print("Online eyeline · shot \(i+1) · target x \(Int(target.x)) y \(Int(target.y)) · \(toward)/\(measured) toward fixture")
                if measured>0,toward*2<measured { throw FilmRequestError.failed }
            }
        }
    }

    /// Inspect the actual set selected by the director. A different
    /// composition is valid, but report precisely which brushes ran.
    static func inspect(_ project:Project) throws {
        let ranges=project.layers.filter { $0.tags.contains("film-design-mountain") }
        var banks=0,checked=0,extensionHeight=0
        for layer in ranges {
            guard let art=layer.art else { throw FilmRequestError.failed }
            let panels=art.shapes.prefix(4)
            if let first=panels.first,case .move(let foot)=first.commands.first {
                // computeBounds includes the rendering margin. Read the
                // actual contour so a flush join reports zero extension.
                let ends=panels.compactMap { LiveCloth.polygon($0).map(\.y).max() }
                guard ends.count==4,let floor=ends.first,ends.allSatisfy({ $0==floor }),floor>=foot.y
                else { throw FilmRequestError.failed }
                extensionHeight=max(extensionHeight,Int(floor-foot.y))
            }
            let extra=art.shapes.dropFirst(20)
            guard !extra.isEmpty else { continue }
            let base=VectorArt(shapes:Array(art.shapes.prefix(4)))
            let inside=DirectorDrawing.Retouch.paintCoverage(base,tolerance:0.1)
            guard extra.count%2==0,extra.count<=20 else { throw FilmRequestError.failed }
            for shape in extra {
                let points=LiveCloth.polygon(shape)
                guard points.count>=3,points.allSatisfy(inside) else { throw FilmRequestError.failed }
                checked+=points.count
            }
            banks+=extra.count/2
        }
        try inspectLanterns(project)
        try inspectLids(project)
        let animated=project.layers.filter { $0.pointAnimation != nil }.count
        print("Online preview · \(project.layers.count) layers · \(animated) point tracks · \(ranges.count) ranges · \(banks) foothills · \(checked) bank vertices checked · \(extensionHeight) backing extension")
    }

    /// Measure the painted run of the steel and the rim at both
    /// ends, independent of the set brush's overscan calculation.
    static func inspectRafters(_ paths:[String],v:Int,h:Int) throws {
        let art=DirectorPart("",0,0,paths.joined(separator:"\n")).art
        guard art.shapes.count==26 else { throw FilmRequestError.failed }
        let vanishing=Vec2(Double(v),Double(h))
        var peak=0.0,count=0
        for i in 5...16 {
            let edges=art.shapes[i].commands
            guard edges.count>=4,case .move(let start)=edges[0],case .line(let a)=edges[1],
                  case .line(let b)=edges[2],case .line(let end)=edges[3] else { throw FilmRequestError.failed }
            for (seat,tip) in [(start,a),(end,b)] {
                let ray=(seat-vanishing).normalized
                let offset=tip-seat
                let mismatch=abs(offset.dot(ray.perpendicular))
                guard mismatch.isFinite,mismatch<=0.72,offset.dot(ray)>0 else { throw FilmRequestError.failed }
                peak=max(peak,mismatch);count+=1
            }
        }
        print("Online rafters · \(count) lines · vanish \(v) \(h) · lateral error \(peak) px")
    }

    static func inspectFascia(_ p:Project,cuts:[Range<Int>]) throws {
        let beams=p.layers.filter { $0.tags.contains("film-design-station-beam") }
        guard !beams.isEmpty else { return }
        let heads=p.layers.filter { $0.tags.contains("director:body:头") }
        var minimum=Double.infinity,amount=0
        for cut in cuts where !cut.isEmpty {
            let last=cut.upperBound-1
            for frame in Set([cut.lowerBound,(cut.lowerBound+last)/2,last]) {
                let pose=Pose(project:p,time:p.frameClock.seconds(frame))
                for beam in beams where pose.isVisible(beam) {
                    guard let c=VectorPointPose(layer:beam,pose:pose)?.canvas.shapes.first?.commands,
                          c.count==5,case .line(let a)=c[2],case .line(let b)=c[3],
                          a.x-b.x>1 else { throw FilmRequestError.failed }
                    for head in heads where pose.isVisible(head) {
                        guard let box=VectorPointPose(layer:head,pose:pose)?.canvas.bounds else { throw FilmRequestError.failed }
                        let x=a.y>b.y ? box.maxX : box.minX
                        let y=b.y+(a.y-b.y)*(x-b.x)/(a.x-b.x)
                        guard y.isFinite else { throw FilmRequestError.failed }
                        minimum=min(minimum,box.minY-y)
                        amount+=1
                    }
                }
            }
        }
        if amount>0 { print("Online fascia clearance · \(amount) heads · minimum \(minimum) px") }
    }

    static func inspectPendants(_ p:Project,cuts:[Range<Int>]) throws {
        let lamps=p.layers.filter { $0.tags.contains("film-design-pendant") }
        guard !lamps.isEmpty else { return }
        for lamp in lamps {
            let mounted=lamp.tags.contains("film-design-pendant-mounted")
            guard let shapes=lamp.art?.shapes,shapes.count==(mounted ? 18 : 14) else { throw FilmRequestError.failed }
            if !mounted { continue }
            func box(_ i:Int) -> Rect { Rect.bounding(points:LiveCloth.polygon(shapes[i])) }
            let width=box(4).width
            let x=box(4).center.x
            let hood=box(9)
            guard (32...74).contains(width),hood.width>=width,hood.width<=102,
                  abs(hood.center.x-x)<=1,(14...17).allSatisfy({ i in
                      let face=box(i)
                      return shapes[i].gradient != nil && !face.isEmpty && face.minX>=hood.minX-1 && face.maxX<=hood.maxX+1
                  }) else { throw FilmRequestError.failed }
            print("Online mounts · \(width) px body · \(hood.width) px hood · base \(box(13).maxY) px")
        }
        var counts=[Int](),highest=0.0,wide=0
        for cut in cuts where !cut.isEmpty {
            var softened=0
            for frame in Set([cut.lowerBound,(cut.lowerBound+cut.upperBound-1)/2,cut.upperBound-1]) {
                let pose=Pose(project:p,time:p.frameClock.seconds(frame))
                for lamp in lamps where pose.isVisible(lamp) {
                    let radius=pose.evaluatedEffects(lamp).blur * pose.camera.zoom
                    guard radius.isFinite,radius<=22.5 else { throw FilmRequestError.failed }
                    if pose.camera.zoom<=1.65 {
                        wide+=1
                        if frame==cut.lowerBound || frame==cut.upperBound-1 {
                            guard radius<1e-6 else { throw FilmRequestError.failed }
                        }
                    }
                    if radius>0.1 { softened+=1 }
                    highest=max(highest,radius)
                }
            }
            counts.append(softened)
        }
        print("Online pendants · \(lamps.count) fittings · soft \(counts) · wide \(wide) · peak \(highest) px")
    }

    static func inspectBounds(_ p:Project,cuts:[Range<Int>]) throws {
        let layers=p.layers.filter { $0.kind == .vector && $0.tags.contains { $0.hasPrefix("director:body:") } }
        let scan=EvaluatedFraming.Scan(p,layers:layers)
        var checks=0,keyed=0,skipped=0,pens=0,present=0
        var linked=0,linkedKeys=0,paints=0
        var bends=0,samples=0
        var beforeSkin=0.0,afterSkin=0.0,sourcePeak=0.0,paintPeak=0.0,restError=0.0
        var mesh=0,controls=0,keys=0,adjusted=0
        var baked:UInt64=0,flexible:UInt64=0
        var windowed:UInt64=0,standard:UInt64=0
        var reasons=Set<String>()
        var swift:UInt64=0,full:UInt64=0
        var lenses=0
        var posed:UInt64=0,flat:UInt64=0
        var strokes=0,commands=0
        var ribbon=0.0,solid=0.0
        for cut in cuts where !cut.isEmpty {
            let middle=(cut.lowerBound+cut.upperBound-1)/2
            let time=p.frameClock.seconds(middle)
            for t in [time,time+0.25/p.frameClock.rate] {
                try Task.checkCancellation()
                let started=DispatchTime.now().uptimeNanoseconds
                let camera=Pose.independentCamera(p,at:t)
                let sampled=DispatchTime.now().uptimeNanoseconds
                let pose=Pose(project:p,time:t)
                if let camera {
                    posed+=DispatchTime.now().uptimeNanoseconds-sampled
                    flat+=sampled-started
                    guard pose.depthPlanes==nil,pose.camera==camera else { throw FilmRequestError.failed }
                    lenses+=1
                }
                for layer in layers where pose.isVisible(layer) {
                    let ink=layer.art?.hasInk==true
                    if ink {
                        present+=1
                        if let work=VectorPointPose(layer:layer,pose:pose) {
                            let audit=try work.checkSolid(layer,in:pose)
                            strokes+=audit.paths
                            commands+=audit.commands
                            ribbon+=audit.reference
                            solid+=audit.solid
                        }
                    }
                    let begin=DispatchTime.now().uptimeNanoseconds
                    guard let a=scan.direct(layer.id,pose:pose) else {
                        skipped+=1
                        if ink { reasons.insert("ink") }
                        if layer.art?.hasAnimatedInk==true { reasons.insert("animated") }
                        if layer.hasSmartPaint { reasons.insert("smart paint") }
                        if layer.hasSmartShapes { reasons.insert("corrective") }
                        if layer.tags.contains(LiveCloth.enabled) { reasons.insert("cloth") }
                        if layer.hasCurvers { reasons.insert("curve") }
                        if layer.art?.hasLiquidShapes==true { reasons.insert("liquid") }
                        if layer.art?.hasBucketRegions==true { reasons.insert("bucket") }
                        if pose.depthPlanes != nil { reasons.insert("depth") }
                        if pose.switchDrawings[layer.id] != nil { reasons.insert("switch") }
                        continue
                    }
                    let after=DispatchTime.now().uptimeNanoseconds
                    let b=EvaluatedFraming.bounds(layer.id,pose:pose)
                    let finish=DispatchTime.now().uptimeNanoseconds
                    full+=finish-after
                    swift+=after-begin
                    if scan.boundInk(layer.id) || scan.boundPaint(layer.id) {
                        if scan.boundPaint(layer.id) { paints+=1 }
                        linked+=1
                        if layer.hasPointKeys { linkedKeys+=1 }
                        windowed+=after-begin
                        standard+=finish-after
                        if scan.boundMesh(layer.id) {
                            mesh+=1
                            if layer.hasPointKeys { keys+=1 }
                            baked+=after-begin
                            flexible+=finish-after
                        }
                        // Compare every handle, including covered detail
                        // inside the outline. The alternate pose always
                        // uses the reference mesh and PointRef lookup.
                        guard let positions=scan.linkedPositions(layer.id,in:pose),
                              let reference=VectorPointPose.reference(layer,in:pose) else { throw FilmRequestError.failed }
                        let check=PointEditing.points(in:reference.paintSurface)
                        if scan.curved(layer.id) {
                            guard let audit=try reference.inspectCurve(),layer.samplesVectorGeometry else {
                                throw FilmRequestError.failed
                            }
                            bends+=1
                            samples+=audit.count
                            beforeSkin+=audit.source
                            afterSkin+=audit.curved
                            sourcePeak=max(sourcePeak,audit.originalPeak)
                            paintPeak=max(paintPeak,audit.curvedPeak)
                            restError=max(restError,audit.rest)
                        }
                        guard check.count==positions.count else { throw FilmRequestError.failed }
                        for j in positions.indices where positions[j] != check[j].position {
                            print("Online skin mismatch · F\(middle) · sample \(t) · point \(j) · mesh \(scan.boundMesh(layer.id))")
                            throw FilmRequestError.failed
                        }
                        controls+=positions.count
                        if layer.hasSmartShapes,!layer.smartOffsets(in:reference.local,rotations:pose.dialRotations).isEmpty {
                            adjusted+=1
                        }
                    }
                    guard a==b else {
                        print("Online bounds mismatch · F\(middle) · keyed \(layer.hasPointKeys)")
                        throw FilmRequestError.failed
                    }
                    checks+=1
                    if layer.hasPointKeys { keyed+=1 }
                    if ink { pens+=1 }
                }
            }
        }
        if samples>0 {
            let x=sqrt(beforeSkin/Double(samples)),y=sqrt(afterSkin/Double(samples))
            print("Online curved skin · \(bends) layers · \(samples) positions · rest \(restError) · RMS \(x) to \(y) · peak \(sourcePeak) to \(paintPeak) local px")
        }
        if linked>0 {
            print("Online mesh windows · \(mesh) passes · \(keys) keyed · \(Double(flexible)/1e6) to \(Double(baked)/1e6) ms")
            print("Online skin points · \(controls) exact · \(adjusted) active shape corrections")
            print("Online binding windows · \(linked) matches · \(paints) filled · \(linkedKeys) keyed · \(Double(standard)/1e6) to \(Double(windowed)/1e6) ms")
        }
        if strokes>0 {
            print("Online solid pen · \(strokes) matched paths · \(commands) commands · \(ribbon) to \(solid) ms")
        }
        if lenses>0 {
            print("Online flat camera · \(lenses) match · \(Double(posed)/1_000_000) to \(Double(flat)/1_000_000) ms")
        }
        let before=Double(full)/1_000_000,after=Double(swift)/1_000_000
        print("Online scan · \(checks) exact rectangles · \(keyed) keyed · \(pens)/\(present) ink · \(skipped) delegated \(reasons.sorted()) · \(before) to \(after) ms")
    }

    /// Only inspect the fresh production preview. The host and iOS use
    /// exactly the same presentation clock and immutable project.
    /// Use the actual posed drawings, not an independent set of joint
    /// measurements. Compare every anchor and forward/backward handle
    /// of a directly skinned layer, then check the point-tool inverse.
    static func inspectDirectSkin(_ p:Project,cuts:[Range<Int>]) throws {
        var layers=0,points=0,inverted=0
        var quick:UInt64=0,slow:UInt64=0
        for cut in cuts where !cut.isEmpty {
            try Task.checkCancellation()
            let frame=(cut.lowerBound+cut.upperBound-1)/2
            let pose=Pose(project:p,time:p.frameClock.seconds(frame))
            for layer in p.layers where layer.kind == .vector && !layer.boundBoneIDs.isEmpty && pose.isVisible(layer) {
                guard VectorPointPose(layer:layer,pose:pose)?.directBinding==true else { continue }
                var revised:VectorPointPose?,prior:VectorPointPose?
                for direct in (layers.isMultiple(of:2) ? [true,false] : [false,true]) {
                    let start=DispatchTime.now().uptimeNanoseconds
                    if direct {
                        revised=VectorPointPose(layer:layer,pose:pose)
                        quick+=DispatchTime.now().uptimeNanoseconds-start
                    } else {
                        prior=VectorPointPose.reference(layer,in:pose)
                        slow+=DispatchTime.now().uptimeNanoseconds-start
                    }
                }
                guard let a=revised,let b=prior,a.posed==b.posed,a.world==b.world,
                      a.local==b.local else {
                    print("Online skin mismatch · geometry · F\(frame)")
                    throw FilmRequestError.failed
                }
                layers+=1
                let drawing=PointEditing.points(in:a.posed)
                points+=drawing.count
                for point in drawing where !layer.hasCurvers {
                    let v=a.world.apply(point.position)
                    guard a.localTarget(v,for:point.ref)==b.localTarget(v,for:point.ref) else {
                        print("Online skin mismatch · handle · F\(frame)")
                        throw FilmRequestError.failed
                    }
                    inverted+=1
                }
            }
        }
        let reference=Double(slow)/1_000_000,fast=Double(quick)/1_000_000
        print("Online direct skin · \(layers) layers · \(points) points · \(inverted) inverses · \(reference) to \(fast) ms")
    }

    static func inspectRelease(_ reel:FilmPreviewReel,board:DirectorBoard) throws {
        guard let film=reel.timeline else { throw FilmRequestError.failed }
        let actions=DirectorFigure.HandAct.plan(board,film.cuts)
        for (i,act) in actions where act.dropsSlider {
            let shot=board.shots[i]
            guard shot.lens==DirectorBoard.DetailLens.hand.rawValue || shot.faceBeat==nil,
                  let frames=act.releaseFrames else { continue }
            guard frames==film.accents[i],frames.count==3,
                  act.sample(frames[0]).press==1,act.sample(frames[1]).press==0,
                  act.sample(frames[2]).lift<act.sample(frames[1]).lift else {
                print("Online release preview mismatch · shot \(i+1) · \(film.accents[i])")
                throw FilmRequestError.failed
            }
            print("Online release preview · shot \(i+1) · \(frames)")
        }
    }

    static func inspectTimeline(_ reel:FilmPreviewReel) throws {
        guard let film=reel.timeline,film.rate==reel.rate,film.cuts.count==reel.shots,
              film.clamp(-1)==0,film.clamp(film.frames)==film.frames-1,
              film.project.frameClock.count(seconds:film.project.duration)==film.frames else {
            print("Online timeline · invalid cut list")
            throw FilmRequestError.failed
        }
        try inspectFascia(film.project,cuts:film.cuts)
        try inspectPendants(film.project,cuts:film.cuts)
        try inspectDirectSkin(film.project,cuts:film.cuts)
        let end=film.frames-1
        for speed in [0.25,0.5,1.0] {
            for frame in 0...end {
                let elapsed=Double(frame)/(film.rate*speed)
                guard film.next(after:max(0,frame-1),origin:0,elapsed:elapsed,speed:speed,stop:end)==frame else {
                    print("Online timeline · missed frame \(frame) at \(speed)")
                    throw FilmRequestError.failed
                }
            }
        }
        var between=Set<Int>()
        let retained=Set(reel.samples.map(\.frame))
        for (index,cut) in film.cuts.enumerated() {
            let first=cut.lowerBound,last=cut.upperBound-1
            guard film.shot(first)==index,film.shot(last)==index,
                  film.next(after:first,origin:first,elapsed:3600,speed:1,stop:last)==last,
                  film.next(after:last,origin:first,elapsed:3600,speed:1,stop:last)==last,
                  film.next(after:last,origin:first,elapsed:3600,speed:1,stop:end)==min(end,last+1)
            else { throw FilmRequestError.failed }
            let mid=(first+last)/2
            for frame in mid-1...mid+1 where cut.contains(frame) && !retained.contains(frame) {
                between.insert(frame)
            }
        }
        let clock=film.project.frameClock
        guard reel.issued.count==reel.samples.count+reel.omitted else { throw FilmRequestError.failed }
        var measuredReadback=0.0
        for sample in reel.issued {
            let began=ProcessInfo.processInfo.systemUptime
            let shot=film.shot(sample.frame)
            guard shot+1==sample.shot,film.beats[shot]==sample.beat,
                  try StandaloneSVG.encode(film.project,time:clock.seconds(sample.frame))==sample.image else {
                print("Online timeline · preview mismatch at \(sample.frame)")
                throw FilmRequestError.failed
            }
            measuredReadback=max(measuredReadback,ProcessInfo.processInfo.systemUptime-began)
        }
        let protected=Set(film.accents.flatMap { $0 })
        let issued=Set(reel.issued.map(\.frame))
        let actions=Set(reel.issued.filter(\.accent).map(\.frame))
        let retainedShots=Set(reel.samples.filter(\.accent).map(\.shot))
        let requestedShots=Set(reel.issued.filter(\.accent).map(\.shot))
        guard protected==actions,protected.isSubset(of:issued),
              reel.samples.map(\.frame)==reel.samples.map(\.frame).sorted(),
              reel.samples.reduce(0,{ $0+$1.image.count })==reel.bytes,
              reel.bytes<=FilmPreviewReel.limit else { throw FilmRequestError.failed }
        let wanted=reel.issued.filter { $0.midpoint || $0.accent }
        if wanted.reduce(0,{ $0+$1.image.count })<=FilmPreviewReel.limit,
           !Set(wanted.map(\.frame)).isSubset(of:retained) { throw FilmRequestError.failed }
        print("Online action cache · \(protected.intersection(retained).count)/\(protected.count) accents · \(retainedShots.count)/\(requestedShots.count) takes · \(reel.bytes) bytes")
        // Replaying an issued late timestamp must still visit both
        // sides of every cut and every action mark, even when its
        // poster is no longer present. Check the single-take limit too.
        let edges=Set(film.cuts.flatMap { [$0.lowerBound,$0.upperBound-1] })
        let required=edges.union(protected)
        for speed in [0.25,0.5,1.0] {
            let duration=clock.seconds(end)/speed
            var seen:Set<Int>=[0],frame=0
            while frame<end {
                let next=film.queued(after:frame,origin:0,elapsed:duration,speed:speed,readback:0,stop:end)
                guard next>frame,next<=end else { throw FilmRequestError.failed }
                seen.insert(next)
                frame=next
            }
            guard seen==required else {
                print("Online queued mismatch · missing \(required.subtracting(seen).sorted())")
                throw FilmRequestError.failed
            }
            for (n,cut) in film.cuts.enumerated() {
                let first=cut.lowerBound,last=cut.upperBound-1
                for f in cut {
                    let elapsed=Double(f-first)/(film.rate*speed)
                    let step=film.queued(after:f,origin:first,elapsed:elapsed,speed:speed,
                                         readback:measuredReadback,stop:last)
                    let mark=film.accents[n].first(where:{ $0>f }) ?? last
                    guard step>=min(last,f+1),step<=mark,step<=f+2,cut.contains(step)
                    else { throw FilmRequestError.failed }
                }
            }
        }
        for layer in film.project.layers {
            guard let tag=layer.tags.first(where:{ $0.hasPrefix(DirectorFigure.Fastening.tag) }) else { continue }
            let ends=tag.split(separator:":").compactMap { Int($0) }
            guard ends.count==3 else { throw FilmRequestError.failed }
            let a=ends[1],b=ends[2],index=film.shot(a)
            print("Online tab timing · \(film.accents[index]) · contact \(a)...\(b)")
            guard film.accents[index]==[a,(a+b)/2,b] else {
                print("Online queued mismatch · tab contact timing")
                throw FilmRequestError.failed
            }
        }
        print("Online queued · \(required.count) mandatory · \(protected.count) acting · \(protected.subtracting(retained).count) evicted actions · \(film.frames) frames × 3 speeds · readback \(Int(measuredReadback*1000)) ms")
        var generated=0
        if let path=ProcessInfo.processInfo.environment["ANIMUSE_GLM54_PREVIEWS"],!path.isEmpty {
            let folder=URL(fileURLWithPath:path,isDirectory:true).appendingPathComponent("timeline")
            try FileManager.default.createDirectory(at:folder,withIntermediateDirectories:true)
            for cut in film.cuts {
                let mid=(cut.lowerBound+cut.upperBound-1)/2
                for f in mid-1...mid+1 where cut.contains(f) {
                    let data=try StandaloneSVG.encode(film.project,time:clock.seconds(f))
                    try data.write(to:folder.appendingPathComponent("frame-\(f)-\(UUID().uuidString).svg"),options:.withoutOverwriting)
                    generated+=1
                }
            }
            // Compare two native exports of the exact same timeline
            // frame. Keep the issued stills and their byte checks intact.
            let p=film.project
            if p.canvasWidth==1920,p.canvasHeight==1080,p.camera.multiplane==nil {
                let optics=folder.deletingLastPathComponent().appendingPathComponent("optics")
                var count=0,largest=0
                for f in Set(reel.issued.map(\.frame)).sorted() {
                    let t=clock.seconds(f),pose=Pose(project:p,time:t)
                    guard p.layers.contains(where:{ layer in
                        layer.tags.contains("film-original-set") && layer.hasVisualEffects &&
                        pose.isVisible(layer) && pose.evaluatedEffects(layer).blur>0
                    }) else { continue }
                    let image=try StandaloneSVG.rasterDocument(p,time:t,projectedRasters:[:],bitmapSize:(1920,1080),pupil:nil)
                    guard let pad=Int(exactly:image.margin),(1...256).contains(pad) else { throw FilmRequestError.failed }
                    if count==0 { try FileManager.default.createDirectory(at:optics,withIntermediateDirectories:true) }
                    let file=optics.appendingPathComponent("frame-\(f)-\(UUID().uuidString).svg")
                    try image.svg.write(to:file,options:.withoutOverwriting)
                    largest=max(largest,pad)
                    count+=1
                }
                print("Online optics · \(count) blurred backgrounds · maximum gutter \(largest) px")
            }
        }
        print("Online timeline · \(film.frames) indices × 3 rates · \(reel.issued.count) matched including \(reel.omitted) evicted · \(between.count) extra frames · \(generated) saved")
    }

    @MainActor static func run() async throws {
        // Read only the public story. Never install the replay transport.
        struct Story:Decodable { let brief:String }
        let env=ProcessInfo.processInfo.environment
        let example=env["ANIMUSE_GLM54_STORY"] ?? "returnhome"
        // A new prose sample should not require a test binary change
        // or a subject branch in the app. Only a readable local regular
        // file directly under sets can supply the brief. Ignore legacy
        // data next to that text. No saved model output is consumed.
        let allowed=Set("abcdefghijklmnopqrstuvwxyz0123456789-")
        guard (1...48).contains(example.utf8.count),example.allSatisfy({ allowed.contains($0) }) else {
            throw FilmRequestError.notConfigured
        }
        let url=URL(fileURLWithPath:"FilmAgentTests/sets/glm54-\(example).json")
        let info=try url.resourceValues(forKeys:[.isRegularFileKey,.isSymbolicLinkKey,.fileSizeKey])
        guard info.isRegularFile==true,info.isSymbolicLink != true,(info.fileSize ?? Int.max)<=256_000 else {
            throw FilmRequestError.notConfigured
        }
        let bytes=try Data(contentsOf:url)
        let story=try JSONDecoder().decode(Story.self,from:bytes)
        guard !story.brief.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty else { throw FilmRequestError.notConfigured }
        let brief:String
        let requested:FilmAgentStory.FilmStyle?
        if let name=env["ANIMUSE_GLM54_STYLE"] {
            guard let style=FilmAgentStory.FilmStyle(rawValue:name),
                  let movie=ChatStoryAction.styledMovie(story.brief,style:style) else { throw FilmRequestError.notConfigured }
            brief=movie
            requested=style
        } else {
            // Same entry as 生成动画. No hidden production marker, clock,
            // palette, or art brief supplied by the test harness.
            brief=ChatStoryAction.movie(story.brief)
            guard FilmAgentStory.storyBody(brief)==story.brief,!FilmAgentStory.productionControls(brief).originalArt
                else { throw FilmRequestError.failed }
            requested=nil
        }
        guard isatty(STDIN_FILENO)==0,let key=readLine(),
              !key.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty else { throw FilmRequestError.notConfigured }
        print("Online style · \(requested?.rawValue ?? "automatic") · \(example)")
        let vm=AppModel()
        vm.plannerKind = .cloud
        vm.cloudProvider = .anthropic
        vm.cloudBaseURL=CloudWire.GLM54Messages.address
        vm.cloudModel=CloudWire.GLM54Messages.model
        vm.cloudAPIKey=key
        defer { vm.cloudAPIKey="" }
        var request=DirectorRequest(brief:brief)
        if Self.ownInk {
            guard requested==nil,!DirectorVisualConsent.split(brief).enabled,
                  let action=ChatStoryAction.inkPreview(story.brief),ChatStoryAction.inkPreview(action)==action,
                  StudioReview.request(action).preview,StudioReview.request(action).prompt==brief else { throw FilmRequestError.notConfigured }
            request.inkReviewConfiguration=vm.filmConfigurationID
            print("Online novel entry · same reviewed preview · no full-film image consent")
            print("Online proof consent · newly issued ink only · no attached material")
        }
        await vm.runConversationFilm(request,assets:.init(previewOnly:true))
        if let failure=vm.filmAgent.failure {
            let stages=["读取故事","改编小说事件","分镜","搭建场景","绘制原创场景","绘制原创道具",
                        "绘制角色","角色预览","编排动作","校对角色三视图","检查镜头"]
            let stage=stages.first(where:vm.filmAgent.status.hasPrefix) ?? "production"
            print("Online stopped · \(stage) · \(vm.previews.count) previews")
            rejection(failure)
            throw FilmRequestError.failed
        }
        try await shared.requireReview(issued:vm.filmAgent.inkRequestCount)
        let chosen=await shared.selectedStyle()
        guard let expected=requested?.rawValue ?? chosen,vm.filmAgent.steps.contains("原画风格 · "+expected) else {
            print("Online style · no verified choice")
            throw FilmRequestError.failed
        }
        print("Online style · staged \(expected)")
        let replies=await shared.replyCount()
        guard let reel=vm.filmAgent.reel,!reel.samples.isEmpty,
              reel.bytes==reel.samples.reduce(0,{ $0+$1.image.count }),reel.bytes<=FilmPreviewReel.limit,
              zip(reel.samples,reel.samples.dropFirst()).allSatisfy({ $0.frame<$1.frame && $0.shot<=$1.shot }),
              reel.samples.allSatisfy({ vm.previews.contains($0.image) && (1...reel.shots).contains($0.shot) }),
              vm.filmAgent.requestCount>=replies,vm.filmAgent.cloudRequest==nil else {
            print("Online missing preview samples or request status")
            throw FilmRequestError.failed
        }
        let represented=Set(reel.samples.filter(\.midpoint).map(\.shot)).count
        print("Online scrubber · \(reel.samples.count) samples · \(represented)/\(reel.shots) midpoints · \(reel.omitted) omitted · \(reel.bytes) bytes · \(vm.filmAgent.requestCount) requests")
        guard represented==reel.shots || reel.omitted>0 else { throw FilmRequestError.failed }
        try inspectTimeline(reel)
        try await vm.inspectLiveDraft()
        let studies=await shared.shownStudies()
        guard vm.shownStudies==studies,vm.filmAgent.inkStudy==nil,
              vm.filmAgent.canvasPreview==nil else { throw FilmRequestError.failed }
        print("Online local pencil preview · \(studies.count) verified · cleared after progress · no export")
        guard await shared.complete(),vm.previews.count>6,vm.commits==0,vm.exportTask==nil else {
            print("Online incomplete · \(vm.previews.count) previews · \(vm.commits) commits")
            throw FilmRequestError.failed
        }
        print("PASS online GLM-5.4 · \(vm.previews.count) previews · no export")
    }
}

enum HostVoiceInventory {
    static let a = FilmVoiceCasting.Voice(id:"a",name:"甲",language:.mandarin,quality:2)
    static let b = FilmVoiceCasting.Voice(id:"b",name:"乙",language:.mandarin,quality:2)
    static let english = FilmVoiceCasting.Voice(id:"rms",name:"rms",language:.english,quality:1)
    static let otherEnglish = FilmVoiceCasting.Voice(id:"slt",name:"slt",language:.english,quality:1)
    static let available = TaskLocal(wrappedValue:[b,otherEnglish,english,a])
}
enum DiagLog {
    static func note(_ category:String,_ message:String) {
    }
    static func error(_ category:String,_ message:String) {
        if GLM54LiveTest.enabled,category=="制作" { GLM54LiveTest.rejection(message) }
    }
    static func step(_ category:String,_ message:String) {}
    static func redacted(_ text:String) -> String { "" }
}
enum ProjectStore {
    static var audioDirectory:URL { URL(fileURLWithPath:ProcessInfo.processInfo.environment["FILM_AGENT_SCRATCH"]!,isDirectory:true) }
}
struct ExportOptions {
    enum Format { case mp4 }
    var format = Format.mp4
    var fps = 30
    var scale = 0.5
    var includeAudio = false
    var highQualityMP4 = false
}

enum AudioMixFiles {
    static func render(_ mix:AudioArrangement,duration:Double,preview:Bool) async throws -> (url:URL,track:AudioTrack) {
        let folder = ProjectStore.audioDirectory
        let output = try AudioMixEngine.render(mix,duration:duration) { source,window,append in
            let url = folder.appendingPathComponent(source.fileName)
            guard let pcm = VoiceSamples.readWAV(url,sampleRate:48_000), pcm.count >= window.upperBound else { throw DirectionFailure("audio test read") }
            try append(pcm[window].flatMap { [$0,$0] })
        }
        let url = folder.appendingPathComponent("score-\(UUID()).wav")
        try output.write(to:url)
        return (url,AudioTrack(fileName:url.lastPathComponent,displayName:"Mix",duration:duration))
    }
}

final class FilmAgentMedia {
    var project: Project?
    func prepare(_ project:Project) throws {
        try StandaloneSVG.check(project)
        if GLM54LiveTest.enabled { try GLM54LiveTest.inspect(project) }
        self.project = project
    }
    func sample(_ frame:Int) throws -> Data {
        guard let p = project else { throw DirectionFailure("Missing film") }
        let time = p.frameClock.seconds(frame)
        let pose = Pose(project:p,time:time)
        guard p.layers.contains(where:{pose.isVisible($0)}) else { throw DirectionFailure("Missing actors") }
        let sample=try StandaloneSVG.encode(p,time:time)
        // Retain the exact bytes sent to the preview, without a second
        // render or any changes to the story, model replies or project.
        let env=ProcessInfo.processInfo.environment
        if GLM54LiveTest.enabled {
            if let path=env["ANIMUSE_GLM54_PREVIEWS"],!path.isEmpty {
                let folder=URL(fileURLWithPath:path,isDirectory:true)
                let file=folder.appendingPathComponent("frame-\(frame)-\(UUID().uuidString).svg")
                try sample.write(to:file,options:.withoutOverwriting)
            }
        } else if env["ANIMUSE_SUMMIT_ONLY"]=="1",let file=env["ANIMUSE_SUMMIT_FRAME"],!file.isEmpty,
           frame==Int(env["ANIMUSE_SUMMIT_INDEX"] ?? "89") {
            try sample.write(to:URL(fileURLWithPath:file),options:.withoutOverwriting)
        }
        return sample
    }
    func release() { project = nil }

    static func command(_ arguments: [String]) throws -> Data {
        let task = Process(), pipe = Pipe()
        task.executableURL = URL(fileURLWithPath:"/usr/bin/env")
        task.arguments = arguments
        task.standardOutput = pipe
        try task.run()
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        task.waitUntilExit()
        guard task.terminationStatus == 0 else { throw DirectionFailure("host encode/read failed") }
        return data
    }

    static func verifySound(_ url:URL,reference:URL,starts:[Int]) async throws -> FilmSoundDeliveryAudit.Receipt {
        typealias Audit = FilmSoundDeliveryAudit
        guard let original = VoiceSamples.readWAV(reference,sampleRate:48_000,channels:2) else {
            throw Audit.Problem.source
        }
        var check = try Audit.Check(reference:original,frames:starts.last ?? 0)
        let info = try command(["ffprobe","-v","error","-select_streams","a:0","-show_frames",
                                "-show_entries","frame=best_effort_timestamp_time,nb_samples,pkt_duration_time,duration_time",
                                "-of","json",url.path])
        let decoded = try command(["ffmpeg","-v","error","-xerror","-threads","1","-i",url.path,
                                   "-map","0:a:0","-vn","-c:a","pcm_s16le","-f","s16le","-"])
        let json = try JSONSerialization.jsonObject(with:info) as? [String:Any]
        guard let packets = json?["frames"] as? [[String:Any]] else { throw Audit.Problem.decode }
        try decoded.withUnsafeBytes { bytes in
            let pcm = bytes.bindMemory(to:Int16.self)
            guard bytes.count.isMultiple(of:4), pcm.count == bytes.count/2 else { throw Audit.Problem.decode }
            var cursor = 0
            for packet in packets {
                try Task.checkCancellation()
                guard let text = packet["best_effort_timestamp_time"] as? String, let time = Double(text),
                      let size = packet["nb_samples"] as? Int, size > 0, size <= (pcm.count-cursor)/2
                else { throw Audit.Problem.decode }
                let start = try Audit.tick(time)
                let visible: Int
                if let span = (packet["duration_time"] ?? packet["pkt_duration_time"]) as? String, let duration = Double(span) {
                    let count = try Audit.tick(duration)
                    guard count >= 0 else { throw Audit.Problem.clock }
                    visible = min(count,size)
                } else { visible = size }
                try check.append(UnsafeBufferPointer(rebasing:pcm[cursor..<(cursor+2*size)]),at:start,visible:0..<visible)
                cursor += 2*size
            }
            guard cursor == pcm.count else { throw Audit.Problem.decode }
        }
        return try check.finish(starts:starts)
    }

    static func verify(_ url:URL,duration:Double,audio:Bool,starts:[Int],
                       preview:[Int:[UInt8]] = [:]) async throws -> [FilmShotPictureAudit.Finding] {
        let data = try command(["ffprobe","-v","error","-count_frames","-show_streams","-show_frames",
                                "-show_entries","frame=media_type,best_effort_timestamp_time:stream","-of","json",url.path])
        let json = try JSONSerialization.jsonObject(with:data) as? [String:Any]
        let streams = json?["streams"] as? [[String:Any]] ?? []
        let videos = streams.filter { $0["codec_type"] as? String == "video" }
        let sounds = streams.filter { $0["codec_type"] as? String == "audio" }
        guard videos.count == 1, sounds.count == (audio ? 1 : 0),
              videos.first?["width"] as? Int == 1920, videos.first?["height"] as? Int == 1080,
              videos.first?["nb_read_frames"] as? String == String(Int(duration*24)),
              videos.first?["r_frame_rate"] as? String == "24/1",
              !audio || (sounds.first?["sample_rate"] as? String == "48000" && sounds.first?["channels"] as? Int == 2)
        else { throw DirectionFailure("Host ffprobe failed") }
        var audit = try FilmDeliveryAudit(duration:duration)
        let samples = Set(try audit.samples(starts:starts))
        guard let frames = json?["frames"] as? [[String:Any]] else { throw FilmDeliveryAudit.Problem.timestamp }
        var presentation = [Int]()
        for frame in frames where frame["media_type"] as? String == "video" {
            guard let text = frame["best_effort_timestamp_time"] as? String, let stamp = Double(text)
            else { throw FilmDeliveryAudit.Problem.timestamp }
            presentation.append(try audit.record(stamp))
        }
        try audit.finish()
        // FFmpeg's decoded output comes in presentation order. Bind it to
        // the separately verified stamps, never to the editable SVG source.
        guard presentation == Array(0..<audit.frameCount) else { throw FilmDeliveryAudit.Problem.timestamp }
        let size = "\(FilmShotPictureAudit.width):\(FilmShotPictureAudit.height)"
        let pixels = try command(["ffmpeg","-v","error","-threads","2","-i",url.path,
                                  "-an","-vf","scale="+size+":flags=area,format=rgba",
                                  "-vsync","0","-threads","1","-f","rawvideo","-pix_fmt","rgba","-"])
        let stride = FilmShotPictureAudit.byteCount
        guard pixels.count == audit.frameCount*stride else { throw FilmDeliveryAudit.Problem.shots }
        var pictures = [Int:[UInt8]]()
        var allSolids = Array<FilmShotPictureAudit.Kind?>(repeating:nil,count:audit.frameCount)
        var motion = Array<FilmShotPictureAudit.MotionSignature?>(repeating:nil,count:audit.frameCount)
        for frame in presentation {
            try Task.checkCancellation()
            let thumbnail = Array(pixels[(frame*stride)..<((frame+1)*stride)])
            allSolids[frame] = FilmShotPictureAudit.solid(thumbnail)
            if allSolids[frame] == nil { motion[frame] = FilmShotPictureAudit.MotionSignature.make(thumbnail) }
            if samples.contains(frame) { pictures[frame] = thumbnail }
        }
        return try FilmShotPictureAudit.review(audit:audit,starts:starts,pictures:pictures,allSolids:allSolids,motion:motion)
    }

    static func export(_ film:Project, to folder:URL) async throws -> URL {
        let media = FilmAgentMedia()
        let fm = FileManager.default
        try fm.createDirectory(at:folder,withIntermediateDirectories:true)
        let source = film.audio.map { ProjectStore.audioDirectory.appendingPathComponent($0.fileName) }
        let pack = folder.appendingPathComponent("Film.animuse-pack")
        try ProjectPack.save(film,audioURL:source,to:pack,sourceDirectory:ProjectStore.audioDirectory)
        let reopened = try ProjectPack.loadSources(Data(contentsOf:pack))
        guard film == reopened.project else { throw DirectionFailure("reopened film changed") }
        try media.prepare(reopened.project)
        let frames = Int(film.duration * 24)
        var samples = Set<Data>()
        for frame in 0..<frames {
            try Task.checkCancellation()
            let svg = try media.sample(frame)
            samples.insert(svg)
            try svg.write(to:folder.appendingPathComponent(String(format:"%04d.svg",frame)))
        }
        guard samples.count > frames*9/10 else { throw DirectionFailure("still frames") }
        let url = folder.appendingPathComponent("Film.mp4")
        var args = ["ffmpeg","-v","error","-threads","2","-framerate","24","-i",folder.appendingPathComponent("%04d.svg").path]
        if let pcm = reopened.audio {
            let audio = folder.appendingPathComponent("Score.wav")
            try pcm.write(to:audio)
            args += ["-i",audio.path,"-c:a","aac","-b:a","192k"]
        }
        args += ["-threads","2","-c:v","libx264","-preset","veryfast","-crf","17","-pix_fmt","yuv420p","-movflags","+faststart","-t",String(film.duration),url.path]
        _ = try command(args)
        print("Host proof · \(frames) native SVG frames, \(samples.count) unique, \(film.layers.count) layers · pack reopened before FFmpeg")
        return url
    }
}

@MainActor
final class AppModel {
    struct Queue { var isRunning = false }
    var project = Project(name:"先前工程 secret-project") {
        didSet {
            if filmAgent.hasDrawingHold { filmConfigurationID = UUID() }
            filmDubbingHold = nil
        }
    }
    var revision = 0, documentEpoch = UUID()
    var isPlaying = false, chatBusy = true, isPlanning = false, inputActive = false
    var isRecording = false, baking = false, filmInstallationInProgress = false
    var pendingStudioReview: UUID?, pendingStudioHandoff: UUID?, speechTask:Task<Void,Never>?
    private(set) var filmConfigurationID = UUID()
    var plannerKind = PlannerKind.builtin { didSet { if oldValue != plannerKind { filmConfigurationID = UUID() } } }
    var cloudProvider = CloudProvider.openAI { didSet { if oldValue != cloudProvider { filmConfigurationID = UUID() } } }
    var cloudAPIKey = "token-test-only" { didSet { if oldValue != cloudAPIKey { filmConfigurationID = UUID() } } }
    var cloudModel = "test" { didSet { if oldValue != cloudModel { filmConfigurationID = UUID() } } }
    var cloudBaseURL = "https://example.invalid/v1" { didSet { if oldValue != cloudBaseURL { filmConfigurationID = UUID() } } }
    func cloudGeneration(for model:String) -> CloudWire.Generation {
        if GLM54LiveTest.enabled {
            // Use the same service-level choices as the application.
            // The story and all artistic choices still enter as prose.
            // Opted-in visual runs use the app's initial reasoning
            // selection. Full plates keep the production time limit.
            // Explicit 0/1 still selects fast/standard for comparisons.
            let selection=ProcessInfo.processInfo.environment["ANIMUSE_GLM_STANDARD"]
            let standard=selection.map { $0=="1" } ?? GLM54LiveTest.ownInk
            return .init(reasoning:standard ? .standard : .fast,requiredMaxTokens:CloudWire.GLM54Messages.outputBudget)
        }
        return .init(requiredMaxTokens:64000)
    }
    var detectedModels: [String] = [] {
        didSet {
            if cloudModel.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty,
               CloudWire.pickModel(oldValue) != CloudWire.pickModel(detectedModels) { filmConfigurationID = UUID() }
        }
    }
    var miMoConfigurationVersion = UUID()
    var miMoVoice = "茉莉"
    #if ANIMUSE_GLM_LIVE
    var miMoAPIKey = ""
    #else
    var miMoAPIKey = MiMoOfflineProtocol.testKey
    #endif
    var effectivePlannerKind: PlannerKind { plannerKind }
    var filmAgentTask: Task<Void,Never>?, filmAgentExportID: UUID?
    var filmDubbingHold: FilmDubbingHold?
    var filmAgent = FilmAgentState() {
        didSet {
            if let data = filmAgent.preview, oldValue.preview != data { previews.insert(data) }
            if let study=filmAgent.inkStudy,oldValue.inkStudy != study,filmAgent.canvasPreview==study.png {
                shownStudies.append(study)
            }
            if let value = filmAgent.progress, oldValue.progress != value { fractions.append(value) }
        }
    }
    var previews = Set<Data>(), fractions = [Double]()
    var shownStudies=[FilmAgentState.InkStudy]()
    var renderQueue = Queue(), exportTask: Task<Void,Never>?, exportEpoch = UUID(), exportResult: URL?
    var exportMessage: String?; var notes:[String] = []
    var chatBook = ChatTaskBook(), chatCloudScope = UUID(), previewScenario: String?
    var activeChatSessionID: UUID { chatBook.activeID }
    func chatTaskDidChange() {}
    var chatDraft = "" {
        didSet {
            if !chatBusy && oldValue != chatDraft {
                if filmAgent.hasDrawingHold { filmAgent = FilmAgentState() }
                filmDubbingHold = nil
            }
        }
    }
    var failureAtSave = false, outputFolder: URL?, waitForCancel = false
    var commits = 0, optionsUsed:ExportOptions?
    func fitView() {}
    func play() { isPlaying = true }
    func pause() { isPlaying = false }
    func assistantNote(_ text:String) { notes.append(text) }
    func createDocument(_ p:Project, carryingChat:Bool = false) -> Bool {
        precondition(carryingChat)
        guard !failureAtSave else { return false }
        precondition((try? ProjectFile.validate(p)) != nil)
        documentEpoch = UUID(); project = p; revision += 1; commits += 1; exportResult = nil
        return true
    }
    func startExport(options:ExportOptions) {
        optionsUsed = options
        exportEpoch = UUID()
        let ticket = exportEpoch
        exportTask = Task {
            defer { if exportEpoch == ticket { exportTask = nil } }
            if waitForCancel { try? await Task.sleep(nanoseconds:2_000_000_000) }
            guard !Task.isCancelled, let folder = outputFolder else { return }
            do {
                let url = try await FilmAgentMedia.export(project,to:folder)
                if exportEpoch == ticket { exportResult = url }
            } catch { print("Host export failed: \(error)") }
        }
    }
    nonisolated static func availableFilmVoices() -> [FilmVoiceCasting.Voice] { HostVoiceInventory.available.get() }

    func cancelExport() { exportTask?.cancel(); exportEpoch = UUID(); exportTask = nil; exportResult = nil }
    nonisolated static func renderSpeech(_ line:String,style:String,sampleRate:Double,
                                         timing:FilmSpeechTiming.Capture? = nil) async throws -> [Float] {
        #if ANIMUSE_GLM_LIVE
        throw DirectionFailure("在线预演不合成配音。")
        #else
        let fixtures = [(DrawnVoiceFixture.lines,"ANIMUSE_DRAWN_DIALOGUE_EXPORT"),
                        (ReverseShotFixture.lines,"ANIMUSE_REVERSE_SHOT_EXPORT")]
        for (lines, option) in fixtures {
            guard let role = lines.firstIndex(of:line) else { continue }
            if let path = ProcessInfo.processInfo.environment[option], !path.isEmpty {
                // Fixed, allowlisted test lines only, not user-controlled filter syntax.
                guard let voice = FilmVoiceCasting.current.get()?.voice.id, ["rms","slt"].contains(voice) else {
                    throw DirectionFailure("Missing Flite voice assignment")
                }
                let pcm = try FilmAgentMedia.command(["ffmpeg","-v","error","-threads","1","-f","lavfi","-i",
                    "flite=text="+lines[role]+":voice="+voice,"-ac","1","-ar","48000","-f","s16le","-"])
                return pcm.withUnsafeBytes { $0.bindMemory(to:Int16.self).map { Float(Int16(littleEndian:$0))/32768 } }
            }
            // Core coverage must also work on hosts without libflite.
            return (0..<24_000).map { i in
                let level = [0.20,0,0.48,0.74,0,0.31][i/4000]
                return Float(level * sin(Double(i) * (0.045+Double(role)*0.02)))
            }
        }
        if ["马，乌。","乌，马。"].contains(line) {
            // Equal RMS throughout /m/, /a/ and /u/; NOT synthesized speech.
            // The 24 kHz Float32 source and 160-sample prefix at 48 kHz
            // deliberately differ from the edited movie / mixer clock.
            let forward = line == "马，乌。"
            let order = forward ? [(80,"m"),(4080,"a"),(8080,"sil"),(10080,"u"),(14080,"sil")]
                                : [(80,"u"),(4080,"sil"),(6080,"m"),(10080,"a"),(14080,"sil")]
            timing?.pcm(frames:8_000,channels:1,bytesPerFrame:4,rate:24_000,converted:16_000)
            for (offset,phone) in order { timing?.add(.sound(phone),atByte:offset*4) }
            timing?.pcm(frames:8_000,channels:1,bytesPerFrame:4,rate:24_000,converted:16_000)
            var pcm = [Float](repeating:0,count:32_000)
            for n in 0..<28_000 {
                if (forward ? 16_000..<20_000 : 8_000..<12_000).contains(n) { continue }
                pcm[n+160] = Float(0.25*sin(Double(n)*(forward ? 288.0 : 480.0)*2*Double.pi/48_000.0))
            }
            return pcm
        }
        if line == "听见了" {
            // One identical line for every speaker. Only the bound voice
            // and pitch determine this fixture's samples, never the words.
            guard let take = FilmVoiceCasting.current.get(), HostVoiceInventory.available.get().contains(take.voice) else {
                throw DirectionFailure("No local casting")
            }
            if style.isEmpty { return Array(repeating:0.2,count:48000*7) } // require the same casting on a fast retry
            let hz = (take.voice.id == "a" ? 400.0 : 600.0) * Double(take.pitch)
            let level = Double(take.volume) / 3
            return (0..<24_000).map { Float(level * sin(2 * .pi * hz * Double($0) / sampleRate)) }
        }
        if line == "一路有光" {
            return (0..<24000).map { Float(sin(Double($0) * 0.05) * 0.3) }
        }
        if line == "长句放不进去" { return Array(repeating:0.2,count:96_000) }
        if line == "等待取消" { try await Task.sleep(nanoseconds:8_000_000_000) }
        let frequencies = ["当前工程的灯，别熄灭。":340.0, "不要导出？这句只是台词。":620, "海风在路上。":910]
        guard let hz = frequencies[line] else { throw DirectionFailure("Unexpected speech") }
        return (0..<24_000).map { i in
            // PCM fixture, not speech. Distinct pitches + silences prove
            // routing, role timing and no bleed through neighboring switches.
            let amplitude = [0.20,0,0.48,0.74,0,0.31][i/4000]
            return Float(amplitude * sin(Double(i) * hz * 2 * .pi / sampleRate))
        }
        #endif
    }
}

#if compiler(>=6.2)
/// The app runs the synchronous scene compiler on a thread with an 8 MB stack
/// (`FilmStageExecutor` in AppModel+FilmAgent.swift, compiled out under
/// ANIMUSE_FILM_HOST). The host must give the same job the same room: Swift's
/// cooperative threads have 512 KB and a -Onone nested solve overflows them.
private final class FilmStageExecutor: SerialExecutor, @unchecked Sendable {
    private let lock = NSLock()
    private var queue = [UnownedJob]()
    private var active = false

    func enqueue(_ job: UnownedJob) {
        lock.lock()
        queue.append(job)
        if active { lock.unlock(); return }
        active = true
        lock.unlock()
        let thread = Thread { [self] in
            while let next = dequeue() {
                #if canImport(ObjectiveC)
                autoreleasepool { next.runSynchronously(on: asUnownedSerialExecutor()) }
                #else
                next.runSynchronously(on: asUnownedSerialExecutor())
                #endif
            }
        }
        thread.name = "AnimuseHarness.FilmStage"
        thread.qualityOfService = .userInitiated
        thread.stackSize = 8*1024*1024
        thread.start()
    }

    private func dequeue() -> UnownedJob? {
        lock.lock()
        defer { lock.unlock() }
        guard !queue.isEmpty else { active = false; return nil }
        return queue.removeFirst()
    }
}

private let harnessStageExecutor = FilmStageExecutor()

extension FilmStageCompiler {
    nonisolated var unownedExecutor: UnownedSerialExecutor { harnessStageExecutor.asUnownedSerialExecutor() }
}
#endif

#if ANIMUSE_GLM_LIVE
@main @MainActor
enum LiveFilmHost {
    static func main() async {
        setvbuf(stdout, nil, _IOLBF, 0)
        guard GLM54LiveTest.enabled else { exit(2) }
        do { try await GLM54LiveTest.run() }
        catch {
            // Do not echo provider text, request headers or the credential.
            print("FAIL online GLM-5.4 · no verified preview")
            exit(1)
        }
    }
}
#endif
