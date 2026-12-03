import Photos
import SwiftUI
import UIKit

/// 写真ライブラリの動画一覧。
struct VideoListView: View {
    @EnvironmentObject private var library: PhotosLibrary
    @EnvironmentObject private var player: PlayerManager
    var onSelect: (VideoItem) -> Void

    var body: some View {
        Group {
            if library.videos.isEmpty {
                ContentUnavailableViewCompat(
                    title: "動画がありません",
                    systemImage: "video.slash",
                    description: "写真ライブラリに動画が見つかりませんでした。"
                )
            } else {
                List(library.videos) { item in
                    Button {
                        onSelect(item)
                    } label: {
                        VideoRow(item: item, isCurrent: player.currentItem?.id == item.id)
                    }
                    .buttonStyle(.plain)
                    .listRowInsets(EdgeInsets(top: 6, leading: 16, bottom: 6, trailing: 16))
                }
                .listStyle(.plain)
                .refreshable {
                    library.fetchVideos()
                }
            }
        }
        .toolbar {
            if library.isLimited {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("写真を追加") {
                        library.presentLimitedLibraryPicker()
                    }
                }
            }
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    library.fetchVideos()
                } label: {
                    Image(systemName: "arrow.clockwise")
                }
                .accessibilityLabel("再読み込み")
            }
        }
    }
}

private struct VideoRow: View {
    let item: VideoItem
    let isCurrent: Bool
    @EnvironmentObject private var player: PlayerManager

    var body: some View {
        HStack(spacing: 12) {
            ThumbnailView(asset: item.asset)
                .frame(width: 96, height: 54)
                .clipped()
                .cornerRadius(6)
                .overlay(alignment: .bottomTrailing) {
                    Text(item.durationText)
                        .font(.caption2.monospacedDigit())
                        .padding(.horizontal, 4)
                        .padding(.vertical, 1)
                        .background(.black.opacity(0.65))
                        .foregroundStyle(.white)
                        .cornerRadius(3)
                        .padding(3)
                }
            VStack(alignment: .leading, spacing: 4) {
                Text(item.title)
                    .font(.subheadline)
                    .lineLimit(2)
                    .foregroundStyle(isCurrent ? Color.accentColor : Color.primary)
                Text(item.dateText)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            if isCurrent {
                Image(systemName: player.isPlaying ? "speaker.wave.2.fill" : "pause.fill")
                    .foregroundStyle(Color.accentColor)
            }
        }
        .contentShape(Rectangle())
    }
}

/// PHImageManager でサムネイルを読み込むビュー（行の再利用でキャンセルする）。
struct ThumbnailView: View {
    let asset: PHAsset
    @EnvironmentObject private var library: PhotosLibrary
    @State private var image: UIImage?
    @State private var requestID: PHImageRequestID = PHInvalidImageRequestID

    var body: some View {
        ZStack {
            Color.secondary.opacity(0.2)
            if let image {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
            } else {
                Image(systemName: "video")
                    .foregroundStyle(.secondary)
            }
        }
        .onAppear {
            let size = CGSize(width: 192, height: 108)
            requestID = library.requestThumbnail(for: asset, targetSize: size) { loaded in
                if let loaded { image = loaded }
            }
        }
        .onDisappear {
            if requestID != PHInvalidImageRequestID {
                library.cancelThumbnailRequest(requestID)
                requestID = PHInvalidImageRequestID
            }
        }
    }
}

/// iOS 16 でも使える簡易プレースホルダ（ContentUnavailableView は iOS 17+ のため）。
struct ContentUnavailableViewCompat: View {
    let title: String
    let systemImage: String
    let description: String

    var body: some View {
        VStack(spacing: 12) {
            Image(systemName: systemImage)
                .font(.system(size: 44))
                .foregroundStyle(.secondary)
            Text(title)
                .font(.headline)
            Text(description)
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .padding()
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
