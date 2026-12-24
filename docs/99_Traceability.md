# トレーサビリティマトリクス

| 項目 | 内容 |
| --- | --- |
| 文書番号 | TRC-001 |
| 更新日 | 2026-12-16 |
| 反映済みの段階 | SRS-001 1.3、SAD-001 1.3、SDD-001 1.2、ソース（SDD 13 章）、UT-001、IT-001、ST-001（項目のみ） |
| 未反映の段階 | ST の実施結果（実機） |

各段階が終わるたびに右の列を埋める。「なし」はその段階の試験項目がないもの（ほかの段階で確かめる）、「対象外」は今回のサイクル（MVP）で作らないもの。DD からソースへの対応は SDD 13 章にある。

```mermaid
flowchart LR
    UR["UR<br/>7 件"] --> REQ["FR / NFR / BR / IF / DR<br/>SRS"]
    REQ --> C["C / IFC<br/>SAD ✓"]
    C --> DD["DD<br/>SDD ✓"]
    DD --> SRC["ソース ✓<br/>SDD 13 章"]
    DD --> UT["UT ✓<br/>151 件合格"]
    C --> IT["IT ✓<br/>24 件合格"]
    REQ --> ST["ST 項目 ✓<br/>37 件・結果は実機で"]
```

## 1. 機能要求

