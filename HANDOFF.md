# 引き継ぎメモ 2026-06-30(Codex / リスト画面 Apple Books 風 UI)

この節が最新。旧 `HANDOFF.md` の下部は 2026-06-21/22 のフィルム統合メモで、古い箇所がある。全体方針は `AGENTS.md` を優先しつつ、**リスト画面まわりの現状はこの節を優先**。

## 作業場所・検証コマンド
- 作業ディレクトリ: `/Users/jion/Documents/tochikan`
- 触っている中心ファイル: `Tochikan/Views/Lists/ListBooksHomeView.swift`
- 実機ビルド/インストールは必ず main 本体から行う。worktree からは NG。
- 直近のビルド/インストール手順:
  ```bash
  cd /Users/jion/Documents/tochikan
  xcodegen generate
  xcodebuild -project Tochikan.xcodeproj -scheme Tochikan -configuration Debug \
    -destination 'generic/platform=iOS' -derivedDataPath /tmp/tochikan-main -allowProvisioningUpdates build
  xcrun devicectl device install app --device CE7BD391-CBA0-58A4-8C98-A2542C73A2C1 \
    /tmp/tochikan-main/Build/Products/Debug-iphoneos/Tochikan.app
  ```
- 直近の状態では `BUILD SUCCEEDED`、実機 install 成功済み。
- 既存 warning: `ListBooksHomeView.swift` 内の `UIDevice.current.name` が main actor-isolated という warning が出る。今回のリスト詳細 pull 挙動とは無関係。

## ユーザーの最新要求
Apple Books の本詳細ページのように、リスト詳細カードを下に引いたとき:

1. 背後の shelf/list home が本当に透けて見える。
2. かなり下まで弾ける、深く pull できる。
3. pull 中に不自然な人工バウンスで操作を邪魔しない。
4. shelf に戻る/閉じる時だけ、ほんの少しバウンスする。
5. 参考画像 `/Users/jion/Downloads/IMG_6968.PNG` のように「前面カードの裏に元画面が見えている」状態にしたい。

ユーザーからの直近フィードバック:
- 「全然再現できていない」
- 「透けていない」
- 原因特定と改善方針を求められた。

## 現状の実装
`ListBooksHomeView.swift` には Apple Books 風のリスト UI がある。

- メインのリスト画面は shelf 形式。
- 詳細表示は `ListBooksDetailOverlay` と `ListBooksDetailCard`。
- 横方向のページ切り替えは `ScrollView(.horizontal)` + `.scrollTargetBehavior(.viewAligned(limitBehavior: .always))` + `.scrollPosition($config.scrollPosition)`。
  - ここは以前、独自 drag 実装に変えてページ遷移品質が悪化したため、現在は SwiftUI のネイティブ scroll に戻している。
  - **次の作業者は、横ページングを安易にカスタム DragGesture 化しないこと。**
- 詳細カード内の縦スクロールは `ScrollView(.vertical)`。
- pull 距離は `onScrollGeometryChange` で `rawPullDistance = max(-offsetY, 0)` として取得している。
- `ListBooksDetailOverlay` 側で `activePullDistance` を受け取り、背景の dim opacity を少し下げる処理が入っている。
- close アニメーションだけ `.spring(response: 0.34, dampingFraction: 0.84, blendDuration: 0.04)` にしてある。

直近で一度入れて外したもの:
- `pullDistance` を state に持ち、詳細カード全体へ `.offset(y: pullDistance)` と `.scaleEffect(...)` をかけた。
- しかし pull 中に人工的なバウンスが発生し、「このエフェクトで下に引けない」と言われたため外した。
- その結果、現在は pull 中の邪魔は減ったが、Apple Books 風の「かなり下まで弾ける」「背後が透ける」再現はまだ弱い。

## 未達の原因
現在の問題は SwiftUI の限界ではなく、**レイヤー構造の設計が Apple Books と違う**こと。

### 1. 詳細カード自身が背後を隠している
`ListBooksDetailCard` の外側 `.background` に、`detailTopShape.fill(ListBooksPalette.color(for: item).gradient)` が敷かれている。
これが `ScrollView` の背面に残り、pull しても shelf ではなく半透明っぽい灰色/色面が見える。

該当箇所の目安:
- `ListBooksHomeView.swift` の `ListBooksDetailCard.body` 後半、`.background { detailTopShape ... }`

この背景は「topCard の背景」と「詳細カード全体の backing」が混ざっている。Apple Books 風にするには、背後を見せたい場面でここが邪魔。

