import Foundation
#if canImport(Darwin)
import Darwin
#else
import Glibc
#endif

/// Only callers holding user-selected local URLs can prepare a job. File identity
/// is its bytes, not a filename. Project metadata is never interpreted as a path.
enum PortableMediaFiles {
    typealias Problem = PortableMedia.Problem
    typealias Entry = PortableMedia.Entry

    struct Snapshot {
        let bytes: Data
        let suffix: String
        let stamp: MediaIdentity
        let version: Version
    }

    struct Version: Equatable {
        let size: Int
        let inode: UInt64
        let modified: Date
    }

    struct Choice {
        let target: Entry
        let source: Snapshot
    }

    /// In-memory only. Never reconstructed from a document or sent to a
    /// planner. A source may drive multiple already reviewed targets.
    struct Follow {
        let url: URL
        var version: Version
        var stamp: MediaIdentity
        let targets: [Entry]
        let leaf: String?
        /// For local review only, never included in chat messages or a pack.
        var relativeLabel: String {
            guard let leaf, let keys = try? PortableMediaFiles.relativeKeys(url),
                  let index = keys.firstIndex(of:leaf) else { return url.lastPathComponent }
            return url.pathComponents.suffix(index+1).joined(separator:"/")
        }
    }

    struct Preview {
        let choices: [Choice]
        let intent: PortableMedia.Intent
        var registration = false
        var sources: [Follow] = []
        var leaves: [PortableMedia.Target:String] {
            var result = [PortableMedia.Target:String]()
            for s in sources {
                guard let leaf = s.leaf else { continue }
                for target in s.targets { result[target.id] = leaf }
            }
            return result
        }
        var isChange: Bool { choices.contains { $0.target.stamp != nil && $0.target.stamp != $0.source.stamp } }
        var byteCount: Int {
            Set(choices.map { $0.source.stamp }).reduce(0) { $0 + $1.bytes }
        }
    }

    static func version(of url: URL) throws -> Version {
        guard url.isFileURL, (url.host ?? "").isEmpty else { throw Problem.file }
        #if canImport(Darwin)
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        #endif
        return try signature(url)
    }

    private static func signature(_ url: URL) throws -> Version {
        guard url.isFileURL,
              let info = try? FileManager.default.attributesOfItem(atPath: url.path),
              info[.type] as? FileAttributeType == .typeRegular,
              let bytes = (info[.size] as? NSNumber)?.intValue,
              let modified = info[.modificationDate] as? Date else { throw Problem.file }
        guard (1...MediaIdentity.byteLimit).contains(bytes) else { throw Problem.size }
        return Version(size: bytes, inode: (info[.systemFileNumber] as? NSNumber)?.uint64Value ?? 0, modified: modified)
    }

    /// Verify the final component, check both ends of the read, and bound
    /// memory even when the file grows between the stat and the descriptor.
    private static func read(_ url: URL, remaining: Int) throws -> Snapshot {
        let before = try signature(url)
        guard before.size <= remaining else { throw Problem.size }
        let descriptor = open(url.path, O_RDONLY | O_CLOEXEC | O_NOFOLLOW | O_NONBLOCK)
        guard descriptor >= 0 else { throw Problem.file }
        let file = FileHandle(fileDescriptor: descriptor, closeOnDealloc: true)
        defer { try? file.close() }
        var statInfo = stat()
        guard fstat(descriptor, &statInfo) == 0, (statInfo.st_mode & S_IFMT) == S_IFREG,
              statInfo.st_size == before.size,
              before.inode == 0 || before.inode == UInt64(statInfo.st_ino) else { throw Problem.file }
        var bytes = Data()
        bytes.reserveCapacity(before.size)
        while bytes.count < before.size {
            try Task.checkCancellation()
            guard let chunk = try file.read(upToCount: min(before.size - bytes.count, 1024 * 1024)),
                  !chunk.isEmpty else { throw Problem.changed }
            bytes.append(chunk)
        }
        guard try file.read(upToCount: 1)?.isEmpty != false, try signature(url) == before else { throw Problem.changed }
        let suffix = url.pathExtension.lowercased()
        return Snapshot(bytes: bytes, suffix: suffix, stamp: PortableMedia.fingerprint(bytes), version: before)
    }

