import SwiftUI
import UIKit
import AVFoundation

// MARK: - Palette

private enum Theme {
    static let blue = Color(red: 0.31, green: 0.55, blue: 1.0)
    static let purple = Color(red: 0.66, green: 0.33, blue: 0.97)
    static let green = Color(red: 0.13, green: 0.77, blue: 0.37)
    static let red = Color(red: 0.94, green: 0.27, blue: 0.27)
    static let ink = Color(red: 0.06, green: 0.07, blue: 0.11)
    static let muted = Color(red: 0.36, green: 0.38, blue: 0.45)
    static let surface = Color.white
}

struct ContentView: View {
    @StateObject private var model = SwipeModel()

    var body: some View {
        ZStack {
            BackgroundView()

            switch model.phase {
            case .loading:
                LoadingView()
            case .denied:
                DeniedView(onOpenSettings: model.openSettings)
            case .empty:
                NoPhotosView()
            case .deck:
                DeckView(model: model)
            case .summary:
                SummaryView(model: model)
            case .done:
                DoneView(model: model)
            }
        }
        .onAppear { model.start() }
    }
}

// MARK: - Background

private struct BackgroundView: View {
    var body: some View {
        LinearGradient(
            colors: [
                Color(red: 0.93, green: 0.94, blue: 0.98),
                Color(red: 0.97, green: 0.97, blue: 1.0)
            ],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
        .ignoresSafeArea()
    }
}

// MARK: - Deck

private struct DeckView: View {
    @ObservedObject var model: SwipeModel
    @State private var offset: CGSize = .zero
    @State private var isCommitting = false

    private var progress: Double {
        model.total == 0 ? 0 : Double(model.processed) / Double(model.total)
    }

    var body: some View {
        VStack(spacing: 14) {
            header
            progressBar

            Spacer(minLength: 0)

            if let date = model.currentDate {
                dateBadge(date)
            }

            card
                .padding(.horizontal, 18)

            Spacer(minLength: 0)

            actionButtons
            Text("← discard   ·   keep →")
                .font(.footnote.weight(.semibold))
                .foregroundColor(Theme.muted)
                .padding(.bottom, 4)
        }
        .padding(.top, 6)
    }

