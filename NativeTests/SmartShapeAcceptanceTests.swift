import XCTest
@testable import Animuse

/// Must run against a Metal-capable Apple destination. This is intentionally
/// separate from the CPU/HTML and standalone SVG evidence.
final class SmartShapeAcceptanceTests: XCTestCase {
    func testLiveSmartEffectsPreserveAuthoredKeys() throws {
        var p = Project(name:"Live effect dials")
        p.duration = 2; p.fps = 24; p.canvasWidth = 320; p.canvasHeight = 192
        let art = VectorArt(shapes:[VectorShape(fillHex:"#FFFFFF",commands:Shapes.rect(Rect(minX:80,minY:60,maxX:180,maxY:120)))])
        var layer = Layer(name:"Tile",kind:.vector,art:art,bounds:art.bounds)
        var fx = LayerEffects(); fx.glow = true; fx.glowRadius = 4
        fx.shadow = true; fx.shadowOffset = Vec2(2,3); fx.outline = true; fx.outlineWidth = 2
        layer.effects = fx
        let driver = Bone(name:"FX dial"), second = Bone(name:"FX trim")
        p.layers = [layer]; p.bones = [driver,second]
        for (property,delta) in [(SmartProperty.effectBlur,12.0),(.effectGlowRadius,20),(.effectOutlineWidth,8),(.effectShadowBlur,16),(.effectShadowX,30),(.effectShadowY,-20)] {
            try p.setSmartChannel(target:layer.id,driver:driver.id,property:property,angle:60,delta:delta)
        }
        try p.setSmartChannel(target:layer.id,driver:second.id,property:.effectBlur,angle:60,delta:4)
        try p.keySmartDriver(driver:driver.id,angle:0,time:0)
        try p.keySmartDriver(driver:driver.id,angle:60,time:2)
        try p.keySmartDriver(driver:second.id,angle:60,time:2)
        let decoded = try ProjectFile.decode(JSONEncoder().encode(p))
        XCTAssertEqual(decoded,p)
        XCTAssertEqual(decoded.layer(layer.id)?.effects,fx)
        let neutral = Pose(project:decoded,time:0).evaluatedEffects(layer)
        let peak = Pose(project:decoded,time:2).evaluatedEffects(layer)
        XCTAssertEqual(neutral.blur,0,accuracy:0.001)
        XCTAssertEqual(peak.blur,16,accuracy:0.001)
        XCTAssertEqual(peak.glowRadius,24,accuracy:0.001)
        XCTAssertEqual(peak.outlineWidth,10,accuracy:0.001)
        XCTAssertEqual(peak.shadowBlur,28,accuracy:0.001)
        XCTAssertEqual(peak.shadowOffset.x,32,accuracy:0.001)
        XCTAssertEqual(peak.shadowOffset.y,-17,accuracy:0.001)
        XCTAssertEqual(neutral.padding,peak.padding,accuracy:0.001)
        let renderer = try XCTUnwrap(Renderer.make())
        renderer.prepare(project:decoded)
        let first = try XCTUnwrap(renderer.renderBGRA(project:decoded,time:0,width:320,height:192))
        let last = try XCTUnwrap(renderer.renderBGRA(project:decoded,time:2,width:320,height:192))
        XCTAssertNotEqual(first,last)
        XCTAssertEqual(first,try XCTUnwrap(renderer.renderBGRA(project:decoded,time:0,width:320,height:192)))
    }

