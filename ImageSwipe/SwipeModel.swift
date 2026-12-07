import Foundation
import Photos
import UIKit
import AVFoundation

/// The whole state + logic of the swipe session.
/// Nothing is deleted until the user confirms on the summary screen,
/// which makes every decision undoable and keeps the system prompt to a single one.
final class SwipeModel: ObservableObject {

    enum Phase {
        case loading
        case deck
        case summary
        case done
        case denied
        case empty
    }

    enum Decision {
        case kept
        case discarded
    }

    enum MediaFilter: String, CaseIterable, Identifiable {
        case all, photos, videos

        var id: String { rawValue }

        var label: String {
            switch self {
            case .all: return "Photos & videos"
            case .photos: return "Photos only"
            case .videos: return "Videos only"
            }
        }

        var icon: String {
            switch self {
            case .all: return "square.stack.3d.up.fill"
            case .photos: return "photo.fill"
            case .videos: return "video.fill"
            }
        }
    }

    @Published var phase: Phase = .loading
    @Published var filter: MediaFilter = .all

    @Published var currentImage: UIImage?
    @Published var currentVideo: AVPlayer?
    @Published var isCurrentVideo = false
    @Published var currentDuration: TimeInterval?
    @Published var currentDate: Date?

    @Published var isMuted = true
    @Published var keptCount = 0
    @Published var discardedCount = 0
    @Published var total = 0
    @Published var processed = 0
    @Published var isDeleting = false
    @Published var deletedCount = 0
    @Published var errorMessage: String?

    private let manager = PHImageManager.default()

    // Assets not shown yet. The last element is the next one.
    private var upcoming: [PHAsset] = []
    // Everything the user has decided on, in order.
    private var history: [(asset: PHAsset, decision: Decision)] = []

    private var currentAsset: PHAsset?
    private var currentPlayer: AVPlayer?
    private var loopObserver: NSObjectProtocol?
    private var preloadedAsset: PHAsset?
    private var preloadedImage: UIImage?
    private var currentRequest: PHImageRequestID?
    private var started = false
    private var didConfigureAudio = false

    var canUndo: Bool { !history.isEmpty }

    // MARK: - Lifecycle

    func start() {
        guard !started else { return }
        started = true

        PHPhotoLibrary.requestAuthorization(for: .readWrite) { [weak self] status in
            DispatchQueue.main.async {
                guard let self else { return }
                switch status {
                case .authorized, .limited:
                    self.loadLibrary()
                default:
                    self.phase = .denied
                }
            }
        }
    }

    private func loadLibrary() {
        let options = PHFetchOptions()
        switch filter {
        case .all:
            options.predicate = NSPredicate(
                format: "mediaType == %d OR mediaType == %d",
                PHAssetMediaType.image.rawValue,
                PHAssetMediaType.video.rawValue
            )
        case .photos:
            options.predicate = NSPredicate(format: "mediaType == %d", PHAssetMediaType.image.rawValue)
        case .videos:
            options.predicate = NSPredicate(format: "mediaType == %d", PHAssetMediaType.video.rawValue)
        }
        options.sortDescriptors = [NSSortDescriptor(key: "creationDate", ascending: false)]

        let result = PHAsset.fetchAssets(with: options)
        var assets: [PHAsset] = []
        result.enumerateObjects { asset, _, _ in assets.append(asset) }

        upcoming = assets.shuffled()
        total = upcoming.count

        guard !upcoming.isEmpty else {
            phase = .empty
            return
        }

        phase = .deck
        advance()
    }

    // MARK: - Deck

    private func advance() {
        teardownCurrent()

        guard let asset = upcoming.popLast() else {
            currentAsset = nil
            currentImage = nil
            phase = .summary
            return
        }

        currentAsset = asset
        currentDate = asset.creationDate
        processed = total - upcoming.count

        if asset.mediaType == .video {
            isCurrentVideo = true
            currentDuration = asset.duration > 0 ? asset.duration : nil
            showImage(for: asset) { [weak self] image in
                guard let self, self.currentAsset === asset else { return }
                self.currentImage = image
            }
            loadVideo(asset) { [weak self] player in
                guard let self, let player, self.currentAsset === asset else { return }
                self.attach(player: player)
            }
        } else {
            isCurrentVideo = false
            currentDuration = nil
            showImage(for: asset) { [weak self] image in
                guard let self, self.currentAsset === asset else { return }
                self.currentImage = image
            }
        }

        preloadedAsset = nil
        preloadedImage = nil
        preloadNext()
    }

    private func showImage(for asset: PHAsset, completion: @escaping (UIImage?) -> Void) {
        if preloadedAsset === asset, let image = preloadedImage {
            completion(image)
            return
        }
        currentImage = nil
        loadImage(asset, completion: completion)
    }

    private func preloadNext() {
        guard let asset = upcoming.last else { return }
        preloadedAsset = asset
        loadImage(asset) { [weak self] image in
            guard let self, self.preloadedAsset === asset else { return }
            self.preloadedImage = image
        }
    }

