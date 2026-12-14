import Foundation

/// Binary FBX 7.4 writer. The on-device path never runs Blender, scripts, a
/// remote converter, or reads texture filenames. Poses and vertex weights
/// come from the same sampled stage as GLB (200 design pixels per metre).
enum FBXExport {
    static func encode(_ source: Project,
                       raster: ((Layer) throws -> GLBExport.Texture)? = nil) throws -> GLBExport.Output {
        try GLBExport.write(source, raster:raster, to:Writer())
    }

    private typealias Matrix = AffineTransform
    private typealias Problem = GLBExport.Problem
    private static let limit = 48 * 1024 * 1024
    private static let version: Int32 = 7400
    private static let ticksPerSecond = 46_186_158_000.0

    // FBX 7.4 has absolute 32-bit end offsets and 13-byte null records.
    // Keep the object tree as typed values until the final bounded write.
    private enum Field {
        case i(Int32), l(Int64), d(Double), s(String), raw(Data)
        case ints([Int32]), longs([Int64]), floats([Float]), doubles([Double])

        func append(to file: inout Data) throws {
            switch self {
            case .i(let v): file.append(73); file.fbxNumber(v)
            case .l(let v): file.append(76); file.fbxNumber(v)
            case .d(let v):
                guard v.isFinite else { throw Problem.transform }
                file.append(68); file.fbxNumber(v.bitPattern)
            case .s(let v):
                guard v.utf8.count < 4096 else { throw Problem.limits }
                file.append(83); file.fbxNumber(UInt32(v.utf8.count)); file.append(contentsOf:v.utf8)
            case .raw(let v):
                guard v.count < limit else { throw Problem.limits }
                file.append(82); file.fbxNumber(UInt32(v.count)); file.append(v)
            case .ints(let a): try file.fbxArray(a, type:105)
            case .longs(let a): try file.fbxArray(a, type:108)
            case .floats(let a):
                guard a.allSatisfy(\.isFinite) else { throw Problem.transform }
                try file.fbxArray(a.map(\.bitPattern), type:102)
            case .doubles(let a):
                guard a.allSatisfy(\.isFinite) else { throw Problem.transform }
                try file.fbxArray(a.map(\.bitPattern), type:100)
            }
            guard file.count <= limit else { throw Problem.limits }
        }
    }

    private struct Node {
        let name: String
        let properties: [Field]
        let children: [Node]
        init(_ name:String, _ properties:[Field] = [], _ children:[Node] = []) {
            self.name = name; self.properties = properties; self.children = children
        }
        func append(to file: inout Data) throws {
            try Task.checkCancellation()
            let head = file.count
            file.fbxNumber(UInt32(0))
            file.fbxNumber(UInt32(properties.count))
            file.fbxNumber(UInt32(0))
            file.append(UInt8(name.utf8.count)); file.append(contentsOf:name.utf8)
            let begin = file.count
            for field in properties { try field.append(to:&file) }
            file.fbxPatch(head+8, UInt32(file.count-begin))
            if !children.isEmpty || properties.isEmpty {
                for child in children { try child.append(to:&file) }
                file.append(Data(count:13))
            }
            guard file.count <= limit else { throw Problem.limits }
            file.fbxPatch(head,UInt32(file.count))
        }
        static func property(_ name:String,_ type:String,_ value:Field,
                             _ subtype:String = "", _ flags:String = "") -> Node {
            Node("P",[.s(name),.s(type),.s(subtype),.s(flags),value])
        }
        static func vector(_ name:String,_ type:String,_ v:[Double],_ flags:String = "A") -> Node {
            Node("P",[.s(name),.s(type),.s(""),.s(flags)] + v.map(Field.d))
        }
        static func number(_ name:String,_ value:Double) -> Node { property(name,"Number",.d(value)) }
        static func timestamp(_ name:String,_ value:Int64) -> Node { property(name,"KTime",.l(value),"Time") }
    }

    private struct Joint {
        let id: Int64
        let bind: Matrix
    }
    private struct Rig {
        let stage: Int64
        var joints = [Joint]()
    }

