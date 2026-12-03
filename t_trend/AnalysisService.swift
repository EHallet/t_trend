import Foundation

final class AnalysisService {
    func analyze(prices: [MarketData], stock: StockInfo) -> AnalysisResult {
        let rows = prices.sorted { $0.date < $1.date }
        guard !rows.isEmpty else {
            return AnalysisResult(indicators: [], forecast: [])
        }

        let closes = rows.map(\.close)
        let ema12 = exponentialMovingAverage(closes, period: 12)
        let ema26 = exponentialMovingAverage(closes, period: 26)
        let macd = zip(ema12, ema26).map { pair in pair.0 - pair.1 }
        let signal = exponentialMovingAverage(macd, period: 9)
        let stochastic = calculateStochastic(rows)
        let dmi = calculateDMI(rows, period: 14)

        let indicators = rows.indices.map { index -> AnalysisData in
            let histogram = macd[index] - signal[index]
            let slowK = stochastic.slowK[index]
            let slowD = stochastic.slowD[index]
            let diPlus = dmi.diPlus[index]
            let diMinus = dmi.diMinus[index]

            let buy = macd[index].isFinite && signal[index].isFinite &&
                slowK.isFinite && slowD.isFinite && diPlus.isFinite && diMinus.isFinite &&
                macd[index] > signal[index] && slowK > slowD && diPlus > diMinus

            let sell = macd[index].isFinite && signal[index].isFinite &&
                slowK.isFinite && slowD.isFinite && diPlus.isFinite && diMinus.isFinite &&
                macd[index] < signal[index] && slowK < slowD && diPlus < diMinus

            return AnalysisData(
                date: rows[index].date,
                close: rows[index].close,
                macd: macd[index],
                macdSignal: signal[index],
                histogram: histogram,
                slowK: slowK,
                slowD: slowD,
                adx: dmi.adx[index],
                diPlus: diPlus,
                diMinus: diMinus,
                signal: buy ? .buy : (sell ? .sell : .none)
            )
        }

        let forecast = OnDeviceProphetStyleForecaster().forecast(prices: rows, stock: stock)
        return AnalysisResult(indicators: indicators, forecast: forecast)
    }

    /// Matches pandas ewm(span:period, adjust:false) initialization and recurrence.
    private func exponentialMovingAverage(_ values: [Double], period: Int) -> [Double] {
        guard let first = values.first else { return [] }
        let alpha = 2.0 / (Double(period) + 1.0)
        var result = [Double](repeating: first, count: values.count)
        guard values.count > 1 else { return result }

        for index in 1..<values.count {
            result[index] = alpha * values[index] + (1 - alpha) * result[index - 1]
        }
        return result
    }

    /// Python reference: 14-period fast %K, 3-period fast %D (= slow %K),
    /// and 3-period slow %D. The first 13 rows remain unavailable (NaN).
    private func calculateStochastic(_ rows: [MarketData]) -> (slowK: [Double], slowD: [Double]) {
        var fastK = [Double](repeating: .nan, count: rows.count)
        if rows.count >= 14 {
            for index in 13..<rows.count {
                let window = rows[(index - 13)...index]
                guard let lowest = window.map(\.low).min(),
                      let highest = window.map(\.high).max() else { continue }
                let denominator = highest - lowest
                guard denominator.isFinite, denominator != 0 else { continue }
                fastK[index] = 100 * (rows[index].close - lowest) / denominator
            }
        }

        let slowK = rollingMean(fastK, period: 3)
        let slowD = rollingMean(slowK, period: 3)
        return (slowK, slowD)
    }

    private func rollingMean(_ values: [Double], period: Int) -> [Double] {
        values.indices.map { index in
            guard index + 1 >= period else { return .nan }
            let window = values[(index - period + 1)...index]
            guard window.allSatisfy(\.isFinite) else { return .nan }
            return window.reduce(0, +) / Double(period)
        }
    }

