import Foundation

// MARK: - DD-PRT-01 保存ポート

/// 取引の絞り込み条件。nil の条件は絞り込まない
public struct TransactionQuery: Sendable, Equatable {
    /// occurredAt >= occurredFrom
    public var occurredFrom: Date?
    /// occurredAt < occurredTo
    public var occurredTo: Date?
    /// effectiveAt > effectiveAfter
    public var effectiveAfter: Date?
    /// accountId か transferAccountId がどれかに一致
    public var accountIds: Set<UUID>?
    public var types: Set<TransactionType>?
    public var statuses: Set<TransactionStatus>?
    public var templateIds: Set<String>?
    /// true: 要入力のものだけ、false: 要入力でないものだけ
    public var needsInput: Bool?

    public init(occurredFrom: Date? = nil, occurredTo: Date? = nil, effectiveAfter: Date? = nil,
                accountIds: Set<UUID>? = nil, types: Set<TransactionType>? = nil,
                statuses: Set<TransactionStatus>? = nil, templateIds: Set<String>? = nil,
                needsInput: Bool? = nil) {
        self.occurredFrom = occurredFrom
        self.occurredTo = occurredTo
        self.effectiveAfter = effectiveAfter
        self.accountIds = accountIds
        self.types = types
        self.statuses = statuses
        self.templateIds = templateIds
        self.needsInput = needsInput
    }

    public static let all = TransactionQuery()

    public func matches(_ t: Transaction) -> Bool {
        if let f = occurredFrom, t.occurredAt < f { return false }
        if let to = occurredTo, t.occurredAt >= to { return false }
        if let e = effectiveAfter, t.effectiveAt <= e { return false }
        if let ids = accountIds {
            let hit = (t.accountId.map { ids.contains($0) } ?? false)
                || (t.transferAccountId.map { ids.contains($0) } ?? false)
            if !hit { return false }
        }
        if let types, !types.contains(t.type) { return false }
        if let statuses, !statuses.contains(t.status) { return false }
        if let templateIds {
            guard let tid = t.templateId, templateIds.contains(tid) else { return false }
        }
        if let n = needsInput, t.needsInput != n { return false }
        return true
    }
}

/// 1 回の保存で反映する変更のまとまり（AD-08）
public struct ChangeSet: Sendable, Equatable {
    public var upsertAccounts: [Account] = []
    public var upsertCategories: [Category] = []
    public var upsertTransactions: [Transaction] = []
    public var deleteTransactionIds: [UUID] = []
    public var upsertRawMails: [RawMail] = []
    public var upsertTags: [Tag] = []
    public var deleteTagIds: [UUID] = []
    public var upsertBudgets: [Budget] = []
    public var deleteBudgetIds: [UUID] = []
    public var insertAnchors: [BalanceAnchor] = []
    public var deleteAnchorIds: [UUID] = []
    public var insertAlertLogs: [BudgetAlertLog] = []
    public var upsertMerchantRules: [MerchantRule] = []
    public var deleteMerchantRuleIds: [UUID] = []
    public var upsertFixedCosts: [FixedCost] = []
    public var deleteFixedCostIds: [UUID] = []

    public init() {}

    public var isEmpty: Bool {
        upsertAccounts.isEmpty && upsertCategories.isEmpty && upsertTransactions.isEmpty
            && deleteTransactionIds.isEmpty && upsertRawMails.isEmpty && upsertTags.isEmpty && deleteTagIds.isEmpty
            && upsertBudgets.isEmpty && deleteBudgetIds.isEmpty && insertAnchors.isEmpty
            && deleteAnchorIds.isEmpty && insertAlertLogs.isEmpty
            && upsertMerchantRules.isEmpty && deleteMerchantRuleIds.isEmpty
            && upsertFixedCosts.isEmpty && deleteFixedCostIds.isEmpty
    }
}

/// 全データ（バックアップ・復元に使う。IF-04）
public struct BackupSnapshot: Codable, Equatable, Sendable {
    public var formatVersion: Int
    public var exportedAt: Date
    public var accounts: [Account]
    public var categories: [Category]
    public var tags: [Tag]
    public var transactions: [Transaction]
    public var budgets: [Budget]
    public var budgetAlertLogs: [BudgetAlertLog]
    public var balanceAnchors: [BalanceAnchor]
    public var rawMails: [RawMail]
    /// 形式の版 2 で追加（FR-CAT-05, FR-FIX-01）
    public var merchantRules: [MerchantRule]
    public var fixedCosts: [FixedCost]

    public static let currentFormatVersion = 2

    public init(formatVersion: Int = BackupSnapshot.currentFormatVersion, exportedAt: Date,
                accounts: [Account] = [], categories: [Category] = [], tags: [Tag] = [],
                transactions: [Transaction] = [], budgets: [Budget] = [],
                budgetAlertLogs: [BudgetAlertLog] = [], balanceAnchors: [BalanceAnchor] = [],
                rawMails: [RawMail] = [], merchantRules: [MerchantRule] = [], fixedCosts: [FixedCost] = []) {
        self.formatVersion = formatVersion
        self.exportedAt = exportedAt
        self.accounts = accounts
        self.categories = categories
        self.tags = tags
        self.transactions = transactions
        self.budgets = budgets
        self.budgetAlertLogs = budgetAlertLogs
        self.balanceAnchors = balanceAnchors
        self.rawMails = rawMails
        self.merchantRules = merchantRules
        self.fixedCosts = fixedCosts
    }

