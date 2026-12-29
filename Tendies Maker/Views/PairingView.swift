//
//  PairingView.swift
//  Tendies Maker
//
//  Pairing-файл: импорт, разбор, проверка и подсказки, где его взять.
//

import SwiftUI
import UniformTypeIdentifiers

struct PairingView: View {
    @EnvironmentObject var appState: AppState
    @EnvironmentObject var pairing: PairingStore

    @State private var showImporter = false
    @State private var selected: PairingRecord?
    @State private var errorMessage: String?
    @State private var showError = false

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                ScreenTitle(title: "Pairing",
                            subtitle: "Файл сопряжения устройства: импорт, проверка, хранение",
                            systemImage: "cable.connector")

                introCard

                if !pairing.records.isEmpty {
                    VStack(alignment: .leading, spacing: 10) {
                        SectionHeader(title: "Мои pairing-файлы",
                                      subtitle: "\(pairing.records.count) шт. — нажмите, чтобы открыть")
                        ForEach(pairing.records) { record in
                            Button {
                                selected = record
                            } label: {
                                PairingRow(record: record)
                            }
                            .buttonStyle(.plain)
                            .contextMenu {
                                Button(role: .destructive) {
                                    pairing.delete(record)
                                } label: {
                                    Label("Удалить", systemImage: "trash")
                                }
                            }
                        }
                    }
                }

                GuideCard(
                    title: "Как получить pairing-файл",
                    subtitle: "Один раз — потом инструменты работают без компьютера",
                    icon: "questionmark.circle.fill",
                    tint: Palette.cyan,
                    steps: [
                        "На Mac или ПК запустите jitterbugpair (или idevice_pair / iloader): подключите iPhone кабелем и нажмите «Доверять».",
                        "Рядом с программой появится файл с именем вида <UDID>.mobiledevicepairing — это и есть pairing-файл.",
                        "Импортируйте его сюда кнопкой «Импортировать pairing-файл»: приложение проверит сертификаты, приватные ключи и UDID.",
                        "Если сменить код-пароль или сбросить устройство, старый файл перестаёт работать — создайте новый и импортируйте снова."
                    ],
                    linkTitle: "Гайд StikDebug по pairing-файлу",
                    linkURL: "https://github.com/StikDebug/StikDebug-Guide/blob/main/pairing_file.md"
                )

                GuideCard(
                    title: "Зачем он нужен",
                    subtitle: "SideStore, StikDebug, AirCard и другие инструменты",
                    icon: "wrench.and.screwdriver.fill",
                    tint: Palette.pink,
                    steps: [
                        "SideStore и AltStore используют pairing-файл, чтобы обновлять приложения и ставить их по Wi-Fi без компьютера.",
                        "StikDebug — для JIT и отладки; AirCard-iOS на iOS 18–26 принимает pairing-файл для доступа к системным данным.",
                        "Некоторые инструменты на iOS 27 умеют спариваться прямо на устройстве — тогда файл не нужен.",
                        "В этом приложении pairing-файл хранится только у вас в документах: Documents → Pairing."
                    ],
                    linkTitle: "SideStore: Pairing File",
                    linkURL: "https://docs.sidestore.io/docs/advanced/pairing-file"
                )