    func testSignedCorrectivesInMetal() throws {
        var p = Project(name: "Signed shapes")
        p.duration = 2; p.fps = 24; p.canvasWidth = 320; p.canvasHeight = 192
        p.transparentBackground = false; p.backgroundHex = "#0A1530"
        let shape = VectorShape(fillHex: "#FFD851", commands: Shapes.polygon([
            Vec2(48,68), Vec2(160,68), Vec2(160,108), Vec2(48,108)
        ]))
        let art = VectorArt(shapes: [shape])
        let layer = Layer(name: "Canvas", kind: .vector, art: art, bounds: art.bounds)
        let a = Bone(name: "Width"), b = Bone(name: "Lift")
        p.layers = [layer]; p.bones = [a,b]
        for (angle, delta) in [(-60.0,-20.0),(30,30),(60,80)] {
            try p.setSmartShape(layerID: layer.id, driver: a.id, angle: angle,
                                indices: [1,2], deltas: [Vec2(delta,0), Vec2(delta,0)])
        }
        try p.setSmartShape(layerID: layer.id, driver: b.id, angle: 40, indices: [0,1,2],
                            deltas: [Vec2(0,-32),Vec2(12,-32),Vec2(12,0)])
        try p.keySmartDriver(driver: a.id, angle: -60, time: 0)
        try p.keySmartDriver(driver: a.id, angle: 60, time: 2)
        try p.keySmartDriver(driver: b.id, angle: 40, time: 2)
        let decoded = try ProjectFile.decode(JSONEncoder().encode(p))
        XCTAssertEqual(decoded, p)
        let renderer = try XCTUnwrap(Renderer.make())
        XCTAssertNil(renderer.setupError)
        renderer.prepare(project: decoded)
        for (frame, right, top) in [(0,140,68), (24,166,52), (36,199,44), (48,252,36), (0,140,68)] {
            let pixels = try XCTUnwrap(renderer.renderBGRA(project: decoded, time: Double(frame) / 24, width: 320, height: 192))
            XCTAssertEqual(pixels.count, 320*192*4)
            let xs = (0..<320).filter { pixels[(90*320+$0)*4+1] > 120 }
            let ys = (0..<192).filter { pixels[($0*320+70)*4+1] > 120 }
            XCTAssertEqual(Double(try XCTUnwrap(xs.first)), 48, accuracy: 1.5)
            XCTAssertEqual(Double(try XCTUnwrap(xs.last) + 1), Double(right), accuracy: 1.5)
            XCTAssertEqual(Double(try XCTUnwrap(ys.first)), Double(top), accuracy: 1.5)
            XCTAssertEqual(Double(try XCTUnwrap(ys.last) + 1), 108, accuracy: 1.5)
        }
        try verifyPaintInMetal(renderer)
        try verifyScopedPaintInMetal(renderer)
        try verifyLensInMetal(renderer)
    }

    // Run inside the existing mandatory signed-correctives case: this should
    // fail a device run that only evaluated points but reused a stale texture.
    private func verifyPaintInMetal(_ renderer:Renderer) throws {
        var p = Project(name:"Signed pigment")
        p.duration = 2; p.fps = 24; p.canvasWidth = 320; p.canvasHeight = 192
        p.transparentBackground = false; p.backgroundHex = "#000000"
        let tile = VectorShape(fillHex:"#2040D0",strokeHex:"#30F040",strokeWidth:4,
                               commands:Shapes.rect(Rect(minX:34,minY:44,maxX:126,maxY:148)))
        let ramp = Gradient(stops:[.init(offset:0,hex:"#000000"),.init(offset:1,hex:"#FFFFFF")],
                            start:Vec2(0,0.5),end:Vec2(1,0.5))
        let card = VectorShape(fillHex:"#FFFFFF",commands:Shapes.rect(Rect(minX:170,minY:46,maxX:270,maxY:146)),gradient:ramp)
        let art = VectorArt(shapes:[tile,card])
        let layer = Layer(name:"Paint",kind:.vector,art:art,pivot:art.bounds.center,bounds:art.bounds)
        let light = Bone(name:"Light")
        p.layers = [layer]; p.bones = [light]
        for (k,d) in [(SmartProperty.fillR,176.0),(.fillB,-176),(.strokeWidth,16),(.rampRotation,90)] {
            try p.setSmartChannel(target:layer.id,driver:light.id,property:k,angle:60,delta:d)
        }
        try p.keySmartDriver(driver:light.id,angle:60,time:2)
        let opened = try ProjectFile.decode(JSONEncoder().encode(p))
        renderer.prepare(project:opened)
        for f in [0,48,24,0] {
            let pixels = try XCTUnwrap(renderer.renderBGRA(project:opened,time:Double(f)/24,width:320,height:192))
            func byte(_ x:Int,_ y:Int,_ c:Int) -> Int { Int(pixels[(y*320+x)*4+c]) }
            let redBlue = byte(76,96,2) - byte(76,96,0)
            if f == 0 { XCTAssertLessThan(redBlue,-110) }
            if f == 48 { XCTAssertGreaterThan(redBlue,110) }
            if f == 24 { XCTAssertLessThan(abs(redBlue),15) }
            let start = try XCTUnwrap((0..<75).first { byte($0,96,1) > 130 })
            XCTAssertEqual(Double(start),32-Double(f)/6,accuracy:1.5)
            let horizontal = byte(260,96,1)-byte(180,96,1)
            let vertical = byte(220,136,1)-byte(220,56,1)
            if f == 0 { XCTAssertGreaterThan(horizontal,120); XCTAssertLessThan(abs(vertical),10) }
            if f == 48 { XCTAssertGreaterThan(vertical,120); XCTAssertLessThan(abs(horizontal),10) }
        }
    }