| 要求 | 概要 | リリース | UR | コンポーネント | IFC | DD | UT | IT | ST |
| --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |
| FR-IMP-01 | 取込の App Intent | MVP | UR-01 | C-02, C-03 | IFC-01 | DD-INT-01, DD-IMP-01 | UT-062 | IT-007 | ST-03 |
| FR-IMP-02 | 画面を開かず結果を返す | MVP | UR-01 | C-02, C-03 | IFC-01 | DD-INT-01, DD-IMP-03 | UT-062 | IT-007 | ST-03 |
| FR-IMP-03 | 取込ログの保存 | MVP | UR-01 | C-03, C-12 | IFC-03 | DD-IMP-01, DD-DOM-07 | UT-062, UT-074 | IT-007 | なし |
| FR-IMP-04 | ハッシュで重複判定 | MVP | UR-01 | C-03, C-14 | IFC-03 | DD-HSH-01, DD-HSH-02, DD-IMP-01 | UT-027, UT-028, UT-063, UT-077, UT-127, UT-128 | IT-007 | ST-05 |
| FR-IMP-05 | テンプレートの選択 | MVP | UR-01, UR-06 | C-04, C-05 | IFC-02 | DD-PAR-02, DD-PAR-03, DD-PAR-07 | UT-008, UT-015, UT-018, UT-021, UT-074, UT-125 | なし | なし |
| FR-IMP-06 | 項目の抽出と取引生成 | MVP | UR-01 | C-04, C-06 | IFC-02 | DD-PAR-04, DD-PAR-05, DD-BLD-01 | UT-009〜011, UT-013, UT-019, UT-029, UT-125, UT-126 | なし | ST-03 |
| FR-IMP-07 | 失敗は未解析トレイへ | MVP | UR-01 | C-03 | IFC-02, IFC-03 | DD-PAR-04, DD-PAR-06 | UT-012, UT-022, UT-024, UT-067, UT-068, UT-073 | IT-009 | ST-05 |
| FR-IMP-08 | 初期 8 種のテンプレート | MVP | UR-01, UR-06 | C-05 | IFC-06 | DD-TPL-05 | UT-014, UT-018 | IT-016 | なし |
| FR-IMP-09 | Olive の店名不明 | MVP | UR-01 | C-04, C-06 | IFC-02 | DD-BLD-01, DD-TPL-05 | UT-031 | なし | なし |
| FR-IMP-10 | Olive の交通まとめ | MVP | UR-01 | C-04, C-06, C-10 | IFC-02 | DD-BLD-05, DD-TPL-05 | UT-036 | なし | なし |
| FR-IMP-11 | 口座番号の表示・非表示 | MVP | UR-01 | C-04 | IFC-02 | DD-PAR-04, DD-TPL-05 | UT-106 | なし | なし |
| FR-IMP-12 | 速報・確報の照合 | MVP | UR-01 | C-07 | IFC-10 | DD-REC-01, DD-IMP-01 | UT-037, UT-039, UT-070, UT-071, UT-142 | IT-003, IT-008 | なし |
| FR-IMP-13 | 未確定の速報 | MVP | UR-01 | C-09, C-01 | IFC-09 | DD-BAL-01, DD-UI-05 | UT-049 | なし | なし |
| FR-IMP-14 | 未解析トレイ | MVP | UR-01 | C-01, C-20 | IFC-03 | DD-UI-07, DD-UPD-01 | UT-093 | なし | なし |
| FR-IMP-15 | 差出人の表示とコピー | MVP | UR-01 | C-01, C-05 | — | DD-TPL-02, DD-UI-08 | なし | なし | ST-02 |
| FR-IMP-16 | ショートカットを開く | MVP | UR-01 | C-01 | — | DD-UI-08 | なし | なし | ST-02 |
| FR-IMP-17 | サンプルで試す | MVP | UR-01 | C-01, C-03 | IFC-02 | DD-UI-08 | UT-078 | IT-016 | ST-02 |
| FR-IMP-18 | 未解析の通知 | MVP | UR-01 | C-03, C-11 | IFC-04 | DD-IMP-01, DD-NTC-01 | UT-067, UT-096 | IT-009 | ST-05 |
| FR-IMP-19 | 金額要入力の取引 | MVP | UR-01, UR-04 | C-04, C-06, C-09 | IFC-02 | DD-BLD-01, DD-TPL-05 | UT-025, UT-032, UT-065 | なし | ST-08 |
| FR-IMP-20 | 取込しないテンプレート | MVP | UR-01 | C-04, C-05 | IFC-02 | DD-PAR-03, DD-TPL-05 | UT-018, UT-023, UT-066 | なし | ST-05 |
| FR-IMP-21 | 文字の正規化 | MVP | UR-01, UR-06 | C-04 | IFC-02 | DD-PAR-01 | UT-001〜005, UT-007, UT-019, UT-020 | なし | ST-04 |
| FR-IMP-22 | 口座の自動作成 | MVP | UR-01, UR-06 | C-06, C-03 | IFC-03 | DD-BLD-02 | UT-029, UT-030 | なし | ST-03 |
| FR-IMP-23 | まとめて渡ったメール | MVP | UR-01 | C-03 | IFC-01 | DD-IMP-04, DD-PAR-09 | UT-127〜130, UT-148, UT-149, UT-151 | なし | ST-27, ST-37 |
| FR-IMP-24 | 取り込んだメールの記録と読み直し | MVP | UR-01 | C-02, C-03, C-01 | IFC-01 | DD-IMP-05, DD-INT-02, DD-UI-14 | UT-132, UT-151 | なし | ST-30, ST-31, ST-33 |
| FR-IMP-25 | 転送されたメール | MVP | UR-01 | C-04, C-03 | IFC-01 | DD-PAR-08 | UT-135〜137 | なし | ST-34 |
| FR-IMP-26 | 取りこぼしを防ぐ | MVP | UR-01 | C-02, C-03, C-04, C-16 | IFC-01, IFC-03 | DD-INT-03, DD-PAR-06, DD-IMP-01 | UT-150 | IT-024 | ST-37 |
| FR-NTF-01 | 記録の通知 | MVP | UR-02 | C-03, C-11 | IFC-04 | DD-NTC-01, DD-NTF-01 | UT-062, UT-096 | IT-012 | なし |
| FR-NTF-02 | 通知でタグ・メモ | MVP | UR-02 | C-11, C-20 | IFC-08 | DD-NTF-01, DD-NTF-02, DD-UPD-01, DD-UPD-02 | UT-079, UT-081, UT-082 | IT-011 | ST-06 |
| FR-NTF-03 | 通知でカテゴリ変更 | MVP | UR-02 | C-11, C-01 | IFC-08 | DD-NTF-02, DD-UI-09 | UT-085 | IT-011 | ST-07 |
| FR-NTF-04 | 通知の金額表示の設定 | MVP | UR-02, UR-07 | C-11, C-15 | IFC-04 | DD-NTC-01, DD-SET-01 | UT-064 | IT-010 | ST-09 |
| FR-NTF-05 | 通知で店名入力 | MVP | UR-02 | C-11, C-20 | IFC-08 | DD-UPD-02 | UT-079, UT-080, UT-083 | なし | なし |
| FR-NTF-06 | 通知で金額入力 | MVP | UR-02 | C-11, C-20 | IFC-08 | DD-UPD-02, DD-NTC-01 | UT-065, UT-079, UT-082 | IT-011 | ST-08 |
| FR-NTF-07 | 要入力の件数と一覧 | MVP | UR-01 | C-01, C-12 | IFC-03 | DD-UI-02 | なし | なし | ST-08 |
| FR-TRX-01 | 手入力の追加・編集・削除 | MVP | UR-05 | C-01, C-20, C-12 | IFC-03 | DD-UPD-01, DD-UI-06 | UT-087 | IT-002 | ST-15 |
| FR-TRX-02 | 編集項目 | MVP | UR-05 | C-01, C-20 | IFC-03 | DD-UPD-01, DD-UI-06 | UT-087 | なし | ST-15 |
| FR-TRX-03 | 計算対象外 | MVP | UR-05 | C-01, C-08 | IFC-09 | DD-CAL-01, DD-UI-06 | UT-055 | なし | なし |
| FR-TRX-04 | 元メールの表示 | MVP | UR-01 | C-01, C-12 | IFC-03 | DD-UI-06 | なし | なし | ST-04 |
| FR-TRX-05 | 振替への変更 | MVP | UR-04 | C-20 | IFC-03 | DD-UPD-01 | UT-088, UT-090 | なし | なし |
| FR-TRX-06 | 月の取引一覧 | MVP | UR-05 | C-01, C-12 | IFC-03 | DD-UI-03 | なし | IT-018 | ST-13 |
| FR-SUM-01 | 月の支出・内訳 | MVP | UR-01, UR-05 | C-08, C-01 | IFC-09 | DD-CAL-01, DD-UI-03 | UT-055 | IT-003, IT-015 | ST-13 |
| FR-SUM-02 | 前月比較 | MVP | UR-05 | C-08 | IFC-09 | DD-CAL-02 | UT-057 | なし | ST-13 |
| FR-SUM-03 | 円グラフ | MVP | UR-05 | C-01 | — | DD-UI-03 | UT-055 | なし | ST-13 |
| FR-SUM-04 | 集計対象（BR-10） | MVP | UR-05 | C-08 | IFC-09 | DD-CAL-01 | UT-055 | なし | なし |
| FR-SUM-05 | 月次の収支グラフ | v1 | UR-05 | C-08, C-01 | IFC-09 | 対象外 | 対象外 | 対象外 | 対象外 |
| FR-BUD-01 | 全体・カテゴリ予算 | MVP | UR-05 | C-08, C-01 | IFC-09 | DD-CAL-03, DD-UI-04 | UT-094 | なし | ST-14 |
| FR-BUD-02 | 毎月・特定月 | MVP | UR-05 | C-08 | IFC-09 | DD-CAL-03 | UT-058 | なし | ST-14 |
| FR-BUD-03 | 消化率 | MVP | UR-05 | C-08, C-01 | IFC-09 | DD-CAL-03 | UT-059 | なし | ST-14 |
| FR-BUD-04 | 1 日あたりの使える額 | MVP | UR-05 | C-08 | IFC-09 | DD-CAL-04 | UT-060 | なし | ST-14 |
| FR-BUD-05 | 80%・100% の通知 | MVP | UR-02, UR-05 | C-08, C-03, C-11 | IFC-04 | DD-CAL-05, DD-IMP-01 | UT-061, UT-075, UT-076, UT-096 | なし | ST-14 |
| FR-BAL-01 | 口座・カードの登録 | MVP | UR-04 | C-01, C-20, C-12 | IFC-03 | DD-DOM-01, DD-UI-05 | UT-094 | なし | なし |
| FR-BAL-02 | 推定残高 | MVP | UR-04 | C-09, C-01 | IFC-09 | DD-BAL-02 | UT-050 | IT-015, IT-018 | ST-10 |
| FR-BAL-03 | 残高補正 | MVP | UR-04 | C-20, C-01 | IFC-03 | DD-UPD-01 | UT-092 | なし | ST-10 |
| FR-BAL-04 | カード未払い額 | MVP | UR-04 | C-09 | IFC-09 | DD-BAL-03 | UT-053 | なし | ST-11, ST-20 |
| FR-BAL-05 | 引落の振り分け | MVP | UR-04 | C-06 | IFC-02 | DD-BLD-03 | UT-033, UT-034 | なし | ST-11 |
| FR-BAL-06 | 内容名の学習 | MVP | UR-04 | C-07, C-20 | IFC-10 | DD-REC-03, DD-UPD-01 | UT-091 | なし | ST-12 |
| FR-BAL-07 | 予定 → 確定 | MVP | UR-04 | C-09 | IFC-05, IFC-09 | DD-BAL-01 | UT-048, UT-050 | なし | ST-11 |
| FR-BAL-08 | 未済の処理 | MVP | UR-04 | C-07, C-03 | IFC-10 | DD-REC-02 | UT-053 | IT-015 | なし |
| FR-BAL-09 | 次の引落予定 | MVP | UR-04 | C-09, C-01 | IFC-09 | DD-BAL-04 | UT-054 | なし | なし |
| FR-BAL-10 | 残高の合計 | MVP | UR-04 | C-09, C-01 | IFC-09 | DD-BAL-02, DD-UI-02 | なし | なし | ST-10 |
| FR-BAL-11 | 資産の推移 | MVP | UR-04 | C-09, C-01 | IFC-09 | DD-BIL-03, DD-UI-11 | UT-116 | なし | ST-25 |
| FR-BAL-12 | カードの締め日・引落日 | MVP | UR-04 | C-06, C-16, C-05, C-01, C-12 | IFC-03, IFC-06 | DD-DOM-10, DD-TPL-02, DD-BLD-02, DD-MNT-01, DD-DAT-01, DD-UI-05 | UT-110, UT-122, UT-124 | IT-019〜021 | ST-23 |
| FR-BAL-13 | 請求ごとの表示 | MVP | UR-04 | C-09, C-01 | IFC-09 | DD-BIL-01, DD-BIL-02, DD-UI-10 | UT-108, UT-111, UT-112 | IT-021 | ST-24 |
| FR-BAL-14 | 請求額の入力と事前通知 | MVP | UR-04 | C-20, C-07, C-03, C-01 | IFC-03, IFC-10 | DD-BIL-02, DD-UPD-01, DD-REC-04, DD-IMP-01, DD-UI-10 | UT-117, UT-118, UT-120, UT-131 | IT-021 | ST-24, ST-29 |
| FR-BAL-15 | メールで届かなかった分 | MVP | UR-04 | C-20, C-01 | IFC-03 | DD-UPD-01, DD-UI-10 | UT-118, UT-119 | なし | ST-24 |
| FR-BAL-16 | 使えるお金 | MVP | UR-04 | C-09, C-01 | IFC-09 | DD-BIL-02, DD-BIL-03, DD-UI-02 | UT-114, UT-115 | IT-021 | ST-25 |
| FR-BAL-17 | 口座をまとめる | MVP | UR-04 | C-20, C-01 | — | DD-UPD-04, DD-UI-14 | UT-133, UT-147 | なし | ST-32 |
| FR-REC-01 | 請求額の照合 | v1 | UR-04 | C-09, C-03, C-11 | IFC-04 | 対象外 | 対象外 | 対象外 | 対象外 |
| FR-REC-02 | 差額から取引一覧へ | v1 | UR-04 | C-01 | — | 対象外 | 対象外 | 対象外 | 対象外 |
| FR-REC-03 | 累計金額の照合 | v1 | UR-04 | C-09, C-03, C-11 | IFC-04 | 対象外 | 対象外 | 対象外 | 対象外 |
| FR-BAK-01 | JSON 書き出し | MVP | UR-07 | C-13, C-01 | IFC-07 | DD-BAK-01 | UT-097, UT-146 | IT-004 | ST-16 |
| FR-BAK-02 | JSON 読み込み | MVP | UR-07 | C-13, C-01, C-12 | IFC-07 | DD-BAK-01, DD-DAT-02 | UT-097〜099, UT-146 | IT-004 | ST-16 |
| FR-BAK-03 | CSV 書き出し | MVP | UR-05 | C-13 | IFC-07 | DD-BAK-02 | UT-100 | なし | ST-16 |
| FR-BAK-04 | 書き出しのリマインダー | MVP | UR-07 | C-16, C-11, C-15 | IFC-04 | DD-MNT-01 | UT-103 | なし | なし |
| FR-BAK-05 | データを消す | MVP | UR-05 | C-16, C-12, C-01 | IFC-03 | DD-MNT-01, DD-UI-12 | UT-123, UT-147 | IT-021 | ST-26 |
| FR-CAT-01 | 初期カテゴリ | MVP | UR-05 | C-12 | IFC-03 | DD-DOM-03, DD-DAT-03 | UT-101, UT-104 | IT-007 | なし |
| FR-CAT-02 | 未分類 | MVP | UR-05 | C-06, C-10 | IFC-02 | DD-BLD-05 | UT-029 | なし | なし |
| FR-CAT-03 | タグ | MVP | UR-02 | C-01, C-20 | IFC-03 | DD-DOM-04, DD-UPD-01 | UT-082, UT-094, UT-107 | なし | なし |
| FR-CAT-04 | カテゴリの編集 | v1 | UR-05 | C-01, C-20 | IFC-03 | 対象外 | 対象外 | 対象外 | 対象外 |
| FR-CAT-05 | 店名ルールの自動分類 | MVP | UR-01, UR-05 | C-10, C-01, C-03, C-07, C-12, C-20 | IFC-02, IFC-03 | DD-DOM-11, DD-CLS-01, DD-UPD-01, DD-UI-15 | UT-138〜140, UT-142, UT-143 | IT-022, IT-023 | ST-35 |
| FR-CAT-06 | ルールの学習 | MVP | UR-05 | C-10, C-20 | IFC-03 | DD-CLS-02, DD-UPD-01 | UT-140〜142 | IT-023 | ST-35 |
| FR-TPL-01 | 解析規則をデータに | MVP | UR-06 | C-04, C-05 | IFC-06 | DD-TPL-01, DD-TPL-03 | UT-016, UT-017 | なし | なし |
| FR-TPL-02 | 同梱テンプレート | MVP | UR-06 | C-05 | IFC-06 | DD-TPL-04, DD-TPL-05 | UT-014 | IT-016 | ST-22 |
| FR-TPL-03 | テンプレート配信 | EXT | UR-06, UR-07 | C-18 | IFC-06 | 対象外 | 対象外 | 対象外 | 対象外 |
| FR-TPL-04 | テンプレートの自作 | EXT | UR-06 | C-01, C-05 | — | 対象外 | 対象外 | 対象外 | 対象外 |
| FR-TPL-05 | 自作テンプレートの共有 | EXT | UR-06 | C-01 | — | 対象外 | 対象外 | 対象外 | 対象外 |
| FR-FIX-01 | 固定費 | MVP | UR-01 | C-16, C-20, C-12, C-01 | IFC-03 | DD-DOM-12, DD-FIX-01, DD-MNT-01, DD-UI-16 | UT-144, UT-145, UT-147 | IT-022, IT-023 | ST-36 |
| FR-SRC-01 | 検索・絞り込み | v1 | UR-05 | C-01, C-12 | IFC-03 | 対象外 | 対象外 | 対象外 | 対象外 |
| FR-WGT-01 | ウィジェット | v1 | UR-05 | C-17 | IFC-09 | 対象外 | 対象外 | 対象外 | 対象外 |
| FR-SIRI-01 | 今月の支出を聞く | v1 | UR-05 | C-19 | IFC-09 | 対象外 | 対象外 | 対象外 | 対象外 |
| FR-ONB-01 | オンボーディング | v1 | UR-01, UR-06 | C-01 | — | 対象外 | 対象外 | 対象外 | 対象外 |
| FR-SEC-01 | Face ID ロック | v1 | UR-07 | C-01 | — | 対象外 | 対象外 | 対象外 | 対象外 |

