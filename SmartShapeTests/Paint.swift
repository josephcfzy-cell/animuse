
// R13: evaluate signed paint controls against unmodified, keyed source paint.
// The reference coordinates here are closed form, not derived from SmartPaint.
func exercisePaintControls() throws {
    let start = checks
    var p = stage("光照 · 矢量修饰")
    p.backgroundHex = "#000000"
    let sun = Bone(name:"光照",head:Vec2(15,170))
    let bounce = Bone(name:"反射",head:Vec2(135,170))
    p.bones = [sun,bounce]
    let ramp = Gradient(stops:[.init(offset:0,hex:"#204060"),.init(offset:1,hex:"#8080A0")],
                        start:Vec2(0,0.5),end:Vec2(1,0.5))
    let end = Gradient(stops:[.init(offset:0,hex:"#405080"),.init(offset:1,hex:"#909090")],
                       start:Vec2(0,0.5),end:Vec2(1,0.5))
    let radial = Gradient(stops:[.init(offset:0,hex:"#406080"),.init(offset:1,hex:"#102030")],
                          start:Vec2(0.5,0.5),end:Vec2(0.65,0.5),radial:true,radius:0.5)
    let tile = VectorShape(fillHex:"#406080",strokeHex:"#2060B0",strokeWidth:4,
                            commands:Shapes.rect(Rect(minX:24,minY:28,maxX:108,maxY:116)))
    var stripe = VectorShape(fillHex:"#FFFFFF",commands:Shapes.rect(Rect(minX:130,minY:28,maxX:214,maxY:116)),gradient:ramp)
    stripe.paintStyle = PaintStyle(name:"海",base:ramp,keys:[PaintKey(time:2,gradient:end)])
    let disc = VectorShape(fillHex:"#FFFFFF",commands:Shapes.circle(center:Vec2(264,72),r:36),gradient:radial)
    var ribbon = VectorShape(fillHex:"#00000000",strokeHex:"#2060B0",strokeWidth:4,
                             commands:[.move(Vec2(28,152)),.line(Vec2(145,152)),.line(Vec2(292,152))])
    var ink = InkProfile()
    ink.stops = [InkStop(command:0,width:0,hex:"#2060B0"),InkStop(command:1,width:10,hex:"#2060B0"),
                 InkStop(command:2,width:4,hex:"#2060B0")]
    ribbon.ink = ink
    let layer = drawing("画稿",[tile,stripe,disc,ribbon])
    p.layers = [layer]
    let controls:[SmartProperty:Double] = [
        .fillR:112,.fillG:-32,.fillB:-64,.fillGain:-0.25,.strokeR:160,.strokeG:32,.strokeB:-112,
        .strokeGain:-0.5,.strokeWidth:16,.rampX:0.12,.rampY:-0.08,.rampRotation:90,.rampScale:0.2
    ]
    for k in SmartProperty.allCases where k.isPaint {
        try p.setSmartChannel(target:layer.id,driver:sun.id,property:k,angle:60,delta:controls[k]!)
        let before = p
        reject { try p.setSmartChannel(target:layer.id,driver:sun.id,property:k,angle:60,delta:99999) }
        reject { try p.setSmartChannel(target:layer.id,driver:sun.id,property:k,angle:60,delta:.nan) }
        check(before == p)
    }
    try p.setSmartChannel(target:layer.id,driver:bounce.id,property:.fillR,angle:-45,delta:16)
    try p.setSmartChannel(target:layer.id,driver:sun.id,property:.strokeWidth,angle:-60,delta:-6)
    try p.keySmartDriver(driver:sun.id,angle:60,time:2)
    try p.keySmartDriver(driver:bounce.id,angle:-45,time:2)
    check(p.layers[0].samplesVectorGeometry && p.layers[0].hasSmartPaint)
    check(p.layers[0].art == layer.art)
    for f in Array(0...48) + [35,1,48,0] {
        let u = Double(f)/48, pose = Pose(project:p,time:u*2)
        let sample = RenderInputs.pointFrame(layer:p.layers[0],pose:pose)!
        let shown = sample.art!.shapes
        let raw = layer.vectorArt(at:u*2)!
        check(shown[0].fillHex == HexColor.format(r:(64+128*u)/255,g:(96-32*u)/255,b:(128-64*u)/255,a:1-0.25*u))
        check(shown[0].strokeHex == HexColor.format(r:(32+160*u)/255,g:(96+32*u)/255,b:(176-112*u)/255,a:1-0.5*u))
        near(shown[0].strokeWidth,4+16*u)
        let v = Vec2(cos(.pi*u/2),sin(.pi*u/2))
        let c = Vec2(0.5+0.12*u,0.5-0.08*u), scale = 1+0.2*u
        let line = shown[1].gradient!, spot = shown[2].gradient!
        near(line.start!,c-v*(0.5*scale)); near(line.end!,c+v*(0.5*scale))
        near(spot.start!,c); near(spot.end!,c+v*(0.15*scale)); near(spot.radius!,0.5*scale)
        let live = HexColor.parse(raw.shapes[1].gradient!.fromHex)
        check(line.fromHex == HexColor.format(r:live.r+128*u/255,g:live.g-32*u/255,b:live.b-64*u/255,a:1-0.25*u))
        let posed = VectorPointPose(layer:p.layers[0],pose:pose)!
        near(posed.posed.shapes[3].ink!.stops[1].width,10+16*u)
        near(posed.posed.shapes[3].ink!.stops[0].width,0)
        check(shown.last?.fillHex == shown.first?.strokeHex)
        check(posed.local == raw && p.layers[0].art == layer.art)
        let masked = RenderInputs.pointFrame(layer:p.layers[0],pose:pose,excludingStrokes:true)!.art!.shapes
        check(masked[0].strokeHex == nil && masked.last?.opacity == 0)
    }
    let frames = [0,12,24,36,48]
    try publish(p,"paint-dial",frames:frames)
    for exclude in [false,true] {
        var matte = p
        matte.layers[0].visible = false
        var sheet = drawing("纸",[VectorShape(fillHex:"#FFFFFF",commands:Shapes.rect(Rect(minX:0,minY:0,maxX:320,maxY:192)))],order:1)
        sheet.installMaskStack([MaskStencil(source:layer.id,excludeStrokes:exclude ? true : nil)])
        matte.layers.append(sheet)
        try publish(matte,exclude ? "paint-fill" : "paint-mask",frames:frames)
    }
    let native = p
    try p.keySmartDriver(driver:sun.id,angle:-60,time:2)
    let value = RenderInputs.pointFrame(layer:p.layers[0],pose:Pose(project:p,time:2))!.art!.shapes
    near(value[0].strokeWidth,0.01)
    p = native
    var copy = stage("复制")
    _ = Clipboard.paste(Clipboard.copyLayer(layer.id,from:p,includeBones:true),into:&copy,layerOffset:.zero,boneOffset:.zero)
    check(Set(copy.layers[0].rigDriverIDs).isDisjoint(with:[sun.id,bounce.id]))
    let pose = Pose(project:copy,time:2)
    near(RenderInputs.pointFrame(layer:copy.layers[0],pose:pose)!.art!.shapes[0].strokeWidth,20)
    p.removeBone(sun.id)
    check(p.layers[0].smartChannels?.count == 1 && p.layers[0].smartChannels?.first?.driver == bounce.id)
    p.removeBone(bounce.id)
    check(!p.layers[0].hasSmartPaint && p.layers[0].art == layer.art)
    var missing = legacy
    reject { try missing.setSmartChannel(target:id,driver:a,property:.strokeWidth,angle:30,delta:7) }
    reject { try missing.setSmartChannel(target:id,driver:a,property:.rampScale,angle:30,delta:1) }
    check(missing == legacy)
    var bad = native
    bad.layers[0].kind = .group
    reject { try ProjectFile.validate(bad) }
    print("PASS R13 \(checks-start) checks: 13 vector paint channels, signed additive controllers, sampled gradient, pressure tips, masks, clipboard and pack")
}
try exercisePaintControls()

