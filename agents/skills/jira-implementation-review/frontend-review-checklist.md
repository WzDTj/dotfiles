# FrontEnd Self&Code Review 確認リスト

内容の説明: [https://comiru.atlassian.net/wiki/spaces/COM/pages/1796505832?atl\_f=PAGETREE](https://comiru.atlassian.net/wiki/spaces/COM/pages/1796505832?atl_f=PAGETREE) 

| **番号** | **項目** | **結果** |
| --- | --- | --- |
| 1001 | 初期化データの途中変更なし |  |
| 1002 | 共通モジュール変数、関数を優先的に使用する |  |
| 1003 | 関係ないcodeの改修なし |  |
| 1004 | if 条件＆ OR条件使用有無if / else または if / elseif の新しいコード 条件コメントとチェック |  |
| 1005 | パラメータ検証 |  |
| 1006 | 共通パーツ（検索する際に影響の有無） |  |
| 1007 | 既存変数へのカバー |  |
| 1008 | 如果更改了保护者和讲师共通的代码，是否确认了对保护者（讲师）没有影响？ 保護者と講師の処理が共通になっているコードを変更した場合、保護者側（講師側）に影響がないことを確認しましたか？ |  |
| 1009 | 当和学年相关时，是否确认了不明(=0)也能正常运行？ 学年が関連する場合、不明(=0)も正常に処理されることを確認しましたか？ |  |
| 1010 | 前後端相關邏輯代碼有沒有同時修正 ? Frontendとbackendのcode機能は同期して修正されていますか |  |
| 1011 | 确认ComiruApp上与Web端表现一致 Comiru AppとWebの一致性 |  |
| 2001 | (vue) 固定コンポーネントpropsデータ型 |  |
| 2002 | v-for? key & v-forなしv-if同時利用 |  |
| 2003 | 外部コンポーネント使用でleave時destoryIF vue beforeDestroy |  |
| 2004 | jqueryの場合、項目の紐づけはすべてonを使用する |  |
| 2005 | cssはcssファイルに、jsはjsファイルに、且phpテンプレート言語なし |  |
| 2006 | promiseが統一にajaxを使用する例:$.ajax().done().fail().always() |  |
| 2007 | サードパーティのライブラリはpublicに保管し、版号あり、重複なし、cdn使用なし |  |
| 2008 | “===” と if{}(波括弧) |  |
| 2009 | form submit じゃなくてajax使う |  |
| 2010 | Devtoolでエラー確認 |  |
