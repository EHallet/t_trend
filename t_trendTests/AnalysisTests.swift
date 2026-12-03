import XCTest
@testable import t_trend

final class AnalysisTests: XCTestCase {
    func testAnalysisCreatesIndicatorRowsAndForecast() {
        let rows = makeMarketRows(count: 180)
        let result = AnalysisService().analyze(prices: rows, stock: StockInfo.all[0])

        XCTAssertEqual(result.indicators.count, rows.count)
        XCTAssertEqual(result.forecast.count, rows.count + 10)
        XCTAssertTrue(result.indicators.allSatisfy { $0.close > 0 })
        XCTAssertTrue(result.forecast.contains(where: \.isFuture))
    }

    func testStochasticUsesFullFourteenDayWindowAndThreeDaySmoothing() {
        let rows = makeMarketRows(count: 40)
        let result = AnalysisService().analyze(prices: rows, stock: StockInfo.all[0])

        XCTAssertFalse(result.indicators[14].slowK.isFinite)
        XCTAssertTrue(result.indicators[15].slowK.isFinite)
        XCTAssertFalse(result.indicators[16].slowD.isFinite)
        XCTAssertTrue(result.indicators[17].slowD.isFinite)
    }

    func testDMIWarmupIsNotPresentedAsZero() {
        let rows = makeMarketRows(count: 60)
        let result = AnalysisService().analyze(prices: rows, stock: StockInfo.all[0])

        XCTAssertFalse(result.indicators[13].diPlus.isFinite)
        XCTAssertTrue(result.indicators[14].diPlus.isFinite)
        XCTAssertFalse(result.indicators[26].adx.isFinite)
        XCTAssertTrue(result.indicators[27].adx.isFinite)
    }


    func testMACDUsesEMA12MinusEMA26() {
        let start = Date(timeIntervalSince1970: 1_700_000_000)
        let closes = [100.0, 101.0]
        let rows = closes.enumerated().map { index, close in
            MarketData(
                date: start.addingTimeInterval(Double(index) * 86_400),
                open: close,
                high: close + 1,
                low: close - 1,
                close: close,
                volume: 1_000
            )
        }
        let result = AnalysisService().analyze(prices: rows, stock: StockInfo.all[0])
        let ema12 = 100 + (2.0 / 13.0)
        let ema26 = 100 + (2.0 / 27.0)
        XCTAssertEqual(result.indicators[0].macd, 0, accuracy: 0.000001)
        XCTAssertEqual(result.indicators[1].macd, ema12 - ema26, accuracy: 0.000001)
    }

    func testInsufficientRowsDoNotInventForecast() {
        let rows = makeMarketRows(count: 25)
        let result = AnalysisService().analyze(prices: rows, stock: StockInfo.all[0])

        XCTAssertEqual(result.indicators.count, 25)
        XCTAssertTrue(result.forecast.isEmpty)
    }

    private func makeMarketRows(count: Int) -> [MarketData] {
        let calendar = Calendar(identifier: .gregorian)
        let start = Date(timeIntervalSince1970: 1_700_000_000)
        return (0..<count).map { index in
            let close = 100 + Double(index) * 0.22 + sin(Double(index) / 6) * 2
            let date = calendar.date(byAdding: .day, value: index, to: start)!
            return MarketData(
                date: date,
                open: close - 0.4,
                high: close + 1.1,
                low: close - 1.0,
                close: close,
                volume: 100_000
            )
        }
    }
}
