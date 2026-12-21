#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

// Host stand-in for the film transport declared in AppModel+FilmPlanner.swift.
// This harness exercises the director's routing, validation, storyboard review,
// visual review and repair logic; the real URLSession transport is covered by
// FilmPlannerTests and FilmAgentTests with an intercepted protocol.
enum FilmCloudPlanner {
    enum Budget {
        case storyboard, artwork
        var idle: TimeInterval { self == .artwork ? 90 : 45 }
        var total: TimeInterval { self == .artwork ? 120 : 60 }
    }

    static func text(_ input: CloudWire.ChatInput, budget: Budget = .storyboard,
                     protocolClass: AnyClass? = nil) async throws -> String {
        throw FilmRequestError.failed
    }
}
