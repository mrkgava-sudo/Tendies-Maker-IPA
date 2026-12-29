//
//  ToolsView.swift
//  Tendies Maker
//
//  Вкладка «Ещё»: устройство, инспектор .tendies, гайды и ссылки.
//

import SwiftUI
import UIKit
import UniformTypeIdentifiers

enum ToolSheet: String, Identifiable {
    case inspector
    case guides
    case links
    case scan

    var id: String { rawValue }
}

struct ToolsView: View {
    @EnvironmentObject var appState: AppState
    @EnvironmentObject var library: TendieLibrary

    @State private var activeSheet: ToolSheet?

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                ScreenTitle(title: "Ещё",
                            subtitle: "Устройство, инспектор, гайды и ссылки",
                            systemImage: "square.grid.2x2.fill")

                deviceCard

                GlassCard {
                    VStack(alignment: .leading, spacing: 10) {
                        SectionHeader(title: "Инструменты")
                        toolButton(icon: "doc.text.magnifyingglass", tint: Palette.accent,
                                   title: "Инспектор .tendies",
                                   subtitle: "Разобрать архив: дескрипторы, кадры, ошибки") {
                            activeSheet = .inspector
                        }
                        toolButton(icon: "book.fill", tint: Palette.cyan,
                                   title: "Как применить .tendies",
                                   subtitle: "Nugget, AirCard, TendiesWallpaper — по шагам") {
                            activeSheet = .guides
                        }
                        toolButton(icon: "link", tint: Palette.pink,
                                   title: "Полезные ссылки",
                                   subtitle: "Инструменты, сообщества, базы уязвимостей") {
                            activeSheet = .links
                        }
                    }
                }

                GlassCard {
                    VStack(alignment: .leading, spacing: 10) {
                        SectionHeader(title: "Библиотека")
                        InfoRow(icon: "folder.fill", title: "Файлы .tendies лежат в «Файлы» → Tendies Maker → Tendies",
                                value: "Включён общий доступ к документам: папку видно в приложении «Файлы» и с компьютера.",
                                tint: Palette.green)
                        InfoRow(icon: "tray.full.fill", title: "Сохранено: \(library.items.count) шт.",
                                value: "Общий объём: \(formatBytes(library.items.reduce(0) { $0 + $1.sizeBytes }))",
                                tint: Palette.accent)
                    }
                }

