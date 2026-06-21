# 引き継ぎメモ(Tochikan / カメラ周り)

最終更新: 2026-06-21 / 直近の作業者: Claude(別途 codex と並行編集あり)

## いまの状態
- Git管理あり。各変更ごとにコミット済み。作業ツリーはクリーン。
- カメラUI = `Tochikan/Views/PinFormView.swift`(記録ページ)+ `InstantCameraSession.swift`。
- ビルド/インストール手順:
  ```
  xcodegen generate
  xcodebuild -project Tochikan.xcodeproj -scheme Tochikan -destination 'generic/platform=iOS' -derivedDataPath /tmp/tochikan-dev -allowProvisioningUpdates build
  # .app は /tmp/tochikan-dev/Build/Products/Debug-iphoneos/Tochikan.app
  xcrun devicectl device install app --device CE7BD391-CBA0-58A4-8C98-A2542C73A2C1 <App>
  ```
  ※ `devicectl list` が "unavailable" でも install を直接リトライすれば入る。**uninstallは禁止(データ全消去)**。
  ※ 差分ビルドで .app が更新されない事故があったので、`.app` の mtime を毎回確認。

## 進行中タスク:右端ズームルーラー(ゴール=Apple純正カメラコントロール・ピッカーの再現)
`PinFormView.zoomRail`(`@State zoomValue`)。ファインダーを開く(`finderProgress > 0.6`)と右端に表示。

### 済
- 縦長パネル(左角丸・右辺フラットで画面の縁に接続)+ 精細な目盛り + 中央に黄色インジケータ線 + 中央に黄色の数値。
- 位置 = `proxy.size.height * 0.24` 下げ(= 約76%、iPhone 16系のカメラコントロール物理位置の近似)。

### 残(次やること)
1. **ステップ2: 上下ドラッグで実ズーム** — ルーラーをドラッグ → `zoomValue` と目盛りが動き、`InstantCameraSession` の `videoZoomFactor` を変更。`InstantCameraSession` に zoom 設定の公開メソッドを足す(`setZoomSync` あり、`applyPreset` あり)。
2. **操作中は自作を隠す** — 純正オーバーレイは Camera Control 操作中だけ出て自作と重なる。`InstantCameraSession` は `AVCaptureSessionControlsDelegate` 準拠済み(`sessionControlsDidBecomeActive/Inactive` は空実装)。ここでフラグを立てて PinFormView に伝え、操作中は `zoomRail` を隠すと綺麗。
3. 見た目の微調整(パネル幅/丸み・目盛り長さ・数値位置・高さ)。

### 判明した制約(重要)
- **Camera Control の画面座標を取る公開APIは無い** → 位置は画面比率で近似するしかない。
- **音量ボタンと Camera Control 押下は同一API**(`onCameraCaptureEvent`、primary=音量up+カメコン / secondary=音量down)。個別分離不可。現状: primary=撮影、secondary(音量down)=撮影モード切替(`cycleStyle`)。
- **Apple の Photographic Styles は第三者カメラで使用不可**。色スタイルは独自フィルター実装が必要(将来 `cycleStyle` を差し替え)。
- Camera Control のピッカー/スライダーUIは**システム描画で常時表示固定は不可**(だから自作で再現している)。

## カメラ周りのキーファイル
- `PinFormView.swift` … 記録ページ本体。`cameraPanel`(島拡張ファインダー)、`finderDragGesture`/`setFinder`(開閉アニメ)、`zoomRail`、`bottomBar`、`onCameraCaptureEvent`、`captureNormal/captureBeReal`。
- `InstantCameraSession.swift` … AVCaptureSession、前後反転、フラッシュ、Camera Control(zoomスライダー+内/0.5×/1×/2×ピッカー `applyPreset`)。
- `InstantFrame.swift` … 白フチ仕上げ。`DualPhotoView.swift` … BeReal合成。
