import SwiftUI
import KakeiboCore

/// DD-UI-02 ホーム（UI-01）
///
/// 一番大事な「使えるお金」を大きく出し、今月の支出・使い道・口座・最近の取引を枠ごとに並べる（DD-UI-13）。
struct HomeView: View {
    @Environment(LedgerData.self) private var data
    @Environment(AppRouter.self) private var router

    var body: some View {
        ScrollView {
            VStack(spacing: 12) {
                EnvironmentWarning()
                if !data.banks.isEmpty || !data.cards.isEmpty {
                    availableCard
                }
                spendingCard
                breakdownCard
                attentionCard
                if !data.banks.isEmpty || !data.cards.isEmpty {
                    accountsCard
                }
                recentCard
            }
            .padding(.horizontal)
            .padding(.bottom, 24)
        }
        .background(Color(.systemGroupedBackground))
        .navigationTitle(Fmt.month(data.currentMonth))
        .toolbar {
            Button { router.open(.newTransaction) } label: { Image(systemName: "plus") }
                .accessibilityLabel("取引を追加")
        }
        .refreshable { await data.reload() }
    }

    // MARK: 使えるお金（FR-BAL-10, FR-BAL-16）

    private var availableCard: some View {
        let money = data.availableMoney
        let negative = money.available < 0
        return CardBox(gradient: negative ? Theme.heroGradientNegative : Theme.heroGradient) {
            HStack {
                Label("使えるお金", systemImage: "wallet.pass.fill")
                    .font(.subheadline.weight(.semibold))
                Spacer()
                if negative {
                    Text("足りません")
                        .font(.caption.bold())
                        .padding(.horizontal, 8).padding(.vertical, 2)
                        .background(.white.opacity(0.25), in: Capsule())
                }
            }
            Text(money.available.yen)
                .font(.system(size: 40, weight: .bold, design: .rounded))
                .monospacedDigit()
                .minimumScaleFactor(0.6)
                .lineLimit(1)
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 16) { bankTotal(money); cardTotal(money) }
                VStack(alignment: .leading, spacing: 4) { bankTotal(money); cardTotal(money) }
            }
            .font(.footnote.weight(.medium))
            if money.cards.total != 0 {
                Text("引落予定のうち 確定 \(money.cards.confirmed.yen) ／ 未確定 \(money.cards.unconfirmed.yen)")
                    .font(.caption)
                    .opacity(0.85)
            }
            NavigationLink { NetWorthView() } label: {
                HStack {
                    Label("資産の推移", systemImage: "chart.line.uptrend.xyaxis")
                    Spacer()
                    Image(systemName: "chevron.right").font(.footnote)
                }
                .padding(.horizontal, 12).padding(.vertical, 8)
                .background(.white.opacity(0.2), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            }
            .buttonStyle(.plain)
            .font(.subheadline.weight(.semibold))
        }
        .foregroundStyle(.white)
        .shadow(color: Color(red: 0.93, green: 0.27, blue: 0.47).opacity(0.3), radius: 10, y: 4)
        .accessibilityElement(children: .contain)
    }

    private func bankTotal(_ money: AvailableMoney) -> some View {
        Label("銀行 \(money.bankTotal.yen)", systemImage: "building.columns")
    }

    private func cardTotal(_ money: AvailableMoney) -> some View {
        Label("カードの引落予定 \(money.cards.total.yen)", systemImage: "creditcard")
    }

    // MARK: 今月の支出と予算（FR-SUM-01, FR-BUD-03, 04）

    private var spendingCard: some View {
        let month = data.currentMonth
        let summary = data.summary(month)
        let overall = data.budgetStatuses(month).first(where: \.isOverall)
        return CardBox {
            HStack(alignment: .firstTextBaseline) {
                CardTitle(text: "今月の支出", systemImage: "cart.fill", color: .blue)
                Spacer()
                if let o = overall {
                    Text("予算 \(o.budget.amount.yen)").font(.footnote).foregroundStyle(.secondary)
                }
            }
            Text(summary.expense.yen)
                .font(.system(.title, design: .rounded).weight(.bold))
                .monospacedDigit()
            if let o = overall {
                RateBar(rate: o.rate, color: Theme.budgetColor(o.rate), height: 10)
                HStack {
                    Text(o.remaining >= 0 ? "残り \(o.remaining.yen)" : "\((-o.remaining).yen) 超過")
                        .foregroundStyle(o.remaining >= 0 ? Color.secondary : Color.red)
                    Spacer()
                    if let daily = BudgetCalculator.dailyAllowance(amount: o.budget.amount, spent: o.spent, month: month,
                                                                   now: data.now, calendar: data.calendar) {
                        Text("1 日あたり \(daily.yen)").foregroundStyle(.secondary)
                    }
                }
                .font(.footnote)
            }
            HStack(spacing: 6) {
                Image(systemName: "arrow.down.circle.fill").foregroundStyle(Theme.income)
                Text("収入 \(summary.income.yen)").foregroundStyle(.secondary)
            }
            .font(.footnote)
        }
    }

    // MARK: 使い道（FR-SUM-03）

    @ViewBuilder private var breakdownCard: some View {
        let items = Array(data.summary(data.currentMonth).breakdown.prefix(5))
        if let top = items.first, top.amount > 0 {
            CardBox {
                CardTitle(text: "使い道", systemImage: "chart.bar.fill", color: .purple)
                ForEach(items, id: \.categoryId) { item in
                    let look = data.look(category: item.categoryId)
                    HStack(spacing: 10) {
                        IconBadge(look: look, size: 28)
                        Text(data.majorName(item.categoryId))
                            .lineLimit(1)
                            .frame(width: 88, alignment: .leading)
                        RateBar(rate: Double(item.amount) / Double(top.amount), color: look.color, height: 6)
                        Text(item.amount.yen)
                            .monospacedDigit()
                            .frame(minWidth: 76, alignment: .trailing)
                    }
                    .font(.subheadline)
                    .accessibilityElement(children: .combine)
                }
            }
        }
    }

    // MARK: 確認が必要

    @ViewBuilder private var attentionCard: some View {
        if !data.inbox.isEmpty || !data.needsInput.isEmpty {
            CardBox(tint: .orange) {
                CardTitle(text: "確認が必要", systemImage: "exclamationmark", color: .orange)
                if !data.inbox.isEmpty {
                    attentionRow("未解析のメール", count: data.inbox.count) { router.open(.inbox) }
                }
                if !data.needsInput.isEmpty {
                    attentionRow("金額・店名が未入力", count: data.needsInput.count) { router.open(.needsInput) }
                }
            }
        }
    }

    private func attentionRow(_ title: String, count: Int, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack {
                Text(title)
                Spacer()
                Text("\(count) 件").monospacedDigit().foregroundStyle(.secondary)
                Image(systemName: "chevron.right").font(.footnote).foregroundStyle(.tertiary)
            }
        }
        .buttonStyle(.plain)
    }

    // MARK: 口座ごと（FR-BAL-10, FR-BAL-16）

    private var accountsCard: some View {
        CardBox {
            CardTitle(text: "口座とカード", systemImage: "building.columns.fill", color: .green)
            ForEach(Array(data.banks.enumerated()), id: \.element.id) { i, a in
                accountRow(name: a.name, look: Look(icon: "building.columns.fill", color: Theme.accountColor(i, isCard: false)),
                           amount: data.balance(a))
            }
            ForEach(Array(data.cards.enumerated()), id: \.element.id) { i, c in
                NavigationLink { CardBillsView(cardId: c.id) } label: {
                    accountRow(name: c.name, look: Look(icon: "creditcard.fill", color: Theme.accountColor(i, isCard: true)),
                               amount: -data.scheduled(c).total, chevron: true)
                }
                .buttonStyle(.plain)
            }
        }
    }

    private func accountRow(name: String, look: Look, amount: Yen, chevron: Bool = false) -> some View {
        HStack(spacing: 10) {
            IconBadge(look: look, size: 28)
            Text(name).lineLimit(1)
            Spacer()
            Text(amount.yen)
                .monospacedDigit()
                .foregroundStyle(amount < 0 ? Color.secondary : Color.primary)
            if chevron {
                Image(systemName: "chevron.right").font(.footnote).foregroundStyle(.tertiary)
            }
        }
        .font(.subheadline)
    }

    // MARK: 最近の取引

    private var recentCard: some View {
        let recent: [LedgerTransaction] = Array(data.transactions.sorted { $0.createdAt > $1.createdAt }.prefix(5))
        return CardBox {
            CardTitle(text: "最近の取引", systemImage: "clock.fill", color: .teal)
            if recent.isEmpty {
                Text("まだ取引がありません。「その他 → 取込の設定」からショートカットを設定してください。")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            ForEach(recent) { t in
                Button { router.open(.transaction(t.id)) } label: { TransactionRow(t: t) }
                    .buttonStyle(.plain)
                if t.id != recent.last?.id { Divider().padding(.leading, 46) }
            }
        }
    }
}
