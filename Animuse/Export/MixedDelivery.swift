import Foundation

/// Run the reviewed manifest against a read-only snapshot. Every cut refers to
/// the original frame clock; never retime a user's saved master for delivery.
enum MixedDelivery {
    typealias Progress = @Sendable (Double) -> Void
    typealias Movie = (Project, Bool, URL, @escaping Progress) async throws -> URL
    typealias Proof = (Project, FrameDeliveryRecipe, URL, @escaping Progress) throws -> Void

    private static func cut(_ p:Project, range:Range<Int>) throws -> Project {
        var snapshot = p
        snapshot.filmMaster = nil
        try snapshot.masterInsert(source:0,start:range.lowerBound,count:range.count,at:0,scene:"混合交付")
        try snapshot.filmMaster?.validate(in:snapshot)
        return snapshot
    }

    private static func frames(_ plan:MovieBatchPlan, range:Range<Int>, directory:Bool) -> FrameDeliveryRecipe {
        let svg = plan.companion == "svg"
        return FrameDeliveryRecipe(format:svg ? .svg : .tiff,sequence:true,from:range.lowerBound,
                                   through:range.upperBound-1,transparent:true,directory:directory,
                                   profile:svg ? .standard : .tiff16PackBits)
    }

    static func master(_ p:Project, plan:MovieBatchPlan) throws -> Project {
        let fresh = try MovieBatchPlan(project:p,first:plan.range.lowerBound,last:plan.range.upperBound-1,scale:1,audio:plan.audio)
        guard fresh.clock == plan.clock, fresh.width == plan.width, fresh.height == plan.height else {
            throw MovieBatchPlan.Problem.badRequest
        }
        _ = try plan.manifest() // closed formats and the shared 256-job limit
        if !plan.companion.isEmpty {
            guard plan.range.count + plan.segments + 3 <= Int(UInt16.max) else { throw FrameDeliveryProblem.budget }
            // Apply ZIP32's worst-case image budget before scheduling the first
            // movie. ZipWriter independently checks all streamed members.
            _ = try frames(plan,range:plan.range,directory:false).plan(project:p,playhead:0)
        }
        return try cut(p,range:plan.range)
    }

    private static func regular(_ file:URL, in directory:URL) throws {
        guard file.isFileURL, file.deletingLastPathComponent().standardizedFileURL.path == directory.standardizedFileURL.path,
              let info = try? file.resourceValues(forKeys:[.isRegularFileKey,.isSymbolicLinkKey,.fileSizeKey]),
              info.isRegularFile == true, info.isSymbolicLink != true, (info.fileSize ?? 0) > 0
        else { throw FrameDeliveryProblem.destination }
    }

    /// Publish nothing unless every movie, optional original-clock image, proof
    /// and manifest succeeds. Stream each cut immediately, then release its
    /// scratch files before rendering the next. No partial archive is shared.
    static func write(project p:Project, plan:MovieBatchPlan, to url:URL,
                      movie:Movie, still:Proof, progress:@escaping Progress) async throws {
        try Task.checkCancellation()
        let fm = FileManager.default
        guard url.isFileURL, url.pathExtension.lowercased() == "zip",
              !fm.fileExists(atPath:url.path) else { throw FrameDeliveryProblem.destination }
        let snapshot = try master(p,plan:plan)
        let scratch = url.deletingLastPathComponent().appendingPathComponent(".mixed-" + UUID().uuidString,isDirectory:true)
        try fm.createDirectory(at:scratch,withIntermediateDirectories:false,attributes:[.posixPermissions:0o700])
        defer { try? fm.removeItem(at:scratch) }
        let package = scratch.appendingPathComponent("Delivery.zip")
        let zip = try ZipWriter(url:package)
        let step = plan.chunk > 0 ? plan.chunk : plan.range.count
        for (index,start) in stride(from:plan.range.lowerBound,to:plan.range.upperBound,by:step).enumerated() {
            try Task.checkCancellation()
            let span = start..<min(start + step,plan.range.upperBound)
            let draft = plan.segments == 1 ? snapshot : try cut(p,range:span)
            let stem = plan.segments == 1 ? "Cut" : String(format:"Cut-%03d",index+1)
            let folder = scratch.appendingPathComponent(stem,isDirectory:true)
            try fm.createDirectory(at:folder,withIntermediateDirectories:false)
            defer { try? fm.removeItem(at:folder) }
            let base = Double(start-plan.range.lowerBound) / Double(plan.range.count) * 0.92
            let weight = Double(span.count) / Double(plan.range.count) * 0.92
            let movieWeight = plan.companion.isEmpty ? 1.0 : 0.6
            let clip = try await movie(draft,plan.audio,folder) { progress(base + weight*movieWeight*0.94*$0) }
            try Task.checkCancellation()
            guard clip.pathExtension == "mp4" else { throw FrameDeliveryProblem.destination }
            try regular(clip,in:folder)
            try zip.add(name:stem+".mp4",streaming:clip) { progress(base + weight*movieWeight*(0.94 + 0.06*$0)) }
            try fm.removeItem(at:clip)
            guard !plan.companion.isEmpty else { continue }

            let recipe = frames(plan,range:span,directory:true)
            let sequence = folder.appendingPathComponent("Source.frames",isDirectory:true)
            try still(p,recipe,sequence) { progress(base + weight*(0.60 + 0.34*$0)) }
            try Task.checkCancellation()
            let info = try sequence.resourceValues(forKeys:[.isDirectoryKey,.isSymbolicLinkKey])
            guard info.isDirectory == true, info.isSymbolicLink != true,
                  try fm.contentsOfDirectory(atPath:sequence.path).count == span.count else { throw FrameDeliveryProblem.destination }
            let digits = max(5,String(span.upperBound-1).count)
            for (offset,frame) in span.enumerated() {
                try Task.checkCancellation()
                let number = String(frame)
                let name = "frame_" + String(repeating:"0",count:digits-number.count) + number + "." + recipe.format.rawValue
                let file = sequence.appendingPathComponent(name)
                try regular(file,in:sequence)
                try zip.add(name:stem+"/"+name,streaming:file)
                try fm.removeItem(at:file)
                progress(base + weight*(0.94 + 0.06*Double(offset+1)/Double(span.count)))
            }
        }
        let first = FrameDeliveryRecipe(format:.jpg,from:plan.range.lowerBound,quality:92,scale:0.5)
        let last = FrameDeliveryRecipe(format:.tiff,from:plan.range.upperBound-1,transparent:true)
        let jpg = scratch.appendingPathComponent("First.jpg"), tiff = scratch.appendingPathComponent("Last.tiff")
        try Task.checkCancellation()
        try still(p,first,jpg) { progress(0.92 + 0.03*$0) }
        try regular(jpg,in:scratch)
        try zip.add(name:"First.jpg",streaming:jpg)
        try Task.checkCancellation()
        try still(p,last,tiff) { progress(0.95 + 0.03*$0) }
        try regular(tiff,in:scratch)
        try zip.add(name:"Last.tiff",streaming:tiff)
        try zip.add(name:"Jobs.json",data:Data(try plan.manifest().utf8))
        try zip.finish()
        try Task.checkCancellation()
        try fm.moveItem(at:package,to:url)
        progress(1)
    }
}