    /// Left and right shapes share a base gradient, not their drivers. Probe
    /// the real final texture in both seek directions. BGRA order is explicit.
    private func verifyScopedPaintInMetal(_ renderer:Renderer) throws {
        var p = Project(name:"Scoped pigment")
        p.duration = 2; p.fps = 24; p.canvasWidth = 320; p.canvasHeight = 192
        p.transparentBackground = false; p.backgroundHex = "#000000"
        let ramp = Gradient(stops:[.init(offset:0,hex:"#202020"),.init(offset:1,hex:"#202020")],
                            start:Vec2(0,0.5),end:Vec2(1,0.5))
        func panel(_ x:Double) -> VectorShape {
            let path = Shapes.rect(Rect(minX:x,minY:42,maxX:x+120,maxY:150))
            var item = VectorShape(fillHex:"#FFFFFF",commands:path,gradient:ramp)
            item.paintStyle = PaintStyle(name:"Neutral",base:ramp)
            return item
        }
        let art = VectorArt(shapes:[panel(24),panel(176)])
        let layer = Layer(name:"Card",kind:.vector,art:art,pivot:art.bounds.center,bounds:art.bounds)
        let bone = Bone(name:"Lighting")
        p.layers = [layer]; p.bones = [bone]
        try p.setSmartChannel(target:layer.id,driver:bone.id,property:.fillR,angle:60,delta:190,scope:.init(shape:0,stop:0))
        try p.setSmartChannel(target:layer.id,driver:bone.id,property:.fillB,angle:-60,delta:190,scope:.init(shape:0,stop:1))
        try p.keySmartDriver(driver:bone.id,angle:-60,time:0)
        try p.keySmartDriver(driver:bone.id,angle:60,time:2)
        let opened = try ProjectFile.decode(JSONEncoder().encode(p))
        XCTAssertEqual(opened.layers.first?.art,art)
        renderer.prepare(project:opened)
        for f in [0,24,48,0] {
            let pixels = try XCTUnwrap(renderer.renderBGRA(project:opened,time:Double(f)/24,width:320,height:192))
            func redMinusBlue(_ x:Int) -> Int {
                let i = (96*320 + x)*4
                return Int(pixels[i+2]) - Int(pixels[i])
            }
            XCTAssertLessThan(abs(redMinusBlue(184)),10)
            XCTAssertLessThan(abs(redMinusBlue(288)),10)
            if f == 48 { XCTAssertGreaterThan(redMinusBlue(32)-redMinusBlue(136),100) }
            if f == 0 { XCTAssertLessThan(redMinusBlue(136),-100); XCTAssertLessThan(abs(redMinusBlue(32)),40) }
            if f == 24 { XCTAssertLessThan(abs(redMinusBlue(32)),10); XCTAssertLessThan(abs(redMinusBlue(136)),10) }
        }
    }

