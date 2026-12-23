import Foundation

/// 未済通知の照合に使う値（DD-REC-02）
public struct FailedDebitSpec: Equatable, Sendable {
    public var accountId: UUID
    public var debitDate: Date
    public var amount: Yen
    public var description: String
    public var redebitDate: Date

    public init(accountId: UUID, debitDate: Date, amount: Yen, description: String, redebitDate: Date) {
        self.accountId = accountId
        self.debitDate = debitDate
        self.amount = amount
        self.description = description
        self.redebitDate = redebitDate
    }
}

/// DD-BLD-01 の結果
public enum BuildPlan: Equatable, Sendable {
    case insert(Transaction, accountChanges: [Account])
    case reconcileProvisional(Transaction, spec: MailTemplate.ReconcileSpec, accountChanges: [Account])
    case markDebitFailed(FailedDebitSpec, accountChanges: [Account])
}

public struct BuildContext: Sendable {
    public var accounts: [Account]
    public var categories: [Category]
    public var now: Date
    public var calendar: Calendar
    public var rawMailId: UUID?
    /// 店名のルール（FR-CAT-05）
    public var merchantRules: [MerchantRule]
    public var makeId: @Sendable () -> UUID

    public init(accounts: [Account], categories: [Category], now: Date, calendar: Calendar,
                rawMailId: UUID?, merchantRules: [MerchantRule] = [],
                makeId: @escaping @Sendable () -> UUID = { UUID() }) {
        self.accounts = accounts
        self.categories = categories
        self.now = now
        self.calendar = calendar
        self.rawMailId = rawMailId
        self.merchantRules = merchantRules
        self.makeId = makeId
    }
}

/// DD-BLD-02 口座の特定（FR-IMP-22）
public enum AccountResolver {
    /// - Returns: 使う口座と、新規作成・更新した口座（なければ nil）
    public static func resolve(issuer: Issuer, cardName: String?, accounts: [Account],
                               makeId: @Sendable () -> UUID) -> (account: Account, changed: Account?) {
        let candidates = accounts.filter { $0.issuerKey == issuer.key && !$0.isArchived }
            .sorted { ($0.sortOrder, $0.name) < ($1.sortOrder, $1.name) }
        let normalizedCard = cardName.map(TextNormalizer.normalize)
        if let card = normalizedCard, !card.isEmpty {
            let k = TextNormalizer.key(card)
            if let hit = candidates.first(where: { $0.mailAliases.contains { TextNormalizer.key($0) == k } }) {
                return (hit, nil)
            }
            if var adopt = candidates.first(where: { $0.mailAliases.isEmpty }) {
                adopt.mailAliases.append(card)
                return (adopt, adopt)
            }
        } else if let first = candidates.first {
            return (first, nil)
        }
        let nextOrder = (accounts.map(\.sortOrder).max() ?? -1) + 1
        let created = Account(
            id: makeId(),
            name: (normalizedCard?.isEmpty == false ? normalizedCard! : issuer.defaultAccountName),
            kind: issuer.accountKind,
            issuerKey: issuer.key,
            mailAliases: normalizedCard.flatMap { $0.isEmpty ? nil : [$0] } ?? [],
            debitLabels: issuer.accountKind == .card ? issuer.defaultDebitLabels : [],
            billing: issuer.accountKind == .card ? issuer.defaultBilling : nil,
            sortOrder: nextOrder)
        return (created, created)
    }
}

/// DD-BLD-03 口座引落の振り分け（BR-03）
public enum DebitClassifier {
    /// 内容名に一致したカード。なければ nil（その他の引落）
    public static func classify(description: String, accounts: [Account]) -> Account? {
        let target = TextNormalizer.key(description)
        var best: (account: Account, labelLength: Int)?
        for a in accounts where a.kind == .card && !a.isArchived {
            for label in a.debitLabels {
                let k = TextNormalizer.key(label)
                guard !k.isEmpty, target.contains(k) else { continue }
                if let current = best {
                    if k.count > current.labelLength
                        || (k.count == current.labelLength && a.sortOrder < current.account.sortOrder) {
                        best = (a, k.count)
                    }
                } else {
                    best = (a, k.count)
                }
            }
        }
        return best?.account
    }
}

