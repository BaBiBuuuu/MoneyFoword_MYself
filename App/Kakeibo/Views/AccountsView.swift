import SwiftUI
import KakeiboCore

/// DD-UI-05 口座とカード（UI-04）
struct AccountsView: View {
    @Environment(LedgerData.self) private var data
    @State private var anchorTarget: Account?
    @State private var editing: Account?

    var body: some View {
        List {
            Section("銀行口座") {
                if data.banks.isEmpty {
                    Text("銀行のメールを取り込むと自動で作られます。右上の＋で手で追加もできます。")
                        .font(.footnote).foregroundStyle(.secondary)
                }
                ForEach(data.banks) { a in
                    VStack(alignment: .leading, spacing: 6) {
                        HStack(spacing: 10) {
                            IconBadge(look: Look(icon: "building.columns.fill",
                                                 color: Theme.accountColor(data.banks.firstIndex { $0.id == a.id } ?? 0, isCard: false)),
                                      size: 30)
                            Text(a.name).font(.headline)
                            Spacer()
                            Text(data.balance(a).yen).monospacedDigit()
                        }
                        HStack {
                            if let anchor = data.latestAnchor(a.id) {
                                Text("最終補正 \(Fmt.date(anchor.at))").font(.caption).foregroundStyle(.secondary)
                            } else {
                                Text("初期残高が未設定です").font(.caption).foregroundStyle(.orange)
                            }
                            Spacer()
                            Button("残高を補正") { anchorTarget = a }
                                .buttonStyle(.bordered).controlSize(.small)
                        }
                    }
                    .contentShape(Rectangle())
                    .onTapGesture { editing = a }
                }
            }
            Section("カード") {
                ForEach(data.cards) { c in
                    NavigationLink { CardBillsView(cardId: c.id) } label: { CardRow(card: c) }
                        .swipeActions {
                            if c.billing == nil { Button("未払いを補正") { anchorTarget = c } }
                        }
                }
            }
            let archived = data.accounts.filter(\.isArchived)
            if !archived.isEmpty {
                Section("アーカイブ") {
                    ForEach(archived) { a in
                        Text(a.name).foregroundStyle(.secondary).onTapGesture { editing = a }
                    }
                }
            }
        }
        .navigationTitle("口座")
        .toolbar {
            Menu {
                Button("銀行口座を追加") { editing = Account(name: "", kind: .bank, sortOrder: nextOrder) }
                Button("カードを追加") { editing = Account(name: "", kind: .card, sortOrder: nextOrder) }
            } label: { Image(systemName: "plus") }
        }
        .sheet(item: $anchorTarget) { a in
            NavigationStack { AnchorInputView(account: a) }
        }
        .sheet(item: $editing) { a in
            NavigationStack { AccountEditView(account: a) }
        }
    }

    private var nextOrder: Int { (data.accounts.map(\.sortOrder).max() ?? -1) + 1 }
}

/// 残高・未払い額の補正（FR-BAL-03）
struct AnchorInputView: View {
    @Environment(LedgerData.self) private var data
    @Environment(\.dismiss) private var dismiss
    let account: Account
    @State private var text = ""
    @State private var error: String?

    var body: some View {
        Form {
            Section(footer: Text(account.kind == .bank
                                 ? "銀行アプリで見た今の残高を入れてください。これより前の取引は残高の計算に使いません。"
                                 : "カード会社のアプリで見た今の未払い額（未確定分を含む）を入れてください。")) {
                LabeledContent("今の計算値", value: (account.kind == .bank ? data.balance(account) : data.unpaid(account)).yen)
                TextField(account.kind == .bank ? "今の残高" : "今の未払い額", text: $text)
                    .keyboardType(.numbersAndPunctuation)
            }
            if let error { Text(error).foregroundStyle(.red) }
        }
        .navigationTitle(account.name)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button("キャンセル") { dismiss() } }
            ToolbarItem(placement: .confirmationAction) {
                Button("保存") {
                    guard let v = AmountParser.parse(text) else { error = "金額を数字で入れてください"; return }
                    Task {
                        do {
                            try await AppEnvironment.shared.updater.addAnchor(accountId: account.id, amount: v)
                            dismiss()
                        } catch { self.error = error.localizedDescription }
                    }
                }
            }
        }
    }
}

/// 口座・カードの編集（FR-BAL-01, 06, FR-IMP-22）
struct AccountEditView: View {
    @Environment(LedgerData.self) private var data
    @Environment(\.dismiss) private var dismiss
    @State private var account: Account
    @State private var labels: String
    @State private var aliases: String
    @State private var mergeTarget: UUID?
    @State private var confirmingMerge = false
    @State private var mergeError: String?

    init(account: Account) {
        _account = State(initialValue: account)
        _labels = State(initialValue: account.debitLabels.joined(separator: "\n"))
        _aliases = State(initialValue: account.mailAliases.joined(separator: "\n"))
    }

