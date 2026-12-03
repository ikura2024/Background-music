import Foundation
import Photos
import UIKit

/// 写真ライブラリ内の「動画だけ」を扱うモデル。
struct VideoItem: Identifiable {
    let asset: PHAsset
    var id: String { asset.localIdentifier }
    var duration: TimeInterval { asset.duration }
    var creationDate: Date? { asset.creationDate }

    var title: String {
        if let date = asset.creationDate {
            return Self.dateFormatter.string(from: date)
        }
        return "写真の動画"
    }

    var dateText: String {
        guard let date = asset.creationDate else { return "日時不明" }
        return Self.dateFormatter.string(from: date)
    }

    var durationText: String {
        Self.durationText(asset.duration)
    }

    static func durationText(_ seconds: TimeInterval) -> String {
        guard seconds.isFinite, seconds >= 0 else { return "--:--" }
        let total = Int(seconds.rounded())
        let h = total / 3600
        let m = (total % 3600) / 60
        let s = total % 60
        if h > 0 {
            return String(format: "%d:%02d:%02d", h, m, s)
        }
        return String(format: "%d:%02d", m, s)
    }

    private static let dateFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "ja_JP")
        f.dateStyle = .medium
        f.timeStyle = .short
        return f
    }()
}

/// PHPhotoLibrary へのアクセスと動画フェッチを担当する。
@MainActor
final class PhotosLibrary: NSObject, ObservableObject {
    @Published private(set) var videos: [VideoItem] = []
    @Published private(set) var authorizationStatus: PHAuthorizationStatus = PHPhotoLibrary.authorizationStatus(for: .readWrite)
    @Published private(set) var isLoading = false

    private var fetchResult: PHFetchResult<PHAsset>?

    override init() {
        super.init()
        PHPhotoLibrary.shared().register(self)
    }

    deinit {
        PHPhotoLibrary.shared().unregisterChangeObserver(self)
    }

    var isAuthorized: Bool {
        authorizationStatus == .authorized || authorizationStatus == .limited
    }

    var isLimited: Bool { authorizationStatus == .limited }

    /// アクセス許可を求め、許可されたら読み込む。
    func requestAccessAndLoad() {
        let current = PHPhotoLibrary.authorizationStatus(for: .readWrite)
        authorizationStatus = current
        switch current {
        case .notDetermined:
            PHPhotoLibrary.requestAuthorization(for: .readWrite) { [weak self] status in
                Task { @MainActor in
                    guard let self else { return }
                    self.authorizationStatus = status
                    if status == .authorized || status == .limited {
                        self.fetchVideos()
                    }
                }
            }
        case .authorized, .limited:
            fetchVideos()
        case .denied, .restricted:
            break
        @unknown default:
            break
        }
    }

    /// 動画アセットを作成日時の新しい順に取得する。
    func fetchVideos() {
        guard isAuthorized else { return }
        isLoading = true
        let options = PHFetchOptions()
        options.sortDescriptors = [NSSortDescriptor(key: "creationDate", ascending: false)]
        options.predicate = NSPredicate(format: "mediaType == %d", PHAssetMediaType.video.rawValue)
        let result = PHAsset.fetchAssets(with: .video, options: options)
        fetchResult = result
        var items: [VideoItem] = []
        items.reserveCapacity(result.count)
        result.enumerateObjects { asset, _, _ in
            items.append(VideoItem(asset: asset))
        }
        videos = items
        isLoading = false
    }

    /// 制限付きライブラリの選択ピッカーを表示する（iOS 15+）。
    func presentLimitedLibraryPicker() {
        guard isLimited else { return }
        guard let scene = UIApplication.shared.connectedScenes
            .compactMap({ $0 as? UIWindowScene }).first,
              let root = scene.windows.first(where: { $0.isKeyWindow })?.rootViewController else { return }
        var top = root
        while let presented = top.presentedViewController { top = presented }
        PHPhotoLibrary.shared().presentLimitedLibraryPicker(from: top) { [weak self] _ in
            Task { @MainActor in self?.fetchVideos() }
        }
    }

    /// 設定アプリを開く。
    func openSettings() {
        guard let url = URL(string: UIApplication.openSettingsURLString) else { return }
        UIApplication.shared.open(url)
    }

    /// サムネイルをリクエストする。戻り値のIDでキャンセル可能。
    @discardableResult
    func requestThumbnail(for asset: PHAsset,
                          targetSize: CGSize,
                          completion: @escaping (UIImage?) -> Void) -> PHImageRequestID {
        let options = PHImageRequestOptions()
        options.deliveryMode = .opportunistic
        options.resizeMode = .fast
        options.isNetworkAccessAllowed = true
        return PHImageManager.default().requestImage(
            for: asset,
            targetSize: targetSize,
            contentMode: .aspectFill,
            options: options
        ) { image, info in
            // 劣化サムネイル→高画質の順に複数回呼ばれる。最後の結果を優先しつつ、
            // 呼び出し側が nil で上書きされて消えないよう画像がある時だけ返す。
            let cancelled = (info?[PHImageCancelledKey] as? Bool) ?? false
            let error = info?[PHImageErrorKey] != nil
            if let image {
                completion(image)
            } else if cancelled || error {
                completion(nil)
            }
        }
    }

    func cancelThumbnailRequest(_ id: PHImageRequestID) {
        PHImageManager.default().cancelImageRequest(id)
    }
}

extension PhotosLibrary: PHPhotoLibraryChangeObserver {
    nonisolated func photoLibraryDidChange(_ changeInstance: PHChange) {
        Task { @MainActor in
            guard let result = self.fetchResult,
                  let details = changeInstance.changeDetails(for: result),
                  details.hasIncrementalChanges || details.hasMoves else {
                // 詳細が取れない場合は丸ごと再取得する。
                if self.isAuthorized { self.fetchVideos() }
                return
            }
            self.fetchVideos()
        }
    }
}
