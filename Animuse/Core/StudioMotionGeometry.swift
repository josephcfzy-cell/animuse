import Foundation

// A native rest-shape edit, not a retopologizer. No nearest-neighbour reassignment:
// all associations stay on their original (shape, command, role) addresses.
extension StudioMotionAsset {
    enum GeometryFault:String,LocalizedError {
        case family="需要同一原生分层母版的两个已登记版本及其已安装的实例；不猜测 SVG 重导入的对应关系。"
        case address="不能唯一确认笔迹和锚点/控制柄的对应关系，或修改超出局部同拓扑范围。"
        case local="动画分层已有本地原形或材质修改，或依赖未支持的变形/其它图层。未覆盖。"
        case mask="只有当前部件独占、同实例、可核对的原生隐藏蒙版可随轮廓一起更新。"
        case skin="改后节点的实际骨骼权重或约束不再相同；保留旧稿，不自动重新绑定。"
        case footprint="本机合成未证明改动可见且局限于选中部件；请在它清晰可见的镜头重试。"
        var errorDescription:String? {rawValue}
    }
    struct GeometryChange {
        let project:Project,leaf:UUID,mask:UUID?,points:Int,keyCount:Int
        let keyTimes:[Double]
        func sampleTimes(at playhead:Double)->[Double] {
            let clock=project.frameClock,lastIndex=max(0,(clock.count(seconds:project.duration) ?? 1)-1),last=clock.seconds(lastIndex)
            func t(_ x:Double)->Double {
                guard x.isFinite else {return 0}
                let frame=Int(min(Double(lastIndex),max(0,(x*clock.rate).rounded())))
                return clock.seconds(frame)
            }
            return Array(Set([t(playhead),t(keyTimes.min() ?? 0),t(keyTimes.max() ?? last)])).sorted()
        }
    }
    /// Four independently rendered, premultiplied BGRA composites at the same camera time.
    /// The two controls omit only the selected visible leaf; a hidden stencil remains in place.
    static func protectedPixels(_ old:[UInt8],_ new:[UInt8],_ noOld:[UInt8],_ noNew:[UInt8],width:Int,height:Int)throws->Int {
        guard (1...640).contains(width),(1...640).contains(height),
              [old,new,noOld,noNew].allSatisfy({$0.count==width*height*4}) else {throw GeometryFault.footprint}
        var count=0,x0=width,y0=height,x1=0,y1=0
        func differs(_ a:[UInt8],_ b:[UInt8],_ i:Int,_ eps:Int)->Bool {
            if a[i+3]==0 && b[i+3]==0 {return false}
            return (0..<4).contains{abs(Int(a[i+$0])-Int(b[i+$0]))>eps}
        }
        for k in 0..<(width*height) {
            let i=k*4
            if k%4096==0 {try Task.checkCancellation()}
            guard !differs(noOld,noNew,i,2) else {throw GeometryFault.footprint}
            if differs(old,new,i,5) {
                guard differs(old,noOld,i,2) || differs(new,noNew,i,2) else {throw GeometryFault.footprint}
                let x=k%width,y=k/width
                count+=1;x0=min(x0,x);x1=max(x1,x);y0=min(y0,y);y1=max(y1,y)
            }
        }
        guard count<=max(4,width*height/6),count==0 || (x1-x0+1)*(y1-y0+1)<=max(12,width*height*2/5) else {throw GeometryFault.footprint}
        return count
    }
    fileprivate struct GeometryLeaf {let layer:Layer,count:Int,times:[Double]}
    private static func ancestorRoot(_ l:Layer,_ p:Project)throws->UUID {
        var parent=l.parentID,seen=Set<UUID>(),registered:UUID?
        while let id=parent {
            guard seen.insert(id).inserted,let item=p.layer(id),item.kind == .group,
                  item.memberMask==nil,item.jointPatch==nil,item.meshStage==nil,item.warpCage==nil,
                  !item.hasCurvers,!item.tags.contains(LiveCloth.enabled),!item.tags.contains(CurveParticles.groupTag),item.switchChildInterpolation != true else {throw GeometryFault.local}
            guard !p.layers.contains(where:{other in other.maskStencils.contains{$0.source==id} || other.pathFollow?.guide==id || other.jointPatch?.source==id}) else {throw GeometryFault.local}
            if registered==nil,item.tags.contains(tag) {registered=id};parent=item.parentID
        }
        guard let registered else {throw GeometryFault.family};return registered
    }
    static func contourAddresses(_ old:VectorArt,_ new:VectorArt)throws->([ArtPoint],[Vec2]) {
        guard (1...128).contains(old.shapes.count),old.pointTopology==new.pointTopology else {throw GeometryFault.address}
        let a=PointEditing.points(in:old),b=PointEditing.points(in:new)
        guard (1...2048).contains(a.count),a.map(\.ref)==b.map(\.ref) else {throw GeometryFault.address}
        let delta=zip(a,b).map{$1.position-$0.position}
        let changed=delta.indices.filter{delta[$0] != .zero}
        guard !changed.isEmpty,changed.count<=32,let shape=changed.first.map({a[$0].ref.shape}),
              changed.allSatisfy({a[$0].ref.shape==shape && delta[$0].length<=24 && VectorPointAnimation.valid(b[$0].position)}) else {throw GeometryFault.address}
        // An identical/opcode-compatible second stroke near the changed one is not a safe ID.
        // Require uniqueness of the entire addressed contour within the edit radius.
        let signature=old.pointTopology[shape],sub=a.indices.filter{a[$0].ref.shape==shape}
        guard signature.first=="M",signature.filter({$0=="M"}).count==1,signature.dropLast().allSatisfy({$0 != "Z"}),sub.count<=256 else {throw GeometryFault.address}
        for j in old.shapes.indices where j != shape && old.pointTopology[j]==signature {
            let peers=a.filter{$0.ref.shape==j}
            guard zip(sub,peers).contains(where:{a[$0.0].position.distance(to:$0.1.position)>48}) else {throw GeometryFault.address}
        }
        let anchors=sub.filter{a[$0].ref.role == .anchor}
        let fixed=anchors.filter{delta[$0] == .zero}
        guard let first=fixed.first,fixed.contains(where:{a[$0].position.distance(to:a[first].position)>8}) else {throw GeometryFault.address}
        let closed=signature.last=="Z",start=anchors.first!,end=anchors.last!
        let welded=closed && a[start].position.distance(to:a[end].position)<1e-7
        if welded && delta[start] != delta[end] {throw GeometryFault.address}
        for i in changed {
            let p=a[i],gap=2*delta[i].length+1
            for j in sub where j != i && a[j].ref.role==p.ref.role {
                if welded && ((i==start && j==end) || (i==end && j==start)) {continue}
                guard p.position.distance(to:a[j].position)>gap,b[i].position.distance(to:b[j].position)>1 else {throw GeometryFault.address}
            }
        }
        // Preserve the sign of the polygon formed by ordered anchors (not a claim that a
        // Bézier segment was mathematically tested for every possible self-intersection).
        if closed {
            func area(_ pts:[ArtPoint])->Double {anchors.indices.reduce(0.0){sum,k in
                let v=pts[anchors[k]].position,w=pts[anchors[(k+1)%anchors.count]].position
                return sum+v.x*w.y-w.x*v.y
            }}
            let x=area(a),y=area(b)
            guard abs(x)>8,abs(y)>8,(x>0)==(y>0) else {throw GeometryFault.address}
        }
        return (a,delta)
    }

