import Foundation
import CoreFoundation

/// A strictly declarative local render queue. A manifest can never request a
/// filesystem search, supply executable flags, open links or choose a destination.
struct FrameBatchPlan {
    enum Output {
        case image(FrameDeliveryRecipe)
        case movie(first:Int?, last:Int?, scale:Double, audio:Bool)
    }
    struct Entry {
        let input: URL
        let output: Output
        let expectClock: String?
    }
    struct Source {
        let project:Project
        let audio:Data?
        let audioName:String?
    }

    static func read(_ file: URL) throws -> [Entry] {
        let raw = try bounded(file, maximum: 512 * 1024)
        guard let root = try JSONSerialization.jsonObject(with: raw) as? [String: Any],
              Set(root.keys) == ["version", "jobs"],
              let version = root["version"] as? NSNumber,
              isNumeric(version), version.doubleValue == 1,
              let rows = root["jobs"] as? [[String: Any]], (1...256).contains(rows.count)
        else { throw CLIProblem("Expected manifest version 1 and 1…256 render jobs.") }
        let entries = try JSONDecoder().decode(Wire.self, from: raw)
        let allowed: Set<String> = ["source", "format", "frame", "first", "last",
                                    "split", "transparent", "loose", "quality", "scale", "expectClock", "profile"]
        let parent = file.deletingLastPathComponent()
        return try zip(rows, entries.jobs).enumerated().map { index, pair in
            let (raw, job) = pair
            func failure(_ message: String) -> CLIProblem { CLIProblem("Job \(index + 1): \(message)") }
            guard validSourceName(job.source), !raw.values.contains(where:{ $0 is NSNull }) else {
                throw failure("Use only a local project beside the manifest; omit optional fields instead of null.")
            }
            if let expected = job.expectClock {
                let integer = Int(expected).map { (1...60).contains($0) && String($0) == expected } ?? false
                guard integer || ["24000/1001","30000/1001","60000/1001"].contains(expected) else {
                    throw failure("Invalid expected project clock.")
                }
            }
            let url = parent.appendingPathComponent(job.source)
            if job.format.lowercased() == "mp4" {
                guard Set(raw.keys).isSubset(of:["source","format","first","last","scale","audio","expectClock"]),
                      let audio = job.audio, (!audio || url.pathExtension.lowercased() == "animuse-pack"),
                      [0.5,0.75,1].contains(job.scale ?? 1), (job.first == nil) == (job.last == nil),
                      (job.first ?? 0) >= 0, (job.last ?? 0) >= (job.first ?? 0) else {
                    throw failure("MP4 needs explicit audio true/false, optional inclusive first and last, and scale 0.5, 0.75 or 1. Sound requires a pack.")
                }
                return Entry(input:url,output:.movie(first:job.first,last:job.last,scale:job.scale ?? 1,audio:audio),
                             expectClock:job.expectClock)
            }
            guard Set(raw.keys).isSubset(of: allowed),
                  let format = FrameFormat(rawValue: job.format.lowercased()) else {
                throw failure("Specify a supported format and image recipe.")
            }
            guard let profile = FrameProfile(rawValue: job.profile ?? "standard"), profile.supports(format),
                  job.quality == nil || format == .jpg else {
                throw failure("Choose a matching bitmap format/profile; quality requires jpg.")
            }
            var recipe = FrameDeliveryRecipe(sequence: job.frame == nil, profile: profile)
            recipe.format = format
            recipe.split = job.split ?? false
            recipe.transparent = job.transparent ?? false
            recipe.directory = job.loose ?? false
            recipe.quality = job.quality ?? 92
            recipe.scale = job.scale ?? 1
            if let frame = job.frame {
                guard frame >= 0, job.first == nil, job.last == nil else {
                    throw failure("Specify one frame or an inclusive first/last range, not both.")
                }
                recipe.from = frame
            } else {
                guard (job.first == nil) == (job.last == nil),
                      (job.first ?? 0) >= 0, (job.last ?? 0) >= (job.first ?? 0) else {
                    throw failure("Specify both first and last or omit both.")
                }
                recipe.from = job.first
                recipe.through = job.last
            }
            guard (!recipe.directory || recipe.sequence || recipe.split),
                  (1...100).contains(recipe.quality), [0.5, 0.75, 1].contains(recipe.scale),
                  format != .svg || recipe.scale == 1 else {
                throw failure("Check loose output mode, JPEG quality and bitmap scale.")
            }
            return Entry(input:url,output:.image(recipe),expectClock:job.expectClock)
        }
    }

    private static func validSourceName(_ name: String) -> Bool {
        guard (1...240).contains(name.utf8.count), !name.hasPrefix("."),
              name.trimmingCharacters(in: .whitespacesAndNewlines) == name,
              name.rangeOfCharacter(from: .controlCharacters) == nil,
              !name.contains("/"), !name.contains("\\"), !name.contains(":"),
              !name.contains("\u{2028}"), !name.contains("\u{2029}") else { return false }
        return name.lowercased().hasSuffix(".animuse") || name.lowercased().hasSuffix(".animuse-pack")
    }

    private static func isNumeric(_ value: NSNumber) -> Bool {
        CFGetTypeID(value) != CFBooleanGetTypeID()
    }

    static func loadSource(_ file: URL) throws -> Source {
        let suffix = file.pathExtension.lowercased()
        guard suffix == "animuse" || suffix == "animuse-pack" else {
            throw CLIProblem("Expected .animuse or .animuse-pack.")
        }
        let data = try bounded(file, maximum: 160 * 1024 * 1024)
        if suffix == "animuse" { return try Source(project:ProjectFile.decode(data),audio:nil,audioName:nil) }
        // The shared pack decoder checks the archive and reads project JSON in
        // memory. Do not extract members or consult any external media links.
        let (project,audio,name) = try ProjectPack.load(data)
        return Source(project:project,audio:audio,audioName:name)
    }

    private static func bounded(_ file: URL, maximum: Int) throws -> Data {
        let attrs = try file.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey])
        guard attrs.isRegularFile == true, attrs.isSymbolicLink != true,
              let count = attrs.fileSize, (1...maximum).contains(count) else {
            throw CLIProblem("Expected a regular, non-symlink file within the allowed byte limit.")
        }
        let handle = try FileHandle(forReadingFrom: file)
        defer { try? handle.close() }
        let data = try handle.read(upToCount: count + 1) ?? Data()
        guard data.count == count else { throw CLIProblem("Input changed while it was read.") }
        try Task.checkCancellation()
        return data
    }

    private struct Wire: Decodable {
        let version: Int
        let jobs: [Job]
    }
    private struct Job: Decodable {
        let source: String
        let format: String
        let frame: Int?
        let first: Int?
        let last: Int?
        let split: Bool?
        let transparent: Bool?
        let loose: Bool?
        let quality: Int?
        let profile: String?
        let scale: Double?
        let audio: Bool?
        let expectClock: String?
    }
}
