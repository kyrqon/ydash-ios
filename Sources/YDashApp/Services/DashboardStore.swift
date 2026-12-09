import Foundation
import UIKit

@MainActor
final class DashboardStore: ObservableObject {
    static let shared = DashboardStore()

    @Published var layout: DashboardLayout
    @Published var layoutHistory: [DashboardLayout] = []
    @Published var backgroundImage: UIImage?
    @Published private(set) var undoStack = DashboardUndoStack()

    private let currentURL: URL
    private let historyURL: URL
    private let bgImageURL: URL

    init() {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first!
        let dir = docs.appendingPathComponent("DashboardLayouts", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        self.currentURL = dir.appendingPathComponent("current_layout.json")
        self.historyURL = dir.appendingPathComponent("layout_history.json")
        self.bgImageURL = dir.appendingPathComponent("dashboard_bg.jpg")

        if let data = try? Data(contentsOf: currentURL),
           let decoded = try? DashboardLayout.importJSON(data) {
            self.layout = decoded
        } else {
            self.layout = DashboardLayout.yadeaNineWidgetTemplate()
        }

        if let hData = try? Data(contentsOf: historyURL),
           let decoded = try? JSONDecoder().decode([DashboardLayout].self, from: hData) {
            self.layoutHistory = decoded
        }

        if let imgData = try? Data(contentsOf: bgImageURL),
           let img = UIImage(data: imgData) {
            self.backgroundImage = img
        }
    }

    func mutate(_ transform: (inout DashboardLayout) -> Void) {
        undoStack.recordSnapshot(layout)
        transform(&layout)
        layout.updatedAt = Date()
        saveCurrent()
    }

    func undo() {
        if let prev = undoStack.undo(current: layout) {
            layout = prev
            saveCurrent()
        }
    }

    func redo() {
        if let next = undoStack.redo(current: layout) {
            layout = next
            saveCurrent()
        }
    }

    func applyTemplate(_ template: DashboardLayout) {
        pushHistoryBackup(layout)
        undoStack.recordSnapshot(layout)
        var next = template
        next.globalFontName = layout.globalFontName
        next.updatedAt = Date()
        layout = next
        saveCurrent()
    }

    func restoreFromHistory(_ historical: DashboardLayout) {
        undoStack.recordSnapshot(layout)
        layout = historical
        layout.updatedAt = Date()
        saveCurrent()
    }

    func setBackgroundImage(_ image: UIImage?) {
        backgroundImage = image
        if let image, let data = image.jpegData(compressionQuality: 0.85) {
            try? data.write(to: bgImageURL)
            mutate { $0.backgroundImageFilename = bgImageURL.lastPathComponent }
        } else {
            try? FileManager.default.removeItem(at: bgImageURL)
            mutate { $0.backgroundImageFilename = nil }
        }
    }

    func exportLayoutFileURL() throws -> URL {
        let data = try layout.exportJSON()
        let tempURL = FileManager.default.temporaryDirectory.appendingPathComponent("YDash-Layout.json")
        try data.write(to: tempURL, options: .atomic)
        return tempURL
    }

    func importLayout(from url: URL) throws {
        let didAccess = url.startAccessingSecurityScopedResource()
        defer { if didAccess { url.stopAccessingSecurityScopedResource() } }
        let data = try Data(contentsOf: url)
        let imported = try DashboardLayout.importJSON(data)
        pushHistoryBackup(layout)
        undoStack.recordSnapshot(layout)
        layout = imported
        saveCurrent()
    }

    private func pushHistoryBackup(_ snapshot: DashboardLayout) {
        layoutHistory.insert(snapshot, at: 0)
        if layoutHistory.count > 12 {
            layoutHistory.removeLast(layoutHistory.count - 12)
        }
        if let encoded = try? JSONEncoder().encode(layoutHistory) {
            try? encoded.write(to: historyURL, options: .atomic)
        }
    }

    private func saveCurrent() {
        if let data = try? layout.exportJSON() {
            try? data.write(to: currentURL, options: .atomic)
        }
    }
}