                GlassCard {
                    VStack(alignment: .leading, spacing: 10) {
                        SectionHeader(title: "Полезные ссылки")
                        LinkRow(title: "jitterbugpair (osy/Jitterbug)", url: "https://github.com/osy/Jitterbug")
                        LinkRow(title: "idevice_pair", url: "https://github.com/doronz88/ida-scripts")
                        LinkRow(title: "iloader", url: "https://github.com/nab138/iloader")
                        LinkRow(title: "AirCard: гайд по pairing", url: "https://cardart.cc/guide/aircard-ios")
                    }
                }
            }
            .padding(20)
            .padding(.bottom, 24)
        }
        .background(Color(.systemGroupedBackground).ignoresSafeArea())
        .fileImporter(isPresented: $showImporter,
                      allowedContentTypes: [.item],
                      allowsMultipleSelection: false) { result in
            handleImport(result)
        }
        .sheet(item: $selected) { record in
            PairingDetailView(record: record)
        }
        .alert("Ошибка", isPresented: $showError) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(errorMessage ?? "")
        }
    }

    private var introCard: some View {
        GlassCard {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 12) {
                    IconTile(systemName: "key.horizontal.fill", tint: Palette.accent, size: 44)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Pairing-файл")
                            .font(.subheadline.weight(.semibold))
                        Text("Запись сопряжения iPhone с компьютером: сертификаты и ключи для pair-verify")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                Button {
                    showImporter = true
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "square.and.arrow.down.on.square.fill")
                        Text("Импортировать pairing-файл").fontWeight(.semibold)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 14)
                    .background(Palette.accent, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                    .foregroundStyle(.white)
                }
                .buttonStyle(.plain)
                Text("Поддерживаются файлы .mobiledevicepairing, .plist и любые plist-файлы с ключами DeviceCertificate / HostCertificate / HostPrivateKey / RootCertificate / RootPrivateKey.")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private func handleImport(_ result: Result<[URL], Error>) {
        switch result {
        case .success(let urls):
            guard let url = urls.first else { return }
            do {
                let record = try pairing.importFile(at: url)
                appState.showBanner(record.isValid
                                    ? .success("Pairing-файл проверен и сохранён")
                                    : .error("Файл сохранён, но проверка нашла проблемы"))
            } catch {
                errorMessage = "Не удалось импортировать файл: \(error.localizedDescription)"
                showError = true
            }
        case .failure(let error):
            errorMessage = error.localizedDescription
            showError = true
        }
    }
}

struct PairingRow: View {
    let record: PairingRecord

    private var passed: Int { record.checks.filter { $0.ok }.count }

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            IconTile(systemName: record.isValid ? "key.horizontal.fill" : "key.horizontal",
                     tint: record.isValid ? Palette.green : Palette.amber, size: 42)
            VStack(alignment: .leading, spacing: 4) {
                Text(record.originalName)
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(1)
                if let udid = record.udid {
                    Text("UDID: \(udid)")
                        .font(.caption.monospaced())
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                HStack(spacing: 6) {
                    Badge(text: record.isValid ? "Валиден" : "Есть замечания",
                          tint: record.isValid ? Palette.green : Palette.amber,
                          icon: record.isValid ? "checkmark.seal.fill" : "exclamationmark.triangle.fill")
                    Badge(text: "\(passed)/\(record.checks.count) проверок", tint: Palette.cyan)
                    Badge(text: formatBytes(record.fileSize), tint: Color.gray)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(14)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).strokeBorder(.white.opacity(0.08), lineWidth: 1))
        .contentShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
    }
}

struct PairingDetailView: View {
    @EnvironmentObject var appState: AppState
    @EnvironmentObject var pairing: PairingStore
    @Environment(\.dismiss) private var dismiss

