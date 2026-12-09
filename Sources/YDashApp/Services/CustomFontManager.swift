import Foundation
import CoreText
import UIKit

/// Imports and registers custom TTF/OTF fonts (<= 30 MB) at runtime, falling back cleanly to system fonts on error.
@MainActor
final class CustomFontManager: ObservableObject {
    static let shared = CustomFontManager()
    static let maxFontBytes = 30 * 1024 * 1024

    struct RegisteredFont: Identifiable, Equatable {
        let id: String // PostScript font name
        let displayName: String
        let fileName: String
    }

    @Published private(set) var fonts: [RegisteredFont] = []
    @Published var lastError: String?

    private let fontsDir: URL

    init() {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first!
        self.fontsDir = docs.appendingPathComponent("CustomFonts", isDirectory: true)
        try? FileManager.default.createDirectory(at: fontsDir, withIntermediateDirectories: true)
        loadAllStoredFonts()
    }

    func importFont(from sourceURL: URL) {
        let didAccess = sourceURL.startAccessingSecurityScopedResource()
        defer { if didAccess { sourceURL.stopAccessingSecurityScopedResource() } }

        do {
            let values = try sourceURL.resourceValues(forKeys: [.fileSizeKey])
            if let size = values.fileSize, size > Self.maxFontBytes {
                lastError = "字体文件超过 30MB 限制，已回落系统字体"
                return
            }
            let ext = sourceURL.pathExtension.lowercased()
            guard ext == "ttf" || ext == "otf" else {
                lastError = "仅支持 .ttf 或 .otf 字体文件"
                return
            }

            let dest = fontsDir.appendingPathComponent(sourceURL.lastPathComponent)
            if FileManager.default.fileExists(atPath: dest.path) {
                try FileManager.default.removeItem(at: dest)
            }
            try FileManager.default.copyItem(at: sourceURL, to: dest)

            if let registered = registerFontFile(at: dest) {
                if !fonts.contains(where: { $0.id == registered.id }) {
                    fonts.append(registered)
                }
                lastError = nil
            } else {
                try? FileManager.default.removeItem(at: dest)
                lastError = "字体解析失败，已自动回落系统字体"
            }
        } catch {
            lastError = "导入字体失败：\(error.localizedDescription)"
        }
    }

    func removeFont(_ font: RegisteredFont) {
        let fileURL = fontsDir.appendingPathComponent(font.fileName)
        try? FileManager.default.removeItem(at: fileURL)
        fonts.removeAll { $0.id == font.id }
    }

    private func loadAllStoredFonts() {
        guard let urls = try? FileManager.default.contentsOfDirectory(at: fontsDir, includingPropertiesForKeys: nil) else {
            return
        }
        var loaded: [RegisteredFont] = []
        for url in urls {
            let ext = url.pathExtension.lowercased()
            guard ext == "ttf" || ext == "otf" else { continue }
            if let reg = registerFontFile(at: url) {
                loaded.append(reg)
            }
        }
        self.fonts = loaded
    }

    private func registerFontFile(at url: URL) -> RegisteredFont? {
        guard let data = try? Data(contentsOf: url),
              data.count <= Self.maxFontBytes,
              let provider = CGDataProvider(data: data as CFData),
              let cgFont = CGFont(provider) else {
            return nil
        }
        var cfError: Unmanaged<CFError>?
        let ok = CTFontManagerRegisterGraphicsFont(cgFont, &cfError)
        // If already registered, CTFontManager returns false with alreadyRegistered error; still usable
        if !ok {
            if let err = cfError?.takeRetainedValue() {
                let code = CFErrorGetCode(err)
                if code != CTFontManagerError.alreadyRegistered.rawValue {
                    return nil
                }
            }
        }
        guard let psName = cgFont.postScriptName as String? else { return nil }
        let display = (cgFont.fullName as String?) ?? url.deletingPathExtension().lastPathComponent
        return RegisteredFont(id: psName, displayName: display, fileName: url.lastPathComponent)
    }
}
