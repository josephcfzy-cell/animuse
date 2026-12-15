import Foundation
import SwiftUI

/// Reject redirects to non-HTTPS or credential-bearing URLs. Fetches only
/// when the user presses Download; never sends model keys or project data.
private final class PhoneConfigRedirect: NSObject, URLSessionTaskDelegate {
    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
        guard let url = request.url, (try? PhoneLiveConfig.approvedURL(url.absoluteString)) != nil else {
            completionHandler(nil); return
        }
        completionHandler(URLRequest(url: url))
    }
}

extension PhoneLiveConfig {
    static func fetch(_ text: String) async throws -> Data {
        let url = try approvedURL(text)
        let settings = URLSessionConfiguration.ephemeral
        settings.httpShouldSetCookies = false
        settings.httpCookieStorage = nil
        settings.urlCredentialStorage = nil
        settings.timeoutIntervalForRequest = 20
        settings.timeoutIntervalForResource = 30
        settings.requestCachePolicy = .reloadIgnoringLocalCacheData
        let session = URLSession(configuration: settings, delegate: PhoneConfigRedirect(), delegateQueue: nil)
        defer { session.invalidateAndCancel() }
        let (bytes, response) = try await session.bytes(from: url)
        guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode),
              let final = http.url, (try? approvedURL(final.absoluteString)) != nil else { throw Problem.response }
        guard http.expectedContentLength <= Int64(maximumBytes) else { throw Problem.size }
        var data = Data()
        for try await byte in bytes {
            guard data.count < maximumBytes else { throw Problem.size }
            data.append(byte)
        }
        _ = try decode(data)
        return data
    }

    @MainActor
    func apply(to vm: AppModel) {
        if let brushColor { vm.brushColor = brushColor }
        if let brushWidth { vm.brushWidth = brushWidth }
        if let onionFrames { vm.onionFrames = onionFrames }
        if let onionOpacity { vm.onionOpacity = onionOpacity }
        if let showBones { vm.showBones = showBones }
        if let onionSkin { vm.onionSkin = onionSkin }
        if let suggestions { vm.suggestions = suggestions }
        // An in-flight AI request must never have its model switched.
        if let cloudModel, !vm.chatBusy, !vm.isPlanning, !vm.filmAgent.isRunning {
            vm.cloudModel = cloudModel
        }
    }
}
