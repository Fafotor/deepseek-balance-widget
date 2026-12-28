import Foundation
import WidgetKit

struct SharedBalanceInfo: Codable {
    let currency: String
    let total_balance: String
    let granted_balance: String
    let topped_up_balance: String
}

struct SharedBalanceResponse: Codable {
    let is_available: Bool
    let balance_infos: [SharedBalanceInfo]
}

struct WidgetSharedState: Codable {
    var apiKey: String?
    var balance: SharedBalanceResponse?
    var updatedAt: Date?
    var cnyRubBuy: Double?
    var usdRubBuy: Double?
    var ratesUpdatedAt: Date?
    var ratesError: String?
}

enum SharedStateStore {
    static let widgetKind = "DeepSeekBalanceWidget"

    /// Widget extension is sandboxed, so its container is the only shared location
    /// both the main app and the widget can access reliably with ad-hoc signing.
    static var fileURL: URL? {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Containers/app.vibe.DeepSeekBalance.Widget/Data/Library/Application Support/DeepSeekBalance/state.json")
    }

    static func write(_ state: WidgetSharedState) {
        guard let url = fileURL else { return }
        do {
            let dir = url.deletingLastPathComponent()
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            let encoder = JSONEncoder()
            encoder.dateEncodingStrategy = .secondsSince1970
            let data = try encoder.encode(state)
            try data.write(to: url, options: .atomic)
            try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
        } catch {
            // Widget cache is best-effort; main app continues working.
        }
        WidgetCenter.shared.reloadTimelines(ofKind: widgetKind)
    }

    static func read() -> WidgetSharedState? {
        guard let url = fileURL, let data = try? Data(contentsOf: url) else { return nil }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .secondsSince1970
        return try? decoder.decode(WidgetSharedState.self, from: data)
    }
}
