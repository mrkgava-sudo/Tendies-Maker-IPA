//
//  TendieDetailView.swift
//  Tendies Maker
//
//  Карточка готового .tendies: превью, характеристики, «Поделиться» и «Применить».
//  Применение — через hotd0g прямо на устройстве (PosterBoardWriter).
//

import SwiftUI
import UIKit

// MARK: - Карточка-инструкция

struct GuideCard: View {
    let title: String
    var subtitle: String? = nil
    var icon: String = "list.number"
    var tint: Color = Palette.accent
    let steps: [String]
    var linkTitle: String? = nil
    var linkURL: String? = nil

    var body: some View {
        GlassCard {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 12) {
                    IconTile(systemName: icon, tint: tint, size: 38)
                    SectionHeader(title: title, subtitle: subtitle)
                }
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(Array(steps.enumerated()), id: \.offset) { index, step in
                        HStack(alignment: .top, spacing: 10) {
                            Text("\(index + 1)")
                                .font(.caption.weight(.bold))
                                .frame(width: 20, height: 20)
                                .background(tint.opacity(0.18), in: Circle())
                                .foregroundStyle(tint)
                            Text(step)
                                .font(.subheadline)
                                .foregroundStyle(.primary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
                if let linkTitle, let linkURL, let url = URL(string: linkURL) {
                    Link(destination: url) {
                        HStack(spacing: 6) {
                            Image(systemName: "link")
                            Text(linkTitle)
                            Spacer()
                            Image(systemName: "arrow.up.right")
                        }
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(tint)
                    }
                }
            }
        }
    }
}

// MARK: - Детали .tendies

struct TendieDetailView: View {
    @EnvironmentObject var appState: AppState
    @EnvironmentObject var library: TendieLibrary
    @Environment(\.dismiss) private var dismiss

    let item: SavedTendie
    var videoURL: URL? = nil
    var previewImage: UIImage? = nil

    @State private var confirmDelete = false

    private var image: UIImage? {
        previewImage ?? library.previewImage(for: item)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 18) {
                    LockScreenMock(image: image, videoURL: videoURL)
                        .aspectRatio(0.462, contentMode: .fit)
                        .frame(maxWidth: 240)
                        .frame(maxWidth: .infinity)
                        .padding(.top, 6)

                    VStack(spacing: 6) {
                        Text(item.name)
                            .font(.system(size: 22, weight: .bold, design: .rounded))
                            .multilineTextAlignment(.center)
                        HStack(spacing: 8) {
                            Badge(text: item.source.title, tint: Palette.accent, icon: "square.and.arrow.down")
                            if let screen = item.screenClass {
                                Badge(text: screen, tint: Palette.cyan, icon: "rectangle.dashed")
                            }
                        }
                    }

                    HStack(spacing: 10) {
                        StatTile(value: item.frameCount > 0 ? "\(item.frameCount)" : "—", label: "кадров", icon: "film.stack", tint: Palette.accent)
                        StatTile(value: item.fps > 0 ? String(format: "%.1f", item.fps) : "—", label: "кадров/с", icon: "speedometer", tint: Palette.cyan)
                        StatTile(value: formatBytes(item.sizeBytes), label: "размер", icon: "internaldrive", tint: Palette.green)
                    }

                    if !item.issues.isEmpty {
                        GlassCard {
                            VStack(alignment: .leading, spacing: 8) {
                                SectionHeader(title: "Замечания инспектора")
                                ForEach(item.issues, id: \.self) { issue in
                                    HStack(alignment: .top, spacing: 8) {
                                        Image(systemName: "exclamationmark.triangle.fill")
                                            .font(.caption)
                                            .foregroundStyle(Palette.amber)
                                        Text(issue).font(.footnote)
                                    }
                                }
                            }
                        }
                    }

                    VStack(spacing: 10) {
                        Button {
                            appState.applyTendie = item
                        } label: {
                            HStack(spacing: 8) {
                                Image(systemName: "wand.and.rays")
                                Text("Применить на iPhone")
                                    .fontWeight(.semibold)
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 15)
                            .background(Palette.accent, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                            .foregroundStyle(.white)
                        }
                        .buttonStyle(.plain)

                        ShareLink(item: library.fileURL(for: item)) {
                            HStack(spacing: 8) {
                                Image(systemName: "square.and.arrow.up")
                                Text("Поделиться / сохранить в Файлы")
                                    .fontWeight(.semibold)
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 14)
                            .background(Color.primary.opacity(0.07), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                            .foregroundStyle(.primary)
                        }
                    }

                    Button(role: .destructive) {
                        confirmDelete = true
                    } label: {
                        Label("Удалить из библиотеки", systemImage: "trash")
                            .font(.footnote.weight(.semibold))
                    }
                    .padding(.top, 4)
                }
                .padding(20)
            }
            .background(Color(.systemGroupedBackground).ignoresSafeArea())
            .navigationTitle("Готовые обои")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Готово") { dismiss() }
                        .fontWeight(.semibold)
                }
            }
            .confirmationDialog("Удалить «\(item.name)» из библиотеки?", isPresented: $confirmDelete, titleVisibility: .visible) {
                Button("Удалить", role: .destructive) {
                    library.delete(item)
                    dismiss()
                }
                Button("Отмена", role: .cancel) {}
            } message: {
                Text("Сам файл .tendies и превью будут удалены с устройства.")
            }
        }
    }
}

