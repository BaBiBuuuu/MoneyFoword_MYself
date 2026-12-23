import Foundation
import SwiftData
import KakeiboCore

// DD-DAT-01 SwiftData のモデル（スキーマ版 3）。関連は使わず ID で参照する

@Model
final class AccountEntity {
    @Attribute(.unique) var id: UUID
    var name: String
    var kind: String
    var issuerKey: String?
    var mailAliases: [String]
    var debitAccountId: UUID?
    var debitLabels: [String]
    var sortOrder: Int
    var isArchived: Bool
    /// 締め日（0 は未設定）。スキーマ版 2 で追加（FR-BAL-12）
    var billingClosingDay: Int = 0
    var billingPaymentMonthOffset: Int = 0
    var billingPaymentDay: Int = 0

    init(_ a: Account) {
        id = a.id
        name = a.name
        kind = a.kind.rawValue
        issuerKey = a.issuerKey
        mailAliases = a.mailAliases
        debitAccountId = a.debitAccountId
        debitLabels = a.debitLabels
        sortOrder = a.sortOrder
        isArchived = a.isArchived
        setBilling(a.billing)
    }

    func update(_ a: Account) {
        name = a.name
        kind = a.kind.rawValue
        issuerKey = a.issuerKey
        mailAliases = a.mailAliases
        debitAccountId = a.debitAccountId
        debitLabels = a.debitLabels
        sortOrder = a.sortOrder
        isArchived = a.isArchived
        setBilling(a.billing)
    }

    private func setBilling(_ b: CardBilling?) {
        billingClosingDay = b?.closingDay ?? 0
        billingPaymentMonthOffset = b?.paymentMonthOffset ?? 0
        billingPaymentDay = b?.paymentDay ?? 0
    }

    var domain: Account {
        let billing = billingClosingDay > 0
            ? CardBilling(closingDay: billingClosingDay, paymentMonthOffset: billingPaymentMonthOffset,
                          paymentDay: billingPaymentDay)
            : nil
        return Account(id: id, name: name, kind: AccountKind(rawValue: kind) ?? .bank, issuerKey: issuerKey,
                       mailAliases: mailAliases, debitAccountId: debitAccountId, debitLabels: debitLabels,
                       billing: billing, sortOrder: sortOrder, isArchived: isArchived)
    }
}

@Model
final class CategoryEntity {
    @Attribute(.unique) var id: UUID
    var key: String?
    var name: String
    var parentId: UUID?
    var kind: String
    var sortOrder: Int
    var icon: String

    init(_ c: KakeiboCore.Category) {
        id = c.id
        key = c.key
        name = c.name
        parentId = c.parentId
        kind = c.kind.rawValue
        sortOrder = c.sortOrder
        icon = c.icon
    }

    func update(_ c: KakeiboCore.Category) {
        key = c.key
        name = c.name
        parentId = c.parentId
        kind = c.kind.rawValue
        sortOrder = c.sortOrder
        icon = c.icon
    }

    var domain: KakeiboCore.Category {
        KakeiboCore.Category(id: id, key: key, name: name, parentId: parentId,
                             kind: CategoryKind(rawValue: kind) ?? .expense, sortOrder: sortOrder, icon: icon)
    }
}

@Model
final class TagEntity {
    @Attribute(.unique) var id: UUID
    var name: String
    var colorHex: String

    init(_ t: Tag) {
        id = t.id
        name = t.name
        colorHex = t.colorHex
    }

    func update(_ t: Tag) {
        name = t.name
        colorHex = t.colorHex
    }

    var domain: Tag { Tag(id: id, name: name, colorHex: colorHex) }
}

@Model
final class TransactionEntity {
    @Attribute(.unique) var id: UUID
    var occurredAt: Date
    var effectiveAt: Date
    var amount: Int
    var type: String
    var status: String
    var accountId: UUID?
    var transferAccountId: UUID?
    var merchant: String
    var debitLabel: String?
    var merchantNeedsInput: Bool
    var amountNeedsInput: Bool
    var categoryId: UUID?
    var tagIds: [UUID]
    var memo: String
    var excluded: Bool
    var rawMailId: UUID?
    var templateId: String?
    var createdAt: Date
    var updatedAt: Date

    init(_ t: Transaction) {
        id = t.id
        occurredAt = t.occurredAt
        effectiveAt = t.effectiveAt
        amount = t.amount
        type = t.type.rawValue
        status = t.status.rawValue
        accountId = t.accountId
        transferAccountId = t.transferAccountId
        merchant = t.merchant
        debitLabel = t.debitLabel
        merchantNeedsInput = t.merchantNeedsInput
        amountNeedsInput = t.amountNeedsInput
        categoryId = t.categoryId
        tagIds = t.tagIds
        memo = t.memo
        excluded = t.excluded
        rawMailId = t.rawMailId
        templateId = t.templateId
        createdAt = t.createdAt
        updatedAt = t.updatedAt
    }