    static func snapshot(_ url: URL, remaining: Int = MediaIdentity.byteLimit) throws -> Snapshot {
        guard url.isFileURL, (url.host ?? "").isEmpty else { throw Problem.file }
        #if canImport(Darwin)
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        var coordinationError: NSError?
        var result: Result<Snapshot, Error>?
        NSFileCoordinator(filePresenter: nil).coordinate(readingItemAt: url, options: .withoutChanges, error: &coordinationError) { localURL in
            result = Result { try read(localURL, remaining: remaining) }
        }
        guard coordinationError == nil, let result else { throw Problem.file }
        return try result.get()
        #else
        return try read(url, remaining: remaining)
        #endif
    }

    /// New imported audio, image sequences and sampled videos get a portable
    /// identity without changing the legacy import limits for larger assets.
    static func imported(_ url: URL) -> MediaIdentity? {
        try? read(url, remaining: MediaIdentity.byteLimit).stamp
    }

    static func imported(_ data: Data) -> MediaIdentity? {
        guard (1...MediaIdentity.byteLimit).contains(data.count) else { return nil }
        return PortableMedia.fingerprint(data)
    }

    static func preview(_ source: Snapshot, for target: Entry, intent: PortableMedia.Intent) throws -> Preview {
        if intent == .exact, target.stamp != source.stamp { throw Problem.mismatch }
        return Preview(choices: [Choice(target: target, source: source)], intent: intent)
    }

    /// Relink in any order. Every selected source must be accounted for; two
    /// renamed duplicates or one unknown file abort the whole operation.
    static func match(_ selected: [URL], in project: Project) throws -> Preview {
        guard (1...64).contains(selected.count) else { throw Problem.size }
        let stored = PortableMedia.entries(in: project)
        var budget = MediaIdentity.byteLimit
        var seen = Set<MediaIdentity>()
        var choices = [Choice]()
        for url in selected {
            try Task.checkCancellation()
            let data = try snapshot(url, remaining: budget)
            budget -= data.bytes.count
            guard seen.insert(data.stamp).inserted else { throw Problem.duplicate }
            let targets = stored.filter { $0.stamp == data.stamp }
            guard !targets.isEmpty else { throw Problem.mismatch }
            guard targets.count <= 256 - choices.count else { throw Problem.size }
            choices += targets.map { Choice(target: $0, source: data) }
        }
        return Preview(choices: choices.sorted { $0.target.slot < $1.target.slot }, intent: .exact)
    }

    /// A one-component relative location. Normalize Unicode across providers;
    /// preserve case and the extension. Never concatenate a document-supplied
    /// name with a directory or try sibling files, even on the same device.
    static func leafKey(_ url: URL) throws -> String {
        let name = url.lastPathComponent.precomposedStringWithCanonicalMapping
        guard url.isFileURL, (url.host ?? "").isEmpty, !name.isEmpty,
              name != ".", name != "..", name.utf8.count <= 1024,
              name.rangeOfCharacter(from: .controlCharacters) == nil else { throw Problem.file }
        return PortableMedia.fingerprint(Data(("Animuse/leaf/v1:" + name).utf8)).sha256
    }

    /// A temporary basket of security-scoped file URLs. iOS providers can
    /// restrict one pick to one folder. Keep each original URL (never its
    /// standardized copy), allow the user to add siblings from other folders,
    /// and do not read anything until they explicitly ask for a review.
    struct Selection {
        private(set) var urls = [URL]()
        private(set) var labels = [String]()
        // Only the local review UI supplies indexes. No project, command,
        // planner reply or chat transcript can encode these assignments.
        var assignments = [PortableMedia.Target:Int]()

        mutating func append(_ picked:[URL]) throws {
            guard !picked.isEmpty, picked.count <= 64 - urls.count else { throw Problem.size }
            let all = urls + picked
            let names = try Self.labels(for:all)
            urls = all; labels = names
        }

