import SwiftUI

/// Shows files that are not organized yet, one at a time.
struct OrganizeView: View {
    @EnvironmentObject private var model: AppModel
    @ViewState private var queue: [Int64] = []
    @ViewState private var position = 0
    @ViewState private var item: MediaItem?

    var body: some View {
        Group {
            if let item {
                MediaEditor(item: item, saveTitle: "Save & Next", onDone: {}) {
                    Button { show(position - 1) } label: { Image(systemName: "chevron.left") }
                        .disabled(position == 0)
                        .help("Previous file")
                    Text("\(position + 1) of \(queue.count)").monospacedDigit().foregroundStyle(.secondary)
                    Button { show(position + 1) } label: { Image(systemName: "chevron.right") }
                        .disabled(position + 1 >= queue.count)
                        .help("Skip for now")
                }
                .id(item.id)
            } else {
                ContentUnavailableView("Nothing to organize", systemImage: "checkmark.circle",
                                       description: Text(model.total == 0 ? "Run a scan first." : "Every file found so far is organized."))
            }
        }
        .onAppear(perform: reload)
        .onChange(of: model.revision) { reload() }
    }

    /// Refreshes the list but stays on the same file. After a save that file is gone, so the next one takes its place.
    private func reload() {
        model.attempt {
            queue = try model.store.unorganizedIDs()
            if let id = item?.id, let index = queue.firstIndex(of: id) { position = index }
        }
        show(position)
    }

    private func show(_ index: Int) {
        model.attempt {
            var index = index
            while !queue.isEmpty {
                index = min(max(index, 0), queue.count - 1)
                if let next = try model.store.item(id: queue[index]) {
                    if !isGone(next.path) {
                        position = index
                        item = next
                        return
                    }
                    try model.store.remove(id: next.id)
                }
                queue.remove(at: index)
            }
            position = 0
            item = nil
        }
    }
}
