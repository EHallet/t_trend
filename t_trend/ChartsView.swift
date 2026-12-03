import SwiftUI
import Charts

private enum TrendChartColor {
    static let price = Color(red: 0.10, green: 0.13, blue: 0.20)
    static let prophet = Color(red: 0.15, green: 0.31, blue: 0.78)
    static let prophetBand = Color(red: 0.725, green: 0.847, blue: 0.949)
    static let macd = Color(red: 0.0, green: 0.0, blue: 0.50)
    static let signal = Color(red: 220.0 / 255.0, green: 38.0 / 255.0, blue: 38.0 / 255.0)
    static let macdUp = Color(red: 0.529, green: 0.808, blue: 0.922) // #87CEEB
    static let macdDown = Color(red: 0.957, green: 0.773, blue: 0.541) // #F4C58A
    static let stochastic = Color(red: 0.06, green: 0.24, blue: 0.63)
    static let dmiMinus = Color(red: 0.60, green: 0.16, blue: 0.20)
}

struct ChartsView: View {
    let prices: [MarketData]
    let analysis: AnalysisResult

    private var cutoff: Date {
        Calendar.current.date(byAdding: .month, value: -6, to: Date()) ?? .distantPast
    }

    private var visiblePrices: [MarketData] {
        prices.filter { $0.date >= cutoff }
    }

    private var visibleIndicators: [AnalysisData] {
        analysis.indicators.filter { $0.date >= cutoff }
    }

    private var visibleForecast: [ProphetPoint] {
        analysis.forecast.filter { $0.date >= cutoff }
    }

