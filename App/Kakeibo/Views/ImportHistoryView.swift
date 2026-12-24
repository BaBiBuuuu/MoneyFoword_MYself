import SwiftUI
import KakeiboCore

/// DD-UI-14 取り込んだメール（UI-05, FR-IMP-24）
///
/// ショートカットからの呼び出しと、受け取ったメールをすべて出す。記録しなかったメールは、もう一度読める。
struct ImportHistoryView: View {
    @State private var log: [ImportLogEntry] = []
    @State private var raws: [RawMail] = []

    var body: some View {
        List {
            Section {
                if log.isEmpty {
                    Text("まだありません").foregroundStyle(.secondary)
                }
                ForEach(log) { e in
                    NavigationLink { ImportLogDetailView(entry: e) { Task { await reload() } } } label: {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(Fmt.dateTime(e.calledAt)).font(.caption).foregroundStyle(.secondary)
                            Text(Self.subjectLine(e.subjects)).lineLimit(2)
                            Text(e.message ?? "途中で止まりました")
                                .font(.caption)
                                .foregroundStyle(e.message == nil ? Color.red : Color.secondary)
                            if e.bodyLength == 0 {
                                Text("本文が空のまま届きました").font(.caption).foregroundStyle(.orange)
                            }
                        }
                    }
                }
            } header: {
                Text("ショートカットからの呼び出し")
            } footer: {
                Text("ショートカットがアプリを呼ぶたびに 1 行増えます（最近 50 回）。届いたメールの控えも残るので、開いて「もう一度読む」を押せます。途中で止まったものは、次にアプリを開いたときに自動でもう一度取り込みます。メールが届いたのにここに行がなければ、ショートカットからアプリまで届いていません。")
            }

            Section {
                if raws.isEmpty {
                    Text("まだありません").foregroundStyle(.secondary)
                }
                ForEach(raws) { r in
                    NavigationLink { RawMailDetailView(raw: r) { Task { await reload() } } } label: {
                        RawMailRow(raw: r)
                    }
                }
            } header: {
                Text("受け取ったメール")
            } footer: {
                Text("「対象外」は家計簿に関係ないと判断したメールです。間違って対象外になったメールは、開いて「もう一度読む」を押してください。")
            }
        }
        .navigationTitle("取り込んだメール")
        .task { await reload() }
        .refreshable { await reload() }
    }

    private func reload() async {
        log = ImportLog.entries()
        let all = (try? await AppEnvironment.shared.store.rawMails(inboxOnly: false)) ?? []
        raws = all.sorted { $0.receivedAt > $1.receivedAt }
    }

    static func subjectLine(_ subjects: [String]) -> String {
        guard let first = subjects.first else { return "（件名なし）" }
        return subjects.count > 1 ? "\(first) ほか \(subjects.count - 1) 通" : first
    }

    static func subjects(_ raw: RawMail) -> [String] {
        raw.subject.split(whereSeparator: \.isNewline).map(String.init).filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
    }
}

/// ショートカットからの呼び出し 1 回分の中身。控えのメールをもう一度読める（DD-INT-02）
private struct ImportLogDetailView: View {
    let entry: ImportLogEntry
    var onChange: () -> Void = {}
    @State private var asking = false
    @State private var resultMessage: String?
    @State private var working = false

    var body: some View {
        List {
            Section {
                LabeledContent("呼ばれた日時", value: Fmt.dateTime(entry.calledAt))
                LabeledContent("受信日時", value: Fmt.dateTime(entry.receivedAt))
                LabeledContent("本文", value: "\(entry.bodyLength) 文字")
                Text(entry.message ?? "途中で止まりました")
                    .font(.footnote)
                    .foregroundStyle(entry.message == nil ? Color.red : Color.secondary)
            }
            if entry.mail != nil {
                Section(footer: Text("控えのメールを今の読み方でもう一度読みます。もう記録してあるメールは二重になりません。")) {
                    Button {
                        asking = true
                    } label: {
                        if working { ProgressView() } else { Label("もう一度読む", systemImage: "arrow.clockwise") }
                    }
                    .disabled(working)
                }
                Section("差出人") { Text(entry.sender ?? "").textSelection(.enabled) }
                Section("件名") { Text(entry.subject ?? "").textSelection(.enabled) }
                Section("本文") { Text(entry.body ?? "").font(.footnote).textSelection(.enabled) }
            } else {
                Section {
                    Text("前の版の記録なので、メールの控えはありません。").foregroundStyle(.secondary)
                }
            }
        }
        .navigationTitle("呼び出し")
        .navigationBarTitleDisplayMode(.inline)
        .confirmationDialog("このメールをもう一度読みますか？", isPresented: $asking, titleVisibility: .visible) {
            Button("もう一度読む") { Task { await reread() } }
            Button("キャンセル", role: .cancel) {}
        }
        .alert("結果", isPresented: Binding(get: { resultMessage != nil }, set: { if !$0 { resultMessage = nil } })) {
            Button("OK") { resultMessage = nil }
        } message: {
            Text(resultMessage ?? "")
        }
    }

