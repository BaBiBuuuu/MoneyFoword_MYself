import SwiftUI
import KakeiboCore

/// 口座タブのカードの行（UI-04）
struct CardRow: View {
    @Environment(LedgerData.self) private var data
    let card: Account

    var body: some View {
        let s = data.scheduled(card)
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 10) {
                IconBadge(look: Look(icon: "creditcard.fill",
                                     color: Theme.accountColor(data.cards.firstIndex { $0.id == card.id } ?? 0, isCard: true)),
                          size: 30)
                Text(card.name).font(.headline)
                Spacer()
                Text("引落予定 \(s.total.yen)").monospacedDigit()
            }
            if card.billing != nil && s.total != 0 {
                Text("確定 \(s.confirmed.yen) ／ 未確定 \(s.unconfirmed.yen)")
                    .font(.caption).foregroundStyle(.secondary)
            }
            if let next = data.nextDebit(card) {
                Text("次の引落 \(Fmt.day(next.effectiveAt)) \(next.amount.yen)\(data.status(next) == .failed ? "（再引落）" : "")")
                    .font(.caption)
            }
            let stale = data.staleProvisionals(card)
            if !stale.isEmpty {
                Text("確報の来ない速報 \(stale.count) 件").font(.caption).foregroundStyle(.orange)
            }
            if card.billing == nil {
                Text("締め日と引落日を設定すると、引き落としの月ごとに分けて出します")
                    .font(.caption).foregroundStyle(.orange)
            }
            if card.debitAccountId == nil {
                Text("引落口座を設定してください").font(.caption).foregroundStyle(.secondary)
            }
        }
    }
}

/// DD-UI-10 カードの請求（UI-04, FR-BAL-13〜15）
struct CardBillsView: View {
    @Environment(LedgerData.self) private var data
    let cardId: UUID
    @State private var editing: Account?
    @State private var amountTarget: CardBill?
    @State private var shortfallTarget: CardBill?

    var body: some View {
        Group {
            if let card = data.account(cardId) {
                list(card)
                    .navigationTitle(card.name)
                    .toolbar { Button("編集") { editing = card } }
                    .sheet(item: $amountTarget) { b in
                        NavigationStack { BillAmountView(card: card, bill: b) }
                    }
                    .sheet(item: $shortfallTarget) { b in
                        NavigationStack { ShortfallView(card: card, bill: b) }
                    }
            } else {
                Text("カードが見つかりません")
            }
        }
        .sheet(item: $editing) { a in
            NavigationStack { AccountEditView(account: a) }
        }
    }

    private func list(_ card: Account) -> some View {
        List {
            if card.billing == nil {
                Section {
                    Text("締め日と引落日が未設定です。設定すると、カードの利用を引き落としの月ごとにまとめます。")
                        .font(.footnote)
                    Button("設定する") { editing = card }
                }
            } else {
                let s = data.scheduled(card)
                Section {
                    LabeledContent("引落予定の合計", value: s.total.yen).bold()
                    LabeledContent("確定", value: s.confirmed.yen)
                    LabeledContent("未確定", value: s.unconfirmed.yen)
                }
                ForEach(Array(data.bills(card).reversed())) { bill in
                    Section {
                        BillRows(bill: bill, amountTarget: $amountTarget, shortfallTarget: $shortfallTarget)
                    } header: {
                        Text("\(Fmt.day(bill.debitDate)) 引落（\(bill.period.dueMonth.month)月分）")
                    }
                }
            }
        }
    }
}

/// 請求 1 回分の表示
private struct BillRows: View {
    @Environment(AppRouter.self) private var router
    let bill: CardBill
    @Binding var amountTarget: CardBill?
    @Binding var shortfallTarget: CardBill?

