import SwiftUI
import AppKit

// MARK: - Menu bar label

struct MenuBarLabel: View {
    @ObservedObject var store: BalanceStore

    var body: some View {
        HStack(spacing: 4) {
            Image(systemName: store.menuBarSymbol)
                .font(.system(size: 12, weight: .semibold))
            Text(store.menuBarText)
                .font(.system(size: 12, weight: .semibold).monospacedDigit())
        }
    }
}

// MARK: - Popover

struct PopoverView: View {
    @ObservedObject var store: BalanceStore
    @State private var draftKey = ""
    @FocusState private var keyFieldFocused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            header

            if store.isSettingsOpen {
                settingsView
            } else {
                mainView
            }

            Divider()

            footer
        }
        .padding(16)
        .frame(width: 340)
        .onAppear {
            store.refreshIfNeeded()
        }
    }

    // MARK: Header

    private var header: some View {
        HStack(spacing: 10) {
            ZStack {
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: [
                                Color(red: 0.34, green: 0.40, blue: 1.0),
                                Color(red: 0.22, green: 0.62, blue: 1.0)
                            ],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                Image(systemName: "sparkles")
                    .font(.system(size: 15, weight: .bold))
                    .foregroundStyle(.white)
            }
            .frame(width: 32, height: 32)

            VStack(alignment: .leading, spacing: 1) {
                Text("DeepSeek API")
                    .font(.headline)
                HStack(spacing: 5) {
                    Circle()
                        .fill(statusColor)
                        .frame(width: 6, height: 6)
                    Text(store.statusText)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }

            Spacer()

            Button {
                withAnimation(.snappy(duration: 0.2)) {
                    store.isSettingsOpen.toggle()
                }
                if store.isSettingsOpen { draftKey = "" }
            } label: {
                Image(systemName: store.isSettingsOpen ? "xmark" : "gearshape")
            }
            .buttonStyle(GhostButtonStyle())
            .help(store.isSettingsOpen ? "Закрыть настройки" : "Настройки")
        }
    }

    private var statusColor: Color {
        switch store.statusColor {
        case .green: return .green
        case .orange: return .orange
        case .red: return .red
        case .blue: return .blue
        case .gray: return .secondary
        }
    }

    // MARK: Main

    private var mainView: some View {
        VStack(alignment: .leading, spacing: 12) {
            if !store.hasKey {
                keySetupCard
            } else {
                if let balance = store.balance, !balance.balance_infos.isEmpty {
                    ForEach(balance.balance_infos) { info in
                        balanceCard(info)
                    }
                    if let date = store.lastUpdated {
                        HStack(spacing: 4) {
                            Image(systemName: "clock")
                            Text("Обновлено \(date.formatted(date: .omitted, time: .shortened))")
                            if Date().timeIntervalSince(date) > 3600 {
                                Text("· устарело")
                                    .foregroundStyle(.orange)
                            }
                        }
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                    }
                } else if store.isLoading {
                    HStack(spacing: 8) {
                        ProgressView().controlSize(.small)
                        Text("Получаем баланс…")
                            .font(.callout)
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.vertical, 8)
                } else if store.errorMessage == nil {
                    Text("Нет данных о балансе")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .padding(.vertical, 8)
                }

                if let error = store.errorMessage {
                    errorBanner(error)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var keySetupCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Подключите API-ключ")
                .font(.subheadline.weight(.semibold))
            Text("Вставьте ключ из личного кабинета DeepSeek. Он сохранится в связке ключей macOS и никуда не отправится, кроме api.deepseek.com.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            SecureField("sk-…", text: $draftKey)
                .textFieldStyle(.roundedBorder)
                .focused($keyFieldFocused)

            HStack {
                Link("Получить ключ", destination: URL(string: "https://platform.deepseek.com/api_keys")!)
                    .font(.caption)
                Spacer()
                Button("Сохранить") {
                    store.saveKey(draftKey)
                    draftKey = ""
                    keyFieldFocused = false
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
                .disabled(draftKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        .padding(12)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(Color.primary.opacity(0.045))
        )
    }

    private func balanceCard(_ info: BalanceInfo) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                Text(CurrencyFormatter.display(info.total, currency: info.currency))
                    .font(.system(size: 30, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                Spacer()
                Text(info.currency)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 2)
                    .background(Capsule().fill(Color.primary.opacity(0.07)))
            }

            Text("Общий баланс")
                .font(.caption)
                .foregroundStyle(.secondary)
                .padding(.top, -8)

            if let rate = store.rate(for: info.currency), rate.buy > 0 {
                VStack(alignment: .leading, spacing: 1) {
                    Text("≈ \(CurrencyFormatter.rub(info.total * rate.buy))")
                        .font(.system(.callout, design: .rounded).weight(.semibold))
                        .monospacedDigit()
                    Text("Курс Сбербанка: 1 \(info.currency) = \(CurrencyFormatter.rate(rate.buy)) ₽")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                }
                .help("Сбербанк: покупка \(CurrencyFormatter.rate(rate.buy)) ₽, продажа \(CurrencyFormatter.rate(rate.sell)) ₽")
            } else if store.ratesError != nil {
                Text("Курс Сбербанка недоступен")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }

            Divider().opacity(0.5)

            HStack(alignment: .top) {
                metric(title: "Пополнено", value: info.toppedUp, currency: info.currency)
                Spacer()
                metric(title: "Бонусный", value: info.granted, currency: info.currency)
            }
        }
        .padding(14)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(
                    LinearGradient(
                        colors: [
                            Color.accentColor.opacity(0.16),
                            Color.accentColor.opacity(0.04)
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
        )
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.08), lineWidth: 1)
        )
    }

    private func metric(title: String, value: Double, currency: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(.caption2)
                .foregroundStyle(.secondary)
            Text(CurrencyFormatter.display(value, currency: currency))
                .font(.system(.callout, design: .rounded).weight(.semibold))
                .monospacedDigit()
        }
    }

    private func errorBanner(_ message: String) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(.orange)
                .font(.caption)
            Text(message)
                .font(.caption)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .padding(10)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(Color.orange.opacity(0.12))
        )
    }

    // MARK: Settings

    private var settingsView: some View {
        VStack(alignment: .leading, spacing: 12) {
            if store.hasKey {
                HStack(spacing: 6) {
                    Image(systemName: "checkmark.seal.fill")
                        .foregroundStyle(.green)
                    Text("Ключ: \(store.maskedKey)")
                        .font(.caption.monospaced())
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button("Удалить", role: .destructive) {
                        store.deleteKey()
                    }
                    .buttonStyle(.borderless)
                    .font(.caption)
                }
            }

            VStack(alignment: .leading, spacing: 6) {
                Text(store.hasKey ? "Заменить API-ключ" : "API-ключ")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                SecureField("sk-…", text: $draftKey)
                    .textFieldStyle(.roundedBorder)
                    .focused($keyFieldFocused)
                HStack {
                    Link("platform.deepseek.com/api_keys", destination: URL(string: "https://platform.deepseek.com/api_keys")!)
                        .font(.caption)
                    Spacer()
                    Button("Сохранить") {
                        store.saveKey(draftKey)
                        draftKey = ""
                        keyFieldFocused = false
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
                    .disabled(draftKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }

            Divider()

            Picker("Обновлять", selection: $store.refreshInterval) {
                Text("Каждую минуту").tag(60.0)
                Text("Каждые 5 минут").tag(300.0)
                Text("Каждые 15 минут").tag(900.0)
                Text("Каждые 30 минут").tag(1800.0)
                Text("Каждый час").tag(3600.0)
            }
            .font(.callout)

            Toggle("Запускать при входе в систему", isOn: $store.launchAtLogin)
                .font(.callout)

            Toggle("Виджет на рабочем столе", isOn: $store.showDesktopWidget)
                .font(.callout)

            if let settingsError = store.settingsError {
                Text(settingsError)
                    .font(.caption)
                    .foregroundStyle(.orange)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    // MARK: Footer

    private var footer: some View {
        HStack(spacing: 8) {
            if store.isLoading {
                ProgressView()
                    .controlSize(.small)
            } else {
                Button {
                    Task { await store.refresh() }
                } label: {
                    Image(systemName: "arrow.clockwise")
                }
                .buttonStyle(GhostButtonStyle())
                .disabled(!store.hasKey)
                .help("Обновить сейчас")
            }

            Spacer()

            Button("Выход") {
                NSApplication.shared.terminate(nil)
            }
            .buttonStyle(TextGhostButtonStyle())
        }
    }
}

// MARK: - Button styles

struct GhostButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 12.5, weight: .medium))
            .foregroundStyle(.primary)
            .frame(width: 28, height: 26)
            .background(
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .fill(Color.primary.opacity(configuration.isPressed ? 0.14 : 0.06))
            )
            .contentShape(Rectangle())
    }
}

struct TextGhostButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 12, weight: .medium))
            .foregroundStyle(.secondary)
            .padding(.horizontal, 10)
            .frame(height: 26)
            .background(
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .fill(Color.primary.opacity(configuration.isPressed ? 0.14 : 0.06))
            )
            .contentShape(Rectangle())
    }
}
