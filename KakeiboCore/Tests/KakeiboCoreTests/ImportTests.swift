import XCTest
@testable import KakeiboCore

/// DD-IMP-01〜03、DD-NTC-01（KakeiboCore 内の結合。保存先はメモリ）
final class ImportTests: XCTestCase {
    var store: InMemoryLedgerStore!
    var notifier: RecordingNotifier!
    var now = jst("2026-12-15 09:00")

    override func setUp() {
        store = InMemoryLedgerStore()
        notifier = RecordingNotifier()
    }

    func useCase(catalog: TemplateCatalog? = Fixtures.catalog, showAmount: Bool = true) -> ImportUseCase {
        ImportUseCase(store: store, notifier: notifier, clock: FixedClock(now: now), catalog: catalog,
                      settings: { CoreSettings(showAmountInNotification: showAmount) })
    }

    func allTransactions() async throws -> [Transaction] {
        try await store.transactions(.all).sorted { $0.createdAt < $1.createdAt }
    }

    func test_UT062_Oliveのメールを取り込んで記録し通知する() async throws {
        let outcome = await useCase().execute(Fixtures.sample("smbc-card-usage"))
        guard case .recorded(let id, let summary, let needsInput) = outcome else { return XCTFail("\(outcome)") }
        XCTAssertFalse(needsInput)
        XCTAssertEqual(summary, "Olive/クレジット 500円 モバイルPASMOチャージ")
        XCTAssertEqual(outcome.message, "記録しました: Olive/クレジット 500円 モバイルPASMOチャージ")
        let t = try await store.transaction(id: id)
        XCTAssertEqual(t?.amount, 500)
        XCTAssertNotNil(t?.rawMailId)
        let raw = try await store.rawMail(id: t!.rawMailId!)
        XCTAssertEqual(raw?.result, .success)
        XCTAssertEqual(raw?.transactionId, id)
        XCTAssertEqual(raw?.templateId, "smbc-card-usage")
        let accounts = try await store.accounts()
        XCTAssertEqual(accounts.map(\.name), ["Olive/クレジット"])
        let notices = await notifier.recorded
        XCTAssertEqual(notices, [RecordedNotice(transactionId: id, title: "Olive/クレジット",
                                                body: "500円 モバイルPASMOチャージ → 未分類", needsInput: false)])
        let commits = await store.commitCount
        XCTAssertEqual(commits, 1)
    }

    func test_UT063_同じメールは重複として何もしない() async throws {
        let uc = useCase()
        _ = await uc.execute(Fixtures.sample("smbc-card-usage"))
        let second = await uc.execute(Fixtures.sample("smbc-card-usage"))
        XCTAssertEqual(second, .duplicate)
        XCTAssertEqual(second.message, "取込済みのメールです")
        let txs = try await allTransactions()
        XCTAssertEqual(txs.count, 1)
        let raws = try await store.rawMails(inboxOnly: false)
        XCTAssertEqual(raws.count, 1)
    }

    func test_UT064_通知の金額を隠す設定() async throws {
        _ = await useCase(showAmount: false).execute(Fixtures.sample("smbc-card-usage"))
        let notices = await notifier.recorded
        XCTAssertEqual(notices.first?.body, "モバイルPASMOチャージ → 未分類")
    }

    func test_UT065_振込入金は金額要入力で記録して入力を促す() async throws {
        let outcome = await useCase().execute(Fixtures.sample("smbc-deposit"))
        guard case .recorded(_, let summary, true) = outcome else { return XCTFail("\(outcome)") }
        XCTAssertEqual(summary, "三井住友銀行 振込入金")
        XCTAssertEqual(outcome.message, "記録しました（金額・店名を入力してください）: 三井住友銀行 振込入金")
        let notices = await notifier.recorded
        XCTAssertEqual(notices.first?.body, "振込入金がありました。長押しして金額を入力してください")
        XCTAssertEqual(notices.first?.needsInput, true)
    }

