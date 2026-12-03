import Foundation

enum TradingCalendar: String, Codable {
    case businessDays
    case everyDay
}

struct StockInfo: Identifiable, Hashable {
    let symbol: String
    let name: String
    let marketType: String
    let providerSymbol: String
    let tradingCalendar: TradingCalendar

    var id: String { symbol }

    var displayTitle: String {
        "[\(marketType)] \(name) (\(symbol))"
    }

    var marketLabel: String {
        switch marketType {
        case "KR ETF": return "KOSPI ETF"
        case "US Index": return "NASDAQ"
        case "Crypto": return "CRYPTO"
        default: return marketType
        }
    }

    static let all: [StockInfo] = [
        .init(
            symbol: "102110",
            name: "TIGER 200",
            marketType: "KR ETF",
            providerSymbol: "102110.KS",
            tradingCalendar: .businessDays
        ),
        .init(
            symbol: "498400",
            name: "KODEX 200 Target Weekly Covered Call",
            marketType: "KR ETF",
            providerSymbol: "498400.KS",
            tradingCalendar: .businessDays
        ),
        .init(
            symbol: "466940",
            name: "TIGER Bank Dividend TOP10",
            marketType: "KR ETF",
            providerSymbol: "466940.KS",
            tradingCalendar: .businessDays
        ),
        .init(
            symbol: "IXIC",
            name: "NASDAQ Composite",
            marketType: "US Index",
            providerSymbol: "^IXIC",
            tradingCalendar: .businessDays
        ),
        .init(
            symbol: "BTC/USD",
            name: "Bitcoin / USD",
            marketType: "Crypto",
            providerSymbol: "BTC-USD",
            tradingCalendar: .everyDay
        )
    ]
}

struct MarketData: Codable, Identifiable, Equatable {
    let date: Date
    let open: Double
    let high: Double
    let low: Double
    let close: Double
    let volume: Double?

    var id: Date { date }
}

enum TradingSignal: String, Equatable {
    case buy
    case sell
    case none
}

struct AnalysisData: Identifiable {
    let date: Date
    let close: Double
    let macd: Double
    let macdSignal: Double
    let histogram: Double
    let slowK: Double
    let slowD: Double
    let adx: Double
    let diPlus: Double
    let diMinus: Double
    let signal: TradingSignal

    var id: Date { date }
}

struct ProphetPoint: Identifiable {
    let date: Date
    let trend: Double
    let lower: Double
    let upper: Double
    let isFuture: Bool

    var id: Date { date }
}

struct AnalysisResult {
    let indicators: [AnalysisData]
    let forecast: [ProphetPoint]
}

struct MarketLoadResult {
    let rows: [MarketData]
    let usedCachedDataAfterNetworkFailure: Bool
    let statusMessage: String?
}
