import Foundation

struct SberbankRate: Codable, Equatable {
    let currency: String
    let buy: Double
    let sell: Double
    let fetchedAt: Date
}

enum SberbankRatesService {
    static let pageURL = URL(string: "https://mainfin.ru/bank/sberbank/currency")!

    /// Fetches Sberbank CNY/USD rates from mainfin.ru (public aggregator of Sberbank rates).
    static func fetch() async throws -> [String: SberbankRate] {
        var request = URLRequest(url: pageURL)
        request.httpMethod = "GET"
        request.timeoutInterval = 15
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
        let now = Date()
        var rates: [String: SberbankRate] = [:]

        for currency in ["CNY", "USD"] {
            let key = currency.lowercased()
            guard let buy = parseRate(html: html, id: "buy_\(key)"),
                  let sell = parseRate(html: html, id: "sell_\(key)") else { continue }
            rates[currency] = SberbankRate(currency: currency, buy: buy, sell: sell, fetchedAt: now)
        }

        guard !rates.isEmpty else { throw URLError(.cannotParseResponse) }
        return rates
    }

    private static func parseRate(html: String, id: String) -> Double? {
        let pattern = "id=\"\(id)\"[^>]*?data-curse-val=\"([0-9]+(?:[.,][0-9]+)?)\""
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return nil }
        let ns = html as NSString
        guard let match = regex.firstMatch(in: html, range: NSRange(location: 0, length: ns.length)),
              match.numberOfRanges >= 2 else { return nil }
        let raw = ns.substring(with: match.range(at: 1)).replacingOccurrences(of: ",", with: ".")
        return Double(raw)
    }
}