    func test_UT066_一定金額到達は対象外としてログだけ残す() async throws {
        let outcome = await useCase().execute(Fixtures.sample("smbc-card-threshold"))
        XCTAssertEqual(outcome, .ignored)
        let raws = try await store.rawMails(inboxOnly: false)
        XCTAssertEqual(raws.map(\.result), [.ignored])
        XCTAssertEqual(raws.first?.templateId, "smbc-card-threshold")
        let txs = try await allTransactions()
        XCTAssertTrue(txs.isEmpty)
        let recorded = await notifier.recorded
        let unparsed = await notifier.unparsed
        XCTAssertTrue(recorded.isEmpty)
        XCTAssertTrue(unparsed.isEmpty)
    }

    func test_UT067_解析できないメールは未解析トレイに入れて通知する() async throws {
        let m = Fixtures.mail(subject: "キャンペーンのお知らせ", body: "本文")
        let outcome = await useCase().execute(m)
        XCTAssertEqual(outcome, .failed(reason: .noTemplateForSubject))
        XCTAssertEqual(outcome.message, "解析できませんでした。未解析トレイを確認してください")
        let inbox = try await store.rawMails(inboxOnly: true)
        XCTAssertEqual(inbox.count, 1)
        XCTAssertEqual(inbox.first?.failureReason, "対応するテンプレートがありません")
        XCTAssertEqual(inbox.first?.body, "本文")
        let unparsed = await notifier.unparsed
        XCTAssertEqual(unparsed, [UnparsedNotice(rawMailId: inbox[0].id, title: "未解析のメールがあります", body: "キャンペーンのお知らせ")])
    }

    func test_UT068_テンプレートを読めていなければ失敗として残す() async throws {
        let outcome = await useCase(catalog: nil).execute(Fixtures.sample("smbc-card-usage"))
        XCTAssertEqual(outcome, .failed(reason: .catalogUnavailable))
        let inbox = try await store.rawMails(inboxOnly: true)
        XCTAssertEqual(inbox.count, 1)
    }

    func test_UT069_保存に失敗したら取引を残さず未解析に回す() async throws {
        await store.setFailNextCommit(true)
        let outcome = await useCase().execute(Fixtures.sample("smbc-card-usage"))
        guard case .failed(.storeError) = outcome else { return XCTFail("\(outcome)") }
        let txs = try await allTransactions()
        XCTAssertTrue(txs.isEmpty)
        let inbox = try await store.rawMails(inboxOnly: true)
        XCTAssertEqual(inbox.count, 1)
        XCTAssertNil(inbox.first?.transactionId)
    }

    func test_UT070_確報で速報を確定する() async throws {
        let uc = useCase()
        guard case .recorded(let pid, _, _) = await uc.execute(Fixtures.sample("jre-card-sokuho")) else { return XCTFail() }
        let outcome = await uc.execute(Fixtures.sample("jre-card-kakuho"))
        guard case .reconciled(let id, let summary) = outcome else { return XCTFail("\(outcome)") }
        XCTAssertEqual(id, pid)
        XCTAssertEqual(summary, "JRE CARD 980円 アトレテスト店")
        let txs = try await allTransactions()
        XCTAssertEqual(txs.count, 1)
        XCTAssertEqual(txs[0].status, .confirmed)
        XCTAssertEqual(txs[0].amount, 980)
        XCTAssertEqual(txs[0].effectiveAt, jst("2026-12-10 18:31"))
        let notices = await notifier.recorded
        XCTAssertEqual(notices.last?.body, "確定 980円 アトレテスト店")
    }

    func test_UT136_転送されたメールを記録し元のメールと二重にしない() async throws {
        let uc = useCase()
        let original = Fixtures.sample("jre-card-sokuho")
        func forwarded(at: Date) -> MailInput {
            MailInput(body: "---------- 転送メッセージ ---------\nFrom: 株式会社ビューカード <viewcard@mail.viewsnet.jp>\n"
                        + "Subject: \(original.subject)\nTo: <me@example.com>\n\n" + original.body,
                      subject: "Fwd: " + original.subject, sender: "テスト <me@example.com>", receivedAt: at)
        }
        // 転送だけが届いたときは記録する
        let first = await uc.execute(forwarded(at: jst("2026-12-10 19:00")))
        guard case .recorded(let id, _, _) = first else { return XCTFail("\(first)") }
        var txs = try await allTransactions()
        XCTAssertEqual(txs.count, 1)
        XCTAssertEqual(txs[0].templateId, "jre-card-sokuho")
        XCTAssertEqual(txs[0].amount, 1_000)
        // 同じメールを別の時刻にもう一度転送しても、元のメールが届いても二重にしない
        let again = await uc.execute(forwarded(at: jst("2026-12-10 19:30")))
        XCTAssertEqual(again, .duplicate)
        let raws = try await store.rawMails(inboxOnly: false)
        XCTAssertTrue(raws.contains { $0.result == .ignored && $0.failureReason?.contains("転送") == true })
        // 転送のあとに元のメールが届いても二重にしない
        let late = await uc.execute(original)
        XCTAssertEqual(late, .duplicate)
        txs = try await allTransactions()
        XCTAssertEqual(txs.map(\.id), [id])
    }

