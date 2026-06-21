# 引き継ぎメモ(Tochikan / フィルム=ディザ統合)

最終更新: 2026-06-21 / 直近の作業者: Claude(codex と並行編集)

## ⚠️ 最重要:ビルド元に注意(今回の事故の原因)
- codex の作業は **本体 `/Users/jion/Documents/tochikan`(main)に未コミット**で置かれる。
- Claude 用 worktree(`.claude/worktrees/...`)は古いコミットから枝分かれしており codex の未コミット分を含まない。**そこからビルド→実機 install すると codex のフィルム機能が消えて見える**(今回これで「フィルムが消えた」事故。ユーザー曰く再発)。
- **実機ビルド/インストールは必ず本体(main)から**。install 後は **アプリを完全終了→再起動**しないと旧プロセスのまま(これも今回ハマった)。
- ビルド/インストール手順:
  ```
  cd /Users/jion/Documents/tochikan
  xcodegen generate
  xcodebuild -project Tochikan.xcodeproj -scheme Tochikan -destination 'generic/platform=iOS' \
    -derivedDataPath /tmp/tochikan-main -allowProvisioningUpdates build
  xcrun devicectl device install app --device CE7BD391-CBA0-58A4-8C98-A2542C73A2C1 \
    /tmp/tochikan-main/Build/Products/Debug-iphoneos/Tochikan.app
  ```
  ※ install 後に `.app` の mtime を確認。**uninstall 禁止(データ全消去)**。
  ※ ビルドが古いまま疑わしい時は `rm -rf /tmp/tochikan-main` してクリーンビルド。バイナリ確認は `strings .../Tochikan.debug.dylib | grep POSTCARD` 等(debug はコードが .debug.dylib 側)。

## 現状(2026-06-22 に main へコミット整理済み)
それまで未コミットで混在していた作業を、機能ごとに main へ分割コミットした(古い順):
1. タブ構成(地図/カレンダー/ノート) … `RootTabView`/`AppNavigation`/`TochikanApp`/`MapScreen`
2. AIラベリングを複数画像入力に … `FoundationModelsLabeler`/`LabelSuggesting`/`PinDetailView`
3. 近隣Place候補(MapKit)の基盤 … 下の「Placeの全体像」参照
4. フィルム=ディザ撮影エンジン … `ImageProcessing`/`Font+Azeret`/`851H-kktt_004.ttf`/`InstantCameraSession`
5. 記録画面に上記を統合 … `PinFormView`(フィルム/Place/複数写真AIの統合点。行レベルで絡むため1コミット)

退避: コミット前の全状態は枝 `snapshot/installed-20260622`、実機ビルド済み .app は
`~/Documents/tochikan-backups/installed-app-20260622-0008/` に保存済み。

### Placeの全体像(近隣まとめ + MapKit候補)
- `MapPlaceLookupService`(新規)= 現在地から半径90m・最大5件のPOIを `MKLocalSearch` で取得し
  `MapPlaceCandidate`(名前/距離/電話/URL/住所/`PinCategory`変換)で返す。
- `Place` モデルに `mapItemIdentifier`/`pointOfInterestCategory`/`phoneNumber`/`urlString` を追加
  (全 optional・CloudKit互換)。`PlaceSource` に `mapKitSuggested`/`mapKitConfirmed`/`aiSuggested`。
- UI(`PinFormView`): finder を閉じると `nearbyGroupingTray`(近くにまとめる)に既存Place/近接Pin/
  **MapKit候補チップ** が出る。候補を選ぶと `applyGrouping` の `.mapPlace` で `Place` を生成し
  `source = .mapKitConfirmed`、電話/URL/カテゴリを"事実"として焼く。`aiContext` で確定Placeの
  名前/カテゴリ/MapKitカテゴリ/住所を「確定した事実」としてAIへ渡す(タグが事実寄りになる)。
- `PlaceView` に電話/Web表示。エクスポート/インポート(`DataPortability`/`ExportModels`)も対応済み。

