//
//  GalleryView.swift
//  Tendies Maker
//
//  Галерея: превью обоев из открытых каталогов и скачивание готовых .tendies.
//

import SwiftUI

struct GalleryView: View {
    @EnvironmentObject var appState: AppState
    @EnvironmentObject var library: TendieLibrary
    @EnvironmentObject var remote: RemoteLibrary

    @State private var source: RemoteSource = .wallpapers
    @State private var selected: RemoteWallpaper?
    @State private var downloadingID: String?

    private let columns = [
        GridItem(.flexible(), spacing: 12),
        GridItem(.flexible(), spacing: 12)
    ]

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                ScreenTitle(title: "Галерея",
                            subtitle: "Превью и готовые .tendies из открытых каталогов",
                            systemImage: "photo.stack")

                OptionSelector(options: RemoteSource.allCases, title: { $0.title }, selection: $source)

                Text(source.subtitle)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)

                if remote.isLoading && remote.items(for: source).isEmpty {
                    VStack(spacing: 12) {
                        ProgressView()
                        Text("Загружаем каталог…").font(.footnote).foregroundStyle(.secondary)
                    }
                    .padding(.vertical, 50)
                } else {
                    if let error = remote.errorMessage, remote.items(for: source).isEmpty {
                        GlassCard {
                            VStack(alignment: .leading, spacing: 10) {
                                HStack(spacing: 10) {
                                    Image(systemName: "wifi.exclamationmark").foregroundStyle(Palette.amber)
                                    Text(error).font(.footnote)
                                }
                                Button("Повторить") {
                                    Task { await remote.refresh() }
                                }
                                .font(.footnote.weight(.semibold))
                            }
                        }
                    }

                    LazyVGrid(columns: columns, spacing: 14) {
                        ForEach(remote.items(for: source)) { item in
                            Button {
                                selected = item
                            } label: {
                                RemoteWallpaperCard(item: item, downloading: downloadingID == item.id)
                            }
                            .buttonStyle(.plain)
                        }
                    }

                    if let updated = remote.lastUpdated {
                        Text("Обновлено \(updated.formatted(date: .omitted, time: .shortened)) · потяните вниз, чтобы обновить")
                            .font(.caption2)
                            .foregroundStyle(.tertiary)
                            .padding(.top, 4)
                    }
                }
            }
            .padding(20)
            .padding(.bottom, 24)
        }
        .background(Color(.systemGroupedBackground).ignoresSafeArea())
        .refreshable {
            await remote.refresh()
        }
        .task {
            await RemoteLibrary.ensureLoaded(remote)
        }
        .sheet(item: $selected) { item in
            RemoteWallpaperDetail(wallpaper: item, downloading: downloadingID == item.id) {
                download(item)
            }
        }
    }

    private func download(_ item: RemoteWallpaper) {
        guard let url = item.downloadURL, downloadingID == nil else { return }
        downloadingID = item.id
        Task {
            do {
                var request = URLRequest(url: url)
                request.timeoutInterval = 120
                let (data, response) = try await URLSession.shared.data(for: request)
                if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
                    throw URLError(.badServerResponse)
                }
                let tmp = FileManager.default.temporaryDirectory
                    .appendingPathComponent("dl-\(UUID().uuidString).tendies")
                try data.write(to: tmp)
                _ = try await library.addFile(at: tmp, name: item.title, source: .downloaded,
                                              originURL: url.absoluteString, preview: nil)
                await MainActor.run {
                    downloadingID = nil
                    selected = nil
                    appState.showBanner(.success("«\(item.title)» — в библиотеке"))
                    appState.selectedTab = .maker
                }
            } catch {
                await MainActor.run {
                    downloadingID = nil
                    appState.showBanner(.error("Не удалось скачать: \(error.localizedDescription)"))
                }
            }
        }
    }
}

// MARK: - Карточка в сетке

