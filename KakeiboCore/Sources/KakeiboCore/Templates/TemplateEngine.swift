import Foundation

/// 解析の失敗理由
public enum ParseFailure: Error, Equatable, Sendable, CustomStringConvertible {
    /// 登録済みの差出人だが、件名・本文に合うテンプレートがない
    case noTemplateForSubject
    /// 差出人がメールアドレスでなく（連絡先の名前など）、件名・本文でも発信元が決まらない
    case unknownSender(String)
    /// ショートカットから複数のメールがまとめて渡り、1 通ずつに分けられない
    case unsplittableBatch(Int)
    /// まとめて渡ったメールに同じ種類のものが複数あり、どれの内容か決められない
    case ambiguousBatch(Int)
    /// 件名は届いたが本文が空、または何も入っていない（iPhone が本文を取り終える前に渡したときなど）
    case emptyBody
    /// 必須項目が取れない
    case missingField(String)
    /// 金額・日付に変換できない
    case invalidValue(field: String, raw: String)
    /// テンプレートを読み込めていない
    case catalogUnavailable
    /// 照合する取引が見つからない（未済通知）
    case noMatchingDebit
    /// 保存に失敗した
    case storeError(String)
    /// もう一度読めないメール（記録済み、または本文が消えている）
    case notRereadable

    public var description: String {
        switch self {
        case .noTemplateForSubject: return "対応するテンプレートがありません"
        case .unknownSender(let s): return "差出人（\(s)）から発信元を判別できません"
        case .unsplittableBatch(let n): return "\(n) 通のメールがまとめて届き、1 通ずつに分けられませんでした"
        case .ambiguousBatch(let n): return "\(n) 通まとめて届いたメールの中に、この 1 通の内容が見つかりません。元のメールを見て取引を作ってください"
        case .emptyBody: return "メールの中身が空のまま届きました。メール App で元のメールを開いて、取引を作ってください"
        case .missingField(let f): return "必要な項目（\(f)）が見つかりません"
        case .invalidValue(let f, let raw): return "項目（\(f)）の値を読めません: \(raw)"
        case .catalogUnavailable: return "テンプレートを読み込めていません"
        case .noMatchingDebit: return "該当する口座引落が見つかりません"
        case .storeError(let m): return "保存に失敗しました: \(m)"
        case .notRereadable: return "記録済みか、本文が残っていないため、もう一度読めません"
        }
    }
}

/// 解析した 1 通
public struct ParsedMail: Equatable, Sendable {
    public var template: MailTemplate
    public var issuer: Issuer
    /// 取り出した値（正規化済み・整形済み）
    public var fields: [String: String]
    public var amount: Yen?
    /// datetime → date の順
    public var occurredAt: Date?
    public var scheduledDate: Date?
    public var redebitDate: Date?
    public var mail: MailInput

    public var record: MailTemplate.Record? { template.record }
}

/// DD-PAR-06 の結果
public enum ParseOutcome: Equatable, Sendable {
    case parsed(ParsedMail)
    case ignored(templateId: String)
    case notApplicable
    case failed(templateId: String?, reason: ParseFailure)
}

/// DD-PAR-03 / DD-PAR-06 テンプレートエンジン
public enum TemplateEngine {
    public static func parse(_ mail: MailInput, catalog: TemplateCatalog) -> ParseOutcome {
        let outcome = parseContent(mail, catalog: catalog)
        // 本文が空で読めなかったときは、項目がないことではなく、空だったことを理由にする
        guard case .failed(let id, let reason) = outcome, TextNormalizer.normalize(mail.body).isEmpty else { return outcome }
        switch reason {
        case .missingField, .unknownSender: return .failed(templateId: id, reason: .emptyBody)
        default: return outcome
        }
    }

    /// DD-PAR-09 本文に何通分もつながっているとき、解析した 1 通より後ろの本文を返す。
    /// 必ず要る項目のうち、いちばん後ろにあるものの直後で切る
    static func remainder(after parsed: ParsedMail, catalog: TemplateCatalog) -> String {
        let body = TextNormalizer.normalize(parsed.mail.body)
        guard let compiled = catalog.templates.first(where: { $0.template.id == parsed.template.id }),
              let record = parsed.record else { return body }
        let needed = Set(TemplateCatalog.requiredFields(for: record.type).flatMap { $0 })
        var end = 0
        for (name, rule) in compiled.template.fields where rule.source != .subject {
            guard rule.required ?? false || needed.contains(name) else { continue }
            if let e = compiled.fieldRegexes[name]?.firstMatchEnd(in: body) { end = max(end, e) }
        }
        return (body as NSString).substring(from: end)
    }

    /// 本文から日付を取るテンプレートか（1 通に何件分あるかを日付で数えられる）
    static func hasDateInBody(_ t: MailTemplate) -> Bool {
        ["datetime", "date", "scheduledDate"].contains { name in
            guard let rule = t.fields[name] else { return false }
            return rule.source != .subject
        }
    }