    /// Wilder DMI/ADX implementation using 14-period smoothed true range and DM.
    private func calculateDMI(_ rows: [MarketData], period: Int)
        -> (adx: [Double], diPlus: [Double], diMinus: [Double]) {
        let count = rows.count
        var trueRange = [Double](repeating: 0, count: count)
        var positiveDM = [Double](repeating: 0, count: count)
        var negativeDM = [Double](repeating: 0, count: count)

        if count > 1 {
            for index in 1..<count {
                let upMove = rows[index].high - rows[index - 1].high
                let downMove = rows[index - 1].low - rows[index].low
                positiveDM[index] = upMove > downMove && upMove > 0 ? upMove : 0
                negativeDM[index] = downMove > upMove && downMove > 0 ? downMove : 0
                trueRange[index] = max(
                    rows[index].high - rows[index].low,
                    max(
                        abs(rows[index].high - rows[index - 1].close),
                        abs(rows[index].low - rows[index - 1].close)
                    )
                )
            }
        }

        func wilderSums(_ values: [Double]) -> [Double] {
            var output = [Double](repeating: .nan, count: count)
            guard count > period else { return output }
            output[period] = values[1...period].reduce(0, +)
            if count > period + 1 {
                for index in (period + 1)..<count {
                    output[index] = output[index - 1] - output[index - 1] / Double(period) + values[index]
                }
            }
            return output
        }

        let smoothedTR = wilderSums(trueRange)
        let smoothedPositive = wilderSums(positiveDM)
        let smoothedNegative = wilderSums(negativeDM)
        var diPlus = [Double](repeating: .nan, count: count)
        var diMinus = [Double](repeating: .nan, count: count)
        var dx = [Double](repeating: .nan, count: count)

        if count > period {
            for index in period..<count {
                guard smoothedTR[index].isFinite, smoothedTR[index] > 0 else { continue }
                diPlus[index] = 100 * smoothedPositive[index] / smoothedTR[index]
                diMinus[index] = 100 * smoothedNegative[index] / smoothedTR[index]
                let denominator = diPlus[index] + diMinus[index]
                guard denominator.isFinite, denominator > 0 else { continue }
                dx[index] = 100 * abs(diPlus[index] - diMinus[index]) / denominator
            }
        }

        var adx = [Double](repeating: .nan, count: count)
        let firstADXIndex = period * 2 - 1
        if count > firstADXIndex {
            let initialDX = dx[period...firstADXIndex]
            if initialDX.allSatisfy(\.isFinite) {
                adx[firstADXIndex] = initialDX.reduce(0, +) / Double(period)
                if firstADXIndex + 1 < count {
                    for index in (firstADXIndex + 1)..<count {
                        guard dx[index].isFinite else { continue }
                        adx[index] = (adx[index - 1] * Double(period - 1) + dx[index]) / Double(period)
                    }
                }
            }
        }

        return (adx, diPlus, diMinus)
    }
}

/// An on-device additive forecaster inspired by Prophet's model structure.
/// It includes piecewise-linear trend changepoints and optional yearly Fourier terms.
/// It is not the official Python Prophet/Stan implementation and is not numerically identical.
private struct OnDeviceProphetStyleForecaster {
    private let futurePeriods = 10
    private let yearlyFourierOrder = 10

    func forecast(prices: [MarketData], stock: StockInfo) -> [ProphetPoint] {
        guard prices.count >= 60,
              let firstDate = prices.first?.date,
              let lastDate = prices.last?.date else {
            return []
        }

        let basePrice = prices[0].close
        let closes = prices.map(\.close)
        let mean = closes.reduce(0, +) / Double(closes.count)
        let variance = closes.reduce(0) { $0 + pow($1 - mean, 2) } / Double(max(1, closes.count - 1))
        let scale = max(sqrt(variance), max(abs(basePrice) * 0.001, 1.0))
        let normalizedY = closes.map { ($0 - basePrice) / scale }
        let elapsedDays = prices.map { $0.date.timeIntervalSince(firstDate) / 86_400 }
        let elapsedYears = elapsedDays.map { $0 / 365.25 }

        let maxChangepointTime = (elapsedYears.last ?? 0) * 0.8
        let changepointCount = min(20, max(0, prices.count / 40))
        let changepoints: [Double] = (1...max(1, changepointCount)).compactMap { index in
            guard changepointCount > 0 else { return nil }
            return maxChangepointTime * Double(index) / Double(changepointCount + 1)
        }

        let useYearlySeasonality = lastDate.timeIntervalSince(firstDate) >= 730 * 86_400
        let fourierOrder = useYearlySeasonality ? yearlyFourierOrder : 0
        let design = elapsedYears.map { featureVector(timeInYears: $0, changepoints: changepoints, fourierOrder: fourierOrder) }
        guard let coefficients = ridgeLeastSquares(design: design, observations: normalizedY, changepointCount: changepoints.count) else { return [] }

        func components(timeInYears: Double) -> (trend: Double, seasonal: Double) {
            let baseFeature = [1.0, timeInYears]
            var trendValue = dot(Array(coefficients.prefix(2)), baseFeature)
            var featureIndex = 2
            for changepoint in changepoints {
                trendValue += coefficients[featureIndex] * max(0, timeInYears - changepoint)
                featureIndex += 1
            }

            var seasonalValue = 0.0
            if fourierOrder > 0 {
                for order in 1...fourierOrder {
                    let angle = 2 * Double.pi * Double(order) * timeInYears
                    seasonalValue += coefficients[featureIndex] * sin(angle)
                    seasonalValue += coefficients[featureIndex + 1] * cos(angle)
                    featureIndex += 2
                }
            }
            return (basePrice + scale * trendValue, scale * seasonalValue)
        }

        let fittedResiduals = zip(elapsedYears, normalizedY).map { pair -> Double in
            let prediction = components(timeInYears: pair.0)
            let normalizedPrediction = (prediction.trend + prediction.seasonal - basePrice) / scale
            return pair.1 - normalizedPrediction
        }
        let residualVariance = fittedResiduals.reduce(0) { $0 + $1 * $1 } / Double(max(1, fittedResiduals.count - coefficients.count))
        let residualSigma = sqrt(max(0, residualVariance)) * scale

        var output: [ProphetPoint] = []
        output.reserveCapacity(prices.count + futurePeriods)

        for index in prices.indices {
            let time = elapsedYears[index]
            let parts = components(timeInYears: time)
            let prediction = parts.trend + parts.seasonal
            let margin = 1.2816 * residualSigma
            output.append(ProphetPoint(
                date: prices[index].date,
                trend: parts.trend,
                lower: prediction - margin,
                upper: prediction + margin,
                isFuture: false
            ))
        }

        var futureDate = lastDate
        var addedPeriods = 0
        var attempts = 0
        while addedPeriods < futurePeriods && attempts < futurePeriods * 4 {
            attempts += 1
            futureDate = Calendar.current.date(byAdding: .day, value: 1, to: futureDate) ?? futureDate
            if stock.tradingCalendar == .businessDays {
                let weekday = Calendar.current.component(.weekday, from: futureDate)
                if weekday == 1 || weekday == 7 { continue }
            }
            addedPeriods += 1
            let day = futureDate.timeIntervalSince(firstDate) / 86_400
            let time = day / 365.25
            let parts = components(timeInYears: time)
            let prediction = parts.trend + parts.seasonal
            let horizonScale = sqrt(1 + Double(addedPeriods) / Double(max(1, prices.count)))
            let margin = 1.2816 * residualSigma * horizonScale
            output.append(ProphetPoint(
                date: futureDate,
                trend: parts.trend,
                lower: prediction - margin,
                upper: prediction + margin,
                isFuture: true
            ))
        }

        return output
    }