    private final class Writer: GLBExport.StageWriter {
        private var objects = [Node](), links = [Node](), rigs = [Rig]()
        private var bytesReserved = 0
        private var ticks = [Int64]()
        private var layer: Int64 = 0
        private var end: Int64 { ticks.last ?? 0 }

        private func reserve(_ count:Int) throws {
            guard count >= 0, count <= limit-bytesReserved else { throw Problem.limits }
            bytesReserved += count
        }
        private func label(_ name:String) -> String {
            let text = name.components(separatedBy:.controlCharacters).joined(separator:" ")
            return text.isEmpty ? "Node" : String(text.unicodeScalars.prefix(256))
        }
        private func object(_ kind:String, _ title:String, _ type:String, _ nodes:[Node],
                            className:String? = nil) throws -> Int64 {
            guard objects.count < 45_000 else { throw Problem.limits }
            try reserve(128)
            let id = Int64(objects.count+1000)
            let name = label(title) + "\0\u{1}" + (className ?? kind)
            objects.append(Node(kind,[.l(id),.s(name),.s(type)],nodes))
            return id
        }
        private func relate(_ from:Int64, _ to:Int64, _ property:String? = nil) {
            if let property { links.append(Node("C",[.s("OP"),.l(from),.l(to),.s(property)])) }
            else { links.append(Node("C",[.s("OO"),.l(from),.l(to)])) }
        }

        func start(seconds:[Double], fps:Double) throws {
            ticks = seconds.map { Int64(($0*ticksPerSecond).rounded()) }
            guard ticks.count >= 2, zip(ticks,ticks.dropFirst()).allSatisfy({ $0 < $1 })
            else { throw Problem.timing }
            let interval: [Node] = [.timestamp("LocalStart",0), .timestamp("LocalStop",end),
                                    .timestamp("ReferenceStart",0), .timestamp("ReferenceStop",end)]
            let stack = try object("AnimationStack","Animuse","",[Node("Properties70",[],interval)],className:"AnimStack")
            layer = try object("AnimationLayer","Motion","",[Node("Properties70",[],[.number("Weight",100)])],className:"AnimLayer")
            relate(layer,stack)
        }

        /// Negate Y for right-handed, Y-up world coordinates. Floats in
        /// animation curves, doubles for bind matrices and mesh positions.
        private func matrix(_ m: Matrix) -> Field {
            .doubles([m.a,-m.b,0,0, -m.c,m.d,0,0, 0,0,1,0, m.tx/200,-m.ty/200,0,1])
        }
        private func model(_ name:String, _ kind:String, under parent:Int64, frames:[Matrix]) throws -> Int64 {
            try Task.checkCancellation()
            guard !frames.isEmpty, frames.count == 1 || frames.count == ticks.count else { throw Problem.timing }
            var x = [Double](), y = [Double](), angle = [Double](), sx = [Double](), sy = [Double]()
            for m in frames {
                guard m.array.allSatisfy({ $0.isFinite && abs($0) < 1e10 }),
                      abs(m.a*m.c + m.b*m.d) <= 1e-7 * max(1,m.scaleX*m.scaleY) else { throw Problem.transform }
                x.append(m.tx/200); y.append(-m.ty/200)
                var degrees = -(m.scaleX > 1e-12 ? atan2(m.b,m.a) : atan2(-m.c,m.d))*180 / .pi
                if let previous = angle.last { degrees += 360 * ((previous-degrees)/360).rounded() }
                angle.append(degrees)
                sx.append(m.scaleX); sy.append(m.a*m.d < m.b*m.c ? -m.scaleY : m.scaleY)
            }
            let tref = "Lcl Translation", rref = "Lcl Rotation", sref = "Lcl Scaling"
            let visible = frames.indices.first(where:{ sx[$0] != 0 && sy[$0] != 0 }) ?? 0
            let props: [Node] = [
                .vector(tref,tref,[x[0],y[0],0]), .vector(rref,rref,[0,0,angle[0]]),
                .vector(sref,sref,[sx[visible],sy[visible],1]),
                .property("InheritType","enum",.i(1)), .property("RotationOrder","enum",.i(0))
            ]
            let id = try object("Model",name,kind,[Node("Version",[.i(232)]),Node("Properties70",[],props),
                Node("Shading",[.s("Y")]), Node("Culling",[.s("CullingOff")])])
            relate(id,parent)
            try animate(id,tref,"T",axes:[x,y,[0]])
            try animate(id,rref,"R",axes:[[0],[0],angle])
            try animate(id,sref,"S",axes:[sx,sy,[1]])
            return id
        }