## 2. 業務ルール・インタフェース・データ

| 要求 | 概要 | UR | コンポーネント | IFC | DD | UT | IT | ST |
| --- | --- | --- | --- | --- | --- | --- | --- | --- |
| BR-01 | 取引種別ごとの計上 | UR-04 | C-06, C-08, C-09 | IFC-09 | DD-DOM-02 | UT-050, UT-055 | なし | なし |
| BR-02 | 取引の状態 | UR-04 | C-09 | IFC-09 | DD-BAL-01 | UT-048, UT-049 | なし | なし |
| BR-03 | 引落の振り分け | UR-04 | C-06 | IFC-02 | DD-BLD-03 | UT-006, UT-033〜035 | IT-008 | ST-11 |
| BR-04 | 予定 → 確定 | UR-04 | C-09 | IFC-05 | DD-BAL-01 | UT-033, UT-048 | IT-015 | ST-11 |
| BR-05 | 速報・確報の照合 | UR-01 | C-07 | IFC-10 | DD-REC-01 | UT-039〜043 | なし | なし |
| BR-06 | 内容名の学習 | UR-04 | C-07 | IFC-10 | DD-REC-03 | UT-046, UT-091 | なし | ST-12 |
| BR-07 | 推定残高の式 | UR-04 | C-09 | IFC-09 | DD-BAL-02 | UT-050, UT-051 | なし | なし |
| BR-08 | 残高補正 | UR-04 | C-20 | IFC-03 | DD-UPD-01 | UT-051 | なし | なし |
| BR-09 | 未済の照合 | UR-04 | C-07 | IFC-10 | DD-REC-02 | UT-026, UT-038, UT-044, UT-045, UT-048, UT-052, UT-072, UT-073 | IT-008 | なし |
| BR-10 | 集計対象 | UR-05 | C-08 | IFC-09 | DD-CAL-01 | UT-055, UT-056 | なし | ST-13 |
| BR-11 | 未払い額の式 | UR-04 | C-09 | IFC-09 | DD-BAL-03 | UT-053 | なし | なし |
| BR-12 | 請求額照合の対象期間 | UR-04 | C-09 | — | 対象外 | 対象外 | 対象外 | 対象外 |
| BR-13 | 反映日時 | UR-04 | C-06 | IFC-02 | DD-BLD-04 | UT-029, UT-043, UT-086 | なし | ST-15 |
| BR-14 | 金額は整数円 | UR-04 | C-04, C-12 | IFC-02 | DD-PAR-05 | UT-009 | なし | なし |
| BR-15 | 金額要入力は 0 円扱い | UR-04 | C-06, C-08, C-09, C-20 | IFC-09 | DD-BLD-01, DD-BAL-02 | UT-032 | なし | なし |
| BR-16 | 請求の期間と引落予定日 | UR-04 | C-09 | IFC-09 | DD-BIL-01 | UT-108, UT-109 | なし | ST-24 |
| BR-17 | 請求の金額と状態・事前通知との照合 | UR-04 | C-09, C-07 | IFC-09, IFC-10 | DD-BIL-02, DD-REC-04 | UT-111〜113, UT-120, UT-121 | IT-021 | ST-24 |
| BR-18 | 引落予定と使えるお金 | UR-04 | C-09 | IFC-09 | DD-BIL-02, DD-BIL-03 | UT-114, UT-115 | IT-021 | ST-25 |
| BR-19 | 資産の推移の各点 | UR-04 | C-09 | IFC-09 | DD-BIL-03 | UT-116 | なし | ST-25 |
| IF-01 | App Intent | UR-01 | C-02 | IFC-01 | DD-INT-01, DD-IMP-03 | なし | なし | ST-03 |
| IF-02 | テンプレート JSON | UR-06 | C-05 | IFC-06 | DD-TPL-01 | UT-014, UT-016, UT-017 | なし | なし |
| IF-03 | 通知のテキスト入力 | UR-02 | C-20 | IFC-08 | DD-UPD-02 | UT-079〜081 | なし | なし |
| IF-04 | バックアップ JSON | UR-07 | C-13 | IFC-07 | DD-BAK-01 | UT-097, UT-124, UT-146 | なし | なし |
| IF-05 | 取引 CSV | UR-05 | C-13 | IFC-07 | DD-BAK-02 | UT-100 | なし | なし |
| IF-06 | ショートカット起動 | UR-01 | C-01 | — | DD-UI-08 | なし | なし | ST-02 |
| IF-07 | テンプレート配信 | UR-06 | C-18 | IFC-06 | 対象外 | 対象外 | 対象外 | 対象外 |
| DR-01 | 端末内に保存 | UR-07 | C-12 | IFC-03 | DD-DAT-01 | なし | IT-001 | なし |
| DR-02 | 金額は整数 | UR-04 | C-12 | IFC-03 | DD-DOM-02 | UT-047 | なし | なし |
| DR-03 | 取引削除で元メールは残す | UR-01 | C-20, C-12 | IFC-03 | DD-UPD-01 | UT-089 | IT-002 | なし |
| DR-04 | 元メール本文の保持日数 | UR-07 | C-16, C-15 | IFC-03 | DD-MNT-01 | UT-102, UT-134 | IT-010, IT-014 | なし |
| DR-05 | 5 万件の保存 | UR-05 | C-12 | IFC-03 | DD-DAT-02 | UT-104 | IT-001, IT-017 | なし |
| DR-06 | スキーマの移行 | UR-01 | C-12 | — | DD-DAT-01 | なし | IT-005, IT-020, IT-022 | ST-23 |