### フィルムの全体像(codex 実装 + Claude のディザ統合)
- `FilmPreset`(`ImageProcessing.swift`)= フラットな enum。各 case が `label`/`symbolName`/`render(_:)` を持つ。
  - codex 既存: `standard`(STD) / `color400`(REALA ACE) / `chrome` / `mono` / `ascii`(ASCII 851、専用フォント+文字描画)。
  - **Claude 追加=ディザ6種**: `ditherMono`(1-BIT 白灰黒) / `ditherPostcard`(POSTCARD) / `ditherSepia`(SEPIA) / `ditherRiso`(RISO) / `ditherMuted`(FADED) / `ditherGame`(POCKET=ゲームボーイ風 緑4階調)。
- ディザ処理 = `ImageProcessing.swift` の `ditherPalette`(case→RGB配列)+ `dithered()`。**低解像度(長辺 `ditherResolution`=120)で 4×4 Bayer オーダードディザ→最近傍減色→ニアレストネイバーで `outputDimension`=1280 に拡大**して粒を焼き付ける。`render()` 冒頭で `if let palette = ditherPalette { return dithered }`。
- UI(`PinFormView.swift`): finder を開くとコメント欄が **`filmSwipeSelector`(カートリッジ横スワイプ)** に入れ替わる(`commentSlot`)。カートリッジ見た目は `filmCartridge*` 7関数(全ディザ case 追記済み)。プレビューは **`FilmPreviewModifier`** の軽い近似(彩度/コントラスト/tint/ビネット、全ディザ case 追記済み)=**実ドットは出ない**。撮影時に `preset.render()` で本物を焼く(`captureNormal`/`captureBeReal`)。
- 物理ボタン: primary=撮影 / secondary(音量down)=`cycleFilmPreset`。Camera Control にもフィルム picker 登録(`InstantCameraSession`)。
- ドットが見えるよう、`artifactCard`/`artifactListIcon` の写真表示に **`.interpolation(.none)`** を付与(縮小で粒が潰れるのを防止)。

### 検証済み
- main からクリーンビルド `BUILD SUCCEEDED`、実機 install 済み。dylib に `1-BIT/POSTCARD/POCKET/FADED/REALA ACE/filmSwipeSelector` 文字列を確認。
- 減色(色味変化)は効いている。ドット可視化は上記 interpolation 修正済み(ユーザー最終確認は途中)。

## 残タスク(次やること)
1. **保存後の詳細表示(`PinDetailView` の大きい写真)でもディザのドットを綺麗に出す**。今は未対応(通常写真も巻き込むため触っていない)。→ `Photo` モデルに「ディザ済み」フラグを持たせ、その写真だけ `.interpolation(.none)` で表示するのが筋。`DraftPhoto.isDithered`(未追加)→保存時に `Photo` へ、の流れ。
2. **色味・粒感の実機チューニング**: `ImageProcessing.swift` 冒頭の `ditherResolution`(粒の粗さ、今120)/`outputDimension`(1280)/`ditherSpread`(ディザ強度70)、各パレットRGB。ユーザーは色味が気になっている。
3. **プリセット名は仮**(POSTCARD/POCKET/FADED 等)。命名変更可。実在ブランド名は避ける方針(codex コメント参照)。
4. **コミット戦略**: 2026-06-22 に機能別へ分割コミット済み(上記「現状」)。以降は機能ごとにコミットする。
5. **退避物の後始末**: 動作確認が取れたら枝 `snapshot/installed-20260622` とバックアップ .app を削除してよい。

## キーファイル
- `Tochikan/Services/ImageProcessing.swift` … `FilmPreset`(label/symbol/ditherPalette/render)+ `dithered()`/ASCII。
- `Tochikan/Views/PinFormView.swift` … 記録ページ。`filmSwipeSelector`/`filmCartridge*`、`FilmPreviewModifier`、`captureNormal`/`captureBeReal`、`commentSlot`、`artifactCard`。
- `Tochikan/Views/InstantCameraSession.swift` … AVCaptureSession、Camera Control(zoom/ピッカー/フィルム picker)、`setFilmPreset`、ASCIIフレーム配信。