        private func animate(_ id:Int64, _ property:String, _ channel:String, axes:[[Double]]) throws {
            let labels = ["d|X","d|Y","d|Z"]
            let varying = axes.indices.filter { k in axes[k].contains(where:{ $0 != axes[k][0] }) }
            guard !varying.isEmpty else { return }
            let defaults = axes.indices.map { Node.property(labels[$0],"Number",.d(axes[$0][0]),"","A") }
            let track = try object("AnimationCurveNode",channel,"",[Node("Properties70",[],defaults)],className:"AnimCurveNode")
            relate(track,layer); relate(track,id,property)
            for k in varying {
                guard axes[k].count == ticks.count else { throw Problem.timing }
                try reserve(ticks.count*12+170)
                let keys: [Node] = [
                    Node("Default",[.d(axes[k][0])]),Node("KeyVer",[.i(4008)]),
                    Node("KeyTime",[.longs(ticks)]),Node("KeyValueFloat",[.floats(axes[k].map(Float.init))]),
                    Node("KeyAttrFlags",[.ints([2])]), // constant between the baked samples
                    Node("KeyAttrDataFloat",[.floats([0,0,0,0])]),
                    Node("KeyAttrRefCount",[.ints([Int32(ticks.count)])])
                ]
                let curve = try object("AnimationCurve",channel + labels[k],"",keys,className:"AnimCurve")
                relate(curve,track,labels[k])
            }
        }

        func rig(index:Int, root:[Matrix], bones:[Bone], motion:[UUID:[Matrix]], rest:[UUID:Matrix]) throws {
            guard index == rigs.count else { throw Problem.graph }
            let stage = try model("Stage \(index+1)","Null",under:0,frames:root)
            var rig = Rig(stage:stage)
            var ids = [UUID:Int64]()
            // Animuse points along +X, conventional FBX joints along +Y.
            // Apply the same change of basis to animated and bind transforms.
            // A translated child must not be auto-connected to its parent's
            // tail by consumers that infer connectivity from the rest pose.
            // Choose a perpendicular local basis for that parent only. Both
            // ±90° and identity preserve signed, non-uniform local scales.
            var bases = [UUID:Matrix]()
            for b in bones {
                let movingXChild = bones.contains { child in
                    guard child.parentID == b.id, child.head.x > 0, abs(child.head.y) < 1e-5,
                          let track = motion[child.id] else { return false }
                    return track.contains { abs($0.tx-child.head.x) > 1e-7 || abs($0.ty-child.head.y) > 1e-7 }
                }
                let basis = movingXChild ? Matrix.identity : Matrix.rotation(radians:.pi/2)
                guard let raw = motion[b.id], let bind = rest[b.id],
                      bind.array.allSatisfy(\.isFinite) else { throw Problem.graph }
                let parent:Int64, prefix:Matrix
                if let pid = b.parentID {
                    guard let target = ids[pid], let parentBasis = bases[pid] else { throw Problem.graph }
                    parent = target; prefix = parentBasis.inverted
                } else { parent = stage; prefix = .identity }
                bases[b.id] = basis
                let id = try model(b.name,"LimbNode",under:parent,frames:raw.map { prefix * $0 * basis })
                let attr = try object("NodeAttribute",b.name,"LimbNode",[
                    Node("TypeFlags",[.s("Skeleton")]),
                    Node("Properties70",[],[.number("Size",max(0.001,abs(b.length)/200))])
                ])
                relate(attr,id)
                ids[b.id] = id
                rig.joints.append(Joint(id:id,bind:bind * basis))
            }
            rigs.append(rig)
        }

