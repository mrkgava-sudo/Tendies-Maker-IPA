//
//  TendieLibrary.swift
//  Tendies Maker
//
//  Локальная библиотека: созданные, скачанные и импортированные .tendies.
//

import Foundation
import UIKit
import Combine

enum TendieSource: String, Codable {
    case made
    case downloaded
    case imported

    var title: String {
        switch self {
        case .made: return "Создано"
        case .downloaded: return "Скачано"
        case .imported: return "Импорт"
        }
    }
}

struct SavedTendie: Identifiable, Codable, Hashable {
    let id: UUID
    var name: String
    let fileName: String
    let createdAt: Date
    let sizeBytes: Int64
    let frameCount: Int
    let fps: Double
    let pixelWidth: Int
    let pixelHeight: Int
    let source: TendieSource
    let sourceURLString: String?
    let previewFileName: String?
    let screenClass: String?
    let identifier: String?
    let issues: [String]
}

@MainActor
final class TendieLibrary: ObservableObject {
    @Published private(set) var items: [SavedTendie] = []
    @Published var busy: Bool = false

    private let fm = FileManager.default

    var documents: URL { fm.urls(for: .documentDirectory, in: .userDomainMask)[0] }
    var tendiesDir: URL { documents.appendingPathComponent("Tendies", isDirectory: true) }
    var previewsDir: URL { documents.appendingPathComponent("Previews", isDirectory: true) }
    var pairingDir: URL { documents.appendingPathComponent("Pairing", isDirectory: true) }
    private var indexURL: URL { documents.appendingPathComponent("library.json") }

    init() {
        prepareFolders()
        load()
    }

    private func prepareFolders() {
        for dir in [tendiesDir, previewsDir, pairingDir] {
            try? fm.createDirectory(at: dir, withIntermediateDirectories: true)
        }
    }

    private func load() {
        guard let data = try? Data(contentsOf: indexURL) else { return }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        guard let decoded = try? decoder.decode([SavedTendie].self, from: data) else { return }
        items = decoded
            .filter { fm.fileExists(atPath: tendiesDir.appendingPathComponent($0.fileName).path) }
            .sorted { $0.createdAt > $1.createdAt }
    }

    private func saveIndex() {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        if let data = try? encoder.encode(items) {
            try? data.write(to: indexURL, options: .atomic)
        }
    }

    func fileURL(for item: SavedTendie) -> URL {
        tendiesDir.appendingPathComponent(item.fileName)
    }

    func previewURL(for item: SavedTendie) -> URL? {
        guard let name = item.previewFileName else { return nil }
        let url = previewsDir.appendingPathComponent(name)
        return fm.fileExists(atPath: url.path) ? url : nil
    }

    func previewImage(for item: SavedTendie) -> UIImage? {
        guard let url = previewURL(for: item), let data = try? Data(contentsOf: url) else { return nil }
        return UIImage(data: data)
    }

    @discardableResult
    func savePreview(_ image: UIImage, size: CGFloat = 720) -> String? {
        let resized = image.tm_resized(maxDimension: size)
        guard let data = resized.jpegData(compressionQuality: 0.75) else { return nil }
        let name = "preview-\(UUID().uuidString).jpg"
        let url = previewsDir.appendingPathComponent(name)
        do {
            try data.write(to: url, options: .atomic)
            return name
        } catch {
            return nil
        }
    }

    /// Добавляет готовый .tendies: копирует файл в библиотеку и считает метаданные.
    @discardableResult
    func addFile(at sourceURL: URL,
                 name: String?,
                 source: TendieSource,
                 originURL: String? = nil,
                 preview: UIImage? = nil) async throws -> SavedTendie {
        let inspection = try? await TendieInspector.inspect(url: sourceURL)
        let displayName = (name?.isEmpty == false ? name! : (inspection?.wallpaperName ?? sourceURL.deletingPathExtension().lastPathComponent))
        let id = UUID()
        let base = TendieBuilder.sanitize(displayName)
        let fileName = "\(base)-\(id.uuidString.prefix(6)).tendies"
        let dest = tendiesDir.appendingPathComponent(fileName)
        if fm.fileExists(atPath: dest.path) { try fm.removeItem(at: dest) }
        try fm.copyItem(at: sourceURL, to: dest)

        let attrs = try? fm.attributesOfItem(atPath: dest.path)
        let size = (attrs?[.size] as? NSNumber)?.int64Value ?? 0
        let previewName = preview.flatMap { savePreview($0) }
        let item = SavedTendie(
            id: id,
            name: displayName,
            fileName: fileName,
            createdAt: Date(),
            sizeBytes: size,
            frameCount: inspection?.frameCount ?? 0,
            fps: 0,
            pixelWidth: 0,
            pixelHeight: 0,
            source: source,
            sourceURLString: originURL,
            previewFileName: previewName,
            screenClass: inspection?.screenClass,
            identifier: inspection?.wallpaperIdentifier,
            issues: inspection?.issues ?? []
        )
        items.insert(item, at: 0)
        saveIndex()
        return item
    }

    /// Добавляет результат сборки из видео.
    @discardableResult
    func addBuilt(_ built: BuiltTendie, preview: UIImage?) throws -> SavedTendie {
        let id = UUID()
        let base = TendieBuilder.sanitize(built.name)
        let fileName = "\(base)-\(id.uuidString.prefix(6)).tendies"
        let dest = tendiesDir.appendingPathComponent(fileName)
        if fm.fileExists(atPath: dest.path) { try fm.removeItem(at: dest) }
        try fm.copyItem(at: built.url, to: dest)
        let previewName = preview.flatMap { savePreview($0) }
        let item = SavedTendie(
            id: id,
            name: built.name,
            fileName: fileName,
            createdAt: Date(),
            sizeBytes: built.sizeBytes,
            frameCount: built.frameCount,
            fps: built.fps,
            pixelWidth: built.pixelWidth,
            pixelHeight: built.pixelHeight,
            source: .made,
            sourceURLString: nil,
            previewFileName: previewName,
            screenClass: built.screenClass,
            identifier: String(built.identifier),
            issues: []
        )
        items.insert(item, at: 0)
        saveIndex()
        return item
    }

    func delete(_ item: SavedTendie) {
        let url = fileURL(for: item)
        try? fm.removeItem(at: url)
        if let name = item.previewFileName {
            try? fm.removeItem(at: previewsDir.appendingPathComponent(name))
        }
        items.removeAll { $0.id == item.id }
        saveIndex()
    }
}

extension UIImage {
    func tm_resized(maxDimension: CGFloat) -> UIImage {
        let maxSide = max(size.width, size.height)
        guard maxSide > maxDimension, maxSide > 0 else { return self }
        let scale = maxDimension / maxSide
        let newSize = CGSize(width: size.width * scale, height: size.height * scale)
        let renderer = UIGraphicsImageRenderer(size: newSize)
        return renderer.image { _ in
            draw(in: CGRect(origin: .zero, size: newSize))
        }
    }
}
