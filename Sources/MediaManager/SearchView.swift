import SwiftUI

struct SearchView: View {
    @EnvironmentObject private var model: AppModel
    @ViewState private var text = ""
    @ViewState private var useDates = false
    @ViewState private var from = Calendar.current.date(byAdding: .month, value: -1, to: Date())!
    @ViewState private var to = Date()
    @ViewState private var results: [MediaItem] = []
    @ViewState private var selected: MediaItem?
    @ViewState private var toTrash: MediaItem?

    private var isSearching: Bool { useDates || !text.trimmingCharacters(in: .whitespaces).isEmpty }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                TextField("Search by name, tag or date (try 2024-07 or july 2024)", text: $text)
                    .textFieldStyle(.roundedBorder)
                    .controlSize(.large)
                Toggle(isOn: $useDates) { Image(systemName: "calendar") }
                    .toggleStyle(.button).controlSize(.large)
                    .help("Filter by date").accessibilityLabel("Filter by date")
            }
            if useDates {
                HStack {
                    DatePicker("From", selection: $from, displayedComponents: .date)
                    DatePicker("To", selection: $to, displayedComponents: .date)
                }
                .fixedSize()
            }
            Text(isSearching ? "Results" : "Recent files").font(.headline)

            if results.isEmpty {
                ContentUnavailableView(isSearching ? "No matches" : "No files yet", systemImage: "photo.on.rectangle",
                                       description: Text(isSearching ? "Try another name, tag or date." : "Run a scan first."))
                    .frame(maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: 16, alignment: .top)], spacing: 16) {
                        ForEach(results) { item in
                            Button { selected = item } label: { MediaCard(item: item) }
                                .buttonStyle(.plain)
                                .contextMenu {
                                    Button("Open") { NSWorkspace.shared.open(item.url) }
                                    Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([item.url]) }
                                    Divider()
                                    Button("Move to Trash", role: .destructive) { toTrash = item }
                                }
                        }
                    }
                }
            }
        }
        .padding(20)
        .onAppear(perform: search)
        .onChange(of: model.revision) { search() }
        .onChange(of: text) { search() }
        .onChange(of: useDates) { search() }
        .onChange(of: from) { search() }
        .onChange(of: to) { search() }
        .trashPrompt($toTrash)
        .sheet(item: $selected) { item in
            MediaEditor(item: item, saveTitle: "Save", onDone: { selected = nil }) {
                Button("Close") { selected = nil }.keyboardShortcut(.cancelAction)
            }
            .frame(width: 860, height: 540)
        }
    }

    private func search() {
        let calendar = Calendar.current
        let start = useDates ? calendar.startOfDay(for: from) : nil
        let end = useDates ? calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: to)) : nil
        model.attempt { results = try model.store.search(text, from: start, to: end) }
    }
}

private struct MediaCard: View {
    let item: MediaItem

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Thumbnail(item: item)
                .frame(maxWidth: .infinity).frame(height: 120)
                .background(.quaternary.opacity(0.5))
                .clipShape(RoundedRectangle(cornerRadius: 8))
            Text(item.url.lastPathComponent).lineLimit(1).truncationMode(.middle)
            Text(item.tags.isEmpty ? item.dateTag : item.tags.joined(separator: ", "))
                .font(.caption).foregroundStyle(.secondary).lineLimit(1)
        }
        .contentShape(Rectangle())
    }
}
