import Foundation
import Security
import Combine
import WidgetKit

// MARK: - API Models

struct BalanceInfo: Codable, Identifiable, Hashable {
    let currency: String
    let total_balance: String
    let granted_balance: String
    let topped_up_balance: String

    var id: String { currency }
    var total: Double { Double(total_balance) ?? 0 }
    var granted: Double { Double(granted_balance) ?? 0 }
    var toppedUp: Double { Double(topped_up_balance) ?? 0 }
}

struct BalanceResponse: Codable, Equatable {
    let is_available: Bool
    let balance_infos: [BalanceInfo]
}

struct CachedSnapshot: Codable {
    let response: BalanceResponse
    let date: Date
}

// MARK: - Currency formatting

enum CurrencyFormatter {
    static func symbol(for currency: String) -> String {
        switch currency.uppercased() {
        case "CNY": return "¥"
        case "USD": return "$"
        case "RUB": return "₽"
        default: return currency.uppercased() + " "
        }
    }

    private static let formatter: NumberFormatter = {
        let f = NumberFormatter()
        f.numberStyle = .decimal
        f.minimumFractionDigits = 2
        f.maximumFractionDigits = 2
        return f
    }()

    /// Compact format for the menu bar: ¥12.34
    static func compact(_ value: Double, currency: String) -> String {
        let f = NumberFormatter()
        f.numberStyle = .decimal
        f.minimumFractionDigits = 2
        f.maximumFractionDigits = 2
        f.groupingSeparator = ""
        f.usesGroupingSeparator = false
        f.locale = Locale(identifier: "en_US_POSIX")
        let number = f.string(from: NSNumber(value: value)) ?? String(format: "%.2f", value)
        return symbol(for: currency) + number
    }

    /// Display format for cards: ¥ 12,34
    static func display(_ value: Double, currency: String) -> String {
        let number = formatter.string(from: NSNumber(value: value)) ?? String(format: "%.2f", value)
        let sym = symbol(for: currency)
        return (sym.hasSuffix(" ") || sym.count == 1) ? "\(sym) \(number)" : "\(sym)\(number)"
    }

    /// Rubles: 1 234,56 ₽
    static func rub(_ value: Double) -> String {
        let number = formatter.string(from: NSNumber(value: value)) ?? String(format: "%.2f", value)
        return "\(number) ₽"
    }

    /// Exchange rate: 12,68
    static func rate(_ value: Double) -> String {
        let f = NumberFormatter()
        f.numberStyle = .decimal
        f.minimumFractionDigits = 2
        f.maximumFractionDigits = 4
        return f.string(from: NSNumber(value: value)) ?? String(format: "%.2f", value)
    }
}

// MARK: - Keychain

enum KeychainStore {
    static let service = "app.vibe.DeepSeekBalance"
    static let account = "deepseek-api-key"

    /// Priority: Keychain (entered in UI) → DEEPSEEK_API_KEY env → ~/.config/deepseek/api_key
    static func loadKey() -> String? {
        if let key = readKeychain(), !key.isEmpty { return key }

        if let env = ProcessInfo.processInfo.environment["DEEPSEEK_API_KEY"] {
            let trimmed = env.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty { return trimmed }
        }

        let filePath = NSString(string: "~/.config/deepseek/api_key").expandingTildeInPath
        if let contents = try? String(contentsOfFile: filePath, encoding: .utf8) {
            let trimmed = contents.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty { return trimmed }
        }
        return nil
    }

    static func readKeychain() -> String? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        var item: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &item)
        guard status == errSecSuccess,
              let data = item as? Data,
              let string = String(data: data, encoding: .utf8) else { return nil }
        return string
    }

    @discardableResult
    static func saveKey(_ key: String) -> Bool {
        let data = Data(key.utf8)
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account
        ]
        let attributes: [String: Any] = [
            kSecValueData as String: data,
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlock
        ]

        let status = SecItemUpdate(query as CFDictionary, attributes as CFDictionary)
        if status == errSecItemNotFound {
            var addQuery = query
            addQuery[kSecValueData as String] = data
            addQuery[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
            return SecItemAdd(addQuery as CFDictionary, nil) == errSecSuccess
        }
        return status == errSecSuccess
    }

    static func deleteKey() {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account
        ]
        SecItemDelete(query as CFDictionary)
    }
}

// MARK: - Launch at login (LaunchAgent)

enum LoginItem {
    static let label = "app.vibe.DeepSeekBalance"

    static var plistURL: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/LaunchAgents/\(label).plist")
    }

    static var isEnabled: Bool {
        FileManager.default.fileExists(atPath: plistURL.path)
    }

    static func setEnabled(_ enabled: Bool) throws {
        if enabled {
            let executable = Bundle.main.executablePath
                ?? "/Applications/DeepSeekBalance.app/Contents/MacOS/DeepSeekBalance"
            let plist: [String: Any] = [
                "Label": label,
                "ProgramArguments": [executable],
                "RunAtLoad": true,
                "ProcessType": "Interactive",
                "LimitLoadToSessionType": "Aqua"
            ]
            let data = try PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0)
            let dir = plistURL.deletingLastPathComponent()
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            try data.write(to: plistURL, options: .atomic)
        } else {
            if FileManager.default.fileExists(atPath: plistURL.path) {
                try FileManager.default.removeItem(at: plistURL)
            }
        }
    }
}

