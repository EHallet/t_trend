import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

// Yahoo Finance Chart endpoint adapter. This is an unofficial interface; see README.md.
enum MarketServiceError: LocalizedError {
    case invalidURL
    case invalidResponse
    case noData(String)
    case provider(String)
    case cache(String)

    var errorDescription: String? {
        switch self {
        case .invalidURL:
            return "시세 요청 주소를 만들 수 없습니다."
        case .invalidResponse:
            return "시세 제공자로부터 올바른 응답을 받지 못했습니다."
        case .noData(let symbol):
            return "\(symbol) 종목의 OHLCV 데이터를 받지 못했습니다. 티커 지원 여부를 확인해 주세요."
        case .provider(let message):
            return "시세 제공자 오류: \(message)"
        case .cache(let message):
            return "로컬 시세 저장 오류: \(message)"
        }
    }
}

protocol MarketDataProvider {
    func fetch(stock: StockInfo, startDate: Date, endDate: Date) async throws -> [MarketData]
}

final class MarketService {
    private let provider: any MarketDataProvider
    private let calendar: Calendar

    init(session: URLSession = .shared) {
        self.provider = YahooFinanceChartProvider(session: session)
        var utcCalendar = Calendar(identifier: .gregorian)
        utcCalendar.timeZone = TimeZone(secondsFromGMT: 0) ?? .gmt
        self.calendar = utcCalendar
    }

    init(provider: any MarketDataProvider) {
        self.provider = provider
        var utcCalendar = Calendar(identifier: .gregorian)
        utcCalendar.timeZone = TimeZone(secondsFromGMT: 0) ?? .gmt
        self.calendar = utcCalendar
    }

    /// Loads cached data immediately when available, then attempts a network refresh.
    /// If refresh fails, the last saved dataset is returned without being deleted.
    func load(stock: StockInfo) async throws -> MarketLoadResult {
        let cached = loadCache(for: stock) ?? []
        do {
            let updated = try await refresh(stock: stock, existingRows: cached)
            return MarketLoadResult(
                rows: updated,
                usedCachedDataAfterNetworkFailure: false,
                statusMessage: nil
            )
        } catch {
            guard !cached.isEmpty else { throw error }
            return MarketLoadResult(
                rows: cached,
                usedCachedDataAfterNetworkFailure: true,
                statusMessage: "네트워크 갱신 실패 · 저장된 시세를 표시합니다."
            )
        }
    }

    /// Re-fetches the most recent 30 days and replaces that date range in the cache.
    /// If the cache is incomplete, the request backfills from the full 36-month cutoff.
    func refresh(stock: StockInfo) async throws -> [MarketData] {
        try await refresh(stock: stock, existingRows: loadCache(for: stock) ?? [])
    }

    private func refresh(stock: StockInfo, existingRows: [MarketData]) async throws -> [MarketData] {
        let now = Date()
        let cutoff = calendar.date(byAdding: .month, value: -36, to: now) ?? now.addingTimeInterval(-36 * 30 * 86_400)
        let requestStart = Self.fetchStartDate(
            existingRows: existingRows,
            now: now,
            calendar: calendar
        )
        let incoming = try await provider.fetch(stock: stock, startDate: requestStart, endDate: now)

        guard !incoming.isEmpty else {
            throw MarketServiceError.noData(stock.symbol)
        }

        // Replacing the whole fetched interval also removes stale rows for dates
        // that the provider no longer reports (for example, corrected/suspended bars).
        let retained = existingRows.filter { $0.date < requestStart && $0.date >= cutoff }
        let merged = Self.normalizedRows(retained + incoming)
        do {
            try saveCache(merged, for: stock)
        } catch {
            throw MarketServiceError.cache(error.localizedDescription)
        }
        return merged
    }

    /// Starts at the earlier of the last missing day and the recent 30-day
    /// verification window. This both backfills long outages and rechecks recent bars.
    static func fetchStartDate(
        existingRows: [MarketData],
        now: Date,
        calendar: Calendar
    ) -> Date {
        let cutoff = calendar.date(byAdding: .month, value: -36, to: now)
            ?? now.addingTimeInterval(-36 * 30 * 86_400)
        guard let first = existingRows.map(\.date).min(),
              let last = existingRows.map(\.date).max() else {
            return cutoff
        }

        // Backfill the full retention period if the cache is materially incomplete.
        let backfillThreshold = calendar.date(byAdding: .day, value: 7, to: cutoff) ?? cutoff
        if first > backfillThreshold {
            return cutoff
        }

        let recentWindowStart = calendar.date(byAdding: .day, value: -30, to: now) ?? cutoff
        let nextAfterLast = calendar.date(byAdding: .day, value: 1, to: last) ?? recentWindowStart
        return max(cutoff, min(recentWindowStart, nextAfterLast))
    }

