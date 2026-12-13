import SwiftUI
import TinyBrainCore

struct ScreenMemorySettingsView: View {
    @EnvironmentObject private var model: BrainModel
    @ObservedObject var controller: ScreenMemoryController
    @State private var recent: [ScreenObservation] = []
    @State private var showingRecent = false
    @State private var showingClearConfirmation = false

    var body: some View {
        ConnectionSection(title: "Екранна пам’ять", symbol: "eye") {
            Toggle("Автоматично збирати контекст активного вікна", isOn: Binding(
                get: { controller.enabled },
                set: { model.setContinuousCaptureEnabled($0) }
            ))
            HStack(spacing: 14) {
                Label("Локально й зашифровано", systemImage: "lock.shield")
                Label("24 год", systemImage: "clock")
                Label("До 100 МіБ", systemImage: "internaldrive")
            }
            .font(.caption.weight(.medium))
            .foregroundStyle(.secondary)
            Text("Тільки активне допустиме вікно. Зображення не записуються; старий прапорець Fn×2 цей режим не вмикає.")
                .font(.callout)
                .foregroundStyle(.secondary)

            Label(controller.status, systemImage: controller.isCapturing ? "circle.fill" : "pause.circle")
                .font(.callout.weight(.medium))
                .foregroundStyle(controller.isCapturing ? Color.green : controller.enabled ? Color.orange : Color.secondary)
                .accessibilityLabel("Стан екранної пам’яті: \(controller.status)")

            if let error = model.encryptedVaultError {
                Label(error, systemImage: "lock.trianglebadge.exclamationmark")
                    .font(.caption)
                    .foregroundStyle(.red)
            }

            if let stats = model.encryptedVaultStats {
                HStack(spacing: 16) {
                    Label("\(stats.count) спостережень", systemImage: "text.alignleft")
                    Label(ByteCountFormatter.string(fromByteCount: Int64(stats.bytes), countStyle: .file), systemImage: "internaldrive")
                }
                .font(.caption)
                .foregroundStyle(.secondary)
            }
            if let last = controller.lastObservation {
                Text("Останнє: \(last.appName) · \(last.observedAt.formatted(date: .omitted, time: .shortened))")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            HStack {
                Button("Перевірити дозволи") { controller.requestScreenPermission() }
                Button("Оновити стан") {
                    _ = model.openEncryptedVault()
                    controller.refreshPermissionStatus()
                }
                if let last = controller.lastObservation {
                    Button("Виключити \(last.appName)") {
                        if !controller.excludedBundleIDs.contains(where: { $0.caseInsensitiveCompare(last.bundleID) == .orderedSame }) {
                            controller.excludedBundleIDs.append(last.bundleID)
                        }
                    }
                }
            }
            HStack {
                Button("Переглянути збережене…") {
                    recent = model.recentEncryptedObservations()
                    showingRecent = true
                }
                Button("Видалити всі спостереження…", role: .destructive) {
                    showingClearConfirmation = true
                }
                .disabled((model.encryptedVaultStats?.count ?? 0) == 0)
            }
            Text("Збір зупиняється при блокуванні Mac, втраті дозволу чи ключа. Приватні/неперевірені вікна, паролі, термінали та менеджери паролів пропускаються. Вимкнення збору не видаляє попередні записи; для цього є окрема дія вище.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .padding(16)
        .background(.quaternary, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .confirmationDialog("Видалити всі зашифровані спостереження?", isPresented: $showingClearConfirmation) {
            Button("Видалити всі", role: .destructive) {
                model.clearEncryptedObservations()
                recent = []
            }
        } message: {
            Text("Збір буде призупинено, щоб ті самі дані не збереглися знову. Старі записи в окремій legacy-базі та нотатки tinyVoice не видаляються.")
        }
        .sheet(isPresented: $showingRecent) {
            VStack(alignment: .leading, spacing: 12) {
                Text("Екранна пам’ять").font(.title2.bold())
                Text("Локальні спостереження. Сирий текст автоматично зникає за строком зберігання або після видалення.")
                    .font(.caption).foregroundStyle(.secondary)
                List {
                    ForEach(recent, id: \.id) { observation in
                        VStack(alignment: .leading, spacing: 5) {
                            HStack {
                                Text(observation.appName).font(.headline)
                                Spacer()
                                Text(observation.observedAt.formatted()).font(.caption).foregroundStyle(.secondary)
                            }
                            Text(observation.windowTitle).font(.caption).foregroundStyle(.secondary)
                            Text(observation.text).lineLimit(5).textSelection(.enabled)
                            Button("Забути й призупинити збір", role: .destructive) {
                                model.forgetEncryptedObservation(id: observation.id)
                                recent.removeAll { $0.id == observation.id }
                            }
                            .font(.caption)
                        }
                        .padding(.vertical, 5)
                    }
                }
                Button("Готово") { showingRecent = false }
                    .keyboardShortcut(.defaultAction)
            }
            .padding(20)
            .frame(width: 660, height: 500)
        }
    }
}