### 2. dim だけ薄くしても透けない
`ListBooksDetailOverlay` で `dimOpacity` は pull に応じて下げているが、その下に上記の不透明なカード背景があるため、実際には shelf まで透けない。

「透けている」のは dim レイヤーだけで、ユーザーが求めている「詳細ページの裏に元の棚が見える」状態ではない。

### 3. ScrollView の overscroll に任せているだけ
現状は詳細ページそのものが下に逃げるのではなく、縦 ScrollView の overscroll に近い動き。
Apple Books の参考は、前面の page/card surface 全体が下に移動して、上の隙間から元画面が見える。

### 4. 閉じる判定が早い
`shouldCloseByPull(rawPullDistance:)` は `rawPullDistance > 240` で即 close している。
これだと「結構下まで弾ける」前に閉じる。さらに、指を離した時ではなく距離を超えた瞬間に閉じるので Apple Books の感触から遠い。

## 次にやるべき改善方針
安全に要求へ近づけるなら、以下の順番で直す。

### Step 1: 透けない原因の背景を分離する
- `ListBooksDetailCard` 外側の固定 `.background { detailTopShape.fill(...) }` を外す、または pull 中だけ opacity を 0 に近づける。
- 色付き背景は `topCard` の `.background` に限定する。
- `detailPage` の白背景は下の本文ページとして残してよいが、pull 中に上へ白い余白が出るなら、top surface と本文ページを同じ moving surface として扱う。

### Step 2: 背景 dim をもっと薄くする
現在の `dimOpacity` は pull 最大でも `0.34` 程度で、参考より濃い。
目安:
- 通常詳細表示: `0.55〜0.65`
- pull 中深い状態: `0.10〜0.18`

ただし、dim を薄くするだけでは不十分。Step 1 でカード背面を消す必要がある。

### Step 3: 「詳細ページ全体」を動く surface として扱う
Apple Books 風にするには、`topCard + detailPage` をまとめた一つの前面 surface として、pull 距離に応じて下へ移動させる。

ただし前回の失敗から、単純に `ScrollView` 自体へ `offset` と `scaleEffect` をかけると操作が重くなる可能性がある。
おすすめは:
- `rawPullDistance` は `onScrollGeometryChange` で読む。
- 指についてくる間はアニメーションなし。
- 動かす対象は「背景 backing」ではなく、表示 surface の root。
- pull 中の scale は基本なし、入れてもごく弱くする。

### Step 4: 閉じる判定を「即時」から「リリース時」に寄せる
理想は DragGesture の `onEnded` で判定することだが、横 ScrollView と縦 ScrollView があるので gesture 競合に注意。
ネイティブ scroll 品質を守るなら:
- まずは閾値を `360〜420` に上げる。
- 即 close ではなく、`rawPullDistance` が深い時だけ close 候補にし、scroll が戻り始めた/offset が 0 に戻るタイミングで close する案もある。
- ただし SwiftUI の scroll end 検出が曖昧なら、最小限の `simultaneousGesture(DragGesture(minimumDistance: 12))` で vertical drag の ended だけ拾う。横方向 drag には反応しないよう `abs(translation.height) > abs(translation.width) * 1.4` などでガードする。

### Step 5: shelf に戻る時だけ spring
- pull 中は `.animation` をかけない。
- `close()` の `showDetailView = false` のアニメーションだけ spring。
- spring は現状の `.spring(response: 0.34, dampingFraction: 0.84, blendDuration: 0.04)` で悪くないが、強すぎるなら `dampingFraction: 0.90` にする。

## 避けるべきこと
- 横ページングを自作 DragGesture に置き換えない。前に品質が落ち、ユーザーから戻すよう言われた。
- pull 中に強い `.scaleEffect` をかけない。前回「下に引けない」原因になった。
- `ListBooksCoverView` の matchedGeometry/scrollPosition 周りを大きく崩さない。以前、別ページ移動後に表紙が変に見える問題があった。
- 旧フィルム関連や Pin/Place データ管理には触れない。今回の焦点はリスト詳細 UI の pull-down 挙動。

## ユーザーへ説明済みの見立て
ユーザーには以下を説明済み:

- 現状は「グレー幕だけ薄くしている」が、詳細カードの不透明背景が shelf を隠している。
- だから透けて見えない。
- Apple Books 風にするには、前面カード surface と背後 dim と shelf を分離し、カード全体が下に逃げる構造に直す必要がある。

## 参考画像
- ユーザーが求める挙動: `/Users/jion/Downloads/IMG_6968.PNG`
- 現状の失敗例: `/Users/jion/Downloads/IMG_6970.PNG`

---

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
