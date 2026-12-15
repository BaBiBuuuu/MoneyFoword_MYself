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
    @discardableResult
    public func purgeRawBodies(retentionDays: Int) async throws -> Int {
        guard retentionDays > 0 else { return 0 }
        guard let limit = clock.calendar.date(byAdding: .day, value: -retentionDays, to: clock.now) else { return 0 }
        let targets = try await store.rawMailsWithBody(receivedBefore: limit)
        guard !targets.isEmpty else { return 0 }
        var c = ChangeSet()
        c.upsertRawMails = targets.map { var r = $0; r.body = nil; return r }
        try await store.commit(c)
        return targets.count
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
}
