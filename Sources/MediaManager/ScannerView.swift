import SwiftUI

struct ScannerView: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        VStack(spacing: 24) {
            Spacer()
            Image(systemName: "photo.on.rectangle.angled")
                .font(.system(size: 48))
                .foregroundStyle(.tint)
            VStack(spacing: 6) {
                Text("\(model.total) media files").font(.title.bold())
                Text("\(model.unorganized) to organize").foregroundStyle(.secondary)
            }

            Group {
                if model.isScanning { scanning } else { idle }
            }
            .frame(height: 100)

            Form {
                Toggle(isOn: $model.backgroundScan) {
                    Text("Scan in the background")
                    Text("Repeats the last scan (\(model.lastScope.title)) every \(AppModel.backgroundMinutes) minutes while the app is open, even with its window closed.")
                }
                Toggle(isOn: $model.skipSmallImages) {
                    Text("Skip images under 20 KB")
                    Text("Leaves out icons and web graphics.")
                }
            }
            .formStyle(.grouped)
            .scrollDisabled(true)
            .frame(width: 520, height: 170)
            Spacer()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding()
    }

    private var idle: some View {
        VStack(spacing: 14) {
            HStack {
                Button { model.scan(.wholeMac) } label: { Label("Scan Whole Mac", systemImage: "desktopcomputer") }
                    .buttonStyle(.borderedProminent)
                Button {
                    if let folder = model.chooseFolder(prompt: "Scan") { model.scan(.folder(folder)) }
                } label: { Label("Scan Folder…", systemImage: "folder") }
            }
            .controlSize(.large)
            Text(model.status).foregroundStyle(.secondary)
            if model.progress.unreadable > 0 {
                HStack {
                    Text("\(model.progress.unreadable) folders could not be read.").foregroundStyle(.secondary)
                    Button("Open Privacy Settings") {
                        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_AllFiles")!)
                    }
                    .buttonStyle(.link)
                }
                .font(.callout)
            }
        }
    }

    private var scanning: some View {
        VStack(spacing: 10) {
            ProgressView().progressViewStyle(.linear).frame(width: 360)
            Text("Found \(model.progress.found), \(model.progress.added) new").monospacedDigit()
            Text(model.progress.folder)
                .font(.caption).foregroundStyle(.secondary)
                .lineLimit(1).truncationMode(.middle).frame(width: 480)
            Button("Stop") { model.stopScan() }
        }
    }
}
