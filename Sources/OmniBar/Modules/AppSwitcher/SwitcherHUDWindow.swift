import AppKit
import OmniBarCore
import SwiftUI

final class SwitcherHUDWindow: NSPanel {
    private let hostingView: NSHostingView<SwitcherHUDView>

    init() {
        self.hostingView = NSHostingView(rootView: SwitcherHUDView(items: [], onSelect: { _ in }))
        super.init(
            contentRect: NSRect(x: 0, y: 0, width: 640, height: 140),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        self.level = .floating
        self.isOpaque = false
        self.backgroundColor = .clear
        self.hasShadow = true
        self.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        self.hidesOnDeactivate = false
        self.contentView = hostingView
    }

    func show(shortcuts: [AppShortcut], onSelect: @escaping (AppShortcut) -> Void) {
        let bound = shortcuts.filter(\.isBound)
        guard !bound.isEmpty else { return }

        let items = bound.map { shortcut in
            HUDAppItem(
                shortcut: shortcut,
                icon: AppLauncher.icon(for: shortcut),
                isRunning: AppLauncher.runningApp(for: shortcut) != nil
            )
        }

        hostingView.rootView = SwitcherHUDView(items: items) { [weak self] selected in
            self?.orderOut(nil)
            onSelect(selected)
        }

        let columns = min(max(items.count, 1), 8)
        let rows = Int(ceil(Double(items.count) / Double(columns)))
        let width = CGFloat(columns) * 86 + 32
        let height = CGFloat(rows) * 102 + 28

        let screenFrame = NSScreen.main?.visibleFrame ?? NSScreen.screens.first?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1200, height: 800)
        let origin = NSPoint(
            x: screenFrame.midX - width / 2,
            y: screenFrame.midY - height / 2 + 40
        )
        setFrame(NSRect(origin: origin, size: NSSize(width: width, height: height)), display: true)
        orderFrontRegardless()
    }

    func dismiss() {
        orderOut(nil)
    }
}

private struct HUDAppItem: Identifiable {
    let shortcut: AppShortcut
    let icon: NSImage
    let isRunning: Bool
    var id: UUID { shortcut.id }
}

private struct SwitcherHUDView: View {
    let items: [HUDAppItem]
    let onSelect: (AppShortcut) -> Void

    private var columns: [GridItem] {
        let count = min(max(items.count, 1), 8)
        return Array(repeating: GridItem(.fixed(78), spacing: 8), count: count)
    }

    var body: some View {
        LazyVGrid(columns: columns, spacing: 10) {
            ForEach(items) { item in
                Button {
                    onSelect(item.shortcut)
                } label: {
                    VStack(spacing: 4) {
                        ZStack(alignment: .bottomTrailing) {
                            Image(nsImage: item.icon)
                                .resizable()
                                .aspectRatio(contentMode: .fit)
                                .frame(width: 44, height: 44)

                            if item.isRunning {
                                Circle()
                                    .fill(Color.accentColor)
                                    .frame(width: 8, height: 8)
                                    .overlay(Circle().stroke(Color.white.opacity(0.8), lineWidth: 1))
                            }
                        }

                        Text(item.shortcut.name)
                            .font(.system(size: 11, weight: .medium))
                            .lineLimit(1)
                            .truncationMode(.tail)
                            .foregroundStyle(.primary)

                        Text(item.shortcut.formattedShortcut)
                            .font(.system(size: 11, weight: .semibold, design: .monospaced))
                            .padding(.horizontal, 6)
                            .padding(.vertical, 1)
                            .background(Color.primary.opacity(0.12))
                            .clipShape(RoundedRectangle(cornerRadius: 4))
                    }
                    .frame(width: 76, height: 92)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(16)
        .background(.ultraThinMaterial)
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .stroke(Color.white.opacity(0.22), lineWidth: 1)
        )
    }
}