    /// Reuse the actual mesh builder, its paint overrides, triangle diagonal, palette prefix
    /// and the outgoing handle's PREVIOUS command. Keeping the same grid indices by itself
    /// does NOT preserve a moved handle's interpolated skin weights.
    private static func requireSameSkin(_ layer:Layer,base:[ArtPoint],delta:[Vec2],host:Project)throws {
        guard layer.pinOverlayCount==nil,layer.boundBoneIDs.count<=60,Set(layer.boundBoneIDs).count==layer.boundBoneIDs.count else {throw GeometryFault.skin}
        let bones=layer.skinBaseIDs
        guard bones.count>1 else {return} // rest-space identity or one constant affine (bind offset is untouched)
        let flexible=Array(bones.prefix(max(0,layer.flexibleBoneCount ?? bones.count)))
        guard flexible.count>1 else {return}
        guard layer.samplesVectorGeometry else {throw GeometryFault.skin}
        let grid=layer.meshSpec(),rest=Pose(project:host,time:0).boneRest
        let lengths=Dictionary(uniqueKeysWithValues:try flexible.map{id -> (UUID,Double) in
            guard let bone=host.bone(id),rest[id] != nil else {throw GeometryFault.skin};return (id,bone.length)
        })
        let mesh=MeshBuilder.build(bounds:grid.bounds,columns:grid.columns,rows:grid.rows,bones:flexible,mode:layer.bindingMode,rest:rest,lengths:lengths,overrides:layer.weightOverrides)
        func coefficients(_ p:Vec2)->[Double] {
            var v=[Double](repeating:0,count:flexible.count+1)
            for (index,f) in MeshBuilder.triangle(at:p,bounds:grid.bounds,columns:grid.columns,rows:grid.rows) where f>0 {
                let vert=mesh.vertices[index];var total=0.0
                for (slot,w) in zip(vert.boneIndex,vert.boneWeight) where w>0 && flexible.indices.contains(slot) {
                    v[slot]+=f*w;total+=w
                }
                if total<0.001 {v[flexible.count]+=f}
            };return v
        }
        for i in delta.indices where delta[i] != .zero {
            let q=base[i],c=q.ref.command-(q.ref.role == .controlOut ? 1:0)
            if let shape=layer.art?.shapes[q.ref.shape],let slots=shape.pointRig,slots.count==shape.commands.count,slots.indices.contains(c),slots[c] != -2 {continue}
            let a=coefficients(q.position),b=coefficients(q.position+delta[i])
            guard zip(a,b).allSatisfy({abs($0-$1)<=1e-10}) else {throw GeometryFault.skin}
        }
    }