    func test_UT137_元のメールのあとに転送が届いても二重にしない() async throws {
        let uc = useCase()
        let original = Fixtures.sample("jre-card-sokuho")
        guard case .recorded = await uc.execute(original) else { return XCTFail() }
        let fwd = MailInput(body: "転送されたメッセージ:\n\n差出人: 株式会社ビューカード <viewcard@mail.viewsnet.jp>\n件名: \(original.subject)\n\n" + original.body,
                            subject: "Fwd: " + original.subject, sender: "me@example.com", receivedAt: jst("2026-12-10 21:00"))
        let outcome = await uc.execute(fwd)
        XCTAssertEqual(outcome, .duplicate)
        // 転送が絡まない 2 通目は、今までどおり別の取引として記録する（同じ時刻・金額の買い物が 2 回あることもある）
        var second = original
        second.receivedAt = jst("2026-12-10 21:30")
        guard case .recorded = await uc.execute(second) else { return XCTFail() }
        let txs = try await allTransactions()
        XCTAssertEqual(txs.count, 2)
    }

    func test_UT071_速報がなければ確報を新しく記録する() async throws {
        let outcome = await useCase().execute(Fixtures.sample("jre-card-kakuho"))
        guard case .recorded = outcome else { return XCTFail("\(outcome)") }
        let txs = try await allTransactions()
        XCTAssertEqual(txs.first?.status, .confirmed)
    }

    func test_UT072_未済通知で引落を未済にする() async throws {
        let uc = useCase()
        _ = await uc.execute(Fixtures.sample("smbc-card-usage"))     // カード（内容名あり）を作る
        guard case .recorded(let debitId, _, _) = await uc.execute(Fixtures.sample("smbc-debit-notice")) else { return XCTFail() }
        let debit = try await store.transaction(id: debitId)
        XCTAssertEqual(debit?.type, .cardPayment)
        let outcome = await uc.execute(Fixtures.sample("smbc-debit-failed"))
        guard case .debitFailed(let id, let summary) = outcome else { return XCTFail("\(outcome)") }
        XCTAssertEqual(id, debitId)
        XCTAssertEqual(summary, "三井住友銀行 52,000円 ミツイスミトモカード（再引落 1/5）")
        let t = try await store.transaction(id: id)
        XCTAssertEqual(t?.status, .failed)
        XCTAssertEqual(t?.occurredAt, jst("2027-01-05"))
    }

    func test_UT073_未済通知に一致する引落がなければ未解析() async throws {
        let outcome = await useCase().execute(Fixtures.sample("smbc-debit-failed"))
        XCTAssertEqual(outcome, .failed(reason: .noMatchingDebit))
        let inbox = try await store.rawMails(inboxOnly: true)
        XCTAssertEqual(inbox.first?.templateId, "smbc-debit-failed")
    }

    func test_UT074_未登録のアドレスは対象外_名前で判別できなければ未解析トレイ() async throws {
        let uc = useCase()
        let outcome = await uc.execute(Fixtures.mail(sender: "news@example.com", body: "x"))
        XCTAssertEqual(outcome, .ignored)
        var unparsed = await notifier.unparsed
        XCTAssertTrue(unparsed.isEmpty)
        let named = await uc.execute(Fixtures.mail(sender: "お店", subject: "キャンペーンのお知らせ", body: "x"))
        XCTAssertEqual(named, .failed(reason: .unknownSender("お店")))
        unparsed = await notifier.unparsed
        XCTAssertEqual(unparsed.count, 1)
        let inbox = try await store.rawMails(inboxOnly: true)
        XCTAssertEqual(inbox.map(\.sender), ["お店"])
    }