    private func loadImage(_ asset: PHAsset, completion: @escaping (UIImage?) -> Void) {
        let options = PHImageRequestOptions()
        options.isNetworkAccessAllowed = true
        options.deliveryMode = .highQualityFormat
        options.resizeMode = .fast

        let target = CGSize(width: 1400, height: 1400)
        currentRequest = manager.requestImage(for: asset, targetSize: target, contentMode: .aspectFit, options: options) { image, info in
            let degraded = (info?[PHImageResultIsDegradedKey] as? Bool) ?? false
            if degraded { return }
            let cancelled = (info?[PHImageCancelledKey] as? Bool) ?? false
            if cancelled { return }
            DispatchQueue.main.async { completion(image) }
        }
    }

    private func loadVideo(_ asset: PHAsset, completion: @escaping (AVPlayer?) -> Void) {
        let options = PHVideoRequestOptions()
        options.isNetworkAccessAllowed = true
        options.deliveryMode = .automatic

        manager.requestAVAsset(forVideo: asset, options: options) { avAsset, _, _ in
            DispatchQueue.main.async {
                guard let avAsset else {
                    completion(nil)
                    return
                }
                completion(AVPlayer(playerItem: AVPlayerItem(asset: avAsset)))
            }
        }
    }

    private func attach(player: AVPlayer) {
        configureAudioSession()
        player.isMuted = isMuted
        player.actionAtItemEnd = .none

        if let item = player.currentItem {
            loopObserver = NotificationCenter.default.addObserver(
                forName: .AVPlayerItemDidPlayToEndTime,
                object: item,
                queue: .main
            ) { [weak self] _ in
                self?.currentPlayer?.seek(to: .zero)
                self?.currentPlayer?.play()
            }
        }

        currentPlayer = player
        currentVideo = player
        player.play()
    }

    private func configureAudioSession() {
        guard !didConfigureAudio else { return }
        didConfigureAudio = true
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .moviePlayback, options: [])
        try? AVAudioSession.sharedInstance().setActive(true)
    }

    private func teardownCurrent() {
        if let id = currentRequest {
            manager.cancelImageRequest(id)
            currentRequest = nil
        }
        if let observer = loopObserver {
            NotificationCenter.default.removeObserver(observer)
            loopObserver = nil
        }
        currentPlayer?.pause()
        currentPlayer = nil
        currentVideo = nil
        isCurrentVideo = false
        currentDuration = nil
    }

    // MARK: - Decisions

    func keep() {
        guard phase == .deck, let asset = currentAsset else { return }
        history.append((asset, .kept))
        keptCount += 1
        Haptics.tap()
        advance()
    }

    func discard() {
        guard phase == .deck, let asset = currentAsset else { return }
        history.append((asset, .discarded))
        discardedCount += 1
        Haptics.tap()
        advance()
    }

    func undo() {
        guard let last = history.popLast() else { return }

        if let current = currentAsset {
            upcoming.append(current)
        }
        upcoming.append(last.asset)

        switch last.decision {
        case .kept: keptCount = max(0, keptCount - 1)
        case .discarded: discardedCount = max(0, discardedCount - 1)
        }

        currentAsset = nil
        preloadedAsset = nil
        preloadedImage = nil
        phase = .deck
        advance()
    }

    func toggleMute() {
        isMuted.toggle()
        currentPlayer?.isMuted = isMuted
    }

    func setFilter(_ newFilter: MediaFilter) {
        guard newFilter != filter else { return }
        filter = newFilter
        restart()
    }

    // MARK: - Finish

    /// Permanently deletes every photo/video the user discarded, in one batch.
    func deleteDiscarded() {
        let assets = history.filter { $0.decision == .discarded }.map { $0.asset }
        guard !assets.isEmpty else {
            phase = .done
            return
        }

        isDeleting = true
        PHPhotoLibrary.shared().performChanges({
            PHAssetChangeRequest.deleteAssets(assets as NSArray)
        }) { [weak self] success, error in
            DispatchQueue.main.async {
                guard let self else { return }
                self.isDeleting = false
                if success {
                    self.deletedCount = assets.count
                    self.phase = .done
                } else {
                    self.errorMessage = error?.localizedDescription ?? "Could not delete the items."
                }
            }
        }
    }

    /// Leave everything as it is.
    func cancelDeletion() {
        deletedCount = 0
        phase = .done
    }

    func restart() {
        teardownCurrent()
        upcoming = []
        history = []
        currentAsset = nil
        preloadedAsset = nil
        preloadedImage = nil
        currentImage = nil
        currentDate = nil
        keptCount = 0
        discardedCount = 0
        deletedCount = 0
        processed = 0
        total = 0
        errorMessage = nil
        phase = .loading
        loadLibrary()
    }

    func openSettings() {
        guard let url = URL(string: UIApplication.openSettingsURLString) else { return }
        UIApplication.shared.open(url)
    }
}

enum Haptics {
    static func tap() {
        let generator = UIImpactFeedbackGenerator(style: .light)
        generator.impactOccurred()
    }
}