        mutating func remove(_ index:Int) {
            guard urls.indices.contains(index) else { return }
            urls.remove(at:index)
            labels = (try? Self.labels(for:urls)) ?? urls.map(\.lastPathComponent)
            guard urls.count > 1 else { assignments.removeAll(); return }
            // A removed slot must never silently retarget the next file.
            assignments = assignments.compactMapValues { $0 == index ? nil : $0 > index ? $0 - 1 : $0 }
        }

        private static func labels(for urls:[URL]) throws -> [String] {
            let candidates = try urls.map(relativeComponents)
            var counts = [String:Int]()
            for names in candidates {
                for name in names { counts[name, default:0] += 1 }
            }
            return try candidates.map { paths in
                guard let first = paths.first(where:{ counts[$0] == 1 }) else { throw RouteProblem.ambiguous }
                return first
            }
        }
    }

    enum RouteProblem: LocalizedError {
        case ambiguous, assign, wrong, unrecognised
        var errorDescription:String? {
            switch self {
            case .ambiguous: return "所选来源重名且位置无法区分。请移除重复项，或保留不同的上级目录后重新选择。"
            case .assign: return "所选文件内容相同。请展开「指定同内容原件的目标」，为每个对应目标分别指定来源。"
            case .wrong: return "指定的原件与目标指纹不一致。请核对来源与目标序号。"
            case .unrecognised: return "没有匹配的登记位置。请保留登记时的文件名和相对目录，或用内容一致的原件重新登记。"
            }
        }
    }

    /// Read no directories. Hash only relative suffixes derived from specific
    /// files the user chose. Reject dot segments rather than resolving them.
    private static func relativeComponents(_ url:URL) throws -> [String] {
        _ = try leafKey(url)
        guard url.user == nil, url.password == nil, url.query == nil, url.fragment == nil,
              !url.hasDirectoryPath, url.path.hasPrefix("/"),
              !url.pathComponents.contains("."), !url.pathComponents.contains(".."),
              !url.path.utf8.contains(0) else { throw Problem.file }
        let components = url.pathComponents.dropFirst().suffix(16).map { $0.precomposedStringWithCanonicalMapping }
        guard let file = components.last else { throw Problem.file }
        var parts = [file], suffix = file
        for directory in components.dropLast().reversed() {
            guard !directory.isEmpty, directory != ".", directory != "..",
                  directory.utf8.count <= 1024, directory.rangeOfCharacter(from:.controlCharacters) == nil
            else { break }
            suffix = directory + "/" + suffix
            parts.append(suffix)
        }
        return parts
    }

    static func relativeKeys(_ url:URL) throws -> [String] {
        let paths = try relativeComponents(url)
        return [try leafKey(url)] + paths.dropFirst().map {
            PortableMedia.fingerprint(Data(("Animuse/relative/v1:" + $0).utf8)).sha256
        }
    }

