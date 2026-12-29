import AppKit
import SwiftUI

@MainActor
final class AppModel: ObservableObject {
    let store: Store

    @Published private(set) var isScanning = false
    @Published private(set) var progress = ScanProgress()
    @Published private(set) var status = "No scan yet"
    @Published private(set) var total = 0
    @Published private(set) var unorganized = 0
    /// Goes up whenever the index changes, so views know to reload.
    @Published private(set) var revision = 0
    @Published private(set) var recentFolders: [URL]
    @Published private(set) var lastScope: ScanScope
    @Published var error: String?

    @Published var backgroundScan: Bool {
        didSet {
            defaults.set(backgroundScan, forKey: "backgroundScan")
            if backgroundScan { scan(lastScope) }
        }
    }
    @Published var skipSmallImages: Bool { didSet { defaults.set(skipSmallImages, forKey: "skipSmallImages") } }

    static let backgroundMinutes = 15
    private let defaults = UserDefaults.standard
    private var task: Task<Void, Never>?
    private var timer: Timer?
    // Starts at launch time, so opening the app doesn't scan; the first background scan comes one interval later.
    private var lastScan = Date()

    init(store: Store) {
        self.store = store
        defaults.register(defaults: ["skipSmallImages": true])
        backgroundScan = defaults.bool(forKey: "backgroundScan")
        skipSmallImages = defaults.bool(forKey: "skipSmallImages")
        recentFolders = (defaults.stringArray(forKey: "recentFolders") ?? []).map { URL(fileURLWithPath: $0) }
        lastScope = defaults.string(forKey: "scanFolder").map { .folder(URL(fileURLWithPath: $0)) } ?? .wholeMac
        refresh()
        if total > 0 { status = "Ready" }
        timer = Timer.scheduledTimer(withTimeInterval: 60, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.scanIfDue() }
        }
    }

    func refresh() {
        attempt {
            let counts = try store.counts()
            total = counts.total
            unorganized = counts.unorganized
        }
        revision += 1
    }

    /// Runs a store call and shows a message if it fails.
    func attempt(_ work: () throws -> Void) {
        do { try work() } catch { self.error = error.localizedDescription }
    }

    // MARK: Scanning

    private func scanIfDue() {
        if backgroundScan, Date().timeIntervalSince(lastScan) >= Double(Self.backgroundMinutes * 60) { scan(lastScope) }
    }

    func scan(_ scope: ScanScope) {
        guard !isScanning else { return }
        if case .folder(let url) = scope { defaults.set(url.path, forKey: "scanFolder") } else { defaults.removeObject(forKey: "scanFolder") }
        lastScope = scope
        lastScan = Date()
        isScanning = true
        progress = ScanProgress()
        let job = MediaScan(store: store, skipSmallImages: skipSmallImages)
        let activity = ProcessInfo.processInfo.beginActivity(options: .userInitiatedAllowingIdleSystemSleep, reason: "Scanning for media")

        task = Task.detached(priority: .utility) { [weak self] in
            let result: Result<ScanProgress, Error>
            do {
                result = .success(try await job.run(scope) { p in
                    Task { @MainActor in if self?.isScanning == true { self?.progress = p } }
                })
            } catch { result = .failure(error) }
            await self?.finish(result, scope)
            ProcessInfo.processInfo.endActivity(activity)
        }
    }

    func stopScan() { task?.cancel() }

    private func finish(_ result: Result<ScanProgress, Error>, _ scope: ScanScope) {
        isScanning = false
        lastScan = Date()
        switch result {
        case .success(let p):
            progress = p
            status = "\(scope.title) scanned at \(Date().formatted(date: .omitted, time: .shortened)): \(p.found) media files, \(p.added) new"
        case .failure(is CancellationError):
            status = "Scan stopped. Files found so far are kept."
        case .failure(let error):
            status = "Scan failed: \(error.localizedDescription)"
        }
        refresh()
    }

    func chooseFolder(prompt: String) -> URL? {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = true
        panel.prompt = prompt
        return panel.runModal() == .OK ? panel.url : nil
    }

    // MARK: Organizing

    /// Moves the file to the Trash. Returns false, and shows why, if that failed.
    func trash(_ item: MediaItem) -> Bool {
        do {
            try store.trash(item)
            refresh()
            return true
        } catch {
            self.error = "\(item.url.lastPathComponent) was not deleted. \(error.localizedDescription)"
            return false
        }
    }

    func organize(_ item: MediaItem, name: String, tags: [String], folder: URL?) async throws {
        let store = store
        // Moving to another drive copies the file, so keep it off the main thread.
        _ = try await Task.detached { try store.organize(item, name: name, tags: tags, folder: folder) }.value
        if let folder {
            recentFolders = Array(([folder] + recentFolders.filter { $0.path != folder.path }).prefix(8))
            defaults.set(recentFolders.map(\.path), forKey: "recentFolders")
        }
        refresh()
    }
}