    fileprivate static func shiftedLeaf(_ left:Layer,_ right:Layer,dst:Layer,host:Project)throws->GeometryLeaf {
        guard dst.kind == .vector,dst.childIDs.isEmpty,dst.jointPatch==nil,dst.warpCage==nil,!dst.hasCurvers,dst.meshStage==nil,!dst.tags.contains(LiveCloth.enabled),!dst.tags.contains(CurveParticles.guideTag),
              dst.smartShapes?.isEmpty != false,dst.smartChannels?.isEmpty != false,dst.pathFollow==nil,
              dst.pointAnimation?.clothLayout==nil,dst.followsMaterialSurface != true,dst.memberMask==nil,
              dst.psdBinding==nil,host.canEditLocalLayer(dst.id),!host.paintReadOnlyLayers.contains(dst.id),
              let old=left.art,let new=right.art,let current=dst.art,current.bounds==old.bounds,current.shapes.count==old.shapes.count,
              new.shapes.count==old.shapes.count else {throw GeometryFault.local}
        for j in old.shapes.indices {
            var test=current.shapes[j];let o=old.shapes[j],n=new.shapes[j]
            test.pointRig=o.pointRig;test.pointJunctions=o.pointJunctions;test.hiddenAnchors=o.hiddenAnchors
            guard test==o else {throw GeometryFault.local}
            var geom=o;geom.commands=n.commands
            guard geom==n else {throw GeometryFault.address} // no mixed paint/opacity/geometry merge
            if n.commands != o.commands {
                guard o.ink==nil,o.gradient==nil,o.paintStyle==nil,o.styleLinks==nil,o.liquidMode == .normal,o.bucketRole==nil,o.pointColors==nil,o.motionShade==nil,
                      o.liquidRadiusTrack==nil,o.paintOrderTrack==nil else {throw GeometryFault.local}
            }
        }
        if old==new {return .init(layer:dst,count:0,times:[])}
        guard !old.shapes.contains(where:{$0.liquidMode != .normal || ($0.liquidRounding ?? 0) != 0 || $0.liquidHollow==true || $0.bucketRole != nil || $0.paintOrderTrack != nil}),
              new.bounds==VectorArt(shapes:new.shapes).bounds else {throw GeometryFault.local}
        let (base,delta)=try contourAddresses(old,new)
        let nextPoints=zip(base,delta).map{$0.position+$1}
        guard let nextArt=current.replacingPositions(nextPoints) else {throw GeometryFault.address}
        // Preserve the original bind mesh/pivot, including painted vertex indexing. Do not
        // accept geometry that the old registered layer rectangle can no longer enclose.
        let b=nextArt.bounds,r=dst.bounds
        guard b.minX>=r.minX-1e-7,b.minY>=r.minY-1e-7,b.maxX<=r.maxX+1e-7,b.maxY<=r.maxY+1e-7 else {throw GeometryFault.address}
        try requireSameSkin(dst,base:base,delta:delta,host:host)
        var result=dst
        result.art=nextArt
        if nextArt.hasPointLabels {try nextArt.validatePointLabels()}
        if var track=dst.pointAnimation {
            try track.validate(for:current)
            for j in track.keys.indices {
                try Task.checkCancellation()
                track.keys[j].positions=zip(track.keys[j].positions,delta).map{$0+$1}
            }
            try track.validate(for:nextArt)
            result.pointAnimation=track // identities, times, holds, easing and curve windows unchanged
        }
        return .init(layer:result,count:delta.filter{$0 != .zero}.count,times:result.pointAnimation?.keys.map(\.time) ?? [])
    }

