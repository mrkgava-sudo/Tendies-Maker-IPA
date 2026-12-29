//
//  TendieDetailView.swift
//  Tendies Maker
//
//  Карточка готового .tendies: превью, характеристики, «Поделиться» и «Применить».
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
                        ShareLink(item: library.fileURL(for: item)) {
                            HStack(spacing: 8) {
                                Image(systemName: "square.and.arrow.up")
                                Text("Поделиться / сохранить в Файлы")
                                    .fontWeight(.semibold)
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 14)
                            .background(Palette.accent, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                            .foregroundStyle(.white)
                        }

                        Button {
                            appState.applyTendie = item
                        } label: {
                            HStack(spacing: 8) {
                                Image(systemName: "wand.and.rays")
                                Text("Как применить")
                                    .fontWeight(.semibold)
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 14)
                            .background(Color.primary.opacity(0.07), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                            .foregroundStyle(.primary)
                        }
                        .buttonStyle(.plain)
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

struct ApplySheet: View {
    @EnvironmentObject var appState: AppState
    @EnvironmentObject var library: TendieLibrary
    @EnvironmentObject var pairing: PairingStore
    @Environment(\.dismiss) private var dismiss

    let tendie: SavedTendie

    @State private var isWriting = false
    @State private var writeResult: PosterBoardWriter.WriteResult?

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

                    GuideCard(
                        title: "Способ 1. Nugget на компьютере",
                        subtitle: "Работает на iOS 17.0 – 26.x, нужен USB-кабель",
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
                        title: "Способ 2. Прямо на iPhone",
                        subtitle: "AirCard-iOS, TendiesWallpaper IPA, Samae и другие",
                        icon: "iphone",
                        tint: Palette.pink,
                        steps: [
                            "Установите один из инструментов (AirCard-iOS, TendiesWallpaper IPA, Samae) — они пишут .tendies прямо в PosterBoard.",
                            "На iOS 18–26 некоторым из них нужен pairing-файл: импортируйте его во вкладке «Pairing».",
                            "Откройте .tendies в приложении-инструменте (или импортируйте файл из Files → Tendies Maker).",
                            "Нажмите Apply / Write, при необходимости сделайте respring и выберите обои в редакторе."
                        ],
                        linkTitle: "TendiesWallpaper IPA",
                        linkURL: "https://tendieswallpaper.com/application/tendieswallpaper-ipa"
                    )

                    GlassCard {
                        VStack(alignment: .leading, spacing: 10) {
                            HStack(spacing: 12) {
                                IconTile(systemName: "bolt.fill", tint: Palette.amber, size: 38)
                                SectionHeader(title: "Способ 3. Прямая запись в PosterBoard",
                                              subtitle: "Экспериментально: сработает, только если приложению доступны чужие контейнеры")
                            }
                            Text("Приложение попробует найти контейнер PosterBoard и скопировать туда дескрипторы .tendies. В обычной песочнице доступ к чужим контейнерам закрыт — тогда используйте способы 1 или 2.")
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                            Button {
                                isWriting = true
                                Task {
                                    let url = library.fileURL(for: tendie)
                                    let result = await Task.detached(priority: .userInitiated) {
                                        PosterBoardWriter.attemptInstall(tendiesURL: url)
                                    }.value
                                    await MainActor.run {
                                        writeResult = result
                                        isWriting = false
                                    }
                                }
                            } label: {
                                HStack(spacing: 8) {
                                    if isWriting { ProgressView().tint(.white) }
                                    Text(isWriting ? "Пишем…" : "Попробовать записать")
                                        .fontWeight(.semibold)
                                }
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 12)
                                .background(Palette.amber.opacity(0.9), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                                .foregroundStyle(.black)
                            }
                            .buttonStyle(.plain)
                            .disabled(isWriting)

                            if let writeResult {
                                HStack(alignment: .top, spacing: 8) {
                                    Image(systemName: writeResult.ok ? "checkmark.circle.fill" : "info.circle.fill")
                                        .foregroundStyle(writeResult.ok ? Palette.green : Palette.amber)
                                    Text(writeResult.message)
                                        .font(.footnote)
                                        .fixedSize(horizontal: false, vertical: true)
                                }
                            }
                        }
                    }

                    GlassCard {
                        VStack(alignment: .leading, spacing: 8) {
                            SectionHeader(title: "Перед применением")
                            InfoRow(icon: "externaldrive.badge.timemachine", title: "Сделайте резервную копию iPhone",
                                    value: "Изменения PosterBoard обратимы, но восстановление из копии — самый надёжный путь назад.",
                                    tint: Palette.amber)
                            InfoRow(icon: "checkmark.seal", title: "Pairing-файлов в хранилище: \(pairing.records.count)",
                                    value: pairing.records.isEmpty ? "Некоторым инструментам на iOS 18–26 он нужен — импортируйте его во вкладке «Pairing»." : "Файлы готовы к использованию инструментами на устройстве.",
                                    tint: Palette.cyan)
                        }
                    }
                }
                .padding(20)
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
