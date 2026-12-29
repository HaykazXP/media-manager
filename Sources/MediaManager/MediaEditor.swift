import SwiftUI

/// Preview on the left; name, tags and location on the right. Used for new files and for editing from Search.
struct MediaEditor<Controls: View>: View {
    @EnvironmentObject private var model: AppModel
    let item: MediaItem
    let saveTitle: String
    /// Called after the file is saved or deleted.
    let onDone: () -> Void
    @ViewBuilder let controls: Controls

    @ViewState private var name: String
    @ViewState private var tags: [String]
    @ViewState private var newTag = ""
    @ViewState private var folder: URL?
    @ViewState private var suggestions: [String] = []
    @ViewState private var isSaving = false
    @ViewState private var toTrash: MediaItem?
    @ViewState private var error: String?

    init(item: MediaItem, saveTitle: String, onDone: @escaping () -> Void, @ViewBuilder controls: () -> Controls) {
        self.item = item
        self.saveTitle = saveTitle
        self.onDone = onDone
        self.controls = controls()
        _name = State(initialValue: item.name)
        _tags = State(initialValue: item.organizedAt == nil ? [item.dateTag] : item.tags)
    }

    var body: some View {
        HStack(spacing: 0) {
            MediaPreview(item: item)
                .frame(minWidth: 380, maxWidth: .infinity, maxHeight: .infinity)
                .background(.black.opacity(0.05))
            Divider()
            VStack(alignment: .leading, spacing: 20) {
                ScrollView {
                    VStack(alignment: .leading, spacing: 20) {
                        details
                        nameField
                        tagsField
                        locationField
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                if let error { Text(error).font(.callout).foregroundStyle(.red) }
                HStack {
                    controls
                    Spacer()
                    if isSaving { ProgressView().controlSize(.small) }
                    Button(saveTitle, action: save)
                        .buttonStyle(.borderedProminent)
                        .keyboardShortcut(.return, modifiers: .command)
                        .help("⌘ Return")
                        .disabled(isSaving)
                }
            }
            .padding(20)
            .frame(width: 340)
        }
        .trashPrompt($toTrash, onTrashed: onDone)
        .onAppear { model.attempt { suggestions = try model.store.commonTags() } }
    }

    private var details: some View {
        HStack {
            Image(systemName: item.kind.icon)
            VStack(alignment: .leading, spacing: 2) {
                Text(item.mediaDate.formatted(date: .abbreviated, time: .omitted))
                Text(item.mediaDate.formatted(date: .omitted, time: .shortened) + ", "
                     + ByteCountFormatter.string(fromByteCount: item.size, countStyle: .file)).font(.caption)
            }
            Spacer()
            FileButtons(item: item)
            Button { toTrash = item } label: { Image(systemName: "trash") }
                .help("Move to Trash").accessibilityLabel("Move to Trash")
                .disabled(isSaving)
        }
        .foregroundStyle(.secondary)
    }

    private var nameField: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Name").font(.headline)
            HStack {
                TextField("Name", text: $name).textFieldStyle(.roundedBorder)
                Text(item.url.pathExtension.isEmpty ? "" : "." + item.url.pathExtension).foregroundStyle(.secondary)
            }
        }
    }

    private var tagsField: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Tags").font(.headline)
            FlowLayout {
                ForEach(tags, id: \.self) { tag in
                    Button { tags.removeAll { $0 == tag } } label: {
                        HStack(spacing: 4) { Text(tag); Image(systemName: "xmark").font(.caption2) }
                    }
                    .buttonStyle(TagStyle(filled: true))
                    .help("Remove tag")
                    .accessibilityLabel("Remove tag \(tag)")
                }
            }
            TextField("Add a tag and press Return", text: $newTag)
                .textFieldStyle(.roundedBorder)
                .onSubmit(addTag)
            let unused = suggestions.filter { !tags.contains($0) }
            if !unused.isEmpty {
                FlowLayout {
                    ForEach(unused, id: \.self) { tag in
                        Button("+ \(tag)") { tags.append(tag) }.buttonStyle(TagStyle(filled: false))
                    }
                }
            }
        }
    }

    private var locationField: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Location").font(.headline)
            HStack {
                Picker("Location", selection: $folder) {
                    Text("Keep where it is").tag(URL?.none)
                    ForEach(folderChoices, id: \.self) { Text("Move to \($0.lastPathComponent)").tag(URL?.some($0)) }
                }
                .labelsHidden()
                Button("Choose…") { if let chosen = model.chooseFolder(prompt: "Move Here") { folder = chosen } }
            }
            Text((folder ?? item.folder).path)
                .font(.caption).foregroundStyle(.secondary)
                .lineLimit(2).truncationMode(.middle).textSelection(.enabled)
        }
    }

    private var folderChoices: [URL] {
        var choices = model.recentFolders
        if let folder, !choices.contains(folder) { choices.insert(folder, at: 0) }
        return choices
    }

    private func addTag() {
        for tag in newTag.split(separator: ",").map({ $0.trimmingCharacters(in: .whitespacesAndNewlines) })
        where !tag.isEmpty && !tags.contains(where: { $0.lowercased() == tag.lowercased() }) { tags.append(tag) }
        newTag = ""
    }

    private func save() {
        addTag()
        isSaving = true
        error = nil
        Task {
            do {
                try await model.organize(item, name: name, tags: tags, folder: folder)
                onDone()
            } catch { self.error = error.localizedDescription }
            isSaving = false
        }
    }
}

struct FileButtons: View {
    let item: MediaItem

    var body: some View {
        Button { NSWorkspace.shared.open(item.url) } label: { Image(systemName: "arrow.up.forward.app") }
            .help("Open").accessibilityLabel("Open")
        Button { NSWorkspace.shared.activateFileViewerSelecting([item.url]) } label: { Image(systemName: "folder") }
            .help("Show in Finder").accessibilityLabel("Show in Finder")
    }
}
