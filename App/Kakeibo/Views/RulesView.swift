import SwiftUI
import KakeiboCore

/// DD-UI-15 お店ごとのカテゴリ（UI-05, FR-CAT-05）
struct MerchantRulesView: View {
    @Environment(LedgerData.self) private var data
    @State private var editing: MerchantRule?

    var body: some View {
        List {
            Section {
                if data.merchantRules.isEmpty {
                    Text("まだありません").foregroundStyle(.secondary)
                }
                ForEach(data.merchantRules) { r in
                    Button { editing = r } label: {
                        HStack(spacing: 12) {
                            IconBadge(look: data.look(category: r.categoryId), size: 30)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(r.pattern).lineLimit(1)
                                Text("\(r.match.displayName) → \(data.categoryName(r.categoryId))")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                    .tint(.primary)
                    .swipeActions {
                        Button("削除", role: .destructive) {
                            Task { try? await AppEnvironment.shared.updater.deleteMerchantRule(id: r.id) }
                        }
                    }
                }
            } footer: {
                Text("メールで記録した取引のカテゴリを変えると、そのお店がここに増え、次から同じカテゴリがつきます。もう記録してある取引は変わりません。左にスワイプすると削除できます。")
            }
        }
        .navigationTitle("お店ごとのカテゴリ")
        .toolbar {
            Button {
                editing = MerchantRule(pattern: "", match: .contains,
                                       categoryId: DefaultCategories.id(forKey: DefaultCategories.uncategorizedKey), updatedAt: Date())
            } label: { Image(systemName: "plus") }
            .accessibilityLabel("お店を追加")
        }
        .sheet(item: $editing) { r in
            NavigationStack { MerchantRuleEditView(rule: r) }
        }
    }
}

/// お店ごとのカテゴリの追加・編集
struct MerchantRuleEditView: View {
    @Environment(LedgerData.self) private var data
    @Environment(\.dismiss) private var dismiss
    @State var rule: MerchantRule
    @State private var pickingCategory = false
    @State private var error: String?

    var body: some View {
        Form {
            Section {
                TextField("お店の名前", text: $rule.pattern)
                Picker("合わせ方", selection: $rule.match) {
                    ForEach(MerchantMatchKind.allCases, id: \.self) { Text($0.displayName).tag($0) }
                }
                Button { pickingCategory = true } label: {
                    LabeledContent("カテゴリ", value: data.categoryName(rule.categoryId))
                }
                .tint(.primary)
            } footer: {
                Text("支店ごとに名前が違うお店は、「この文字を含む」にしてチェーンの名前だけを入れると、どの支店にも効きます。全角と半角、大文字と小文字は区別しません。")
            }
            if let error { Text(error).foregroundStyle(.red) }
        }
        .navigationTitle("お店のカテゴリ")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button("キャンセル") { dismiss() } }
            ToolbarItem(placement: .confirmationAction) { Button("保存") { Task { await save() } } }
        }
        .sheet(isPresented: $pickingCategory) {
            NavigationStack {
                // 入金の取引から覚えたルールは、収入のカテゴリを先に出す
                CategoryPickerView(kind: data.categories.category(id: rule.categoryId)?.kind ?? .expense) { id in
                    rule.categoryId = id
                    pickingCategory = false
                }
                .toolbar { Button("キャンセル") { pickingCategory = false } }
            }
        }
    }

    private func save() async {
        do {
            try await AppEnvironment.shared.updater.saveMerchantRule(rule)
            dismiss()
        } catch {
            self.error = error.localizedDescription
        }
    }
}

/// DD-UI-16 毎月決まった支払い（UI-05, FR-FIX-01）
struct FixedCostsView: View {
    @Environment(LedgerData.self) private var data
    @State private var editing: FixedCost?

    var body: some View {
        List {
            if !data.fixedCosts.isEmpty {
                Section {
                    LabeledContent("毎月の合計", value: data.fixedCosts.reduce(0) { $0 + $1.amount }.yen)
                        .font(.headline)
                }
            }
            Section {
                if data.fixedCosts.isEmpty {
                    Text("まだありません").foregroundStyle(.secondary)
                }
                ForEach(data.fixedCosts) { f in
                    Button { editing = f } label: {
                        HStack(spacing: 12) {
                            IconBadge(look: data.look(category: f.categoryId), size: 30)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(f.name).lineLimit(1)
                                Text(caption(f)).font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer()
                            Text(f.amount.yen).monospacedDigit()
                        }
                    }
                    .tint(.primary)
                    .swipeActions {
                        Button("やめる", role: .destructive) {
                            Task { try? await AppEnvironment.shared.updater.deleteFixedCost(id: f.id) }
                        }
                    }
                }
            } footer: {
                Text("支払う日になると、自動で家計簿に記録します。しばらくアプリを開かなくても、次に開いたときに抜けた分をまとめて記録します。\n\n利用のメールが届く支払い（カードで払うサブスクなど）は、メールで記録されるので入れないでください。二重になります。")
            }
        }
        .navigationTitle("毎月の支払い")
        .toolbar {
            Button { editing = newCost() } label: { Image(systemName: "plus") }
                .accessibilityLabel("毎月の支払いを追加")
        }
        .sheet(item: $editing) { f in
            NavigationStack { FixedCostEditView(cost: f, isNew: !data.fixedCosts.contains { $0.id == f.id }) }
        }
    }

