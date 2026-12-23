import Foundation

/// メモリ上の LedgerStore。単体試験と「サンプルで試す」（FR-IMP-17）に使う
public actor InMemoryLedgerStore: LedgerStore {
    public private(set) var accountsById: [UUID: Account] = [:]
    public private(set) var categoriesById: [UUID: Category] = [:]
    public private(set) var tagsById: [UUID: Tag] = [:]
    public private(set) var transactionsById: [UUID: Transaction] = [:]
    public private(set) var rawMailsById: [UUID: RawMail] = [:]
    public private(set) var budgetsById: [UUID: Budget] = [:]
    public private(set) var anchorsById: [UUID: BalanceAnchor] = [:]
    public private(set) var alertLogs: [BudgetAlertLog] = []
    public private(set) var merchantRulesById: [UUID: MerchantRule] = [:]
    public private(set) var fixedCostsById: [UUID: FixedCost] = [:]
    /// 試験用: true にすると commit が失敗する
    public var failNextCommit = false
    public private(set) var commitCount = 0

    public init(categories: [Category] = DefaultCategories.all, accounts: [Account] = []) {
        for c in categories { categoriesById[c.id] = c }
        for a in accounts { accountsById[a.id] = a }
    }

    public struct InjectedFailure: Error {}

    public func setFailNextCommit(_ value: Bool) { failNextCommit = value }

    public func rawMailExists(contentHash: String) async throws -> Bool {
        rawMailsById.values.contains { $0.contentHash == contentHash }
    }

    public func rawMail(id: UUID) async throws -> RawMail? { rawMailsById[id] }

    public func rawMails(inboxOnly: Bool) async throws -> [RawMail] {
        rawMailsById.values.filter { !inboxOnly || $0.isInInbox }.sorted { $0.receivedAt > $1.receivedAt }
    }

    public func rawMailsWithBody(receivedBefore: Date) async throws -> [RawMail] {
        rawMailsById.values.filter { $0.body != nil && $0.receivedAt < receivedBefore }
    }

    public func accounts() async throws -> [Account] {
        accountsById.values.sorted { ($0.sortOrder, $0.name) < ($1.sortOrder, $1.name) }
    }

    public func categories() async throws -> [Category] {
        categoriesById.values.sorted { $0.sortOrder < $1.sortOrder }
    }

    public func tags() async throws -> [Tag] {
        tagsById.values.sorted { $0.name < $1.name }
    }

    public func transaction(id: UUID) async throws -> Transaction? { transactionsById[id] }

    public func transactions(_ query: TransactionQuery) async throws -> [Transaction] {
        transactionsById.values.filter { query.matches($0) }.sorted { ($0.occurredAt, $0.createdAt) < ($1.occurredAt, $1.createdAt) }
    }

    public func anchors(accountId: UUID) async throws -> [BalanceAnchor] {
        anchorsById.values.filter { $0.accountId == accountId }.sorted { $0.at < $1.at }
    }

    public func budgets() async throws -> [Budget] { Array(budgetsById.values) }

    public func alertLogs(month: YearMonth) async throws -> [BudgetAlertLog] {
        alertLogs.filter { $0.month == month }
    }

    public func merchantRules() async throws -> [MerchantRule] {
        merchantRulesById.values.sorted { ($0.pattern, $0.id.uuidString) < ($1.pattern, $1.id.uuidString) }
    }

    public func fixedCosts() async throws -> [FixedCost] {
        fixedCostsById.values.sorted { ($0.day, $0.name, $0.id.uuidString) < ($1.day, $1.name, $1.id.uuidString) }
    }

    public func snapshot(exportedAt: Date) async throws -> BackupSnapshot {
        BackupSnapshot(
            exportedAt: exportedAt,
            accounts: try await accounts(),
            categories: try await categories(),
            tags: try await tags(),
            transactions: try await transactions(.all),
            budgets: budgetsById.values.sorted { $0.id.uuidString < $1.id.uuidString },
            budgetAlertLogs: alertLogs,
            balanceAnchors: anchorsById.values.sorted { $0.at < $1.at },
            rawMails: rawMailsById.values.sorted { $0.receivedAt < $1.receivedAt },
            merchantRules: try await merchantRules(),
            fixedCosts: try await fixedCosts())
    }

    public func commit(_ changes: ChangeSet) async throws {
        if failNextCommit {
            failNextCommit = false
            throw InjectedFailure()
        }
        commitCount += 1
        for a in changes.upsertAccounts { accountsById[a.id] = a }
        for c in changes.upsertCategories { categoriesById[c.id] = c }
        for t in changes.upsertTransactions { transactionsById[t.id] = t }
        for id in changes.deleteTransactionIds { transactionsById[id] = nil }
        for r in changes.upsertRawMails { rawMailsById[r.id] = r }
        for t in changes.upsertTags { tagsById[t.id] = t }
        for id in changes.deleteTagIds { tagsById[id] = nil }
        for b in changes.upsertBudgets { budgetsById[b.id] = b }
        for id in changes.deleteBudgetIds { budgetsById[id] = nil }
        for a in changes.insertAnchors { anchorsById[a.id] = a }
        for id in changes.deleteAnchorIds { anchorsById[id] = nil }
        alertLogs.append(contentsOf: changes.insertAlertLogs)
        for r in changes.upsertMerchantRules { merchantRulesById[r.id] = r }
        for id in changes.deleteMerchantRuleIds { merchantRulesById[id] = nil }
        for f in changes.upsertFixedCosts { fixedCostsById[f.id] = f }
        for id in changes.deleteFixedCostIds { fixedCostsById[id] = nil }
    }

    public func replaceAll(_ snapshot: BackupSnapshot) async throws {
        accountsById = Dictionary(uniqueKeysWithValues: snapshot.accounts.map { ($0.id, $0) })
        categoriesById = Dictionary(uniqueKeysWithValues: snapshot.categories.map { ($0.id, $0) })
        tagsById = Dictionary(uniqueKeysWithValues: snapshot.tags.map { ($0.id, $0) })
        transactionsById = Dictionary(uniqueKeysWithValues: snapshot.transactions.map { ($0.id, $0) })
        rawMailsById = Dictionary(uniqueKeysWithValues: snapshot.rawMails.map { ($0.id, $0) })
        budgetsById = Dictionary(uniqueKeysWithValues: snapshot.budgets.map { ($0.id, $0) })
        anchorsById = Dictionary(uniqueKeysWithValues: snapshot.balanceAnchors.map { ($0.id, $0) })
        alertLogs = snapshot.budgetAlertLogs
        merchantRulesById = Dictionary(uniqueKeysWithValues: snapshot.merchantRules.map { ($0.id, $0) })
        fixedCostsById = Dictionary(uniqueKeysWithValues: snapshot.fixedCosts.map { ($0.id, $0) })
    }
}
