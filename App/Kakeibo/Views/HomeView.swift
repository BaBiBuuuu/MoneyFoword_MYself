import SwiftUI
import KakeiboCore

/// DD-UI-02 ホーム（UI-01）
struct HomeView: View {
    @Environment(LedgerData.self) private var data
    @Environment(AppRouter.self) private var router

    var body: some View {
        List {
            EnvironmentWarning()
            summarySection
            balanceSection
            attentionSection
            recentSection
        }
        .navigationTitle("ホーム")
        .toolbar {
            Button { router.open(.newTransaction) } label: { Image(systemName: "plus") }
                .accessibilityLabel("取引を追加")
        }
        .refreshable { await data.reload() }
    }

    private var summarySection: some View {
        let month = data.currentMonth
        let summary = data.summary(month)
        let overall = data.budgetStatuses(month).first(where: \.isOverall)
        return Section(Fmt.month(month)) {
            LabeledContent("支出", value: summary.expense.yen)
            LabeledContent("収入", value: summary.income.yen)
            if let o = overall {
                LabeledContent("予算の残り", value: o.remaining.yen)
                ProgressView(value: min(o.rate, 1))
                    .tint(Self.budgetColor(o.rate))
            }
        }
    }

    private static func budgetColor(_ rate: Double) -> Color {
        if rate >= 1 { return .red }
        if rate >= 0.8 { return .orange }
        return .accentColor
    }

    /// 使えるお金（FR-BAL-10, FR-BAL-16）
    @ViewBuilder private var balanceSection: some View {
        if !data.banks.isEmpty || !data.cards.isEmpty {
            let money = data.availableMoney
            Section {
                ForEach(data.banks) { a in
                    LabeledContent(a.name, value: data.balance(a).yen)
                }
                LabeledContent("銀行の合計", value: money.bankTotal.yen)
                    .bold()
                ForEach(data.cards) { c in
                    LabeledContent(c.name, value: (-data.scheduled(c).total).yen)
                }
                LabeledContent("カードの引落予定", value: (-money.cards.total).yen)
                    .bold()
                if money.cards.total != 0 {
                    Text("確定 \(money.cards.confirmed.yen) ／ 未確定 \(money.cards.unconfirmed.yen)")
                        .font(.caption).foregroundStyle(.secondary)
                }
                LabeledContent("使えるお金", value: money.available.yen)
                    .font(.title3.bold())
                    .foregroundStyle(money.available < 0 ? Color.red : Color.primary)
                NavigationLink("資産の推移") { NetWorthView() }
            } header: {
                Text("使えるお金")
            } footer: {
                Text("銀行の推定残高の合計から、まだ引き落とされていないカードの代金を引いた額です。")
            }
        }
    }

    @ViewBuilder private var attentionSection: some View {
        if !data.inbox.isEmpty || !data.needsInput.isEmpty {
            Section("確認が必要") {
                if !data.inbox.isEmpty {
                    Button { router.open(.inbox) } label: {
                        LabeledContent("未解析のメール", value: "\(data.inbox.count) 件")
                    }
                }
                if !data.needsInput.isEmpty {
                    Button { router.open(.needsInput) } label: {
                        LabeledContent("金額・店名が未入力", value: "\(data.needsInput.count) 件")
                    }
                }
            }
        }
    }

    private var recentSection: some View {
        let recent: [LedgerTransaction] = Array(data.transactions.sorted { $0.createdAt > $1.createdAt }.prefix(5))
        return Section("最近の取引") {
            if recent.isEmpty {
                Text("まだ取引がありません。「その他 → 取込の設定」からショートカットを設定してください。")
                    .font(.footnote).foregroundStyle(.secondary)
            }
            ForEach(recent) { t in
                Button { router.open(.transaction(t.id)) } label: { TransactionRow(t: t) }
                    .tint(.primary)
            }
        }
    }
}
