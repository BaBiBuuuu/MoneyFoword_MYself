import XCTest
@testable import KakeiboCore

/// DD-PAR-01〜06、DD-TPL-03〜05、DD-HSH-01〜02
final class ParsingTests: XCTestCase {

    // MARK: DD-PAR-01 正規化

    func test_UT001_全角英数記号を半角にする() {
        XCTAssertEqual(TextNormalizer.normalize("Ｏｌｉｖｅ／クレジット"), "Olive/クレジット")
        XCTAssertEqual(TextNormalizer.normalize("ご利用日時：2026/12/14"), "ご利用日時:2026/12/14")
        XCTAssertEqual(TextNormalizer.normalize("（買物）１００円"), "(買物)100円")
    }

    func test_UT002_半角カナを全角にする() {
        XCTAssertEqual(TextNormalizer.normalize("ﾐﾂｲｽﾐﾄﾓｶｰﾄﾞ"), "ミツイスミトモカード")
    }

    func test_UT003_改行と空白と空行をそろえる() {
        XCTAssertEqual(TextNormalizer.normalize("a\r\n\r\n\r\n\r\n  b　 \t c  \rd"), "a\n\nb c\nd")
    }

    func test_UT004_HTMLのタグと文字参照を除く() {
        let html = "<html><body><p>A&amp;B</p><td>1&nbsp;円</td><script>var x = 1;</script>&#65;&#x42;</body></html>"
        XCTAssertEqual(TextNormalizer.normalize(html), "A&B\n1 円\nAB")
    }

    func test_UT005_ゼロ幅文字を消す() {
        XCTAssertEqual(TextNormalizer.normalize("a\u{200B}b\u{FEFF}c"), "abc")
    }

    func test_UT006_比較用キーは空白なし大文字() {
        XCTAssertEqual(TextNormalizer.key("ﾐﾂｲ ｽﾐﾄﾓ"), "ミツイスミトモ")
        XCTAssertEqual(TextNormalizer.key("smbc カード"), "SMBCカード")
    }

    func test_UT007_HTMLでない本文の不等号は残す() {
        XCTAssertEqual(TextNormalizer.normalize("1 < 2 > 0"), "1 < 2 > 0")
    }

    // MARK: DD-PAR-02 差出人

    func test_UT008_差出人アドレスを取り出す() {
        XCTAssertEqual(SenderAddress.extract("三井住友カード <statement@vpass.ne.jp>"), "statement@vpass.ne.jp")
        XCTAssertEqual(SenderAddress.extract("SMBC_service@dn.smbc.co.jp"), "smbc_service@dn.smbc.co.jp")
        XCTAssertEqual(SenderAddress.extract("  X@Y.jp "), "x@y.jp")
        XCTAssertEqual(SenderAddress.extract("No Address"), "no address")
    }

    // MARK: DD-PAR-05 値の変換

    func test_UT009_金額を変換する() {
        XCTAssertEqual(AmountParser.parse("1,280"), 1280)
        XCTAssertEqual(AmountParser.parse("100円"), 100)
        XCTAssertEqual(AmountParser.parse("▲500"), -500)
        XCTAssertEqual(AmountParser.parse("-1,000"), -1000)
        XCTAssertEqual(AmountParser.parse("１，２８０円"), 1280)
        XCTAssertNil(AmountParser.parse("abc"))
        XCTAssertNil(AmountParser.parse(""))
        XCTAssertNil(AmountParser.parse("12.5"))
    }

    func test_UT010_年のある日時を変換する() {
        let r = jst("2026-12-01 00:00")
        XCTAssertEqual(DateParser.parse("2026/12/14 10:30", formats: ["yyyy/M/d H:mm"], receivedAt: r), jst("2026-12-14 10:30"))
        XCTAssertEqual(DateParser.parse("2027年1月5日", formats: ["yyyy/M/d", "yyyy年M月d日"], receivedAt: r), jst("2027-01-05"))
        XCTAssertEqual(DateParser.parse("2026/12/14  10:30", formats: ["yyyy/M/d H:mm"], receivedAt: r), jst("2026-12-14 10:30"))
    }