    private func featureVector(timeInYears: Double, changepoints: [Double], fourierOrder: Int) -> [Double] {
        var features: [Double] = [1.0, timeInYears]
        features.append(contentsOf: changepoints.map { max(0, timeInYears - $0) })
        if fourierOrder > 0 {
            for order in 1...fourierOrder {
                let angle = 2 * Double.pi * Double(order) * timeInYears
                features.append(sin(angle))
                features.append(cos(angle))
            }
        }
        return features
    }

    private func ridgeLeastSquares(design: [[Double]], observations: [Double], changepointCount: Int) -> [Double]? {
        guard let first = design.first, !design.isEmpty, design.count == observations.count else { return nil }
        let featureCount = first.count
        guard design.allSatisfy({ $0.count == featureCount }) else { return nil }

        var matrix = Array(repeating: Array(repeating: 0.0, count: featureCount), count: featureCount)
        var vector = Array(repeating: 0.0, count: featureCount)

        for rowIndex in design.indices {
            let row = design[rowIndex]
            let y = observations[rowIndex]
            for left in 0..<featureCount {
                vector[left] += row[left] * y
                for right in 0..<featureCount {
                    matrix[left][right] += row[left] * row[right]
                }
            }
        }

        // Regularize trend changepoints and Fourier coefficients to limit overfit.
        for index in 0..<featureCount {
            let penalty: Double
            if index < 2 {
                penalty = 0.000_001
            } else if index < 2 + changepointCount {
                penalty = 0.25
            } else {
                penalty = 0.05
            }
            matrix[index][index] += penalty
        }

        return solveLinearSystem(matrix: matrix, vector: vector)
    }

    private func solveLinearSystem(matrix: [[Double]], vector: [Double]) -> [Double]? {
        let size = vector.count
        guard size > 0 else { return nil }
        var a = matrix
        var b = vector

        for pivot in 0..<size {
            guard let bestRow = (pivot..<size).max(by: { abs(a[$0][pivot]) < abs(a[$1][pivot]) }) else { return nil }
            if abs(a[bestRow][pivot]) < 1e-12 { return nil }
            if bestRow != pivot {
                a.swapAt(bestRow, pivot)
                b.swapAt(bestRow, pivot)
            }

            let divisor = a[pivot][pivot]
            for column in pivot..<size { a[pivot][column] /= divisor }
            b[pivot] /= divisor

            for row in 0..<size where row != pivot {
                let factor = a[row][pivot]
                if factor == 0 { continue }
                for column in pivot..<size {
                    a[row][column] -= factor * a[pivot][column]
                }
                b[row] -= factor * b[pivot]
            }
        }
        return b.allSatisfy(\.isFinite) ? b : nil
    }

    private func dot(_ left: [Double], _ right: [Double]) -> Double {
        zip(left, right).reduce(0) { $0 + $1.0 * $1.1 }
    }
}
