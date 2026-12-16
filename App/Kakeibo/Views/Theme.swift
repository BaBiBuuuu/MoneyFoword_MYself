import SwiftUI
import KakeiboCore

/// DD-UI-13 見た目の共通部品（色・アイコン・カード）
///
/// 色はシステムの色（ダークモードで自動で変わる）を使う（NFR-06）。
/// 色だけで意味を伝えず、名前・金額の文字を必ず並べる。
enum Theme {
    /// 使えるお金
    static let money = Color.teal
    /// 収入
    static let income = Color.green
    /// アプリの基本色（ボタン・タブ）
    static let brand = Color.orange

    /// 使えるお金の枠のグラデーション
    static let heroGradient = LinearGradient(colors: [Color(red: 1.0, green: 0.55, blue: 0.25), Color(red: 0.93, green: 0.27, blue: 0.47)],
                                             startPoint: .topLeading, endPoint: .bottomTrailing)
    /// マイナスのときのグラデーション
    static let heroGradientNegative = LinearGradient(colors: [Color(red: 0.55, green: 0.2, blue: 0.3), Color(red: 0.85, green: 0.15, blue: 0.2)],
                                                     startPoint: .topLeading, endPoint: .bottomTrailing)

    /// 口座ごとの色（並び順で決める）
    static func accountColor(_ index: Int, isCard: Bool) -> Color {
        let banks: [Color] = [.blue, .green, .teal, .indigo, .cyan]
        let cards: [Color] = [.pink, .purple, .orange, .red, .brown]
        let pool = isCard ? cards : banks
        return pool[abs(index) % pool.count]
    }

    /// 予算の消化率の色（80% で注意、100% で超過）
    static func budgetColor(_ rate: Double) -> Color {
        if rate >= 1 { return .red }
        if rate >= 0.8 { return .orange }
        return .teal
    }

    /// 大項目の色。初期カテゴリは key で固定し、ユーザーが作ったものは並び順で決める
    static func color(forMajorKey key: String?, sortOrder: Int) -> Color {
        let majorKey = key?.split(separator: ".").first.map { String($0) } ?? ""
        switch majorKey {
        case "food": return .orange
        case "daily": return .mint
        case "hobby": return .purple
        case "social": return .pink
        case "transport": return .blue
        case "clothing": return .indigo
        case "health": return .red
        case "car": return .cyan
        case "education": return .brown
        case "special": return .yellow
        case "utilities": return .yellow
        case "communication": return .teal
        case "housing": return .brown
        case "income": return .green
        case "cash": return .green
        case "tax": return .brown
        case "insurance": return .teal
        case "other": return .indigo
        case "uncategorized": return .gray
        default:
            let pool: [Color] = [.orange, .blue, .purple, .pink, .mint, .indigo, .cyan, .brown]
            return pool[abs(sortOrder) % pool.count]
        }
    }
}

/// アイコンと色の組
struct Look {
    var icon: String
    var color: Color
}

extension LedgerData {
    /// 大項目の名前
    func majorName(_ categoryId: UUID?) -> String {
        categories.major(of: categoryId)?.name ?? "未分類"
    }

    /// カテゴリ（の大項目）のアイコンと色
    func look(category categoryId: UUID?) -> Look {
        guard let major = categories.major(of: categoryId) else { return Look(icon: "questionmark.circle", color: .gray) }
        return Look(icon: major.icon, color: Theme.color(forMajorKey: major.key, sortOrder: major.sortOrder))
    }

    /// 取引のアイコンと色。カテゴリのない種別（振替・カード代金・入金）は種別で決める
    func look(transaction t: LedgerTransaction) -> Look {
        if t.categoryId == nil {
            switch t.type {
            case .transfer: return Look(icon: "arrow.left.arrow.right", color: .gray)
            case .cardPayment: return Look(icon: "creditcard", color: .gray)
            case .deposit: return Look(icon: "arrow.down.circle", color: Theme.income)
            default: break
            }
        }
        return look(category: t.categoryId)
    }
}

/// 色で塗った丸の中の白いアイコン
struct IconBadge: View {
    let look: Look
    var size: CGFloat = 34

    var body: some View {
        Image(systemName: look.icon)
            .font(.system(size: size * 0.45, weight: .semibold))
            .foregroundStyle(.white)
            .frame(width: size, height: size)
            .background(look.color.gradient, in: Circle())
            .accessibilityHidden(true)
    }
}

/// 横棒（0〜1 の割合）
struct RateBar: View {
    let rate: Double
    let color: Color
    var height: CGFloat = 8

    var body: some View {
        GeometryReader { g in
            ZStack(alignment: .leading) {
                Capsule().fill(Color(.tertiarySystemFill))
                Capsule().fill(color)
                    .frame(width: max(g.size.width * min(max(rate, 0), 1), rate > 0 ? height : 0))
            }
        }
        .frame(height: height)
        .accessibilityHidden(true)
    }
}

/// 角の丸い枠。tint を渡すとその色をうすく敷き、gradient を渡すとグラデーションを敷く
struct CardBox<Content: View>: View {
    let tint: Color?
    let gradient: LinearGradient?
    let content: Content

    init(tint: Color? = nil, gradient: LinearGradient? = nil, @ViewBuilder content: () -> Content) {
        self.tint = tint
        self.gradient = gradient
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) { content }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(background, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    private var background: AnyShapeStyle {
        if let gradient { return AnyShapeStyle(gradient) }
        if let tint { return AnyShapeStyle(tint.opacity(0.14)) }
        return AnyShapeStyle(Color(.secondarySystemGroupedBackground))
    }
}

/// 枠の見出し。color を渡すと、アイコンをその色の四角に入れる
struct CardTitle: View {
    let text: String
    var systemImage: String?
    var color: Color?

    var body: some View {
        HStack(spacing: 8) {
            if let systemImage {
                if let color {
                    Image(systemName: systemImage)
                        .font(.caption.weight(.bold))
                        .foregroundStyle(.white)
                        .frame(width: 24, height: 24)
                        .background(color.gradient, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                        .accessibilityHidden(true)
                } else {
                    Image(systemName: systemImage).accessibilityHidden(true)
                }
            }
            Text(text)
        }
        .font(.subheadline.weight(.semibold))
        .foregroundStyle(color == nil ? Color.secondary : Color.primary)
    }
}
