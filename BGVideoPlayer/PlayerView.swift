import AVKit
import SwiftUI

/// AVPlayerLayer をホストするビュー。PiP はこのレイヤーに対して開始する。
final class PlayerLayerUIView: UIView {
    override class var layerClass: AnyClass { AVPlayerLayer.self }
    var playerLayer: AVPlayerLayer { layer as! AVPlayerLayer }
}

/// Picture-in-Picture の開始・状態管理。
@MainActor
final class PiPManager: NSObject, ObservableObject {
    @Published private(set) var isActive = false
    @Published private(set) var isPossible = false

    private var controller: AVPictureInPictureController?
    private var possibleObservation: NSKeyValueObservation?

    func setupIfNeeded(playerLayer: AVPlayerLayer) {
        guard AVPictureInPictureController.isPictureInPictureSupported() else { return }
        if controller?.playerLayer == playerLayer { return }
        possibleObservation?.invalidate()
        let pip = AVPictureInPictureController(playerLayer: playerLayer)
        pip?.delegate = self
        controller = pip
        if let pip {
            possibleObservation = pip.observe(\.isPictureInPicturePossible, options: [.initial, .new]) { [weak self] pip, _ in
                Task { @MainActor in self?.isPossible = pip.isPictureInPicturePossible }
            }
        }
    }

    func toggle() {
        guard let controller else { return }
        if controller.isPictureInPictureActive {
            controller.stopPictureInPicture()
        } else if controller.isPictureInPicturePossible {
            controller.startPictureInPicture()
        }
    }
}

extension PiPManager: AVPictureInPictureControllerDelegate {
    nonisolated func pictureInPictureControllerDidStartPictureInPicture(_ pictureInPictureController: AVPictureInPictureController) {
        Task { @MainActor in self.isActive = true }
    }

    nonisolated func pictureInPictureControllerDidStopPictureInPicture(_ pictureInPictureController: AVPictureInPictureController) {
        Task { @MainActor in self.isActive = false }
    }

    nonisolated func pictureInPictureController(_ pictureInPictureController: AVPictureInPictureController,
                                                failedToStartPictureInPictureWithError error: Error) {
        print("PiP 開始失敗: \(error)")
    }
}

/// SwiftUI から AVPlayerLayer を表示するためのラッパー。
struct PlayerLayerView: UIViewRepresentable {
    let player: AVPlayer
    let pipManager: PiPManager

    func makeUIView(context: Context) -> PlayerLayerUIView {
        let view = PlayerLayerUIView()
        view.playerLayer.player = player
        view.playerLayer.videoGravity = .resizeAspect
        view.backgroundColor = .black
        let pip = pipManager
        let layer = view.playerLayer
        DispatchQueue.main.async {
            pip.setupIfNeeded(playerLayer: layer)
        }
        return view
    }

    func updateUIView(_ uiView: PlayerLayerUIView, context: Context) {
        if uiView.playerLayer.player !== player {
            uiView.playerLayer.player = player
            let pip = pipManager
            let layer = uiView.playerLayer
            DispatchQueue.main.async {
                pip.setupIfNeeded(playerLayer: layer)
            }
        }
    }
}
