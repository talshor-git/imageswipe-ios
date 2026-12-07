import Foundation
import Photos
import UIKit
import AVFoundation

/// The swipe session.
///
/// Swiping left queues the item for deletion and shows an **Undo** banner.
/// The actual deletion happens 5 seconds later (or as soon as you swipe again
/// and let it settle), so you always get a short window to take it back.
/// Deleted items stay in the Photos app's "Recently Deleted" album for 30 days.
final class SwipeModel: ObservableObject {

    enum Phase {
        case loading
        case deck
        case summary
        case denied
        case empty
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
    @Published var deletedCount = 0
    @Published var pendingCount = 0
    @Published var libraryCount = 0
    @Published var total = 0
    @Published var processed = 0
    @Published var toast: String?
    @Published var errorMessage: String?

    private let manager = PHImageManager.default()

    private var upcoming: [PHAsset] = []
    private var undoStack: [PHAsset] = []
    private var pendingDeletions: [PHAsset] = []
    private var pendingTimer: DispatchWorkItem?

    private var currentAsset: PHAsset?
    private var currentPlayer: AVPlayer?
    private var loopObserver: NSObjectProtocol?
    private var preloadedAsset: PHAsset?
    private var preloadedImage: UIImage?
    private var currentRequest: PHImageRequestID?
    private var started = false
    private var didConfigureAudio = false
    private var toastWorkItem: DispatchWorkItem?

    /// Undo is available while a deletion is still inside its 5 second window,
    /// or while there is a kept item to step back to.
    var canUndo: Bool { pendingCount > 0 || !undoStack.isEmpty }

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
        libraryCount = upcoming.count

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

    /// Keep the current item and move on.
    func keep() {
        guard phase == .deck, let asset = currentAsset else { return }
        undoStack.append(asset)
        keptCount += 1
        Haptics.tap()
        advance()
    }

    /// Queue the current item for deletion and start the 5 second undo window.
    func discard() {
        guard phase == .deck, let asset = currentAsset else { return }
        undoStack.removeAll()
        pendingDeletions.append(asset)
        pendingCount = pendingDeletions.count
        Haptics.tap()
        advance()
        scheduleFlush()
    }

    private func scheduleFlush() {
        pendingTimer?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.flushPendingDeletions() }
        pendingTimer = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 5, execute: work)
    }

    /// Restore the most recently discarded item (within the undo window).
    func undoLastDelete() {
        guard let asset = pendingDeletions.popLast() else { return }
        pendingCount = pendingDeletions.count
        pendingTimer?.cancel()
        restore(asset)
        if pendingCount > 0 { scheduleFlush() }
    }

    /// Undo the last kept item (step back).
    func undoLastKeep() {
        guard let asset = undoStack.popLast() else { return }
        keptCount = max(0, keptCount - 1)
        restore(asset)
    }

    private func restore(_ asset: PHAsset) {
        if let current = currentAsset {
            upcoming.append(current)
        }
        upcoming.append(asset)
        currentAsset = nil
        preloadedAsset = nil
        preloadedImage = nil
        phase = .deck
        advance()
    }

    /// Permanently delete everything currently in the undo window.
    func flushPendingDeletions() {
        pendingTimer?.cancel()
        pendingTimer = nil
        let assets = pendingDeletions
        pendingDeletions = []
        pendingCount = 0
        guard !assets.isEmpty else { return }

        PHPhotoLibrary.shared().performChanges({
            PHAssetChangeRequest.deleteAssets(assets as NSArray)
        }) { [weak self] success, error in
            DispatchQueue.main.async {
                guard let self else { return }
                if success {
                    self.deletedCount += assets.count
                    self.libraryCount = max(0, self.libraryCount - assets.count)
                } else {
                    self.showToast(error?.localizedDescription ?? "Couldn’t delete those items.")
                }
            }
        }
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

    private func showToast(_ text: String) {
        toast = text
        toastWorkItem?.cancel()
        let item = DispatchWorkItem { [weak self] in self?.toast = nil }
        toastWorkItem = item
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.5, execute: item)
    }

    // MARK: - Finish

    func restart() {
        flushPendingDeletions()
        teardownCurrent()
        upcoming = []
        undoStack = []
        currentAsset = nil
        preloadedAsset = nil
        preloadedImage = nil
        currentImage = nil
        currentDate = nil
        keptCount = 0
        deletedCount = 0
        pendingCount = 0
        libraryCount = 0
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