    private var header: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text("ImageSwipe")
                    .font(.system(size: 24, weight: .heavy, design: .rounded))
                    .foregroundStyle(
                        LinearGradient(colors: [Theme.blue, Theme.purple],
                                       startPoint: .leading, endPoint: .trailing)
                    )
                Text("\(model.total) items • \(model.keptCount) kept • \(model.discardedCount) discard")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundColor(Theme.muted)
            }
            Spacer()
            Menu {
                ForEach(SwipeModel.MediaFilter.allCases) { option in
                    Button {
                        model.setFilter(option)
                    } label: {
                        Label(option.label, systemImage: option.icon)
                    }
                }
            } label: {
                ZStack {
                    Circle().fill(Theme.green.opacity(0.15)).frame(width: 38, height: 38)
                    Image(systemName: model.filter.icon).foregroundColor(Theme.green)
                }
            }
            .accessibilityIdentifier("filterMenu")
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .background(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .fill(Theme.surface)
                .shadow(color: .black.opacity(0.08), radius: 10, y: 4)
        )
        .padding(.horizontal, 14)
    }

    private var progressBar: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(Color.black.opacity(0.08))
                Capsule()
                    .fill(LinearGradient(colors: [Theme.blue, Theme.purple],
                                         startPoint: .leading, endPoint: .trailing))
                    .frame(width: max(0, geo.size.width * progress))
            }
        }
        .frame(height: 6)
        .padding(.horizontal, 16)
    }

    private func dateBadge(_ date: Date) -> some View {
        HStack(spacing: 6) {
            Image(systemName: "calendar").font(.system(size: 13, weight: .semibold))
                .foregroundColor(Theme.blue)
            Text(date.formatted(date: .long, time: .shortened))
                .font(.system(size: 14, weight: .semibold))
                .foregroundColor(Theme.ink)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 7)
        .background(Capsule().fill(Theme.surface)
            .shadow(color: .black.opacity(0.12), radius: 6, y: 3))
    }

    private var card: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 26, style: .continuous)
                .fill(Theme.surface)
                .shadow(color: .black.opacity(0.18), radius: 18, y: 10)

            media

            // direction tint
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .fill(offset.width > 0 ? Theme.green : Theme.red)
                .opacity(min(abs(offset.width) / 600, 0.35))

            stamp("KEEP", color: Theme.green)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
                .padding(22)
                .opacity(offset.width > 20 ? min(Double(offset.width / 90), 1) : 0)

            stamp("DISCARD", color: Theme.red)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .padding(22)
                .opacity(offset.width < -20 ? min(Double(-offset.width / 90), 1) : 0)
        }
        .frame(maxWidth: 460)
        .overlay(alignment: .topLeading) {
            if model.isCurrentVideo { durationChip.padding(16) }
        }
        .overlay(alignment: .bottomTrailing) {
            if model.isCurrentVideo { muteButton.padding(16) }
        }
        .offset(x: offset.width, y: offset.height * 0.25)
        .rotationEffect(.degrees(Double(offset.width / 22)))
        .scaleEffect(abs(offset.width) > 100 ? 0.96 : 1)
        .animation(.spring(response: 0.35, dampingFraction: 0.75), value: offset)
        .gesture(
            DragGesture()
                .onChanged { value in
                    guard !isCommitting else { return }
                    offset = value.translation
                }
                .onEnded { value in
                    guard !isCommitting else { return }
                    let dx = value.translation.width
                    if dx > 100 {
                        commit(.kept)
                    } else if dx < -100 {
                        commit(.discarded)
                    } else {
                        withAnimation(.spring(response: 0.35, dampingFraction: 0.7)) {
                            offset = .zero
                        }
                    }
                }
        )
    }

    private func stamp(_ text: String, color: Color) -> some View {
        Text(text)
            .font(.system(size: 26, weight: .black, design: .rounded))
            .foregroundColor(color)
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .stroke(color, lineWidth: 4)
            )
            .rotationEffect(.degrees(text == "KEEP" ? -14 : 14))
    }

    @ViewBuilder
    private var media: some View {
        if let player = model.currentVideo {
            PlayerView(player: player)
                .frame(height: 460)
                .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
        } else if let image = model.currentImage {
            Image(uiImage: image)
                .resizable()
                .scaledToFit()
                .frame(maxHeight: 460)
                .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
        } else {
            ProgressView().tint(Theme.blue).frame(height: 300)
        }
    }

    private var durationChip: some View {
        HStack(spacing: 6) {
            Image(systemName: "video.fill").font(.system(size: 12, weight: .bold))
            if let duration = model.currentDuration {
                Text(timeString(duration))
            }
        }
        .font(.system(size: 13, weight: .bold))
        .foregroundColor(.white)
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(Capsule().fill(Color.black.opacity(0.55)))
        .allowsHitTesting(false)
    }

    private var muteButton: some View {
        Button {
            model.toggleMute()
        } label: {
            Image(systemName: model.isMuted ? "speaker.slash.fill" : "speaker.wave.2.fill")
                .font(.system(size: 16, weight: .bold))
                .foregroundColor(.white)
                .frame(width: 42, height: 42)
                .background(Circle().fill(Color.black.opacity(0.55)))
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("muteButton")
        .accessibilityLabel(model.isMuted ? "Unmute" : "Mute")
    }

    private func timeString(_ seconds: TimeInterval) -> String {
        let total = Int(seconds.rounded())
        return String(format: "%d:%02d", total / 60, total % 60)
    }

    private var actionButtons: some View {
        HStack(spacing: 26) {
            circleButton(id: "discardButton", label: "Discard", icon: "xmark", color: Theme.red, size: 66) {
                commit(.discarded)
            }
            circleButton(id: "undoButton", label: "Undo", icon: "arrow.uturn.backward", color: Theme.muted, size: 50) {
                model.undo()
                offset = .zero
            }
            .disabled(!model.canUndo)
            .opacity(model.canUndo ? 1 : 0.35)

            circleButton(id: "keepButton", label: "Keep", icon: "checkmark", color: Theme.green, size: 66) {
                commit(.kept)
            }
        }
    }

    private func circleButton(id: String, label: String, icon: String, color: Color, size: CGFloat, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: size * 0.42, weight: .bold))
                .foregroundColor(color)
                .frame(width: size, height: size)
                .background(
                    Circle().fill(Theme.surface)
                        .shadow(color: .black.opacity(0.15), radius: 10, y: 5)
                )
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(id)
        .accessibilityLabel(label)
    }

    private func commit(_ decision: SwipeModel.Decision) {
        guard !isCommitting else { return }
        isCommitting = true
        let target: CGFloat = decision == .kept ? 640 : -640
        withAnimation(.easeOut(duration: 0.22)) {
            offset = CGSize(width: target, height: offset.height)
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.22) {
            switch decision {
            case .kept: model.keep()
            case .discarded: model.discard()
            }
            offset = .zero
            isCommitting = false
        }
    }
}

