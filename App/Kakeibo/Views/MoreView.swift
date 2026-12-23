import SwiftUI
import UniformTypeIdentifiers
import KakeiboCore

/// DD-UI-08 その他（UI-05）
struct MoreView: View {
    @Environment(LedgerData.self) private var data

    var body: some View {
        List {
            EnvironmentWarning()
            Section("取込") {
                NavigationLink("取込の設定") { ImportSettingsView() }
                NavigationLink("サンプルで試す") { SampleTrialView() }
                NavigationLink("取り込んだメール") { ImportHistoryView() }
                NavigationLink { InboxView() } label: {
                    LabeledContent("未解析トレイ", value: "\(data.inbox.count) 件")
                }
                NavigationLink { NeedsInputListView() } label: {
                    LabeledContent("要入力の取引", value: "\(data.needsInput.count) 件")
                }
            }
            Section("自動で入れる") {
                NavigationLink { FixedCostsView() } label: {
                    LabeledContent("毎月の支払い", value: "\(data.fixedCosts.count) 件")
                }
                NavigationLink { MerchantRulesView() } label: {
                    LabeledContent("お店ごとのカテゴリ", value: "\(data.merchantRules.count) 件")
                }
            }
            Section("設定") {
                NavigationLink("カテゴリ") { CategoryListView() }
                NavigationLink("通知とデータ") { NotificationSettingsView() }
                NavigationLink("バックアップ") { BackupView() }
                NavigationLink("データを消す") { ResetDataView() }
            }
            Section {
                LabeledContent("バージョン", value: Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "-")
            }
        }
        .navigationTitle("その他")
    }
}

/// 取込の設定（FR-IMP-15, 16, TPL）
struct ImportSettingsView: View {
    @Environment(\.openURL) private var openURL

    var body: some View {
        let catalog = AppEnvironment.shared.catalog
        List {
            Section(header: Text("ショートカットの設定"), footer: Text("設定は最初の 1 回だけです。あとはメールが届くたびに自動で取り込みます。\n\niOS 27 では、作ったショートカットを共有して「iCloudリンクをコピー」しておくと、iPhone を替えたときや消してしまったときに、リンクを開くだけで元に戻せます。戻した直後は自動の実行が切れているので、ショートカットを開いて一番上のスイッチをオンにしてください。リンクには差出人の名前が入ることがあるので、人には渡さないでください。")) {
                Text("""
                1. iOS 27: ショートカット App で＋を押し、アクションの一覧の「オートメーション」から「メール」を選ぶ
                    iOS 26 まで: 下の「オートメーション」で＋を押し、「メール」を選ぶ
                2. 「差出人」に下の差出人アドレスを入れ、「すぐに実行」を選ぶ
                3. アクション「利用通知を取り込む」を追加し、本文・件名・差出人・受信日時に「ショートカットの入力」の各項目を割り当てる
                """)
                .font(.footnote)
                Button("ショートカット App を開く") {
                    if let url = URL(string: "shortcuts://") { openURL(url) }
                }
            }
            if let catalog {
                ForEach(catalog.issuers) { issuer in
                    Section(issuer.name) {
                        ForEach(issuer.senders, id: \.self) { sender in
                            HStack {
                                Text(sender).font(.callout.monospaced())
                                Spacer()
                                Button {
                                    UIPasteboard.general.string = sender
                                } label: { Image(systemName: "doc.on.doc") }
                                .buttonStyle(.borderless)
                                .accessibilityLabel("差出人をコピー")
                            }
                        }
                        if let guide = issuer.guide {
                            Text(guide).font(.footnote).foregroundStyle(.secondary)
                        }
                        let templates = catalog.templates.map(\.template).filter { $0.issuer == issuer.key }
                        ForEach(templates, id: \.id) { t in
                            LabeledContent(t.id, value: t.action == .ignore ? "取り込まない" : "v\(t.version)")
                                .font(.caption)
                        }
                    }
                }
            } else {
                EnvironmentWarning()
            }
        }
        .navigationTitle("取込の設定")
    }
}

/// サンプルで試す（FR-IMP-17）。実データには保存しない
struct SampleTrialView: View {
    @State private var results: [String: SampleMails.TrialResult] = [:]

