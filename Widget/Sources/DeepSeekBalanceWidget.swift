import WidgetKit
import SwiftUI
import Foundation

// MARK: - Shared models (group container)

private let widgetKindID = "DeepSeekBalanceWidget"

private struct WBalanceInfo: Codable {
    let currency: String
    let total_balance: String
    let granted_balance: String
    let topped_up_balance: String

    var total: Double { Double(total_balance) ?? 0 }
    var granted: Double { Double(granted_balance) ?? 0 }
    var toppedUp: Double { Double(topped_up_balance) ?? 0 }
}

private struct WBalanceResponse: Codable {
    let is_available: Bool
    let balance_infos: [WBalanceInfo]
}

private struct WSharedState: Codable {
    var apiKey: String?
    var balance: WBalanceResponse?
    var updatedAt: Date?
    var cnyRubBuy: Double?
    var usdRubBuy: Double?
    var ratesUpdatedAt: Date?
    var ratesError: String?
}

private enum SharedWidgetStore {
    static var fileURL: URL? {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first?
            .appendingPathComponent("DeepSeekBalance/state.json")
    }

    static func read() -> WSharedState? {
        guard let url = fileURL, let data = try? Data(contentsOf: url) else { return nil }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .secondsSince1970
        return try? decoder.decode(WSharedState.self, from: data)
    }

    static func write(_ state: WSharedState) {
        guard let url = fileURL else { return }
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .secondsSince1970
        guard let data = try? encoder.encode(state) else { return }
        try? data.write(to: url, options: .atomic)
        try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
    }
}

// MARK: - Formatting

private func numberString(_ value: Double, minFraction: Int = 2, maxFraction: Int = 2) -> String {
    let f = NumberFormatter()
    f.numberStyle = .decimal
    f.minimumFractionDigits = minFraction
    f.maximumFractionDigits = maxFraction
    return f.string(from: NSNumber(value: value)) ?? String(format: "%.2f", value)
}

private func currencySymbol(_ currency: String) -> String {
    switch currency.uppercased() {
    case "CNY": return "¥"
    case "USD": return "$"
    case "RUB": return "₽"
    default: return currency.uppercased() + " "
    }
}

private func displayMoney(_ value: Double, currency: String) -> String {
    let sym = currencySymbol(currency)
    let num = numberString(value)
    return sym.count == 1 || sym.hasSuffix(" ") ? "\(sym)\(num)" : "\(sym) \(num)"
}

private func displayRub(_ value: Double) -> String {
    "\(numberString(value)) ₽"
}

private func displayRate(_ value: Double) -> String {
    numberString(value, minFraction: 2, maxFraction: 4)
}

// MARK: - Network

private enum WidgetDataLoader {
    static func fetchBalance(apiKey: String) async throws -> WBalanceResponse {
        var request = URLRequest(url: URL(string: "https://api.deepseek.com/user/balance")!)
        request.timeoutInterval = 12
        request.cachePolicy = .reloadIgnoringLocalAndRemoteCacheData
        request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse, http.statusCode == 200 else {
            throw URLError(.badServerResponse)
        }
        return try JSONDecoder().decode(WBalanceResponse.self, from: data)
    }

    static func fetchRates() async throws -> (cny: Double?, usd: Double?) {
        var request = URLRequest(url: URL(string: "https://mainfin.ru/bank/sberbank/currency")!)
        request.timeoutInterval = 12
        request.cachePolicy = .reloadIgnoringLocalAndRemoteCacheData
        request.setValue(
            "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120.0 Safari/537.36",
            forHTTPHeaderField: "User-Agent"
        )
        request.setValue("ru-RU,ru;q=0.9", forHTTPHeaderField: "Accept-Language")
        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse, http.statusCode == 200 else {
            throw URLError(.badServerResponse)
        }
        let html = String(decoding: data, as: UTF8.self)
        return (
            parseRate(html: html, id: "buy_cny"),
            parseRate(html: html, id: "buy_usd")
        )
    }

    private static func parseRate(html: String, id: String) -> Double? {
        let pattern = "id=\"\(id)\"[^>]*?data-curse-val=\"([0-9]+(?:[.,][0-9]+)?)\""
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return nil }
        let ns = html as NSString
        guard let m = regex.firstMatch(in: html, range: NSRange(location: 0, length: ns.length)), m.numberOfRanges >= 2 else { return nil }
        return Double(ns.substring(with: m.range(at: 1)).replacingOccurrences(of: ",", with: "."))
    }
}

// MARK: - Timeline

private struct BalanceEntry: TimelineEntry {
    let date: Date
    let hasKey: Bool
    let currency: String
    let total: Double
    let toppedUp: Double
    let granted: Double
    let isAvailable: Bool
    let rubTotal: Double?
    let rubRate: Double?
    let lastUpdated: Date?
    let message: String?

    static let placeholder = BalanceEntry(
        date: Date(),
        hasKey: true,
        currency: "CNY",
        total: 14.35,
        toppedUp: 14.35,
        granted: 0,
        isAvailable: true,
        rubTotal: 181.96,
        rubRate: 12.68,
        lastUpdated: Date(),
        message: nil
    )

