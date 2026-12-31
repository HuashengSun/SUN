import Foundation
import SwiftUI
import UniformTypeIdentifiers

struct SavedSheetView: View {
    @EnvironmentObject private var engine: TrackingEngine
    @Environment(\.dismiss) private var dismiss
    let summary: RecordingSummary

    @State private var shareItem: ShareItem?
    @State private var exportDocument = TxtFileDocument()
    @State private var showExporter = false
    @State private var feedbackMessage: String?
    @State private var feedbackIsError = false

    var body: some View {
        ScrollView(.vertical, showsIndicators: false) {
            VStack(spacing: 0) {
                SheetHandle()
                    .padding(.top, 6)

                ZStack {
                    Circle()
                        .fill(Color.brandTealSoft)
                        .frame(width: 62, height: 62)
                    Image(systemName: "checkmark")
                        .font(.system(size: 28, weight: .bold))
                        .foregroundColor(.brandTeal)
                }
                .padding(.top, 15)
                .accessibilityLabel("保存成功")

                Text("记录已保存")
                    .font(.system(size: 20, weight: .bold))
                    .foregroundColor(.textPrimary)
                    .padding(.top, 12)

                Text("TXT 已写入应用记录目录，可分享或导出到其他位置。")
                    .font(.system(size: 11))
                    .foregroundColor(.textSecondary)
                    .multilineTextAlignment(.center)
                    .lineSpacing(2)
                    .padding(.top, 5)

                Text(summaryMeta)
                    .font(.system(size: 11, weight: .bold))
                    .foregroundColor(.brandTeal)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .background(Color.brandTealSoft)
                    .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                    .padding(.top, 12)

                pathBox
                    .padding(.top, 14)

                TujiButton(title: "分享 TXT", systemImage: "square.and.arrow.up", kind: .primary) {
                    shareSummary()
                }
                .padding(.top, 15)

                TujiButton(title: "导出到…", systemImage: "arrow.down.doc", kind: .outline) {
                    prepareExport()
                }
                .padding(.top, 9)

                if let feedbackMessage {
                    Text(feedbackMessage)
                        .font(.system(size: 11, weight: .bold))
                        .foregroundColor(feedbackIsError ? .accentDark : .brandTeal)
                        .multilineTextAlignment(.center)
                        .padding(.top, 10)
                }

                TujiButton(title: "完成", kind: .text) {
                    dismiss()
                }
                .padding(.top, 3)
            }
            .padding(.horizontal, 22)
            .padding(.bottom, 12)
        }
        .presentationDetents([.fraction(0.84), .large])
        .presentationDragIndicator(.hidden)
        .sheet(item: $shareItem) { item in
            ShareSheet(url: item.url)
        }
        .fileExporter(
            isPresented: $showExporter,
            document: exportDocument,
            contentType: .plainText,
            defaultFilename: summary.fileURL.deletingPathExtension().lastPathComponent
        ) { result in
            switch result {
            case .success(let url):
                feedbackIsError = false
                feedbackMessage = "已导出 \(url.lastPathComponent)"
            case .failure(let error):
                if (error as NSError).code != NSUserCancelledError {
                    feedbackIsError = true
                    feedbackMessage = "导出失败：\(error.localizedDescription)"
                }
            }
        }
        .onDisappear {
            engine.clearSavedSummary()
        }
    }

    private var summaryMeta: String {
        "\(DisplayFormat.grouped(summary.rowCount)) 行样本 · 时长 \(TimeFormat.duration(summary.durationMillis)) · \(DisplayFormat.fileSize(summary.sizeBytes))"
    }

    private var pathBox: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("文件位置")
                .font(.system(size: 10))
                .kerning(0.5)
                .foregroundColor(.textSecondary)
            Text(summary.fileName)
                .font(.system(size: 12, weight: .bold, design: .monospaced))
                .foregroundColor(.textPrimary)
                .lineLimit(1)
                .truncationMode(.middle)
                .padding(.top, 4)
            Text(summary.fileURL.path)
                .font(.system(size: 10))
                .foregroundColor(.textSecondary)
                .lineLimit(2)
                .truncationMode(.middle)
                .padding(.top, 4)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.surfaceSoft)
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .stroke(Color.cardStroke, lineWidth: 1)
        )
    }

    private func shareSummary() {
        guard FileManager.default.fileExists(atPath: summary.fileURL.path) else {
            feedbackIsError = true
            feedbackMessage = "记录文件不存在或已被删除"
            return
        }
        shareItem = ShareItem(url: summary.fileURL)
    }

    private func prepareExport() {
        do {
            exportDocument = try TxtFileDocument(fileURL: summary.fileURL)
            showExporter = true
        } catch {
            feedbackIsError = true
            feedbackMessage = "导出失败：\(error.localizedDescription)"
        }
    }
}