    func update(_ t: Transaction) {
        occurredAt = t.occurredAt
        effectiveAt = t.effectiveAt
        amount = t.amount
        type = t.type.rawValue
        status = t.status.rawValue
        accountId = t.accountId
        transferAccountId = t.transferAccountId
        merchant = t.merchant
        debitLabel = t.debitLabel
        merchantNeedsInput = t.merchantNeedsInput
        amountNeedsInput = t.amountNeedsInput
        categoryId = t.categoryId
        tagIds = t.tagIds
        memo = t.memo
        excluded = t.excluded
        rawMailId = t.rawMailId
        templateId = t.templateId
        createdAt = t.createdAt
        updatedAt = t.updatedAt
    }

    var domain: Transaction {
        Transaction(id: id, occurredAt: occurredAt, effectiveAt: effectiveAt, amount: amount,
                    type: TransactionType(rawValue: type) ?? .cardSpend,
                    status: TransactionStatus(rawValue: status) ?? .confirmed,
                    accountId: accountId, transferAccountId: transferAccountId, merchant: merchant,
                    debitLabel: debitLabel, merchantNeedsInput: merchantNeedsInput,
                    amountNeedsInput: amountNeedsInput, categoryId: categoryId, tagIds: tagIds, memo: memo,
                    excluded: excluded, rawMailId: rawMailId, templateId: templateId,
                    createdAt: createdAt, updatedAt: updatedAt)
    }
}

@Model
final class BudgetEntity {
    @Attribute(.unique) var id: UUID
    /// "2026-12" か nil（毎月）
    var month: String?
    var categoryId: UUID?
    var amount: Int

    init(_ b: Budget) {
        id = b.id
        month = b.month?.description
        categoryId = b.categoryId
        amount = b.amount
    }

    func update(_ b: Budget) {
        month = b.month?.description
        categoryId = b.categoryId
        amount = b.amount
    }

    var domain: Budget {
        Budget(id: id, month: month.flatMap { YearMonth(string: $0) }, categoryId: categoryId, amount: amount)
    }
}

@Model
final class BudgetAlertLogEntity {
    var budgetId: UUID
    var month: String
    var threshold: Int

    init(_ l: BudgetAlertLog) {
        budgetId = l.budgetId
        month = l.month.description
        threshold = l.threshold
    }

    var domain: BudgetAlertLog? {
        YearMonth(string: month).map { BudgetAlertLog(budgetId: budgetId, month: $0, threshold: threshold) }
    }
}

@Model
final class BalanceAnchorEntity {
    @Attribute(.unique) var id: UUID
    var accountId: UUID
    var at: Date
    var amount: Int

    init(_ a: BalanceAnchor) {
        id = a.id
        accountId = a.accountId
        at = a.at
        amount = a.amount
    }

    var domain: BalanceAnchor { BalanceAnchor(id: id, accountId: accountId, at: at, amount: amount) }
}

@Model
final class RawMailEntity {
    @Attribute(.unique) var id: UUID
    var sender: String
    var subject: String
    var body: String?
    var receivedAt: Date
    var contentHash: String
    var result: String
    var templateId: String?
    var failureReason: String?
    var transactionId: UUID?
    var isResolved: Bool

    init(_ r: RawMail) {
        id = r.id
        sender = r.sender
        subject = r.subject
        body = r.body
        receivedAt = r.receivedAt
        contentHash = r.contentHash
        result = r.result.rawValue
        templateId = r.templateId
        failureReason = r.failureReason
        transactionId = r.transactionId
        isResolved = r.isResolved
    }

    func update(_ r: RawMail) {
        sender = r.sender
        subject = r.subject
        body = r.body
        receivedAt = r.receivedAt
        contentHash = r.contentHash
        result = r.result.rawValue
        templateId = r.templateId
        failureReason = r.failureReason
        transactionId = r.transactionId
        isResolved = r.isResolved
    }

    var domain: RawMail {
        RawMail(id: id, sender: sender, subject: subject, body: body, receivedAt: receivedAt,
                contentHash: contentHash, result: RawMailResult(rawValue: result) ?? .failed,
                templateId: templateId, failureReason: failureReason, transactionId: transactionId,
                isResolved: isResolved)
    }
}

/// 店名のルール。スキーマ版 3 で追加（FR-CAT-05）
@Model
final class MerchantRuleEntity {
    @Attribute(.unique) var id: UUID
    var pattern: String
    var match: String
    var categoryId: UUID
    var updatedAt: Date