    /// 版 1 のファイルには店名のルールと毎月の支払いがない。空として読む
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        // 読んだ後は今の形式として扱う
        formatVersion = BackupSnapshot.currentFormatVersion
        exportedAt = try c.decode(Date.self, forKey: .exportedAt)
        accounts = try c.decode([Account].self, forKey: .accounts)
        categories = try c.decode([Category].self, forKey: .categories)
        tags = try c.decode([Tag].self, forKey: .tags)
        transactions = try c.decode([Transaction].self, forKey: .transactions)
        budgets = try c.decode([Budget].self, forKey: .budgets)
        budgetAlertLogs = try c.decode([BudgetAlertLog].self, forKey: .budgetAlertLogs)
        balanceAnchors = try c.decode([BalanceAnchor].self, forKey: .balanceAnchors)
        rawMails = try c.decode([RawMail].self, forKey: .rawMails)
        merchantRules = try c.decodeIfPresent([MerchantRule].self, forKey: .merchantRules) ?? []
        fixedCosts = try c.decodeIfPresent([FixedCost].self, forKey: .fixedCosts) ?? []
    }
}

/// DD-PRT-01 保存ポート（SAD IFC-03）
public protocol LedgerStore: Sendable {
    func rawMailExists(contentHash: String) async throws -> Bool
    func rawMail(id: UUID) async throws -> RawMail?
    /// failedOnly: 未解析トレイ用（result == failed かつ未処理）
    func rawMails(inboxOnly: Bool) async throws -> [RawMail]
    /// 本文が残っていて、受信日時が指定より前の取込ログ（DR-04）
    func rawMailsWithBody(receivedBefore: Date) async throws -> [RawMail]
    func accounts() async throws -> [Account]
    func categories() async throws -> [Category]
    func tags() async throws -> [Tag]
    func transaction(id: UUID) async throws -> Transaction?
    func transactions(_ query: TransactionQuery) async throws -> [Transaction]
    func anchors(accountId: UUID) async throws -> [BalanceAnchor]
    func budgets() async throws -> [Budget]
    func alertLogs(month: YearMonth) async throws -> [BudgetAlertLog]
    func merchantRules() async throws -> [MerchantRule]
    func fixedCosts() async throws -> [FixedCost]
    func snapshot(exportedAt: Date) async throws -> BackupSnapshot
    /// 全体を 1 回で保存する。失敗したら何も反映しない
    func commit(_ changes: ChangeSet) async throws
    /// 全データを置き換える
    func replaceAll(_ snapshot: BackupSnapshot) async throws
}

public extension LedgerStore {
    /// 最新の基準点（BR-07）
    func latestAnchor(accountId: UUID) async throws -> BalanceAnchor? {
        try await anchors(accountId: accountId).max { $0.at < $1.at }
    }
}

// MARK: - DD-PRT-02 通知ポート

public struct RecordedNotice: Equatable, Sendable {
    public var transactionId: UUID
    public var title: String
    public var body: String
    public var needsInput: Bool

    public init(transactionId: UUID, title: String, body: String, needsInput: Bool) {
        self.transactionId = transactionId
        self.title = title
        self.body = body
        self.needsInput = needsInput
    }
}

public struct UnparsedNotice: Equatable, Sendable {
    public var rawMailId: UUID
    public var title: String
    public var body: String

    public init(rawMailId: UUID, title: String, body: String) {
        self.rawMailId = rawMailId
        self.title = title
        self.body = body
    }
}

public struct BudgetNotice: Equatable, Sendable {
    public var budgetId: UUID
    public var month: YearMonth
    public var threshold: Int
    public var title: String
    public var body: String

    public init(budgetId: UUID, month: YearMonth, threshold: Int, title: String, body: String) {
        self.budgetId = budgetId
        self.month = month
        self.threshold = threshold
        self.title = title
        self.body = body
    }
}

/// DD-PRT-02（SAD IFC-04）
public protocol Notifier: Sendable {
    func notifyRecorded(_ notice: RecordedNotice) async
    func notifyUnparsed(_ notice: UnparsedNotice) async
    func notifyBudget(_ notice: BudgetNotice) async
    /// nil で取消
    func scheduleBackupReminder(at date: Date?) async
}

/// 何もしない通知（サンプルで試す: FR-IMP-17）
public struct SilentNotifier: Notifier {
    public init() {}
    public func notifyRecorded(_ notice: RecordedNotice) async {}
    public func notifyUnparsed(_ notice: UnparsedNotice) async {}
    public func notifyBudget(_ notice: BudgetNotice) async {}
    public func scheduleBackupReminder(at date: Date?) async {}
}

// MARK: - DD-PRT-03 時計

public protocol Clock: Sendable {
    var now: Date { get }
    var calendar: Calendar { get }
}

public struct SystemClock: Clock {
    public let calendar: Calendar
    public init(calendar: Calendar = .current) { self.calendar = calendar }
    public var now: Date { Date().flooredToSecond }
}

public struct FixedClock: Clock {
    public var now: Date
    public var calendar: Calendar
    public init(now: Date, calendar: Calendar = .japan) {
        self.now = now.flooredToSecond
        self.calendar = calendar
    }
}

// MARK: - DD-PRT-04 テンプレートの提供元

public protocol TemplateSource: Sendable {
    /// (ファイル名, 中身)
    func templateFiles() throws -> [(name: String, data: Data)]
    func issuerFile() throws -> Data
}
