import Foundation

/// The filenames intentionally never use user-controlled OBJ tokens, path
/// components, document metadata or layer names. Timing is in the mesh clock.
enum MeshPackage {
    static func build(_ mesh:MeshStage) throws -> Data {
        try mesh.validate()
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".zip")
        defer { try? FileManager.default.removeItem(at:tmp) }
        let writer = try ZipWriter(url:tmp)
        var used = 0
        func add(_ name:String,_ data:Data) throws {
            try Task.checkCancellation()
            used += data.count
            guard used <= 64*1024*1024 else { throw MeshStage.Failure.limit }
            try writer.add(name:name,data:data)
        }
        var mtl = "# Animuse\n"
        var textures = [Int](), unmapped = [Int]()
        for i in 0..<mesh.objectCount {
            let part = try mesh.sceneObject(i)
            let c = HexColor.parse(part.color)
            mtl += "newmtl mat_\(i)\nKd \(c.r) \(c.g) \(c.b)\nd \(c.a)\nillum 1\n"
            if let map = part.pose.map {
                guard part.pose.atlas != nil else { unmapped.append(i); continue }
                let name = "diffuse_\(i).png"
                let bytes = [UInt8](map.rgba)
                guard bytes.count == map.width*map.height*4 else { throw MeshStage.Failure.surface }
                var straight = bytes
                for k in stride(from:0,to:bytes.count,by:4) {
                    let a = Int(bytes[k+3])
                    for j in 0..<3 {
                        straight[k+j] = a == 0 ? 0 : UInt8(min(255,(Int(bytes[k+j])*255+a/2)/a))
                    }
                }
                try add(name,SequencePNG.encodeStraight(straight,width:map.width,height:map.height,color:.linearSRGB))
                mtl += "map_Kd \(name)\n"
                textures.append(i)
            }
        }
        try add("materials.mtl",Data(mtl.utf8))
        var files = [String]()
        for n in 0..<mesh.frames {
            let file = String(format:"pose_%04d.obj",n)
            try add(file,mesh.exportSceneOBJ(frame:n,materials:true))
            files.append(file)
        }
        let manifest:[String:Any] = ["version":1,"frames":files,"clock":mesh.frameClock.label,
                                    "space":"world","mappedObjects":textures,"omittedMapsWithoutUV":unmapped]
        try add("sequence.json",JSONSerialization.data(withJSONObject:manifest,options:[.sortedKeys,.prettyPrinted]))
        try writer.finish()
        try Task.checkCancellation()
        return try Data(contentsOf:tmp)
    }
}
