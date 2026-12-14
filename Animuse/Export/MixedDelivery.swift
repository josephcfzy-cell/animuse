import Foundation

/// A mixed native delivery is a transaction on a read-only project snapshot.
/// Reuse the app's reviewed one-cut film master, with its resampler and
/// absolute audio origin. Never alter the user's saved EDL to export a span.
enum MixedDelivery {
    typealias Progress = @Sendable (Double) -> Void
    typealias Movie = (Project, Bool, URL, @escaping Progress) async throws -> URL
    typealias Proof = (Project, FrameDeliveryRecipe, URL) throws -> Void

    static func master(_ p:Project, plan:MovieBatchPlan) throws -> Project {
        let fresh = try MovieBatchPlan(project:p,first:plan.range.lowerBound,last:plan.range.upperBound-1,scale:1,audio:plan.audio)
        guard fresh.clock == plan.clock, fresh.width == plan.width, fresh.height == plan.height else {
            throw MovieBatchPlan.Problem.badRequest
        }
        var snapshot = p
        snapshot.filmMaster = nil
        try snapshot.masterInsert(source:0,start:plan.range.lowerBound,count:plan.range.count,at:0,scene:"混合交付")
        try snapshot.filmMaster?.validate(in:snapshot)
        return snapshot
    }

    /// Publish nothing unless all jobs finish and the ZIP directory is closed.
    /// The production movie callback verifies AVAsset PTS before returning.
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
        let clip = try await movie(snapshot,plan.audio,scratch) { progress($0 * 0.75) }
        try Task.checkCancellation()
        guard clip.deletingLastPathComponent().standardizedFileURL.path == scratch.standardizedFileURL.path,
              clip.pathExtension == "mp4",
              let info = try? clip.resourceValues(forKeys:[.isRegularFileKey,.isSymbolicLinkKey,.fileSizeKey]),
              info.isRegularFile == true, info.isSymbolicLink != true, (info.fileSize ?? 0) > 0 else { throw FrameDeliveryProblem.destination }
        let first = FrameDeliveryRecipe(format:.jpg,from:plan.range.lowerBound,quality:92,scale:0.5)
        let last = FrameDeliveryRecipe(format:.tiff,from:plan.range.upperBound-1,transparent:true)
        let jpg = scratch.appendingPathComponent("First.jpg"), tiff = scratch.appendingPathComponent("Last.tiff")
        try still(p,first,jpg); progress(0.82)
        try Task.checkCancellation()
        try still(p,last,tiff); progress(0.89)
        try Task.checkCancellation()
        let package = scratch.appendingPathComponent("Delivery.zip")
        let zip = try ZipWriter(url:package)
        try zip.add(name:"Cut.mp4",streaming:clip) { progress(0.89 + $0 * 0.08) }
        try zip.add(name:"First.jpg",streaming:jpg)
        try zip.add(name:"Last.tiff",streaming:tiff)
        try zip.add(name:"Jobs.json",data:Data(try plan.manifest().utf8))
        try zip.finish()
        try Task.checkCancellation()
        try fm.moveItem(at:package,to:url)
        progress(1)
    }
}
