import Foundation

extension AppModel {
    /// The system file picker, not a supplied AI pathname, grants read access.
    func importEXR(from url: URL) async {
        let epoch = documentEpoch
        let version = revision
        do {
            let proxy = try await Self.decodeEXR(url)
            guard !Task.isCancelled, documentEpoch == epoch else { return }
            guard revision == version else {
                showToast("工程已改变，本次未添加 EXR；请重新导入。", error: true)
                return
            }
            let addition = try proxy.adding(to: project)
            mutate(label: "导入 EXR", coalesce: 0) { $0 = addition.project }
            selection = .layer(addition.layer)
            let notice = proxy.clipped ? "，超范围颜色已裁切" : ""
            showToast("已导入 \(proxy.color.title) → 8 位 sRGB 图层\(notice)。源文件未改动。")
        } catch is CancellationError { return }
        catch {
            guard documentEpoch == epoch else { return }
            showToast("EXR 导入失败：\(error.localizedDescription)", error: true)
        }
    }

    private nonisolated static func decodeEXR(_ url: URL) async throws -> EXRPlate {
        try Task.checkCancellation()
        return try EXRPlate.load(url)
    }
}
