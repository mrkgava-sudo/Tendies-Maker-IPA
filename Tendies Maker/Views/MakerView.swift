//
//  MakerView.swift
//  Tendies Maker
//
//  Главный экран: видео → .tendies → превью → библиотека.
//

import SwiftUI
import PhotosUI
import AVFoundation
import UIKit
import CoreTransferable
import UniformTypeIdentifiers

struct PickedMovie: Transferable {
    let url: URL

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(contentType: .movie) { movie in
            SentTransferredFile(movie.url)
        } importing: { received in
            let ext = received.file.pathExtension.isEmpty ? "mov" : received.file.pathExtension
            let dest = FileManager.default.temporaryDirectory
                .appendingPathComponent("picked-\(UUID().uuidString).\(ext)")
            try? FileManager.default.removeItem(at: dest)
            try FileManager.default.copyItem(at: received.file, to: dest)
            return PickedMovie(url: dest)
        }
    }
}

struct ResolutionPreset: Identifiable, Hashable {
    let id: String
    let title: String
    let width: Int
    let height: Int
    let scale: Int
    let deviceClass: String
}

struct MakerView: View {
    @EnvironmentObject var appState: AppState
    @EnvironmentObject var library: TendieLibrary

    @State private var pickerItem: PhotosPickerItem?
    @State private var showFileImporter = false
    @State private var videoURL: URL?
    @State private var videoTitle: String = ""
    @State private var videoInfo: VideoInfo?
    @State private var previewImage: UIImage?
    @State private var loadingVideo = false

    @State private var name: String = "MyTendie"
    @State private var nameEdited = false
    @State private var aspect: TendieAspectMode = .cover
    @State private var presetID: String = "device"
    @State private var customWidth: String = "1179"
    @State private var customHeight: String = "2556"
    @State private var fps: Double = 24
    @State private var maxFrames: Int = 240
    @State private var quality: Double = 0.6
    @State private var loop = true
    @State private var transition: TendieTransition = .zoom

    @State private var isBuilding = false
    @State private var buildProgress: Double = 0
    @State private var buildPhase: String = ""

    @State private var resultItem: SavedTendie?
    @State private var detailItem: SavedTendie?
    @State private var showResult = false
    @State private var errorMessage: String?
    @State private var showError = false

    private let fpsOptions: [Double] = [12, 15, 24, 30]
    private let frameOptions: [Int] = [120, 240, 400]

    // MARK: Presets

    private var presets: [ResolutionPreset] {
        let deviceTitle = DeviceInfo.deviceClass == "ipad" ? "Этот iPad" : "Этот iPhone"
        return [
            ResolutionPreset(id: "device", title: "\(deviceTitle) — \(DeviceInfo.pixelWidth)×\(DeviceInfo.pixelHeight)",
                             width: DeviceInfo.pixelWidth, height: DeviceInfo.pixelHeight,
                             scale: DeviceInfo.scale, deviceClass: DeviceInfo.deviceClass),
            ResolutionPreset(id: "pm15", title: "1290×2796 — iPhone 15 Pro Max", width: 1290, height: 2796, scale: 3, deviceClass: "iphone"),
            ResolutionPreset(id: "pro1617", title: "1206×2622 — iPhone 16/17", width: 1206, height: 2622, scale: 3, deviceClass: "iphone"),
            ResolutionPreset(id: "pro14", title: "1179×2556 — iPhone 14/15/16 Pro", width: 1179, height: 2556, scale: 3, deviceClass: "iphone"),
            ResolutionPreset(id: "promax17", title: "1320×2868 — iPhone 16/17 Pro Max", width: 1320, height: 2868, scale: 3, deviceClass: "iphone"),
            ResolutionPreset(id: "ipad11", title: "2064×2752 — iPad Pro 11″", width: 2064, height: 2752, scale: 2, deviceClass: "ipad"),
            ResolutionPreset(id: "custom", title: "Своё разрешение…", width: 1179, height: 2556, scale: 3, deviceClass: "iphone")
        ]
    }

