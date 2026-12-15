import Foundation

/// Data-only, explicitly approved development settings. No executable code,
/// endpoint, API key, credential or project document is accepted.
struct PhoneLiveConfig: Codable, Equatable {
    static let storageKey = "developer.live-config.v1"
    static let maximumBytes = 64 * 1024
    static let sample = """
    {
      "schemaVersion": 1,
      "accentHex": "#F4F4F4",
      "brushColor": "#FF9F0A",
      "brushWidth": 16,
      "onionFrames": 2,
      "onionOpacity": 0.35,
      "showBones": true,
      "onionSkin": false,
      "suggestions": ["让角色挥挥手", "工具清单"]
    }
    """

    let schemaVersion: Int
    var accentHex: String?
    var brushColor: String?
    var brushWidth: Double?
    var onionFrames: Int?
    var onionOpacity: Double?
    var showBones: Bool?
    var onionSkin: Bool?
    var suggestions: [String]?
    var cloudModel: String?

    enum Problem: LocalizedError {
        case size, shape, unknown, version, range, url, response
        var errorDescription: String? {
            switch self {
            case .size: return "配置为空或超过 64 KB。"
            case .shape: return "配置必须是有效的 JSON 对象，字段类型须符合示例。"
            case .unknown: return "包含未支持的字段，未应用任何配置。"
            case .version: return "不支持此配置版本。"
            case .range: return "配置参数超出允许范围。"
            case .url: return "只允许无凭据、无查询参数的 HTTPS 配置地址。"
            case .response: return "下载失败：请检查 HTTPS 地址及服务器响应。"
            }
        }
    }

    static func decode(_ data: Data) throws -> Self {
        guard !data.isEmpty, data.count <= maximumBytes else { throw Problem.size }
        guard let fields = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else { throw Problem.shape }
        let allowed: Set<String> = ["schemaVersion", "accentHex", "brushColor", "brushWidth", "onionFrames", "onionOpacity", "showBones", "onionSkin", "suggestions", "cloudModel"]
        guard Set(fields.keys).isSubset(of: allowed) else { throw Problem.unknown }
        guard let value = try? JSONDecoder().decode(Self.self, from: data) else { throw Problem.shape }
        guard value.schemaVersion == 1 else { throw Problem.version }
        for hex in [value.accentHex, value.brushColor].compactMap({ $0 }) {
            guard hex.range(of: "^#[0-9A-Fa-f]{6}$", options: .regularExpression) != nil else { throw Problem.range }
        }
        if let width = value.brushWidth, !width.isFinite || !(1...100).contains(width) { throw Problem.range }
        if let opacity = value.onionOpacity, !opacity.isFinite || !(0...1).contains(opacity) { throw Problem.range }
        if let frames = value.onionFrames, !(1...6).contains(frames) { throw Problem.range }
        if let suggestions = value.suggestions {
            guard (1...8).contains(suggestions.count), suggestions.allSatisfy({ !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && $0.count <= 120 && !$0.contains("\n") }) else { throw Problem.range }
        }
        if let model = value.cloudModel {
            guard (1...120).contains(model.count), model.range(of: "^[A-Za-z0-9._:/-]+$", options: .regularExpression) != nil else { throw Problem.range }
        }
        return value
    }

    static func approvedURL(_ text: String) throws -> URL {
        guard let parts = URLComponents(string: text.trimmingCharacters(in: .whitespacesAndNewlines)),
              parts.scheme?.lowercased() == "https", let host = parts.host, !host.isEmpty,
              parts.user == nil, parts.password == nil, parts.query == nil, parts.fragment == nil,
              let url = parts.url else { throw Problem.url }
        return url
    }
}