    private func reread() async {
        guard let mail = entry.mail else { return }
        working = true
        await AppEnvironment.shared.prepare()
        let outcome = await AppEnvironment.shared.importService.importMail(mail)
        working = false
        ImportLog.finish(entry.id, message: outcome.message)
        resultMessage = outcome == .duplicate ? "このメールは、もう取り込んであります。対象外になっていたら「受け取ったメール」から開いて読み直してください" : outcome.message
        onChange()
    }
}

/// 受け取ったメール 1 行
private struct RawMailRow: View {
    let raw: RawMail

    var body: some View {
        HStack(spacing: 12) {
            IconBadge(look: RawMailDetailView.look(raw), size: 30)
            VStack(alignment: .leading, spacing: 3) {
                Text(ImportHistoryView.subjectLine(ImportHistoryView.subjects(raw))).lineLimit(2)
                Text("\(Fmt.dateTime(raw.receivedAt)) · \(RawMailDetailView.resultName(raw))")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }
}

/// 受け取ったメールの中身と「もう一度読む」
struct RawMailDetailView: View {
    let raw: RawMail
    var onChange: () -> Void = {}
    @State private var asking = false
    @State private var resultMessage: String?
    @State private var working = false

    var body: some View {
        List {
            Section {
                LabeledContent("結果", value: Self.resultName(raw))
                if let reason = raw.failureReason {
                    Text(reason).font(.footnote).foregroundStyle(.secondary)
                }
                LabeledContent("受信日時", value: Fmt.dateTime(raw.receivedAt))
            }
            if Self.canReread(raw) {
                Section(footer: Text("今の読み方でもう一度読みます。まとめて届いたメールは 1 通ずつに分けて読みます。")) {
                    Button {
                        asking = true
                    } label: {
                        if working { ProgressView() } else { Label("もう一度読む", systemImage: "arrow.clockwise") }
                    }
                    .disabled(working)
                }
            }
            Section("差出人") { Text(raw.sender).textSelection(.enabled) }
            Section("件名") { Text(raw.subject).textSelection(.enabled) }
            Section("本文") {
                Text(raw.body ?? "（保存期間を過ぎたため、本文は消えています）")
                    .font(.footnote)
                    .textSelection(.enabled)
            }
        }
        .navigationTitle("メール")
        .navigationBarTitleDisplayMode(.inline)
        .confirmationDialog("このメールをもう一度読みますか？", isPresented: $asking, titleVisibility: .visible) {
            Button("もう一度読む") { Task { await reread() } }
            Button("キャンセル", role: .cancel) {}
        } message: {
            Text("同じ取引を手で入れていた場合は、二重になることがあります。そのときは片方を消してください。")
        }
        .alert("結果", isPresented: Binding(get: { resultMessage != nil }, set: { if !$0 { resultMessage = nil } })) {
            Button("OK") { resultMessage = nil }
        } message: {
            Text(resultMessage ?? "")
        }
    }

    private func reread() async {
        working = true
        let outcome = await AppEnvironment.shared.importService.reread(rawMailId: raw.id)
        working = false
        switch outcome {
        case .duplicate: resultMessage = "新しく記録するものはありませんでした（もう記録してあるか、内容が見つかりません）"
        case .failed(.notRereadable): resultMessage = ParseFailure.notRereadable.description
        default: resultMessage = outcome.message
        }
        onChange()
    }

    static func canReread(_ raw: RawMail) -> Bool {
        raw.result != .success && raw.body != nil
    }

    static func resultName(_ raw: RawMail) -> String {
        switch raw.result {
        case .success: return "記録しました"
        case .ignored: return raw.isResolved ? "対象外（読み直し済み）" : "対象外"
        case .failed: return raw.isResolved ? "未解析（処理済み）" : "未解析"
        }
    }

    static func look(_ raw: RawMail) -> Look {
        switch raw.result {
        case .success: return Look(icon: "checkmark", color: .green)
        case .ignored: return Look(icon: "minus", color: raw.isResolved ? .gray : .indigo)
        case .failed: return Look(icon: "exclamationmark", color: raw.isResolved ? .gray : .orange)
        }
    }
}
