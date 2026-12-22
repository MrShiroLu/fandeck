import AppKit
import SwiftUI

/// Looks up the latest release on GitHub. Fandeck only tells about it; downloading stays with the user.
enum Updates {
    static let api = URL(string: "https://api.github.com/repos/MrShiroLu/fandeck/releases/latest")!
    static let page = URL(string: "https://github.com/MrShiroLu/fandeck/releases/latest")!
    static let interval: TimeInterval = 24 * 60 * 60
    /// After a failed check, for example without a connection
    static let retryInterval: TimeInterval = 60 * 60

    /// nil when the code runs outside the app, as in the tests
    static var installed: String? { Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String }

    /// Compares the numbers one by one, so 1.10 is newer than 1.9. Anything that isn't a version is never an update.
    static func isNewer(_ latest: String, than current: String) -> Bool {
        guard var a = numbers(latest), var b = numbers(current) else { return false }
        while a.count < b.count { a.append(0) }
        while b.count < a.count { b.append(0) }
        return b.lexicographicallyPrecedes(a)
    }

    private static func numbers(_ version: String) -> [Int]? {
        let parts = version.split(separator: ".", omittingEmptySubsequences: false).map { Int($0) }
        return parts.contains(nil) ? nil : parts.compactMap { $0 }
    }

    /// The version in GitHub's answer, without the "v" of the tag
    static func version(from data: Data) throws -> String {
        struct Release: Decodable { let tag_name: String }
        let tag = try JSONDecoder().decode(Release.self, from: data).tag_name
        return tag.hasPrefix("v") ? String(tag.dropFirst()) : tag
    }

    static func latest() async throws -> String {
        let request = URLRequest(url: api, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 20)
        let (data, response) = try await URLSession.shared.data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard status == 200 else { throw Tools.Failure("GitHub answered with status \(status)") }
        return try version(from: data)
    }
}

extension AppModel {
    /// Runs with the timer: once after launch, then once a day
    func checkUpdatesIfDue() {
        if updateChecks && Date() >= nextUpdateCheck { checkUpdates() }
    }

    func checkUpdates() {
        guard !checkingUpdates, let installed = Updates.installed else { return }
        checkingUpdates = true
        nextUpdateCheck = Date().addingTimeInterval(Updates.interval)
        Task {
            do {
                let latest = try await Updates.latest()
                update = Updates.isNewer(latest, than: installed) ? latest : nil
                updateStatus = update == nil ? "Version \(installed) is the latest" : nil
            } catch {
                nextUpdateCheck = Date().addingTimeInterval(Updates.retryInterval)
                updateStatus = "Could not check: \(error.localizedDescription)"
            }
            checkingUpdates = false
        }
    }
}

// MARK: - Views

/// Shown in the title bar when there is a newer version
struct UpdateButton: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        if let update = model.update {
            Button { NSWorkspace.shared.open(Updates.page) } label: {
                Label("Fandeck \(update) is available", systemImage: "arrow.down.circle")
            }
            .controlSize(.small)
            .help("Open the download page")
        }
    }
}

struct UpdateRow: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        SetupRow(state: model.update != nil ? .missing : model.updateChecks ? .ok : .optional, title: "Check for updates", detail: detail) {
            if model.update != nil {
                Button("Download…") { NSWorkspace.shared.open(Updates.page) }
            } else {
                Button { model.checkUpdates() } label: {
                    if model.checkingUpdates { ProgressView().controlSize(.small) } else { Text("Check Now") }
                }
                .disabled(model.checkingUpdates)
            }
            Toggle("", isOn: $model.updateChecks).labelsHidden().toggleStyle(.switch)
        }
    }

    private var detail: String {
        if let update = model.update { return "Fandeck \(update) is available, you have \(Updates.installed ?? "an older version")" }
        return model.updateStatus ?? "Asks GitHub once a day whether there is a newer version"
    }
}