    private var effectiveResolution: (width: Int, height: Int, scale: Int, deviceClass: String) {
        if aspect == .native, let info = videoInfo {
            return (info.pixelWidth, info.pixelHeight, 3, DeviceInfo.deviceClass)
        }
        if presetID == "custom" {
            let w = max(64, Int(customWidth) ?? 1179)
            let h = max(64, Int(customHeight) ?? 2556)
            return (w, h, 3, "iphone")
        }
        if let preset = presets.first(where: { $0.id == presetID }) {
            return (preset.width, preset.height, preset.scale, preset.deviceClass)
        }
        return (DeviceInfo.pixelWidth, DeviceInfo.pixelHeight, DeviceInfo.scale, DeviceInfo.deviceClass)
    }

    private var estimatedFrames: Int {
        guard let info = videoInfo else { return 0 }
        return TendieBuilder.frameCount(duration: info.duration, targetFPS: fps, maxFrames: maxFrames)
    }

    private var estimatedSizeBytes: Int64 {
        let res = effectiveResolution
        let pixels = Double(res.width) * Double(res.height)
        let perFrame = pixels * 0.00008 * (0.5 + quality)
        return Int64(perFrame * Double(estimatedFrames))
    }

    // MARK: Body

    var body: some View {
        ZStack {
            ScrollView {
                VStack(spacing: 18) {
                    ScreenTitle(title: "Tendies Maker",
                                subtitle: "Видео → живые обои .tendies для экрана блокировки",
                                systemImage: "wand.and.stars")

                    previewCard
                    sourceCard
                    settingsCard
                    buildButton
                    librarySection
                }
                .padding(20)
                .padding(.bottom, 28)
            }
            .background(Color(.systemGroupedBackground).ignoresSafeArea())

            if isBuilding {
                buildingOverlay
            }
        }
        .fileImporter(isPresented: $showFileImporter,
                      allowedContentTypes: [.movie, .video, .mpeg4Movie, .quickTimeMovie],
                      allowsMultipleSelection: false) { result in
            handleFileImport(result)
        }
        .onChange(of: pickerItem) { _, newValue in
            guard let newValue else { return }
            Task { await loadFromPicker(newValue) }
        }
        .sheet(isPresented: $showResult) {
            if let item = resultItem {
                TendieDetailView(item: item, videoURL: videoURL, previewImage: previewImage)
            }
        }
        .sheet(item: $detailItem) { item in
            TendieDetailView(item: item)
        }
        .alert("Ошибка", isPresented: $showError) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(errorMessage ?? "")
        }
    }

    // MARK: Preview

    private var previewCard: some View {
        GlassCard(padding: 14) {
            VStack(spacing: 12) {
                LockScreenMock(image: previewImage, videoURL: videoURL)
                    .aspectRatio(0.462, contentMode: .fit)
                    .frame(maxWidth: 232)
                    .frame(maxWidth: .infinity)
                if let info = videoInfo {
                    HStack(spacing: 6) {
                        Badge(text: formatDuration(info.duration), tint: Palette.accent, icon: "clock")
                        Badge(text: "\(info.pixelWidth)×\(info.pixelHeight)", tint: Palette.cyan, icon: "rectangle.dashed")
                        Badge(text: "\(Int(info.fps.rounded())) к/с", tint: Palette.green, icon: "speedometer")
                    }
                }
            }
        }
    }

    // MARK: Source

    private var sourceCard: some View {
        GlassCard {
            VStack(alignment: .leading, spacing: 12) {
                SectionHeader(title: "Видео",
                              subtitle: videoURL == nil ? "Выберите ролик из Фото или Файлов" : "Источник выбран")
                if loadingVideo {
                    HStack(spacing: 10) {
                        ProgressView()
                        Text("Загружаем видео…").font(.footnote).foregroundStyle(.secondary)
                    }
                }
                HStack(spacing: 10) {
                    PhotosPicker(selection: $pickerItem, matching: .videos, photoLibrary: .shared()) {
                        sourceButtonLabel(icon: "photo.on.rectangle.angled", title: "Из Фото", tint: Palette.accent)
                    }
                    Button {
                        showFileImporter = true
                    } label: {
                        sourceButtonLabel(icon: "folder.fill", title: "Из Файлов", tint: Palette.cyan)
                    }
                    .buttonStyle(.plain)
                }
                if videoURL != nil {
                    HStack(spacing: 10) {
                        Image(systemName: "film.fill").foregroundStyle(Palette.accent)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(videoTitle.isEmpty ? "Видео" : videoTitle)
                                .font(.footnote.weight(.semibold))
                                .lineLimit(1)
                            if let info = videoInfo {
                                Text("\(formatDuration(info.duration)) · \(info.pixelWidth)×\(info.pixelHeight) · \(Int(info.fps.rounded())) к/с")
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                        }
                        Spacer(minLength: 0)
                        Image(systemName: "checkmark.circle.fill").foregroundStyle(Palette.green)
                    }
                    .padding(10)
                    .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
            }
        }
    }

    private func sourceButtonLabel(icon: String, title: String, tint: Color) -> some View {
        HStack(spacing: 8) {
            Image(systemName: icon)
            Text(title).fontWeight(.semibold)
        }
        .font(.subheadline)
        .frame(maxWidth: .infinity)
        .padding(.vertical, 13)
        .background(tint.opacity(0.15), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .foregroundStyle(tint)
    }

    // MARK: Settings

    private var settingsCard: some View {
        GlassCard {
            VStack(alignment: .leading, spacing: 16) {
                SectionHeader(title: "Настройки обоев")

                VStack(alignment: .leading, spacing: 6) {
                    Text("Название").font(.caption).foregroundStyle(.secondary)
                    TextField("MyTendie", text: $name)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .padding(12)
                        .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                        .onChange(of: name) { _, _ in nameEdited = true }
                }

                VStack(alignment: .leading, spacing: 8) {
                    Text("Кадрирование").font(.caption).foregroundStyle(.secondary)
                    OptionSelector(options: TendieAspectMode.allCases, title: { $0.title }, selection: $aspect)
                    Text(aspect.detail).font(.caption2).foregroundStyle(.secondary)
                }

                VStack(alignment: .leading, spacing: 8) {
                    Text("Разрешение").font(.caption).foregroundStyle(.secondary)
                    Menu {
                        ForEach(presets) { preset in
                            Button {
                                presetID = preset.id
                            } label: {
                                if presetID == preset.id {
                                    Label(preset.title, systemImage: "checkmark")
                                } else {
                                    Text(preset.title)
                                }
                            }
                        }
                    } label: {
                        HStack {
                            Image(systemName: "rectangle.dashed").foregroundStyle(Palette.cyan)
                            Text(selectedPresetTitle).font(.subheadline.weight(.semibold)).lineLimit(1)
                            Spacer()
                            Image(systemName: "chevron.up.chevron.down").font(.caption).foregroundStyle(.secondary)
                        }
                        .padding(12)
                        .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    }

                    if presetID == "custom" {
                        HStack(spacing: 10) {
                            TextField("Ширина", text: $customWidth)
                                .keyboardType(.numberPad)
                                .padding(10)
                                .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                            Text("×").foregroundStyle(.secondary)
                            TextField("Высота", text: $customHeight)
                                .keyboardType(.numberPad)
                                .padding(10)
                                .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                        }
                    }
                    if aspect == .native {
                        Text("Для режима «Оригинал» размер берётся из видео: \(effectiveResolution.width)×\(effectiveResolution.height).")
                            .font(.caption2).foregroundStyle(.secondary)
                    }
                }

                VStack(alignment: .leading, spacing: 8) {
                    Text("Кадров в секунду").font(.caption).foregroundStyle(.secondary)
                    OptionSelector(options: fpsOptions, title: { String(Int($0)) }, selection: $fps)
                }

                VStack(alignment: .leading, spacing: 8) {
                    Text("Лимит кадров (PosterBoard принимает до 400)").font(.caption).foregroundStyle(.secondary)
                    OptionSelector(options: frameOptions, title: { "\($0)" }, selection: $maxFrames)
                }

                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Text("Качество JPEG").font(.caption).foregroundStyle(.secondary)
                        Spacer()
                        Text("\(Int(quality * 100))%").font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                    }
                    Slider(value: $quality, in: 0.3...0.9, step: 0.05)
                        .tint(Palette.accent)
                }

                Toggle(isOn: $loop) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Зациклить").font(.subheadline)
                        Text("Анимация будет повторяться бесконечно").font(.caption2).foregroundStyle(.secondary)
                    }
                }
                .tint(Palette.accent)

                VStack(alignment: .leading, spacing: 8) {
                    Text("Переход Lock → Дом").font(.caption).foregroundStyle(.secondary)
                    OptionSelector(options: TendieTransition.allCases, title: { $0.title }, selection: $transition)
                    Text(transition.detail).font(.caption2).foregroundStyle(.secondary)
                }

                if videoInfo != nil {
                    HStack(spacing: 8) {
                        Image(systemName: "info.circle.fill").foregroundStyle(Palette.cyan)
                        Text("Получится \(estimatedFrames) кадров · примерно \(formatBytes(estimatedSizeBytes)) · \(effectiveResolution.width)×\(effectiveResolution.height)")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
        }
    }

    private var selectedPresetTitle: String {
        if aspect == .native, let info = videoInfo {
            return "Из видео — \(info.pixelWidth)×\(info.pixelHeight)"
        }
        return presets.first(where: { $0.id == presetID })?.title ?? "Разрешение"
    }

    // MARK: Build

    private var buildButton: some View {
        Button {
            buildTendie()
        } label: {
            HStack(spacing: 10) {
                Image(systemName: "sparkles")
                Text(videoURL == nil ? "Сначала выберите видео" : "Создать .tendies")
                    .fontWeight(.bold)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 16)
            .background(videoURL == nil ? AnyShapeStyle(Color.primary.opacity(0.10)) : AnyShapeStyle(Palette.accent),
                        in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            .foregroundStyle(videoURL == nil ? Color.secondary : Color.white)
        }
        .buttonStyle(.plain)
        .disabled(videoURL == nil || isBuilding)
    }

    private var buildingOverlay: some View {
        ZStack {
            Color.black.opacity(0.35).ignoresSafeArea()
            VStack(spacing: 14) {
                ProgressView(value: min(max(buildProgress, 0), 1))
                    .tint(Palette.accent)
                    .frame(width: 220)
                Text(buildPhase.isEmpty ? "Собираем…" : buildPhase)
                    .font(.subheadline.weight(.semibold))
                    .multilineTextAlignment(.center)
                Text("\(Int(buildProgress * 100))%")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
            .padding(24)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 24, style: .continuous).strokeBorder(.white.opacity(0.1), lineWidth: 1))
        }
    }

    // MARK: Library

    @ViewBuilder
    private var librarySection: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionHeader(title: "Моя библиотека",
                          subtitle: library.items.isEmpty ? nil : "\(library.items.count) шт. — нажмите, чтобы открыть")
            if library.items.isEmpty {
                GlassCard {
                    HStack(spacing: 12) {
                        IconTile(systemName: "tray", tint: Palette.cyan, size: 38)
                        Text("Пока пусто. Созданные, скачанные и импортированные .tendies появятся здесь.")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                }
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 12) {
                        ForEach(library.items) { item in
                            Button {
                                detailItem = item
                            } label: {
                                SavedTendieCard(item: item, preview: library.previewImage(for: item))
                            }
                            .buttonStyle(.plain)
                            .contextMenu {
                                Button(role: .destructive) {
                                    library.delete(item)
                                } label: {
                                    Label("Удалить", systemImage: "trash")
                                }
                            }
                        }
                    }
                    .padding(.vertical, 2)
                }
            }
        }
    }

    // MARK: Actions

    private func buildTendie() {
        guard let videoURL else { return }
        let res = effectiveResolution
        var options = TendieBuildOptions()
        options.name = name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "MyTendie" : name
        options.pixelWidth = res.width
        options.pixelHeight = res.height
        options.scale = res.scale
        options.targetFPS = fps
        options.maxFrames = maxFrames
        options.aspect = aspect
        options.quality = quality
        options.loop = loop
        options.transition = transition
        options.deviceClass = res.deviceClass

        isBuilding = true
        buildProgress = 0
        buildPhase = "Подготовка…"

        let preview = previewImage
        Task {
            do {
                let built = try await TendieBuilder.build(videoURL: videoURL, options: options) { progress, phase in
                    Task { @MainActor in
                        buildProgress = progress
                        buildPhase = phase
                    }
                }
                let item = try library.addBuilt(built, preview: preview)
                await MainActor.run {
                    isBuilding = false
                    resultItem = item
                    showResult = true
                }
            } catch {
                await MainActor.run {
                    isBuilding = false
                    errorMessage = error.localizedDescription
                    showError = true
                }
            }
        }
    }

    private func loadFromPicker(_ item: PhotosPickerItem) async {
        await MainActor.run {
            loadingVideo = true
        }
        defer {
            Task { @MainActor in loadingVideo = false }
        }
        do {
            if let movie = try await item.loadTransferable(type: PickedMovie.self) {
                await applyVideo(url: movie.url, title: "Видео из Фото")
            }
        } catch {
            await MainActor.run {
                errorMessage = "Не удалось загрузить видео из Фото: \(error.localizedDescription)"
                showError = true
            }
        }
    }

    private func handleFileImport(_ result: Result<[URL], Error>) {
        switch result {
        case .success(let urls):
            guard let url = urls.first else { return }
            let didStart = url.startAccessingSecurityScopedResource()
            defer { if didStart { url.stopAccessingSecurityScopedResource() } }
            do {
                let ext = url.pathExtension.isEmpty ? "mov" : url.pathExtension
                let dest = FileManager.default.temporaryDirectory
                    .appendingPathComponent("import-\(UUID().uuidString).\(ext)")
                try? FileManager.default.removeItem(at: dest)
                try FileManager.default.copyItem(at: url, to: dest)
                let title = url.deletingPathExtension().lastPathComponent
                Task { await applyVideo(url: dest, title: title) }
            } catch {
                errorMessage = error.localizedDescription
                showError = true
            }
        case .failure(let error):
            errorMessage = error.localizedDescription
            showError = true
        }
    }

    @MainActor
    private func applyVideo(url: URL, title: String) async {
        loadingVideo = true
        defer { loadingVideo = false }
        do {
            let info = try await TendieBuilder.inspectVideo(url: url)
            videoURL = url
            videoTitle = title
            videoInfo = info
            previewImage = await extractPreview(url: url, duration: info.duration)
            if !nameEdited || name.isEmpty {
                name = TendieBuilder.sanitize(title)
            }
            // Разумно ограничить число кадров для длинных видео.
            if info.duration * fps > Double(maxFrames) && maxFrames < 400 {
                // оставляем лимит пользователю, только предупреждаем в оценке
            }
        } catch {
            errorMessage = "Видео не подошло: \(error.localizedDescription)"
            showError = true
        }
    }

    private func extractPreview(url: URL, duration: Double) async -> UIImage? {
        let asset = AVURLAsset(url: url)
        let generator = AVAssetImageGenerator(asset: asset)
        generator.appliesPreferredTrackTransform = true
        let time = CMTime(seconds: min(max(duration * 0.15, 0.1), max(duration - 0.1, 0.1)), preferredTimescale: 600)
        if let result = try? await generator.image(at: time) {
            return UIImage(cgImage: result.image)
        }
        return nil
    }
}

