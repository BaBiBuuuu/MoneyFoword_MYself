import SwiftUI
import KakeiboCore

/// DD-UI-01 5 つのタブと、通知などから開くシート
struct RootTabView: View {
    @Environment(AppRouter.self) private var router

    var body: some View {
        @Bindable var router = router
        TabView(selection: $router.tab) {
            NavigationStack { HomeView() }
                .tabItem { Label("ホーム", systemImage: "house") }
                .tag(Tab.home)
            NavigationStack { LedgerView() }
                .tabItem { Label("家計簿", systemImage: "list.bullet.rectangle") }
                .tag(Tab.ledger)
            NavigationStack { BudgetView() }
                .tabItem { Label("予算", systemImage: "chart.pie") }
                .tag(Tab.budget)
            NavigationStack { AccountsView() }
                .tabItem { Label("口座", systemImage: "building.columns") }
                .tag(Tab.accounts)
            NavigationStack { MoreView() }
                .tabItem { Label("その他", systemImage: "ellipsis.circle") }
                .tag(Tab.more)
        }
        .sheet(item: $router.sheet) { route in
            NavigationStack { RouteView(route: route) }
        }
        .tint(Theme.brand)
    }
}

/// シートの中身
struct RouteView: View {
    let route: Route

    var body: some View {
        switch route {
        case .transaction(let id):
            TransactionLoader(id: id)
        case .categoryPicker(let id):
            CategoryPickerSheet(transactionId: id)
        case .newTransaction:
            TransactionEditView(draft: TransactionDraft(date: Date(), amount: 0, type: .cardSpend), original: nil)
        case .inbox:
            InboxView()
        case .needsInput:
            NeedsInputListView()
        case .backup:
            BackupView()
        case .budget:
            BudgetView()
        }
    }
}

/// 取込の直後でも開けるよう、保存先から 1 件読む
struct TransactionLoader: View {
    let id: UUID
    @State private var loaded: LedgerTransaction??

    var body: some View {
        Group {
            switch loaded {
            case .none:
                ProgressView()
            case .some(.none):
                ContentUnavailableView("取引が見つかりません", systemImage: "questionmark.circle")
            case .some(.some(let t)):
                TransactionEditView(draft: TransactionDraft(t), original: t)
            }
        }
        .task { loaded = .some(try? await AppEnvironment.shared.store.transaction(id: id)) }
    }
}

/// 警告の帯（テンプレートやストアを読めなかったとき）
struct EnvironmentWarning: View {
    var body: some View {
        let env = AppEnvironment.shared
        if let message = env.storeError ?? env.catalogError.map({ "テンプレートを読めません。取込はすべて未解析になります。\n" + $0 }) {
            Label(message, systemImage: "exclamationmark.triangle.fill")
                .font(.footnote)
                .foregroundStyle(.orange)
        }
    }
}

/// 取引 1 行
struct TransactionRow: View {
    @Environment(LedgerData.self) private var data
    let t: LedgerTransaction

    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            IconBadge(look: data.look(transaction: t))
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(title).lineLimit(1)
                    badge
                }
                Text(subtitle).font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer()
            Text(amountText)
                .monospacedDigit()
                .foregroundStyle(amountColor)
                .strikethrough(t.excluded)
        }
        .contentShape(Rectangle())
    }

    private var title: String {
        if !t.merchant.isEmpty { return t.merchant }
        return t.merchantNeedsInput ? "（店名を入力）" : t.type.displayName
    }

    private var subtitle: String {
        var parts = [data.categoryName(t.categoryId), data.accountName(t.accountId)]
        if let to = t.transferAccountId { parts.append("→ " + data.accountName(to)) }
        parts += data.tagNames(t.tagIds).map { "#" + $0 }
        return parts.joined(separator: " · ")
    }

    private var amountText: String {
        if t.amountNeedsInput { return "金額未入力" }
        let sign = t.type.isIncome ? "+" : (t.type.isExpense ? "-" : "")
        return sign + t.amount.yen
    }

    private var amountColor: Color {
        if t.amountNeedsInput { return .orange }
        if t.type.isIncome { return .green }
        if t.type.isExpense { return .primary }
        return .secondary
    }

    @ViewBuilder private var badge: some View {
        let s = data.status(t)
        if s != .confirmed {
            Text(s.displayName)
                .font(.caption2.bold())
                .padding(.horizontal, 5)
                .padding(.vertical, 1)
                .background(s == .failed ? Color.red.opacity(0.2) : Color.gray.opacity(0.2), in: Capsule())
        }
        if t.needsInput {
            Image(systemName: "exclamationmark.circle.fill").foregroundStyle(.orange).font(.caption)
        }
    }
}