struct RemoteWallpaperCard: View {
    let item: RemoteWallpaper
    var downloading: Bool = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ZStack {
                RemoteImageView(url: item.previewURL, isGIF: item.isGIF)
                    .frame(height: 240)
                    .frame(maxWidth: .infinity)
                if downloading {
                    Color.black.opacity(0.35)
                    ProgressView().tint(.white)
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .strokeBorder(Color.white.opacity(0.12), lineWidth: 1)
            )
            .overlay(alignment: .topLeading) {
                if let badge = item.badge {
                    OverlayChip(text: badge)
                        .padding(8)
                }
            }
            .overlay(alignment: .bottomTrailing) {
                if item.downloadURL != nil {
                    Image(systemName: "arrow.down.circle.fill")
                        .font(.title3)
                        .foregroundStyle(.white)
                        .shadow(color: .black.opacity(0.4), radius: 6, y: 2)
                        .padding(8)
                }
            }

            Text(item.title)
                .font(.footnote.weight(.semibold))
                .foregroundStyle(.primary)
                .lineLimit(2)
                .multilineTextAlignment(.leading)
            Text(item.subtitle)
                .font(.caption2)
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
    }
}

struct OverlayChip: View {
    let text: String

    var body: some View {
        Text(text)
            .font(.caption2.weight(.semibold))
            .foregroundStyle(.white)
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(.ultraThinMaterial, in: Capsule())
            .background(Color.black.opacity(0.25), in: Capsule())
    }
}

// MARK: - Подробная карточка

struct PhoneFrame<Content: View>: View {
    let showClock: Bool
    let content: Content

    init(showClock: Bool = true, @ViewBuilder content: () -> Content) {
        self.showClock = showClock
        self.content = content()
    }

    var body: some View {
        ZStack {
            Color.black
            content
            if showClock {
                VStack(spacing: 0) {
                    Capsule()
                        .fill(Color.black)
                        .frame(width: 70, height: 22)
                        .padding(.top, 12)
                    Spacer()
                }
                VStack(spacing: 0) {
                    Text("09:41")
                        .font(.system(size: 64, weight: .bold, design: .rounded))
                        .foregroundStyle(.white)
                        .shadow(color: .black.opacity(0.35), radius: 10, y: 4)
                    Spacer()
                }
                .padding(.top, 52)
            }
        }
        .frame(width: 240, height: 519)
        .clipped()
        .clipShape(RoundedRectangle(cornerRadius: 34, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 34, style: .continuous)
                .strokeBorder(Color.white.opacity(0.16), lineWidth: 1.5)
        )
        .shadow(color: Color.black.opacity(0.3), radius: 16, y: 8)
    }
}