    let record: PairingRecord
    @State private var confirmDelete = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    GlassCard {
                        HStack(alignment: .top, spacing: 14) {
                            IconTile(systemName: record.isValid ? "key.horizontal.fill" : "key.horizontal",
                                     tint: record.isValid ? Palette.green : Palette.amber, size: 50)
                            VStack(alignment: .leading, spacing: 5) {
                                Text(record.originalName)
                                    .font(.headline)
                                    .lineLimit(2)
                                HStack(spacing: 6) {
                                    Badge(text: record.isValid ? "Валиден" : "Есть замечания",
                                          tint: record.isValid ? Palette.green : Palette.amber,
                                          icon: record.isValid ? "checkmark.seal.fill" : "exclamationmark.triangle.fill")
                                    Badge(text: formatBytes(record.fileSize), tint: Color.gray)
                                }
                                Text("Импортирован \(record.importedAt.formatted(date: .abbreviated, time: .shortened))")
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }

                    if let udid = record.udid {
                        GlassCard {
                            VStack(alignment: .leading, spacing: 8) {
                                SectionHeader(title: "UDID")
                                Text(udid)
                                    .font(.footnote.monospaced())
                                    .textSelection(.enabled)
                            }
                        }
                    }

                    if let summary = record.certSummary, !summary.isEmpty {
                        GlassCard {
                            VStack(alignment: .leading, spacing: 8) {
                                SectionHeader(title: "Сертификат устройства")
                                Text(summary)
                                    .font(.footnote.monospaced())
                                    .textSelection(.enabled)
                            }
                        }
                    }

                    GlassCard {
                        VStack(alignment: .leading, spacing: 12) {
                            SectionHeader(title: "Проверки", subtitle: "\(record.checks.filter { $0.ok }.count) из \(record.checks.count) пройдено")
                            ForEach(Array(record.checks.enumerated()), id: \.offset) { _, check in
                                HStack(alignment: .top, spacing: 10) {
                                    Image(systemName: check.ok ? "checkmark.circle.fill" : "xmark.octagon.fill")
                                        .foregroundStyle(check.ok ? Palette.green : Palette.red)
                                        .font(.footnote)
                                    VStack(alignment: .leading, spacing: 1) {
                                        Text(check.title).font(.footnote.weight(.semibold))
                                        Text(check.detail).font(.caption2).foregroundStyle(.secondary)
                                    }
                                }
                            }
                        }
                    }

                    if !record.extraKeys.isEmpty {
                        GlassCard {
                            VStack(alignment: .leading, spacing: 8) {
                                SectionHeader(title: "Дополнительные ключи", subtitle: "\(record.extraKeys.count) шт.")
                                Text(record.extraKeys.joined(separator: " · "))
                                    .font(.caption.monospaced())
                                    .foregroundStyle(.secondary)
                                    .textSelection(.enabled)
                            }
                        }
                    }

                    VStack(spacing: 10) {
                        ShareLink(item: pairing.fileURL(for: record)) {
                            HStack(spacing: 8) {
                                Image(systemName: "square.and.arrow.up")
                                Text("Поделиться файлом").fontWeight(.semibold)
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 14)
                            .background(Palette.accent, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                            .foregroundStyle(.white)
                        }

                        Button(role: .destructive) {
                            confirmDelete = true
                        } label: {
                            Label("Удалить pairing-файл", systemImage: "trash")
                                .font(.footnote.weight(.semibold))
                        }
                        .padding(.top, 4)
                    }
                }
                .padding(20)
                .padding(.bottom, 20)
            }
            .background(Color(.systemGroupedBackground).ignoresSafeArea())
            .navigationTitle("Pairing-файл")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Готово") { dismiss() }
                        .fontWeight(.semibold)
                }
            }
            .confirmationDialog("Удалить pairing-файл «\(record.originalName)»?", isPresented: $confirmDelete, titleVisibility: .visible) {
                Button("Удалить", role: .destructive) {
                    pairing.delete(record)
                    dismiss()
                }
                Button("Отмена", role: .cancel) {}
            } message: {
                Text("Копия файла на устройстве будет удалена.")
            }
        }
    }
}

struct LinkRow: View {
    let title: String
    let url: String

    var body: some View {
        if let urlValue = URL(string: url) {
            Link(destination: urlValue) {
                HStack(spacing: 8) {
                    Image(systemName: "link").foregroundStyle(Palette.accent)
                    Text(title).font(.footnote.weight(.semibold)).multilineTextAlignment(.leading)
                    Spacer(minLength: 0)
                    Image(systemName: "arrow.up.right").font(.caption).foregroundStyle(.secondary)
                }
            }
        }
    }
}