        private func material(png:Data?, alpha:Double, model:Int64) throws {
            let color = png == nil ? [0.12,0.65,1.0] : [1,1,1]
            let props: [Node] = [.vector("DiffuseColor","Color",color), .number("DiffuseFactor",1),
                                 .number("Opacity",alpha),.number("TransparencyFactor",1-alpha),
                                 .number("SpecularFactor",0)]
            let mat = try object("Material","Paper \(model)","",[
                Node("Version",[.i(102)]),Node("ShadingModel",[.s("phong")]),Node("Properties70",[],props)
            ])
            relate(mat,model)
            guard let png else { return }
            try reserve(png.count)
            // Synthetic relative path for embedded media only. Never reuse
            // file URLs, metadata or layer names as path components.
            let filename = "animuse-\(model).png"
            let video = try object("Video",filename,"Clip",[
                Node("Type",[.s("Clip")]),Node("Filename",[.s(filename)]),
                Node("RelativeFilename",[.s(filename)]),Node("Content",[.raw(png)])
            ])
            let texture = try object("Texture",filename,"TextureVideoClip",[
                Node("Type",[.s("TextureVideoClip")]),Node("Version",[.i(202)]),
                Node("TextureName",[.s(filename+"\0\u{1}Texture")]),
                Node("Media",[.s(filename+"\0\u{1}Video")]),Node("FileName",[.s(filename)]),
                Node("RelativeFilename",[.s(filename)]),
                Node("Properties70",[],[.property("UVSet","KString",.s("UVMap"))])
            ])
            relate(video,texture); relate(texture,mat,"DiffuseColor")
            relate(texture,mat,"TransparentColor")
        }

        private func skin(_ rig:Rig, mesh:SkinMesh, palette:[Int], model:Int64, geometry:Int64) throws {
            guard !palette.isEmpty else { throw Problem.weights }
            var indices = [[Int32]](repeating:[],count:rig.joints.count)
            var weights = [[Double]](repeating:[],count:rig.joints.count)
            for (n,v) in mesh.vertices.enumerated() {
                let total = v.boneWeight.reduce(0,+)
                guard v.boneIndex.count == v.boneWeight.count, total.isFinite, total > 1e-9 else { throw Problem.weights }
                for k in v.boneWeight.indices {
                    let w = v.boneWeight[k]
                    guard w >= 0, palette.indices.contains(v.boneIndex[k]) else { throw Problem.weights }
                    if w == 0 { continue }
                    let j = palette[v.boneIndex[k]]
                    guard rig.joints.indices.contains(j) else { throw Problem.weights }
                    indices[j].append(Int32(n)); weights[j].append(w/total)
                }
            }
            let skin = try object("Deformer","Skin \(model)","Skin",[
                Node("Version",[.i(101)]),Node("SkinningType",[.s("Linear")]),Node("Link_DeformAcuracy",[.d(50)])
            ])
            relate(skin,geometry)
            func pose(_ node:Int64,_ transform:Matrix) -> Node {
                Node("PoseNode",[],[Node("Node",[.l(node)]),Node("Matrix",[matrix(transform)])])
            }
            var poses = [pose(model,.identity),pose(rig.stage,.identity)]
            for (i,joint) in rig.joints.enumerated() {
                try reserve(240)
                poses.append(pose(joint.id,joint.bind))
                if indices[i].isEmpty { continue }
                try reserve(720 + indices[i].count*12)
                let props = [Node("Version",[.i(100)]),Node("UserData",[.s(""),.s("")]),
                             Node("Indexes",[.ints(indices[i])]),Node("Weights",[.doubles(weights[i])]),
                             Node("Transform",[matrix(joint.bind.inverted)]),
                             Node("TransformLink",[matrix(joint.bind)]),
                             Node("TransformAssociateModel",[matrix(.identity)])]
                let cluster = try object("Deformer","Joint \(i)","Cluster",props,className:"SubDeformer")
                relate(cluster,skin); relate(joint.id,cluster)
            }
            _ = try object("Pose","Rest \(model)","BindPose",
                           [Node("Type",[.s("BindPose")]),Node("Version",[.i(100)]),
                            Node("NbPoseNodes",[.i(Int32(poses.count))])] + poses)
        }