// MARK: - Store

@MainActor
final class BalanceStore: ObservableObject {
    private let endpoint = URL(string: "https://api.deepseek.com/user/balance")!
    private let defaults = UserDefaults.standard
    private let cacheKey = "cachedSnapshot"
    private let intervalKey = "refreshIntervalSeconds"
    private let autoStartKey = "autoStartInitialized"
    private let ratesCacheKey = "sberbankRatesCache_v1"
    private let ratesRefreshInterval: TimeInterval = 15 * 60

    @Published var apiKey: String = ""
    @Published var balance: BalanceResponse?
    @Published var lastUpdated: Date?
    @Published var isLoading = false
    @Published var errorMessage: String?
    @Published var isSettingsOpen = false
    @Published var settingsError: String?
    @Published var sberbankRates: [String: SberbankRate] = [:]
    @Published var ratesUpdatedAt: Date?
    @Published var ratesError: String?
    private var isLoadingRates = false

    @Published var refreshInterval: Double {
        didSet {
            guard refreshInterval != oldValue else { return }
            defaults.set(refreshInterval, forKey: intervalKey)
            scheduleTimer()
        }
    }

    @Published var launchAtLogin: Bool {
        didSet {
            guard launchAtLogin != oldValue else { return }
            do {
                try LoginItem.setEnabled(launchAtLogin)
                settingsError = nil
            } catch {
                settingsError = "Не удалось изменить автозапуск: \(error.localizedDescription)"
                launchAtLogin = LoginItem.isEnabled
            }
        }
    }

    private var timer: Timer?

    init() {
        let storedInterval = defaults.double(forKey: intervalKey)
        self.refreshInterval = storedInterval > 0 ? storedInterval : 300
        self.launchAtLogin = LoginItem.isEnabled
        self.apiKey = SharedStateStore.read()?.apiKey ?? KeychainStore.loadKey() ?? ""

        if let data = defaults.data(forKey: cacheKey),
           let cached = try? JSONDecoder().decode(CachedSnapshot.self, from: data) {
            self.balance = cached.response
            self.lastUpdated = cached.date
        }

        if let data = defaults.data(forKey: ratesCacheKey),
           let cachedRates = try? JSONDecoder().decode([String: SberbankRate].self, from: data) {
            self.sberbankRates = cachedRates
            self.ratesUpdatedAt = cachedRates.values.map(\.fetchedAt).max()
        }

        configureAutoStartIfNeeded()
        scheduleTimer()

        persistSharedState()

        if !apiKey.isEmpty {
            Task { await refresh() }
        }
        Task { await refreshSberbankRatesIfNeeded() }
    }

    private func persistSharedState() {
        let infos = (balance?.balance_infos ?? []).map {
            SharedBalanceInfo(
                currency: $0.currency,
                total_balance: $0.total_balance,
                granted_balance: $0.granted_balance,
                topped_up_balance: $0.topped_up_balance
            )
        }
        let sharedBalance = balance.map {
            SharedBalanceResponse(is_available: $0.is_available, balance_infos: infos)
        }
        let state = WidgetSharedState(
            apiKey: hasKey ? apiKey : nil,
            balance: sharedBalance,
            updatedAt: lastUpdated,
            cnyRubBuy: sberbankRates["CNY"]?.buy,
            usdRubBuy: sberbankRates["USD"]?.buy,
            ratesUpdatedAt: ratesUpdatedAt,
            ratesError: ratesError
        )
        SharedStateStore.write(state)
    }

    private func configureAutoStartIfNeeded() {
        guard !defaults.bool(forKey: autoStartKey) else { return }
        defaults.set(true, forKey: autoStartKey)
        if !LoginItem.isEnabled {
            try? LoginItem.setEnabled(true)
            launchAtLogin = LoginItem.isEnabled
        }
    }

    // MARK: Computed UI state