// Existing editable character and source gradients. The new controller varies
// the light while the two independent fin controls retain their original keys.
func illuminatedKoi() throws {
    var scene = moon
    scene.name = "月下锦鲤 · 光影拨杆"
    let light = Bone(name:"映月",head:Vec2(415,380),length:58)
    scene.bones.append(light)
    let hero = scene.layers[1].id
    for (k,d) in [(SmartProperty.fillR,-77.0),(.fillG,-35),(.fillB,52),(.rampRotation,-68),(.rampX,-0.15),(.strokeB,84),(.strokeWidth,0.8)] {
        try scene.setSmartChannel(target:hero,driver:light.id,property:k,angle:-60,delta:d)
    }
    for (k,d) in [(SmartProperty.fillG,16.0),(.fillB,-18),(.rampRotation,30),(.strokeWidth,0.3)] {
        try scene.setSmartChannel(target:hero,driver:light.id,property:k,angle:60,delta:d)
    }
    for (i,angle) in [-60.0,60.0,-60.0].enumerated() {
        try scene.keySmartDriver(driver:light.id,angle:angle,time:Double(i)*1.5,easing:.easeInOut)
    }
    check(scene.layers[1].smartShapes == moon.layers[1].smartShapes && scene.layers[1].art == moon.layers[1].art)
    try publish(scene,"Koi-Light",frames:[0,12,24,36,48,60])
}
try illuminatedKoi()
