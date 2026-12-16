import SwiftUI
import KakeiboCore

/// DD-UI-04 予算（UI-03）
struct BudgetView: View {
    @Environment(LedgerData.self) private var data
    @State private var editing = false

    var body: some View {
        let month = data.currentMonth
        let statuses = data.budgetStatuses(month)
        List {
            if statuses.isEmpty {
                ContentUnavailableView("予算がありません", systemImage: "chart.pie",
                                       description: Text("右上の「編集」から全体や大項目の予算を決めてください。"))
            }
            ForEach(statuses, id: \.budget.id) { s in
                let look = s.isOverall ? Look(icon: "yensign.circle", color: Theme.money) : data.look(category: s.budget.categoryId)
                Section {
                    HStack(spacing: 12) {
                        IconBadge(look: look)
                        VStack(alignment: .leading, spacing: 6) {
                            HStack(alignment: .firstTextBaseline) {
                                Text(s.spent.yen).font(.title3.weight(.semibold)).monospacedDigit()
                                Text("/ \(s.budget.amount.yen)").font(.footnote).foregroundStyle(.secondary)
                                Spacer()
                                Text("\(Int((s.rate * 100).rounded()))%")
                                    .font(.footnote.monospacedDigit())
                                    .foregroundStyle(s.rate >= 1 ? Color.red : Color.secondary)
                            }
                            RateBar(rate: s.rate, color: Theme.budgetColor(s.rate), height: 10)
                        }
                    }
                    .padding(.vertical, 4)
                    .accessibilityElement(children: .combine)
                    LabeledContent("残り", value: s.remaining.yen)
                    if let daily = BudgetCalculator.dailyAllowance(amount: s.budget.amount, spent: s.spent, month: month,
                                                                   now: data.now, calendar: data.calendar) {
                        LabeledContent("1 日あたり", value: daily.yen)
                    }
                    if s.budget.month != nil {
                        Text("この月だけの予算").font(.caption).foregroundStyle(.secondary)
                    }
                } header: {
                    Text(s.isOverall ? "全体" : data.categoryName(s.budget.categoryId))
                }
            }
        }
        .navigationTitle("予算 \(Fmt.month(month))")
        .toolbar { Button("編集") { editing = true } }
        .sheet(isPresented: $editing) {
            NavigationStack { BudgetEditView(month: month) }
        }
    }
}

/// 予算の編集（FR-BUD-01, 02）
struct BudgetEditView: View {
    @Environment(LedgerData.self) private var data
    @Environment(\.dismiss) private var dismiss
    let month: YearMonth
    @State private var onlyThisMonth = false
    @State private var amounts: [String: String] = [:]
    @State private var error: String?

    private static let overallKey = "overall"

    var body: some View {
        Form {
            Picker("対象", selection: $onlyThisMonth) {
                Text("毎月").tag(false)
                Text("\(Fmt.month(month))だけ").tag(true)
            }
            .pickerStyle(.segmented)
            .onChange(of: onlyThisMonth) { _, _ in load() }
            Section(footer: Text("空欄にするとその予算を消します。")) {
                row("全体", key: Self.overallKey)
                ForEach(data.majors.filter { $0.kind == .expense }) { c in
                    row(c.name, key: c.id.uuidString)
                }
            }
            if let error { Text(error).foregroundStyle(.red) }
        }
        .navigationTitle("予算の編集")
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button("キャンセル") { dismiss() } }
            ToolbarItem(placement: .confirmationAction) { Button("保存") { Task { await save() } } }
        }
        .onAppear(perform: load)
    }

    private func row(_ title: String, key: String) -> some View {
        HStack {
            Text(title)
            TextField("0", text: Binding(get: { amounts[key] ?? "" }, set: { amounts[key] = $0 }))
                .keyboardType(.numberPad)
                .multilineTextAlignment(.trailing)
        }
    }

    private var targetMonth: YearMonth? { onlyThisMonth ? month : nil }

    private func existing(_ key: String) -> Budget? {
        let categoryId = key == Self.overallKey ? nil : UUID(uuidString: key)
        return data.budgets.first { $0.month == targetMonth && $0.categoryId == categoryId }
    }

    private func load() {
        var a: [String: String] = [:]
        for key in [Self.overallKey] + data.majors.map(\.id.uuidString) {
            if let b = existing(key) { a[key] = String(b.amount) }
        }
        amounts = a
    }

    private func save() async {
        let updater = AppEnvironment.shared.updater
        do {
            for key in [Self.overallKey] + data.majors.filter({ $0.kind == .expense }).map(\.id.uuidString) {
                let text = amounts[key]?.trimmingCharacters(in: .whitespaces) ?? ""
                let old = existing(key)
                if text.isEmpty {
                    if let old { try await updater.deleteBudget(id: old.id) }
                    continue
                }
                guard let value = AmountParser.parse(text), value >= 0 else {
                    error = "金額を数字で入れてください"
                    return
                }
                var b = old ?? Budget(month: targetMonth, categoryId: key == Self.overallKey ? nil : UUID(uuidString: key), amount: value)
                b.amount = value
                try await updater.saveBudget(b)
            }
            dismiss()
        } catch {
            self.error = "保存できませんでした: \(error.localizedDescription)"
        }
    }
}
