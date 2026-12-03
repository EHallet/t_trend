import XCTest
@testable import t_trend

final class MarketServiceTests: XCTestCase {
    func testStockCatalogContainsFiveConfiguredSymbols() {
        XCTAssertEqual(StockInfo.all.count, 5)
        XCTAssertEqual(StockInfo.all[0].symbol, "102110")
        XCTAssertEqual(StockInfo.all[0].providerSymbol, "102110.KS")
        XCTAssertEqual(StockInfo.all[3].providerSymbol, "^IXIC")
        XCTAssertEqual(StockInfo.all[4].providerSymbol, "BTC-USD")
    }

    func testFetchStartBackfillsGapsAndRechecksRecentThirtyDays() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        let now = ISO8601DateFormatter().date(from: "2026-12-03T00:00:00Z")!
        let cutoff = calendar.date(byAdding: .month, value: -36, to: now)!

        // A cache that stopped updating 60 days ago must fill the whole gap.
        let oldRows = [makeRow(
            date: calendar.date(byAdding: .day, value: -60, to: now)!,
            close: 100
        )]
        let gapStart = MarketService.fetchStartDate(
            existingRows: [makeRow(date: cutoff, close: 90)] + oldRows,
            now: now,
            calendar: calendar
        )
        let expectedGapStart = calendar.date(byAdding: .day, value: -59, to: now)!
        XCTAssertEqual(gapStart.timeIntervalSince1970, expectedGapStart.timeIntervalSince1970, accuracy: 1)

        // A current cache still re-downloads the recent 30-day verification window.
        let recentRows = [
            makeRow(date: cutoff, close: 90),
            makeRow(date: calendar.date(byAdding: .day, value: -1, to: now)!, close: 100)
        ]
        let recentStart = MarketService.fetchStartDate(
            existingRows: recentRows,
            now: now,
            calendar: calendar
        )
        let expectedRecentStart = calendar.date(byAdding: .day, value: -30, to: now)!
        XCTAssertEqual(recentStart.timeIntervalSince1970, expectedRecentStart.timeIntervalSince1970, accuracy: 1)

        // An incomplete history is rebuilt from the 36-month retention cutoff.
        let incompleteRows = [makeRow(
            date: calendar.date(byAdding: .month, value: -30, to: now)!,
            close: 100
        )]
        let backfillStart = MarketService.fetchStartDate(
            existingRows: incompleteRows,
            now: now,
            calendar: calendar
        )
        XCTAssertEqual(backfillStart.timeIntervalSince1970, cutoff.timeIntervalSince1970, accuracy: 1)
    }

    func testNormalizedRowsSortsAndDeduplicatesByDay() {
        let base = ISO8601DateFormatter().date(from: "2026-10-01T00:00:00Z")!
        let laterSameDay = base.addingTimeInterval(8 * 60 * 60)
        let nextDay = base.addingTimeInterval(86_400)

        let rows = [
            makeRow(date: nextDay, close: 102),
            makeRow(date: base, close: 100),
            makeRow(date: laterSameDay, close: 101)
        ]
        let normalized = MarketService.normalizedRows(rows)

        XCTAssertEqual(normalized.count, 2)
        XCTAssertLessThan(normalized[0].date, normalized[1].date)
        XCTAssertEqual(normalized[0].close, 101, accuracy: 0.0001)
    }

    private func makeRow(date: Date, close: Double) -> MarketData {
        MarketData(
            date: date,
            open: close - 0.5,
            high: close + 1,
            low: close - 1,
            close: close,
            volume: 1_000
        )
    }
}
