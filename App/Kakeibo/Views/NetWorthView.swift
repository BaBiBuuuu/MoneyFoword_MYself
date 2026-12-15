import SwiftUI
import Charts
import KakeiboCore

/// DD-UI-11 資産の推移（FR-BAL-11, BR-19）
struct NetWorthView: View {
    @Environment(LedgerData.self) private var data
    @State private var points: [AvailableMoneyCalculator.Point] = []
    @State private var loading = true
    @State private var selected: Date?

    /// 系列の色（dataviz の既定パレットの 1・2 番。明暗それぞれ検査済み）
    static let bankColor = Color(UIColor { $0.userInterfaceStyle == .dark
        ? UIColor(red: 0x33 / 255, green: 0x8c / 255, blue: 0xed / 255, alpha: 1)
        : UIColor(red: 0x25 / 255, green: 0x7d / 255, blue: 0xe0 / 255, alpha: 1) })
    static let availableColor = Color(UIColor { $0.userInterfaceStyle == .dark
        ? UIColor(red: 0xe7 / 255, green: 0x66 / 255, blue: 0x24 / 255, alpha: 1)
        : UIColor(red: 0xf4 / 255, green: 0x72 / 255, blue: 0x30 / 255, alpha: 1) })

    static let bankName = "銀行の合計"
    static let availableName = "使えるお金"

    private struct Row: Identifiable {
        var month: Date
        var series: String
        var value: Int
        var id: String { "\(series)-\(month.timeIntervalSince1970)" }
    }

    var body: some View {
        List {
            if loading {
                ProgressView()
            } else if points.isEmpty {
                Text("まだデータがありません。口座の残高を入れるか、取引が記録されると表示します。")
                    .font(.footnote).foregroundStyle(.secondary)
            } else {
                Section {
                    chart.frame(height: 260).padding(.vertical, 8)
                } footer: {
                    Text("各月の末日の時点の値です（今月は今の値）。使えるお金 = 銀行の合計 − まだ引き落とされていないカードの代金。")
                }
                Section("月ごとの値") {
                    ForEach(Array(points.reversed())) { p in
                        VStack(alignment: .leading, spacing: 4) {
                            Text(Fmt.month(p.month)).font(.subheadline.bold())
                            LabeledContent(Self.bankName, value: p.money.bankTotal.yen)
                            LabeledContent("カードの引落予定", value: (-p.money.cards.total).yen)
                            LabeledContent(Self.availableName, value: p.money.available.yen)
                        }
                        .font(.caption)
                    }
                }
            }
        }
        .navigationTitle("資産の推移")
        .task { await load() }
    }

    private var rows: [Row] {
        points.flatMap { p -> [Row] in
            let m = p.month.start(in: data.calendar)
            return [Row(month: m, series: Self.bankName, value: p.money.bankTotal),
                    Row(month: m, series: Self.availableName, value: p.money.available)]
        }
    }

    private var chart: some View {
        let rows = self.rows
        let last = points.last.map { $0.month.start(in: data.calendar) }
        return Chart {
            ForEach(rows) { r in
                LineMark(x: .value("月", r.month, unit: .month), y: .value("金額", r.value))
                    .foregroundStyle(by: .value("項目", r.series))
                    .lineStyle(StrokeStyle(lineWidth: 2))
                    .interpolationMethod(.monotone)
                PointMark(x: .value("月", r.month, unit: .month), y: .value("金額", r.value))
                    .foregroundStyle(by: .value("項目", r.series))
                    .symbolSize(64)
                    .annotation(position: .trailing, alignment: .leading) {
                        // 最後の点にだけ名前を添える（色だけで見分けさせない）
                        if r.month == last {
                            Text(r.series).font(.caption2).foregroundStyle(.secondary)
                        }
                    }
            }
            if let selected, let p = point(near: selected) {
                RuleMark(x: .value("月", p.month.start(in: data.calendar), unit: .month))
                    .foregroundStyle(.secondary.opacity(0.4))
                    .annotation(position: .top, overflowResolution: .init(x: .fit(to: .chart), y: .disabled)) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(Fmt.month(p.month)).font(.caption.bold())
                            Text("\(Self.bankName) \(p.money.bankTotal.yen)").font(.caption2)
                            Text("\(Self.availableName) \(p.money.available.yen)").font(.caption2)
                        }
                        .padding(6)
                        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 6))
                    }
            }
        }
        .chartForegroundStyleScale([Self.bankName: Self.bankColor, Self.availableName: Self.availableColor])
        .chartXSelection(value: $selected)
        .chartXAxis {
            AxisMarks(values: .stride(by: .month)) { _ in
                AxisValueLabel(format: .dateTime.month(.defaultDigits))
            }
        }
        .chartYAxis {
            AxisMarks { v in
                AxisGridLine().foregroundStyle(.secondary.opacity(0.2))
                AxisValueLabel {
                    if let yen = v.as(Int.self) { Text(Self.short(yen)) }
                }
            }
        }
        .chartLegend(position: .top, alignment: .leading)
        .padding(.trailing, 48)
    }

    private func point(near date: Date) -> AvailableMoneyCalculator.Point? {
        let m = YearMonth(date: date, calendar: data.calendar)
        return points.first { $0.month == m }
    }

    /// 軸の目盛り（12万 など）
    static func short(_ yen: Int) -> String {
        if abs(yen) >= 10_000 { return "\(yen / 10_000)万" }
        return "\(yen)"
    }

    /// 推移に要る取引を読んで計算する（BR-19）
    @MainActor private func load() async {
        let cal = data.calendar
        let now = data.now
        let accounts = data.activeAccounts
        let anchors = data.anchors
        let windowStart = YearMonth(date: now, calendar: cal).adding(months: -11).start(in: cal)
        // 期間の初めより前の最新の基準点があれば、それより後だけ読めばよい。
        // カードの請求は利用期間が引落月より最大 6 か月前に始まるので、その分も読む
        var effectiveAfter: Date? = cal.date(byAdding: .month, value: -6, to: windowStart)
        for a in accounts {
            let base = anchors.filter { $0.accountId == a.id && $0.at <= windowStart }.max { $0.at < $1.at }
            if let b = base, let e = effectiveAfter {
                effectiveAfter = min(e, b.at)
            } else if a.kind == .bank || a.billing == nil {
                effectiveAfter = nil
                break
            }
        }
        let query = TransactionQuery(effectiveAfter: effectiveAfter)
        guard let txs = try? await AppEnvironment.shared.store.transactions(query) else {
            loading = false
            return
        }
        let result = await Task.detached(priority: .userInitiated) {
            AvailableMoneyCalculator.history(accounts: accounts, anchors: anchors, transactions: txs,
                                             now: now, calendar: cal)
        }.value
        points = result
        loading = false
    }
}
