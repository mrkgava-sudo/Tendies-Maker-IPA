//
//  RemoteLibrary.swift
//  Tendies Maker
//
//  Онлайн-каталоги .tendies-обоев: витрина TendiesWallpaper и галерея Tendie Maker.
//  Оба источника — открытые JSON-манифесты на GitHub.
//

import Foundation
import Combine

enum RemoteSource: String, CaseIterable, Identifiable {
    case wallpapers
    case gallery

    var id: String { rawValue }

    var title: String {
        switch self {
        case .wallpapers: return "Витрина"
        case .gallery: return "Tendie Maker"
        }
    }

    var subtitle: String {
        switch self {
        case .wallpapers: return "TendiesWallpaper — подборка обоев с GIF-превью"
        case .gallery: return "Галерея Tendie Maker — готовые .tendies для скачивания"
        }
    }

    var sourceTitle: String {
        switch self {
        case .wallpapers: return "tendieswallpaper.com"
        case .gallery: return "github.com/mikevillarroel/tendiemaker"
        }
    }

    var manifestURL: URL {
        switch self {
        case .wallpapers:
            return URL(string: "https://raw.githubusercontent.com/tendieswallpaper/tendieswallpaper.github.io/main/docs/data/wallpapers.json")!
        case .gallery:
            return URL(string: "https://raw.githubusercontent.com/mikevillarroel/tendiemaker/main/gallery/manifest.json")!
        }
    }
}

struct RemoteSpec: Identifiable, Hashable {
    let id = UUID()
    let title: String
    let value: String
}

struct RemoteWallpaper: Identifiable {
    let id: String
    let source: RemoteSource
    let title: String
    let subtitle: String
    let summary: String
    let detail: String
    let previewURL: URL?
    let isGIF: Bool
    let pageURL: URL?
    let downloadURL: URL?
    let badge: String?
    let specs: [RemoteSpec]
    let tags: [String]
}

@MainActor
final class RemoteLibrary: ObservableObject {
    @Published var wallpapers: [RemoteWallpaper] = []
    @Published var gallery: [RemoteWallpaper] = []
    @Published var isLoading = false
    @Published var errorMessage: String?
    @Published var lastUpdated: Date?

    func items(for source: RemoteSource) -> [RemoteWallpaper] {
        source == .wallpapers ? wallpapers : gallery
    }

    func refresh() async {
        guard !isLoading else { return }
        isLoading = true
        errorMessage = nil
        var errors: [String] = []
        do {
            let data = try await RemoteLibrary.fetch(RemoteSource.wallpapers.manifestURL)
            wallpapers = try RemoteLibrary.parseWallpapers(data)
        } catch {
            errors.append("Витрина: \(error.localizedDescription)")
            if wallpapers.isEmpty { wallpapers = RemoteLibrary.bundledWallpapers }
        }
        do {
            let data = try await RemoteLibrary.fetch(RemoteSource.gallery.manifestURL)
            gallery = try RemoteLibrary.parseGallery(data)
        } catch {
            errors.append("Tendie Maker: \(error.localizedDescription)")
            if gallery.isEmpty { gallery = RemoteLibrary.bundledGallery }
        }
        lastUpdated = Date()
        errorMessage = errors.isEmpty ? nil : errors.joined(separator: "\n")
        isLoading = false
    }

    @MainActor
    static func ensureLoaded(_ library: RemoteLibrary) async {
        if library.lastUpdated == nil && library.wallpapers.isEmpty && library.gallery.isEmpty {
            await library.refresh()
        }
    }

    // MARK: - Сеть