    func test_UT011_年のない日付は受信日時に近い年にする() {
        XCTAssertEqual(DateParser.parse("1/5", formats: ["M/d"], receivedAt: jst("2026-12-28 10:00")), jst("2027-01-05"))
        XCTAssertEqual(DateParser.parse("12/28", formats: ["M/d"], receivedAt: jst("2027-01-03 10:00")), jst("2026-12-28"))
        XCTAssertEqual(DateParser.parse("6/1", formats: ["M/d"], receivedAt: jst("2026-06-03 10:00")), jst("2026-06-01"))
    }

    func test_UT012_不正な日付は変換しない() {
        XCTAssertNil(DateParser.parse("2026/13/40", formats: ["yyyy/M/d"], receivedAt: jst("2026-12-01")))
        XCTAssertNil(DateParser.parse("あした", formats: ["yyyy/M/d"], receivedAt: jst("2026-12-01")))
    }

    // MARK: DD-PAR-04 項目の抽出

    func test_UT013_キャプチャ番号と行の連結と件名を扱う() throws {
        let rule = MailTemplate.FieldRule(regex: "店:([\\s\\S]+?) (\\d+)円", group: 1, dotAll: nil, joinLines: true,
                                          formats: nil, required: nil, source: nil)
        let re = try CompiledRegex(rule.regex)
        XCTAssertEqual(FieldExtractor.extract(rule, regex: re, body: "店:モバイル(買\n物) 100円", subject: ""), "モバイル(買物)")
        var amountRule = rule
        amountRule.group = 2
        XCTAssertEqual(FieldExtractor.extract(amountRule, regex: re, body: "店:A 100円", subject: ""), "100")
        let subjectRule = MailTemplate.FieldRule(regex: "【(.+?)】", group: nil, dotAll: nil, joinLines: nil,
                                                 formats: nil, required: nil, source: .subject)
        XCTAssertEqual(FieldExtractor.extract(subjectRule, regex: try CompiledRegex(subjectRule.regex),
                                              body: "", subject: "【三井住友銀行】お知らせ"), "三井住友銀行")
        XCTAssertNil(FieldExtractor.extract(rule, regex: re, body: "一致しない", subject: ""))
    }

    // MARK: DD-TPL-03〜05 カタログ

    func test_UT014_同梱テンプレートを読める() {
        let c = Fixtures.catalog
        XCTAssertEqual(c.templates.count, 9)
        XCTAssertEqual(Set(c.issuers.map(\.key)), ["smbc-card", "jre-card", "smbc-bank"])
        XCTAssertTrue(c.isRegisteredSender("statement@vpass.ne.jp"))
        XCTAssertFalse(c.isRegisteredSender("someone@example.com"))
    }

    func test_UT015_priorityの大きいテンプレートを先に試す() {
        let ids = Fixtures.catalog.templates(forSender: "smbc_service@dn.smbc.co.jp").map(\.template.id)
        XCTAssertEqual(ids.first, "smbc-debit-failed")
        XCTAssertEqual(ids.count, 5)
    }