    func test_UT128_まとめて渡ったメールから対象の分だけ記録する() async throws {
        // 2026-12-16 に実機で起きた形: 4 通が 1 回で渡り、差出人・件名・本文が全員分つながる（架空の値）
        let olive = Fixtures.sample("smbc-card-usage")
        let deposit = Fixtures.sample("smbc-deposit")
        let batch = MailInput(
            body: "お知らせの本文です。\n\n" + olive.body + "\n\nセールのご案内です。\n\n" + deposit.body,
            subject: "お知らせ\n" + olive.subject + "\nセールのご案内\n" + deposit.subject,
            sender: "news@example.com\nstatement@vpass.ne.jp\nshop@example.jp\nSMBC_service@dn.smbc.co.jp",
            receivedAt: jst("2026-12-16 18:52"))
        let uc = useCase()
        let outcome = await uc.execute(batch)
        guard case .recorded(_, let summary, _) = outcome else { return XCTFail("\(outcome)") }
        XCTAssertEqual(summary, "Olive/クレジット 500円 モバイルPASMOチャージ")
        let txs = try await allTransactions()
        XCTAssertEqual(Set(txs.map(\.type)), [.cardSpend, .deposit])
        XCTAssertEqual(txs.first { $0.type == .deposit }?.amountNeedsInput, true)
        let raws = try await store.rawMails(inboxOnly: false)
        XCTAssertEqual(raws.count, 4)
        XCTAssertEqual(raws.filter { $0.result == .ignored }.count, 2)
        let unparsed = await notifier.unparsed
        XCTAssertTrue(unparsed.isEmpty)
        // 同じものがもう一度渡っても、二重に記録しない
        let again = await uc.execute(batch)
        XCTAssertEqual(again, .duplicate)
        let after = try await allTransactions()
        XCTAssertEqual(after.count, 2)
    }

    func test_UT132_記録しなかったメールをもう一度読む() async throws {
        // 前の版で「対象外」として残った、まとめて渡ったメール（架空の値）
        let olive = Fixtures.sample("smbc-card-usage")
        let deposit = Fixtures.sample("smbc-deposit")
        let batch = MailInput(
            body: "お知らせの本文です。\n\n" + olive.body + "\n\nセールのご案内です。\n\n" + deposit.body,
            subject: "お知らせ\n" + olive.subject + "\nセールのご案内\n" + deposit.subject,
            sender: "news@example.com\nstatement@vpass.ne.jp\nshop@example.jp\nSMBC_service@dn.smbc.co.jp",
            receivedAt: jst("2026-12-16 18:52"))
        let old = RawMail(sender: batch.sender, subject: batch.subject, body: batch.body, receivedAt: batch.receivedAt,
                          contentHash: MailHasher.hash(batch), result: .ignored)
        var c = ChangeSet()
        c.upsertRawMails = [old]
        try await store.commit(c)

        let uc = useCase()
        let outcome = await uc.reread(rawMailId: old.id)
        guard case .recorded = outcome else { return XCTFail("\(outcome)") }
        let txs = try await allTransactions()
        XCTAssertEqual(Set(txs.map(\.type)), [.cardSpend, .deposit])
        let reread = try await store.rawMail(id: old.id)
        XCTAssertEqual(reread?.isResolved, true)
        XCTAssertEqual(reread?.result, .ignored)
        // もう一度読んでも二重に記録しない
        let again = await uc.reread(rawMailId: old.id)
        XCTAssertEqual(again, .duplicate)
        let after = try await allTransactions()
        XCTAssertEqual(after.count, 2)

        // 1 通だけのメール（前の版では対象外）も読み直せる。2 回目は二重にしない
        let otherBody = olive.body.replacingOccurrences(of: "2026/12/14 08:15", with: "2026/12/17 12:05")
            .replacingOccurrences(of: " 500円", with: " 1,200円")
        let single = MailInput(body: otherBody, subject: olive.subject, sender: "Olive", receivedAt: jst("2026-12-17 12:10"))
        let one = RawMail(sender: single.sender, subject: single.subject, body: single.body, receivedAt: single.receivedAt,
                          contentHash: MailHasher.hash(single), result: .ignored)
        var c2 = ChangeSet()
        c2.upsertRawMails = [one]
        try await store.commit(c2)
        let r1 = await uc.reread(rawMailId: one.id)
        guard case .recorded = r1 else { return XCTFail("\(r1)") }
        let r2 = await uc.reread(rawMailId: one.id)
        XCTAssertEqual(r2, .duplicate)
        let total = try await allTransactions()
        XCTAssertEqual(total.count, 3)

        // 記録済みのメールと、本文が消えたメールは読めない
        let recorded = try await store.rawMails(inboxOnly: false).first { $0.result == .success }
        let ok = try XCTUnwrap(recorded)
        let r3 = await uc.reread(rawMailId: ok.id)
        XCTAssertEqual(r3, .failed(reason: .notRereadable))
        var expired = one
        expired.id = UUID()
        expired.body = nil
        var c3 = ChangeSet()
        c3.upsertRawMails = [expired]
        try await store.commit(c3)
        let r4 = await uc.reread(rawMailId: expired.id)
        XCTAssertEqual(r4, .failed(reason: .notRereadable))
    }