    private static func fetch(_ url: URL) async throws -> Data {
        var request = URLRequest(url: url)
        request.timeoutInterval = 20
        request.setValue("TendiesMaker/1.0 (iOS)", forHTTPHeaderField: "User-Agent")
        let (data, response) = try await URLSession.shared.data(for: request)
        if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
            throw URLError(.badServerResponse)
        }
        return data
    }

    // MARK: - Разбор

    private struct WallpaperItem: Decodable {
        let slug: String
        let title: String
        let category: String?
        let tag: String?
        let img: String?
        let target_url: String?
        let summary: String?
        let description: String?
        let specs: [String: String]?
        let tags: [String]?
    }

    private static let specTitles: [(key: String, title: String)] = [
        ("resolution", "Разрешение"),
        ("fps", "Кадры в секунду"),
        ("format", "Формат"),
        ("file_size", "Размер файла"),
        ("depth_effect", "Depth Effect"),
        ("aod_support", "Always-On"),
        ("jailbreak", "Jailbreak"),
        ("compatibility", "Совместимость")
    ]

    private static func parseWallpapers(_ data: Data) throws -> [RemoteWallpaper] {
        let items = try JSONDecoder().decode([WallpaperItem].self, from: data)
        return items.map { item in
            var specs: [RemoteSpec] = []
            if let raw = item.specs {
                for (key, title) in specTitles {
                    if let value = raw[key], !value.isEmpty {
                        specs.append(RemoteSpec(title: title, value: value))
                    }
                }
            }
            return RemoteWallpaper(
                id: "tw-\(item.slug)",
                source: .wallpapers,
                title: item.title,
                subtitle: item.tag ?? item.category ?? "Wallpaper",
                summary: item.summary ?? "",
                detail: item.description ?? "",
                previewURL: item.img.flatMap { URL(string: $0) },
                isGIF: (item.img ?? "").lowercased().contains(".gif"),
                pageURL: item.target_url.flatMap { URL(string: $0) },
                downloadURL: nil,
                badge: item.category,
                specs: specs,
                tags: item.tags ?? []
            )
        }
    }

    private struct GalleryManifest: Decodable {
        let tendies: [GalleryItem]
    }

    private struct GalleryItem: Decodable {
        let id: String
        let name: String
        let description: String?
        let preview: String?
        let file: String?
        let size: String?
    }

    private static func parseGallery(_ data: Data) throws -> [RemoteWallpaper] {
        let manifest = try JSONDecoder().decode(GalleryManifest.self, from: data)
        return manifest.tendies.map { item in
            var specs: [RemoteSpec] = [
                RemoteSpec(title: "Формат", value: ".tendies (PosterBoard Bundle)")
            ]
            if let size = item.size {
                specs.append(RemoteSpec(title: "Размер файла", value: size))
            }
            specs.append(RemoteSpec(title: "Совместимость", value: "iOS 17 – 27"))
            return RemoteWallpaper(
                id: "tm-\(item.id)",
                source: .gallery,
                title: item.name,
                subtitle: item.size.map { "Готовый .tendies · \($0)" } ?? "Готовый .tendies",
                summary: item.description ?? "",
                detail: item.description ?? "",
                previewURL: item.preview.flatMap { URL(string: $0) },
                isGIF: (item.preview ?? "").lowercased().contains(".gif"),
                pageURL: nil,
                downloadURL: item.file.flatMap { URL(string: $0) },
                badge: item.size,
                specs: specs,
                tags: ["Tendie Maker", "Видео-обои"]
            )
        }
    }

    // MARK: - Запасной список (если сети нет)

    static let bundledWallpapers: [RemoteWallpaper] = [
        RemoteWallpaper(
            id: "tw-steel-ball-run-jojo-spin-spin",
            source: .wallpapers,
            title: "Steel Ball Run — Spin Spin",
            subtitle: "JoJo / Anime",
            summary: "Динамические обои с непрерывной анимацией Golden Spin.",
            detail: "Обои из витрины TendiesWallpaper. Для просмотра превью и скачивания нужен интернет.",
            previewURL: URL(string: "https://wallpaper-oss.9527012346.xyz/nugget/previews/custom/gifs/JOJO_sbr_en.gif"),
            isGIF: true,
            pageURL: URL(string: "https://tendieswallpaper.com/wallpapers/steel-ball-run-jojo-spin-spin"),
            downloadURL: nil,
            badge: "Anime",
            specs: [RemoteSpec(title: "Формат", value: ".tendies (PosterBoard Bundle)"),
                    RemoteSpec(title: "Совместимость", value: "iOS 17.0 – 27.0")],
            tags: ["JoJo", "Steel Ball Run", "Anime"]
        ),
        RemoteWallpaper(
            id: "tw-my-dress-up-darling-marin-six-shots",
            source: .wallpapers,
            title: "My Dress-Up Darling — Marin, Six Shots",
            subtitle: "Anime / Motion",
            summary: "Анимация из шести кадров-вспышек на экране блокировки.",
            detail: "Обои из витрины TendiesWallpaper.",
            previewURL: URL(string: "https://wallpaper-oss.9527012346.xyz/nugget/previews-host/gifs/my_dress_up_darling_kitagawa_marin_6_shot_burst_en.gif"),
            isGIF: true,
            pageURL: URL(string: "https://tendieswallpaper.com/wallpapers/my-dress-up-darling-marin-six-shots"),
            downloadURL: nil,
            badge: "Anime",
            specs: [RemoteSpec(title: "Формат", value: ".tendies (PosterBoard Bundle)")],
            tags: ["Anime", "Marin Kitagawa"]
        ),
        RemoteWallpaper(
            id: "tw-f1-hamilton-sunglasses",
            source: .wallpapers,
            title: "F1 — Hamilton in Sunglasses",
            subtitle: "Sports / F1",
            summary: "Тёмная кинематографичная анимация для OLED-экранов.",
            detail: "Обои из витрины TendiesWallpaper.",
            previewURL: URL(string: "https://wallpaper-oss.9527012346.xyz/nugget/previews-host/gifs/f1_lewis_hamilton_sunglasses_red_white_en.gif"),
            isGIF: true,
            pageURL: URL(string: "https://tendieswallpaper.com/wallpapers/f1-hamilton-sunglasses"),
            downloadURL: nil,
            badge: "Sports",
            specs: [RemoteSpec(title: "Формат", value: ".tendies (PosterBoard Bundle)")],
            tags: ["F1", "Lewis Hamilton"]
        ),
        RemoteWallpaper(
            id: "tw-mushoku-tensei-sylphiette-fitz",
            source: .wallpapers,
            title: "Mushoku Tensei — Sylphiette (Fitz)",
            subtitle: "Anime / Fantasy",
            summary: "Атмосферные частицы и плавная анимация волос.",
            detail: "Обои из витрины TendiesWallpaper.",
            previewURL: URL(string: "https://wallpaper-oss.9527012346.xyz/nugget/previews/custom/gifs/mushoku_tensei_jobless_reincarnation_sylphiette_greyrat_sylphy_fitz_2.gif"),
            isGIF: true,
            pageURL: URL(string: "https://tendieswallpaper.com/wallpapers/mushoku-tensei-sylphiette-fitz"),
            downloadURL: nil,
            badge: "Anime",
            specs: [RemoteSpec(title: "Формат", value: ".tendies (PosterBoard Bundle)")],
            tags: ["Mushoku Tensei", "Anime"]
        )
    ]

    static let bundledGallery: [RemoteWallpaper] = [
        RemoteWallpaper(
            id: "tm-neon-slashes",
            source: .gallery,
            title: "Neon Slashes",
            subtitle: "Готовый .tendies · 5.9 MB",
            summary: "Яркие неоновые росчерки.",
            detail: "Пример обоев из галереи Tendie Maker — созданы из видео тем же способом, что и в этом приложении.",
            previewURL: URL(string: "https://raw.githubusercontent.com/mikevillarroel/tendiemaker/main/gallery/previews/neon-slashes.jpg"),
            isGIF: false,
            pageURL: nil,
            downloadURL: URL(string: "https://raw.githubusercontent.com/mikevillarroel/tendiemaker/main/gallery/neon-slashes.tendies"),
            badge: "5.9 MB",
            specs: [RemoteSpec(title: "Формат", value: ".tendies (PosterBoard Bundle)"),
                    RemoteSpec(title: "Размер файла", value: "5.9 MB")],
            tags: ["Tendie Maker", "Неон"]
        ),
        RemoteWallpaper(
            id: "tm-gears",
            source: .gallery,
            title: "Gears",
            subtitle: "Готовый .tendies · 22 MB",
            summary: "Стимпанк-механизм с вращающимися шестернями.",
            detail: "Пример обоев из галереи Tendie Maker.",
            previewURL: URL(string: "https://raw.githubusercontent.com/mikevillarroel/tendiemaker/main/gallery/previews/gears.jpg"),
            isGIF: false,
            pageURL: nil,
            downloadURL: URL(string: "https://raw.githubusercontent.com/mikevillarroel/tendiemaker/main/gallery/gears.tendies"),
            badge: "22 MB",
            specs: [RemoteSpec(title: "Формат", value: ".tendies (PosterBoard Bundle)"),
                    RemoteSpec(title: "Размер файла", value: "22 MB")],
            tags: ["Tendie Maker", "Механика"]
        ),
        RemoteWallpaper(
            id: "tm-specter-cassette",
            source: .gallery,
            title: "Specter Cassette",
            subtitle: "Готовый .tendies · 21 MB",
            summary: "Ретро-кассета в стиле хоррор.",
            detail: "Пример обоев из галереи Tendie Maker.",
            previewURL: URL(string: "https://raw.githubusercontent.com/mikevillarroel/tendiemaker/main/gallery/previews/specter-cassette.jpg"),
            isGIF: false,
            pageURL: nil,
            downloadURL: URL(string: "https://raw.githubusercontent.com/mikevillarroel/tendiemaker/main/gallery/specter-cassette.tendies"),
            badge: "21 MB",
            specs: [RemoteSpec(title: "Формат", value: ".tendies (PosterBoard Bundle)"),
                    RemoteSpec(title: "Размер файла", value: "21 MB")],
            tags: ["Tendie Maker", "Ретро"]
        ),
        RemoteWallpaper(
            id: "tm-vice-fill",
            source: .gallery,
            title: "Vice Fill",
            subtitle: "Готовый .tendies · 27 MB",
            summary: "Синтвейв-закат с плавными градиентами.",
            detail: "Пример обоев из галереи Tendie Maker.",
            previewURL: URL(string: "https://raw.githubusercontent.com/mikevillarroel/tendiemaker/main/gallery/previews/vice-fill.jpg"),
            isGIF: false,
            pageURL: nil,
            downloadURL: URL(string: "https://raw.githubusercontent.com/mikevillarroel/tendiemaker/main/gallery/vice-fill.tendies"),
            badge: "27 MB",
            specs: [RemoteSpec(title: "Формат", value: ".tendies (PosterBoard Bundle)"),
                    RemoteSpec(title: "Размер файла", value: "27 MB")],
            tags: ["Tendie Maker", "Synthwave"]
        )
    ]
}
