# BackEnd Self&Code Review 確認リスト

内容の説明: [https://comiru.atlassian.net/wiki/spaces/COM/pages/1796505832?atl\_f=PAGETREE](https://comiru.atlassian.net/wiki/spaces/COM/pages/1796505832?atl_f=PAGETREE) 

| **番号** | **項目** | **結果** |
| --- | --- | --- |
| 1001 | 初期化データの途中変更なし |   |
| 1002 | 共通モジュール変数、関数を優先的に使用する |   |
| 1003 | 関係ないcodeの改修なし |   |
| 1004 | if 条件＆ OR条件使用有無if / else または if / elseif の新しいコード 条件コメントとチェック |   |
| 1005 | パラメータ検証 |   |
| 1006 | 共通パーツ（検索する際に影響の有無） |   |
| 1007 | 既存変数へのカバー |   |
| 1008 | 如果更改了保护者和讲师共通的代码，是否确认了对保护者（讲师）没有影响？ 保護者と講師の処理が共通になっているコードを変更した場合、保護者側（講師側）に影響がないことを確認しましたか？ |   |
| 1009 | 当和学年相关时，是否确认了不明(=0)也能正常运行？ 学年が関連する場合、不明(=0)も正常に処理されることを確認しましたか？ |   |
| 1010 | 前後端相關邏輯代碼有沒有同時修正 ? Frontendとbackendのcode機能は同期して修正されていますか |   |
| 1011 | 确认ComiruApp上与Web端表现一致 Comiru AppとWebの一致性 |   |
| 3001 | プッシュ通知（App / Line / メール） |   |
| 3002 | CSV（包括 **处理上传时是否正确去除了潜在的BOM字符**） |   |
| 3003 | データベース OrWhere(eloquent) / andWhere(doctrine) |   |
| 3004 | データベース SELECT setval(val)  ##### (デフォルトのDB facadeを使わず、該当する model クラスでDB 接続を獲得すること) |   |
| 3005 | SQL文内の重複するカラム全てにどのテーブルのカラムなのか追記する（**ambiguous column** エラーがないこと） |   |
| 3006 | 権限（データ検証、所属する学校/会社） |   |
| 3007 | Composer.json |   |
| 3008 | Comiru側 ( app.php )ファイル |   |
| 3009 | N+1 のSQL(Foreach内) |   |
| 3010 | Migration can rollback |   |
| 3011 | 如果添加了route，是否将route也添加到了Permission.php中？ routeを追加した場合、Permission.phpにrouteを追加しましたか？ |   |
| 3012 | SchoolSettings.php 設定同步 ( Comiru, Admin, Adminplus) SchoolSettings.php 設定同期 ( Comiru, Admin, Adminplus) |   |
| 3013 | 學校設定 (school.settings) 抓取方式使用既有方法 (ex. school.getsettings()) 学校設定 (school.settings) 取る時既にある方法使う (ex. school.getsettings()) |  |
| 3014 | UnitTest |  |
