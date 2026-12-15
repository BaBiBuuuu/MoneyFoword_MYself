import Foundation

/// DD-DOM-03 カテゴリの種類
public enum CategoryKind: String, Codable, Sendable {
    case expense
    case income
}

/// DD-DOM-03 2 階層のカテゴリ（FR-CAT-01）
public struct Category: Identifiable, Codable, Hashable, Sendable {
    public var id: UUID
    /// 初期カテゴリの識別子（例 "food.convenience"）。ユーザーが作ったものは nil
    public var key: String?
    public var name: String
    /// 親（大項目）。大項目なら nil
    public var parentId: UUID?
    public var kind: CategoryKind
    public var sortOrder: Int
    /// SF Symbols の名前
    public var icon: String

    public init(id: UUID = UUID(), key: String? = nil, name: String, parentId: UUID? = nil,
                kind: CategoryKind = .expense, sortOrder: Int = 0, icon: String = "circle") {
        self.id = id
        self.key = key
        self.name = name
        self.parentId = parentId
        self.kind = kind
        self.sortOrder = sortOrder
        self.icon = icon
    }

    public var isMajor: Bool { parentId == nil }
}

public extension UUID {
    /// 文字列から決まった UUID を作る（SHA-256 の先頭 16 バイト。版 5 相当のビットを立てる）
    static func deterministic(from text: String) -> UUID {
        var bytes = Array(SHA256.hash(Array(text.utf8)).prefix(16))
        bytes[6] = (bytes[6] & 0x0F) | 0x50
        bytes[8] = (bytes[8] & 0x3F) | 0x80
        let t = (bytes[0], bytes[1], bytes[2], bytes[3], bytes[4], bytes[5], bytes[6], bytes[7],
                 bytes[8], bytes[9], bytes[10], bytes[11], bytes[12], bytes[13], bytes[14], bytes[15])
        return UUID(uuid: t)
    }
}

/// DD-DOM-03 初期カテゴリ（SRS 付録 A）。ID は key から決まる
public enum DefaultCategories {
    public static let uncategorizedKey = "uncategorized"
    public static let incomeOtherKey = "income.other"
    public static let cardPaymentKey = "cash.cardpayment"

    private struct Major {
        let key: String
        let name: String
        let icon: String
        let kind: CategoryKind
        let minors: [(String, String)]
    }