// MARK: - Как применить

final class ApplyLogBox: @unchecked Sendable {
    private let lock = NSLock()
    private var lines: [String] = []

    func add(_ line: String) {
        lock.lock()
        lines.append(line)
        lock.unlock()
    }

    func snapshot() -> [String] {
        lock.lock()
        defer { lock.unlock() }
        return lines
    }
}

struct ApplySheet: View {
    @EnvironmentObject var appState: AppState
    @EnvironmentObject var library: TendieLibrary
    @EnvironmentObject var pairing: PairingStore
    @Environment(\.dismiss) private var dismiss

    let tendie: SavedTendie

    @State private var isApplying = false
    @State private var log: [String] = []
    @State private var result: PosterBoardWriter.InstallResult?
    @State private var lastInstall: PosterBoardWriter.LastInstall?

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    GlassCard {
                        HStack(spacing: 12) {
                            IconTile(systemName: "shippingbox.fill", tint: Palette.accent, size: 44)
                            VStack(alignment: .leading, spacing: 3) {
                                Text(tendie.name)
                                    .font(.headline)
                                    .lineLimit(1)
                                Text("\(formatBytes(tendie.sizeBytes)) · .tendies")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer(minLength: 0)
                        }
                    }

                    applyNowCard

                    GuideCard(
                        title: "Запасной способ: Nugget на компьютере",
                        subtitle: "iOS 17.0 – 26.x, нужен USB-кабель",
                        icon: "desktopcomputer",
                        tint: Palette.cyan,
                        steps: [
                            "Сохраните .tendies через «Поделиться» → «Сохранить в Файлы» (или возьмите файл из Files → Tendies Maker → Tendies).",
                            "Подключите iPhone к компьютеру и откройте Nugget (nuggetios.xyz).",
                            "PosterBoard → Import .tendies → выберите файл → Apply Changes.",
                            "Перезагрузите устройство и выберите обои в редакторе экрана блокировки (Collections)."
                        ],
                        linkTitle: "Скачать Nugget и гайд",
                        linkURL: "https://nuggetios.xyz/guides/getting-started"
                    )

                    GuideCard(
                        title: "Запасной способ: приложения на iPhone",
                        subtitle: "AirCard-iOS, TendiesWallpaper IPA, Samae",
                        icon: "iphone",
                        tint: Palette.pink,
                        steps: [
                            "Установите один из инструментов (AirCard-iOS, TendiesWallpaper IPA, Samae) — они тоже пишут .tendies в PosterBoard.",
                            "На iOS 18–26 некоторым из них нужен pairing-файл: импортируйте его во вкладке «Pairing» (или спарьте телефон на iOS 27+).",
                            "Откройте .tendies в приложении-инструменте (или импортируйте файл из Files → Tendies Maker).",
                            "Нажмите Apply / Write и выберите обои в редакторе."
                        ],
                        linkTitle: "TendiesWallpaper IPA",
                        linkURL: "https://tendieswallpaper.com/application/tendieswallpaper-ipa"
                    )

                    GlassCard {
                        VStack(alignment: .leading, spacing: 8) {
                            SectionHeader(title: "Перед применением")
                            InfoRow(icon: "externaldrive.badge.timemachine", title: "Сделайте резервную копию iPhone",
                                    value: "Изменения PosterBoard обратимы, но восстановление из копии — самый надёжный путь назад.",
                                    tint: Palette.amber)
                            InfoRow(icon: "checkmark.seal", title: "Pairing-файлов в хранилище: \(pairing.records.count)",
                                    value: pairing.records.isEmpty ? "На iOS 27+ спарьте телефон во вкладке «Pairing» за минуту без компьютера." : "Файлы готовы к использованию инструментами на устройстве.",
                                    tint: Palette.cyan)
                        }
                    }
                }
                .padding(20)
                .padding(.bottom, 20)
            }
            .background(Color(.systemGroupedBackground).ignoresSafeArea())
            .navigationTitle("Применить .tendies")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Готово") { dismiss() }
                        .fontWeight(.semibold)
                }
            }
            .onAppear { lastInstall = PosterBoardWriter.lastInstall }
        }
    }

    private var applyNowCard: some View {
        GlassCard {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 12) {
                    IconTile(systemName: "wand.and.rays", tint: Palette.accent, size: 40)
                    SectionHeader(title: "Применить сейчас",
                                  subtitle: "Запись в PosterBoard через hotd0g · iOS 15–27.3 · без компьютера")
                }
                Text("Приложение использует песочницу-побег hotd0g: находит контейнер PosterBoard на этом iPhone и копирует туда дескрипторы .tendies. Ничего не отправляется в сеть, старая установка запоминается для отката.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)

                Button {
                    apply()
                } label: {
                    HStack(spacing: 8) {
                        if isApplying {
                            ProgressView().tint(.white)
                        } else {
                            Image(systemName: "bolt.fill")
                        }
                        Text(isApplying ? "Применяем…" : "Применить на этом iPhone")
                            .fontWeight(.semibold)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 14)
                    .background(Palette.accent, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                    .foregroundStyle(.white)
                }
                .buttonStyle(.plain)
                .disabled(isApplying)

                if !log.isEmpty {
                    VStack(alignment: .leading, spacing: 4) {
                        ForEach(Array(log.enumerated()), id: \.offset) { _, line in
                            HStack(alignment: .top, spacing: 6) {
                                Text("›").foregroundStyle(Palette.cyan)
                                Text(line)
                                    .font(.caption.monospaced())
                                    .foregroundStyle(.secondary)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                    }
                    .padding(10)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                }

                if let result {
                    HStack(alignment: .top, spacing: 8) {
                        Image(systemName: result.ok ? "checkmark.seal.fill" : "exclamationmark.triangle.fill")
                            .foregroundStyle(result.ok ? Palette.green : Palette.amber)
                        Text(result.message)
                            .font(.footnote)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }

                if let last = lastInstall, !isApplying {
                    Button(role: .destructive) {
                        undo()
                    } label: {
                        Label("Отменить последнюю установку («\(last.name)»)", systemImage: "arrow.uturn.backward")
                            .font(.footnote.weight(.semibold))
                    }
                }
            }
        }
    }

    private func apply() {
        let fileURL = library.fileURL(for: tendie)
        let name = tendie.name
        isApplying = true
        log = []
        result = nil
        let box = ApplyLogBox()
        Task {
            let refresher = Task { @MainActor in
                while !Task.isCancelled {
                    log = box.snapshot()
                    try? await Task.sleep(nanoseconds: 150_000_000)
                }
            }
            let res: PosterBoardWriter.InstallResult = await withCheckedContinuation { cont in
                DispatchQueue.global(qos: .userInitiated).async {
                    let r = PosterBoardWriter.install(tendiesURL: fileURL, name: name) { line in
                        box.add(line)
                    }
                    cont.resume(returning: r)
                }
            }
            refresher.cancel()
            log = box.snapshot()
            result = res
            lastInstall = PosterBoardWriter.lastInstall
            isApplying = false
            appState.showBanner(res.ok ? .success("Обои установлены") : .error("Не удалось применить"))
        }
    }

    private func undo() {
        isApplying = true
        result = nil
        Task {
            let res: PosterBoardWriter.InstallResult = await withCheckedContinuation { cont in
                DispatchQueue.global(qos: .userInitiated).async {
                    cont.resume(returning: PosterBoardWriter.undoLastInstall())
                }
            }
            result = res
            lastInstall = PosterBoardWriter.lastInstall
            isApplying = false
            appState.showBanner(res.ok ? .success("Установка отменена") : .error("Не удалось отменить"))
        }
    }
}

// MARK: - Форматирование

func formatBytes(_ bytes: Int64) -> String {
    let formatter = ByteCountFormatter()
    formatter.allowedUnits = [.useKB, .useMB, .useGB]
    formatter.countStyle = .file
    return formatter.string(fromByteCount: bytes)
}