    /// 日時と金額を変えた Olive の利用通知（架空の値）
    private func olive(_ time: String, _ yen: String) -> MailInput {
        var m = Fixtures.sample("smbc-card-usage")
        m.body = m.body.replacingOccurrences(of: "2026/12/14 08:15", with: time)
            .replacingOccurrences(of: " 500円", with: " \(yen)円")
        return m
    }

    private func batch(_ mails: [MailInput], bodies: [MailInput]? = nil) -> MailInput {
        MailInput(body: (bodies ?? mails).map(\.body).joined(separator: "\n\n"),
                  subject: mails.map(\.subject).joined(separator: "\n"),
                  sender: mails.map { SenderAddress.extract($0.sender) }.joined(separator: "\n"),
                  receivedAt: jst("2026-12-16 18:52"))
    }

    func test_UT129_まとめて渡った同じ種類のメールをそれぞれの内容で記録する() async throws {
        let a = olive("2026/12/16 09:10", "310")
        let b = olive("2026/12/16 12:20", "1,250")
        let c = olive("2026/12/16 17:30", "2,040")
        let uc = useCase()
        let mail = batch([a, b, c])
        guard case .recorded = await uc.execute(mail) else { return XCTFail() }
        var txs = try await allTransactions()
        XCTAssertEqual(txs.map(\.amount).sorted(), [310, 1_250, 2_040])
        XCTAssertEqual(txs.map(\.occurredAt).sorted(),
                       [jst("2026-12-16 09:10"), jst("2026-12-16 12:20"), jst("2026-12-16 17:30")])
        var inbox = try await store.rawMails(inboxOnly: true)
        XCTAssertTrue(inbox.isEmpty)
        // 同じものがもう一度渡っても二重にしない
        let again = await uc.execute(mail)
        XCTAssertEqual(again, .duplicate)
        // 差出人は 2 通分なのに本文が 1 通分しかなければ、足りない分は未解析トレイに入れる
        let d = olive("2026/12/16 19:40", "780")
        _ = await uc.execute(batch([d, d], bodies: [d]))
        txs = try await allTransactions()
        XCTAssertEqual(txs.count, 4)
        inbox = try await store.rawMails(inboxOnly: true)
        XCTAssertEqual(inbox.count, 1)
        XCTAssertEqual(inbox.first?.templateId, "smbc-card-usage")
        let unparsed = await notifier.unparsed
        XCTAssertEqual(unparsed.count, 1)
    }

    func test_UT148_別のカードのメールがまとまっても内容を取り違えない() async throws {
        let jre = Fixtures.sample("jre-card-sokuho")
        let a = olive("2026/12/16 09:10", "310")
        for order in [[jre, a], [a, jre]] {
            store = InMemoryLedgerStore()
            guard case .recorded = await useCase().execute(batch(order)) else { return XCTFail() }
            let txs = try await allTransactions()
            XCTAssertEqual(txs.count, 2)
            let j = txs.first { $0.templateId == "jre-card-sokuho" }
            XCTAssertEqual(j?.amount, 1_000)
            XCTAssertEqual(j?.occurredAt, jst("2026-12-10 18:30"))
            let o = txs.first { $0.templateId == "smbc-card-usage" }
            XCTAssertEqual(o?.amount, 310)
            XCTAssertEqual(o?.occurredAt, jst("2026-12-16 09:10"))
        }
    }

