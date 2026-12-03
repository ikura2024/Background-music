import AVFoundation
import Combine
import MediaPlayer
import Photos
import UIKit

/// AVPlayer の再生・キュー・バックグラウンド音声・Now Playing・リモートコマンドを一括管理する。
@MainActor
final class PlayerManager: ObservableObject {
    let player = AVPlayer()

    @Published private(set) var currentItem: VideoItem?
    @Published private(set) var currentIndex: Int = -1
    @Published private(set) var isPlaying = false
    @Published private(set) var currentTime: TimeInterval = 0
    @Published private(set) var duration: TimeInterval = 0
    @Published var isRepeatOne = false
    @Published var isShuffle = false
    /// アプリ内音量（0.0〜1.0）。システム音量に掛け合わされる。
    @Published var volume: Float = 0.5 {
        didSet { player.volume = volume }
    }
    @Published private(set) var isLoadingAsset = false

    /// 再生キュー（ライブラリの並び順そのまま）。
    private(set) var queue: [VideoItem] = []

    private var timeObserver: Any?
    private var endObserver: NSObjectProtocol?
    private var statusObservation: NSKeyValueObservation?
    private var rateObservation: NSKeyValueObservation?
    private var assetRequestID: PHImageRequestID = PHInvalidImageRequestID
    private var artworkRequestID: PHImageRequestID = PHInvalidImageRequestID
    private var nowPlayingArtwork: MPMediaItemArtwork?
    private var remoteCommandsConfigured = false

    init() {
        player.actionAtItemEnd = .none
        player.volume = 0.5
        // バックグラウンドでも音声が止まらないよう、最初からカテゴリを用意する。
        configureAudioSession()
        configureRemoteCommands()
        addTimeObserver()
        rateObservation = player.observe(\.rate, options: [.new]) { [weak self] player, _ in
            Task { @MainActor in
                guard let self else { return }
                self.isPlaying = player.rate != 0
                self.updateNowPlaying()
            }
        }
    }

    deinit {
        if let timeObserver {
            player.removeTimeObserver(timeObserver)
        }
        if let endObserver {
            NotificationCenter.default.removeObserver(endObserver)
        }
        statusObservation?.invalidate()
        rateObservation?.invalidate()
        if assetRequestID != PHInvalidImageRequestID {
            PHImageManager.default().cancelImageRequest(assetRequestID)
        }
        if artworkRequestID != PHInvalidImageRequestID {
            PHImageManager.default().cancelImageRequest(artworkRequestID)
        }
    }

    // MARK: - Audio session（バックグラウンド再生の要）

