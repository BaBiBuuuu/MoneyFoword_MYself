import Foundation

/// DD-DOM-04 タグ（FR-CAT-03）
public struct Tag: Identifiable, Codable, Hashable, Sendable {
    public var id: UUID
    public var name: String
    public var colorHex: String

    public init(id: UUID = UUID(), name: String, colorHex: String = "#8E8E93") {
        self.id = id
        self.name = name
        self.colorHex = colorHex
    }
}

/// DD-DOM-05 年月。"2026-12" の形で Codable
public struct YearMonth: Hashable, Comparable, Codable, Sendable, CustomStringConvertible {
    public var year: Int
    public var month: Int

    public init(year: Int, month: Int) {
        self.year = year
        self.month = month
    }

    public init(date: Date, calendar: Calendar) {
        let c = calendar.dateComponents([.year, .month], from: date)
        self.init(year: c.year ?? 1970, month: c.month ?? 1)
    }

    public init?(string: String) {
        let parts = string.split(separator: "-")
        guard parts.count == 2, let y = Int(parts[0]), let m = Int(parts[1]), (1...12).contains(m) else { return nil }
        self.init(year: y, month: m)
    }

    public var description: String { String(format: "%04d-%02d", year, month) }

    public static func < (lhs: YearMonth, rhs: YearMonth) -> Bool {
        (lhs.year, lhs.month) < (rhs.year, rhs.month)
    }

    public var previous: YearMonth { month == 1 ? YearMonth(year: year - 1, month: 12) : YearMonth(year: year, month: month - 1) }
    public var next: YearMonth { month == 12 ? YearMonth(year: year + 1, month: 1) : YearMonth(year: year, month: month + 1) }

    /// 月初 0:00
    public func start(in calendar: Calendar) -> Date {
        calendar.date(from: DateComponents(year: year, month: month, day: 1)) ?? Date(timeIntervalSince1970: 0)
    }

    /// [月初, 翌月初)
    public func interval(in calendar: Calendar) -> DateInterval {
        DateInterval(start: start(in: calendar), end: next.start(in: calendar))
    }

    public func dayCount(in calendar: Calendar) -> Int {
        calendar.range(of: .day, in: .month, for: start(in: calendar))?.count ?? 30
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        let s = try container.decode(String.self)
        guard let value = YearMonth(string: s) else {
            throw DecodingError.dataCorruptedError(in: container, debugDescription: "YearMonth の形式が不正: \(s)")
        }
        self = value
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(description)
    }
}

/// DD-DOM-05 予算。month == nil は毎月、categoryId == nil は全体予算
public struct Budget: Identifiable, Codable, Hashable, Sendable {
    public var id: UUID
    public var month: YearMonth?
    public var categoryId: UUID?
    public var amount: Yen

    public init(id: UUID = UUID(), month: YearMonth? = nil, categoryId: UUID? = nil, amount: Yen) {
        self.id = id
        self.month = month
        self.categoryId = categoryId
        self.amount = amount
    }
}

/// DD-DOM-05 予算通知の記録（FR-BUD-05）
public struct BudgetAlertLog: Codable, Hashable, Sendable {
    public var budgetId: UUID
    public var month: YearMonth
    public var threshold: Int

    public init(budgetId: UUID, month: YearMonth, threshold: Int) {
        self.budgetId = budgetId
        self.month = month
        self.threshold = threshold
    }
}

/// DD-DOM-06 残高・未払い額の基準点（BR-08）
public struct BalanceAnchor: Identifiable, Codable, Hashable, Sendable {
    public var id: UUID
    public var accountId: UUID
    public var at: Date
    public var amount: Yen

    public init(id: UUID = UUID(), accountId: UUID, at: Date, amount: Yen) {
        self.id = id
        self.accountId = accountId
        self.at = at
        self.amount = amount
    }
}

/// DD-DOM-07 取込の結果
public enum RawMailResult: String, Codable, Sendable {
    case success
    case failed
    case ignored
}

/// DD-DOM-07 取込ログ（FR-IMP-03）
public struct RawMail: Identifiable, Codable, Hashable, Sendable {
    public var id: UUID
    public var sender: String
    public var subject: String
    /// 保持日数を過ぎると nil（DR-04）
    public var body: String?
    public var receivedAt: Date
    /// 重複判定のハッシュ（DD-HSH-02）
    public var contentHash: String
    public var result: RawMailResult
    public var templateId: String?
    public var failureReason: String?
    public var transactionId: UUID?
    /// 未解析トレイで処理済み（取引化・破棄）
    public var isResolved: Bool

    public init(id: UUID = UUID(), sender: String, subject: String, body: String?, receivedAt: Date,
                contentHash: String, result: RawMailResult, templateId: String? = nil,
                failureReason: String? = nil, transactionId: UUID? = nil, isResolved: Bool = false) {
        self.id = id
        self.sender = sender
        self.subject = subject
        self.body = body
        self.receivedAt = receivedAt
        self.contentHash = contentHash
        self.result = result
        self.templateId = templateId
        self.failureReason = failureReason
        self.transactionId = transactionId
        self.isResolved = isResolved
    }

    /// 未解析トレイに出すものか
    public var isInInbox: Bool { result == .failed && !isResolved }
}

/// DD-DOM-08 App Intent の引数（IF-01）
public struct MailInput: Codable, Hashable, Sendable {
    public var body: String
    public var subject: String
    public var sender: String
    public var receivedAt: Date

    public init(body: String, subject: String, sender: String, receivedAt: Date) {
        self.body = body
        self.subject = subject
        self.sender = sender
        self.receivedAt = receivedAt.flooredToSecond
    }
}

/// DD-DOM-09 KakeiboCore に渡す設定
public struct CoreSettings: Codable, Hashable, Sendable {
    public var showAmountInNotification: Bool
    /// 0 = 消さない
    public var rawMailRetentionDays: Int
    public var provisionalStaleDays: Int
    public var backupReminderEnabled: Bool
    public var backupReminderIntervalDays: Int

    public init(showAmountInNotification: Bool = true, rawMailRetentionDays: Int = 90,
                provisionalStaleDays: Int = 45, backupReminderEnabled: Bool = true,
                backupReminderIntervalDays: Int = 30) {
        self.showAmountInNotification = showAmountInNotification
        self.rawMailRetentionDays = rawMailRetentionDays
        self.provisionalStaleDays = provisionalStaleDays
        self.backupReminderEnabled = backupReminderEnabled
        self.backupReminderIntervalDays = backupReminderIntervalDays
    }
}

public extension Date {
    /// 秒未満を切り捨てる（DC-02）
    var flooredToSecond: Date {
        Date(timeIntervalSince1970: (timeIntervalSince1970).rounded(.down))
    }
}

public extension Calendar {
    /// メールの日時の解釈に使う暦（DC-03）
    static let japan: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "Asia/Tokyo") ?? TimeZone(secondsFromGMT: 9 * 3600)!
        c.locale = Locale(identifier: "ja_JP")
        return c
    }()

    /// 暦日の差（b − a）
    func dayDifference(from a: Date, to b: Date) -> Int {
        dateComponents([.day], from: startOfDay(for: a), to: startOfDay(for: b)).day ?? 0
    }
}
