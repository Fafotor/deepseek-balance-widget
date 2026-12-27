import SwiftUI
import AppKit

// MARK: - Panel

final class DesktopWidgetPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

// MARK: - Controller

@MainActor
final class DesktopWidgetController: NSObject, NSWindowDelegate {
    private let store: BalanceStore
    private let originKey = "desktopWidgetOrigin"
    private var panel: DesktopWidgetPanel?
    private let defaults = UserDefaults.standard

    /// Visible card is 320x190; extra 16pt padding gives room for the shadow.
    private let canvasSize = NSSize(width: 352, height: 222)
    private let screenMargin: CGFloat = 8

    init(store: BalanceStore) {
        self.store = store
        super.init()
    }

    func show() {
        let panel = existingOrNewPanel()
        if panel.frame.origin == .zero || !isOnAnyScreen(panel.frame) {
            panel.setFrameOrigin(initialOrigin())
        }
        panel.orderFrontRegardless()
    }

    func hide() {
        panel?.orderOut(nil)
    }

    private func existingOrNewPanel() -> DesktopWidgetPanel {
        if let panel { return panel }

        let panel = DesktopWidgetPanel(
            contentRect: NSRect(origin: .zero, size: canvasSize),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.isFloatingPanel = false
        panel.becomesKeyOnlyIfNeeded = true
        panel.hidesOnDeactivate = false
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.titleVisibility = .hidden
        panel.titlebarAppearsTransparent = true
        panel.isMovableByWindowBackground = true
        panel.isReleasedWhenClosed = false
        panel.animationBehavior = .utilityWindow
        panel.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopIconWindow)) + 2)
        panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
        panel.delegate = self
        panel.setAccessibilityLabel("Виджет баланса DeepSeek")

        let hosting = NSHostingView(rootView: DesktopWidgetView(store: store))
        hosting.frame = NSRect(origin: .zero, size: canvasSize)
        hosting.autoresizingMask = [.width, .height]
        panel.contentView = hosting

        self.panel = panel
        return panel
    }

    private func initialOrigin() -> NSPoint {
        if let saved = defaults.string(forKey: originKey) {
            let point = NSPointFromString(saved)
            let frame = NSRect(origin: point, size: canvasSize)
            if isOnAnyScreen(frame) {
                return point
            }
        }
        return defaultOrigin()
    }

    private func defaultOrigin() -> NSPoint {
        guard let screen = NSScreen.main ?? NSScreen.screens.first else { return .zero }
        let visible = screen.visibleFrame
        return NSPoint(
            x: visible.maxX - canvasSize.width - screenMargin,
            y: visible.maxY - canvasSize.height - screenMargin
        )
    }

    private func isOnAnyScreen(_ frame: NSRect) -> Bool {
        NSScreen.screens.contains { screen in
            let visible = screen.visibleFrame
            let intersection = frame.intersection(visible)
            return intersection.width >= 120 && intersection.height >= 80
        }
    }

    // MARK: NSWindowDelegate

    func windowDidMove(_ notification: Notification) {
        guard let panel else { return }
        defaults.set(NSStringFromPoint(panel.frame.origin), forKey: originKey)
    }
}

// MARK: - View

struct DesktopWidgetView: View {
    @ObservedObject var store: BalanceStore

    var body: some View {
        card
            .padding(16)
            .contextMenu {
                Button("Обновить сейчас") {
                    Task { await store.refresh() }
                }
                .disabled(!store.hasKey || store.isLoading)

                Button("Скрыть виджет с рабочего стола") {
                    store.showDesktopWidget = false
                }

                Divider()

                Button("Выход") {
                    NSApplication.shared.terminate(nil)
                }
            }
    }

    private var card: some View {
        VStack(alignment: .leading, spacing: 8) {
            header

            if !store.hasKey {
                noKeyState
            } else if let info = store.primaryInfo {
                balanceState(info)
            } else if store.isLoading {
                loadingState
            } else {
                emptyState
            }

            Spacer(minLength: 0)

            footer
        }
        .padding(16)
        .frame(width: 320, height: 190, alignment: .topLeading)
        .background(
            ZStack {
                LinearGradient(
                    colors: [
                        Color(red: 0.27, green: 0.30, blue: 0.86),
                        Color(red: 0.10, green: 0.47, blue: 0.82)
                    ],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
                Circle()
                    .fill(Color.white.opacity(0.10))
                    .frame(width: 220, height: 220)
                    .offset(x: 110, y: 90)
            }
        )
        .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .strokeBorder(Color.white.opacity(0.18), lineWidth: 1)
        )
        .shadow(color: .black.opacity(0.28), radius: 10, x: 0, y: 5)
        .environment(\.colorScheme, .dark)
    }