// MARK: - Small components

struct OptionSelector<T: Hashable>: View {
    let options: [T]
    let title: (T) -> String
    @Binding var selection: T

    var body: some View {
        HStack(spacing: 6) {
            ForEach(options, id: \.self) { option in
                Button {
                    withAnimation(.snappy(duration: 0.2)) {
                        selection = option
                    }
                } label: {
                    Text(title(option))
                        .font(.footnote.weight(.semibold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 9)
                        .background(selection == option ? Palette.accent : Color.primary.opacity(0.06),
                                    in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                        .foregroundStyle(selection == option ? Color.white : Color.primary)
                }
                .buttonStyle(.plain)
            }
        }
    }
}

struct SavedTendieCard: View {
    let item: SavedTendie
    let preview: UIImage?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ZStack {
                if let preview {
                    Image(uiImage: preview)
                        .resizable()
                        .scaledToFill()
                } else {
                    Color.black.opacity(0.25)
                    Image(systemName: "photo")
                        .font(.title2)
                        .foregroundStyle(.white.opacity(0.45))
                }
            }
            .frame(width: 132, height: 232)
            .clipped()
            .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
            .overlay(alignment: .topTrailing) {
                Badge(text: item.source.title, tint: Palette.accent)
                    .padding(6)
            }
            .overlay(
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .strokeBorder(Color.white.opacity(0.10), lineWidth: 1)
            )
            Text(item.name)
                .font(.footnote.weight(.semibold))
                .lineLimit(1)
                .foregroundStyle(.primary)
            Text("\(item.frameCount) кадров · \(formatBytes(item.sizeBytes))")
                .font(.caption2)
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
        .frame(width: 132, alignment: .leading)
    }
}

func formatDuration(_ seconds: Double) -> String {
    guard seconds.isFinite, seconds > 0 else { return "0:00" }
    let total = Int(seconds.rounded())
    let m = total / 60
    let s = total % 60
    return String(format: "%d:%02d", m, s)
}
