import AppKit
import ApplicationServices
import CoreGraphics
import SwiftUI
import TinyBrainCore

struct DataSafetySection: View {
    enum PermissionSetupStep: Equatable {
        case accessibility, screen, complete
    }

    static func nextPermissionStep(accessibility: Bool, screen: Bool) -> PermissionSetupStep {
        if !accessibility { return .accessibility }
        if !screen { return .screen }
        return .complete
    }

    @EnvironmentObject private var model: BrainModel
    @State private var accessibilityGranted: Bool?
    @State private var screenGranted: Bool?
    @State private var checked = false
    @State private var observationStats: ObservationStoreStats?
    @State private var observationStatsError: String?
    @State private var showingLegacyClearConfirmation = false

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Label("Дані та відновлення", systemImage: "externaldrive.badge.checkmark")
                .font(.title3.weight(.semibold))

            Text("Резервна копія tinyBrain містить робочу базу, власні нотатки, словник, підсумки, налаштування й чернетки. Зовнішні аудіофайли, база tinyVoice, системні дозволи macOS і окреме зашифроване сховище екранних спостережень не копіюються.")
                .font(.callout)
                .foregroundStyle(.secondary)

            VStack(alignment: .leading, spacing: 4) {
                Label("Безпечне відновлення: завжди створюється окрема цільова папка; активна база не перезаписується.", systemImage: "checkmark.shield")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Label("Контроль цілісності: пошкоджені або модифіковані архіви відхиляються до запису даних.", systemImage: "lock.shield")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            HStack(spacing: 12) {
                Button("Створити копію…", systemImage: "archivebox") {
                    model.chooseArchiveDestination()
                }
                Button("Відновити окрему копію…", systemImage: "arrow.counterclockwise") {
                    model.chooseArchiveToRestore()
                }
            }
            .disabled(model.isArchiving)

            if model.isArchiving {
                HStack(spacing: 8) {
                    ProgressView()
                        .controlSize(.small)
                    Text("Обробка архіву триває у фоновому потоці без блокування інтерфейсу…")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            Text(model.archiveStatus)
                .font(.caption)
                .foregroundStyle(.secondary)
                .textSelection(.enabled)

            if let url = model.lastArchiveURL {
                Button("Показати папку", systemImage: "folder") {
                    NSWorkspace.shared.activateFileViewerSelecting([url])
                }
            }

            Divider()

            Label("Екранна пам’ять та розмови", systemImage: "macwindow.badge.plus")
                .font(.headline)

            Text("Fn×2 читає поточне вікно на запит. Окремий постійний локальний збір вмикається лише вручну в «Підключеннях»; його стан видно у верхній панелі.")
                .font(.callout)
                .foregroundStyle(.secondary)

            Button("Налаштувати доступи", systemImage: "checkmark.shield") {
                accessibilityGranted = AXIsProcessTrusted()
                screenGranted = CGPreflightScreenCaptureAccess()
                checked = true
                switch Self.nextPermissionStep(accessibility: accessibilityGranted ?? false, screen: screenGranted ?? false) {
                case .accessibility: model.autocomplete.requestPermission()
                case .screen: model.screenMemory.requestScreenPermission()
                case .complete: break
                }
            }

            Text("Це одна точка налаштування. macOS окремо підтверджує Accessibility і запис екрана; після повернення сюди натисніть ще раз для наступного дозволу. Сам збір екрана залишається вимкненим, доки ви його не ввімкнете.")
                .font(.caption)
                .foregroundStyle(.secondary)

            if checked {
                checkRow("Accessibility (AX)", granted: accessibilityGranted)
                checkRow("ScreenCaptureKit (Екран)", granted: screenGranted)
            }

            if let obsError = model.observationStoreError {
                Divider().padding(.vertical, 4)
                Label(obsError, systemImage: "exclamationmark.triangle")
                    .font(.caption)
                    .foregroundStyle(.orange)
            } else if model.observationStore != nil {
                Divider().padding(.vertical, 4)
                VStack(alignment: .leading, spacing: 4) {
                    Label("Старе сховище спостережень (observations.sqlite): нові записи сюди більше не додаються", systemImage: "internaldrive")
                        .font(.caption.weight(.semibold))
                    if let stats = observationStats {
                        Text("Збережено спостережень: \(stats.totalObservations) · Забутих записів: \(stats.forgottenObservations)")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        if stats.totalObservations > 0 {
                            Button("Видалити старі незашифровані спостереження…", role: .destructive) {
                                showingLegacyClearConfirmation = true
                            }
                        }
                    } else if let statsErr = observationStatsError {
                        Text("Помилка зчитування статистики: \(statsErr)")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    } else {
                        ProgressView().controlSize(.small)
                    }
                    Text("Це сховище з попередніх версій не переноситься й не видаляється автоматично. Нові екранні записи — в окремому зашифрованому сховищі; зображення не зберігаються.")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                    if let status = model.legacyObservationCleanupStatus {
                        Text(status).font(.caption).foregroundStyle(.secondary)
                    }
                }
                .task {
                    refreshObservationStats()
                }
            }
        }
        .confirmationDialog("Видалити старі незашифровані спостереження?", isPresented: $showingLegacyClearConfirmation) {
            Button("Видалити старі записи", role: .destructive) {
                Task { await model.clearLegacyObservations(); refreshObservationStats() }
            }
        } message: {
            Text("Буде логічно видалено старі спостереження та їхні похідні записи. Це не гарантує фізичного перезапису блоків SSD. Нова зашифрована пам’ять і нотатки tinyVoice не зачіпаються.")
        }
    }

    private func checkRow(_ title: String, granted: Bool?) -> some View {
        Label("\(title): \(granted == true ? "надано" : "не надано")", systemImage: granted == true ? "checkmark.circle" : "lock")
            .font(.caption)
            .foregroundStyle(granted == true ? Color.secondary : Color.orange)
    }

    private func refreshObservationStats() {
        guard let obsStore = model.observationStore else { return }
        do {
            self.observationStats = try obsStore.stats()
            self.observationStatsError = nil
        } catch {
            self.observationStats = nil
            self.observationStatsError = error.localizedDescription
        }
    }
}