    // MARK: Header

    private var header: some View {
        HStack(spacing: 8) {
            ZStack {
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .fill(Color.white.opacity(0.18))
                Image(systemName: "sparkles")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(.white)
            }
            .frame(width: 24, height: 24)

            Text("DeepSeek API")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(.white.opacity(0.95))

            Circle()
                .fill(statusColor)
                .frame(width: 6, height: 6)

            Spacer()

            if store.isLoading {
                ProgressView()
                    .controlSize(.small)
                    .tint(.white)
                    .frame(width: 24, height: 24)
            } else {
                Button {
                    Task { await store.refresh() }
                } label: {
                    Image(systemName: "arrow.clockwise")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.95))
                        .frame(width: 24, height: 24)
                        .background(Circle().fill(Color.white.opacity(0.16)))
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .disabled(!store.hasKey)
                .help("Обновить баланс")
            }
        }
    }

    private var statusColor: Color {
        switch store.statusColor {
        case .green: return Color(red: 0.45, green: 1.0, blue: 0.60)
        case .orange: return Color(red: 1.0, green: 0.78, blue: 0.35)
        case .red: return Color(red: 1.0, green: 0.45, blue: 0.45)
        case .blue: return Color(red: 0.65, green: 0.85, blue: 1.0)
        case .gray: return .white.opacity(0.5)
        }
    }

    // MARK: States

    private func balanceState(_ info: BalanceInfo) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(CurrencyFormatter.display(info.total, currency: info.currency))
                .font(.system(size: 32, weight: .bold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(.white)
                .lineLimit(1)
                .minimumScaleFactor(0.6)

            HStack(spacing: 14) {
                miniMetric("Пополнено", info.toppedUp, info.currency)
                miniMetric("Бонусный", info.granted, info.currency)

                if let error = store.errorMessage {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.system(size: 10))
                        .foregroundStyle(Color(red: 1.0, green: 0.8, blue: 0.4))
                        .help(error)
                }
            }
        }
    }

    private func miniMetric(_ title: String, _ value: Double, _ currency: String) -> some View {
        HStack(spacing: 4) {
            Text(title)
                .font(.system(size: 10, weight: .medium))
                .foregroundStyle(.white.opacity(0.65))
            Text(CurrencyFormatter.display(value, currency: currency))
                .font(.system(size: 11, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(.white.opacity(0.95))
        }
    }

    private var noKeyState: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("API-ключ не задан")
                .font(.system(size: 18, weight: .bold, design: .rounded))
                .foregroundStyle(.white)
            Text("Нажмите ✦ в строке меню → шестерёнка → вставьте ключ DeepSeek.")
                .font(.system(size: 11))
                .foregroundStyle(.white.opacity(0.75))
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.top, 2)
    }

    private var loadingState: some View {
        HStack(spacing: 8) {
            ProgressView()
                .controlSize(.small)
                .tint(.white)
            Text("Получаем баланс…")
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(.white.opacity(0.85))
        }
        .padding(.top, 10)
    }

    private var emptyState: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("Нет данных")
                .font(.system(size: 20, weight: .bold, design: .rounded))
                .foregroundStyle(.white)
            Text(store.errorMessage ?? store.statusText)
                .font(.system(size: 11))
                .foregroundStyle(.white.opacity(0.75))
                .lineLimit(2)
        }
        .padding(.top, 2)
    }

    // MARK: Footer

    private var footer: some View {
        HStack {
            if let date = store.lastUpdated {
                Text("Обновлено \(date.formatted(date: .omitted, time: .shortened))")
                    .font(.system(size: 10))
                    .foregroundStyle(.white.opacity(0.6))
            } else {
                Text(store.hasKey ? store.statusText : "DeepSeek Balance")
                    .font(.system(size: 10))
                    .foregroundStyle(.white.opacity(0.6))
                    .lineLimit(1)
            }

            Spacer()
        }
    }
}