struct RemoteWallpaperDetail: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject var library: TendieLibrary
    @EnvironmentObject var appState: AppState
    let wallpaper: RemoteWallpaper
    var downloading: Bool = false
    var onDownload: () -> Void

    @State private var applyingNow = false
    @State private var applyState: String?

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    PhoneFrame {
                        RemoteImageView(url: wallpaper.previewURL, isGIF: wallpaper.isGIF)
                    }
                    .frame(maxWidth: .infinity)

                    VStack(alignment: .leading, spacing: 6) {
                        Text(wallpaper.title)
                            .font(.system(size: 22, weight: .bold, design: .rounded))
                        HStack(spacing: 8) {
                            Badge(text: wallpaper.source.sourceTitle, tint: Palette.accent, icon: "globe")
                            if wallpaper.isGIF {
                                Badge(text: "GIF-превью", tint: Palette.cyan, icon: "play.rectangle.fill")
                            }
                            if let badge = wallpaper.badge {
                                Badge(text: badge, tint: Palette.pink, icon: "tag.fill")
                            }
                        }
                    }

                    if !wallpaper.summary.isEmpty {
                        GlassCard {
                            Text(wallpaper.summary)
                                .font(.subheadline.weight(.medium))
                        }
                    }

                    if !wallpaper.detail.isEmpty && wallpaper.detail != wallpaper.summary {
                        Text(wallpaper.detail)
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }

                    if !wallpaper.specs.isEmpty {
                        GlassCard {
                            VStack(alignment: .leading, spacing: 10) {
                                SectionHeader(title: "Характеристики")
                                ForEach(wallpaper.specs) { spec in
                                    HStack(alignment: .top) {
                                        Text(spec.title)
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                        Spacer(minLength: 12)
                                        Text(spec.value)
                                            .font(.caption.weight(.semibold))
                                            .multilineTextAlignment(.trailing)
                                    }
                                }
                            }
                        }
                    }

                    if !wallpaper.tags.isEmpty {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 6) {
                                ForEach(wallpaper.tags, id: \.self) { tag in
                                    Badge(text: tag, tint: Palette.cyan)
                                }
                            }
                        }
                    }

                    VStack(spacing: 10) {
                        if wallpaper.downloadURL != nil {
                            Button {
                                downloadAndApply()
                            } label: {
                                HStack(spacing: 8) {
                                    if applyingNow {
                                        ProgressView().tint(.white)
                                    } else {
                                        Image(systemName: "wand.and.rays")
                                    }
                                    Text(applyingNow ? "Применяем…" : "Скачать и применить")
                                        .fontWeight(.semibold)
                                }
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 15)
                                .background(Palette.accent, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                                .foregroundStyle(.white)
                            }
                            .buttonStyle(.plain)
                            .disabled(applyingNow || downloading)

                            Button(action: onDownload) {
                                HStack(spacing: 8) {
                                    if downloading {
                                        ProgressView().tint(.primary)
                                    } else {
                                        Image(systemName: "arrow.down.circle")
                                    }
                                    Text(downloading ? "Скачиваем…" : "Только скачать в библиотеку")
                                        .fontWeight(.medium)
                                }
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 13)
                                .background(Color.primary.opacity(0.07), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                                .foregroundStyle(.primary)
                            }
                            .buttonStyle(.plain)
                            .disabled(downloading || applyingNow)

                            if let applyState {
                                Text(applyState)
                                    .font(.footnote)
                                    .foregroundStyle(.secondary)
                                    .fixedSize(horizontal: false, vertical: true)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                            }
                        } else {
                            HStack(spacing: 8) {
                                Image(systemName: "info.circle.fill").foregroundStyle(Palette.cyan)
                                Text("Скачать .tendies можно на странице обоев — откройте её кнопкой ниже.")
                                    .font(.footnote)
                                    .foregroundStyle(.secondary)
                            }
                        }

                        if let pageURL = wallpaper.pageURL {
                            Link(destination: pageURL) {
                                HStack(spacing: 8) {
                                    Image(systemName: "safari.fill")
                                    Text("Открыть страницу обоев")
                                        .fontWeight(.semibold)
                                    Spacer()
                                    Image(systemName: "arrow.up.right")
                                }
                                .font(.subheadline)
                                .padding(14)
                                .background(Color.primary.opacity(0.07), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                                .foregroundStyle(.primary)
                            }
                        }
                    }
                    .padding(.top, 4)
                }
                .padding(20)
                .padding(.bottom, 20)
            }
            .background(Color(.systemGroupedBackground).ignoresSafeArea())
            .navigationTitle("Превью")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Готово") { dismiss() }
                        .fontWeight(.semibold)
                }
            }
        }
    }

    private func downloadAndApply() {
        guard let url = wallpaper.downloadURL, !applyingNow else { return }
        applyingNow = true
        applyState = "Скачиваем…"
        let title = wallpaper.title
        Task {
            do {
                var request = URLRequest(url: url)
                request.timeoutInterval = 120
                let (data, response) = try await URLSession.shared.data(for: request)
                if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
                    throw URLError(.badServerResponse)
                }
                let tmp = FileManager.default.temporaryDirectory
                    .appendingPathComponent("cat-\(UUID().uuidString).tendies")
                try data.write(to: tmp)
                let item = try await library.addFile(at: tmp, name: title, source: .downloaded,
                                                     originURL: url.absoluteString, preview: nil)
                applyState = "Записываем в ПостерБорд (hotd0g)…"
                let fileURL = library.fileURL(for: item)
                let name = item.name
                let res: PosterBoardWriter.InstallResult = await withCheckedContinuation { cont in
                    DispatchQueue.global(qos: .userInitiated).async {
                        cont.resume(returning: PosterBoardWriter.install(tendiesURL: fileURL, name: name) { _ in })
                    }
                }
                if res.ok {
                    _ = PosterBoardWriter.openPosterBoard()
                    applyState = "Готово: обои записаны. Перезагрузите iPhone и выберите их в редакторе экрана блокировки (Collections)."
                    appState.showBanner(.success("Обои записаны"))
                } else {
                    applyState = res.message
                    appState.showBanner(.error("Не удалось записать"))
                }
            } catch {
                applyState = "Ошибка загрузки: \(error.localizedDescription)"
            }
            applyingNow = false
        }
    }
}
