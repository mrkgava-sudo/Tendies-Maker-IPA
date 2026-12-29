//
//  TendieDetailView.swift
//  Tendies Maker
//
//  Карточка готового .tendies и простое окно «Применить».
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
            VStack(alignment: .leading, spacing: 10) {
                SectionHeader(title: title, subtitle: subtitle)
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(Array(steps.enumerated()), id: \.offset) { index, step in
                        HStack(alignment: .top, spacing: 8) {
                            Text("\(index + 1).")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(tint)
                            Text(step)
                                .font(.footnote)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
                if let linkTitle, let linkURL, let url = URL(string: linkURL) {
                    Link(destination: url) {
                        HStack(spacing: 6) {
                            Text(linkTitle)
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
                VStack(spacing: 16) {
                    LockScreenMock(image: image, videoURL: videoURL)
                        .aspectRatio(0.462, contentMode: .fit)
                        .frame(maxWidth: 220)
                        .frame(maxWidth: .infinity)

                    VStack(spacing: 4) {
                        Text(item.name)
                            .font(.headline)
                            .multilineTextAlignment(.center)
                        Text("\(item.frameCount) кадров · \(formatBytes(item.sizeBytes)) · \(item.source.title)")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }

                    VStack(spacing: 10) {
                        Button {
                            appState.applyTendie = item
                        } label: {
                            Text("Применить")
                                .fontWeight(.semibold)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 14)
                                .background(Palette.accent, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                                .foregroundStyle(.white)
                        }
                        .buttonStyle(.plain)

                        ShareLink(item: library.fileURL(for: item)) {
                            Text("Поделиться / сохранить")
                                .fontWeight(.medium)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 13)
                                .background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                                .foregroundStyle(.primary)
                        }
                    }

                    Button(role: .destructive) {
                        confirmDelete = true
                    } label: {
                        Text("Удалить из библиотеки").font(.footnote)
                    }
                }
                .padding(16)
            }
            .background(Color(.systemGroupedBackground).ignoresSafeArea())
            .navigationTitle("Обои")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Готово") { dismiss() }
                }
            }
            .confirmationDialog("Удалить «\(item.name)»?", isPresented: $confirmDelete, titleVisibility: .visible) {
                Button("Удалить", role: .destructive) {
                    library.delete(item)
                    dismiss()
                }
                Button("Отмена", role: .cancel) {}
            }
        }
    }
}