    func test_UT149_差出人が1人分でも本文に何件もあれば全部記録する() async throws {
        let a = olive("2026/12/16 09:10", "310")
        let b = olive("2026/12/16 12:20", "1,250")
        var mail = a
        mail.body = [a, b, a].map(\.body).joined(separator: "\n\n")   // 同じ内容の繰り返しは 1 件
        let uc = useCase()
        guard case .recorded = await uc.execute(mail) else { return XCTFail() }
        let txs = try await allTransactions()
        XCTAssertEqual(txs.map(\.amount).sorted(), [310, 1_250])
        let again = await uc.execute(mail)
        XCTAssertEqual(again, .duplicate)
        let after = try await allTransactions()
        XCTAssertEqual(after.count, 2)
    }

    func test_UT150_中身が空のまま届いたメールは捨てずに未解析トレイに入れて知らせる() async throws {
        let uc = useCase()
        let subject = Fixtures.sample("smbc-card-usage").subject
        let cases = [MailInput(body: "", subject: subject, sender: "statement@vpass.ne.jp", receivedAt: jst("2026-12-16 18:00")),
                     MailInput(body: " \n", subject: subject, sender: "Olive", receivedAt: jst("2026-12-16 18:01")),
                     MailInput(body: "", subject: "", sender: "Olive", receivedAt: jst("2026-12-16 18:02")),
                     MailInput(body: "", subject: "", sender: "", receivedAt: jst("2026-12-16 18:03"))]
        for m in cases {
            let outcome = await uc.execute(m)
            XCTAssertEqual(outcome, .failed(reason: .emptyBody))
        }
        let inbox = try await store.rawMails(inboxOnly: true)
        XCTAssertEqual(inbox.count, 4)
        let unparsed = await notifier.unparsed
        XCTAssertEqual(unparsed.count, 4)
        XCTAssertFalse(unparsed.contains { $0.body.isEmpty })
        // ほかの会社のメールは、空でも対象外のまま
        let other = await uc.execute(MailInput(body: "", subject: "", sender: "news@example.com", receivedAt: jst("2026-12-16 18:04")))
        XCTAssertEqual(other, .ignored)
        // 同じメールが中身つきで届き直したら記録する
        let full = MailInput(body: olive("2026/12/16 17:59", "640").body, subject: subject, sender: "statement@vpass.ne.jp",
                             receivedAt: jst("2026-12-16 18:00"))
        guard case .recorded = await uc.execute(full) else { return XCTFail() }
    }

    func test_UT151_前の版で未解析になった2通目を読み直すと残りだけを記録する() async throws {
        let a = olive("2026/12/16 09:10", "310")
        let b = olive("2026/12/16 12:20", "1,250")
        let uc = useCase()
        guard case .recorded = await uc.execute(a) else { return XCTFail() }
        // 前の版が残した 2 通目: 本文は 2 通分つながったまま
        let old = RawMail(sender: "statement@vpass.ne.jp", subject: a.subject, body: a.body + "\n\n" + b.body,
                          receivedAt: jst("2026-12-16 18:52"), contentHash: "old", result: .failed,
                          failureReason: "2 通まとめて届いたメールに同じ種類のものが複数あり、内容を決められません。本文から取引を作ってください")
        var c = ChangeSet()
        c.upsertRawMails = [old]
        try await store.commit(c)
        guard case .recorded = await uc.reread(rawMailId: old.id) else { return XCTFail() }
        let txs = try await allTransactions()
        XCTAssertEqual(txs.map(\.amount).sorted(), [310, 1_250])
        let again = await uc.reread(rawMailId: old.id)
        XCTAssertEqual(again, .duplicate)
        let after = try await allTransactions()
        XCTAssertEqual(after.count, 2)
        let inbox = try await store.rawMails(inboxOnly: true)
        XCTAssertTrue(inbox.isEmpty)
    }

    func test_UT130_分けられないまとめ渡しは未解析トレイに入れる() async throws {
        let batch = MailInput(body: "x", subject: "件名1", sender: "a@example.com\nstatement@vpass.ne.jp",
                              receivedAt: jst("2026-12-16 18:52"))
        let outcome = await useCase().execute(batch)
        XCTAssertEqual(outcome, .failed(reason: .unsplittableBatch(2)))
        let inbox = try await store.rawMails(inboxOnly: true)
        XCTAssertEqual(inbox.count, 1)
    }