// MARK: - Summary

private struct SummaryView: View {
    @ObservedObject var model: SwipeModel

    var body: some View {
        VStack(spacing: 22) {
            Spacer()

            VStack(spacing: 12) {
                Text("All done")
                    .font(.system(size: 30, weight: .heavy, design: .rounded))
                Text("You reviewed \(model.total) photos.")
                    .foregroundColor(Theme.muted)
            }

            HStack(spacing: 12) {
                score("\(model.keptCount)", "kept", Theme.green)
                score("\(model.discardedCount)", "to delete", Theme.red)
            }
            .padding(.horizontal, 20)

            if let error = model.errorMessage {
                Text(error)
                    .font(.footnote)
                    .foregroundColor(Theme.red)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 24)
            }

            VStack(spacing: 12) {
                if model.discardedCount > 0 {
                    Button {
                        model.deleteDiscarded()
                    } label: {
                        label("Delete \(model.discardedCount) photos", systemImage: "trash.fill")
                    }
                    .buttonStyle(FilledButton(color: Theme.red))
                    .disabled(model.isDeleting)
                    .accessibilityIdentifier("deleteButton")
                }

                Button {
                    model.cancelDeletion()
                } label: {
                    label("Keep everything", systemImage: "hand.thumbsup.fill")
                }
                .buttonStyle(FilledButton(color: Theme.blue))
            }
            .padding(.horizontal, 20)

            Text("Photos you delete stay in the Photos app’s “Recently Deleted” album for 30 days.")
                .font(.footnote)
                .foregroundColor(Theme.muted)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 28)

            Spacer()
        }
        .overlay {
            if model.isDeleting {
                ZStack {
                    Color.black.opacity(0.45).ignoresSafeArea()
                    VStack(spacing: 12) {
                        ProgressView().tint(.white)
                        Text("Deleting…").foregroundColor(.white).fontWeight(.semibold)
                    }
                }
            }
        }
    }

    private func score(_ value: String, _ caption: String, _ color: Color) -> some View {
        VStack(spacing: 4) {
            Text(value).font(.system(size: 34, weight: .heavy, design: .rounded)).foregroundColor(color)
            Text(caption).font(.system(size: 13, weight: .semibold)).foregroundColor(Theme.muted)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 16)
        .background(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .fill(Theme.surface)
                .shadow(color: .black.opacity(0.1), radius: 10, y: 4)
        )
    }

    private func label(_ text: String, systemImage: String) -> some View {
        HStack(spacing: 8) {
            Image(systemName: systemImage)
            Text(text)
        }
        .font(.system(size: 16, weight: .bold))
        .frame(maxWidth: .infinity)
        .padding(.vertical, 15)
    }
}