    /// Bind by exact existing CONTENT. If two originals start as the same
    /// bytes (e.g. placeholder plates), explicit local per-target assignments
    /// can split them into separate future routes. Refresh only by previously
    /// registered relative identity, never by guessed content or picker order.
    static func portable(_ urls:[URL], in project:Project, register:Bool,
                         assignments:[PortableMedia.Target:Int] = [:]) throws -> Preview {
        guard (1...64).contains(urls.count) else { throw Problem.size }
        guard assignments.count <= 256, register || assignments.isEmpty,
              assignments.values.allSatisfy(urls.indices.contains) else { throw RouteProblem.wrong }
        let entries = PortableMedia.entries(in:project)
        var budget = MediaIdentity.byteLimit, leaves = Set<String>()
        var targets = Set<PortableMedia.Target>()
        var jobs = [Follow](), picks = [Choice]()
        let candidates = try urls.map(relativeKeys)
        let frequency = Dictionary(grouping:candidates.flatMap { $0 },by:{ $0 }).mapValues(\.count)
        let registered = Set(entries.compactMap(\.leaf))
        var replacedAliases = Set<String>()
        let routes = try candidates.map { keys -> String in
            let found = keys.filter(registered.contains)
            if !register && found.isEmpty { throw RouteProblem.unrecognised }
            // Re-registering all verified originals can refine an old single-
            // leaf alias into two nested aliases. Never infer this on refresh.
            let unique = found.filter { frequency[$0] == 1 }
            if register { replacedAliases.formUnion(found.filter { frequency[$0] != 1 }) }
            guard register || (found.count == 1 && unique.count == 1),
                  unique.count <= 1,
                  let key = unique.first ?? keys.first(where:{ frequency[$0] == 1 }),
                  leaves.insert(key).inserted else { throw RouteProblem.ambiguous }
            return key
        }
        let inputs = try urls.map { url -> Snapshot in
            try Task.checkCancellation()
            let input = try snapshot(url,remaining:budget)
            budget -= input.bytes.count
            return input
        }
        let copies = Dictionary(grouping:inputs.indices,by:{ inputs[$0].stamp })
        for (i,url) in urls.enumerated() {
            try Task.checkCancellation()
            let leaf = routes[i], source = inputs[i]
            let known = entries.filter { $0.leaf == leaf && $0.stamp != nil }
            let selected:[Entry]
            if register {
                let matching = entries.filter { $0.stamp == source.stamp }
                // Selecting a renamed single copy must not collapse already
                // separated routes back to a shared basename.
                let split = Set(matching.compactMap(\.leaf)).count > 1
                if (copies[source.stamp]?.count ?? 0) > 1 || (split && known.isEmpty) {
                    guard matching.allSatisfy({ assignments[$0.id] != nil }) else { throw RouteProblem.assign }
                }
                selected = matching.filter { item in
                    if let specific = assignments[item.id] { return specific == i }
                    // Already split aliases may converge on identical bytes.
                    // Re-registering one must not merge the others by accident.
                    if !known.isEmpty, let existing = item.leaf, existing != leaf { return false }
                    return true
                }
            } else { selected = known }
            guard !selected.isEmpty else { throw Problem.mismatch }
            guard selected.count <= 256 - picks.count else { throw Problem.size }
            guard Set(known.compactMap(\.stamp)).count <= 1,
                  !register || known.allSatisfy({ $0.stamp == source.stamp }) else { throw RouteProblem.ambiguous }
            for item in selected {
                guard targets.insert(item.id).inserted else { throw Problem.duplicate }
                picks.append(Choice(target:item, source:source))
            }
            jobs.append(Follow(url:url,version:source.version,stamp:source.stamp,targets:selected,leaf:leaf))
        }
        guard assignments.keys.allSatisfy(targets.contains) else { throw RouteProblem.wrong }
        guard entries.allSatisfy({ item in
            guard let alias = item.leaf, replacedAliases.contains(alias) else { return true }
            return targets.contains(item.id)
        }) else { throw RouteProblem.ambiguous }
        return Preview(choices:picks.sorted { $0.target.slot < $1.target.slot },
                       intent:register ? .exact : .replace, registration:register, sources:jobs)
    }

    /// A stage owns only the fresh local audio copies it created. Rejected,
    /// cancelled or stale results clean themselves up, never a previously
    /// published or an externally selected file.
    final class Stage {
        let project: Project
        private(set) var files = [URL]()
        private var committed = false
        fileprivate init(project: Project, files: [URL]) { self.project = project; self.files = files }
        func adopt() { committed = true }
        func discard() {
            if !committed { for url in files { try? FileManager.default.removeItem(at: url) }; files = [] }
        }
        deinit { discard() }
    }

    struct Decoder {
        var still: (Data) throws -> Data
        var video: (URL, MediaSamples) async throws -> [Data]
        var audio: (URL) throws -> Double
    }

