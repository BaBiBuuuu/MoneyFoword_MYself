import Foundation

/// DD-TPL-01 解析テンプレート（SRS IF-02）
public struct MailTemplate: Codable, Equatable, Sendable {
    public var id: String
    public var version: Int
    public var issuer: String
    public var priority: Int?
    public var match: Match
    public var action: Action
    public var record: Record?
    public var fields: [String: FieldRule]

    public struct Match: Codable, Equatable, Sendable {
        public var senders: [String]
        public var subjectContains: [String]?
        public var subjectExcludes: [String]?
        public var bodyContains: [String]?
    }

    public enum Action: String, Codable, Sendable {
        case record
        case ignore
    }

    public enum RecordType: String, Codable, Sendable {
        case cardSpend
        case deposit
        case withdrawal
        case debit
        case debitFailed
    }

    public enum InitialStatus: String, Codable, Sendable {
        case provisional
        case confirmed
    }

    public struct CategoryRuleSpec: Codable, Equatable, Sendable {
        public var pattern: String
        public var category: String
    }

    public struct ReconcileSpec: Codable, Equatable, Sendable {
        public var replaces: String
        public var dateWindowDays: Int
        public var amountTolerance: Double

        public init(replaces: String, dateWindowDays: Int, amountTolerance: Double) {
            self.replaces = replaces
            self.dateWindowDays = dateWindowDays
            self.amountTolerance = amountTolerance
        }
    }

    public struct Record: Codable, Equatable, Sendable {
        public var type: RecordType
        public var status: InitialStatus?
        public var merchantFields: [String]?
        public var defaultMerchant: String?
        public var merchantPlaceholderPattern: String?
        public var amountRequired: Bool?
        public var defaultCategory: String?
        public var categoryRules: [CategoryRuleSpec]?
        public var reconcile: ReconcileSpec?
    }

    public enum FieldSource: String, Codable, Sendable {
        case body
        case subject
    }

    public struct FieldRule: Codable, Equatable, Sendable {
        public var regex: String
        public var group: Int?
        public var dotAll: Bool?
        public var joinLines: Bool?
        public var formats: [String]?
        public var required: Bool?
        public var source: FieldSource?
    }

    public var effectivePriority: Int { priority ?? 0 }
}

/// DD-TPL-02 発信元
public struct Issuer: Codable, Equatable, Sendable, Identifiable {
    public var key: String
    public var name: String
    public var senders: [String]
    public var accountKind: AccountKind
    public var defaultAccountName: String
    public var defaultDebitLabels: [String]
    /// 自動で作るカードの締め日・引落日（FR-BAL-12）
    public var defaultBilling: CardBilling?
    public var guide: String?

    public var id: String { key }
}
