import Foundation

/// DD-DOM-02 取引種別（SRS BR-01、SDD 表 2.3）
public enum TransactionType: String, Codable, Sendable, CaseIterable {
    /// カード支出
    case cardSpend
    /// 口座引落（カード代金）。accountId = 銀行口座、transferAccountId = カード
    case cardPayment
    /// 口座引落（その他）
    case otherDebit
    /// 即時出金
    case withdrawal
    /// 入金
    case deposit
    /// 振替。accountId = 出金元、transferAccountId = 入金先
    case transfer

    public var displayName: String {
        switch self {
        case .cardSpend: return "カード支出"
        case .cardPayment: return "カード代金"
        case .otherDebit: return "その他の引落"
        case .withdrawal: return "出金"
        case .deposit: return "入金"
        case .transfer: return "振替"
        }
    }

    /// 家計簿の支出に計上する種別（BR-10）
    public var isExpense: Bool {
        switch self {
        case .cardSpend, .otherDebit, .withdrawal: return true
        default: return false
        }
    }

    /// 家計簿の収入に計上する種別（BR-10）
    public var isIncome: Bool { self == .deposit }

    /// 口座引落か
    public var isDebit: Bool { self == .cardPayment || self == .otherDebit }
}

/// DD-DOM-02 取引の状態（BR-02）
public enum TransactionStatus: String, Codable, Sendable, CaseIterable {
    case provisional
    case confirmed
    case scheduled
    case failed

    public var displayName: String {
        switch self {
        case .provisional: return "仮"
        case .confirmed: return "確定"
        case .scheduled: return "予定"
        case .failed: return "未済"
        }
    }
}

/// DD-DOM-02 取引 1 件
public struct Transaction: Identifiable, Codable, Hashable, Sendable {
    public var id: UUID
    /// 取引日（口座引落は予定日）
    public var occurredAt: Date
    /// 反映日時（BR-13）
    public var effectiveAt: Date
    public var amount: Yen
    public var type: TransactionType
    public var status: TransactionStatus
    public var accountId: UUID?
    public var transferAccountId: UUID?
    public var merchant: String
    /// 口座引落の内容（メールの「内容」欄）
    public var debitLabel: String?
    public var merchantNeedsInput: Bool
    /// 金額要入力（BR-15）
    public var amountNeedsInput: Bool
    public var categoryId: UUID?
    public var tagIds: [UUID]
    public var memo: String
    /// 計算対象外（FR-TRX-03）
    public var excluded: Bool
    public var rawMailId: UUID?
    public var templateId: String?
    public var createdAt: Date
    public var updatedAt: Date

    public init(
        id: UUID = UUID(),
        occurredAt: Date,
        effectiveAt: Date? = nil,
        amount: Yen,
        type: TransactionType,
        status: TransactionStatus = .confirmed,
        accountId: UUID? = nil,
        transferAccountId: UUID? = nil,
        merchant: String = "",
        debitLabel: String? = nil,
        merchantNeedsInput: Bool = false,
        amountNeedsInput: Bool = false,
        categoryId: UUID? = nil,
        tagIds: [UUID] = [],
        memo: String = "",
        excluded: Bool = false,
        rawMailId: UUID? = nil,
        templateId: String? = nil,
        createdAt: Date? = nil,
        updatedAt: Date? = nil
    ) {
        self.id = id
        self.occurredAt = occurredAt
        self.effectiveAt = effectiveAt ?? occurredAt
        self.amount = amount
        self.type = type
        self.status = status
        self.accountId = accountId
        self.transferAccountId = transferAccountId
        self.merchant = merchant
        self.debitLabel = debitLabel
        self.merchantNeedsInput = merchantNeedsInput
        self.amountNeedsInput = amountNeedsInput
        self.categoryId = categoryId
        self.tagIds = tagIds
        self.memo = memo
        self.excluded = excluded
        self.rawMailId = rawMailId
        self.templateId = templateId
        self.createdAt = createdAt ?? occurredAt
        self.updatedAt = updatedAt ?? occurredAt
    }

    /// 店名か金額のどちらかが要入力か（FR-NTF-07）
    public var needsInput: Bool { merchantNeedsInput || amountNeedsInput }

    /// この口座に関係する取引か（accountId か transferAccountId が一致）
    public func involves(_ accountId: UUID) -> Bool {
        self.accountId == accountId || transferAccountId == accountId
    }
}
