import AppKit
import SwiftUI

struct Display: Identifiable, Equatable {
    let id: String // stays the same when the display is unplugged and connected again
    let name: String
}

extension NSScreen {
    var displayUUID: String? {
        guard let id = deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID,
              let uuid = CGDisplayCreateUUIDFromDisplayID(id)?.takeRetainedValue() else { return nil }
        return CFUUIDCreateString(nil, uuid) as String
    }
}

/// Extra displays can hold a wallpaper of their own, a "pin". The main display, the one with the menu bar, never has
/// a pin: it shows the shared wallpaper, which also sets the colors. Displays without a pin show the shared one too.
enum Pins {
    /// Pins after choosing a wallpaper for every display. Displays that aren't connected keep theirs.
    static func clearing(_ pins: [String: String], connected: [String]) -> [String: String] {
        pins.filter { !connected.contains($0.key) }
    }

    /// Pins after choosing one for the main display only: the others hold on to what they show now
    static func holding(_ pins: [String: String], connected: [String], showing: [String: String]) -> [String: String] {
        connected.dropFirst().reduce(into: pins) { result, id in
            if result[id] == nil { result[id] = showing[id] }
        }
    }

    /// The connected displays that don't show their pin, with the image they should show
    static func outdated(_ pins: [String: String], connected: [String], showing: [String: String]) -> [String: String] {
        connected.dropFirst().reduce(into: [:]) { result, id in
            if let pin = pins[id], pin != showing[id] { result[id] = pin }
        }
    }
}

extension AppModel {
    static func connectedDisplays() -> [Display] {
        NSScreen.screens.compactMap { screen in screen.displayUUID.map { Display(id: $0, name: screen.localizedName) } }
    }

    private func showing() -> [String: String] {
        NSScreen.screens.reduce(into: [:]) { result, screen in
            if let id = screen.displayUUID { result[id] = NSWorkspace.shared.desktopImageURL(for: screen)?.standardizedFileURL.path }
        }
    }

    /// Applies an image the user picked to the display chosen in the gallery
    func choose(_ url: URL) {
        guard !busy else { return }
        let connected = displays.map(\.id)
        if let target = targetDisplay, let index = connected.firstIndex(of: target) {
            if index > 0 { return pin(url, to: displays[index]) }
            pins = Pins.holding(pins, connected: connected, showing: showing())
        } else {
            pins = Pins.clearing(pins, connected: connected)
        }
        apply(url)
    }

    private func pin(_ source: URL, to display: Display) {
        do {
            let url = try importIfNeeded(source)
            pins[display.id] = url.standardizedFileURL.path
            restorePins()
            status = "\(display.name): \(url.lastPathComponent)"
        } catch {
            status = "Error: \(error.localizedDescription)"
        }
    }

    /// NSWorkspace sets the active Space only, so this runs again whenever the Space or the displays change
    func restorePins() {
        guard !pins.isEmpty, displays.count > 1 else { return }
        pinsSettle = Date().addingTimeInterval(4)
        let outdated = Pins.outdated(pins, connected: displays.map(\.id), showing: showing())
        for screen in NSScreen.screens {
            guard let id = screen.displayUUID, let path = outdated[id], FileManager.default.fileExists(atPath: path) else { continue }
            let options = NSWorkspace.shared.desktopImageOptions(for: screen) ?? [:]
            try? NSWorkspace.shared.setDesktopImageURL(URL(fileURLWithPath: path), for: screen, options: options)
        }
    }

    /// Setting the shared wallpaper restarts WallpaperAgent and covers every display. It takes a moment to come back.
    func restorePinsAfterRestart() {
        guard !pins.isEmpty, displays.count > 1 else { return }
        Task {
            for delay in [500, 1000, 2000] {
                try? await Task.sleep(for: .milliseconds(delay))
                restorePins()
            }
        }
    }

    /// A pinned display that got another image in System Settings keeps that one
    func adoptPins() {
        guard Date() > pinsSettle else { return }
        let connected = displays.map(\.id), now = showing()
        for id in Pins.outdated(pins, connected: connected, showing: now).keys {
            if let path = now[id], URL(fileURLWithPath: path).isImage { pins[id] = path }
        }
    }

    func watchDisplays() {
        NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { _ in
            Task { @MainActor in
                let model = AppModel.shared
                model.displays = Self.connectedDisplays()
                if let target = model.targetDisplay, !model.displays.contains(where: { $0.id == target }) { model.targetDisplay = nil }
                model.restorePinsAfterRestart()
            }
        }
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.activeSpaceDidChangeNotification, object: nil, queue: .main) { _ in
            Task { @MainActor in AppModel.shared.restorePins() }
        }
    }
}

/// Which display the gallery applies to; only there when more than one is connected
struct DisplayPicker: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        if model.displays.count > 1 {
            Picker("Apply to", selection: $model.targetDisplay) {
                Text("All Displays").tag(String?.none)
                ForEach(model.displays) { display in
                    Text(label(display)).tag(String?.some(display.id))
                }
            }
            .fixedSize()
            .help("A display with its own image keeps it when the wallpaper shuffles or a schedule rule fires")
        }
    }

    private func label(_ display: Display) -> String {
        if display == model.displays.first { return "\(display.name) (main)" }
        guard let pin = model.pins[display.id] else { return display.name }
        return "\(display.name): \(URL(fileURLWithPath: pin).lastPathComponent)"
    }
}