        func surface(_ mesh:SkinMesh,name:String,png:Data?,alpha:Double,palette:[Int],depth:Float,
                     rig:Int?,transforms:[Matrix]) throws {
            try Task.checkCancellation()
            guard !mesh.vertices.isEmpty, mesh.vertices.count <= 65_535, !mesh.indices.isEmpty,
                  mesh.indices.count%3 == 0, mesh.indices.count < 1_000_000,
                  mesh.indices.allSatisfy({ Int($0) < mesh.vertices.count }) else { throw Problem.limits }
            try reserve(2048 + mesh.vertices.count*40 + mesh.indices.count*8)
            var positions = [Double](), uv = [Double]()
            for v in mesh.vertices {
                positions += [v.position.x/200,-v.position.y/200,Double(depth)]
                uv += [v.uv.x,1-v.uv.y]
            }
            let triangles = mesh.indices.map { Int32($0) }
            var indices = triangles
            for i in stride(from:2,to:indices.count,by:3) { indices[i] = ~indices[i] }
            var parts = [Node("GeometryVersion",[.i(124)]),Node("Vertices",[.doubles(positions)]),
                         Node("PolygonVertexIndex",[.ints(indices)])]
            func index(_ type:String) -> Node {
                Node("LayerElement",[],[Node("Type",[.s(type)]),Node("TypedIndex",[.i(0)])])
            }
            var layer = [Node("Version",[.i(100)]),index("LayerElementMaterial")]
            parts.append(Node("LayerElementMaterial",[.i(0)],[
                Node("Version",[.i(101)]),Node("Name",[.s("")]),Node("MappingInformationType",[.s("AllSame")]),
                Node("ReferenceInformationType",[.s("IndexToDirect")]),Node("Materials",[.ints([0])])
            ]))
            if png != nil {
                parts.append(Node("LayerElementUV",[.i(0)],[
                    Node("Version",[.i(101)]),Node("Name",[.s("UVMap")]),
                    Node("MappingInformationType",[.s("ByPolygonVertex")]),
                    Node("ReferenceInformationType",[.s("IndexToDirect")]),
                    Node("UV",[.doubles(uv)]),Node("UVIndex",[.ints(triangles)])
                ]))
                layer.append(index("LayerElementUV"))
            }
            parts.append(Node("Layer",[.i(0)],layer))
            let geom = try object("Geometry",name,"Mesh",parts)
            let node = try model(name,"Mesh",under:0,frames:rig == nil ? transforms : [.identity])
            relate(geom,node)
            try material(png:png,alpha:alpha,model:node)
            if let rig {
                guard rigs.indices.contains(rig) else { throw Problem.graph }
                try skin(rigs[rig],mesh:mesh,palette:palette,model:node,geometry:geom)
            }
        }

        private func settings(fps:Double) -> Node {
            let axes: [(String,Int32)] = [("UpAxis",1),("UpAxisSign",1),("FrontAxis",2),("FrontAxisSign",1),
                                           ("CoordAxis",0),("CoordAxisSign",1),("OriginalUpAxis",1),("OriginalUpAxisSign",1)]
            var props = axes.map { Node.property($0.0,"int",.i($0.1),"Integer") }
            props += [.number("UnitScaleFactor",100),.number("OriginalUnitScaleFactor",100),
                      .property("TimeMode","enum",.i(14)),.number("CustomFrameRate",fps),
                      .timestamp("TimeSpanStart",0),.timestamp("TimeSpanStop",end)]
            return Node("GlobalSettings",[],[Node("Version",[.i(1000)]),Node("Properties70",[],props)])
        }

