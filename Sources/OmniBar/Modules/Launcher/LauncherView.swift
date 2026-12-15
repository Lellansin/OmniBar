import AppKit
import OmniBarCore
import SwiftUI

struct LauncherView: View {
    @ObservedObject var viewModel: LauncherViewModel
    @FocusState private var isSearchFocused: Bool

    private var isClipboardMode: Bool {
        viewModel.mode == .clipboard
    }

    private var listHeight: CGFloat {
        guard !viewModel.results.isEmpty else { return 0 }
        return min(CGFloat(viewModel.results.count) * 50 + 14, 414)
    }

    private var selectedAltHint: String? {
        guard viewModel.results.indices.contains(viewModel.selectedIndex) else { return nil }
        return viewModel.results[viewModel.selectedIndex].altHint
    }

    private var autoPasteEnabled: Bool {
        viewModel.configProvider().clipboard.autoPaste
    }

    var body: some View {
        VStack(spacing: 0) {
            searchBar

            Divider()

            if let toast = viewModel.statusToast {
                HStack(spacing: 8) {
                    Image(systemName: "checkmark.circle.fill")
                        .foregroundStyle(.green)
                    Text(toast)
                        .font(.system(size: 12, weight: .medium))
                        .lineLimit(1)
                    Spacer()
                }
                .padding(.horizontal, 18)
                .padding(.vertical, 8)
                .background(Color.green.opacity(0.12))
                Divider()
            }

            if isClipboardMode {
                clipboardSplitBody
            } else {
                launcherListBody
            }

            Divider()

            footerBar
        }
        .frame(width: isClipboardMode ? 760 : 680)
        .background(.ultraThinMaterial)
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .stroke(Color.white.opacity(0.18), lineWidth: 1)
        )
        .onAppear {
            isSearchFocused = true
        }
        .onChange(of: viewModel.focusNonce) { _, _ in
            isSearchFocused = true
        }
    }

    private var searchBar: some View {
        HStack(spacing: 12) {
            Image(systemName: isClipboardMode ? "doc.on.clipboard" : "magnifyingglass")
                .font(.system(size: 18, weight: .medium))
                .foregroundStyle(isClipboardMode ? Color.accentColor : .secondary)

            TextField(
                isClipboardMode
                    ? "Search clipboard history..."
                    : "Search apps, commands, workflows, or math...",
                text: $viewModel.query
            )
            .textFieldStyle(.plain)
            .font(.system(size: 20, weight: .regular))
            .focused($isSearchFocused)

            if isClipboardMode {
                clipboardFilterBar
            }

            if !viewModel.query.isEmpty {
                Button {
                    viewModel.query = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 14))
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 15)
    }

    private var clipboardFilterBar: some View {
        HStack(spacing: 4) {
            ClipboardFilterChip(title: "All", isSelected: viewModel.clipboardFilterKind == nil) {
                viewModel.clipboardFilterKind = nil
            }
            ClipboardFilterChip(title: "Text", isSelected: viewModel.clipboardFilterKind == .text) {
                viewModel.clipboardFilterKind = .text
            }
            ClipboardFilterChip(title: "Images", isSelected: viewModel.clipboardFilterKind == .image) {
                viewModel.clipboardFilterKind = .image
            }
            ClipboardFilterChip(title: "Files", isSelected: viewModel.clipboardFilterKind == .file) {
                viewModel.clipboardFilterKind = .file
            }
        }
    }

    @ViewBuilder
    private var launcherListBody: some View {
        if viewModel.results.isEmpty {
            VStack(spacing: 6) {
                Text("No matching commands or apps")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity)
            .frame(height: 76)
        } else {
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(spacing: 2) {
                        ForEach(Array(viewModel.results.enumerated()), id: \.element.id) { index, item in
                            LauncherResultRow(
                                item: item,
                                index: index,
                                isSelected: index == viewModel.selectedIndex
                            )
                            .id(item.id)
                            .onTapGesture {
                                viewModel.selectedIndex = index
                                if NSEvent.modifierFlags.contains(.command) {
                                    viewModel.executeSelectedAlternate()
                                } else {
                                    viewModel.executeSelected()
                                }
                            }
                        }
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 8)
                }
                .frame(height: listHeight)
                .onChange(of: viewModel.selectedIndex) { _, newIdx in
                    if viewModel.results.indices.contains(newIdx) {
                        withAnimation(.easeOut(duration: 0.08)) {
                            proxy.scrollTo(viewModel.results[newIdx].id, anchor: .center)
                        }
                    }
                }
            }
        }
    }

    private var clipboardSplitBody: some View {
        Group {
            if viewModel.clipboardItems.isEmpty {
                VStack(spacing: 8) {
                    Image(systemName: "doc.on.clipboard")
                        .font(.system(size: 28))
                        .foregroundStyle(.tertiary)
                    Text(viewModel.query.isEmpty ? "Clipboard history is empty" : "No matching clipboard items")
                        .font(.system(size: 13.5, weight: .medium))
                        .foregroundStyle(.secondary)
                    if viewModel.query.isEmpty {
                        Text("Copy text, images, or files and they will appear here")
                            .font(.system(size: 11.5))
                            .foregroundStyle(.tertiary)
                    }
                }
                .frame(maxWidth: .infinity)
                .frame(height: 420)
            } else {
                HStack(spacing: 0) {
                    ScrollViewReader { proxy in
                        ScrollView {
                            LazyVStack(spacing: 2) {
                                ForEach(Array(viewModel.clipboardItems.enumerated()), id: \.element.id) { index, item in
                                    ClipboardRowView(
                                        item: item,
                                        index: index,
                                        isSelected: index == viewModel.selectedIndex
                                    )
                                    .id(item.id)
                                    .onTapGesture(count: 2) {
                                        viewModel.selectedIndex = index
                                        if NSEvent.modifierFlags.contains(.command) {
                                            viewModel.executeSelectedAlternate()
                                        } else {
                                            viewModel.executeSelected()
                                        }
                                    }
                                    .onTapGesture {
                                        viewModel.selectedIndex = index
                                    }
                                }
                            }
                            .padding(.horizontal, 8)
                            .padding(.vertical, 8)
                        }
                        .onChange(of: viewModel.selectedIndex) { _, newIdx in
                            if viewModel.clipboardItems.indices.contains(newIdx) {
                                withAnimation(.easeOut(duration: 0.08)) {
                                    proxy.scrollTo(viewModel.clipboardItems[newIdx].id, anchor: .center)
                                }
                            }
                        }
                    }
                    .frame(width: 320)

                    Divider()

                    if let selected = viewModel.selectedClipboardItem {
                        ClipboardPreviewPane(
                            item: selected,
                            image: viewModel.clipboardManagerProvider()?.loadImage(for: selected),
                            onTogglePin: {
                                viewModel.togglePinSelectedClipboardItem()
                            }
                        )
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                    } else {
                        Spacer()
                    }
                }
                .frame(height: 420)
            }
        }
    }

    private var footerBar: some View {
        HStack(spacing: 12) {
            if isClipboardMode {
                FooterHint(keys: "↩", label: autoPasteEnabled ? "Paste" : "Copy")
                FooterHint(keys: "⌘↩", label: "Copy")
                FooterHint(keys: "⌘P", label: "Pin")
                FooterHint(keys: "⌘⌫", label: "Delete")
                FooterHint(keys: "⌘1-9", label: "Quick")
                FooterHint(keys: "⎋", label: "Close")
                Spacer()
                Text("OmniBar Clipboard")
                    .font(.system(size: 11))
                    .foregroundStyle(.tertiary)
            } else {
                FooterHint(keys: "↩", label: "Run")
                if let altHint = selectedAltHint {
                    FooterHint(keys: "⌘↩", label: altHint)
                }
                FooterHint(keys: "↑↓", label: "Navigate")
                FooterHint(keys: "⌘1-9", label: "Quick Run")
                FooterHint(keys: "⎋", label: "Close")
                Spacer()
                Text("OmniBar Launcher")
                    .font(.system(size: 11))
                    .foregroundStyle(.tertiary)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .background(Color.primary.opacity(0.03))
    }
}


private struct LauncherResultRow: View {
    let item: LauncherItem
    let index: Int
    let isSelected: Bool

    var body: some View {
        HStack(spacing: 12) {
            rowIcon
                .frame(width: 28, height: 28)

            VStack(alignment: .leading, spacing: 2) {
                Text(item.title)
                    .font(.system(size: 13.5, weight: .medium))
                    .foregroundStyle(.primary)
                    .lineLimit(1)

                Text(item.subtitle)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }

            Spacer()

            Text(item.badge)
                .font(.system(size: 10.5, weight: .medium))
                .foregroundStyle(.secondary)
                .padding(.horizontal, 7)
                .padding(.vertical, 2)
                .background(Color.primary.opacity(0.08))
                .clipShape(Capsule())

            if index < 9 {
                Text("⌘\(index + 1)")
                    .font(.system(size: 10.5, weight: .medium, design: .monospaced))
                    .foregroundStyle(.tertiary)
                    .frame(width: 28, alignment: .trailing)
            }
        }
        .padding(.horizontal, 10)
        .frame(height: 48)
        .background(isSelected ? Color.accentColor.opacity(0.22) : Color.clear)
        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        .contentShape(Rectangle())
    }

    @ViewBuilder
    private var rowIcon: some View {
        switch item.icon {
        case .app(let path):
            Image(nsImage: NSWorkspace.shared.icon(forFile: path))
                .resizable()
                .aspectRatio(contentMode: .fit)
        case .symbol(let name, let color):
            Image(systemName: name)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(color)
                .frame(width: 28, height: 28)
                .background(color.opacity(0.14))
                .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
        }
    }
}

private struct FooterHint: View {
    let keys: String
    let label: String

    var body: some View {
        HStack(spacing: 4) {
            Text(keys)
                .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                .padding(.horizontal, 5)
                .padding(.vertical, 1)
                .background(Color.primary.opacity(0.09))
                .clipShape(RoundedRectangle(cornerRadius: 4))
            Text(label)
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
    }
}