    var hasKey: Bool {
        !apiKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var maskedKey: String {
        let key = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard key.count > 4 else { return String(repeating: "•", count: max(key.count, 4)) }
        return String(repeating: "•", count: 8) + key.suffix(4)
    }

    var primaryInfo: BalanceInfo? {
        balance?.balance_infos.first(where: { $0.currency.uppercased() == "CNY" })
            ?? balance?.balance_infos.first
    }

    func rate(for currency: String) -> SberbankRate? {
        sberbankRates[currency.uppercased()]
    }

    var menuBarText: String {
        if let info = primaryInfo {
            return CurrencyFormatter.compact(info.total, currency: info.currency)
        }
        if !hasKey { return "DeepSeek" }
        if isLoading { return "…" }
        return "—"
    }

    var menuBarSymbol: String {
        if let balance, !balance.is_available { return "exclamationmark.triangle.fill" }
        if errorMessage != nil && balance == nil { return "exclamationmark.triangle" }
        return "sparkles"
    }

    var statusText: String {
        if !hasKey { return "API-ключ не задан" }
        if isLoading && balance == nil { return "Загрузка…" }
        if let errorMessage, balance == nil { return errorMessage }
        if let balance {
            return balance.is_available ? "API доступен" : "Недостаточно средств"
        }
        return "Ожидание данных"
    }

    var statusColor: StatusColor {
        if !hasKey { return .orange }
        if isLoading && balance == nil { return .blue }
        if errorMessage != nil && balance == nil { return .red }
        if let balance { return balance.is_available ? .green : .red }
        return .gray
    }

    enum StatusColor {
        case green, orange, red, blue, gray
    }

    // MARK: Actions

    func saveKey(_ raw: String) {
        let key = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty else { return }
        guard KeychainStore.saveKey(key) else {
            errorMessage = "Не удалось сохранить ключ в связке ключей"
            return
        }
        apiKey = key
        errorMessage = nil
        persistSharedState()
        Task { await refresh() }
    }

    func deleteKey() {
        KeychainStore.deleteKey()
        apiKey = ""
        balance = nil
        lastUpdated = nil
        errorMessage = nil
        defaults.removeObject(forKey: cacheKey)
        persistSharedState()
    }

    func refreshIfNeeded() {
        guard hasKey else { return }
        if let lastUpdated, Date().timeIntervalSince(lastUpdated) < 60, errorMessage == nil {
            Task { await refreshSberbankRatesIfNeeded() }
            return
        }
        Task { await refresh() }
    }

    func refreshSberbankRatesIfNeeded() async {
        if let ratesUpdatedAt, Date().timeIntervalSince(ratesUpdatedAt) < ratesRefreshInterval {
            return
        }
        guard !isLoadingRates else { return }
        isLoadingRates = true
        defer { isLoadingRates = false }
        do {
            let rates = try await SberbankRatesService.fetch()
            sberbankRates = rates
            ratesUpdatedAt = Date()
            ratesError = nil
            if let data = try? JSONEncoder().encode(rates) {
                defaults.set(data, forKey: ratesCacheKey)
            }
            persistSharedState()
        } catch {
            ratesError = "Курс Сбербанка недоступен"
            persistSharedState()
        }
    }

    func refresh() async {
        guard hasKey else {
            errorMessage = nil
            return
        }
        guard !isLoading else { return }
        isLoading = true
        Task { await refreshSberbankRatesIfNeeded() }

        defer { isLoading = false }

        var request = URLRequest(url: endpoint)
        request.httpMethod = "GET"
        request.timeoutInterval = 15
        request.cachePolicy = .reloadIgnoringLocalAndRemoteCacheData
        request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Accept")

        do {
            let (data, response) = try await URLSession.shared.data(for: request)
            guard let http = response as? HTTPURLResponse else {
                errorMessage = "Некорректный ответ сервера"
                return
            }

            switch http.statusCode {
            case 200:
                do {
                    let decoded = try JSONDecoder().decode(BalanceResponse.self, from: data)
                    balance = decoded
                    lastUpdated = Date()
                    errorMessage = nil
                    cache(decoded)
                    persistSharedState()
                } catch {
                    errorMessage = "Не удалось разобрать ответ API"
                }
            case 401:
                errorMessage = "Неверный API-ключ"
            case 402:
                errorMessage = "Недостаточно средств на балансе"
            case 429:
                errorMessage = "Слишком много запросов, попробуйте позже"
            case 500...599:
                errorMessage = "Сервер DeepSeek временно недоступен (\(http.statusCode))"
            default:
                errorMessage = "Ошибка API (код \(http.statusCode))"
            }
        } catch let error as URLError {
            switch error.code {
            case .notConnectedToInternet, .networkConnectionLost:
                errorMessage = "Нет подключения к интернету"
            case .timedOut:
                errorMessage = "Превышено время ожидания"
            default:
                errorMessage = "Ошибка сети: \(error.localizedDescription)"
            }
        } catch {
            errorMessage = "Ошибка: \(error.localizedDescription)"
        }
        persistSharedState()
    }

    private func cache(_ response: BalanceResponse) {
        let snapshot = CachedSnapshot(response: response, date: Date())
        if let data = try? JSONEncoder().encode(snapshot) {
            defaults.set(data, forKey: cacheKey)
        }
    }

    private func scheduleTimer() {
        timer?.invalidate()
        let interval = max(refreshInterval, 30)
        let t = Timer(timeInterval: interval, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self, self.hasKey else { return }
                await self.refresh()
            }
        }
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }
}