    /// Compare final Metal pixels with an analytic orbit on a 7 m marker.
    /// Then drive focus with the same control and verify the actual near and
    /// far chart contrast in both seek directions. A host parse is NOT a pass.
    private func verifyLensInMetal(_ renderer: Renderer) throws {
        var p = Project(name:"Smart camera")
        p.canvasWidth = 320; p.canvasHeight = 180; p.duration = 2.25; p.fps = 24
        p.transparentBackground = true
        let bone = Bone(name:"运镜")
        p.bones = [bone]
        let b = Rect(center:Vec2(112,90),size:Vec2(14,14))
        let tile = VectorArt(shapes:[VectorShape(fillHex:"#FF0000",commands:Shapes.rect(b))])
        var marker = Layer(name:"Marker",kind:.vector,art:tile,pivot:b.center,bounds:b)
        marker.planeDistance = 7
        p.layers = [marker]
        try Camera3DEdit.enable(true).apply(to:&p,at:0)
        try p.setSmartChannel(target:nil,driver:bone.id,property:.cameraOrbitYaw,angle:60,delta:20)
        try p.keySmartDriver(driver:bone.id,angle:60,time:2)
        let opened = try ProjectFile.decode(JSONEncoder().encode(p))
        renderer.prepare(project:opened)
        for frame in [0,24,48,0] {
            let bgra = try XCTUnwrap(renderer.renderBGRA(project:opened,time:Double(frame)/24,width:320,height:180))
            let x = (0..<320).filter { bgra[(320*90+$0)*4+3] > 128 }
            XCTAssertGreaterThan(x.count,12)
            let angle = Double(frame)/48 * 20 * Double.pi/180
            let focal = 160/tan(Double.pi/6), local = (112.0-160)*10/focal
            let depth = 10 + sin(angle)*local - 3*cos(angle)
            let expected = 160 + focal*(cos(angle)*local+3*sin(angle))/depth
            let center = (Double(try XCTUnwrap(x.first))+Double(try XCTUnwrap(x.last))+1)/2
            XCTAssertEqual(center,expected,accuracy:1.5)
        }

        p.layers = []
        p.camera.multiplane = MultiplaneCamera(aperture:0,perspective:0,focus:Track(defaultValue:2))
        for (origin,z) in [(34.0,2.0),(198.0,12.0)] {
            var strips = [VectorShape]()
            for column in 0..<10 {
                let x = origin+Double(column)*9
                let rect = Rect(minX:x,minY:60,maxX:x+4,maxY:133)
                strips.append(VectorShape(fillHex:"#FFFFFF",commands:Shapes.rect(rect)))
            }
            let art = VectorArt(shapes:strips)
            var chart = Layer(name:"Chart",kind:.vector,order:p.layers.count,art:art,bounds:art.bounds)
            chart.planeDistance = z
            p.layers.append(chart)
        }
        try PhotographicDepthEdit.apply(.lens(focalMM:120,fNumber:2.5,sensorMM:36),in:&p)
        try p.setSmartChannel(target:nil,driver:bone.id,property:.cameraFocus,angle:60,delta:10)
        try p.setSmartChannel(target:nil,driver:bone.id,property:.cameraIris,angle:60,delta:-1.1)
        let rack = try ProjectFile.decode(JSONEncoder().encode(p))
        renderer.prepare(project:rack)
        for frame in [0,48,0] {
            let bgra = try XCTUnwrap(renderer.renderBGRA(project:rack,time:Double(frame)/24,width:320,height:180))
            func contrast(_ x:Int) -> Int {
                let row = (x..<(x+64)).map { Int(bgra[(95*320+$0)*4+3]) }
                return (row.max() ?? 0) - (row.min() ?? 0)
            }
            XCTAssertGreaterThan(contrast(frame == 0 ? 48:215),220)
            XCTAssertLessThan(contrast(frame == 0 ? 215:48),55)
        }
    }
}