    static func entry(from state: WSharedState?, message: String? = nil) -> BalanceEntry {
        guard let state, let info = (state.balance?.balance_infos.first(where: { $0.currency.uppercased() == "CNY" }) ?? state.balance?.balance_infos.first) else {
            return BalanceEntry(
                date: Date(),
                hasKey: !(state?.apiKey ?? "").isEmpty,
                currency: "CNY",
                total: 0,
                toppedUp: 0,
                granted: 0,
                isAvailable: true,
                rubTotal: nil,
                rubRate: nil,
                lastUpdated: state?.updatedAt,
                message: message ?? state?.ratesError
            )
        }
        let cur = info.currency.uppercased()
        let rate: Double? = cur == "CNY" ? state.cnyRubBuy : (cur == "USD" ? state.usdRubBuy : nil)
        return BalanceEntry(
            date: Date(),
            hasKey: !(state.apiKey ?? "").isEmpty,
            currency: cur,
            total: info.total,
            toppedUp: info.toppedUp,
            granted: info.granted,
            isAvailable: state.balance?.is_available ?? true,
            rubTotal: rate.map { info.total * $0 },
            rubRate: rate,
            lastUpdated: state.updatedAt,
            message: message
        )
    }
}

private struct DeepSeekProvider: TimelineProvider {
    func placeholder(in context: Context) -> BalanceEntry {
        .placeholder
    }

    func getSnapshot(in context: Context, completion: @escaping (BalanceEntry) -> Void) {
        if context.isPreview {
            completion(.placeholder)
            return
        }
        completion(BalanceEntry.entry(from: SharedWidgetStore.read()))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<BalanceEntry>) -> Void) {
        Task {
            let entry = await loadEntry()
            let next = Date().addingTimeInterval(15 * 60)
            completion(Timeline(entries: [entry], policy: .after(next)))
        }
    }

    private func loadEntry() async -> BalanceEntry {
        var state = SharedWidgetStore.read()
        let apiKey = (state?.apiKey ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !apiKey.isEmpty else {
            return BalanceEntry.entry(from: state, message: "API-ключ не задан")
        }

        var freshBalance: WBalanceResponse?
        var message: String?
        do {
            freshBalance = try await WidgetDataLoader.fetchBalance(apiKey: apiKey)
        } catch {
            message = "Нет связи с API — показан кэш"
        }

        let ratesStale: Bool = {
            guard let d = state?.ratesUpdatedAt else { return true }
            return Date().timeIntervalSince(d) > 15 * 60
        }()

        var ratesUpdated = false
        var ratesError: String?
        if ratesStale || state?.cnyRubBuy == nil || state?.usdRubBuy == nil {
            do {
                let r = try await WidgetDataLoader.fetchRates()
                if state == nil {
                    state = WSharedState(apiKey: apiKey, balance: freshBalance, updatedAt: Date(), cnyRubBuy: r.cny, usdRubBuy: r.usd, ratesUpdatedAt: Date(), ratesError: nil)
                } else {
                    let oldCny = state?.cnyRubBuy
                    let oldUsd = state?.usdRubBuy
                    state?.cnyRubBuy = r.cny ?? oldCny
                    state?.usdRubBuy = r.usd ?? oldUsd
                    state?.ratesUpdatedAt = Date()
                }
                ratesUpdated = true
            } catch {
                ratesError = "Курс Сбербанка недоступен"
            }
        }

        if state == nil {
            state = WSharedState(apiKey: apiKey, balance: freshBalance, updatedAt: freshBalance != nil ? Date() : nil, cnyRubBuy: nil, usdRubBuy: nil, ratesUpdatedAt: nil, ratesError: ratesError)
        } else if freshBalance != nil || ratesUpdated {
            if let freshBalance {
                state?.balance = freshBalance
                state?.updatedAt = Date()
            }
            state?.ratesError = ratesError
            if let state { SharedWidgetStore.write(state) }
        }

        return BalanceEntry.entry(from: state, message: message ?? ratesError)
    }
}

// MARK: - Views

private struct SmallWidgetView: View {
    let entry: BalanceEntry

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 4) {
                Image(systemName: "sparkles")
                    .font(.system(size: 11, weight: .bold))
                Text("DeepSeek")
                    .font(.system(size: 12, weight: .semibold))
                Spacer()
                Circle()
                    .fill(entry.isAvailable ? Color(red: 0.55, green: 1.0, blue: 0.65) : Color(red: 1.0, green: 0.5, blue: 0.5))
                    .frame(width: 7, height: 7)
            }

            Spacer(minLength: 0)

            if entry.hasKey {
                Text(displayMoney(entry.total, currency: entry.currency))
                    .font(.system(size: 28, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.55)
                if let rubTotal = entry.rubTotal {
                    Text("≈ \(displayRub(rubTotal))")
                        .font(.system(size: 17, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                        .opacity(0.92)
                }
            } else {
                Text("Добавьте\nAPI-ключ")
                    .font(.system(size: 17, weight: .bold, design: .rounded))
                    .lineLimit(2)
                    .minimumScaleFactor(0.8)
                Text("в приложении DeepSeek Balance")
                    .font(.system(size: 10, weight: .medium))
                    .opacity(0.75)
                    .lineLimit(2)
            }

            Spacer(minLength: 0)

            Text(footerText)
                .font(.system(size: 10, weight: .medium))
                .opacity(0.65)
                .lineLimit(1)
        }
        .foregroundStyle(.white)
    }

    private var footerText: String {
        if !entry.hasKey { return "DeepSeek Balance" }
        if let d = entry.lastUpdated {
            return "Обновлено \(d.formatted(date: .omitted, time: .shortened))"
        }
        return entry.message ?? "DeepSeek API"
    }
}