    var body: some View {
        HStack {
            Text(bill.amount.yen).font(.title3.bold()).monospacedDigit()
            Spacer()
            Text(bill.status.displayName)
                .font(.caption.bold())
                .padding(.horizontal, 8).padding(.vertical, 2)
                .background(Self.color(bill.status).opacity(0.15), in: Capsule())
                .foregroundStyle(Self.color(bill.status))
        }
        LabeledContent("利用期間", value: periodText)
        if !bill.payments.isEmpty && bill.spent != bill.amount {
            LabeledContent("メールで届いた利用の合計", value: bill.spent.yen)
                .font(.caption)
        }
        if bill.status == .closed && bill.spent == 0 && bill.payments.isEmpty {
            Text("この期間の利用はアプリにありません。カード会社の明細の請求額を「確定した請求額を入れる」から入れてください。")
                .font(.caption).foregroundStyle(.secondary)
        }
        if bill.status == .missing {
            Text("引落予定日を過ぎましたが、引き落としの記録がありません。請求額を入れると引落の記録を作ります。")
                .font(.caption).foregroundStyle(.orange)
        }
        ForEach(bill.payments) { p in
            Button { router.open(.transaction(p.id)) } label: {
                LabeledContent("引落 \(Fmt.day(p.effectiveAt))", value: p.amount.yen)
            }
            .tint(.primary)
        }
        if bill.status != .paid {
            Button(bill.payments.isEmpty ? "確定した請求額を入れる" : "請求額を直す") { amountTarget = bill }
        }
        if bill.status == .open || bill.status == .closed || bill.status == .missing {
            Button("メールで届かなかった分を足す") { shortfallTarget = bill }
        }
    }

    private var periodText: String {
        let last = Calendar.japan.date(byAdding: .day, value: -1, to: bill.period.end) ?? bill.period.end
        return "\(Fmt.date(bill.period.start)) 〜 \(Fmt.date(last))"
    }

    private static func color(_ s: CardBillStatus) -> Color {
        switch s {
        case .open: return .blue
        case .closed: return .orange
        case .confirmed: return .green
        case .paid: return .secondary
        case .missing: return .red
        }
    }
}

/// 確定した請求額の入力（FR-BAL-14）
struct BillAmountView: View {
    @Environment(\.dismiss) private var dismiss
    let card: Account
    let bill: CardBill
    @State private var text: String
    @State private var date: Date
    @State private var error: String?

    init(card: Account, bill: CardBill) {
        self.card = card
        self.bill = bill
        _text = State(initialValue: bill.amount > 0 ? String(bill.amount) : "")
        _date = State(initialValue: bill.debitDate)
    }

    var body: some View {
        Form {
            Section(footer: Text("カード会社の明細に出ている請求額を入れてください。引落口座から、この日に引き落とす予定として記録します。銀行から引落の事前通知が届いたら、その金額と日付で直します。")) {
                TextField("請求額", text: $text).keyboardType(.numbersAndPunctuation)
                DatePicker("引落日", selection: $date, displayedComponents: .date)
                    .environment(\.locale, Locale(identifier: "ja_JP"))
                LabeledContent("メールで届いた利用の合計", value: bill.spent.yen)
            }
            if let error { Text(error).foregroundStyle(.red) }
        }
        .navigationTitle("\(bill.period.dueMonth.month)月の請求額")
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button("キャンセル") { dismiss() } }
            ToolbarItem(placement: .confirmationAction) {
                Button("保存") {
                    guard let v = AmountParser.parse(text) else { error = "金額を数字で入れてください"; return }
                    Task {
                        do {
                            try await AppEnvironment.shared.updater.setCardBillAmount(
                                cardId: card.id, dueMonth: bill.period.dueMonth, amount: v, debitDate: date)
                            dismiss()
                        } catch { self.error = error.localizedDescription }
                    }
                }
            }
        }
    }
}

/// メールで届かなかった分の追加（FR-BAL-15）
struct ShortfallView: View {
    @Environment(\.dismiss) private var dismiss
    let card: Account
    let bill: CardBill
    @State private var text = ""
    @State private var memo = ""
    @State private var countAsExpense = false
    @State private var error: String?

    var body: some View {
        Form {
            Section(footer: Text("使い始める前の利用分や、通知が来なかった利用分をまとめて入れます。カードの請求には入りますが、オンにしない限り家計簿の支出には入りません。")) {
                TextField("金額", text: $text).keyboardType(.numbersAndPunctuation)
                TextField("メモ（任意）", text: $memo)
                Toggle("家計簿の支出にも入れる", isOn: $countAsExpense)
            }
            if let error { Text(error).foregroundStyle(.red) }
        }
        .navigationTitle("\(bill.period.dueMonth.month)月の請求に足す")
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button("キャンセル") { dismiss() } }
            ToolbarItem(placement: .confirmationAction) {
                Button("保存") {
                    guard let v = AmountParser.parse(text) else { error = "金額を数字で入れてください"; return }
                    Task {
                        do {
                            try await AppEnvironment.shared.updater.addCardShortfall(
                                cardId: card.id, dueMonth: bill.period.dueMonth, amount: v,
                                countAsExpense: countAsExpense, memo: memo)
                            dismiss()
                        } catch { self.error = error.localizedDescription }
                    }
                }
            }
        }
    }
}