/// DD-BLD-01 取引の生成
public enum TransactionBuilder {
    public static func build(_ parsed: ParsedMail, context: BuildContext) -> BuildPlan? {
        guard let record = parsed.record else { return nil }
        var accounts = context.accounts
        var changes: [Account] = []

        func apply(_ result: (account: Account, changed: Account?)) -> Account {
            if let c = result.changed {
                changes.append(c)
                if let i = accounts.firstIndex(where: { $0.id == c.id }) { accounts[i] = c } else { accounts.append(c) }
            }
            return result.account
        }

        let account = apply(AccountResolver.resolve(issuer: parsed.issuer, cardName: parsed.fields["cardName"],
                                                    accounts: accounts, makeId: context.makeId))
        let cal = context.calendar

        // 未済通知は照合だけ
        if record.type == .debitFailed {
            guard let debitDate = parsed.occurredAt, let amount = parsed.amount,
                  let desc = parsed.fields["description"], let redebit = parsed.redebitDate else { return nil }
            return .markDebitFailed(FailedDebitSpec(accountId: account.id, debitDate: cal.startOfDay(for: debitDate),
                                                    amount: amount, description: desc,
                                                    redebitDate: cal.startOfDay(for: redebit)),
                                    accountChanges: changes)
        }

        // 種別・状態・口座
        var type: TransactionType
        var status: TransactionStatus = record.status == .provisional ? .provisional : .confirmed
        var transferAccountId: UUID?
        var debitLabel: String?
        switch record.type {
        case .cardSpend: type = .cardSpend
        case .deposit: type = .deposit
        case .withdrawal: type = .withdrawal
        case .debit:
            status = .scheduled
            debitLabel = parsed.fields["description"]
            if let card = DebitClassifier.classify(description: debitLabel ?? "", accounts: accounts) {
                type = .cardPayment
                transferAccountId = card.id
            } else {
                type = .otherDebit
            }
        case .debitFailed:
            return nil
        }

        // 金額（BR-15）
        let amountNeedsInput = parsed.amount == nil
        let amount = parsed.amount ?? 0

        // 店名（FR-IMP-09）
        var merchant = ""
        for name in record.merchantFields ?? ["merchant"] {
            if let v = parsed.fields[name], !v.isEmpty { merchant = v; break }
        }
        if merchant.isEmpty, let d = record.defaultMerchant { merchant = d }
        if merchant.isEmpty, let label = debitLabel { merchant = label }
        if let p = record.merchantPlaceholderPattern, let regex = try? CompiledRegex(p), regex.matches(merchant) {
            merchant = ""
        }
        // 店名の入力を促すのはカード支出だけ（引落・入出金は内容名や既定の名前で足りる）
        let merchantNeedsInput = merchant.isEmpty && type == .cardSpend

        // 日時（BR-13）
        let occurredAt: Date
        let effectiveAt: Date
        if record.type == .debit {
            let day = cal.startOfDay(for: parsed.scheduledDate ?? parsed.mail.receivedAt)
            occurredAt = day
            effectiveAt = day
        } else {
            occurredAt = parsed.occurredAt ?? parsed.mail.receivedAt
            effectiveAt = parsed.mail.receivedAt
        }

        let categoryId = resolveCategory(record: record, merchant: merchant, type: type,
                                         categories: context.categories, merchantRules: context.merchantRules)

        let tx = Transaction(
            id: context.makeId(),
            occurredAt: occurredAt, effectiveAt: effectiveAt,
            amount: amount, type: type, status: status,
            accountId: account.id, transferAccountId: transferAccountId,
            merchant: merchant, debitLabel: debitLabel,
            merchantNeedsInput: merchantNeedsInput, amountNeedsInput: amountNeedsInput,
            categoryId: categoryId,
            rawMailId: context.rawMailId, templateId: parsed.template.id,
            createdAt: context.now, updatedAt: context.now)

        if let spec = record.reconcile {
            return .reconcileProvisional(tx, spec: spec, accountChanges: changes)
        }
        return .insert(tx, accountChanges: changes)
    }

    /// DD-BLD-05 カテゴリ
    static func resolveCategory(record: MailTemplate.Record, merchant: String, type: TransactionType,
                                categories: [Category], merchantRules: [MerchantRule] = []) -> UUID? {
        if type == .cardPayment {
            return categories.category(key: DefaultCategories.cardPaymentKey)?.id
        }
        // ユーザーが決めた店名のルールを、テンプレートの決まりより先に使う（DD-CLS-01）
        if let id = MerchantClassifier.categoryId(merchant: merchant, type: type, rules: merchantRules, categories: categories) {
            return id
        }
        for rule in record.categoryRules ?? [] {
            if let regex = try? CompiledRegex(rule.pattern), regex.matches(merchant),
               let c = categories.category(key: rule.category) {
                return c.id
            }
        }
        if let key = record.defaultCategory, let c = categories.category(key: key) { return c.id }
        let fallback = type.isIncome ? DefaultCategories.incomeOtherKey : DefaultCategories.uncategorizedKey
        return categories.category(key: fallback)?.id
    }
}