    func geometryCandidate(from prior:Self,leaf:UUID,in host:Project)throws->GeometryChange {
        guard header.id != prior.header.id,header.origin==prior.header.origin,header.role==prior.header.role,
              project.canvasWidth==prior.project.canvasWidth,project.canvasHeight==prior.project.canvasHeight,
              let i=host.layerIndex(leaf),let slot=Self.tagID(host.layers[i],Self.slot),
              Self.tagID(host.layers[i],Self.edition)==prior.header.id,Self.tagID(host.layers[i],Self.owner)==header.origin,
              let a=prior.project.layer(slot),let b=project.layer(slot),a.tags.contains("art-master"),b.tags.contains("art-master"),
              let part=a.tags.first(where:{$0.hasPrefix("art-part:")}),b.tags.contains(part),
              host.layers[i].tags.contains(part),a.parentID==prior.root,b.parentID==root,a.order==b.order,
              a.visible==b.visible,a.kind == .vector,b.kind == .vector else {throw GeometryFault.family}
        let live=host.layers[i],branch=try Self.ancestorRoot(live,host)
        guard host.layers.filter({$0.parentID==live.parentID && Self.tagID($0,Self.slot)==slot}).count==1 else {throw GeometryFault.family}
        guard (a.pivot==b.pivot || (a.pivot==a.art?.bounds.center && b.pivot==b.art?.bounds.center)) else {throw GeometryFault.address}
        guard host.layers.allSatisfy({l in !l.maskStencils.contains(where:{$0.source==leaf}) && l.pathFollow?.guide != leaf && l.jointPatch?.source != leaf}) else {throw GeometryFault.local}
        let masks=a.maskStencils
        guard masks==b.maskStencils,masks.count==live.maskStencils.count,masks.count<=1 else {throw GeometryFault.mask}
        var edits=[(Int,GeometryLeaf)](),mask:UUID?
        if let m=masks.first,let actual=live.maskStencils.first {
            guard let mi=host.layerIndex(actual.source),let l=prior.project.layer(m.source),let r=project.layer(m.source),
                  l.tags.contains("art-mask"),r.tags.contains("art-mask"),!l.visible,!r.visible,l.order==r.order,
                  l.parentID==prior.root,r.parentID==root,l.pivot==a.pivot,r.pivot==b.pivot,
                  l.maskStencils.isEmpty,r.maskStencils.isEmpty else {throw GeometryFault.mask}
            let dest=host.layers[mi]
            guard !dest.visible,dest.maskStencils.isEmpty,Self.tagID(dest,Self.slot)==m.source,
                  Self.tagID(dest,Self.owner)==header.origin,try Self.ancestorRoot(dest,host)==branch,
                  dest.parentID==live.parentID,host.layers.filter({$0.parentID==dest.parentID && Self.tagID($0,Self.slot)==m.source}).count==1,
                  host.layers.allSatisfy({q in (q.id==leaf || !q.maskStencils.contains{$0.source==dest.id}) && q.pathFollow?.guide != dest.id && q.jointPatch?.source != dest.id}) else {throw GeometryFault.mask}
            var mapped=m;mapped.source=actual.source;guard actual==mapped else {throw GeometryFault.mask}
            if l.art != r.art {
                guard Self.tagID(dest,Self.edition)==prior.header.id else {throw GeometryFault.mask}
                mask=dest.id
            }
            // Advance even an unchanged, verified private stencil for the next revision.
            edits.append((mi,try Self.shiftedLeaf(l,r,dst:dest,host:host)))
        }
        let visible=try Self.shiftedLeaf(a,b,dst:live,host:host)
        edits.append((i,visible))
        let moved=edits.reduce(0){$0+$1.1.count}
        guard moved>0 else {throw GeometryFault.address}
        var next=host
        for (i,entry) in edits {
            var updated=entry.layer;updated.tags.removeAll{$0.hasPrefix(Self.edition)}
            updated.tags.append(Self.edition+header.id.uuidString);next.layers[i]=updated
        }
        try ProjectFile.validate(next)
        let times=edits.flatMap{$0.1.times}
        return .init(project:next,leaf:leaf,mask:mask,points:moved,keyCount:times.count,keyTimes:times)
    }
}