    func test_UT016_不正なテンプレートは理由つきで読込エラー() throws {
        let issuers = Data(#"[{"key":"x","name":"X","senders":["a@b.c"],"accountKind":"card","defaultAccountName":"X","defaultDebitLabels":[]}]"#.utf8)
        let bad = Data(#"""
        {"id":"bad","version":1,"issuer":"nope","match":{"senders":["a@b.c"]},"action":"record",
         "record":{"type":"debit","defaultCategory":"no.such","reconcile":{"replaces":"ghost","dateWindowDays":1,"amountTolerance":0.1}},
         "fields":{"amount":{"regex":"(["}}}
        """#.utf8)
        guard case .failure(let e) = TemplateCatalog.load(templateFiles: [("bad.json", bad)], issuerData: issuers) else {
            return XCTFail("読込エラーになるはず")
        }
        let text = e.description
        XCTAssertTrue(text.contains("issuer nope がない"), text)
        XCTAssertTrue(text.contains("正規表現をコンパイルできない"), text)
        XCTAssertTrue(text.contains("fields.scheduledDate が必要"), text)
        XCTAssertTrue(text.contains("defaultCategory no.such がない"), text)
        XCTAssertTrue(text.contains("reconcile.replaces ghost がない"), text)
    }

    func test_UT017_同じIDは版の大きい方を使う() {
        let issuers = Data(#"[{"key":"x","name":"X","senders":["a@b.c"],"accountKind":"card","defaultAccountName":"X","defaultDebitLabels":[]}]"#.utf8)
        func t(_ v: Int) -> Data {
            Data(#"{"id":"t","version":\#(v),"issuer":"x","match":{"senders":["a@b.c"],"subjectContains":["v\#(v)"]},"action":"ignore","fields":{}}"#.utf8)
        }
        guard case .success(let c) = TemplateCatalog.load(templateFiles: [("1.json", t(1)), ("2.json", t(2)), ("0.json", t(1))], issuerData: issuers) else {
            return XCTFail()
        }
        XCTAssertEqual(c.templates.count, 1)
        XCTAssertEqual(c.templates[0].template.version, 2)
    }

    func test_UT018_すべての見本が想定のテンプレートで解析される() {
        let expected: [String: String] = [
            "smbc-card-usage": "parsed:smbc-card-usage", "smbc-card-usage-html": "parsed:smbc-card-usage",
            "smbc-card-usage-visa": "parsed:smbc-card-usage", "smbc-card-threshold": "ignored:smbc-card-threshold",
            "smbc-deposit": "parsed:smbc-deposit", "jre-card-sokuho": "parsed:jre-card-sokuho",
            "jre-card-kakuho": "parsed:jre-card-kakuho", "smbc-debit-notice": "parsed:smbc-debit-notice",
            "smbc-debit-failed": "parsed:smbc-debit-failed", "smbc-withdrawal": "parsed:smbc-withdrawal",
            "smbc-transfer-accepted": "parsed:smbc-transfer-accepted"
        ]
        let samples = SampleMails.all()
        XCTAssertEqual(samples.count, expected.count)
        for s in samples {
            let got: String
            switch TemplateEngine.parse(s.mailInput, catalog: Fixtures.catalog) {
            case .parsed(let p): got = "parsed:" + p.template.id
            case .ignored(let id): got = "ignored:" + id
            case .notApplicable: got = "notApplicable"
            case .failed(let id, let r): got = "failed:\(id ?? "-"):\(r)"
            }
            XCTAssertEqual(got, expected[s.id], s.id)
        }
    }

    // MARK: DD-PAR-03 / 06 解析

    func test_UT019_Oliveの実メール書式を解析する() {
        let p = Fixtures.parsed(Fixtures.sample("smbc-card-usage"))
        XCTAssertEqual(p.amount, 500)
        XCTAssertEqual(p.occurredAt, jst("2026-12-14 08:15"))
        XCTAssertEqual(p.fields["merchant"], "モバイルPASMOチャージ")
        XCTAssertEqual(p.fields["cardName"], "Olive/クレジット")
        XCTAssertEqual(p.issuer.key, "smbc-card")
    }

    func test_UT020_HTML形式の本文を解析する() {
        let p = Fixtures.parsed(Fixtures.sample("smbc-card-usage-html"))
        XCTAssertEqual(p.amount, 1280)
        XCTAssertEqual(p.fields["merchant"], "セブン-イレブン テスト店")
        XCTAssertEqual(p.occurredAt, jst("2026-12-14 12:15"))
    }

    func test_UT021_未登録のアドレスは対象外_アドレスでなければ件名と本文で選ぶ() {
        // 登録のないメールアドレスは、件名が合っても対象外
        let stranger = Fixtures.mail(sender: "news@example.com", subject: "ご利用のお知らせ", body: "x")
        XCTAssertEqual(TemplateEngine.parse(stranger, catalog: Fixtures.catalog), .notApplicable)
        // 連絡先の名前だけが渡っても、件名・本文の条件と項目の抽出で発信元を決める
        var named = Fixtures.sample("smbc-card-usage")
        named.sender = "Olive"
        let p = Fixtures.parsed(named)
        XCTAssertEqual(p.template.id, "smbc-card-usage")
        XCTAssertEqual(p.issuer.key, "smbc-card")
        XCTAssertEqual(p.amount, 500)
        // 「取込しない」テンプレートも同じように選ぶ
        var threshold = Fixtures.sample("smbc-card-threshold")
        threshold.sender = "三井住友カード"
        XCTAssertEqual(TemplateEngine.parse(threshold, catalog: Fixtures.catalog), .ignored(templateId: "smbc-card-threshold"))
        // 件名が合っても項目が取れなければ、その理由で失敗
        let broken = Fixtures.mail(sender: "Olive", body: "x")
        guard case .failed(let id, .missingField) = TemplateEngine.parse(broken, catalog: Fixtures.catalog), id == "smbc-card-usage" else {
            return XCTFail()
        }
        // どれにも合わなければ、差出人を添えて失敗（未解析トレイに入る）
        let other = Fixtures.mail(sender: "お店", subject: "キャンペーンのお知らせ", body: "x")
        XCTAssertEqual(TemplateEngine.parse(other, catalog: Fixtures.catalog),
                       .failed(templateId: nil, reason: .unknownSender("お店")))
        // 何も入っていなければ、捨てずに失敗とする
        let empty = Fixtures.mail(sender: "", subject: "", body: "")
        XCTAssertEqual(TemplateEngine.parse(empty, catalog: Fixtures.catalog), .failed(templateId: nil, reason: .emptyBody))
    }

    func test_UT127_まとめて渡ったメールを1通ずつに分ける() {
        let at = jst("2026-12-16 18:52")
        let batch = MailInput(body: "本文1\n\n本文2", subject: "お知らせA\nご利用のお知らせ【三井住友カード】",
                              sender: "news@example.com\nstatement@vpass.ne.jp\n", receivedAt: at)
        XCTAssertEqual(MailBatch.split(batch), .items([
            MailInput(body: "本文1\n\n本文2", subject: "お知らせA", sender: "news@example.com", receivedAt: at),
            MailInput(body: "本文1\n\n本文2", subject: "ご利用のお知らせ【三井住友カード】", sender: "statement@vpass.ne.jp", receivedAt: at),
        ]))
        // 1 通だけなら分けない（「名前 <アドレス>」も 1 通）
        XCTAssertEqual(MailBatch.split(Fixtures.sample("smbc-card-usage")), .single)
        // 件名の行数が合わなければ分けられない
        let broken = MailInput(body: "x", subject: "件名1", sender: "a@example.com\nb@example.com", receivedAt: at)
        XCTAssertEqual(MailBatch.split(broken), .unsplittable(2))
        // 1 通のときのハッシュは従来と同じ、何通目かを添えると変わる
        let one = Fixtures.sample("smbc-card-usage")
        XCTAssertEqual(MailHasher.hash(one), MailHasher.hash(one, part: nil))
        XCTAssertNotEqual(MailHasher.hash(one), MailHasher.hash(one, part: "1/2 件名"))
    }

    func test_UT135_転送されたメールは元のメールとして読む() {
        let at = jst("2026-12-18 10:05")
        // Gmail の転送（架空の値）。転送した人の差出人は登録外
        let gmail = MailInput(
            body: "\n---------- 転送メッセージ ---------\nFrom: 株式会社ビューカード <viewcard@mail.viewsnet.jp>\n"
                + "Date: 2026年12月18日(金) 9:41\nSubject: 【JRE CARD】ご利用通知（速報）\nTo: <me@example.com>\n\n\n"
                + "ご利用日時：2026/12/18 09:40:12\nご利用金額：1,000円\n",
            subject: "Fwd: 【JRE CARD】ご利用通知（速報）", sender: "テスト <me@example.com>", receivedAt: at)
        let inner = ForwardedMail.unwrap(gmail)
        XCTAssertEqual(inner?.sender, "株式会社ビューカード <viewcard@mail.viewsnet.jp>")
        XCTAssertEqual(inner?.subject, "【JRE CARD】ご利用通知(速報)")
        XCTAssertEqual(inner?.receivedAt, at)
        let p = Fixtures.parsed(gmail)
        XCTAssertEqual(p.template.id, "jre-card-sokuho")
        XCTAssertEqual(p.amount, 1_000)
        XCTAssertEqual(p.occurredAt, jst("2026-12-18 09:40"))

        // iPhone のメール App の転送。見出しが日本語で、件名の行がなければ転送メールの件名から「Fwd:」を外す
        let olive = Fixtures.sample("smbc-card-usage")
        let apple = MailInput(
            body: "\n\n転送されたメッセージ:\n\n差出人: 三井住友カード <statement@vpass.ne.jp>\n日付: 2026年12月14日 8:17:41 JST\n宛先: me@example.com\n\n"
                + olive.body,
            subject: "Fwd: Fwd: " + olive.subject, sender: "me@example.com", receivedAt: at)
        XCTAssertEqual(ForwardedMail.unwrap(apple)?.subject, olive.subject)
        let q = Fixtures.parsed(apple)
        XCTAssertEqual(q.template.id, "smbc-card-usage")
        XCTAssertEqual(q.amount, 500)

        // 見出しが 1 行に並んでいても分けて読む。転送が重なっていれば内側まで取り出す
        let oneLine = MailInput(
            body: "---------- Forwarded message ---------\nFrom: me@example.com Date: 2026/12/18 Subject: Fwd: x To: other@example.com\n\n"
                + "---------- 転送メッセージ ---------\nFrom: 株式会社ビューカード <viewcard@mail.viewsnet.jp> 日付: 2026年12月18日(金) 9:41 件名: 【JRE CARD】ご利用通知（速報）\n\n"
                + "ご利用日時：2026/12/18 09:40\nご利用金額：2,345円",
            subject: "Fwd: Fwd: x", sender: "other@example.com", receivedAt: at)
        XCTAssertEqual(SenderAddress.extract(ForwardedMail.unwrap(oneLine)?.sender ?? ""), "viewcard@mail.viewsnet.jp")
        XCTAssertEqual(Fixtures.parsed(oneLine).amount, 2_345)

        // 転送でないメールはそのまま。転送でも元が登録外なら対象外
        XCTAssertNil(ForwardedMail.unwrap(Fixtures.sample("smbc-card-usage")))
        let news = MailInput(body: "---------- 転送メッセージ ---------\nFrom: News <news@example.com>\nSubject: セール\n\n本文",
                             subject: "Fwd: セール", sender: "me@example.com", receivedAt: at)
        XCTAssertEqual(TemplateEngine.parse(news, catalog: Fixtures.catalog), .notApplicable)
        // 区切りの下に差出人のアドレスがなければ転送として扱わない
        let noFrom = MailInput(body: "---------- 転送メッセージ ---------\n本文だけ", subject: "Fwd: x", sender: "me@example.com", receivedAt: at)
        XCTAssertNil(ForwardedMail.unwrap(noFrom))
    }

    func test_UT126_店名の後ろの利用区分を外す() {
        let body = "Olive/クレジットについてカードの利用内容をお知らせします。\nご利用日時:2026/12/16 18:25\nTEST MART TOKYO\n(買物) 2,480円\n本メールは通知です。"
        let p = Fixtures.parsed(Fixtures.mail(body: body))
        XCTAssertEqual(p.fields["merchant"], "TEST MART TOKYO")
        XCTAssertEqual(p.amount, 2_480)
    }

    func test_UT022_登録済みの差出人で件名が合わなければ失敗() {
        let m = Fixtures.mail(subject: "キャンペーンのお知らせ", body: "x")
        XCTAssertEqual(TemplateEngine.parse(m, catalog: Fixtures.catalog), .failed(templateId: nil, reason: .noTemplateForSubject))
    }

    func test_UT023_取込しないテンプレートは対象外() {
        XCTAssertEqual(TemplateEngine.parse(Fixtures.sample("smbc-card-threshold"), catalog: Fixtures.catalog),
                       .ignored(templateId: "smbc-card-threshold"))
    }

    func test_UT024_必須項目がなければ失敗() {
        let m = Fixtures.mail(body: "Olive/クレジットについてカードの利用内容をお知らせします。\nご利用日時:2026/12/14 10:30\n店名だけ")
        guard case .failed(let id, .missingField(let f)) = TemplateEngine.parse(m, catalog: Fixtures.catalog) else {
            return XCTFail()
        }
        XCTAssertEqual(id, "smbc-card-usage")
        XCTAssertEqual(f, "amount")
    }

    func test_UT025_金額のない振込入金は金額なしで解析される() {
        let p = Fixtures.parsed(Fixtures.sample("smbc-deposit"))
        XCTAssertEqual(p.template.id, "smbc-deposit")
        XCTAssertNil(p.amount)
    }

    func test_UT026_未済通知の引落日を再引落日と取り違えない() {
        let p = Fixtures.parsed(Fixtures.sample("smbc-debit-failed"))
        XCTAssertEqual(p.template.id, "smbc-debit-failed")
        XCTAssertEqual(p.occurredAt, jst("2026-12-26"))
        XCTAssertEqual(p.redebitDate, jst("2027-01-05"))
        XCTAssertEqual(p.amount, 52000)
        XCTAssertEqual(p.fields["description"], "ミツイスミトモカード")
    }

    // MARK: DD-HSH-01〜02

    func test_UT027_SHA256がテストベクタと一致する() {
        XCTAssertEqual(SHA256.hexDigest(""), "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855")
        XCTAssertEqual(SHA256.hexDigest("abc"), "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad")
        XCTAssertEqual(SHA256.hexDigest("abcdbcdecdefdefgefghfghighijhijkijkljklmklmnlmnomnopnopq"),
                       "248d6a61d20638b8e5c026930c3e6039a33ce45964ff2167f6ecedd419db06c1")
        XCTAssertEqual(SHA256.hexDigest(String(repeating: "a", count: 1000)).count, 64)
    }

    func test_UT028_メールのハッシュ() {
        let a = Fixtures.mail(sender: "三井住友カード <statement@vpass.ne.jp>", body: "本文")
        let b = Fixtures.mail(sender: "statement@vpass.ne.jp", body: "本文")
        let c = Fixtures.mail(sender: "statement@vpass.ne.jp", body: "本文2")
        let d = Fixtures.mail(sender: "statement@vpass.ne.jp", body: "本文", at: jst("2026-12-14 12:00:01"))
        XCTAssertEqual(MailHasher.hash(a), MailHasher.hash(b))
        XCTAssertNotEqual(MailHasher.hash(b), MailHasher.hash(c))
        XCTAssertNotEqual(MailHasher.hash(b), MailHasher.hash(d))
        XCTAssertEqual(MailHasher.hash(b).count, 64)
    }

    // MARK: FR-IMP-11 口座番号の表示・非表示

    func test_UT106_口座番号の表示と非表示のどちらの書式でも解析できる() {
        for account in ["お取引口座:普通 1234567\n", "お取引口座:普通 ****567\n", ""] {
            let m = Fixtures.mail(sender: "smbc_service@dn.smbc.co.jp", subject: "【三井住友銀行】キャッシュカード出金のお知らせ",
                                  body: account + "お取引内容:ATM出金\nお取引金額:20,000円")
            let p = Fixtures.parsed(m)
            XCTAssertEqual(p.template.id, "smbc-withdrawal", account)
            XCTAssertEqual(p.amount, 20_000, account)
            XCTAssertEqual(p.fields["description"], "ATM出金", account)
        }
    }
}
