import SwiftUI

struct ContentView: View {
    @EnvironmentObject private var library: PhotosLibrary
    @EnvironmentObject private var player: PlayerManager
    @State private var showingPlayer = false

    var body: some View {
        NavigationStack {
            Group {
                switch library.authorizationStatus {
                case .authorized, .limited:
                    VideoListView { item in
                        player.play(item: item, in: library.videos)
                        showingPlayer = true
                    }
                case .notDetermined:
                    ContentUnavailableViewCompat(
                        title: "写真へのアクセスが必要です",
                        systemImage: "photo.on.rectangle.angled",
                        description: "写真ライブラリの動画を再生するために、アクセス許可をお願いします。"
                    )
                case .denied, .restricted:
                    deniedView
                @unknown default:
                    deniedView
                }
            }
            .navigationTitle("BG Video")
            .safeAreaInset(edge: .bottom) {
                if player.currentItem != nil && !showingPlayer {
                    MiniPlayerBar {
                        showingPlayer = true
                    }
                }
            }
            .fullScreenCover(isPresented: $showingPlayer) {
                PlayerScreen()
            }
        }
        .onAppear {
            library.requestAccessAndLoad()
        }
    }

    private var deniedView: some View {
        VStack(spacing: 16) {
            ContentUnavailableViewCompat(
                title: "写真へのアクセスが許可されていません",
                systemImage: "lock.slash",
                description: "設定アプリで「BG Video」の写真アクセスを許可してください。許可しないと動画を再生できません。"
            )
            Button("設定を開く") {
                library.openSettings()
            }
            .buttonStyle(.borderedProminent)
            Button("再読み込み") {
                library.requestAccessAndLoad()
            }
            .buttonStyle(.bordered)
        }
        .padding()
    }
}

/// 下部のミニプレイヤー（再生中の動画へ戻る）。
private struct MiniPlayerBar: View {
    @EnvironmentObject private var player: PlayerManager
    var onTap: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            if let item = player.currentItem {
                ThumbnailView(asset: item.asset)
                    .frame(width: 64, height: 36)
                    .clipped()
                    .cornerRadius(4)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(player.currentItem?.title ?? "")
                    .font(.subheadline)
                    .lineLimit(1)
                Text("写真の動画")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Button {
                player.togglePlayPause()
            } label: {
                Image(systemName: player.isPlaying ? "pause.fill" : "play.fill")
                    .font(.title3)
            }
            Button {
                player.playNext()
            } label: {
                Image(systemName: "forward.fill")
            }
            .disabled(!player.hasNext)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(.ultraThinMaterial)
        .contentShape(Rectangle())
        .onTapGesture { onTap() }
    }
}

/// 再生画面（映像＋操作）。
struct PlayerScreen: View {
    @EnvironmentObject private var player: PlayerManager
    @Environment(\.dismiss) private var dismiss
    @StateObject private var pipManager = PiPManager()
    @State private var sliderValue: Double = 0
    @State private var isScrubbing = false

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            VStack(spacing: 16) {
                HStack {
                    Button {
                        dismiss()
                    } label: {
                        Image(systemName: "chevron.down")
                            .font(.title3)
                            .foregroundStyle(.white)
                    }
                    Spacer()
                    Text("再生中")
                        .font(.subheadline)
                        .foregroundStyle(.white.opacity(0.8))
                    Spacer()
                    Button {
                        pipManager.toggle()
                    } label: {
                        Image(systemName: "pip.enter")
                            .font(.title3)
                            .foregroundStyle(.white)
                    }
                    .disabled(!pipManager.isPossible)
                    .opacity(pipManager.isPossible ? 1 : 0.4)
                    .accessibilityLabel("ピクチャ・イン・ピクチャ")
                }
                .padding(.horizontal)

                ZStack {
                    PlayerLayerView(player: player.player, pipManager: pipManager)
                        .aspectRatio(16 / 9, contentMode: .fit)
                    if player.isLoadingAsset {
                        ProgressView()
                            .tint(.white)
                    }
                }
                .onTapGesture {
                    player.togglePlayPause()
                }

                VStack(spacing: 4) {
                    Text(player.currentItem?.title ?? "写真の動画")
                        .font(.headline)
                        .foregroundStyle(.white)
                        .lineLimit(1)
                    Text("写真の動画")
                        .font(.subheadline)
                        .foregroundStyle(.white.opacity(0.7))
                }

                // シークバー
                VStack(spacing: 4) {
                    Slider(value: Binding(
                        get: { isScrubbing ? sliderValue : player.currentTime },
                        set: { sliderValue = $0 }
                    ), in: 0...max(player.duration, 1), onEditingChanged: { editing in
                        if editing {
                            isScrubbing = true
                            sliderValue = player.currentTime
                        } else {
                            isScrubbing = false
                            player.seek(to: sliderValue)
                        }
                    })
                    .tint(.white)
                    .disabled(!(player.duration > 0))
                    HStack {
                        Text(VideoItem.durationText(player.currentTime))
                        Spacer()
                        Text(VideoItem.durationText(player.duration))
                    }
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.white.opacity(0.7))
                }
                .padding(.horizontal)

                // 音量スライダー（アプリ内音量、システム音量に掛け合わされる）
                HStack(spacing: 8) {
                    Image(systemName: "speaker.fill")
                    Slider(value: Binding(
                        get: { Double(player.volume) },
                        set: { player.volume = Float($0) }
                    ), in: 0...1)
                    Image(systemName: "speaker.wave.3.fill")
                }
                .font(.caption)
                .foregroundStyle(.white.opacity(0.8))
                .tint(.white)
                .padding(.horizontal)

                // 送り／戻し・再生コントロール
                HStack(spacing: 28) {
                    Button { player.playPrevious() } label: {
                        Image(systemName: "backward.fill").font(.title2)
                    }
                    .disabled(!player.hasPrevious)
                    Button { player.skip(by: -15) } label: {
                        Image(systemName: "gobackward.15").font(.title2)
                    }
                    Button { player.togglePlayPause() } label: {
                        Image(systemName: player.isPlaying ? "pause.circle.fill" : "play.circle.fill")
                            .font(.system(size: 56))
                    }
                    Button { player.skip(by: 15) } label: {
                        Image(systemName: "goforward.15").font(.title2)
                    }
                    Button { player.playNext() } label: {
                        Image(systemName: "forward.fill").font(.title2)
                    }
                    .disabled(!player.hasNext)
                }
                .foregroundStyle(.white)

                HStack(spacing: 24) {
                    Toggle(isOn: $player.isRepeatOne) {
                        Label("リピート", systemImage: "repeat.1")
                            .font(.caption)
                    }
                    .toggleStyle(.button)
                    .tint(player.isRepeatOne ? .white : .gray)

                    Toggle(isOn: $player.isShuffle) {
                        Label("シャッフル", systemImage: "shuffle")
                            .font(.caption)
                    }
                    .toggleStyle(.button)
                    .tint(player.isShuffle ? .white : .gray)
                }
                .foregroundStyle(.white)

                Text("画面をロックしても音声は再生され続けます。コントロールセンターやロック画面からも操作できます。")
                    .font(.caption)
                    .foregroundStyle(.white.opacity(0.6))
                    .multilineTextAlignment(.center)
                    .padding(.horizontal)

                Spacer()
            }
            .padding(.top, 12)
        }
    }
}