private struct MediumWidgetView: View {
    let entry: BalanceEntry

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 5) {
                Image(systemName: "sparkles")
                    .font(.system(size: 12, weight: .bold))
                Text("DeepSeek API")
                    .font(.system(size: 12, weight: .semibold))
                Circle()
                    .fill(entry.isAvailable ? Color(red: 0.55, green: 1.0, blue: 0.65) : Color(red: 1.0, green: 0.5, blue: 0.5))
                    .frame(width: 7, height: 7)
                Spacer()
                if let d = entry.lastUpdated {
                    Text(d.formatted(date: .omitted, time: .shortened))
                        .font(.system(size: 10, weight: .medium))
                        .opacity(0.6)
                }
            }

            if entry.hasKey {
                HStack(alignment: .top, spacing: 10) {
                    VStack(alignment: .leading, spacing: 1) {
                        Text(displayMoney(entry.total, currency: entry.currency))
                            .font(.system(size: 32, weight: .bold, design: .rounded))
                            .monospacedDigit()
                            .lineLimit(1)
                            .minimumScaleFactor(0.6)
                        Text("Общий баланс")
                            .font(.system(size: 10, weight: .medium))
                            .opacity(0.65)
                    }
                    Spacer(minLength: 4)
                    if let rubTotal = entry.rubTotal {
                        VStack(alignment: .trailing, spacing: 1) {
                            Text("≈ \(displayRub(rubTotal))")
                                .font(.system(size: 22, weight: .bold, design: .rounded))
                                .monospacedDigit()
                                .lineLimit(1)
                                .minimumScaleFactor(0.65)
                            if let rate = entry.rubRate {
                                Text("Сбербанк: 1 \(entry.currency) = \(displayRate(rate)) ₽")
                                    .font(.system(size: 9.5, weight: .medium))
                                    .opacity(0.68)
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.75)
                            }
                        }
                    }
                }

                Divider().overlay(.white.opacity(0.25))

                HStack(alignment: .bottom) {
                    metric("Пополнено", entry.toppedUp, entry.currency)
                    Spacer()
                    metric("Бонусный", entry.granted, entry.currency)
                }
            } else {
                Spacer(minLength: 0)
                Text("Добавьте API-ключ в приложении DeepSeek Balance")
                    .font(.system(size: 15, weight: .semibold, design: .rounded))
                    .lineLimit(2)
                Text("Нажмите ✦ в строке меню → шестерёнка → вставьте ключ")
                    .font(.system(size: 10, weight: .medium))
                    .opacity(0.72)
                    .lineLimit(2)
                Spacer(minLength: 0)
            }
        }
        .foregroundStyle(.white)
    }

    private func metric(_ title: String, _ value: Double, _ currency: String) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(title)
                .font(.system(size: 9.5, weight: .medium))
                .opacity(0.65)
            Text(displayMoney(value, currency: currency))
                .font(.system(size: 13, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.75)
        }
    }
}

private struct DeepSeekWidgetEntryView: View {
    @Environment(\.widgetFamily) private var family
    let entry: BalanceEntry

    var body: some View {
        Group {
            switch family {
            case .systemSmall:
                SmallWidgetView(entry: entry)
            default:
                MediumWidgetView(entry: entry)
            }
        }
        .containerBackground(for: .widget) {
            ZStack {
                LinearGradient(
                    colors: [
                        Color(red: 0.25, green: 0.28, blue: 0.82),
                        Color(red: 0.08, green: 0.47, blue: 0.80)
                    ],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
                Circle()
                    .fill(Color.white.opacity(0.10))
                    .frame(width: 190, height: 190)
                    .offset(x: 90, y: 60)
            }
        }
    }
}

// MARK: - Widget

struct DeepSeekBalanceWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: widgetKindID, provider: DeepSeekProvider()) { entry in
            DeepSeekWidgetEntryView(entry: entry)
        }
        .configurationDisplayName("DeepSeek Баланс")
        .description("Баланс DeepSeek API и пересчёт в рубли по курсу Сбербанка")
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}

@main
struct DeepSeekBalanceWidgetBundle: WidgetBundle {
    var body: some Widget {
        DeepSeekBalanceWidget()
    }
}