    func configureAudioSession() {
        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.playback, mode: .moviePlayback, options: [])
            try session.setActive(true)
        } catch {
            print("AVAudioSession 設定失敗: \(error)")
        }
    }

    // MARK: - Queue / selection

    func setQueue(_ items: [VideoItem]) {
        queue = items
    }

    /// 指定した動画を再生する。
    func play(item: VideoItem, in items: [VideoItem]) {
        setQueue(items)
        if let idx = items.firstIndex(where: { $0.id == item.id }) {
            currentIndex = idx
        }
        load(item: item, autoplay: true)
    }

    func playNext() {
        guard !queue.isEmpty else { return }
        let next: Int
        if isShuffle, queue.count > 1 {
            var candidate = currentIndex
            while candidate == currentIndex {
                candidate = Int.random(in: 0..<queue.count)
            }
            next = candidate
        } else {
            next = currentIndex + 1
            guard next < queue.count else { return }
        }
        currentIndex = next
        load(item: queue[next], autoplay: true)
    }

    func playPrevious() {
        guard !queue.isEmpty else { return }
        // 3秒以上再生していたら先頭に戻る（ミュージックアプリの慣例）。
        if currentTime > 3 {
            seek(to: 0)
            return
        }
        let prev = currentIndex - 1
        guard prev >= 0 else {
            seek(to: 0)
            return
        }
        currentIndex = prev
        load(item: queue[prev], autoplay: true)
    }

    var hasNext: Bool {
        isShuffle ? queue.count > 1 : (currentIndex >= 0 && currentIndex + 1 < queue.count)
    }
    var hasPrevious: Bool { currentIndex > 0 || currentTime > 3 }

    // MARK: - Loading an asset

    private func load(item: VideoItem, autoplay: Bool) {
        // 前のアセット読み込み・オブザーバを片付ける。
        if assetRequestID != PHInvalidImageRequestID {
            PHImageManager.default().cancelImageRequest(assetRequestID)
            assetRequestID = PHInvalidImageRequestID
        }
        if let endObserver {
            NotificationCenter.default.removeObserver(endObserver)
            self.endObserver = nil
        }
        statusObservation?.invalidate()
        statusObservation = nil

        currentItem = item
        currentTime = 0
        duration = item.duration
        isLoadingAsset = true
        nowPlayingArtwork = nil
        loadArtwork(for: item)

        let options = PHVideoRequestOptions()
        options.deliveryMode = .highQualityFormat
        options.isNetworkAccessAllowed = true

        assetRequestID = PHImageManager.default().requestAVAsset(forVideo: item.asset, options: options) { [weak self] avAsset, _, info in
            let isDegraded = (info?[PHImageResultIsDegradedKey] as? Bool) ?? false
            if isDegraded { return } // 高画質版が後から来るので待つ
            Task { @MainActor in
                guard let self else { return }
                self.isLoadingAsset = false
                guard let avAsset else { return }
                // 別の動画へ切り替え済みなら無視する。
                guard self.currentItem?.id == item.id else { return }
                let playerItem = AVPlayerItem(asset: avAsset)
                self.attachEndObserver(to: playerItem)
                self.statusObservation = playerItem.observe(\.status, options: [.new]) { [weak self] observedItem, _ in
                    Task { @MainActor in
                        guard let self else { return }
                        if observedItem.status == .readyToPlay {
                            let d = observedItem.duration.seconds
                            if d.isFinite, d > 0 { self.duration = d }
                            self.updateNowPlaying()
                        }
                    }
                }
                self.player.replaceCurrentItem(with: playerItem)
                if autoplay {
                    self.play()
                }
                self.updateNowPlaying()
            }
        }
    }

    private func attachEndObserver(to playerItem: AVPlayerItem) {
        endObserver = NotificationCenter.default.addObserver(
            forName: .AVPlayerItemDidPlayToEndTime,
            object: playerItem,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                guard let self else { return }
                if self.isRepeatOne {
                    self.seek(to: 0)
                    self.play()
                } else if self.hasNext {
                    self.playNext()
                } else {
                    self.isPlaying = false
                    self.updateNowPlaying()
                }
            }
        }
    }

    private func addTimeObserver() {
        let interval = CMTime(value: 1, timescale: 2)
        timeObserver = player.addPeriodicTimeObserver(forInterval: interval, queue: .main) { [weak self] time in
            Task { @MainActor in
                guard let self else { return }
                let seconds = time.seconds
                if seconds.isFinite { self.currentTime = seconds }
                if let itemDuration = self.player.currentItem?.duration.seconds,
                   itemDuration.isFinite, itemDuration > 0 {
                    self.duration = itemDuration
                }
                self.updateNowPlaying()
            }
        }
    }

    // MARK: - Transport

    func play() {
        configureAudioSession()
        player.play()
        isPlaying = true
        updateNowPlaying()
    }

    func pause() {
        player.pause()
        isPlaying = false
        updateNowPlaying()
    }

    func togglePlayPause() {
        if player.rate != 0 { pause() } else { play() }
    }

    func seek(to seconds: TimeInterval) {
        let target = max(0, min(seconds, duration.isFinite && duration > 0 ? duration : seconds))
        let time = CMTime(seconds: target, preferredTimescale: 600)
        player.seek(to: time, toleranceBefore: .zero, toleranceAfter: .zero) { [weak self] _ in
            Task { @MainActor in
                self?.currentTime = target
                self?.updateNowPlaying()
            }
        }
    }

    func skip(by seconds: TimeInterval) {
        seek(to: currentTime + seconds)
    }

    // MARK: - Now Playing

    private func loadArtwork(for item: VideoItem) {
        if artworkRequestID != PHInvalidImageRequestID {
            PHImageManager.default().cancelImageRequest(artworkRequestID)
        }
        let options = PHImageRequestOptions()
        options.deliveryMode = .highQualityFormat
        options.resizeMode = .fast
        options.isNetworkAccessAllowed = true
        artworkRequestID = PHImageManager.default().requestImage(
            for: item.asset,
            targetSize: CGSize(width: 600, height: 600),
            contentMode: .aspectFill,
            options: options
        ) { [weak self] image, _ in
            guard let image else { return }
            Task { @MainActor in
                guard let self, self.currentItem?.id == item.id else { return }
                self.nowPlayingArtwork = MPMediaItemArtwork(boundsSize: image.size) { _ in image }
                self.updateNowPlaying()
            }
        }
    }

    func updateNowPlaying() {
        guard let item = currentItem else {
            MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
            return
        }
        var info: [String: Any] = [:]
        info[MPMediaItemPropertyTitle] = item.title
        info[MPMediaItemPropertyAlbumTitle] = "写真の動画"
        info[MPNowPlayingInfoPropertyMediaType] = MPNowPlayingInfoMediaType.video.rawValue
        info[MPNowPlayingInfoPropertyElapsedPlaybackTime] = currentTime
        if duration.isFinite, duration > 0 {
            info[MPMediaItemPropertyPlaybackDuration] = duration
        }
        info[MPNowPlayingInfoPropertyPlaybackRate] = Double(player.rate)
        info[MPNowPlayingInfoPropertyIsLiveStream] = false
        if let artwork = nowPlayingArtwork {
            info[MPMediaItemPropertyArtwork] = artwork
        }
        MPNowPlayingInfoCenter.default().nowPlayingInfo = info
    }

    // MARK: - Remote commands（ロック画面 / コントロールセンター / AirPods）

    private func configureRemoteCommands() {
        guard !remoteCommandsConfigured else { return }
        remoteCommandsConfigured = true
        let center = MPRemoteCommandCenter.shared()

        center.playCommand.isEnabled = true
        center.playCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.play() }
            return .success
        }
        center.pauseCommand.isEnabled = true
        center.pauseCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.pause() }
            return .success
        }
        center.togglePlayPauseCommand.isEnabled = true
        center.togglePlayPauseCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.togglePlayPause() }
            return .success
        }
        center.nextTrackCommand.isEnabled = true
        center.nextTrackCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.playNext() }
            return .success
        }
        center.previousTrackCommand.isEnabled = true
        center.previousTrackCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.playPrevious() }
            return .success
        }
        center.skipForwardCommand.isEnabled = true
        center.skipForwardCommand.preferredIntervals = [NSNumber(value: 15)]
        center.skipForwardCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.skip(by: 15) }
            return .success
        }
        center.skipBackwardCommand.isEnabled = true
        center.skipBackwardCommand.preferredIntervals = [NSNumber(value: 15)]
        center.skipBackwardCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.skip(by: -15) }
            return .success
        }
        center.changePlaybackPositionCommand.isEnabled = true
        center.changePlaybackPositionCommand.addTarget { [weak self] event in
            guard let positionEvent = event as? MPChangePlaybackPositionCommandEvent else {
                return .commandFailed
            }
            let position = positionEvent.positionTime
            Task { @MainActor in self?.seek(to: position) }
            return .success
        }
    }
}
