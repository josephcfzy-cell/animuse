import Foundation

/// Session-only authority for concrete, reviewed source / target pairs. No
/// directory scan or access grant can follow a saved document to another Mac.
extension AppModel {
    func endMediaWatch() {
        mediaWatchTask?.cancel()
        mediaWatchTask = nil
        watchedMedium = nil
        watchedMediaTargets = []
    }

    func startMediaWatch(item: PortableMedia.Entry, url: URL, observed: PortableMediaFiles.Version,
                         directory: URL, decoder: PortableMediaFiles.Decoder,
                         interval: UInt64 = 2_000_000_000) {
        guard let stamp = item.stamp else { endMediaWatch(); return }
        let leaf = item.leaf.flatMap { key in
            (try? PortableMediaFiles.relativeKeys(url).contains(key)) == true ? key : nil
        }
        startMediaWatch(sources:[.init(url:url,version:observed,stamp:stamp,targets:[item],leaf:leaf)],
                        directory:directory,decoder:decoder,interval:interval)
    }

    func startMediaWatch(sources: [PortableMediaFiles.Follow],
                         directory: URL, decoder: PortableMediaFiles.Decoder,
                         interval: UInt64 = 2_000_000_000) {
        endMediaWatch()
        let ids = sources.flatMap { $0.targets.map(\.id) }
        guard (1...64).contains(sources.count), (1...256).contains(ids.count),
              let first = ids.first, Set(ids).count == ids.count, directory.isFileURL,
              sources.allSatisfy({ $0.url.isFileURL && ($0.url.host ?? "").isEmpty && !$0.targets.isEmpty }) else { return }
        let epoch = documentEpoch
        watchedMedium = first
        watchedMediaTargets = Set(ids)
        mediaWatchTask = Task { @MainActor [weak self] in
            var observed = sources, ticks = 0
            while !Task.isCancelled {
                do {
                    try await Task.sleep(nanoseconds: interval)
                    guard let vm = self, vm.documentEpoch == epoch, vm.watchedMedium == first else { return }
                    if vm.portableMediaBusy || vm.isPlaying || vm.drag != nil || !vm.strokePoints.isEmpty ||
                        vm.pendingStudioHandoff != nil { continue }
                    let ticket = vm.mediaRevision
                    let current = PortableMedia.entries(in:vm.project)
                    var map = [PortableMedia.Target:PortableMedia.Entry]()
                    for item in current {
                        guard map.updateValue(item,forKey:item.id) == nil else { throw PortableMedia.Problem.duplicate }
                    }
                    for source in observed {
                        for target in source.targets {
                            guard let entry = map[target.id], entry.stamp == source.stamp,
                                  entry.samples == target.samples, source.leaf == nil || entry.leaf == source.leaf
                            else { vm.endMediaWatch(); return }
                        }
                    }
                    // Refreshing a group is all-or-nothing. A bad file in the
                    // same poll cannot partially move sound or replace a plate.
                    ticks += 1
                    let sweep = ticks >= 30
                    if sweep { ticks = 0 }
                    let state = observed, entries = map
                    let job = Task.detached(priority:.utility) {
                        try PortableMediaFiles.changes(state, entries:entries, force:sweep)
                    }
                    let (versions, preview) = try await withTaskCancellationHandler(
                        operation:{ try await job.value }, onCancel:{ job.cancel() })
                    try Task.checkCancellation()
                    guard ticket == vm.mediaRevision else { continue }
                    guard let preview else { observed = versions; continue }
                    let stage = try await PortableMediaFiles.stage(preview,in:vm.project,directory:directory,decoder:decoder)
                    try Task.checkCancellation()
                    guard ticket == vm.mediaRevision, !vm.portableMediaBusy, vm.pendingStudioHandoff == nil,
                          !vm.isPlaying, vm.drag == nil, vm.strokePoints.isEmpty else {
                        stage.discard()
                        continue
                    }
                    if try vm.commitMedia(stage, at:ticket, live:true) {
                        let audio = preview.choices.contains { $0.target.id.audio && $0.target.id != .master }
                        vm.showToast("已刷新 \(preview.choices.count) 项外部媒体，可撤销。" + (audio ? "请重新应用混音。" : ""))
                    }
                    observed = versions
                } catch {
                    guard !Task.isCancelled, let vm = self, vm.documentEpoch == epoch, vm.watchedMedium == first else { return }
                    vm.endMediaWatch()
                    vm.showToast("外部媒体刷新已停止。原件不可用或格式有误，保留最后可用版本。", error:true)
                    return
                }
            }
        }
    }
}

extension PortableMediaFiles {
    static func changes(_ sources:[Follow], entries:[PortableMedia.Target:Entry],
                        force:Bool) throws -> ([Follow], Preview?) {
        var next = sources, choices = [Choice](), changed = [Follow](), budget = MediaIdentity.byteLimit
        for (i,source) in sources.enumerated() {
            try Task.checkCancellation()
            let version = try version(of:source.url)
            if !force && version == source.version { continue }
            let file = try snapshot(source.url,remaining:budget)
            budget -= file.bytes.count
            next[i].version = file.version
            guard file.stamp != source.stamp else { continue }
            next[i].stamp = file.stamp
            changed.append(next[i])
            for target in source.targets {
                guard let entry = entries[target.id], entry.stamp == source.stamp,
                      entry.samples == target.samples else { throw Problem.changed }
                choices.append(Choice(target:entry,source:file))
            }
        }
        return (next, choices.isEmpty ? nil : Preview(choices:choices,intent:.replace,sources:changed))
    }
}