    private func cacheURL(for stock: StockInfo) throws -> URL {
        let appSupport = try FileManager.default.url(
            for: .applicationSupportDirectory,
            in: .userDomainMask,
            appropriateFor: nil,
            create: true
        )
        let directory = appSupport.appendingPathComponent("t_trend", isDirectory: true)
        try FileManager.default.createDirectory(
            at: directory,
            withIntermediateDirectories: true
        )
        let safeSymbol = stock.symbol.replacingOccurrences(of: "/", with: "_")
        return directory.appendingPathComponent("\(safeSymbol).json")
    }

    private func loadCache(for stock: StockInfo) -> [MarketData]? {
        guard let url = try? cacheURL(for: stock),
              let data = try? Data(contentsOf: url) else {
            return nil
        }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        guard let rows = try? decoder.decode([MarketData].self, from: data) else { return nil }
        return Self.normalizedRows(rows)
    }

    private func saveCache(_ rows: [MarketData], for stock: StockInfo) throws {
        let url = try cacheURL(for: stock)
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        let data = try encoder.encode(rows)
        try data.write(to: url, options: .atomic)
    }

    /// Deduplicates by UTC calendar day. The last row for a date wins.
    static func normalizedRows(_ rows: [MarketData]) -> [MarketData] {
        var byDay: [Int: MarketData] = [:]
        for row in rows {
            let day = Int(row.date.timeIntervalSince1970 / 86_400)
            byDay[day] = row
        }
        return byDay.values.sorted { $0.date < $1.date }
    }
}

private struct YahooFinanceChartProvider: MarketDataProvider {
    private let session: URLSession
    private var calendar: Calendar {
        var value = Calendar(identifier: .gregorian)
        value.timeZone = TimeZone(secondsFromGMT: 0) ?? .gmt
        return value
    }

    init(session: URLSession) {
        self.session = session
    }

    func fetch(stock: StockInfo, startDate: Date, endDate: Date) async throws -> [MarketData] {
        guard let escapedSymbol = stock.providerSymbol.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed),
              var components = URLComponents(string: "https://query1.finance.yahoo.com/v8/finance/chart/\(escapedSymbol)") else {
            throw MarketServiceError.invalidURL
        }

        let period1 = Int(startDate.timeIntervalSince1970)
        let period2Date = calendar.date(byAdding: .day, value: 1, to: endDate) ?? endDate.addingTimeInterval(86_400)
        let period2 = Int(period2Date.timeIntervalSince1970)
        components.queryItems = [
            URLQueryItem(name: "period1", value: String(period1)),
            URLQueryItem(name: "period2", value: String(period2)),
            URLQueryItem(name: "interval", value: "1d")
        ]

        guard let url = components.url else { throw MarketServiceError.invalidURL }
        var request = URLRequest(url: url)
        request.timeoutInterval = 25
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue("Mozilla/5.0 (iPhone; CPU iPhone OS 17_0 like Mac OS X) AppleWebKit/605.1.15", forHTTPHeaderField: "User-Agent")

        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw MarketServiceError.invalidResponse
        }
        guard (200..<300).contains(http.statusCode) else {
            throw MarketServiceError.provider("HTTP \(http.statusCode)")
        }

        let payload = try JSONDecoder().decode(YahooChartResponse.self, from: data)
        if let providerError = payload.chart.error?.description {
            throw MarketServiceError.provider(providerError)
        }

        guard let result = payload.chart.result?.first,
              let timestamps = result.timestamp,
              let quote = result.indicators?.quote?.first,
              let opens = quote.open,
              let highs = quote.high,
              let lows = quote.low,
              let closes = quote.close else {
            throw MarketServiceError.noData(stock.symbol)
        }

        let volumes = quote.volume ?? []
        let rows = timestamps.indices.compactMap { index -> MarketData? in
            guard index < opens.count,
                  index < highs.count,
                  index < lows.count,
                  index < closes.count,
                  let open = opens[index],
                  let high = highs[index],
                  let low = lows[index],
                  let close = closes[index],
                  open.isFinite, high.isFinite, low.isFinite, close.isFinite,
                  open > 0, high > 0, low > 0, close > 0,
                  high >= max(open, close),
                  low <= min(open, close) else {
                return nil
            }

            return MarketData(
                date: Date(timeIntervalSince1970: TimeInterval(timestamps[index])),
                open: open,
                high: high,
                low: low,
                close: close,
                volume: index < volumes.count ? volumes[index] : nil
            )
        }

        let normalized = MarketService.normalizedRows(rows)
        guard !normalized.isEmpty else { throw MarketServiceError.noData(stock.symbol) }
        return normalized
    }
}

private struct YahooChartResponse: Decodable {
    let chart: Chart

    struct Chart: Decodable {
        let result: [Result]?
        let error: ProviderError?
    }

    struct ProviderError: Decodable {
        let description: String
    }

    struct Result: Decodable {
        let timestamp: [Int]?
        let indicators: Indicators?
    }

    struct Indicators: Decodable {
        let quote: [Quote]?
    }

    struct Quote: Decodable {
        let open: [Double?]?
        let high: [Double?]?
        let low: [Double?]?
        let close: [Double?]?
        let volume: [Double?]?
    }
}
