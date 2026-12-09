import Foundation
import UIKit

struct WallpaperHistoryItem: Identifiable, Codable, Equatable {
    let id: UUID
    let presetRaw: String
    let byteCount: Int
    let fileName: String
    let createdAt: Date

    var presetLabel: String { presetRaw }
}

/// Persists up to 10 recently pushed wallpapers for one-tap re-pushing.
@MainActor
final class WallpaperHistoryStore: ObservableObject {
    static let shared = WallpaperHistoryStore()
    static let maxItems = 10

    @Published private(set) var items: [WallpaperHistoryItem] = []

    private let dir: URL
    private let indexURL: URL

    init() {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first!
        self.dir = docs.appendingPathComponent("WallpaperHistory", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        self.indexURL = dir.appendingPathComponent("index.json")
        load()
    }

    func record(jpegData: Data, preset: YDLCanvasPreset) {
        let id = UUID()
        let fileName = "\(id.uuidString).jpg"
        let fileURL = dir.appendingPathComponent(fileName)
        do {
            try jpegData.write(to: fileURL, options: .atomic)
            let entry = WallpaperHistoryItem(
                id: id,
                presetRaw: preset.rawValue,
                byteCount: jpegData.count,
                fileName: fileName,
                createdAt: Date()
            )
            items.insert(entry, at: 0)
            while items.count > Self.maxItems {
                let removed = items.removeLast()
                try? FileManager.default.removeItem(at: dir.appendingPathComponent(removed.fileName))
            }
            save()
        } catch {
            // Best-effort history recording
        }
    }

    func loadData(for item: WallpaperHistoryItem) -> Data? {
        try? Data(contentsOf: dir.appendingPathComponent(item.fileName))
    }

    func loadThumbnail(for item: WallpaperHistoryItem) -> UIImage? {
        guard let data = loadData(for: item) else { return nil }
        return UIImage(data: data)
    }

    func delete(_ item: WallpaperHistoryItem) {
        try? FileManager.default.removeItem(at: dir.appendingPathComponent(item.fileName))
        items.removeAll { $0.id == item.id }
        save()
    }

    private func load() {
        if let data = try? Data(contentsOf: indexURL),
           let decoded = try? JSONDecoder().decode([WallpaperHistoryItem].self, from: data) {
            items = decoded
        }
    }

    private func save() {
        if let data = try? JSONEncoder().encode(items) {
            try? data.write(to: indexURL, options: .atomic)
        }
    }
}
