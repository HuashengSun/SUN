import SwiftUI

struct RecordCardView: View {
    @EnvironmentObject private var engine: TrackingEngine
    let onRecord: () -> Void
    let onInterval: () -> Void
    let onTrack: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .center, spacing: 10) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(statusTitle)
                        .font(.system(size: 17, weight: .bold))
                        .foregroundColor(engine.recording ? .accentDark : .textPrimary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                    Text(subtitle)
                        .font(.system(size: 11))
                        .foregroundColor(.textSecondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                VStack(alignment: .trailing, spacing: 0) {
                    Text(DisplayFormat.grouped(engine.sampleCount))
                        .font(.system(size: 20, weight: .bold, design: .monospaced))
                        .foregroundColor(.brandDark)
                        .lineLimit(1)
                    Text("样本行")
                        .font(.system(size: 10))
                        .foregroundColor(.textSecondary)
                }
            }

            HStack(spacing: 0) {
                Image(systemName: "clock")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundColor(.brandTeal)
                Text("保存间隔")
                    .font(.system(size: 12))
                    .foregroundColor(.textSecondary)
                    .padding(.leading, 7)
                Spacer(minLength: 8)
                Button(action: onInterval) {
                    HStack(spacing: 2) {
                        Text(RecordInterval.label(engine.activeIntervalMillis))
                            .font(.system(size: 12, weight: .bold))
                            .foregroundColor(.brandDark)
                        Image(systemName: "chevron.down")
                            .font(.system(size: 10, weight: .bold))
                            .foregroundColor(.brandTeal)
                    }
                    .padding(.leading, 11)
                    .padding(.trailing, 8)
                    .frame(height: 36)
                    .background(Color.brandTealSoft)
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("保存间隔，\(RecordInterval.label(engine.activeIntervalMillis))")
            }
            .frame(minHeight: 40)
            .padding(.top, 7)

            HStack(spacing: 8) {
                TujiButton(
                    title: engine.recording ? "停止并保存" : "开始记录",
                    systemImage: engine.recording ? "stop.fill" : "play.fill",
                    kind: engine.recording ? .accent : .primary,
                    action: onRecord
                )
                TujiButton(
                    title: engine.loadedTrack != nil ? "退出轨迹" : "加载轨迹",
                    systemImage: "map",
                    kind: .outline,
                    fullWidth: false,
                    action: onTrack
                )
            }
            .padding(.top, 7)
        }
        .tujiCard(stroke: engine.recording ? .accent : .cardStroke)
    }

    private var statusTitle: String {
        engine.recording ? "正在记录 \(TimeFormat.duration(engine.durationMillis))" : "准备就绪"
    }

    private var subtitle: String {
        if engine.recording { return engine.currentFileName ?? "GNSS 与 IMU 同步快照" }
        if engine.isLoadingTrack { return "正在读取轨迹…" }
        return "GNSS 与 IMU 同步快照 · 点击开始新的记录"
    }
}