                GlassCard {
                    VStack(alignment: .leading, spacing: 10) {
                        SectionHeader(title: "О приложении")
                        InfoRow(icon: "wand.and.stars", title: "Tendies Maker", value: "Версия 1.0 (1)", tint: Palette.accent)
                        InfoRow(icon: "exclamationmark.bubble.fill", title: "Важно",
                                value: "Изменение системных файлов (PosterBoard, обои) вы делаете на свой страх и риск: делайте резервную копию iPhone. Приложение не связано с Apple, Nugget или TendiesWallpaper.",
                                tint: Palette.amber)
                        InfoRow(icon: "bolt.shield.fill", title: "Данные",
                                value: "Всё хранится на устройстве. В интернет уходят только запросы каталогов галереи и загрузка выбранных вами .tendies.",
                                tint: Palette.cyan)
                    }
                }
            }
            .padding(20)
            .padding(.bottom, 24)
        }
        .background(Color(.systemGroupedBackground).ignoresSafeArea())
        .sheet(item: $activeSheet) { sheet in
            switch sheet {
            case .inspector: InspectorView()
            case .guides: GuidesView()
            case .links: LinksView()
            case .scan: DeviceScanView()
            }
        }
    }

    private var deviceCard: some View {
        GlassCard {
            VStack(alignment: .leading, spacing: 12) {
                SectionHeader(title: "Это устройство")
                HStack(spacing: 10) {
                    StatTile(value: DeviceInfo.modelName, label: "модель", icon: "iphone.gen3", tint: Palette.accent)
                    StatTile(value: "iOS \(DeviceInfo.systemVersion)", label: "версия ОС", icon: "gear", tint: Palette.cyan)
                }
                HStack(spacing: 10) {
                    StatTile(value: "\(DeviceInfo.pixelWidth)×\(DeviceInfo.pixelHeight)", label: "экран, пиксели", icon: "rectangle.dashed", tint: Palette.green)
                    StatTile(value: "\(DeviceInfo.scale)x", label: "масштаб (\(DeviceInfo.machineIdentifier))", icon: "plus.magnifyingglass", tint: Palette.pink)
                }
                Button {
                    activeSheet = .scan
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "ladybug.fill")
                        Text("Какие уязвимости касаются этого iPhone")
                            .fontWeight(.semibold)
                        Spacer(minLength: 0)
                        Image(systemName: "chevron.right").font(.caption)
                    }
                    .font(.footnote)
                    .padding(12)
                    .background(Palette.accent.opacity(0.14), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .foregroundStyle(Palette.accent)
                }
                .buttonStyle(.plain)
            }
        }
    }

    private func toolButton(icon: String, tint: Color, title: String, subtitle: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 12) {
                IconTile(systemName: icon, tint: tint, size: 40)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.subheadline.weight(.semibold)).foregroundStyle(.primary)
                    Text(subtitle).font(.caption).foregroundStyle(.secondary).lineLimit(2).multilineTextAlignment(.leading)
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.right").font(.caption).foregroundStyle(.secondary)
            }
            .padding(10)
            .background(Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Инспектор

struct InspectorView: View {
    @EnvironmentObject var appState: AppState
    @EnvironmentObject var library: TendieLibrary
    @Environment(\.dismiss) private var dismiss

    @State private var showImporter = false
    @State private var inspection: TendieInspection?
    @State private var errorMessage: String?
    @State private var showError = false
    @State private var added = false
    @State private var isWorking = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    GlassCard {
                        VStack(alignment: .leading, spacing: 10) {
                            SectionHeader(title: "Инспектор .tendies",
                                          subtitle: "Проверит структуру архива перед установкой")
                            Button {
                                showImporter = true
                            } label: {
                                HStack(spacing: 8) {
                                    Image(systemName: "doc.badge.plus")
                                    Text("Выбрать .tendies").fontWeight(.semibold)
                                }
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 14)
                                .background(Palette.accent, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                                .foregroundStyle(.white)
                            }
                            .buttonStyle(.plain)
                        }
                    }

                    if let inspection {
                        verdictCard(inspection)
                        if !inspection.issues.isEmpty { issuesCard(inspection) }
                        infoCard(inspection)
                        entriesCard(inspection)

                        VStack(spacing: 10) {
                            Button {
                                addToLibrary(inspection)
                            } label: {
                                HStack(spacing: 8) {
                                    if isWorking { ProgressView().tint(.white) }
                                    Image(systemName: added ? "checkmark.circle.fill" : "plus.circle.fill")
                                    Text(added ? "Добавлено в библиотеку" : "Добавить в библиотеку")
                                        .fontWeight(.semibold)
                                }
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 14)
                                .background(added ? Palette.green : Palette.accent, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                                .foregroundStyle(.white)
                            }
                            .buttonStyle(.plain)
                            .disabled(added || isWorking)

                            ShareLink(item: inspection.url) {
                                HStack(spacing: 8) {
                                    Image(systemName: "square.and.arrow.up")
                                    Text("Поделиться файлом").fontWeight(.semibold)
                                }
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 14)
                                .background(Color.primary.opacity(0.07), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                                .foregroundStyle(.primary)
                            }
                        }
                    }
                }
                .padding(20)
                .padding(.bottom, 24)
            }
            .background(Color(.systemGroupedBackground).ignoresSafeArea())
            .navigationTitle("Инспектор")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Готово") { dismiss() }.fontWeight(.semibold)
                }
            }
            .fileImporter(isPresented: $showImporter, allowedContentTypes: [.item], allowsMultipleSelection: false) { result in
                handleImport(result)
            }
            .alert("Ошибка", isPresented: $showError) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(errorMessage ?? "")
            }
        }
    }

    private func verdictCard(_ inspection: TendieInspection) -> some View {
        GlassCard {
            HStack(alignment: .top, spacing: 12) {
                IconTile(systemName: inspection.isValid ? "checkmark.seal.fill" : "exclamationmark.triangle.fill",
                         tint: inspection.isValid ? Palette.green : Palette.amber, size: 46)
                VStack(alignment: .leading, spacing: 4) {
                    Text(inspection.isValid ? "Похоже на рабочие .tendies" : "Есть сомнительные места")
                        .font(.headline)
                    Text("\(inspection.displayName) · \(formatBytes(inspection.fileSize))")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    HStack(spacing: 6) {
                        Badge(text: inspection.kind == "descriptors" ? "descriptors" : inspection.kind,
                              tint: Palette.cyan, icon: "folder.fill")
                        Badge(text: "\(inspection.camlCount) CAML", tint: Palette.accent, icon: "film.stack")
                        Badge(text: "\(inspection.assetCount) ассетов", tint: Palette.pink, icon: "photo.fill")
                    }
                }
            }
        }
    }

    private func issuesCard(_ inspection: TendieInspection) -> some View {
        GlassCard {
            VStack(alignment: .leading, spacing: 10) {
                SectionHeader(title: "Замечания", subtitle: "\(inspection.issues.count) шт.")
                ForEach(inspection.issues, id: \.self) { issue in
                    HStack(alignment: .top, spacing: 8) {
                        Image(systemName: "exclamationmark.triangle.fill").font(.caption).foregroundStyle(Palette.amber)
                        Text(issue).font(.footnote).fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
        }
    }

    private func infoCard(_ inspection: TendieInspection) -> some View {
        GlassCard {
            VStack(alignment: .leading, spacing: 10) {
                SectionHeader(title: "Паспорт обоев")
                InfoRow(icon: "textformat", title: "Имя", value: inspection.wallpaperName ?? "—", tint: Palette.accent)
                InfoRow(icon: "number", title: "Идентификатор", value: inspection.wallpaperIdentifier ?? "—", tint: Palette.cyan)
                InfoRow(icon: "rectangle.dashed", title: "Класс экрана", value: inspection.screenClass ?? "—", tint: Palette.green)
                InfoRow(icon: "wand.and.rays", title: "Тип", value: inspection.wallpaperType ?? "—", tint: Palette.pink)
                InfoRow(icon: "film.stack", title: "Кадров в CAML", value: "\(inspection.frameCount)", tint: Palette.accent)
                InfoRow(icon: "shippingbox", title: "Бандлы", value: inspection.bundleNames.isEmpty ? "—" : inspection.bundleNames.joined(separator: ", "), tint: Color.gray)
                InfoRow(icon: "internaldrive", title: "Распакованный размер", value: formatBytes(Int64(inspection.totalUncompressed)), tint: Color.gray)
            }
        }
    }

    private func entriesCard(_ inspection: TendieInspection) -> some View {
        GlassCard {
            VStack(alignment: .leading, spacing: 8) {
                SectionHeader(title: "Содержимое архива", subtitle: "\(inspection.entries.count) записей")
                ForEach(inspection.entries.prefix(80)) { entry in
                    HStack(spacing: 8) {
                        Image(systemName: entry.isDirectory ? "folder" : "doc")
                            .font(.caption2)
                            .foregroundStyle(entry.isDirectory ? Palette.cyan : Color.secondary)
                        Text(entry.path)
                            .font(.caption2.monospaced())
                            .lineLimit(1)
                            .truncationMode(.middle)
                        Spacer(minLength: 6)
                        if !entry.isDirectory {
                            Text(formatBytes(Int64(entry.uncompressedSize)))
                                .font(.caption2.monospacedDigit())
                                .foregroundStyle(.secondary)
                        }
                    }
                }
                if inspection.entries.count > 80 {
                    Text("…и ещё \(inspection.entries.count - 80) записей")
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                }
            }
        }
    }

    private func handleImport(_ result: Result<[URL], Error>) {
        switch result {
        case .success(let urls):
            guard let url = urls.first else { return }
            let didStart = url.startAccessingSecurityScopedResource()
            Task {
                defer { if didStart { url.stopAccessingSecurityScopedResource() } }
                do {
                    let copy = FileManager.default.temporaryDirectory.appendingPathComponent("inspect-\(UUID().uuidString).tendies")
                    try? FileManager.default.removeItem(at: copy)
                    try FileManager.default.copyItem(at: url, to: copy)
                    let result = try await TendieInspector.inspect(url: copy)
                    await MainActor.run {
                        inspection = result
                        added = false
                    }
                } catch {
                    await MainActor.run {
                        errorMessage = "Не удалось разобрать файл: \(error.localizedDescription)"
                        showError = true
                    }
                }
            }
        case .failure(let error):
            errorMessage = error.localizedDescription
            showError = true
        }
    }

    private func addToLibrary(_ inspection: TendieInspection) {
        isWorking = true
        Task {
            defer { Task { @MainActor in isWorking = false } }
            do {
                let preview = inspection.firstFrameData.flatMap { UIImage(data: $0) }
                _ = try await library.addFile(at: inspection.url, name: inspection.wallpaperName,
                                              source: .imported, originURL: nil, preview: preview)
                await MainActor.run {
                    added = true
                    appState.showBanner(.success("Добавлено в библиотеку"))
                }
            } catch {
                await MainActor.run {
                    errorMessage = error.localizedDescription
                    showError = true
                }
            }
        }
    }
}

// MARK: - Гайды

struct GuidesView: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    GuideCard(
                        title: "Что такое .tendies",
                        icon: "info.circle.fill",
                        tint: Palette.accent,
                        steps: [
                            "Это ZIP-архив с папкой descriptors/<UUID>/ — описанием обоев PosterBoard (системы живых обоев iOS 16+).",
                            "Внутри: Wallpaper.plist, CAML-бандлы .ca с main.caml и кадры в assets/.",
                            "Такие обои появляются в редакторе экрана блокировки (Collections) как обычные системные.",
                            "Это не jailbreak: файлы пишутся в контейнер PosterBoard через restore-эксплойт или песочницу-побег."
                        ]
                    )
                    GuideCard(
                        title: "Nugget (компьютер + USB)",
                        subtitle: "iOS 17.0 – 26.x",
                        icon: "desktopcomputer",
                        tint: Palette.cyan,
                        steps: [
                            "Скачайте Nugget с nuggetios.xyz и подключите iPhone кабелем, нажмите «Доверять».",
                            "PosterBoard → Import .tendies → выберите файл → Apply Changes.",
                            "Перезагрузите устройство, откройте редактор экрана блокировки — обои в Collections.",
                            "На iOS 27 сообщество советует сначала сделать резервную копию: возможна потеря данных."
                        ],
                        linkTitle: "Nugget: getting started",
                        linkURL: "https://nuggetios.xyz/guides/getting-started"
                    )
                    GuideCard(
                        title: "TendiesWallpaper IPA / AirCard-iOS",
                        subtitle: "Прямо на iPhone, без компьютера",
                        icon: "iphone",
                        tint: Palette.pink,
                        steps: [
                            "Скачайте IPA инструмента и подпишите его (SideStore, AltStore, ESign, Feather).",
                            "На iOS 17–18 запись часто работает напрямую; на iOS 26+ может понадобиться App Group или pairing-файл.",
                            "Импортируйте .tendies (из «Файлов» → Tendies Maker → Tendies) и нажмите Apply / Write.",
                            "Выберите обои в редакторе экрана блокировки."
                        ],
                        linkTitle: "TendiesWallpaper IPA",
                        linkURL: "https://tendieswallpaper.com/application/tendieswallpaper-ipa"
                    )
                    GuideCard(
                        title: "Подписать IPA (для установки приложений)",
                        icon: "signature",
                        tint: Palette.green,
                        steps: [
                            "Бесплатный Apple ID: AltStore или SideStore (подпись на 7 дней, автообновление по Wi-Fi).",
                            "Сертификат (.p12): ESign, Feather, Sideloadly — подпись на срок сертификата.",
                            "TrollStore (iOS 14.0–16.6.1, 17.0): постоянная подпись без сертификата.",
                            "После установки доверьтесь профилю: Настройки → Основные → VPN и управление устройством."
                        ]
                    )
                    GuideCard(
                        title: "Безопасность",
                        icon: "lock.shield.fill",
                        tint: Palette.amber,
                        steps: [
                            "Сделайте резервную копию iPhone (iCloud или компьютер) перед изменением системных файлов.",
                            "Не устанавливайте сайдлоад-приложения из непроверенных источников: свежие побеги из песочницы (hotd0g, worse_query) позволяют читать данные других приложений.",
                            "Держите пароли в Keychain («Пароли»), а не в заметках и не скриншотами в «Фото».",
                            "Обновляйте iOS: Apple закрывает уязвимости вроде hotd0g с задержкой."
                        ]
                    )
                }
                .padding(20)
                .padding(.bottom, 24)
            }
            .background(Color(.systemGroupedBackground).ignoresSafeArea())
            .navigationTitle("Гайды")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Готово") { dismiss() }.fontWeight(.semibold)
                }
            }
        }
    }
}