    private func newCost() -> FixedCost {
        FixedCost(name: "", amount: 0, day: 27, categoryId: DefaultCategories.id(forKey: "housing.rent"),
                  startMonth: data.currentMonth)
    }

    private func caption(_ f: FixedCost) -> String {
        let next = f.dueDate(in: f.nextMonth, calendar: data.calendar)
        return "毎月\(FixedCostEditView.dayName(f.day)) · \(f.accountId.map { data.accountName($0) } ?? "現金など") · 次は \(Fmt.day(next))"
    }
}

/// 毎月の支払いの追加・編集
struct FixedCostEditView: View {
    @Environment(LedgerData.self) private var data
    @Environment(\.dismiss) private var dismiss
    @State private var cost: FixedCost
    @State private var amountText: String
    @State private var pickingCategory = false
    @State private var confirmDelete = false
    @State private var error: String?
    let isNew: Bool

    init(cost: FixedCost, isNew: Bool) {
        _cost = State(initialValue: cost)
        _amountText = State(initialValue: cost.amount == 0 ? "" : String(cost.amount))
        self.isNew = isNew
    }

    static func dayName(_ day: Int) -> String { day == 31 ? "月末" : "\(day)日" }

    var body: some View {
        Form {
            Section {
                TextField("名前（家賃など）", text: $cost.name)
                TextField("金額", text: $amountText).keyboardType(.numberPad)
                Picker("支払う日", selection: $cost.day) {
                    ForEach(1...31, id: \.self) { Text(Self.dayName($0)).tag($0) }
                }
                Picker("払う口座・カード", selection: $cost.accountId) {
                    Text("現金など").tag(UUID?.none)
                    ForEach(data.activeAccounts) { a in Text(a.name).tag(Optional(a.id)) }
                }
                Button { pickingCategory = true } label: {
                    LabeledContent("カテゴリ", value: data.categoryName(cost.categoryId))
                }
                .tint(.primary)
                TextField("メモ", text: $cost.memo, axis: .vertical)
            } footer: {
                Text(isNew ? "29 日や 30 日がない月は、月末に記録します。" : "変えた内容は、次に記録する分からです。もう記録した取引は変わりません。")
            }
            if isNew {
                Section {
                    Picker("いつから", selection: $cost.startMonth) {
                        Text("今月から").tag(data.currentMonth)
                        Text("来月から").tag(data.currentMonth.next)
                    }
                } footer: {
                    Text("「今月から」で、今月の支払う日をもう過ぎているときは、保存するとすぐに今月分を記録します。")
                }
            } else {
                Section {
                    Button("この支払いをやめる", role: .destructive) { confirmDelete = true }
                }
            }
            if let error { Text(error).foregroundStyle(.red) }
        }
        .navigationTitle(isNew ? "毎月の支払いを追加" : "毎月の支払い")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button("キャンセル") { dismiss() } }
            ToolbarItem(placement: .confirmationAction) { Button("保存") { Task { await save() } } }
        }
        .sheet(isPresented: $pickingCategory) {
            NavigationStack {
                CategoryPickerView(kind: .expense) { id in
                    cost.categoryId = id
                    pickingCategory = false
                }
                .toolbar { Button("キャンセル") { pickingCategory = false } }
            }
        }
        .confirmationDialog("この支払いをやめますか？", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("やめる", role: .destructive) { Task { await delete() } }
        } message: {
            Text("次から記録しなくなります。もう記録した取引は残ります。")
        }
    }

    private func save() async {
        guard let amount = AmountParser.parse(amountText) else {
            error = "金額を数字で入れてください"
            return
        }
        var f = cost
        f.amount = amount
        do {
            try await AppEnvironment.shared.updater.saveFixedCost(f)
            _ = try await AppEnvironment.shared.maintenance.recordFixedCosts()
            dismiss()
        } catch {
            self.error = error.localizedDescription
        }
    }

    private func delete() async {
        do {
            try await AppEnvironment.shared.updater.deleteFixedCost(id: cost.id)
            dismiss()
        } catch {
            self.error = error.localizedDescription
        }
    }
}