## 3. 非機能要求

| 要求 | 概要 | UR | 実現（AD・C） | DD | UT | IT | ST |
| --- | --- | --- | --- | --- | --- | --- | --- |
| NFR-01 | 通信の制限 | UR-07 | AD-12, C-18 | DD-APP-02 | なし | なし | ST-19 |
| NFR-02 | ロック中の書き込み | UR-01, UR-07 | AD-05, C-12 | DD-APP-02, DD-DAT-02 | なし | なし | ST-17 |
| NFR-03 | 取込 1 秒以内 | UR-01 | AD-07, C-03, C-04 | DD-IMP-01, DD-TPL-03 | なし | IT-017 | なし |
| NFR-04 | 5 万件の一覧・集計 | UR-05 | AD-07, C-08, C-09, C-12 | DD-DAT-02 | なし | IT-017, IT-018 | なし |
| NFR-05 | データを壊さない | UR-01 | AD-08, C-03, C-12 | DD-PRT-01, DD-DAT-02 | UT-069, UT-077 | なし | なし |
| NFR-06 | アクセシビリティ | UR-05 | C-01 | DD-UI-01〜09, DD-UI-13 | なし | なし | ST-21, ST-28 |
| NFR-07 | 表記 | UR-06 | C-01, C-05 | DD-TPL-02, DD-UI-08 | なし | なし | ST-22 |
| NFR-08 | データの収集なし | UR-07 | AD-12 | DD-APP-02 | なし | なし | ST-22 |
| NFR-09 | iOS 17 以上 | — | AD-10 | DD-APP-02 | なし | なし | ST-01 |
| NFR-10 | 課金なし | UR-03 | — | DD-APP-02 | なし | なし | ST-22 |
| NFR-11 | テンプレートで対応 | UR-06 | C-04, C-05 | DD-TPL-01 | なし | なし | ST-22 |
| NFR-12 | iPhone のバックアップ | UR-07 | C-12 | DD-APP-02 | なし | IT-005 | なし |
| NFR-13 | 試験容易性 | — | AD-02, AD-03 | DD-PRT-01〜04 | なし | なし | ST-22 |

