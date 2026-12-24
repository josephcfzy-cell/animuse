#!/usr/bin/env bash
# Run the production brush math without SwiftUI, media export or a model.
set -euo pipefail
cd "$(dirname "$0")/.."
scratch=$(mktemp -d)
trap 'rm -rf "$scratch"' EXIT

{
    sed -n '1,/^}/p' Animuse/Core/Geometry.swift
    sed -n '/^enum DirectorPen {/ , /^    static let instructions/ { /^    static let instructions/!p; }' Animuse/App/DirectorArt.swift
    echo '}'
    cat <<'SWIFT'
// A sampled crossing test at preview resolution. Adjacent edges share their
// endpoint deliberately. A proper crossing can cut a hole in the painted tip.
func crosses(_ points:[Vec2]) -> Bool {
    var sampled=[points[0]]
    for i in stride(from:0,to:points.count-1,by:3) {
        for n in 1...16 {
            let t=Double(n)/16
            let a=points[i].lerp(points[i+1],t)
            let b=points[i+1].lerp(points[i+2],t)
            let c=points[i+2].lerp(points[i+3],t)
            sampled.append(a.lerp(b,t).lerp(b.lerp(c,t),t))
        }
    }
    func side(_ a:Vec2,_ b:Vec2,_ c:Vec2) -> Double { (a-b).perpendicular.dot(c-b) }
    for i in 3..<sampled.count {
        let a=sampled[i-1],b=sampled[i]
        for j in 1..<(i-1) where j>1 || i<sampled.count-1 {
            let c=sampled[j-1],d=sampled[j]
            if side(a,b,c)*side(a,b,d) < -1e-10 && side(c,d,a)*side(c,d,b) < -1e-10 { return true }
        }
    }
    return false
}
for pen in [DirectorPen.Nib.cel,.wash,.marker] {
    var short=0
    for x in stride(from:5,through:95,by:5) {
        for y in stride(from:-45,through:45,by:5) {
            for width in [2,4,6,8] {
                let path=pen.accent(0,0,x,y,100,0,width)
                let coords=path.split(separator:" ").compactMap { Double($0) }
                precondition(coords.count==14 && coords.allSatisfy(\.isFinite))
                let pts=stride(from:0,to:14,by:2).map { Vec2(coords[$0],coords[$0+1]) }
                precondition(pts.first==pts.last && pts[3]==Vec2(100,0) && !crosses(pts))
                precondition(pts[1].y>pts[5].y && pts[2].y>pts[4].y)
                short+=1
            }
        }
    }
    for (x,y,end,width) in [(0,4,17,4),(30,66,80,5),(48,30,120,6),(20,4,60,10)] {
        precondition(pen.accent(0,0,x,y,end,0,width)==pen.stroke(0,0,x,y,end,0,width))
    }
    print("PASS \(pen) \(short) tapered sleeve marks")
    var rows=0
    for x in stride(from:5,through:95,by:5) {
        for y in stride(from:-140,through:140,by:10) {
            for width in [2,6,10,18,24] {
                let row=pen.stroke(0,0,x,y,100,0,width)
                let coords=row.split(separator:" ").compactMap { Double($0) }
                precondition([26,50].contains(coords.count) && coords.allSatisfy(\.isFinite))
                let pts=stride(from:0,to:coords.count,by:2).map { Vec2(coords[$0],coords[$0+1]) }
                precondition(pts.first==pts.last && pts.contains(Vec2(100,0)))
                precondition(!crosses(pts),"crossing \(pen), control (\(x), \(y)), width \(width)")
                rows+=1
            }
        }
    }
    print("PASS \(pen) \(rows) pressure strokes")
}
SWIFT
} > "$scratch/main.swift"
swiftc -O "$scratch/main.swift" -o "$scratch/probe"
"$scratch/probe"
