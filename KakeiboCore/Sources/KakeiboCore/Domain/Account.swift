import Foundation

/// 金額（円）。DC-01 / BR-14
public typealias Yen = Int

/// DD-DOM-01 口座の種類
public enum AccountKind: String, Codable, Sendable, CaseIterable {
    case bank
    case card

    public var displayName: String {
        switch self {
        case .bank: return "銀行口座"
        case .card: return "カード"
        }
    }
}

/// DD-DOM-01 口座とカード（FR-BAL-01, FR-IMP-22, BR-03）
public struct Account: Identifiable, Codable, Hashable, Sendable {
    public var id: UUID
    public var name: String
    public var kind: AccountKind
    /// 発信元キー（DD-TPL-02）。手で作った口座は nil
    public var issuerKey: String?
    /// メールに書かれるカード名（正規化済み）。例: "Olive/クレジット"
    public var mailAliases: [String]
    /// 引落口座（カードのみ）
    public var debitAccountId: UUID?
    /// 引落の内容名リスト（カードのみ）
    public var debitLabels: [String]
    /// 締め日・引落日（カードのみ。nil は未設定で BR-11 の未払い額を使う）
    public var billing: CardBilling?
    public var sortOrder: Int
    public var isArchived: Bool

    public init(
        id: UUID = UUID(),
        name: String,
        kind: AccountKind,
        issuerKey: String? = nil,
        mailAliases: [String] = [],
        debitAccountId: UUID? = nil,
        debitLabels: [String] = [],
        billing: CardBilling? = nil,
        sortOrder: Int = 0,
        isArchived: Bool = false
    ) {
        self.id = id
        self.name = name
        self.kind = kind
        self.issuerKey = issuerKey
        self.mailAliases = mailAliases
        self.debitAccountId = debitAccountId
        self.debitLabels = debitLabels
        self.billing = billing
        self.sortOrder = sortOrder
        self.isArchived = isArchived
    }
}