    /// Decoders see exactly the bytes the user reviewed, never a reopened or
    /// edited original. Audio goes to unique local copies so undo stays playable.
    static func stage(_ preview: Preview, in project: Project, directory: URL, decoder: Decoder) async throws -> Stage {
        guard directory.isFileURL else { throw Problem.file }
        let leaves = preview.leaves
        if preview.registration {
            let current = PortableMedia.entries(in:project)
            guard preview.intent == .exact, !preview.choices.isEmpty,
                  preview.choices.count == leaves.count else { throw Problem.invalid }
            var bound = project
            for pick in preview.choices {
                try Task.checkCancellation()
                let item = pick.target
                guard item.slot > 0, current.indices.contains(item.slot-1), current[item.slot-1] == item,
                      pick.source.stamp == item.stamp, let leaf = leaves[item.id] else { throw Problem.changed }
                try PortableMedia.bindLeaf(leaf, target:item.id, in:&bound)
            }
            try ProjectFile.validate(bound)
            // Recording a mapping is not an import. Keep original pixels and
            // sound file IDs byte-identical, including intentionally offline media.
            return Stage(project:bound,files:[])
        }
        var writes = [URL]()
        var complete = false
        defer { if !complete { for url in writes { try? FileManager.default.removeItem(at: url) } } }
        var updates = [PortableMedia.Update]()
        var audioCache = [MediaIdentity: (file: String, duration: Double)]()
        var remaining = 192 * 1024 * 1024
        func reserve(_ data: Data) throws {
            guard !data.isEmpty, data.count <= remaining else { throw Problem.size }
            remaining -= data.count
        }
        for choice in preview.choices {
            try Task.checkCancellation()
            let item = choice.target, picked = choice.source
            let payload: PortableMedia.Payload
            switch item.id {
            case .image:
                let png = try decoder.still(picked.bytes)
                try reserve(png)
                payload = .still(png)
            case .video:
                guard let samples = item.samples else { throw Problem.layout }
                try samples.validate()
                let ext = ["mov","mp4","m4v"].contains(picked.suffix) ? picked.suffix : "mov"
                let tmp = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + "." + ext)
                try picked.bytes.write(to: tmp, options: .withoutOverwriting)
                defer { try? FileManager.default.removeItem(at: tmp) }
                let frames = try await decoder.video(tmp, samples)
                guard frames.count == samples.count else { throw Problem.timeline }
                for frame in frames { try reserve(frame) }
                payload = .reel(frames)
            case .master, .clip:
                if let prior = audioCache[picked.stamp] {
                    payload = .audio(localName: prior.file, duration: prior.duration)
                } else {
                    let ext = ["wav","aif","aiff","m4a","mp3","aac","caf","mp4","flac","alac"].contains(picked.suffix) ? picked.suffix : "m4a"
                    let file = "media-" + UUID().uuidString + "." + ext
                    let output = directory.appendingPathComponent(file)
                    try picked.bytes.write(to: output, options: .withoutOverwriting)
                    writes.append(output)
                    let duration = try decoder.audio(output)
                    audioCache[picked.stamp] = (file, duration)
                    payload = .audio(localName: file, duration: duration)
                }
            }
            updates.append(.init(entry: item, stamp: picked.stamp, payload: payload))
        }
        try Task.checkCancellation()
        var next = project
        try PortableMedia.install(updates, intent: preview.intent, in: &next)
        if !leaves.isEmpty {
            for update in updates {
                guard let leaf = leaves[update.entry.id], update.entry.leaf == leaf else { throw Problem.changed }
                try PortableMedia.bindLeaf(leaf,target:update.entry.id,in:&next)
            }
            try ProjectFile.validate(next)
        }
        if !writes.isEmpty {
            var available = MediaIdentity.byteLimit
            for file in Set(next.audioArrangement?.fileClips.map { $0.source.fileName } ?? []) {
                guard ProjectFile.isFileName(file) else { throw Problem.file }
                // A single-file transfer can have more than one missing clip.
                // Allow incremental repair, never follow symlinks to size one.
                let source = directory.appendingPathComponent(file)
                if !FileManager.default.fileExists(atPath: source.path) { continue }
                let size = try signature(source).size
                guard size <= available else { throw Problem.size }
                available -= size
            }
        }
        try Task.checkCancellation()
        complete = true
        return Stage(project: next, files: writes)
    }
}