    func test_UT125_差出人が連絡先の名前だけでも記録する() async throws {
        // ショートカットの「差出人」に、メールアドレスでなく連絡先の名前が入る場合（架空の値）
        let body = """
        テスト 様
        Ｏｌｉｖｅ／クレジットについてカードの利用内容をお知らせします。
        ご利用内容
        ご利用日時：2026/12/16 18:25
        TEST MART TOKYO（買物）
        2,480円
        本メールはカードご利用の承認照会に基づく通知です。
        """
        let outcome = await useCase().execute(Fixtures.mail(sender: "Olive", body: body, at: jst("2026-12-16 18:26")))
        guard case .recorded(let id, let summary, _) = outcome else { return XCTFail("\(outcome)") }
        XCTAssertEqual(summary, "Olive/クレジット 2,480円 TEST MART TOKYO")
        let t = try await store.transaction(id: id)
        XCTAssertEqual(t?.amount, 2_480)
        XCTAssertEqual(t?.merchant, "TEST MART TOKYO")
        XCTAssertEqual(t?.occurredAt, jst("2026-12-16 18:25"))
        let raw = try await store.rawMail(id: t!.rawMailId!)
        XCTAssertEqual(raw?.templateId, "smbc-card-usage")
        let unparsed = await notifier.unparsed
        XCTAssertTrue(unparsed.isEmpty)
    }

    func test_UT075_予算に達したら1度だけ通知する() async throws {
        now = jst("2026-12-14 14:30")
        var c = ChangeSet()
        let budget = Budget(amount: 3_000)
        c.upsertBudgets = [budget]
        try await store.commit(c)
        let uc = useCase()
        _ = await uc.execute(Fixtures.sample("smbc-card-usage"))        // 500
        var budgets = await notifier.budgets
        XCTAssertTrue(budgets.isEmpty)
        _ = await uc.execute(Fixtures.sample("smbc-card-usage-visa"))   // 3,300 → 3,800 / 3,000
        budgets = await notifier.budgets
        XCTAssertEqual(budgets.map(\.threshold), [100])
        XCTAssertEqual(budgets.first?.title, "予算を超えました")
        XCTAssertEqual(budgets.first?.body, "全体: 3,800円 / 3,000円")
        _ = await uc.execute(Fixtures.sample("smbc-card-usage-html"))
        budgets = await notifier.budgets
        XCTAssertEqual(budgets.count, 1)
        let logs = try await store.alertLogs(month: YearMonth(year: 2026, month: 12))
        XCTAssertEqual(Set(logs.map(\.threshold)), [80, 100])
    }

    func test_UT076_先月の取引では予算通知しない() async throws {
        now = jst("2027-01-02 09:00")
        var c = ChangeSet()
        c.upsertBudgets = [Budget(amount: 1)]
        try await store.commit(c)
        _ = await useCase().execute(Fixtures.sample("smbc-card-usage"))
        let budgets = await notifier.budgets
        XCTAssertTrue(budgets.isEmpty)
    }

    func test_UT077_取込サービスは同時に来ても1件ずつ処理する() async throws {
        let service = ImportService(useCase: useCase())
        let mail = Fixtures.sample("smbc-card-usage")
        let results = await withTaskGroup(of: ImportOutcome.self, returning: [ImportOutcome].self) { group in
            for _ in 0..<5 { group.addTask { await service.importMail(mail) } }
            var r: [ImportOutcome] = []
            for await o in group { r.append(o) }
            return r
        }
        XCTAssertEqual(results.filter { $0 == .duplicate }.count, 4)
        let txs = try await allTransactions()
        XCTAssertEqual(txs.count, 1)
    }

    func test_UT078_見本で試しても実データに保存しない() async throws {
        let r = await SampleMails.trial(Fixtures.sample("smbc-card-usage"), catalog: Fixtures.catalog, now: now)
        XCTAssertEqual(r.transaction?.amount, 500)
        XCTAssertEqual(r.accounts.count, 1)
        let txs = try await allTransactions()
        XCTAssertTrue(txs.isEmpty)
    }
}