    init(_ r: MerchantRule) {
        id = r.id
        pattern = r.pattern
        match = r.match.rawValue
        categoryId = r.categoryId
        updatedAt = r.updatedAt
    }

    func update(_ r: MerchantRule) {
        pattern = r.pattern
        match = r.match.rawValue
        categoryId = r.categoryId
        updatedAt = r.updatedAt
    }

    var domain: MerchantRule {
        MerchantRule(id: id, pattern: pattern, match: MerchantMatchKind(rawValue: match) ?? .exact,
                     categoryId: categoryId, updatedAt: updatedAt)
    }
}

/// 毎月決まった支払い。スキーマ版 3 で追加（FR-FIX-01）
@Model
final class FixedCostEntity {
    @Attribute(.unique) var id: UUID
    var name: String
    var amount: Int
    var day: Int
    var accountId: UUID?
    var categoryId: UUID?
    var memo: String
    /// "2027-01"
    var startMonth: String
    var recordedThrough: String?

    init(_ f: FixedCost) {
        id = f.id
        name = f.name
        amount = f.amount
        day = f.day
        accountId = f.accountId
        categoryId = f.categoryId
        memo = f.memo
        startMonth = f.startMonth.description
        recordedThrough = f.recordedThrough?.description
    }

    func update(_ f: FixedCost) {
        name = f.name
        amount = f.amount
        day = f.day
        accountId = f.accountId
        categoryId = f.categoryId
        memo = f.memo
        startMonth = f.startMonth.description
        recordedThrough = f.recordedThrough?.description
    }

    var domain: FixedCost? {
        YearMonth(string: startMonth).map {
            FixedCost(id: id, name: name, amount: amount, day: day, accountId: accountId, categoryId: categoryId,
                      memo: memo, startMonth: $0, recordedThrough: recordedThrough.flatMap { YearMonth(string: $0) })
        }
    }
}

// DR-06 スキーマの版。版 1 → 2 は口座に締め日・引落日の列を足しただけ、版 2 → 3 は店名のルールと
// 毎月の支払いの表を足しただけなので、自動の移行で足りる
enum KakeiboSchemaV1: VersionedSchema {
    static let versionIdentifier = Schema.Version(1, 0, 0)
    static var models: [any PersistentModel.Type] {
        [KakeiboSchemaV1.AccountEntity.self, CategoryEntity.self, TagEntity.self, TransactionEntity.self,
         BudgetEntity.self, BudgetAlertLogEntity.self, BalanceAnchorEntity.self, RawMailEntity.self]
    }

    /// 版 1 の口座（締め日・引落日の列がない）。移行の試験（IT-022）でも使う
    @Model
    final class AccountEntity {
        @Attribute(.unique) var id: UUID
        var name: String
        var kind: String
        var issuerKey: String?
        var mailAliases: [String]
        var debitAccountId: UUID?
        var debitLabels: [String]
        var sortOrder: Int
        var isArchived: Bool

        init(id: UUID, name: String, kind: String, issuerKey: String? = nil, mailAliases: [String] = [],
             debitAccountId: UUID? = nil, debitLabels: [String] = [], sortOrder: Int = 0, isArchived: Bool = false) {
            self.id = id
            self.name = name
            self.kind = kind
            self.issuerKey = issuerKey
            self.mailAliases = mailAliases
            self.debitAccountId = debitAccountId
            self.debitLabels = debitLabels
            self.sortOrder = sortOrder
            self.isArchived = isArchived
        }
    }
}

enum KakeiboSchemaV2: VersionedSchema {
    static let versionIdentifier = Schema.Version(2, 0, 0)
    static var models: [any PersistentModel.Type] {
        [AccountEntity.self, CategoryEntity.self, TagEntity.self, TransactionEntity.self, BudgetEntity.self,
         BudgetAlertLogEntity.self, BalanceAnchorEntity.self, RawMailEntity.self]
    }
}

enum KakeiboSchemaV3: VersionedSchema {
    static let versionIdentifier = Schema.Version(3, 0, 0)
    static var models: [any PersistentModel.Type] {
        KakeiboSchemaV2.models + [MerchantRuleEntity.self, FixedCostEntity.self]
    }
}

enum KakeiboMigrationPlan: SchemaMigrationPlan {
    static var schemas: [any VersionedSchema.Type] { [KakeiboSchemaV1.self, KakeiboSchemaV2.self, KakeiboSchemaV3.self] }
    static var stages: [MigrationStage] {
        [.lightweight(fromVersion: KakeiboSchemaV1.self, toVersion: KakeiboSchemaV2.self),
         .lightweight(fromVersion: KakeiboSchemaV2.self, toVersion: KakeiboSchemaV3.self)]
    }
}