    private static let table: [Major] = [
        Major(key: "food", name: "食費", icon: "fork.knife", kind: .expense, minors: [
            ("groceries", "食料品"), ("dining", "外食"), ("cafe", "カフェ"), ("convenience", "コンビニ"), ("other", "その他食費")]),
        Major(key: "daily", name: "日用品", icon: "basket", kind: .expense, minors: [
            ("goods", "日用品"), ("drugstore", "ドラッグストア"), ("other", "その他日用品")]),
        Major(key: "hobby", name: "趣味・娯楽", icon: "gamecontroller", kind: .expense, minors: [
            ("books", "本"), ("media", "映画・音楽・ゲーム"), ("travel", "旅行"), ("other", "その他趣味・娯楽")]),
        Major(key: "social", name: "交際費", icon: "person.2", kind: .expense, minors: [
            ("party", "交際費"), ("gift", "プレゼント")]),
        Major(key: "transport", name: "交通費", icon: "tram", kind: .expense, minors: [
            ("train", "電車"), ("bus", "バス"), ("taxi", "タクシー"), ("flight", "飛行機"), ("other", "その他交通費")]),
        Major(key: "clothing", name: "衣服・美容", icon: "tshirt", kind: .expense, minors: [
            ("clothes", "衣服"), ("hair", "美容院"), ("cosmetics", "化粧品")]),
        Major(key: "health", name: "健康・医療", icon: "cross.case", kind: .expense, minors: [
            ("hospital", "病院"), ("medicine", "薬"), ("fitness", "フィットネス")]),
        Major(key: "car", name: "自動車", icon: "car", kind: .expense, minors: [
            ("gas", "ガソリン"), ("parking", "駐車場"), ("insurance", "自動車保険"), ("toll", "高速料金")]),
        Major(key: "education", name: "教養・教育", icon: "book", kind: .expense, minors: [
            ("books", "書籍"), ("lessons", "習い事"), ("tuition", "学費")]),
        Major(key: "special", name: "特別な支出", icon: "star", kind: .expense, minors: [
            ("furniture", "家具・家電"), ("ceremony", "冠婚葬祭")]),
        Major(key: "cash", name: "現金・カード", icon: "creditcard", kind: .expense, minors: [
            ("atm", "ATM引き出し"), ("cardpayment", "カード引き落とし"), ("unknown", "使途不明金")]),
        Major(key: "utilities", name: "水道・光熱費", icon: "bolt", kind: .expense, minors: [
            ("electricity", "電気代"), ("gas", "ガス・灯油代"), ("water", "水道代")]),
        Major(key: "communication", name: "通信費", icon: "iphone", kind: .expense, minors: [
            ("mobile", "携帯電話"), ("internet", "インターネット"), ("broadcast", "放送視聴料")]),
        Major(key: "housing", name: "住宅", icon: "house", kind: .expense, minors: [
            ("rent", "家賃・地代"), ("loan", "ローン返済"), ("management", "管理費")]),
        Major(key: "tax", name: "税・社会保障", icon: "building.columns", kind: .expense, minors: [
            ("income", "所得税・住民税"), ("pension", "年金保険料"), ("health", "健康保険")]),
        Major(key: "insurance", name: "保険", icon: "shield", kind: .expense, minors: [
            ("life", "生命保険"), ("medical", "医療保険")]),
        Major(key: "other", name: "その他", icon: "ellipsis.circle", kind: .expense, minors: [
            ("allowance", "仕送り"), ("business", "事業経費"), ("misc", "雑費")]),
        Major(key: "uncategorized", name: "未分類", icon: "questionmark.circle", kind: .expense, minors: []),
        Major(key: "income", name: "収入", icon: "yensign.circle", kind: .income, minors: [
            ("salary", "給与"), ("bonus", "賞与"), ("business", "事業・副業"), ("other", "その他入金")])
    ]

    public static func id(forKey key: String) -> UUID {
        UUID.deterministic(from: "kakeibo.category." + key)
    }

    /// 全初期カテゴリ（大項目のあとにその中項目が並ぶ）
    public static let all: [Category] = {
        var result: [Category] = []
        for (majorIndex, major) in table.enumerated() {
            let majorId = id(forKey: major.key)
            result.append(Category(id: majorId, key: major.key, name: major.name, parentId: nil,
                                   kind: major.kind, sortOrder: majorIndex * 100, icon: major.icon))
            for (minorIndex, minor) in major.minors.enumerated() {
                let key = major.key + "." + minor.0
                result.append(Category(id: id(forKey: key), key: key, name: minor.1, parentId: majorId,
                                       kind: major.kind, sortOrder: majorIndex * 100 + minorIndex + 1, icon: major.icon))
            }
        }
        return result
    }()

    public static var allKeys: Set<String> { Set(all.compactMap { $0.key }) }
}

public extension Array where Element == Category {
    func category(id: UUID?) -> Category? {
        guard let id else { return nil }
        return first { $0.id == id }
    }

    func category(key: String) -> Category? {
        first { $0.key == key }
    }

    /// 大項目を返す（大項目ならそのもの）
    func major(of id: UUID?) -> Category? {
        guard let c = category(id: id) else { return nil }
        if let parent = c.parentId { return category(id: parent) ?? c }
        return c
    }

    /// 「大項目/中項目」の表示名（DD-NTC-01）
    func pathName(of id: UUID?) -> String {
        guard let c = category(id: id) else { return "未分類" }
        if let parent = c.parentId, let p = category(id: parent) {
            return p.name + "/" + c.name
        }
        return c.name
    }
}