// MARK: - Ссылки

struct LinksView: View {
    @Environment(\.dismiss) private var dismiss

    private let groups: [(title: String, icon: String, tint: Color, links: [(String, String)])] = [
        ("Обои .tendies", "photo.stack", Palette.accent, [
            ("TendiesWallpaper — витрина и гайды", "https://tendieswallpaper.com"),
            ("TendiesWallpaper — IPA", "https://tendieswallpaper.com/application/tendieswallpaper-ipa"),
            ("Nugget — сайт и гайды", "https://nuggetios.xyz/guides/getting-started"),
            ("Tendie Maker (mikevillarroel)", "https://github.com/mikevillarroel/tendiemaker"),
            ("tendies-builder — формат .tendies", "https://github.com/DdRusher/tendies-builder"),
            ("mp4To.Tendies", "https://github.com/22amiibo/mp4To.Tendies")
        ]),
        ("Инструменты на устройстве", "iphone", Palette.pink, [
            ("AirCard-iOS", "https://github.com/Mak5er/AirCard-iOS"),
            ("WQ Files (hotd0g / worse_query)", "https://github.com/kolbicz/WQFiles"),
            ("StikDebug", "https://stikdebug.xyz"),
            ("SideStore", "https://sidestore.io"),
            ("TrollStore", "https://github.com/opa334/TrollStore"),
            ("iloader", "https://github.com/nab138/iloader")
        ]),
        ("Уязвимости и безопасность", "ladybug.fill", Palette.red, [
            ("Lostfnm/hotd0g", "https://github.com/lostfnm/hotd0g"),
            ("forcequitOS/worse_query", "https://github.com/forcequitOS/worse_query"),
            ("felix-pb/kfd", "https://github.com/felix-pb/kfd"),
            ("Google Threat Intelligence: Coruna", "https://cloud.google.com/blog/topics/threat-intelligence/coruna-powerful-ios-exploit-kit"),
            ("Google Threat Intelligence: DarkSword", "https://cloud.google.com/blog/topics/threat-intelligence/darksword-ios-exploit-chain"),
            ("Apple: Security releases", "https://support.apple.com/en-us/100100")
        ]),
        ("Pairing", "cable.connector", Palette.cyan, [
            ("StikDebug: pairing-файл", "https://github.com/StikDebug/StikDebug-Guide/blob/main/pairing_file.md"),
            ("SideStore: Pairing File", "https://docs.sidestore.io/docs/advanced/pairing-file"),
            ("Jitterbug / jitterbugpair", "https://github.com/osy/Jitterbug")
        ])
    ]

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    ForEach(groups, id: \.title) { group in
                        GlassCard {
                            VStack(alignment: .leading, spacing: 12) {
                                HStack(spacing: 10) {
                                    IconTile(systemName: group.icon, tint: group.tint, size: 36)
                                    Text(group.title).font(.headline)
                                }
                                ForEach(Array(group.links.enumerated()), id: \.offset) { _, link in
                                    LinkRow(title: link.0, url: link.1)
                                }
                            }
                        }
                    }
                }
                .padding(20)
                .padding(.bottom, 24)
            }
            .background(Color(.systemGroupedBackground).ignoresSafeArea())
            .navigationTitle("Ссылки")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Готово") { dismiss() }.fontWeight(.semibold)
                }
            }
        }
    }
}