    var body: some View {
        List {
            Section(footer: Text("見本のメール（架空の値）で解析を試します。家計簿には保存しません。")) {
                ForEach(SampleMails.all()) { sample in
                    VStack(alignment: .leading, spacing: 4) {
                        Text(sample.title)
                        if let r = results[sample.id] {
                            Text(r.outcome.message).font(.caption)
                            if let t = r.transaction {
                                Text("\(t.type.displayName) \(t.amountNeedsInput ? "金額なし" : t.amount.yen) \(t.merchant) \(Fmt.dateTime(t.occurredAt))")
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                        }
                    }
                    .contentShape(Rectangle())
                    .onTapGesture {
                        Task {
                            results[sample.id] = await SampleMails.trial(sample.mailInput, catalog: AppEnvironment.shared.catalog,
                                                                         now: Date())
                        }
                    }
                }
            }
        }
        .navigationTitle("サンプルで試す")
    }
}

/// カテゴリの一覧と中項目の追加（FR-CAT-01, 02）
struct CategoryListView: View {
    @Environment(LedgerData.self) private var data
    @State private var adding: LedgerCategory?
    @State private var newName = ""

    var body: some View {
        List {
            ForEach(data.majors) { major in
                Section {
                    ForEach(data.minors(of: major)) { c in Text(c.name) }
                    Button("中項目を追加") { adding = major }
                } header: {
                    Label(major.name, systemImage: major.icon)
                }
            }
        }
        .navigationTitle("カテゴリ")
        .alert("「\(adding?.name ?? "")」に中項目を追加", isPresented: Binding(get: { adding != nil }, set: { if !$0 { adding = nil } })) {
            TextField("名前", text: $newName)
            Button("追加") { add() }
            Button("キャンセル", role: .cancel) { newName = "" }
        }
    }

    private func add() {
        guard let major = adding else { return }
        let name = newName.trimmingCharacters(in: .whitespaces)
        newName = ""
        guard !name.isEmpty else { return }
        let order = (data.minors(of: major).map(\.sortOrder).max() ?? major.sortOrder) + 1
        var c = ChangeSet()
        c.upsertCategories = [LedgerCategory(name: name, parentId: major.id, kind: major.kind, sortOrder: order, icon: major.icon)]
        Task { try? await AppEnvironment.shared.store.commit(c) }
    }
}

/// 通知とデータの設定（DD-SET-01）
struct NotificationSettingsView: View {
    @AppStorage(AppSettings.Key.showAmountInNotification) private var showAmount = true
    @AppStorage(AppSettings.Key.backupReminderEnabled) private var reminder = true
    @AppStorage(AppSettings.Key.rawMailRetentionDays) private var retention = 90

    var body: some View {
        Form {
            Section(footer: Text("オフにすると、ロック画面の通知に金額を出しません。")) {
                Toggle("通知に金額を表示", isOn: $showAmount)
            }
            Section(footer: Text("最後の書き出しから 30 日たつと通知します。")) {
                Toggle("バックアップのリマインダー", isOn: $reminder)
            }
            Section(footer: Text("期間を過ぎた元メールは本文だけ消します。記録しなかったメール（対象外・未解析）は、あとで読み直せるように期間を過ぎても残します。重複の判定には影響しません。")) {
                Picker("元メールの本文を残す期間", selection: $retention) {
                    Text("30 日").tag(30)
                    Text("90 日").tag(90)
                    Text("1 年").tag(365)
                    Text("消さない").tag(0)
                }
            }
            Section {
                Button("通知の設定を開く") {
                    if let url = URL(string: UIApplication.openNotificationSettingsURLString) {
                        UIApplication.shared.open(url)
                    }
                }
            }
        }
        .navigationTitle("通知とデータ")
        .onChange(of: reminder) { _, _ in Task { await AppEnvironment.shared.runMaintenance() } }
    }
}

/// DD-UI-12 データを消す（FR-BAK-05）
struct ResetDataView: View {
    @State private var pending: MaintenanceUseCase.ResetScope?
    @State private var message: String?

    var body: some View {
        Form {
            Section(footer: Text("取引・取り込んだメールの記録・残高の補正を消します。口座・カード（締め日など）・カテゴリ・タグ・予算・毎月の支払い・お店ごとのカテゴリの設定は残ります。本番の使い始めに。")) {
                Button("取引を消す", role: .destructive) { pending = .transactions }
            }
            Section(footer: Text("口座・カードや設定も含めて、すべて消します。アプリを入れたばかりの状態に戻ります。")) {
                Button("すべて消す", role: .destructive) { pending = .everything }
            }
            Section(footer: Text("消したデータは元に戻せません。心配なら先に「バックアップ」で書き出してください。ショートカットの設定はそのまま使えます。")) {
                NavigationLink("バックアップ") { BackupView() }
            }
            if let message { Text(message) }
        }
        .navigationTitle("データを消す")
        .confirmationDialog(confirmTitle, isPresented: Binding(get: { pending != nil }, set: { if !$0 { pending = nil } }),
                            titleVisibility: .visible) {
            Button("消す", role: .destructive) { Task { await run() } }
        } message: {
            Text("元に戻せません。")
        }
    }

