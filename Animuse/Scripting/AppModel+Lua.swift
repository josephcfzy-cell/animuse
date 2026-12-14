import Foundation

extension AppModel {
    /// The preview already contains the final Project. Never run a script
    /// again on Apply; even a non-deterministic edit cannot change its result.
    func commitLuaPreview(_ preview: LuaProgram.Preview, source: String) throws {
        let candidate = try LuaProgram.reviewed(preview, source: source, project: project,
                                               epoch: documentEpoch, revision: revision)
        pause()
        mutate(label: "应用 Lua 脚本", coalesce: 0) { $0 = candidate }
    }
}
