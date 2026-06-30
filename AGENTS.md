# AGENTS.md — Tochikan 開発の文脈(AIエージェント共通)

このファイルは Antigravity / Claude / Codex など**どのAIエージェントでも最初に読む**前提の文脈です。
旧 `HANDOFF.md`(2026-06-21)は古い箇所があるので、食い違ったら**こちらを優先**。

## アプリ概要
「街歩き中に気づいた場所を写真+ひとこと+位置で記録し、自分の“土地勘”を育てる」iOSアプリ。
段階: ①MVP=自分用ローカル記録(サーバ無し) → ②端末間同期(CloudKit Private) → ③公開/旅行者交換(自前BE+Web)。

- Xcode **27 beta** / iOS deployment target **26.0** / Swift **6**。プロジェクトは **xcodegen**(`project.yml`)生成。`Tochikan.xcodeproj` は **gitignore 済み**(コミットしない)。
- ターゲット3つ: `Tochikan`(アプリ) / `TochikanWidgets`(WidgetKit拡張: Live Activity + コントロール) / `TochikanCapture`(LockedCameraCapture拡張)。`Shared/` は全ターゲットで共有。

## ⚠️ ビルド/実機インストール(必読)
```
cd /Users/jion/Documents/tochikan        # 必ず main 本体で(worktreeからはNG: 他エージェントの未コミット分が抜ける)
xcodegen generate
xcodebuild -project Tochikan.xcodeproj -scheme Tochikan -configuration Debug \
  -destination 'generic/platform=iOS' -derivedDataPath /tmp/tochikan-main -allowProvisioningUpdates build
xcrun devicectl device install app --device CE7BD391-CBA0-58A4-8C98-A2542C73A2C1 \
  /tmp/tochikan-main/Build/Products/Debug-iphoneos/Tochikan.app
```
- 実機 = JionのiPhone(iPhone 16 Plus, iOS27)。署名は自動(`DEVELOPMENT_TEAM: BU2PH2UTNS`, automatic)。
- **install エラー `4016`** = 端末がロック中/同じWi-Fiにいない。**画面ロック解除＋同一Wi-Fi**で直る。`devicectl list devices` が `unavailable`↔`connected` を往復するので、stateを見ずに直接リトライが正解。
- **uninstall 禁止**(SwiftDataのデータ全消去)。install は上書き。
- デバッグビルドはコードが `Tochikan.debug.dylib` 側にあるので `strings` 確認はそちらを見る。
- ロック画面/カメラコントロール/Live Activity の実挙動は CLI/シミュレータで検証不可 → 実機手動確認が要る。

## データモデル(SwiftData, すべて CloudKit 互換ルール)
ルール: 全プロパティに初期値 or optional / `@Attribute(.unique)` 禁止 / リレーションは optional+inverse / id=UUID / `createdAt`/`updatedAt`/`deletedAt`(ソフト削除) / enum は String rawValue + Codable。

- **Place**(店・場所) ─pins→ **Pin**(気づき・訪問) ─photos→ **Photo**(crop情報付き, 画像はファイル領域) / ─audioClips→ **AudioClip**。
- Pin は Place に任意所属(`placeId`+`place`、`assignedPlaceId`/`rememberPlace`)。
- **セッション = 「日ごと」でピンから導出**(専用モデルは無い)。`createdAt` の同日でまとめる。`DayDetailView(date:)`。
  - ※以前あった時間ベースの `Walk` @Model は**廃止済み**。街歩きモードは Live Activity 表示のみ(`WalkSession`)。
- 画像/音声の実体は `MediaStore`(Application Support/Media)に保存、DBは `fileName` 参照。
  - **【重要: 今後の同期戦略】** 今後iCloud(CloudKit)同期を実装する際は、SwiftDataの `@Attribute(.externalStorage)` に丸投げするのではなく、**「自前で画像ファイルを同期するアプローチ（カスタム同期）」**をとる方針で決定済み。将来の自前サーバー（Web版）移行を見据え、ファイルベースの管理を維持するため。
- **UserCollection**(リスト): ユーザーが作成した「自作リスト」や公式の「人気リスト」。アイコンはSF Symbolではなく絵文字(Emoji)で管理。
- 匿名ID: `LocalIdentity.current`(端末内UUID)を全 `authorId` に。

## 主要機能と場所
- **地図**(`MapScreen`): 全画面MapKit。Place単位表示、タップでシート(`PinDetailView`/`PlaceView`)。右下コントロール(街歩き/データ入出力/地図種別/現在地)。
- **記録フォーム**(`PinFormView`, 2000行級): ぴこり風インスタントカメラ(島が開くfinder)+写真/音声/コメント。保存時にAIラベリング+逆ジオコーディング。
- **カメラ体験**(`InstantCameraSession` + 共有 `FilmFinder.swift`): フォームとロック画面拡張で**同じ**ファインダー(FILM/DOT/ASC、フィルムLCD、グレイン、Camera Control対応)。
- **フィルム/ディザ**(`ImageProcessing.swift` の `FilmPreset`): FILM(standard/color400/chrome/mono)、DOT(各種パレットディザ + **VIVID**=フルカラー216色量子化ディザ+彩度ブースト)、ASC(ASCII)。最終画像= `filmPreset.render(croppedToAspectFill(image,aspect), grain)`。
- **ロック画面記録**(`TochikanCapture` 拡張 + `Shared/TochikanCaptureIntent.swift`(CameraCaptureIntent) + `TochikanWidgets/CaptureControl.swift`): コントロールセンター/カメラコントロールから端末を解除せず撮影 → `session.sessionContentURL` に書き出し → 復帰後 `LockedCaptureIngest` が取り込んでピン化。拡張点 `EXExtensionPointIdentifier=com.apple.securecapture`、App Group不要。
- **タブ**(`RootTabView`): 地図/カレンダー/リスト(旧ノート・マガジン) + 右端「＋」(選択タブにせず即記録フォーム提示、閉じたら元タブ復帰)。
- **カレンダー**: 月グリッド。記録のある日に代表写真サムネイル、タップで `DayDetailView`。
- **場所紐付け**(`PinDetailView` の場所ピッカー / `PinFormView` の nearbyGroupingTray): 近接Place(80m)+近接POI(30m, `MapPlaceLookupService` は広域検索→距離で厳密絞り)+**店名検索**(距離無関係)。飲食Placeには **食べログ検索リンク**(`PlaceView`)。
- **AI**: iOS27 Foundation Models 前提(`FoundationModelsLabeler`/`LabelSuggesting`)。顔は検出のみ(`FaceDetection`)で本人識別はしない方針。

## UI規約
- 共通フォントは iOS 標準のフォントカスケード。日本語は **ヒラギノ角ゴシック系**、英数字は **San Francisco** で描画する(`Font.az(...)`)。カスタムフォント同梱は基本しない。
- iOS26純正タブはラベルにフォントを効かせられない → **タブはアイコンのみ**。
- 破壊的操作はソフト削除。空Place等は導出時/クリーンアップで非表示。

## 進め方
- コミットはユーザーが「コミット」と言ったとき。機能単位で日本語メッセージ。`main` に直接コミットしている(このリポジトリの慣習)。
- 判断が要るときは勝手に決めず確認する、がユーザーの好み。
- 旧経緯の詳細は `HANDOFF.md` も参照(ただし古い)。