// MARK: - Применение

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
    @Environment(\.dismiss) private var dismiss

    let tendie: SavedTendie

    @State private var isApplying = false
    @State private var log: [String] = []
    @State private var result: PosterBoardWriter.InstallResult?
    @State private var lastInstall: PosterBoardWriter.LastInstall?
    @State private var openNote: String?
    @State private var crashText: String?
    @State private var lastAttempt: [String] = []

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(tendie.name).font(.headline).lineLimit(1)
                        Text("\(formatBytes(tendie.sizeBytes)) · .tendies")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }

                    if let crashText {
                        VStack(alignment: .leading, spacing: 4) {
                            HStack {
                                Text("Прошлый запуск завершился падением")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(Palette.amber)
                                Spacer()
                                Button("Скрыть") {
                                    ApplyLog.clearCrashLog()
                                    self.crashText = nil
                                }
                                .font(.caption2)
                            }
                            Text(crashText)
                                .font(.caption2.monospaced())
                                .foregroundStyle(.secondary)
                                .textSelection(.enabled)
                        }
                        .padding(10)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    } else if !lastAttempt.isEmpty {
                        VStack(alignment: .leading, spacing: 4) {
                            HStack {
                                Text("Журнал прошлой попытки")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(Palette.amber)
                                Spacer()
                                Button("Скрыть") {
                                    ApplyLog.clear()
                                    lastAttempt = []
                                }
                                .font(.caption2)
                            }
                            ForEach(Array(lastAttempt.enumerated()), id: \.offset) { _, line in
                                Text(line)
                                    .font(.caption2.monospaced())
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .padding(10)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    }

                    Button {
                        let opened = PosterBoardWriter.openPosterBoard()
                        openNote = opened ? "ПостерБорд открыт. Обои появятся в редакторе экрана блокировки, раздел Collections — если вы их уже записали." : "Не получилось открыть ПостерБорд — откройте приложение вручную с домашнего экрана."
                    } label: {
                        Text("Открыть ПостерБорд")
                            .fontWeight(.semibold)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 14)
                            .background(Palette.accent, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                            .foregroundStyle(.white)
                    }
                    .buttonStyle(.plain)

                    if let openNote {
                        Text(openNote).font(.caption).foregroundStyle(.secondary)
                    }

                    Button {
                        apply()
                    } label: {
                        HStack(spacing: 8) {
                            if isApplying { ProgressView().tint(.primary) }
                            Text(isApplying ? "Записываем…" : "Записать обои в ПостерБорд")
                                .fontWeight(.semibold)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 14)
                        .background(Color.primary.opacity(0.07), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                        .foregroundStyle(.primary)
                    }
                    .buttonStyle(.plain)
                    .disabled(isApplying)

                    if !log.isEmpty {
                        VStack(alignment: .leading, spacing: 2) {
                            ForEach(Array(log.enumerated()), id: \.offset) { _, line in
                                Text(line).font(.caption2.monospaced()).foregroundStyle(.secondary)
                            }
                        }
                    }

                    if let result {
                        Text(result.message)
                            .font(.footnote)
                            .foregroundStyle(result.ok ? Palette.green : Palette.amber)
                            .fixedSize(horizontal: false, vertical: true)
                    }

                    if result?.ok == true || (lastInstall != nil && !isApplying) {
                        if let last = lastInstall, !isApplying {
                            Button(role: .destructive) {
                                undo()
                            } label: {
                                Text("Отменить установку «\(last.name)»").font(.footnote)
                            }
                        }
                        Text("После записи откройте ПостерБорд и закройте его из списка приложений — перезагрузка не нужна. Затем выберите обои в редакторе экрана блокировки (Collections).")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }

                    Divider()

                    Text("Если hotd0g не сработал: сохраните .tendies кнопкой «Поделиться» и примените через Nugget на компьютере или через AirCard / TendiesWallpaper.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)

                    Text("Если приложение вылетит — журнал останется в «Файлы» → «На iPhone» → Tendies Maker (apply.log и crash.log).")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)

                    ShareLink(item: library.fileURL(for: tendie)) {
                        Text("Поделиться .tendies")
                            .font(.footnote.weight(.medium))
                            .foregroundStyle(Palette.accent)
                    }
                }
                .padding(16)
            }
            .background(Color(.systemGroupedBackground).ignoresSafeArea())
            .navigationTitle("Применить")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Готово") { dismiss() }
                }
            }
            .onAppear {
                lastInstall = PosterBoardWriter.lastInstall
                crashText = ApplyLog.crashLogText
                lastAttempt = crashText == nil ? ApplyLog.interruptedAttemptLines : []
            }
        }
    }

    private func apply() {
        let fileURL = library.fileURL(for: tendie)
        let name = tendie.name
        isApplying = true
        log = []
        result = nil
        lastAttempt = []
        let box = ApplyLogBox()
        Task { @MainActor in
            let refresher = Task { @MainActor in
                while !Task.isCancelled {
                    log = box.snapshot()
                    try? await Task.sleep(nanoseconds: 150_000_000)
                }
            }
            // Побеги и поиск контейнера бывают долгими (обход inode) — уводим с главного потока,
            // чтобы окно не замирало.
            let res: PosterBoardWriter.InstallResult = await withCheckedContinuation { cont in
                DispatchQueue.global(qos: .userInitiated).async {
                    cont.resume(returning: PosterBoardWriter.install(tendiesURL: fileURL, name: name) { line in
                        box.add(line)
                    })
                }
            }
            refresher.cancel()
            log = box.snapshot()
            result = res
            lastInstall = PosterBoardWriter.lastInstall
            if res.ok {
                ApplyLog.clearCrashLog()
                crashText = nil
            }
            isApplying = false
        }
    }

    private func undo() {
        isApplying = true
        result = nil
        Task { @MainActor in
            let res: PosterBoardWriter.InstallResult = await withCheckedContinuation { cont in
                DispatchQueue.global(qos: .userInitiated).async {
                    cont.resume(returning: PosterBoardWriter.undoLastInstall())
                }
            }
            result = res
            lastInstall = PosterBoardWriter.lastInstall
            isApplying = false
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
