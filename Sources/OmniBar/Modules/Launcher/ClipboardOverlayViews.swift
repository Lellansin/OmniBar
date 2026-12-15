import AppKit
import OmniBarCore
import SwiftUI

struct ClipboardFilterChip: View {
    let title: String
    let isSelected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 11, weight: isSelected ? .semibold : .medium))
                .foregroundStyle(isSelected ? .white : .secondary)
                .padding(.horizontal, 8)
                .padding(.vertical, 3)
                .background(isSelected ? Color.accentColor : Color.primary.opacity(0.07))
                .clipShape(Capsule())
        }
        .buttonStyle(.plain)
    }
}

struct ClipboardRowView: View {
    let item: ClipboardItem
    let index: Int
    let isSelected: Bool

    var body: some View {
        HStack(spacing: 10) {
            rowIcon
                .frame(width: 24, height: 24)

            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 4) {
                    if item.isPinned {
                        Image(systemName: "pin.fill")
                            .font(.system(size: 9.5, weight: .bold))
                            .foregroundStyle(.orange)
                    }
                    Text(item.displayTitle)
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                }

                HStack(spacing: 5) {
                    Text(Self.relativeDateString(item.copiedAt))
                    if let appName = item.sourceAppName, !appName.isEmpty {
                        Text("• \(appName)")
                    }
                }
                .font(.system(size: 10.5))
                .foregroundStyle(.secondary)
                .lineLimit(1)
            }

            Spacer(minLength: 4)

            if index < 9 {
                Text("⌘\(index + 1)")
                    .font(.system(size: 10, weight: .medium, design: .monospaced))
                    .foregroundStyle(.tertiary)
            }
        }
        .padding(.horizontal, 9)
        .frame(height: 44)
        .background(isSelected ? Color.accentColor.opacity(0.22) : Color.clear)
        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        .contentShape(Rectangle())
    }

    @ViewBuilder
    private var rowIcon: some View {
        if let appPath = item.sourceAppPath, FileManager.default.fileExists(atPath: appPath) {
            Image(nsImage: NSWorkspace.shared.icon(forFile: appPath))
                .resizable()
                .aspectRatio(contentMode: .fit)
        } else {
            Image(systemName: item.kind.symbolName)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(Color.accentColor)
                .frame(width: 24, height: 24)
                .background(Color.accentColor.opacity(0.14))
                .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
        }
    }

    private static let relativeFormatter: RelativeDateTimeFormatter = {
        let formatter = RelativeDateTimeFormatter()
        formatter.unitsStyle = .abbreviated
        return formatter
    }()

    static func relativeDateString(_ date: Date) -> String {
        let interval = Date().timeIntervalSince(date)
        if interval < 10 {
            return "Just now"
        }
        return relativeFormatter.localizedString(for: date, relativeTo: Date())
    }
}

struct ClipboardPreviewPane: View {
    let item: ClipboardItem
    let image: NSImage?
    let onTogglePin: () -> Void

    private static let maxPreviewChars = 25_000

    private static let timestampFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateStyle = .medium
        f.timeStyle = .medium
        return f
    }()

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            previewContent
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)

            Divider()

            metadataBar
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .background(Color.primary.opacity(0.025))
        }
    }

    @ViewBuilder
    private var previewContent: some View {
        switch item.kind {
        case .text:
            let fullText = item.text ?? ""
            let isTruncated = fullText.count > Self.maxPreviewChars
            let shownText = isTruncated ? String(fullText.prefix(Self.maxPreviewChars)) + "\n\n… (preview truncated)" : fullText
            ScrollView {
                Text(shownText)
                    .font(.system(size: 12.5, design: .monospaced))
                    .foregroundStyle(.primary)
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(14)
            }

        case .image:
            VStack {
                if let image {
                    Image(nsImage: image)
                        .resizable()
                        .aspectRatio(contentMode: .fit)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .stroke(Color.primary.opacity(0.12), lineWidth: 1)
                        )
                        .padding(16)
                } else {
                    VStack(spacing: 6) {
                        Image(systemName: "photo")
                            .font(.system(size: 28))
                            .foregroundStyle(.tertiary)
                        Text("Image preview unavailable")
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }

        case .file:
            let paths = item.filePaths ?? []
            ScrollView {
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(paths, id: \.self) { path in
                        HStack(spacing: 10) {
                            Image(nsImage: NSWorkspace.shared.icon(forFile: path))
                                .resizable()
                                .aspectRatio(contentMode: .fit)
                                .frame(width: 24, height: 24)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(URL(fileURLWithPath: path).lastPathComponent)
                                    .font(.system(size: 12.5, weight: .medium))
                                    .lineLimit(1)
                                Text(path)
                                    .font(.system(size: 11, design: .monospaced))
                                    .foregroundStyle(.secondary)
                                    .lineLimit(2)
                                    .textSelection(.enabled)
                            }
                            Spacer()
                        }
                        .padding(8)
                        .background(Color.primary.opacity(0.05))
                        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                    }
                }
                .padding(14)
            }
        }
    }

    private var metadataBar: some View {
        HStack(spacing: 10) {
            if let appPath = item.sourceAppPath, FileManager.default.fileExists(atPath: appPath) {
                Image(nsImage: NSWorkspace.shared.icon(forFile: appPath))
                    .resizable()
                    .aspectRatio(contentMode: .fit)
                    .frame(width: 16, height: 16)
            } else {
                Image(systemName: item.kind.symbolName)
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
            }

            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(item.sourceAppName ?? "Unknown App")
                        .font(.system(size: 11.5, weight: .semibold))
                    Text("•")
                        .foregroundStyle(.tertiary)
                    Text(Self.timestampFormatter.string(from: item.copiedAt))
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                }

                Text(detailSummary)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
            }

            Spacer()

            Button(action: onTogglePin) {
                HStack(spacing: 4) {
                    Image(systemName: item.isPinned ? "pin.fill" : "pin")
                    Text(item.isPinned ? "Pinned" : "Pin")
                }
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(item.isPinned ? .orange : .secondary)
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background((item.isPinned ? Color.orange : Color.primary).opacity(0.1))
                .clipShape(Capsule())
            }
            .buttonStyle(.plain)
        }
    }

    private var detailSummary: String {
        switch item.kind {
        case .text:
            let text = item.text ?? ""
            let lineCount = max(1, text.components(separatedBy: .newlines).count)
            return "\(text.count) characters • \(lineCount) line\(lineCount == 1 ? "" : "s")"
        case .image:
            let dims = (item.imageWidth != nil && item.imageHeight != nil)
                ? "\(item.imageWidth!)×\(item.imageHeight!) px"
                : "Image"
            if let bytes = item.imageByteSize {
                return "\(dims) • \(ByteCountFormatter.string(fromByteCount: Int64(bytes), countStyle: .file))"
            }
            return dims
        case .file:
            let count = item.filePaths?.count ?? 0
            return "\(count) file\(count == 1 ? "" : "s")"
        }
    }
}
