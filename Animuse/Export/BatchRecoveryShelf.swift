import Foundation

/// Keep each open editor's queue separate. Journal files live in Application
/// Support, *not* in the user-visible document / MP4 library. Enumerating this
/// shelf never opens a project or resumes production automatically.
@MainActor
final class BatchRecoveryShelf {
    struct Item: Identifiable, Sendable {
        let id: UUID
        let date: Date
        let title: String
        let completed: Int
        let count: Int
    }

    private final class Lease {
        weak var owner: BatchRenderQueue?
        init(_ queue: BatchRenderQueue) { owner = queue }
    }

    private let root: URL
    private var leases: [UUID: Lease] = [:]

    init(root: URL) { self.root = root }

    private func url(_ id: UUID) -> URL {
        root.appendingPathComponent(id.uuidString + ".json")
    }

    func makeQueue(directory: URL, worker: any BatchRenderWorker) -> BatchRenderQueue {
        leases = leases.filter { $0.value.owner != nil }
        let id = UUID()
        let queue = BatchRenderQueue(directory: directory, worker: worker, checkpoint: url(id))
        leases[id] = Lease(queue)
        return queue
    }

    func available() async -> [Item] {
        let root = self.root
        let items: [Item] = await Task.detached(priority: .utility) {
            let list = (try? FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys:
                [.contentModificationDateKey, .isRegularFileKey, .isSymbolicLinkKey])) ?? []
            return list.compactMap { url -> Item? in
                guard let id = UUID(uuidString: url.deletingPathExtension().lastPathComponent),
                      url.lastPathComponent == id.uuidString + ".json",
                      let attrs = try? url.resourceValues(forKeys: [.contentModificationDateKey, .isRegularFileKey, .isSymbolicLinkKey]),
                      attrs.isRegularFile == true, attrs.isSymbolicLink != true, let date = attrs.contentModificationDate,
                      let saved = try? BatchCheckpoint.read(url), let first = saved.rows.first else { return nil }
                return Item(id: id, date: date, title: first.title,
                            completed: saved.rows.filter { $0.movie != nil }.count, count: saved.rows.count)
            }.sorted { $0.date > $1.date }
        }.value
        return items.filter { leases[$0.id]?.owner == nil }
    }

    func restore(_ item: Item, to queue: BatchRenderQueue) async throws {
        guard leases[item.id]?.owner == nil, queue.jobs.isEmpty, !queue.isRestoring else {
            throw BatchRenderProblem.checkpoint
        }
        leases[item.id] = Lease(queue)
        do {
            try await queue.restore(from: url(item.id))
            leases = leases.filter { $0.key == item.id || ($0.value.owner != nil && $0.value.owner !== queue) }
        } catch {
            leases.removeValue(forKey: item.id)
            throw error
        }
    }
}