    private var confirmTitle: String {
        switch pending {
        case .transactions: return "取引をすべて消しますか？"
        case .everything: return "すべてのデータを消しますか？"
        case nil: return ""
        }
    }

    private func run() async {
        guard let scope = pending else { return }
        pending = nil
        do {
            try await AppEnvironment.shared.maintenance.reset(scope)
            message = "消しました"
        } catch {
            message = "消せませんでした: \(error.localizedDescription)"
        }
    }
}

/// DD-BAK-01, 02 バックアップと CSV（FR-BAK-01〜03）
struct BackupView: View {
    @Environment(LedgerData.self) private var data
    @State private var exported: URL?
    @State private var csv: URL?
    @State private var importing = false
    @State private var pending: BackupSnapshot?
    @State private var message: String?

    var body: some View {
        Form {
            Section(header: Text("書き出し"), footer: Text("JSON はすべてのデータ（元メールを含む）です。ファイル App や iCloud Drive に保存してください。")) {
                Button("バックアップ（JSON）を作る") { Task { await makeJSON() } }
                if let exported {
                    ShareLink(item: exported) { Label(exported.lastPathComponent, systemImage: "square.and.arrow.up") }
                }
                Button("取引の CSV を作る") { Task { await makeCSV() } }
                if let csv {
                    ShareLink(item: csv) { Label(csv.lastPathComponent, systemImage: "square.and.arrow.up") }
                }
                if let last = AppSettings.lastBackupExportAt {
                    LabeledContent("最後に作った日時", value: Fmt.dateTime(last))
                }
            }
            Section(header: Text("読み込み"), footer: Text("読み込むと、今のデータはすべて置き換わります。")) {
                Button("バックアップから復元", role: .destructive) { importing = true }
            }
            if let message { Text(message) }
        }
        .navigationTitle("バックアップ")
        .fileImporter(isPresented: $importing, allowedContentTypes: [.json]) { result in
            switch result {
            case .success(let url): load(url)
            case .failure(let e): message = "読めませんでした: \(e.localizedDescription)"
            }
        }
        .confirmationDialog(confirmTitle, isPresented: Binding(get: { pending != nil }, set: { if !$0 { pending = nil } }),
                            titleVisibility: .visible) {
            Button("置き換える", role: .destructive) { Task { await restore() } }
        }
    }

    private var confirmTitle: String {
        guard let p = pending else { return "" }
        return "\(Fmt.dateTime(p.exportedAt)) のバックアップ（取引 \(p.transactions.count) 件）で、今のデータをすべて置き換えますか？"
    }

    private func makeJSON() async {
        do {
            let snapshot = try await AppEnvironment.shared.store.snapshot(exportedAt: Date().flooredToSecond)
            let url = FileManager.default.temporaryDirectory.appending(path: "kakeibo-backup-\(Fmt.file(Date())).json")
            try BackupCodec.encode(snapshot).write(to: url, options: [.atomic, .completeFileProtection])
            exported = url
            AppSettings.lastBackupExportAt = Date()
            await AppEnvironment.shared.runMaintenance()
        } catch {
            message = "書き出せませんでした: \(error.localizedDescription)"
        }
    }

    private func makeCSV() async {
        let url = FileManager.default.temporaryDirectory.appending(path: "kakeibo-\(Fmt.file(Date())).csv")
        do {
            // 画面のデータは一部の取引だけなので、保存先から全件を読む
            let all = try await AppEnvironment.shared.store.transactions(.all)
            let d = CSVExporter.export(transactions: all, accounts: data.accounts, categories: data.categories,
                                       tags: data.tags, now: Date(), calendar: data.calendar)
            try d.write(to: url, options: [.atomic, .completeFileProtection])
            csv = url
        } catch {
            message = "書き出せませんでした: \(error.localizedDescription)"
        }
    }

    private func load(_ url: URL) {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        guard let d = try? Data(contentsOf: url) else {
            message = "ファイルを読めませんでした"
            return
        }
        switch BackupCodec.decode(d) {
        case .success(let s): pending = s
        case .failure(.unsupportedVersion(let v)): message = "新しい形式（版 \(v)）のため読めません。アプリを更新してください。"
        case .failure(.corrupted): message = "バックアップの形式が正しくありません"
        }
    }

    private func restore() async {
        guard let s = pending else { return }
        pending = nil
        do {
            try await AppEnvironment.shared.store.replaceAll(s)
            message = "復元しました（取引 \(s.transactions.count) 件）"
        } catch {
            message = "復元できませんでした: \(error.localizedDescription)"
        }
    }
}