    var body: some View {
        GeometryReader { geometry in
            // Keep each plot at a width-derived height. Only scale the panels
            // when the available safe-area height is genuinely insufficient.
            let gap: CGFloat = 7
            let plotHeight = min(150, max(132, geometry.size.width * 0.42))
            let regularPanelHeight = plotHeight + 18
            let firstPanelHeight = plotHeight + 26
            let preferredPanels = firstPanelHeight + regularPanelHeight * 2
            let availablePanels = max(1, geometry.size.height - gap * 2)
            let fitScale = min(1, availablePanels / preferredPanels)

            VStack(spacing: gap) {
                macdPanel(height: firstPanelHeight * fitScale)
                stochasticPanel(height: regularPanelHeight * fitScale)
                dmiPanel(height: regularPanelHeight * fitScale)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        }
        .accessibilityIdentifier("chartsContainer")
    }

    private func macdPanel(height: CGFloat) -> some View {
        let priceDomain = makePriceDomain()
        let indicatorValues = visibleIndicators.flatMap { [$0.macd, $0.macdSignal] }.filter(\.isFinite)
        let rawIndicatorDomain = makeDomain(indicatorValues, fallback: -1...1)
        let indicatorDomain = addingMargin(to: rawIndicatorDomain, fraction: 0.30)
        let signalRows = visibleIndicators.filter { $0.signal != .none }

        return VStack(alignment: .leading, spacing: 1) {
            panelHeader(
                title: "가격 · Prophet형 추세 · MACD",
                legends: [
                    LegendEntry(label: "가격", color: TrendChartColor.price),
                    LegendEntry(label: "추세", color: TrendChartColor.prophet),
                    LegendEntry(label: "MACD", color: TrendChartColor.macd),
                    LegendEntry(label: "Signal", color: TrendChartColor.signal)
                ]
            )

            Chart {
                prophetBandMarks

                ForEach(visibleForecast) { point in
                    LineMark(
                        x: .value("날짜", point.date),
                        y: .value("Prophet 추세", point.trend),
                        series: .value("계열", "Prophet")
                    )
                    .foregroundStyle(TrendChartColor.prophet)
                    .lineStyle(StrokeStyle(lineWidth: 1.0))
                }

                ForEach(visiblePrices) { row in
                    PointMark(
                        x: .value("날짜", row.date),
                        y: .value("실제 가격", row.close)
                    )
                    .symbolSize(4)
                    .foregroundStyle(TrendChartColor.price)
                }

                ForEach(visibleIndicators.filter { $0.macd.isFinite && $0.macdSignal.isFinite }) { row in
                    let mappedMACD = map(row.macd, from: indicatorDomain, to: priceDomain)
                    let mappedSignal = map(row.macdSignal, from: indicatorDomain, to: priceDomain)
                    AreaMark(
                        x: .value("날짜", row.date),
                        yStart: .value("MACD 하단", min(mappedMACD, mappedSignal)),
                        yEnd: .value("MACD 상단", max(mappedMACD, mappedSignal)),
                        series: .value("MACD 구간", row.histogram >= 0 ? "상승" : "하락")
                    )
                    .foregroundStyle(row.histogram >= 0 ? TrendChartColor.macdUp : TrendChartColor.macdDown)
                    .opacity(0.55)

                    LineMark(
                        x: .value("날짜", row.date),
                        y: .value("MACD", mappedMACD),
                        series: .value("계열", "MACD")
                    )
                    .foregroundStyle(TrendChartColor.macd)
                    .lineStyle(StrokeStyle(lineWidth: 0.9))

                    LineMark(
                        x: .value("날짜", row.date),
                        y: .value("MACD Signal", mappedSignal),
                        series: .value("계열", "Signal")
                    )
                    .foregroundStyle(TrendChartColor.signal)
                    .lineStyle(StrokeStyle(lineWidth: 0.9))
                }

                // The point symbol is fully transparent and effectively size zero;
                // only the ▲/▼ annotation is visible. No dot marker is drawn.
                ForEach(signalRows) { row in
                    PointMark(
                        x: .value("신호 날짜", row.date),
                        y: .value("신호 가격", row.close)
                    )
                    .symbolSize(0.001)
                    .foregroundStyle(Color.clear)
                    .annotation(position: row.signal == .buy ? .top : .bottom, spacing: 0) {
                        Text(row.signal == .buy ? "▲" : "▼")
                            .font(.system(size: 5, weight: .black))
                            .foregroundStyle(row.signal == .buy ? Color.blue : Color(red: 220.0 / 255.0, green: 38.0 / 255.0, blue: 38.0 / 255.0))
                    }
                }
            }
            .chartYScale(domain: priceDomain)
            .chartYAxis {
                priceAxis
                rightAxis(tickCoordinates: rightAxisCoordinates(in: priceDomain), priceDomain: priceDomain, indicatorDomain: indicatorDomain, decimals: 1)
            }
            .chartXAxis(.hidden)
            .chartLegend(.hidden)
            .chartPlotStyle { plot in
                plot.padding(.horizontal, 5).padding(.vertical, 4)
            }
            .frame(height: max(48, height - 22))
        }
        .frame(height: height)
    }

    private func stochasticPanel(height: CGFloat) -> some View {
        let priceDomain = makePriceDomain()
        // Stochastic range is 0...100; add 30% of its span to both ends (-30...130).
        let indicatorDomain = addingMargin(to: 0.0...100.0, fraction: 0.30)

        return VStack(alignment: .leading, spacing: 1) {
            panelHeader(
                title: "가격 · Stochastic",
                legends: [
                    LegendEntry(label: "가격", color: TrendChartColor.price),
                    LegendEntry(label: "%K", color: TrendChartColor.stochastic),
                    LegendEntry(label: "%D", color: TrendChartColor.signal)
                ]
            )

            Chart {
                prophetBandMarks

                ForEach(visiblePrices) { row in
                    PointMark(
                        x: .value("날짜", row.date),
                        y: .value("실제 가격", row.close)
                    )
                    .symbolSize(4)
                    .foregroundStyle(TrendChartColor.price)
                }

                ForEach(visibleIndicators.filter { $0.slowK.isFinite && $0.slowD.isFinite }) { row in
                    LineMark(
                        x: .value("날짜", row.date),
                        y: .value("Slow %K", map(row.slowK, from: indicatorDomain, to: priceDomain)),
                        series: .value("계열", "%K")
                    )
                    .foregroundStyle(TrendChartColor.stochastic)
                    .lineStyle(StrokeStyle(lineWidth: 0.9))

                    LineMark(
                        x: .value("날짜", row.date),
                        y: .value("Slow %D", map(row.slowD, from: indicatorDomain, to: priceDomain)),
                        series: .value("계열", "%D")
                    )
                    .foregroundStyle(TrendChartColor.signal)
                    .lineStyle(StrokeStyle(lineWidth: 0.9))
                }

                RuleMark(y: .value("과매수 80", map(80, from: indicatorDomain, to: priceDomain)))
                    .foregroundStyle(TrendChartColor.stochastic.opacity(0.55))
                    .lineStyle(StrokeStyle(lineWidth: 0.6, dash: [3, 2]))
                RuleMark(y: .value("과매도 20", map(20, from: indicatorDomain, to: priceDomain)))
                    .foregroundStyle(TrendChartColor.signal.opacity(0.55))
                    .lineStyle(StrokeStyle(lineWidth: 0.6, dash: [3, 2]))
            }
            .chartYScale(domain: priceDomain)
            .chartYAxis {
                priceAxis
                rightAxis(tickCoordinates: rightAxisCoordinates(in: priceDomain), priceDomain: priceDomain, indicatorDomain: indicatorDomain, decimals: 0)
            }
            .chartXAxis(.hidden)
            .chartLegend(.hidden)
            .chartPlotStyle { plot in
                plot.padding(.horizontal, 5).padding(.vertical, 4)
            }
            .frame(height: max(48, height - 22))
        }
        .frame(height: height)
    }

    private func dmiPanel(height: CGFloat) -> some View {
        let priceDomain = makePriceDomain()
        let dmiValues = visibleIndicators.flatMap { [$0.diPlus, $0.diMinus] }.filter(\.isFinite)
        let maxDMI = max(50, ceil((dmiValues.max() ?? 50) / 10) * 10)
        let indicatorDomain = addingMargin(to: 0.0...maxDMI, fraction: 0.30)

        return VStack(alignment: .leading, spacing: 1) {
            panelHeader(
                title: "가격 · DMI",
                legends: [
                    LegendEntry(label: "가격", color: TrendChartColor.price),
                    LegendEntry(label: "DI+", color: TrendChartColor.stochastic),
                    LegendEntry(label: "DI-", color: TrendChartColor.dmiMinus)
                ]
            )

            Chart {
                prophetBandMarks

                ForEach(visiblePrices) { row in
                    PointMark(
                        x: .value("날짜", row.date),
                        y: .value("실제 가격", row.close)
                    )
                    .symbolSize(4)
                    .foregroundStyle(TrendChartColor.price)
                }

                ForEach(visibleIndicators.filter { $0.diPlus.isFinite && $0.diMinus.isFinite }) { row in
                    LineMark(
                        x: .value("날짜", row.date),
                        y: .value("DI+", map(row.diPlus, from: indicatorDomain, to: priceDomain)),
                        series: .value("계열", "DI+")
                    )
                    .foregroundStyle(TrendChartColor.stochastic)
                    .lineStyle(StrokeStyle(lineWidth: 0.9))

                    LineMark(
                        x: .value("날짜", row.date),
                        y: .value("DI-", map(row.diMinus, from: indicatorDomain, to: priceDomain)),
                        series: .value("계열", "DI-")
                    )
                    .foregroundStyle(TrendChartColor.dmiMinus)
                    .lineStyle(StrokeStyle(lineWidth: 0.9))
                }
            }
            .chartYScale(domain: priceDomain)
            .chartYAxis {
                priceAxis
                rightAxis(tickCoordinates: rightAxisCoordinates(in: priceDomain), priceDomain: priceDomain, indicatorDomain: indicatorDomain, decimals: 0)
            }
            .chartXAxis {
                AxisMarks(values: .automatic(desiredCount: 4)) { value in
                    AxisGridLine().foregroundStyle(.gray.opacity(0.22))
                    AxisValueLabel {
                        if let date = value.as(Date.self) {
                            Text(date, format: .dateTime.month(.twoDigits).day(.twoDigits))
                                .font(.system(size: 8))
                        }
                    }
                }
            }
            .chartLegend(.hidden)
            .chartPlotStyle { plot in
                plot.padding(.horizontal, 5).padding(.vertical, 4)
            }
            .frame(height: max(48, height - 22))
        }
        .frame(height: height)
    }

    @ChartContentBuilder
    private var prophetBandMarks: some ChartContent {
        ForEach(visibleForecast) { point in
            AreaMark(
                x: .value("날짜", point.date),
                yStart: .value("예측 하한", point.lower),
                yEnd: .value("예측 상한", point.upper),
                series: .value("계열", "Prophet 예측 범위")
            )
            .foregroundStyle(TrendChartColor.prophetBand)
            .opacity(0.32)
        }
    }

    private var priceAxis: some AxisContent {
        AxisMarks(position: .leading, values: .automatic(desiredCount: 3)) { value in
            AxisGridLine().foregroundStyle(.gray.opacity(0.22))
            AxisValueLabel {
                if let price = value.as(Double.self) {
                    Text(price.formatted(.number.precision(.fractionLength(0))))
                        .font(.system(size: 8))
                }
            }
        }
    }

    private func rightAxis(
        tickCoordinates: [Double],
        priceDomain: ClosedRange<Double>,
        indicatorDomain: ClosedRange<Double>,
        decimals: Int
    ) -> some AxisContent {
        AxisMarks(position: .trailing, values: tickCoordinates) { value in
            AxisValueLabel {
                if let coordinate = value.as(Double.self) {
                    let indicatorValue = map(coordinate, from: priceDomain, to: indicatorDomain)
                    Text(indicatorValue.formatted(.number.precision(.fractionLength(decimals))))
                        .font(.system(size: 8))
                }
            }
        }
    }

    private func panelHeader(title: String, legends: [LegendEntry]) -> some View {
        HStack(spacing: 5) {
            Text(title)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(.primary)
                .lineLimit(1)
            Spacer(minLength: 2)
            ForEach(legends) { legend in
                HStack(spacing: 2) {
                    Rectangle()
                        .fill(legend.color)
                        .frame(width: 6, height: 2)
                    Text(legend.label)
                        .font(.system(size: 9))
                        .foregroundStyle(.secondary)
                }
                .fixedSize()
            }
        }
        .frame(height: 20)
    }

    private func makePriceDomain() -> ClosedRange<Double> {
        let values = visiblePrices.map(\.close) + visibleForecast.flatMap { [$0.lower, $0.upper] }
        return makeDomain(values, fallback: 0...1)
    }

    private func makeDomain(_ values: [Double], fallback: ClosedRange<Double>) -> ClosedRange<Double> {
        let valid = values.filter(\.isFinite)
        guard let minimum = valid.min(), let maximum = valid.max() else { return fallback }
        let rawPadding = (maximum - minimum) * 0.06
        let padding = max(rawPadding, max(abs(maximum) * 0.0005, 0.01))
        return (minimum - padding)...(maximum + padding)
    }

    // Expand only the indicator scale. The shared stock-price scale remains unchanged.
    // The requested margin is added above and below the raw indicator range.
    private func addingMargin(
        to domain: ClosedRange<Double>,
        fraction: Double
    ) -> ClosedRange<Double> {
        let span = domain.upperBound - domain.lowerBound
        guard span.isFinite, span > 0 else { return domain }
        let margin = span * fraction
        return (domain.lowerBound - margin)...(domain.upperBound + margin)
    }

    private func map(
        _ value: Double,
        from source: ClosedRange<Double>,
        to target: ClosedRange<Double>
    ) -> Double {
        let sourceWidth = source.upperBound - source.lowerBound
        guard sourceWidth.isFinite, sourceWidth != 0 else {
            return (target.lowerBound + target.upperBound) / 2
        }
        let ratio = (value - source.lowerBound) / sourceWidth
        return target.lowerBound + ratio * (target.upperBound - target.lowerBound)
    }

    private func rightAxisCoordinates(in priceDomain: ClosedRange<Double>) -> [Double] {
        (0...4).map { index in
            priceDomain.lowerBound + (priceDomain.upperBound - priceDomain.lowerBound) * Double(index) / 4
        }
    }
}

private struct LegendEntry: Identifiable {
    let label: String
    let color: Color
    var id: String { label }
}