// MARK: - Done

private struct DoneView: View {
    @ObservedObject var model: SwipeModel

    var body: some View {
        VStack(spacing: 18) {
            Spacer()
            ZStack {
                Circle().fill(Theme.green.opacity(0.15)).frame(width: 96, height: 96)
                Image(systemName: "checkmark")
                    .font(.system(size: 42, weight: .bold))
                    .foregroundColor(Theme.green)
            }

            Text(model.deletedCount > 0 ? "Library cleaned" : "Nothing deleted")
                .font(.system(size: 28, weight: .heavy, design: .rounded))

            Text(model.deletedCount > 0
                 ? "Deleted \(model.deletedCount) item\(model.deletedCount == 1 ? "" : "s"). Kept \(model.keptCount)."
                 : "Kept \(model.keptCount) item\(model.keptCount == 1 ? "" : "s").")
                .foregroundColor(Theme.muted)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 28)

            Button {
                model.restart()
            } label: {
                label("Swipe again")
            }
            .buttonStyle(FilledButton(color: Theme.blue))
            .padding(.horizontal, 20)
            .padding(.top, 6)
            .accessibilityIdentifier("restartButton")

            Spacer()
        }
    }

    private func label(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 16, weight: .bold))
            .frame(maxWidth: .infinity)
            .padding(.vertical, 15)
    }
}

// MARK: - Simple states

private struct LoadingView: View {
    var body: some View {
        VStack(spacing: 16) {
            ProgressView().scaleEffect(1.2).tint(Theme.blue)
            Text("Loading your photos…")
                .font(.system(size: 16, weight: .semibold))
                .foregroundColor(Theme.muted)
        }
    }
}

private struct NoPhotosView: View {
    var body: some View {
        VStack(spacing: 14) {
            Image(systemName: "photo.badge.plus")
                .font(.system(size: 40))
                .foregroundColor(.orange)
            Text("Nothing to show")
                .font(.system(size: 20, weight: .bold, design: .rounded))
            Text("There's nothing here to review.")
                .foregroundColor(Theme.muted)
        }
    }
}

private struct DeniedView: View {
    let onOpenSettings: () -> Void

    var body: some View {
        VStack(spacing: 16) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.system(size: 40))
                .foregroundColor(Theme.red)
            Text("Photo access needed")
                .font(.system(size: 20, weight: .bold, design: .rounded))
            Text("ImageSwipe needs access to your library to review and delete photos. You can allow it in Settings.")
                .foregroundColor(Theme.muted)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 32)

            Button(action: onOpenSettings) {
                Text("Open Settings")
                    .font(.system(size: 16, weight: .bold))
                    .padding(.vertical, 14)
                    .padding(.horizontal, 28)
            }
            .buttonStyle(FilledButton(color: Theme.blue))
            .padding(.top, 4)
        }
    }
}

// MARK: - Button style

private struct FilledButton: ButtonStyle {
    let color: Color

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundColor(.white)
            .background(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(LinearGradient(colors: [color.opacity(0.9), color],
                                         startPoint: .leading, endPoint: .trailing))
                    .shadow(color: color.opacity(0.35), radius: 10, y: 5)
            )
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
    }
}

// MARK: - Video player

/// A lightweight AVPlayer view (no controls) that fills its frame and letterboxes the video.
private struct PlayerView: UIViewRepresentable {
    let player: AVPlayer

    func makeUIView(context: Context) -> PlayerUIView {
        let view = PlayerUIView()
        view.playerLayer.player = player
        return view
    }

    func updateUIView(_ uiView: PlayerUIView, context: Context) {
        uiView.playerLayer.player = player
    }
}

private final class PlayerUIView: UIView {
    override class var layerClass: AnyClass { AVPlayerLayer.self }

    var playerLayer: AVPlayerLayer { layer as! AVPlayerLayer }

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .black
        playerLayer.videoGravity = .resizeAspect
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }
}
