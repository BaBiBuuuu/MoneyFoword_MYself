import Foundation

/// テンプレートの読込エラー（DD-TPL-03）
public struct CatalogError: Error, Equatable, Sendable, CustomStringConvertible {
    public var messages: [String]
    public var description: String { messages.joined(separator: "\n") }
}

/// 読込時にコンパイルしたテンプレート
public struct CompiledTemplate: Sendable {
    public let template: MailTemplate
    public let fieldRegexes: [String: CompiledRegex]
    public let placeholder: CompiledRegex?
    public let categoryRules: [(regex: CompiledRegex, category: String)]
}

/// DD-TPL-03 テンプレートカタログ
public struct TemplateCatalog: Sendable {
    public let issuers: [Issuer]
    /// priority の大きい順、同じなら id の順
    public let templates: [CompiledTemplate]

    /// 種別ごとに必要な項目（SDD 表 4.10）
    static func requiredFields(for type: MailTemplate.RecordType) -> [[String]] {
        switch type {
        case .cardSpend: return [["amount"], ["datetime", "date"]]
        case .deposit: return []
        case .withdrawal: return [["amount"]]
        case .debit: return [["scheduledDate"], ["amount"], ["description"]]
        case .debitFailed: return [["date"], ["amount"], ["description"], ["redebitDate"]]
        }
    }

    public static func load(from source: TemplateSource,
                            categoryKeys: Set<String> = DefaultCategories.allKeys) -> Result<TemplateCatalog, CatalogError> {
        do {
            let files = try source.templateFiles()
            let issuerData = try source.issuerFile()
            return load(templateFiles: files, issuerData: issuerData, categoryKeys: categoryKeys)
        } catch {
            return .failure(CatalogError(messages: ["テンプレートを読めません: \(error)"]))
        }
    }

    public static func load(templateFiles: [(name: String, data: Data)], issuerData: Data,
                            categoryKeys: Set<String> = DefaultCategories.allKeys) -> Result<TemplateCatalog, CatalogError> {
        var errors: [String] = []
        let decoder = JSONDecoder()
        let issuers: [Issuer]
        do {
            issuers = try decoder.decode([Issuer].self, from: issuerData)
        } catch {
            return .failure(CatalogError(messages: ["issuers.json: \(error)"]))
        }
        let issuerKeys = Set(issuers.map(\.key))

        var byId: [String: MailTemplate] = [:]
        for file in templateFiles {
            do {
                let t = try decoder.decode(MailTemplate.self, from: file.data)
                if let existing = byId[t.id], existing.version >= t.version { continue }
                byId[t.id] = t
            } catch {
                errors.append("\(file.name): JSON の形が正しくない: \(error)")
            }
        }

        var compiled: [CompiledTemplate] = []
        for t in byId.values {
            let where_ = "\(t.id)"
            if !issuerKeys.contains(t.issuer) { errors.append("\(where_): issuer \(t.issuer) がない") }
            if t.match.senders.isEmpty { errors.append("\(where_): match.senders が空") }
            var regexes: [String: CompiledRegex] = [:]
            for (name, rule) in t.fields {
                do {
                    regexes[name] = try CompiledRegex(rule.regex, dotAll: rule.dotAll ?? false)
                } catch {
                    errors.append("\(where_): fields.\(name) の正規表現をコンパイルできない")
                }
            }
            var placeholder: CompiledRegex?
            var rules: [(CompiledRegex, String)] = []
            if t.action == .record {
                guard let record = t.record else {
                    errors.append("\(where_): action が record なのに record がない")
                    continue
                }
                for group in requiredFields(for: record.type) {
                    if !group.contains(where: { t.fields[$0] != nil }) {
                        errors.append("\(where_): \(record.type.rawValue) には fields.\(group.joined(separator: " か ")) が必要")
                    }
                }
                if let p = record.merchantPlaceholderPattern {
                    do { placeholder = try CompiledRegex(p) } catch {
                        errors.append("\(where_): merchantPlaceholderPattern をコンパイルできない")
                    }
                }
                if let c = record.defaultCategory, !categoryKeys.contains(c) {
                    errors.append("\(where_): defaultCategory \(c) がない")
                }
                for r in record.categoryRules ?? [] {
                    if !categoryKeys.contains(r.category) { errors.append("\(where_): categoryRules の \(r.category) がない") }
                    do { rules.append((try CompiledRegex(r.pattern), r.category)) } catch {
                        errors.append("\(where_): categoryRules の正規表現をコンパイルできない")
                    }
                }
                if let rec = record.reconcile, byId[rec.replaces] == nil {
                    errors.append("\(where_): reconcile.replaces \(rec.replaces) がない")
                }
            }
            compiled.append(CompiledTemplate(template: t, fieldRegexes: regexes, placeholder: placeholder,
                                             categoryRules: rules.map { (regex: $0.0, category: $0.1) }))
        }
        if !errors.isEmpty { return .failure(CatalogError(messages: errors.sorted())) }
        compiled.sort {
            ($0.template.effectivePriority, $1.template.id) > ($1.template.effectivePriority, $0.template.id)
        }
        return .success(TemplateCatalog(issuers: issuers.sorted { $0.key < $1.key }, templates: compiled))
    }

    public func issuer(key: String) -> Issuer? { issuers.first { $0.key == key } }

    public func template(id: String) -> CompiledTemplate? { templates.first { $0.template.id == id } }

    /// 差出人アドレス（小文字）が、いずれかの発信元に登録されているか
    public func isRegisteredSender(_ address: String) -> Bool {
        issuers.contains { $0.senders.contains { $0.lowercased() == address } }
    }

    /// 差出人に一致するテンプレート（並び順のまま）
    public func templates(forSender address: String) -> [CompiledTemplate] {
        templates.filter { $0.template.match.senders.contains { $0.lowercased() == address } }
    }
}

/// DD-TPL-04 アプリに同梱したテンプレート
public struct BundledTemplateSource: TemplateSource {
    public init() {}

    static var directory: URL? {
        Bundle.module.url(forResource: "Templates", withExtension: nil)
    }

    public func templateFiles() throws -> [(name: String, data: Data)] {
        guard let dir = Self.directory else { throw CatalogError(messages: ["Templates フォルダがない"]) }
        let names = try FileManager.default.contentsOfDirectory(atPath: dir.path)
            .filter { $0.hasSuffix(".json") && $0 != "issuers.json" }
            .sorted()
        return try names.map { name in
            (name: name, data: try Data(contentsOf: dir.appendingPathComponent(name)))
        }
    }

    public func issuerFile() throws -> Data {
        guard let dir = Self.directory else { throw CatalogError(messages: ["Templates フォルダがない"]) }
        return try Data(contentsOf: dir.appendingPathComponent("issuers.json"))
    }
}

public extension TemplateCatalog {
    /// 同梱テンプレートを読む
    static func bundled() -> Result<TemplateCatalog, CatalogError> {
        load(from: BundledTemplateSource())
    }
}
