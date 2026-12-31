import Foundation
import SwiftUI
import UniformTypeIdentifiers

struct RecordingsSheetView: View {
    @EnvironmentObject private var engine: TrackingEngine
    @Environment(\.dismiss) private var dismiss

    @State private var showImporter = false
    @State private var shareItem: ShareItem?
    @State private var exportFile: RecordedFile?
    @State private var exportDocument = TxtFileDocument()
    @State private var showExporter = false
    @State private var pendingDelete: RecordedFile?
    @State private var feedbackMessage: String?

    var body: some View {
        VStack(spacing: 0) {
            SheetHandle()
                .padding(.top, 6)

            HStack(alignment: .center) {
                Text("记录文件")
                    .font(.system(size: 20, weight: .bold))
                    .foregroundColor(.textPrimary)
                Spacer()
                TagView(text: "\(engine.recordings.count) 个文件")
            }
            .padding(.top, 15)

            Text("点击文件在地图上显示轨迹；右侧按钮可分享、导出或删除。")
                .font(.system(size: 11))
                .foregroundColor(.textSecondary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.top, 5)

            TujiButton(title: "从系统文件选择 TXT…", systemImage: "map", kind: .outline, height: 44) {
                showImporter = true
            }
            .padding(.top, 12)

            if let feedbackMessage {
                Text(feedbackMessage)
                    .font(.system(size: 11, weight: .bold))
                    .foregroundColor(.accentDark)
                    .padding(.top, 8)
            }

            if engine.recordings.isEmpty {
                Text("还没有保存的记录\n点击主页的“开始记录”，完成后会出现在这里")
                    .font(.system(size: 13))
                    .foregroundColor(.textSecondary)
                    .multilineTextAlignment(.center)
                    .lineSpacing(4)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 40)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView(.vertical, showsIndicators: false) {
                    LazyVStack(spacing: 9) {
                        ForEach(engine.recordings) { file in
                            RecordingRowView(
                                file: file,
                                onLoad: {
                                    engine.loadTrack(from: file)
                                    dismiss()
                                },
                                onShare: { share(file) },
                                onExport: { export(file) },
                                onDelete: { pendingDelete = file }
                            )
                        }
                    }
                    .padding(.top, 10)
                    .padding(.bottom, 4)
                }
                .frame(maxHeight: .infinity)
            }

            TujiButton(title: "完成", kind: .text) {
                dismiss()
            }
            .padding(.top, 4)
        }
        .padding(.horizontal, 20)
        .padding(.bottom, 12)
        .onAppear {
            engine.refreshRecordings()
        }
        .presentationDetents([.large])
        .presentationDragIndicator(.hidden)
        .fileImporter(
            isPresented: $showImporter,
            allowedContentTypes: [.plainText],
            allowsMultipleSelection: false
        ) { result in
            switch result {
            case .success(let urls):
                if let url = urls.first {
                    engine.loadTrackFromExternalURL(url)
                    dismiss()
                }
            case .failure(let error):
                if (error as NSError).code != NSUserCancelledError {
                    feedbackMessage = "选择文件失败：\(error.localizedDescription)"
                }
            }
        }
        .sheet(item: $shareItem) { item in
            ShareSheet(url: item.url)
        }
        .fileExporter(
            isPresented: $showExporter,
            document: exportDocument,
            contentType: .plainText,
            defaultFilename: exportFile?.fileURL.deletingPathExtension().lastPathComponent ?? "GNSS_IMU"
        ) { result in
            switch result {
            case .success:
                feedbackMessage = nil
            case .failure(let error):
                if (error as NSError).code != NSUserCancelledError {
                    feedbackMessage = "导出失败：\(error.localizedDescription)"
                }
            }
        }
        .confirmationDialog(
            "删除这条记录？",
            isPresented: Binding(
                get: { pendingDelete != nil },
                set: { presented in if !presented { pendingDelete = nil } }
            ),
            titleVisibility: .visible,
            presenting: pendingDelete
        ) { file in
            Button("删除", role: .destructive) {
                if engine.deleteRecording(file) {
                    feedbackMessage = nil
                }
                pendingDelete = nil
            }
            Button("取消", role: .cancel) {
                pendingDelete = nil
            }
        } message: { file in
            Text("将永久删除“\(file.name)”，删除后无法恢复。")
        }
    }

    private func share(_ file: RecordedFile) {
        guard FileManager.default.fileExists(atPath: file.fileURL.path) else {
            feedbackMessage = "记录文件不存在或已被删除"
            engine.refreshRecordings()
            return
        }
        shareItem = ShareItem(url: file.fileURL)
    }

    private func export(_ file: RecordedFile) {
        do {
            exportDocument = try TxtFileDocument(fileURL: file.fileURL)
            exportFile = file
            showExporter = true
        } catch {
            feedbackMessage = "导出失败：\(error.localizedDescription)"
        }
    }
}

private struct RecordingRowView: View {
    let file: RecordedFile
    let onLoad: () -> Void
    let onShare: () -> Void
    let onExport: () -> Void
    let onDelete: () -> Void

    var body: some View {
        HStack(spacing: 0) {
            Button(action: onLoad) {
                HStack(spacing: 10) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .fill(Color.brandTealSoft)
                            .frame(width: 42, height: 42)
                        Image(systemName: "doc.text.fill")
                            .font(.system(size: 18, weight: .semibold))
                            .foregroundColor(.brandTeal)
                    }
                    VStack(alignment: .leading, spacing: 3) {
                        Text(file.name)
                            .font(.system(size: 12, weight: .bold, design: .monospaced))
                            .foregroundColor(.textPrimary)
                            .lineLimit(1)
                            .truncationMode(.middle)
                        Text(metaText)
                            .font(.system(size: 10))
                            .foregroundColor(.textSecondary)
                            .lineLimit(1)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("加载 \(file.name)")

            IconActionButton(
                systemName: "square.and.arrow.up",
                color: .brandTeal,
                accessibilityLabel: "分享 \(file.name)",
                action: onShare
            )
            IconActionButton(
                systemName: "arrow.down.doc",
                color: .brandTeal,
                accessibilityLabel: "导出 \(file.name)",
                action: onExport
            )
            IconActionButton(
                systemName: "trash",
                color: .accentDark,
                accessibilityLabel: "删除 \(file.name)",
                action: onDelete
            )
        }
        .padding(.leading, 11)
        .padding(.trailing, 4)
        .padding(.vertical, 8)
        .background(Color.surfaceSoft)
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .stroke(Color.cardStroke, lineWidth: 1)
        )
    }

    private var metaText: String {
        let modifiedMillis = Int64((file.modified.timeIntervalSince1970 * 1_000.0).rounded())
        return "\(TimeFormat.listTime(modifiedMillis)) · \(DisplayFormat.fileSize(file.sizeBytes))"
    }
}
