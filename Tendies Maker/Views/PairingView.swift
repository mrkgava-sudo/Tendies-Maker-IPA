//
//  PairingView.swift
//  Tendies Maker
//
//  Pairing: самопейринг на iOS 27+ (RPPairing-хост, как в SideInstaller),
//  Loopback для WireGuard, импорт и проверка pairing-файлов.
//

import SwiftUI
import UIKit
import UniformTypeIdentifiers

struct PairingView: View {
    @EnvironmentObject var appState: AppState
    @EnvironmentObject var pairing: PairingStore
    @StateObject private var pairer = SelfPairingController.shared

    @State private var showImporter = false
    @State private var selected: PairingRecord?
    @State private var errorMessage: String?
    @State private var showError = false
    @State private var loopbackConfigURL: URL?

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                ScreenTitle(title: "Pairing",
                            subtitle: "Самопейринг на iOS 27+, импорт и проверка pairing-файлов",
                            systemImage: "cable.connector")

                selfPairingCard
                loopbackCard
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
                    title: "Как это работает",
                    subtitle: "iOS 27+ · RPPairing · без компьютера",
                    icon: "questionmark.circle.fill",
                    tint: Palette.cyan,
                    steps: [
                        "На iOS 27 iPhone умеет спариваться сам с собой: приложение поднимает RPPairing-хост и анонсирует его по Bonjour.",
                        "В Настройках, в режиме разработчика, появляется «Pair with Tendies Maker» — это и есть запрос на спаривание с приложением.",
                        "После ввода пароля и кода в приложении сохраняется pairing-файл (RPPairing): его понимают SideStore, StikDebug, AirCard и другие инструменты.",
                        "На iOS 26.4–26.x самопейринг недоступен: сделайте remote pairing файл на компьютере (idevice_pair → Remote pairing) и импортируйте его сюда. На iOS 17–26.3 подойдёт и классический lockdown-файл (jitterbugpair, iloader)."
                    ],
                    linkTitle: "SideInstaller — как это устроено",
                    linkURL: "https://github.com/FrizzleM/SideInstaller"
                )

                GuideCard(
                    title: "Если самопейринг не находит устройство",
                    icon: "wifi.exclamationmark",
                    tint: Palette.amber,
                    steps: [
                        "Проверьте Wi-Fi: локальная сеть должна быть включена, а разрешение «Локальная сеть» — выдано приложению (Настройки → Tendies Maker).",
                        "Режим разработчика должен быть включён: Настройки → Конфиденциальность и безопасность → Режим разработчика, затем перезагрузка.",
                        "Держите Tendies Maker открытым: пока идёт спаривание, приложение проигрывает тихий звук, чтобы iOS не усыпила его, пока вы в Настройках.",
                        "Если код не подошёл — нажмите «Pair with Tendies Maker» в Настройках ещё раз: хост выдаст новый код. Пять неверных кодов подряд — запустите спаривание заново."
                    ]
                )

                GlassCard {
                    VStack(alignment: .leading, spacing: 10) {
                        SectionHeader(title: "Полезные ссылки")
                        LinkRow(title: "SideInstaller (FrizzleM) — самопейринг и установка", url: "https://github.com/FrizzleM/SideInstaller")
                        LinkRow(title: "siboot — терминальный вариант SideInstaller", url: "https://github.com/FrizzleM/siboot")
                        LinkRow(title: "idevice_pair — pairing-файлы для iOS, включая Remote pairing", url: "https://github.com/jkcoxson/idevice_pair")
                        LinkRow(title: "RPPairing Protocol Spec", url: "https://jkcoxson.com/blog/rppairing-spec")
                        LinkRow(title: "SideStore: Pairing File", url: "https://docs.sidestore.io/docs/advanced/pairing-file")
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
        .onAppear {
            FFILog.shared.ensureInit()
            pairer.refreshLoopback()
            prepareLoopbackConfig()
        }
    }

    // MARK: Самопейринг

    private var selfPairingCard: some View {
        GlassCard {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 12) {
                    IconTile(systemName: "iphone.and.arrow.forward", tint: Palette.accent, size: 44)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Самопейринг (iOS 27+)")
                            .font(.subheadline.weight(.semibold))
                        Text("iPhone спаривается сам с собой, без компьютера — как в SideInstaller")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }

                if !SelfPairingController.isSupported {
                    Text("Нужна iOS 27 или новее (у вас iOS \(DeviceInfo.systemVersion)). На iOS 26.4–26.x нужен remote pairing файл, сделанный на компьютере (idevice_pair → Remote pairing): импортируйте его кнопкой ниже.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                } else if pairer.isRunning {
                    if let pin = pairer.pin {
                        VStack(spacing: 4) {
                            Text("Код для Настроек")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            Text(pin)
                                .font(.system(size: 44, weight: .bold, design: .monospaced))
                                .tracking(6)
                                .foregroundStyle(Palette.accent)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 10)
                        .background(Palette.accent.opacity(0.10), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                    }
                    Text(pairer.status)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    if pairer.codeRefused {
                        Text("Код не подошёл — нажмите «Pair with Tendies Maker» в Настройках ещё раз.")
                            .font(.caption)
                            .foregroundStyle(Palette.amber)
                    }
                    stepList
                    Button {
                        pairer.cancel()
                    } label: {
                        HStack(spacing: 8) {
                            Image(systemName: "xmark.circle.fill")
                            Text("Отменить").fontWeight(.semibold)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 13)
                        .background(Color.primary.opacity(0.07), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                        .foregroundStyle(.primary)
                    }
                    .buttonStyle(.plain)
                } else {
                    if let success = pairer.success {
                        successCard(success)
                    }
                    if let err = pairer.errorMessage {
                        HStack(alignment: .top, spacing: 8) {
                            Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(Palette.amber)
                            Text(err).font(.footnote).fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    Button {
                        pairer.start()
                    } label: {
                        HStack(spacing: 8) {
                            Image(systemName: "link.badge.plus")
                            Text("Начать спаривание").fontWeight(.semibold)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 14)
                        .background(Palette.accent, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                        .foregroundStyle(.white)
                    }
                    .buttonStyle(.plain)
                    if !pairer.status.isEmpty {
                        Text(pairer.status)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    stepList
                }
            }
        }
    }

    private var stepList: some View {
        VStack(alignment: .leading, spacing: 6) {
            stepRow("1", "Нажмите «Начать спаривание» — приложение покажет код и попросит разрешить локальную сеть.")
            stepRow("2", "Откройте Настройки → Конфиденциальность и безопасность → Режим разработчика.")
            stepRow("3", "Внизу списка — «Pair with Tendies Maker»: введите пароль и 6-значный код (он придёт уведомлением).")
            stepRow("4", "Вернитесь в Tendies Maker — файл появится в списке pairing-файлов.")
        }
    }

    private func stepRow(_ number: String, _ text: String) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Text(number)
                .font(.caption2.weight(.bold))
                .frame(width: 18, height: 18)
                .background(Palette.accent.opacity(0.16), in: Circle())
                .foregroundStyle(Palette.accent)
            Text(text)
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func successCard(_ success: SelfPairingSuccess) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 8) {
                Image(systemName: "checkmark.seal.fill").foregroundStyle(Palette.green)
                Text("Готово: \(success.deviceName.isEmpty ? "iPhone" : success.deviceName) спарен")
                    .font(.footnote.weight(.semibold))
            }
            if !success.udid.isEmpty {
                Text("UDID: \(success.udid)").font(.caption2.monospaced()).foregroundStyle(.secondary)
            }
            if !success.deviceModel.isEmpty {
                Text("Модель: \(success.deviceModel)").font(.caption2).foregroundStyle(.secondary)
            }
            Text("Файл: \(URL(fileURLWithPath: success.path).lastPathComponent)")
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Palette.green.opacity(0.10), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    // MARK: Loopback

    private var loopbackCard: some View {
        GlassCard {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 12) {
                    IconTile(systemName: "network", tint: Palette.cyan, size: 40)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Loopback (WireGuard)")
                            .font(.subheadline.weight(.semibold))
                        Text("Туннель 10.7.0.1 → этот iPhone, через который SideStore и другие подключаются к спаренному устройству")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                Text("Нужен WireGuard из App Store. Сохраните Loopback.conf, импортируйте его в WireGuard (＋ → Create from file or archive) и включите туннель. Пока приложение открыто, оно отвечает на туннель само.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                HStack(spacing: 10) {
                    Button {
                        if pairer.loopbackStatus == 1 {
                            pairer.loopbackStop()
                        } else {
                            pairer.loopbackStart()
                        }
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: pairer.loopbackStatus == 1 ? "stop.circle.fill" : "play.circle.fill")
                            Text(pairer.loopbackStatus == 1 ? "Остановить сервер" : "Запустить сервер")
                                .fontWeight(.semibold)
                        }
                        .font(.footnote)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 12)
                        .background((pairer.loopbackStatus == 1 ? Palette.red : Palette.cyan).opacity(0.16),
                                    in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                        .foregroundStyle(pairer.loopbackStatus == 1 ? Palette.red : Palette.cyan)
                    }
                    .buttonStyle(.plain)

                    if let url = loopbackConfigURL {
                        ShareLink(item: url) {
                            HStack(spacing: 6) {
                                Image(systemName: "square.and.arrow.up")
                                Text("Loopback.conf").fontWeight(.semibold)
                            }
                            .font(.footnote)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 12)
                            .background(Palette.cyan.opacity(0.16), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                            .foregroundStyle(Palette.cyan)
                        }
                    }
                }
                Text(loopbackStatusText)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private var loopbackStatusText: String {
        switch pairer.loopbackStatus {
        case 1:
            return pairer.loopbackSeenMs >= 0
                ? "Сервер работает на 127.0.0.1:51820 — пакеты из WireGuard приходят."
                : "Сервер работает на 127.0.0.1:51820. Включите туннель Loopback в WireGuard."
        case 2:
            return "Порт 51820 занят другим приложением (SideStore или siboot) — это тоже подходит: loopback отвечает через него."
        default:
            return "Сервер выключен."
        }
    }

    private func prepareLoopbackConfig() {
        if let text = pairer.loopbackConfigText() {
            let url = FileManager.default.temporaryDirectory.appendingPathComponent("Loopback.conf")
            try? text.write(to: url, atomically: true, encoding: .utf8)
            loopbackConfigURL = url
        }
    }

    // MARK: Импорт

    private var introCard: some View {
        GlassCard {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 12) {
                    IconTile(systemName: "key.horizontal.fill", tint: Palette.accent, size: 44)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Импорт pairing-файла")
                            .font(.subheadline.weight(.semibold))
                        Text("Lockdown, Remote pairing (RPPairing) или смешанный — приложение проверит ключи и сертификаты")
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
                Text("Поддерживаются .mobiledevicepairing, .plist и любые plist-файлы: lockdown-ключи (DeviceCertificate, HostCertificate, HostPrivateKey, RootCertificate, RootPrivateKey) и/или RPPairing-ключи (public_key, private_key, identifier).")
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

    private var kindShort: String? {
        guard let kind = record.kind, let value = PairingKind(rawValue: kind) else { return nil }
        switch value {
        case .lockdown: return "Lockdown"
        case .remote: return "RPPairing"
        case .merged: return "Смешанный"
        case .unknown: return nil
        }
    }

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
                    if let kindShort {
                        Badge(text: kindShort, tint: Palette.cyan)
                    }
                    Badge(text: "\(passed)/\(record.checks.count)", tint: Color.gray)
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

    private var kindTitle: String {
        guard let kind = record.kind, let value = PairingKind(rawValue: kind) else { return "Неизвестный формат" }
        return value.title
    }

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

                    GlassCard {
                        VStack(alignment: .leading, spacing: 10) {
                            SectionHeader(title: "Тип записи")
                            Text(kindTitle)
                                .font(.footnote.weight(.semibold))
                            if let kind = record.kind, kind == PairingKind.remote.rawValue {
                                Text("Это RPPairing-запись (iOS 17.4+): её понимают SideStore, StikDebug, AirCard и другие инструменты, подключающиеся через Loopback.")
                                    .font(.caption)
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