    var body: some View {
        Form {
            Section {
                TextField("名前", text: $account.name)
                LabeledContent("種類", value: account.kind.displayName)
                Toggle("アーカイブ（一覧と振り分けに使わない）", isOn: $account.isArchived)
            }
            if account.kind == .card {
                billingSection
                Section(header: Text("引落"), footer: Text("銀行の引落通知の「内容」にこの文字が含まれると、このカードの代金として扱います。1 行に 1 つ。")) {
                    Picker("引落口座", selection: $account.debitAccountId) {
                        Text("未設定").tag(UUID?.none)
                        ForEach(data.banks) { b in Text(b.name).tag(Optional(b.id)) }
                    }
                    TextEditor(text: $labels).frame(minHeight: 80)
                }
            }
            Section(header: Text("メール上の名前"), footer: Text("カードの利用通知に書かれるカード名（例 Olive/クレジット）。1 行に 1 つ。")) {
                TextEditor(text: $aliases).frame(minHeight: 60)
            }
            if data.account(account.id) != nil && !mergeCandidates.isEmpty {
                Section(header: Text("ほかの\(account.kind.displayName)にまとめる"),
                        footer: Text("同じ口座・カードが 2 つできたときに使います。この\(account.kind.displayName)の取引とメール上の名前をまとめ先に移し、この\(account.kind.displayName)はアーカイブします。")) {
                    Picker("まとめ先", selection: $mergeTarget) {
                        Text("選んでください").tag(UUID?.none)
                        ForEach(mergeCandidates) { a in Text(a.name).tag(Optional(a.id)) }
                    }
                    Button("まとめる", role: .destructive) { confirmingMerge = true }
                        .disabled(mergeTarget == nil)
                    if let mergeError { Text(mergeError).font(.footnote).foregroundStyle(.red) }
                }
            }
        }
        .confirmationDialog("「\(account.name)」を「\(mergeTarget.flatMap { data.account($0) }?.name ?? "")」にまとめますか？",
                            isPresented: $confirmingMerge, titleVisibility: .visible) {
            Button("まとめる", role: .destructive) {
                guard let target = mergeTarget else { return }
                Task {
                    do {
                        try await AppEnvironment.shared.updater.mergeAccount(sourceId: account.id, into: target)
                        dismiss()
                    } catch { mergeError = error.localizedDescription }
                }
            }
            Button("キャンセル", role: .cancel) {}
        } message: {
            Text("元に戻すときは、まとめ先の取引を一つずつ直す必要があります。")
        }
        .navigationTitle(account.name.isEmpty ? "新しい\(account.kind.displayName)" : account.name)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button("キャンセル") { dismiss() } }
            ToolbarItem(placement: .confirmationAction) {
                Button("保存") {
                    var a = account
                    a.name = a.name.trimmingCharacters(in: .whitespaces)
                    a.debitLabels = lines(labels)
                    a.mailAliases = lines(aliases).map(TextNormalizer.normalize)
                    Task {
                        try? await AppEnvironment.shared.updater.saveAccount(a)
                        dismiss()
                    }
                }
                .disabled(account.name.trimmingCharacters(in: .whitespaces).isEmpty)
            }
        }
    }

    /// 締め日・引落日（FR-BAL-12）
    private var mergeCandidates: [Account] {
        (account.kind == .card ? data.cards : data.banks).filter { $0.id != account.id }
    }

    private var billingSection: some View {
        Section(header: Text("締め日と引落日"),
                footer: Text("カード会社の明細やアプリで確かめてください。引落日が土日・年末年始なら次の平日にずらします。")) {
            Toggle("締め日と引落日を設定する", isOn: billingOn)
            if account.billing != nil {
                Picker("締め日", selection: billingField(\.closingDay)) { dayOptions }
                Picker("引落月", selection: billingField(\.paymentMonthOffset)) {
                    Text("締めた翌月").tag(1)
                    Text("締めた翌々月").tag(2)
                }
                Picker("引落日", selection: billingField(\.paymentDay)) { dayOptions }
            }
        }
    }

    @ViewBuilder private var dayOptions: some View {
        ForEach(1...28, id: \.self) { d in Text("\(d)日").tag(d) }
        Text("月末").tag(CardBilling.endOfMonth)
    }

    private var billingOn: Binding<Bool> {
        Binding(get: { account.billing != nil }, set: { on in
            account.billing = on ? (account.billing ?? CardBilling(closingDay: CardBilling.endOfMonth,
                                                                   paymentMonthOffset: 1, paymentDay: 26)) : nil
        })
    }

    private func billingField(_ path: WritableKeyPath<CardBilling, Int>) -> Binding<Int> {
        Binding(get: { account.billing?[keyPath: path] ?? 0 }, set: { v in account.billing?[keyPath: path] = v })
    }

    private func lines(_ s: String) -> [String] {
        s.components(separatedBy: .newlines).map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
    }
}
