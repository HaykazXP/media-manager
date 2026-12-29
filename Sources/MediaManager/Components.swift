import AVKit
import ImageIO
import QuickLookThumbnailing
import SwiftUI

/// Same as `@State`. In the macOS 27 SDK `@State` is a macro that only full Xcode can expand;
/// this alias uses the property wrapper directly, so the Command Line Tools are enough to build.
typealias ViewState = SwiftUI.State

/// Shows an image, or a player for video and audio.
struct MediaPreview: View {
    let item: MediaItem
    @ViewState private var image: NSImage?
    @ViewState private var player: AVPlayer?
    @ViewState private var failed = false

    var body: some View {
        ZStack {
            if let image {
                Image(nsImage: image).resizable().scaledToFit().padding(12)
            } else if let player {
                PlayerView(player: player)
            } else if failed {
                ContentUnavailableView("No preview", systemImage: item.kind.icon,
                                       description: Text("This file can't be shown here. Try opening it in another app."))
            } else {
                ProgressView()
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .task(id: item.path) { await load() }
        .onDisappear { player?.pause() }
    }

    private func load() async {
        let url = item.url
        if item.kind == .image {
            image = await Task.detached { Self.readImage(url) }.value
        } else if (try? await AVURLAsset(url: url).load(.isPlayable)) == true {
            player = AVPlayer(url: url)
        }
        failed = image == nil && player == nil
    }

    /// Reads at screen size, so very large photos stay quick to open.
    nonisolated private static func readImage(_ url: URL) -> NSImage? {
        let options: [CFString: Any] = [kCGImageSourceCreateThumbnailFromImageAlways: true,
                                        kCGImageSourceCreateThumbnailWithTransform: true,
                                        kCGImageSourceThumbnailMaxPixelSize: 2400]
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else { return nil }
        return NSImage(cgImage: image, size: .zero)
    }
}

private struct PlayerView: NSViewRepresentable {
    let player: AVPlayer

    func makeNSView(context: Context) -> AVPlayerView {
        let view = AVPlayerView()
        view.controlsStyle = .inline
        view.player = player
        return view
    }

    func updateNSView(_ view: AVPlayerView, context: Context) {}
}

struct Thumbnail: View {
    let item: MediaItem
    @ViewState private var image: NSImage?
    private static let cache = NSCache<NSString, NSImage>()

    var body: some View {
        ZStack {
            if let image {
                Image(nsImage: image).resizable().scaledToFit()
            } else {
                Image(systemName: item.kind.icon).font(.title).foregroundStyle(.secondary)
            }
        }
        .task(id: item.path) {
            let key = item.path as NSString
            if let cached = Self.cache.object(forKey: key) { image = cached; return }
            image = nil
            let request = QLThumbnailGenerator.Request(fileAt: item.url, size: CGSize(width: 240, height: 160), scale: 2, representationTypes: .thumbnail)
            guard let made = try? await QLThumbnailGenerator.shared.generateBestRepresentation(for: request), !Task.isCancelled else { return }
            Self.cache.setObject(made.nsImage, forKey: key)
            image = made.nsImage
        }
    }
}

/// Asks before moving a file to the Trash, unless the person chose not to be asked again.
private struct TrashPrompt: ViewModifier {
    @EnvironmentObject private var model: AppModel
    @AppStorage("trashWithoutAsking") private var trashWithoutAsking = false
    @ViewState private var dontAskAgain = false
    @Binding var item: MediaItem?
    let onTrashed: () -> Void

    func body(content: Content) -> some View {
        content
            .onChange(of: item) { if trashWithoutAsking, let item { trash(item) } }
            .confirmationDialog("Move “\(item?.url.lastPathComponent ?? "")” to the Trash?",
                                isPresented: Binding(get: { item != nil && !trashWithoutAsking }, set: { if !$0 { item = nil } }),
                                presenting: item) { item in
                Button("Move to Trash", role: .destructive) {
                    trashWithoutAsking = dontAskAgain
                    trash(item)
                }
                Button("Cancel", role: .cancel) { dontAskAgain = false }
            } message: { _ in
                Text("You can put it back from the Trash in Finder. Its tags are not kept.")
            }
            .dialogSuppressionToggle("Don't ask again", isSuppressed: $dontAskAgain)
    }

    private func trash(_ target: MediaItem) {
        item = nil
        if model.trash(target) { onTrashed() }
    }
}

extension View {
    /// Set `item` to a file to delete it.
    func trashPrompt(_ item: Binding<MediaItem?>, onTrashed: @escaping () -> Void = {}) -> some View {
        modifier(TrashPrompt(item: item, onTrashed: onTrashed))
    }
}

struct TagStyle: ButtonStyle {
    let filled: Bool

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.callout).lineLimit(1)
            .padding(.horizontal, 10).padding(.vertical, 4)
            .background(filled ? AnyShapeStyle(.tint.opacity(0.18)) : AnyShapeStyle(.quaternary), in: Capsule())
            .opacity(configuration.isPressed ? 0.6 : 1)
    }
}

/// Lays views out left to right, wrapping to a new line when full.
struct FlowLayout: Layout {
    var spacing: CGFloat = 6

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? .infinity
        let frames = arrange(subviews, width: width)
        return CGSize(width: proposal.width ?? frames.map(\.maxX).max() ?? 0, height: frames.map(\.maxY).max() ?? 0)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for (view, frame) in zip(subviews, arrange(subviews, width: bounds.width)) {
            view.place(at: CGPoint(x: bounds.minX + frame.minX, y: bounds.minY + frame.minY), proposal: ProposedViewSize(frame.size))
        }
    }

    private func arrange(_ subviews: Subviews, width: CGFloat) -> [CGRect] {
        var x: CGFloat = 0, y: CGFloat = 0, rowHeight: CGFloat = 0
        return subviews.map { view in
            var size = view.sizeThatFits(.unspecified)
            size.width = min(size.width, width)
            if x > 0, x + size.width > width { x = 0; y += rowHeight + spacing; rowHeight = 0 }
            defer { x += size.width + spacing; rowHeight = max(rowHeight, size.height) }
            return CGRect(origin: CGPoint(x: x, y: y), size: size)
        }
    }
}
