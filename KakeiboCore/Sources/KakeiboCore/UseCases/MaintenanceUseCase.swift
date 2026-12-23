import Foundation

/// DD-MNT-01 保守処理
public struct MaintenanceUseCase: Sendable {
    public let store: LedgerStore
    public let notifier: Notifier
    public let clock: Clock

    public init(store: LedgerStore, notifier: Notifier, clock: Clock) {
        self.store = store
        self.notifier = notifier
        self.clock = clock
    }

    /// 初期カテゴリの投入（DD-DAT-03）。カテゴリが 0 件のときだけ
    @discardableResult
    public func seedIfNeeded() async throws -> Bool {
        guard try await store.categories().isEmpty else { return false }
        var c = ChangeSet()
        c.upsertCategories = DefaultCategories.all
        try await store.commit(c)
        return true
    }

    /// 元メール本文の削除（DR-04）。消した件数を返す
    ///
    /// 記録しなかったメール（対象外・未解析で、まだ読み直し・処理をしていないもの）は、
    /// あとで「もう一度読む」ために期間を過ぎても本文を残す
    @discardableResult
    public func purgeRawBodies(retentionDays: Int) async throws -> Int {
        guard retentionDays > 0 else { return 0 }
        guard let limit = clock.calendar.date(byAdding: .day, value: -retentionDays, to: clock.now) else { return 0 }
        let targets = try await store.rawMailsWithBody(receivedBefore: limit)
            .filter { $0.result == .success || $0.isResolved }
        guard !targets.isEmpty else { return 0 }
        var c = ChangeSet()
        c.upsertRawMails = targets.map { var r = $0; r.body = nil; return r }
        try await store.commit(c)
        return targets.count
    }

    /// 毎月決まった支払いのうち、支払日が来たものを記録する（FR-FIX-01）。記録した件数を返す
    @discardableResult
    public func recordFixedCosts() async throws -> Int {
        let costs = try await store.fixedCosts()
        guard !costs.isEmpty else { return 0 }
        let accounts = try await store.accounts()
        var c = ChangeSet()
        for cost in costs {
            let r = FixedCostScheduler.due(cost, accounts: accounts, now: clock.now, calendar: clock.calendar)
            guard !r.transactions.isEmpty else { continue }
            c.upsertTransactions += r.transactions
            c.upsertFixedCosts.append(r.updated)
        }
        guard !c.isEmpty else { return 0 }
        // 取引と「記録が済んだ月」を 1 回で保存する。片方だけ残ることはない
        try await store.commit(c)
        return c.upsertTransactions.count
    }

    /// 書き出しのリマインダー（FR-BAK-04）。予約した日時を返す
    @discardableResult
    public func rescheduleBackupReminder(settings: CoreSettings, lastExportAt: Date?, firstLaunchAt: Date) async -> Date? {
        guard settings.backupReminderEnabled else {
            await notifier.scheduleBackupReminder(at: nil)
            return nil
        }
        let base = lastExportAt ?? firstLaunchAt
        var at = clock.calendar.date(byAdding: .day, value: settings.backupReminderIntervalDays, to: base) ?? base
        if at <= clock.now { at = clock.now.addingTimeInterval(3600) }
        await notifier.scheduleBackupReminder(at: at)
        return at
    }

    /// 締め日のないカードに発信元の初期値を入れる（FR-BAL-12）。直した件数を返す
    @discardableResult
    public func fillCardBillingDefaults(issuers: [Issuer]) async throws -> Int {
        let targets = try await store.accounts().compactMap { a -> Account? in
            guard a.kind == .card, a.billing == nil, let key = a.issuerKey,
                  let billing = issuers.first(where: { $0.key == key })?.defaultBilling else { return nil }
            var c = a
            c.billing = billing
            return c
        }
        guard !targets.isEmpty else { return 0 }
        var c = ChangeSet()
        c.upsertAccounts = targets
        try await store.commit(c)
        return targets.count
    }

    /// 消す範囲（FR-BAK-05）
    public enum ResetScope: Sendable {
        /// 取引・取込ログ・基準点・予算通知の記録を消し、口座・カテゴリ・タグ・予算・店名のルール・毎月の支払いは残す
        case transactions
        /// すべて消して初期カテゴリだけにする
        case everything
    }

    /// データを消す（FR-BAK-05）
    public func reset(_ scope: ResetScope) async throws {
        let now = clock.now
        switch scope {
        case .transactions:
            let s = try await store.snapshot(exportedAt: now)
            try await store.replaceAll(BackupSnapshot(exportedAt: now, accounts: s.accounts, categories: s.categories,
                                                      tags: s.tags, budgets: s.budgets, merchantRules: s.merchantRules,
                                                      // 記録済みの月はそのまま。消した月の分がまた作られないようにする
                                                      fixedCosts: s.fixedCosts))
        case .everything:
            try await store.replaceAll(BackupSnapshot(exportedAt: now))
            try await seedIfNeeded()
        }
    }
}
