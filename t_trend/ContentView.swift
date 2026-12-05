import SwiftUI

struct ContentView: View {
    @State private var selectedStock = StockInfo.all[0]
    @State private var prices: [MarketData] = []
    @State private var analysis = AnalysisResult(indicators: [], forecast: [])
    @State private var isLoading = false
    @State private var statusMessage: String?
    @State private var errorMessage: String?
    @State private var updatedAt: Date?
    @State private var isStockPickerPresented = false
    @AppStorage("favoriteStockSymbols") private var favoriteStockSymbolsRaw = ""

    @State private var marketService = MarketService()
    @State private var analysisService = AnalysisService()

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 8) {
                    Button {
                        isStockPickerPresented = true
                    } label: {
                        HStack(spacing: 5) {
                            Text(selectedStock.name)
                                .font(.system(size: 18, weight: .bold))
                                .lineLimit(1)
                                .minimumScaleFactor(0.72)
                            Image(systemName: "chevron.down")
                                .font(.system(size: 11, weight: .bold))
                                .foregroundStyle(.secondary)
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("종목 선택: \(selectedStock.name)")
                    .accessibilityIdentifier("selectedStockTitle")

                    Spacer(minLength: 2)

                    Button {
                        toggleFavorite(for: selectedStock)
                    } label: {
                        Image(systemName: isFavorite(selectedStock) ? "star.fill" : "star")
                            .font(.system(size: 18, weight: .medium))
                            .foregroundStyle(isFavorite(selectedStock) ? Color(red: 0.82, green: 0.61, blue: 0.18) : Color.secondary)
                            .frame(width: 30, height: 30)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(isFavorite(selectedStock) ? "즐겨찾기 해제" : "즐겨찾기 추가")
                    .accessibilityIdentifier("favoriteStockButton")
                }

                HStack(spacing: 6) {
                    Text(selectedStock.symbol)
                        .font(.system(size: 11, weight: .medium, design: .rounded))
                        .foregroundStyle(.secondary)
                    Circle()
                        .fill(Color.secondary.opacity(0.55))
                        .frame(width: 3, height: 3)
                    Text(selectedStock.marketLabel)
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(.secondary)

                    Spacer(minLength: 4)

                    if let priceText = currentPriceText {
                        Text(priceText)
                            .font(.system(size: 12, weight: .bold, design: .rounded))
                            .monospacedDigit()
                            .foregroundStyle(.primary)
                            .lineLimit(1)
                            .minimumScaleFactor(0.75)
                            .accessibilityLabel("현재가 \(priceText)")
                            .accessibilityIdentifier("currentPriceLabel")
                    }

                    if let change = dailyChangePercentage {
                        Text(String(format: "%@ %.2f%%", change >= 0 ? "▲" : "▼", abs(change)))
                            .font(.system(size: 11, weight: .bold, design: .rounded))
                            .foregroundStyle(change >= 0 ? Color(red: 0.78, green: 0.20, blue: 0.20) : Color(red: 0.16, green: 0.36, blue: 0.68))
                            .padding(.horizontal, 7)
                            .padding(.vertical, 3)
                            .background((change >= 0 ? Color.red : Color.blue).opacity(0.09))
                            .clipShape(Capsule())
                            .accessibilityLabel("전일 대비 \(String(format: "%.2f", abs(change))) 퍼센트 \(change >= 0 ? "상승" : "하락")")
                    }
                }
                .frame(height: 16)

                statusLine
                    .frame(height: 16)
            }
            .padding(.bottom, 3)

            if prices.isEmpty {
                emptyState
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ChartsView(prices: prices, analysis: analysis)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            }

            bottomControls
                .padding(.top, 5)
        }
        .padding(.horizontal, 9)
        .padding(.top, 5)
        .padding(.bottom, 5)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.white)
        .background(Color.white.ignoresSafeArea())
        .sheet(isPresented: $isStockPickerPresented) {
            StockSelectionSheet(selectedStock: $selectedStock)
                .presentationDetents([.height(390), .medium])
                .presentationDragIndicator(.visible)
                .presentationCornerRadius(22)
        }
        .task(id: selectedStock.symbol) {
            await loadSelectedStock()
        }
    }

    private var favoriteStockSymbols: Set<String> {
        Set(favoriteStockSymbolsRaw.split(separator: ",").map(String.init))
    }

    private func isFavorite(_ stock: StockInfo) -> Bool {
        favoriteStockSymbols.contains(stock.symbol)
    }

    private func toggleFavorite(for stock: StockInfo) {
        var favorites = favoriteStockSymbols
        if favorites.contains(stock.symbol) {
            favorites.remove(stock.symbol)
        } else {
            favorites.insert(stock.symbol)
        }
        favoriteStockSymbolsRaw = favorites.sorted().joined(separator: ",")
    }

    private var currentPriceText: String? {
        guard let latest = prices.max(by: { $0.date < $1.date })?.close else { return nil }
        let formatter = NumberFormatter()
        formatter.numberStyle = .decimal
        formatter.locale = Locale(identifier: "en_US")
        formatter.usesGroupingSeparator = true
        switch selectedStock.marketType {
        case "KR ETF":
            formatter.minimumFractionDigits = 0
            formatter.maximumFractionDigits = 0
            return (formatter.string(from: NSNumber(value: latest)) ?? "-") + "원"
        case "Crypto":
            formatter.minimumFractionDigits = 2
            formatter.maximumFractionDigits = 2
            return "$" + (formatter.string(from: NSNumber(value: latest)) ?? "-")
        default:
            formatter.minimumFractionDigits = 2
            formatter.maximumFractionDigits = 2
            return formatter.string(from: NSNumber(value: latest))
        }
    }

    private var dailyChangePercentage: Double? {
        let ordered = prices.sorted { $0.date < $1.date }
        guard ordered.count >= 2,
              let previous = ordered.dropLast().last?.close,
              let latest = ordered.last?.close,
              previous > 0 else { return nil }
        return ((latest - previous) / previous) * 100
    }

    private var bottomControls: some View {
        HStack(spacing: 10) {
            Button {
                isStockPickerPresented = true
            } label: {
                HStack(spacing: 10) {
                    Image(systemName: "list.bullet")
                        .font(.system(size: 16, weight: .semibold))
                    VStack(alignment: .leading, spacing: 2) {
                        Text(selectedStock.name)
                            .font(.system(size: 12, weight: .semibold))
                            .lineLimit(1)
                        Text(selectedStock.symbol)
                            .font(.system(size: 9, weight: .medium, design: .rounded))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                    Spacer(minLength: 2)
                    Image(systemName: "chevron.up")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(.secondary)
                }
                .padding(.horizontal, 13)
                .frame(maxWidth: .infinity)
                .frame(height: 52)
                .background(Color(.systemGray6))
                .clipShape(RoundedRectangle(cornerRadius: 12))
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("종목 선택, 현재 \(selectedStock.name), \(selectedStock.symbol)")
            .accessibilityIdentifier("stockPicker")

            Button {
                Task { await refreshSelectedStock() }
            } label: {
                Group {
                    if isLoading {
                        ProgressView()
                            .tint(.white)
                    } else {
                        Image(systemName: "arrow.clockwise")
                            .font(.system(size: 19, weight: .semibold))
                    }
                }
                .foregroundStyle(.white)
                .frame(width: 58, height: 52)
                .background(Color(red: 0.08, green: 0.16, blue: 0.34))
                .clipShape(RoundedRectangle(cornerRadius: 12))
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(isLoading)
            .opacity(isLoading ? 0.65 : 1)
            .accessibilityLabel("새로고침")
            .accessibilityIdentifier("refreshButton")
        }
        .foregroundStyle(.primary)
    }

    @ViewBuilder
    private var statusLine: some View {
        HStack(spacing: 5) {
            if isLoading {
                ProgressView()
                    .controlSize(.mini)
                Text("시세 데이터 업데이트 중")
                    .foregroundStyle(.secondary)
            } else if let errorMessage {
                Image(systemName: "exclamationmark.triangle.fill")
                    .foregroundStyle(.red)
                Text(errorMessage)
                    .foregroundStyle(.red)
            } else if let statusMessage {
                Image(systemName: "clock.arrow.circlepath")
                    .foregroundStyle(.secondary)
                Text(statusMessage)
                    .foregroundStyle(.secondary)
            } else if let updatedAt {
                Text("업데이트 \(updatedAt.formatted(date: .omitted, time: .shortened))")
                    .foregroundStyle(.secondary)
            } else {
                Text("최근 6개월 · 데이터 수집 범위 36개월")
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
        }
        .font(.system(size: 12))
        .lineLimit(1)
    }

    private var emptyState: some View {
        VStack(spacing: 8) {
            Image(systemName: "chart.xyaxis.line")
                .font(.system(size: 28))
                .foregroundStyle(.secondary)
            Text("시세 데이터가 없습니다")
                .font(.system(size: 14, weight: .semibold))
            Text("새로고침을 눌러 데이터를 가져오세요.")
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
            if let errorMessage {
                Text(errorMessage)
                    .font(.system(size: 10))
                    .foregroundStyle(.red)
                    .multilineTextAlignment(.center)
            }
        }
        .accessibilityIdentifier("emptyState")
    }

    @MainActor
    private func loadSelectedStock() async {
        isLoading = true
        errorMessage = nil
        statusMessage = nil
        defer { isLoading = false }

        do {
            let result = try await marketService.load(stock: selectedStock)
            prices = result.rows
            analysis = analysisService.analyze(prices: result.rows, stock: selectedStock)
            statusMessage = result.statusMessage
            updatedAt = Date()
        } catch {
            prices = []
            analysis = AnalysisResult(indicators: [], forecast: [])
            errorMessage = error.localizedDescription
        }
    }

    @MainActor
    private func refreshSelectedStock() async {
        guard !isLoading else { return }
        isLoading = true
        errorMessage = nil
        statusMessage = nil
        defer { isLoading = false }

        do {
            let updated = try await marketService.refresh(stock: selectedStock)
            prices = updated
            analysis = analysisService.analyze(prices: updated, stock: selectedStock)
            updatedAt = Date()
            statusMessage = nil
        } catch {
            // Keep the last displayed/cache-backed data when manual refresh fails.
            errorMessage = error.localizedDescription
        }
    }
}


private struct StockSelectionSheet: View {
    @Binding var selectedStock: StockInfo
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                Section("국내 ETF") {
                    ForEach(StockInfo.all.filter { $0.marketType == "KR ETF" }) { stock in
                        stockRow(stock)
                    }
                }
                Section("해외 시장") {
                    ForEach(StockInfo.all.filter { $0.marketType != "KR ETF" }) { stock in
                        stockRow(stock)
                    }
                }
            }
            .listStyle(.insetGrouped)
            .navigationTitle("종목 선택")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("완료") { dismiss() }
                        .fontWeight(.semibold)
                }
            }
        }
        .tint(Color(red: 0.12, green: 0.30, blue: 0.62))
    }

    private func stockRow(_ stock: StockInfo) -> some View {
        Button {
            selectedStock = stock
            dismiss()
        } label: {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(stock.name)
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(.primary)
                    Text(stock.symbol)
                        .font(.system(size: 12, design: .monospaced))
                        .foregroundStyle(.secondary)
                }
                Spacer()
                if selectedStock == stock {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: 19))
                        .foregroundStyle(Color(red: 0.12, green: 0.30, blue: 0.62))
                }
            }
            .padding(.vertical, 4)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("stockOption_\(stock.symbol)")
    }
}
