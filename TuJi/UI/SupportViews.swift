import Foundation
import SwiftUI
import UniformTypeIdentifiers

extension View {
    /// White rounded card used by the record, GNSS, IMU and timeline sections.
    func tujiCard(stroke: Color = .cardStroke) -> some View {
        self
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.surfaceCard)
            .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 24, style: .continuous)
                    .stroke(stroke, lineWidth: 1)
            )
    }
}

struct SheetHandle: View {
    var body: some View {
        Capsule()
            .fill(Color(hex: 0xD8E1DB))
            .frame(width: 36, height: 4)
            .accessibilityHidden(true)
    }
}

struct TagView: View {
    let text: String

    var body: some View {
        Text(text)
            .font(.system(size: 10, weight: .bold))
            .foregroundColor(.brandTeal)
            .lineLimit(1)
            .padding(.horizontal, 8)
            .padding(.vertical, 5)
            .background(Color.brandTealSoft)
            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
    }
}

/// Main action button used throughout the record card, sheets and map CTA.
struct TujiButton: View {
    enum Kind: Equatable {
        case primary
        case accent
        case outline
        case text
    }

    let title: String
    var systemImage: String?
    var kind: Kind = .primary
    var fullWidth: Bool = true
    var height: CGFloat?
    var fontSize: CGFloat = 14
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                if let systemImage {
                    Image(systemName: systemImage)
                        .font(.system(size: min(fontSize + 4, 19), weight: .semibold))
                }
                Text(title)
                    .font(.system(size: fontSize, weight: .bold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
            }
            .foregroundColor(foregroundColor)
            .padding(.horizontal, horizontalPadding)
            .frame(maxWidth: fullWidth ? .infinity : nil, minHeight: resolvedHeight, maxHeight: resolvedHeight)
            .background(backgroundColor)
            .overlay(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .stroke(strokeColor, lineWidth: kind == .outline ? 1 : 0)
            )
            .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
    }

    private var resolvedHeight: CGFloat {
        if let height { return height }
        return kind == .text ? 44 : 50
    }

    private var cornerRadius: CGFloat {
        kind == .text ? 14 : 16
    }

    private var horizontalPadding: CGFloat {
        switch kind {
        case .text: return 12
        case .outline: return 16
        case .primary, .accent: return 18
        }
    }

    private var foregroundColor: Color {
        switch kind {
        case .primary, .accent: return .white
        case .outline: return .brandDark
        case .text: return .brandTeal
        }
    }

    private var backgroundColor: Color {
        switch kind {
        case .primary: return .brandTeal
        case .accent: return .accentDark
        case .outline: return .surfaceCard
        case .text: return .clear
        }
    }

    private var strokeColor: Color {
        switch kind {
        case .outline: return .cardStroke
        case .primary, .accent, .text: return .clear
        }
    }
}

struct IconActionButton: View {
    let systemName: String
    let color: Color
    let accessibilityLabel: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: 17, weight: .semibold))
                .foregroundColor(color)
                .frame(width: 36, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(accessibilityLabel)
    }
}

struct ShareItem: Identifiable {
    let id = UUID()
    let url: URL
}

struct ShareSheet: UIViewControllerRepresentable {
    let url: URL

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: [url], applicationActivities: nil)
    }

    func updateUIViewController(_ uiViewController: UIActivityViewController, context: Context) {}
}

/// Minimal FileDocument used by SwiftUI's `.fileExporter` to copy a TXT to the Files app.
struct TxtFileDocument: FileDocument {
    static var readableContentTypes: [UTType] { [.plainText] }

    var data: Data

    init(data: Data = Data()) {
        self.data = data
    }

    init(fileURL: URL) throws {
        self.data = try Data(contentsOf: fileURL)
    }

    init(configuration: ReadConfiguration) throws {
        self.data = configuration.file.regularFileContents ?? Data()
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: data)
    }
}
