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
                        HStack {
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
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Text(c.name).font(.headline)
                            Spacer()
                            Text("未払い \(data.unpaid(c).yen)").monospacedDigit()
                        }
                        if let next = data.nextDebit(c) {
                            Text("次の引落 \(Fmt.day(next.effectiveAt)) \(next.amount.yen)\(data.status(next) == .failed ? "（再引落）" : "")")
                                .font(.caption)
                        }
                        let stale = data.staleProvisionals(c)
                        if !stale.isEmpty {
                            Text("確報の来ない速報 \(stale.count) 件").font(.caption).foregroundStyle(.orange)
                        }
                        if c.debitAccountId == nil || c.debitLabels.isEmpty {
                            Text("引落口座・引落の内容名を設定してください").font(.caption).foregroundStyle(.secondary)
                        }
                    }
                    .contentShape(Rectangle())
                    .onTapGesture { editing = c }
                    .swipeActions { Button("未払いを補正") { anchorTarget = c } }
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

    private func lines(_ s: String) -> [String] {
        s.components(separatedBy: .newlines).map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
    }
}