    private static func parseContent(_ mail: MailInput, catalog: TemplateCatalog) -> ParseOutcome {
        // DD-PAR-08 転送されたメールは、元のメール（差出人・件名・本文）として読む
        let mail = ForwardedMail.unwrap(mail) ?? mail
        let address = SenderAddress.extract(mail.sender)
        let subject = TextNormalizer.normalize(mail.subject)
        let body = TextNormalizer.normalize(mail.body)

        if catalog.isRegisteredSender(address) {
            guard let selected = select(catalog.templates(forSender: address), subject: subject, body: body).first else {
                return .failed(templateId: nil, reason: .noTemplateForSubject)
            }
            return parse(mail, using: selected, subject: subject, body: body, catalog: catalog)
        }
        // 登録のないメールアドレスは対象外（ほかの会社のメール）
        if address.contains("@") { return .notApplicable }
        // DD-PAR-07 差出人がアドレスでないとき（連絡先の名前だけが渡るなど）は、
        // 件名・本文の条件に合うテンプレートを順に試し、最初に解析できたものを使う
        var firstFailure: ParseOutcome?
        for candidate in select(catalog.templates, subject: subject, body: body) {
            let outcome = parse(mail, using: candidate, subject: subject, body: body, catalog: catalog)
            if case .failed = outcome {
                if firstFailure == nil { firstFailure = outcome }
                continue
            }
            return outcome
        }
        if let firstFailure { return firstFailure }
        if subject.isEmpty && body.isEmpty { return .failed(templateId: nil, reason: .emptyBody) }
        return .failed(templateId: nil, reason: .unknownSender(address))
    }

    /// 選んだテンプレートで 1 通を解析する
    static func parse(_ mail: MailInput, using selected: CompiledTemplate, subject: String, body: String,
                      catalog: TemplateCatalog) -> ParseOutcome {
        let t = selected.template
        if t.action == .ignore { return .ignored(templateId: t.id) }
        guard let record = t.record, let issuer = catalog.issuer(key: t.issuer) else {
            return .failed(templateId: t.id, reason: .catalogUnavailable)
        }

        // 項目の抽出
        var fields: [String: String] = [:]
        for (name, rule) in t.fields {
            guard let regex = selected.fieldRegexes[name] else { continue }
            if let v = FieldExtractor.extract(rule, regex: regex, body: body, subject: subject) {
                fields[name] = v
            } else if rule.required ?? false {
                return .failed(templateId: t.id, reason: .missingField(name))
            }
        }

        // 種別ごとの必須項目（表 4.10）
        for group in TemplateCatalog.requiredFields(for: record.type) {
            let isAmount = group == ["amount"]
            if isAmount && record.amountRequired == false { continue }
            if !group.contains(where: { fields[$0] != nil }) {
                return .failed(templateId: t.id, reason: .missingField(group.joined(separator: "/")))
            }
        }
        if record.type == .cardSpend && record.amountRequired != false && fields["amount"] == nil {
            return .failed(templateId: t.id, reason: .missingField("amount"))
        }

        // 値の変換
        var amount: Yen?
        if let raw = fields["amount"] {
            guard let v = AmountParser.parse(raw) else {
                return .failed(templateId: t.id, reason: .invalidValue(field: "amount", raw: raw))
            }
            amount = v
        }
        func date(_ name: String) -> Result<Date?, ParseFailure> {
            guard let raw = fields[name] else { return .success(nil) }
            let formats = t.fields[name]?.formats ?? ["yyyy/M/d H:mm", "yyyy/M/d", "yyyy年M月d日"]
            guard let d = DateParser.parse(raw, formats: formats, receivedAt: mail.receivedAt) else {
                return .failure(.invalidValue(field: name, raw: raw))
            }
            return .success(d)
        }
        var dates: [String: Date] = [:]
        for name in ["datetime", "date", "scheduledDate", "redebitDate"] {
            switch date(name) {
            case .success(let d): if let d { dates[name] = d }
            case .failure(let f): return .failed(templateId: t.id, reason: f)
            }
        }

        return .parsed(ParsedMail(
            template: t, issuer: issuer, fields: fields, amount: amount,
            occurredAt: dates["datetime"] ?? dates["date"],
            scheduledDate: dates["scheduledDate"], redebitDate: dates["redebitDate"], mail: mail))
    }

    /// DD-PAR-03 テンプレートの選択（件名・本文の条件に合うものを、並び順のまま返す）
    static func select(_ candidates: [CompiledTemplate], subject: String, body: String) -> [CompiledTemplate] {
        candidates.filter { c in
            let m = c.template.match
            if let any = m.subjectContains, !any.isEmpty,
               !any.contains(where: { subject.contains(TextNormalizer.normalize($0)) }) { return false }
            if let ex = m.subjectExcludes, ex.contains(where: { subject.contains(TextNormalizer.normalize($0)) }) { return false }
            if let all = m.bodyContains, !all.allSatisfy({ body.contains(TextNormalizer.normalize($0)) }) { return false }
            return true
        }
    }
}
