# BG Video

写真ライブラリの **動画だけ** を再生する iPhone / iPad アプリです。
Apple Music のように、画面をロックしたりアプリを閉じたりしても **音声が再生され続けます**。

- Bundle ID: `jp.hinatabokko.bgvideoplayer`
- 対応: iOS 16 以上 / Swift 5 / SwiftUI
- 表示名: BG Video

## 機能

- 写真ライブラリの動画だけを新しい順に一覧表示（サムネイル・再生時間・日時）
- タップで再生。前／次の動画へ移動、終わったら自動で次の動画へ
- **バックグラウンド再生**: `AVAudioSession`（`.playback` / `.moviePlayback`）＋ `UIBackgroundModes: audio` で、ロック中・他アプリ使用中も音声が続きます
- ロック画面／コントロールセンター対応: Now Playing にタイトル（撮影日時）・経過時間・総時間・サムネイル画像を表示し、再生／一時停止・前後15秒・シーク・前／次を操作可能（AirPods の操作にも対応）
- ピクチャ・イン・ピクチャ（PiP）ボタン
- シークバー、±15秒、リピート（1曲リピート）、シャッフル
- 写真アクセスが「制限付き」の場合は対象写真の追加選択、「拒否」の場合は設定アプリへの誘導を表示

### 正直な注意点（iOS の仕様）

- バックグラウンドで再生が続くのは **音声** です。画面をロックすると映像フレームは止まります（YouTube のバックグラウンド再生と同じ挙動）。映像を見続けたい場合は PiP を使ってください。
- iCloud 写真の動画は初回再生時にダウンロードが走ることがあります（Wi-Fi 推奨）。

## ビルド方法（GitHub Actions で未署名 IPA を作る）

このリポジトリを GitHub に push すると、`.github/workflows/build-ipa.yml` が macOS ランナーでビルドします。

1. GitHub で新規リポジトリを作成し、このフォルダの中身を push する
2. リポジトリの **Actions** タブ → 「Build unsigned IPA」→ **Run workflow**（push to main でも自動実行）
3. 完了すると次の2か所から IPA が取得できます
   - Actions の実行結果ページの Artifacts: `BGVideoPlayer-IPA`
   - Releases の `build`（`BGVideoPlayer-unsigned.ipa` を上書き更新）

ビルドは署名なし（`CODE_SIGNING_ALLOWED=NO`）で行われます。IPA は SideStore / AltStore がインストール時にあなたの Apple ID で再署名します。

> 注意: GitHub App（コネクタ）経由の push ではワークフローファイル（`.github/workflows/*.yml`）が 403 で弾かれることがあります。その場合は GitHub の Web 画面からこのファイルを手動で追加してください（過去の FaceAuthApp でも同じ対応をしました）。

## インストール方法（SideStore / AltStore）

1. iPhone で SideStore（推奨）または AltStore を用意する
2. Releases から `BGVideoPlayer-unsigned.ipa` をダウンロードする
3. SideStore / AltStore で IPA を選んでインストールする
4. 初回起動時に「開発元を信頼」が必要な場合は、設定 → 一般 → VPNとデバイス管理 で自分の Apple ID を信頼し、開発者モードを有効化する
5. 起動したら写真アクセスを許可する（「すべての写真」または「選択した写真」）

### 無料 Apple ID の制限

- 同時にインストールできるアプリは **3つまで**（SideStore / AltStore 自体も1枠使います）
- 署名の有効期限は **7日間**。期限前に同じ Wi-Fi で SideStore / AltStore から更新（リフレッシュ）してください

## ローカル構成

```
BGVideoPlayer.xcodeproj/     手書きの Xcode プロジェクト（共有スキーム付き）
BGVideoPlayer/
  BGVideoPlayerApp.swift     @main
  ContentView.swift          ルート画面・ミニプレイヤー・再生画面
  VideoListView.swift        動画一覧・サムネイル
  PhotosLibrary.swift        PHPhotoLibrary 連携（動画フェッチ）
  PlayerManager.swift        AVPlayer・バックグラウンド音声・Now Playing・リモートコマンド
  PlayerView.swift           AVPlayerLayer 表示・PiP
  Info.plist                 UIBackgroundModes=audio、写真用途説明
.github/workflows/build-ipa.yml
```