        func finish(fps:Double,seconds:Double) throws -> Data {
            try Task.checkCancellation()
            var file = Data("Kaydara FBX Binary  \0\u{1A}\0".utf8)
            file.fbxNumber(version)
            // Fixed epoch metadata: deterministic exports, no paths, username
            // or project/device metadata in the delivery container.
            let stampFields: [(String,Int32)] = [("Version",1000),("Year",1970),("Month",1),("Day",1),
                                                   ("Hour",10),("Minute",0),("Second",0),("Millisecond",0)]
            let stamp = Node("CreationTimeStamp",[],stampFields.map { Node($0.0,[.i($0.1)]) })
            let header = Node("FBXHeaderExtension",[],[
                Node("FBXHeaderVersion",[.i(1003)]),Node("FBXVersion",[.i(version)]),
                Node("EncryptionType",[.i(0)]),stamp,Node("Creator",[.s("Animuse")])
            ])
            try header.append(to:&file)
            let fileID = Data([0x28,0xb3,0x2a,0xeb,0xb6,0x24,0xcc,0xc2,0xbf,0xc8,0xb0,0x2a,0xa9,0x2b,0xfc,0xf1])
            try Node("FileId",[.raw(fileID)]).append(to:&file)
            try Node("CreationTime",[.s("1970-01-01 10:00:00:000")]).append(to:&file)
            try Node("Creator",[.s("Animuse")]).append(to:&file)
            try settings(fps:fps).append(to:&file)
            let document = Node("Document",[.l(99),.s("Scene"),.s("Scene")],[
                Node("Properties70",[],[.property("ActiveAnimStackName","KString",.s("Animuse"))]),
                Node("RootNode",[.l(0)])
            ])
            try Node("Documents",[],[Node("Count",[.i(1)]),document]).append(to:&file)
            try Node("References").append(to:&file)
            var stats = ["GlobalSettings":Int32(1)]
            for item in objects { stats[item.name,default:0] += 1 }
            var definitions = [Node("Version",[.i(100)]),Node("Count",[.i(Int32(objects.count+1))])]
            for key in stats.keys.sorted() {
                definitions.append(Node("ObjectType",[.s(key)],[Node("Count",[.i(stats[key] ?? 0)])]))
            }
            try Node("Definitions",[],definitions).append(to:&file)
            try Node("Objects",[],objects).append(to:&file)
            try Node("Connections",[],links).append(to:&file)
            let take = Node("Take",[.s("Animuse")],[Node("FileName",[.s("Animuse.tak")]),
                Node("LocalTime",[.l(0),.l(end)]),Node("ReferenceTime",[.l(0),.l(end)])])
            try Node("Takes",[],[Node("Current",[.s("Animuse")]),take]).append(to:&file)
            file.append(Data(count:13))
            file.append(contentsOf:[0xfa,0xbc,0xab,0x09,0xd0,0xc8,0xd4,0x66,0xb1,0x76,0xfb,0x83,0x1c,0xf7,0x26,0x7e])
            file.append(Data(count:4))
            file.append(Data(count:16-file.count%16))
            file.fbxNumber(version); file.append(Data(count:120))
            file.append(contentsOf:[0xf8,0x5a,0x8c,0x6a,0xde,0xf5,0xd9,0x7e,0xec,0xe9,0x0c,0xe3,0x75,0x8f,0x29,0x0b])
            guard file.count <= limit else { throw Problem.limits }
            return file
        }
    }
}

private extension Data {
    mutating func fbxNumber<T:FixedWidthInteger>(_ number:T) {
        var v = number.littleEndian
        Swift.withUnsafeBytes(of:&v) { append(contentsOf:$0) }
    }
    mutating func fbxPatch(_ location:Int, _ number:UInt32) {
        var v = number.littleEndian
        Swift.withUnsafeBytes(of:&v) { replaceSubrange(location..<(location+4),with:$0) }
    }
    mutating func fbxArray<T:FixedWidthInteger>(_ values:[T],type:UInt8) throws {
        guard let count = UInt32(exactly:values.count), let bytes = UInt32(exactly:values.count*MemoryLayout<T>.stride)
        else { throw GLBExport.Problem.limits }
        append(type); fbxNumber(count); fbxNumber(UInt32(0)); fbxNumber(bytes)
        #if _endian(little)
        values.withUnsafeBytes { append(contentsOf:$0) }
        #else
        values.map(\.littleEndian).withUnsafeBytes { append(contentsOf:$0) }
        #endif
    }
}
