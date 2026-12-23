import Foundation
import SwiftData
import KakeiboCore

extension Notification.Name {
    /// 保存したあとに出す。画面はこれを受けて読み直す
    static let ledgerDidChange = Notification.Name("kakeibo.ledgerDidChange")
}

/// DD-DAT-02 SwiftData による保存ポートの実装（C-12）
@ModelActor
actor SwiftDataLedgerStore: LedgerStore {

    // MARK: 読み出し

    func rawMailExists(contentHash: String) async throws -> Bool {
        let hash = contentHash
        var d = FetchDescriptor<RawMailEntity>(predicate: #Predicate { $0.contentHash == hash })
        d.fetchLimit = 1
        return try modelContext.fetchCount(d) > 0
    }

    func rawMail(id: UUID) async throws -> RawMail? {
        try rawMailEntity(id)?.domain
    }

    func rawMails(inboxOnly: Bool) async throws -> [RawMail] {
        let d = FetchDescriptor<RawMailEntity>(sortBy: [SortDescriptor(\.receivedAt, order: .reverse)])
        return try modelContext.fetch(d).map(\.domain).filter { !inboxOnly || $0.isInInbox }
    }

    func rawMailsWithBody(receivedBefore: Date) async throws -> [RawMail] {
        let limit = receivedBefore
        let d = FetchDescriptor<RawMailEntity>(predicate: #Predicate { $0.receivedAt < limit && $0.body != nil })
        return try modelContext.fetch(d).map(\.domain)
    }

    func accounts() async throws -> [Account] {
        try modelContext.fetch(FetchDescriptor<AccountEntity>()).map(\.domain)
            .sorted { ($0.sortOrder, $0.name) < ($1.sortOrder, $1.name) }
    }

    func categories() async throws -> [KakeiboCore.Category] {
        try modelContext.fetch(FetchDescriptor<CategoryEntity>()).map(\.domain).sorted { $0.sortOrder < $1.sortOrder }
    }

    func tags() async throws -> [Tag] {
        try modelContext.fetch(FetchDescriptor<TagEntity>()).map(\.domain).sorted { $0.name < $1.name }
    }

    func transaction(id: UUID) async throws -> Transaction? {
        try transactionEntity(id)?.domain
    }

    /// 絞り込みはできるだけ保存先で行い、ドメイン型に変える件数を減らす（NFR-04）。
    /// 保存先で絞れない条件は `matches` で仕上げる
    func transactions(_ query: TransactionQuery) async throws -> [Transaction] {
        let from = query.occurredFrom ?? .distantPast
        let to = query.occurredTo ?? .distantFuture
        let eff = query.effectiveAfter ?? .distantPast
        let predicate: Predicate<TransactionEntity>
        if query.needsInput == true {
            predicate = #Predicate {
                $0.occurredAt >= from && $0.occurredAt < to && $0.effectiveAt > eff
                    && ($0.amountNeedsInput || $0.merchantNeedsInput)
            }
        } else if let ids = query.accountIds, ids.count == 1, let one = ids.first {
            let id: UUID? = one
            predicate = #Predicate {
                $0.occurredAt >= from && $0.occurredAt < to && $0.effectiveAt > eff
                    && ($0.accountId == id || $0.transferAccountId == id)
            }
        } else if let statuses = query.statuses {
            let raw = statuses.map(\.rawValue)
            predicate = #Predicate {
                $0.occurredAt >= from && $0.occurredAt < to && $0.effectiveAt > eff && raw.contains($0.status)
            }
        } else {
            predicate = #Predicate { $0.occurredAt >= from && $0.occurredAt < to && $0.effectiveAt > eff }
        }
        let d = FetchDescriptor<TransactionEntity>(
            predicate: predicate, sortBy: [SortDescriptor(\.occurredAt), SortDescriptor(\.createdAt)])
        return try modelContext.fetch(d).map(\.domain).filter(query.matches)
    }

    func anchors(accountId: UUID) async throws -> [BalanceAnchor] {
        let id = accountId
        let d = FetchDescriptor<BalanceAnchorEntity>(predicate: #Predicate { $0.accountId == id },
                                                     sortBy: [SortDescriptor(\.at)])
        return try modelContext.fetch(d).map(\.domain)
    }

    func budgets() async throws -> [Budget] {
        try modelContext.fetch(FetchDescriptor<BudgetEntity>()).map(\.domain)
    }

    func alertLogs(month: YearMonth) async throws -> [BudgetAlertLog] {
        let m = month.description
        let d = FetchDescriptor<BudgetAlertLogEntity>(predicate: #Predicate { $0.month == m })
        return try modelContext.fetch(d).compactMap(\.domain)
    }

    func merchantRules() async throws -> [MerchantRule] {
        try modelContext.fetch(FetchDescriptor<MerchantRuleEntity>()).map(\.domain)
            .sorted { ($0.pattern, $0.id.uuidString) < ($1.pattern, $1.id.uuidString) }
    }

    func fixedCosts() async throws -> [FixedCost] {
        try modelContext.fetch(FetchDescriptor<FixedCostEntity>()).compactMap(\.domain)
            .sorted { ($0.day, $0.name, $0.id.uuidString) < ($1.day, $1.name, $1.id.uuidString) }
    }

    func snapshot(exportedAt: Date) async throws -> BackupSnapshot {
        BackupSnapshot(
            exportedAt: exportedAt,
            accounts: try await accounts(),
            categories: try await categories(),
            tags: try await tags(),
            transactions: try await transactions(.all),
            budgets: try await budgets(),
            budgetAlertLogs: try modelContext.fetch(FetchDescriptor<BudgetAlertLogEntity>()).compactMap(\.domain),
            balanceAnchors: try modelContext.fetch(FetchDescriptor<BalanceAnchorEntity>(sortBy: [SortDescriptor(\.at)])).map(\.domain),
            rawMails: try modelContext.fetch(FetchDescriptor<RawMailEntity>(sortBy: [SortDescriptor(\.receivedAt)])).map(\.domain),
            merchantRules: try await merchantRules(),
            fixedCosts: try await fixedCosts())
    }

    // MARK: 書き込み

    func commit(_ changes: ChangeSet) async throws {
        guard !changes.isEmpty else { return }
        do {
            for a in changes.upsertAccounts {
                if let e = try accountEntity(a.id) { e.update(a) } else { modelContext.insert(AccountEntity(a)) }
            }
            for c in changes.upsertCategories {
                if let e = try categoryEntity(c.id) { e.update(c) } else { modelContext.insert(CategoryEntity(c)) }
            }
            for t in changes.upsertTags {
                if let e = try tagEntity(t.id) { e.update(t) } else { modelContext.insert(TagEntity(t)) }
            }
            for id in changes.deleteTagIds {
                if let e = try tagEntity(id) { modelContext.delete(e) }
            }
            for t in changes.upsertTransactions {
                if let e = try transactionEntity(t.id) { e.update(t) } else { modelContext.insert(TransactionEntity(t)) }
            }
            for id in changes.deleteTransactionIds {
                if let e = try transactionEntity(id) { modelContext.delete(e) }
            }
            for r in changes.upsertRawMails {
                if let e = try rawMailEntity(r.id) { e.update(r) } else { modelContext.insert(RawMailEntity(r)) }
            }
            for b in changes.upsertBudgets {
                if let e = try budgetEntity(b.id) { e.update(b) } else { modelContext.insert(BudgetEntity(b)) }
            }
            for id in changes.deleteBudgetIds {
                if let e = try budgetEntity(id) { modelContext.delete(e) }
            }
            for a in changes.insertAnchors { modelContext.insert(BalanceAnchorEntity(a)) }
            for id in changes.deleteAnchorIds {
                let target = id
                for e in try modelContext.fetch(FetchDescriptor<BalanceAnchorEntity>(predicate: #Predicate { $0.id == target })) {
                    modelContext.delete(e)
                }
            }
            for l in changes.insertAlertLogs { modelContext.insert(BudgetAlertLogEntity(l)) }
            for r in changes.upsertMerchantRules {
                if let e = try merchantRuleEntity(r.id) { e.update(r) } else { modelContext.insert(MerchantRuleEntity(r)) }
            }
            for id in changes.deleteMerchantRuleIds {
                if let e = try merchantRuleEntity(id) { modelContext.delete(e) }
            }
            for f in changes.upsertFixedCosts {
                if let e = try fixedCostEntity(f.id) { e.update(f) } else { modelContext.insert(FixedCostEntity(f)) }
            }
            for id in changes.deleteFixedCostIds {
                if let e = try fixedCostEntity(id) { modelContext.delete(e) }
            }
            try modelContext.save()
        } catch {
            modelContext.rollback()
            throw error
        }
        await Self.postChange()
    }

    func replaceAll(_ snapshot: BackupSnapshot) async throws {
        do {
            try modelContext.delete(model: AccountEntity.self)
            try modelContext.delete(model: CategoryEntity.self)
            try modelContext.delete(model: TagEntity.self)
            try modelContext.delete(model: TransactionEntity.self)
            try modelContext.delete(model: BudgetEntity.self)
            try modelContext.delete(model: BudgetAlertLogEntity.self)
            try modelContext.delete(model: BalanceAnchorEntity.self)
            try modelContext.delete(model: RawMailEntity.self)
            try modelContext.delete(model: MerchantRuleEntity.self)
            try modelContext.delete(model: FixedCostEntity.self)
            snapshot.accounts.forEach { modelContext.insert(AccountEntity($0)) }
            snapshot.categories.forEach { modelContext.insert(CategoryEntity($0)) }
            snapshot.tags.forEach { modelContext.insert(TagEntity($0)) }
            snapshot.transactions.forEach { modelContext.insert(TransactionEntity($0)) }
            snapshot.budgets.forEach { modelContext.insert(BudgetEntity($0)) }
            snapshot.budgetAlertLogs.forEach { modelContext.insert(BudgetAlertLogEntity($0)) }
            snapshot.balanceAnchors.forEach { modelContext.insert(BalanceAnchorEntity($0)) }
            snapshot.rawMails.forEach { modelContext.insert(RawMailEntity($0)) }
            snapshot.merchantRules.forEach { modelContext.insert(MerchantRuleEntity($0)) }
            snapshot.fixedCosts.forEach { modelContext.insert(FixedCostEntity($0)) }
            try modelContext.save()
        } catch {
            modelContext.rollback()
            throw error
        }
        await Self.postChange()
    }

    // MARK: ID で 1 件

    private func accountEntity(_ id: UUID) throws -> AccountEntity? {
        try modelContext.fetch(FetchDescriptor<AccountEntity>(predicate: #Predicate { $0.id == id })).first
    }

    private func categoryEntity(_ id: UUID) throws -> CategoryEntity? {
        try modelContext.fetch(FetchDescriptor<CategoryEntity>(predicate: #Predicate { $0.id == id })).first
    }

    private func tagEntity(_ id: UUID) throws -> TagEntity? {
        try modelContext.fetch(FetchDescriptor<TagEntity>(predicate: #Predicate { $0.id == id })).first
    }

    private func transactionEntity(_ id: UUID) throws -> TransactionEntity? {
        try modelContext.fetch(FetchDescriptor<TransactionEntity>(predicate: #Predicate { $0.id == id })).first
    }

    private func rawMailEntity(_ id: UUID) throws -> RawMailEntity? {
        try modelContext.fetch(FetchDescriptor<RawMailEntity>(predicate: #Predicate { $0.id == id })).first
    }

    private func merchantRuleEntity(_ id: UUID) throws -> MerchantRuleEntity? {
        try modelContext.fetch(FetchDescriptor<MerchantRuleEntity>(predicate: #Predicate { $0.id == id })).first
    }

    private func fixedCostEntity(_ id: UUID) throws -> FixedCostEntity? {
        try modelContext.fetch(FetchDescriptor<FixedCostEntity>(predicate: #Predicate { $0.id == id })).first
    }

    private func budgetEntity(_ id: UUID) throws -> BudgetEntity? {
        try modelContext.fetch(FetchDescriptor<BudgetEntity>(predicate: #Predicate { $0.id == id })).first
    }

    @MainActor
    private static func postChange() {
        NotificationCenter.default.post(name: .ledgerDidChange, object: nil)
    }
}

/// DD-APP-02 ストアの場所と保護レベル（NFR-02）
enum StoreLocation {
    static func makeContainer(inMemory: Bool = false) throws -> ModelContainer {
        let schema = Schema(versionedSchema: KakeiboSchemaV3.self)
        let config: ModelConfiguration
        if inMemory {
            config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)
        } else {
            let dir = URL.applicationSupportDirectory.appending(path: "Kakeibo", directoryHint: .isDirectory)
            let fm = FileManager.default
            if !fm.fileExists(atPath: dir.path) {
                try fm.createDirectory(at: dir, withIntermediateDirectories: true,
                                       attributes: [.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication])
            }
            try? fm.setAttributes([.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication], ofItemAtPath: dir.path)
            config = ModelConfiguration(schema: schema, url: dir.appending(path: "Kakeibo.store"))
        }
        return try ModelContainer(for: schema, migrationPlan: KakeiboMigrationPlan.self, configurations: config)
    }

    /// 指定した場所のストアを、最新の版に移行して開く（移行の試験に使う）
    static func makeContainer(url: URL) throws -> ModelContainer {
        let schema = Schema(versionedSchema: KakeiboSchemaV3.self)
        let config = ModelConfiguration(schema: schema, url: url)
        return try ModelContainer(for: schema, migrationPlan: KakeiboMigrationPlan.self, configurations: config)
    }
}