## 4. 網羅の確認（試験の段階）

| 確認 | 結果 |
| --- | --- |
| すべての UR が 1 つ以上の要求に展開されている | 7 / 7 |
| MVP のすべての要求が 1 つ以上のコンポーネントに割り当てられている | 済 |
| どの要求にも割り当てられていないコンポーネント | なし（C-17〜19 は v1・EXT の要求に対応） |
| MVP のすべての要求・業務ルール・IF・DR・NFR に DD がある | 済（BR-12 は v1） |
| 要検証事項（VER-01〜08）の扱い | ST で確かめる。VER-01〜04 は MVP 実装の最初に実機で先に確かめる（SAD RSK-01） |
| MVP のすべての要求・業務ルール・IF・DR・NFR に UT・IT・ST のどれかがある | 121 / 121（試験項目のない要求は、文書のスクリプトで 0 件を確認） |
| 試験の中で見つかった未実装 | FR-CAT-03 のタグの名前の変更・削除。実装して UT-107 を追加 |
| SRS 1.3 の追加分（FR-BAL-11〜16, FR-BAK-05, BR-16〜19） | UT-108〜124・IT-019〜021・ST-23〜26 を割り当てた。UT・IT はすべて合格（CI 実行 49669064143、コミット 119cfe1） |
| SRS 1.9 の追加分（FR-CAT-05, FR-CAT-06, FR-FIX-01） | UT-138〜147・IT-022, 023・ST-35, 36 を割り当てた。UT・IT はすべて合格（CI 実行 51354613893、コミット 643f437） |
| SRS 1.10 の追加分（FR-IMP-26、FR-IMP-23 の変更） | UT-129, 148〜151・IT-024・ST-37 を割り当てた。UT・IT はすべて合格（CI 実行 51569987390、コミット 4696b5c） |
