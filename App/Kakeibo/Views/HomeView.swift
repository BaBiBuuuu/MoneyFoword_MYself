import SwiftUI
import KakeiboCore

/// DD-UI-02 ホーム（UI-01）
struct HomeView: View {
    @Environment(LedgerData.self) private var data
    @Environment(AppRouter.self) private var router

    var body: some View {
        let month = data.currentMonth
        let summary = data.summary(month)
        let overall = data.budgetStatuses(month).first(where: \.isOverall)
        List {
            EnvironmentWarning()
            Section(Fmt.month(month)) {
                LabeledContent("支出", value: summary.expense.yen)
                LabeledContent("収入", value: summary.income.yen)
                if let o = overall {
                    LabeledContent("予算の残り", value: o.remaining.yen)
                    ProgressView(value: min(o.rate, 1))
                        .tint(o.rate >= 1 ? .red : (o.rate >= 0.8 ? .orange : .accentColor))
                }
            }
            if !data.banks.isEmpty {
                Section("推定残高") {
                    ForEach(data.banks) { a in
                        LabeledContent(a.name, value: data.balance(a).yen)
                    }
                    LabeledContent("合計", value: data.banks.map { data.balance($0) }.reduce(0, +).yen)
                        .bold()
                }
            }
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
            Section("最近の取引") {
                let recent = data.transactions.sorted { $0.createdAt > $1.createdAt }.prefix(5)
                if recent.isEmpty {
                    Text("まだ取引がありません。「その他 → 取込の設定」からショートカットを設定してください。")
                        .font(.footnote).foregroundStyle(.secondary)
                }
                ForEach(Array(recent)) { t in
                    Button { router.open(.transaction(t.id)) } label: { TransactionRow(t: t) }
                        .tint(.primary)
                }
            }
        }
        .navigationTitle("ホーム")
        .toolbar {
            Button { router.open(.newTransaction) } label: { Image(systemName: "plus") }
                .accessibilityLabel("取引を追加")
        }
        .refreshable { await data.reload() }
    }
}
