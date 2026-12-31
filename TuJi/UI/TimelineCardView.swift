import SwiftUI

struct TimelineCardView: View {
    @EnvironmentObject private var engine: TrackingEngine

    var body: some View {
        if let track = engine.loadedTrack {
            timelineContent(track)
        }
    }

    private func timelineContent(_ track: LoadedTrack) -> some View {
        let index = track.timeline.pointIndexAt(progress: engine.loadedProgress)
        let count = track.points.count

        return VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 7) {
                Image(systemName: "clock.arrow.circlepath")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundColor(.trackBlue)
                Text("轨迹时间轴")
                    .font(.system(size: 14, weight: .bold))
                    .foregroundColor(.textPrimary)
                Spacer(minLength: 8)
                if track.timeline.hasTimeAxis {
                    Text("\(index + 1) / \(count) 点")
                        .font(.system(size: 10, design: .monospaced))
                        .foregroundColor(.textSecondary)
                }
            }
            .padding(.bottom, 5)

            HStack(alignment: .bottom, spacing: 8) {
                Text(currentTimeText(track, index: index, count: count))
                    .font(.system(size: 18, weight: .bold, design: .monospaced))
                    .foregroundColor(.textPrimary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.68)
                Spacer(minLength: 4)
                Text(hintText(track))
                    .font(.system(size: 10))
                    .foregroundColor(.textSecondary)
                    .multilineTextAlignment(.trailing)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
            }

            TimelineSlider(
                progress: Binding(
                    get: { engine.loadedProgress },
                    set: { engine.setLoadedProgress($0) }
                ),
                bubbleText: bubbleText(track, index: index, count: count)
            )
            .frame(height: 58)
            .padding(.top, 4)

            HStack {
                Text(startText(track))
                    .font(.system(size: 10, design: .monospaced))
                    .foregroundColor(.textSecondary)
                Spacer()
                Text(endText(track))
                    .font(.system(size: 10, design: .monospaced))
                    .foregroundColor(.textSecondary)
            }
            .padding(.top, 1)

            Text("从起点已移动 \(DisplayFormat.groupedDistance(track.timeline.distanceAtProgress(engine.loadedProgress))) 米")
                .font(.system(size: 11, weight: .bold))
                .foregroundColor(.brandTeal)
                .padding(.top, 4)
        }
        .tujiCard()
    }

    private func currentTimeText(_ track: LoadedTrack, index: Int, count: Int) -> String {
        if track.timeline.hasTimeAxis, let time = track.timeline.timeAtPoint(index: index) {
            return TimeFormat.dateTimeSeconds(time)
        }
        return "第 \(index + 1) / \(count) 个定位点"
    }

    private func bubbleText(_ track: LoadedTrack, index: Int, count: Int) -> String {
        if track.timeline.hasTimeAxis, let time = track.timeline.timeAtPoint(index: index) {
            return TimeFormat.clockTime(time)
        }
        return "第 \(index + 1) / \(count) 个定位点"
    }

    private func hintText(_ track: LoadedTrack) -> String {
        track.timeline.hasTimeAxis ? "拖动查看截至此刻的轨迹" : "文件无时间信息，按定位点顺序回放"
    }

    private func startText(_ track: LoadedTrack) -> String {
        guard track.timeline.hasTimeAxis, let start = track.timeline.startUtcMillis else { return "起点" }
        return TimeFormat.listTime(start)
    }

    private func endText(_ track: LoadedTrack) -> String {
        guard track.timeline.hasTimeAxis, let end = track.timeline.endUtcMillis else { return "终点" }
        return TimeFormat.listTime(end)
    }
}

/// Custom slider with a time/point bubble directly above the thumb, matching the Android timeline.
private struct TimelineSlider: View {
    @Binding var progress: Double
    let bubbleText: String
    @State private var isDragging = false

    private let trackInset: CGFloat = 13
    private let bubbleWidth: CGFloat = 136

    var body: some View {
        GeometryReader { geometry in
            let width = max(geometry.size.width, 1)
            let usable = max(width - trackInset * 2, 1)
            let clampedProgress = min(1.0, max(0.0, progress))
            let thumbX = trackInset + CGFloat(clampedProgress) * usable
            let activeWidth = max(0, thumbX - trackInset)
            let maximumBubbleX = max(width - bubbleWidth / 2, bubbleWidth / 2)
            let bubbleX = min(max(thumbX, bubbleWidth / 2), maximumBubbleX)

            ZStack(alignment: .topLeading) {
                Capsule()
                    .fill(Color.brandTealSoft)
                    .frame(width: usable, height: 4)
                    .position(x: width / 2, y: 42)

                Capsule()
                    .fill(Color.trackBlue)
                    .frame(width: activeWidth, height: 4)
                    .position(x: trackInset + activeWidth / 2, y: 42)

                if isDragging {
                    Circle()
                        .fill(Color.trackBlue.opacity(0.18))
                        .frame(width: 40, height: 40)
                        .position(x: thumbX, y: 42)
                }

                Text(bubbleText)
                    .font(.system(size: 11, weight: .bold, design: .monospaced))
                    .foregroundColor(.white)
                    .lineLimit(1)
                    .minimumScaleFactor(0.78)
                    .padding(.horizontal, 8)
                    .frame(width: bubbleWidth, height: 24)
                    .background(Capsule().fill(Color.trackBlue))
                    .position(x: bubbleX, y: 13)

                Circle()
                    .fill(Color.trackBlue)
                    .frame(width: 26, height: 26)
                    .overlay(Circle().stroke(Color.white, lineWidth: 3))
                    .shadow(color: Color.trackBlue.opacity(0.25), radius: 3, x: 0, y: 1)
                    .position(x: thumbX, y: 42)
            }
            .frame(width: width, height: 58)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { value in
                        isDragging = true
                        updateProgress(x: value.location.x, width: width)
                    }
                    .onEnded { value in
                        updateProgress(x: value.location.x, width: width)
                        isDragging = false
                    }
            )
        }
        .frame(height: 58)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("轨迹时间轴")
        .accessibilityValue(bubbleText)
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment:
                progress = min(1.0, progress + 0.02)
            case .decrement:
                progress = max(0.0, progress - 0.02)
            @unknown default:
                break
            }
        }
    }

    private func updateProgress(x: CGFloat, width: CGFloat) {
        let usable = max(width - trackInset * 2, 1)
        let value = (x - trackInset) / usable
        progress = Double(min(1.0, max(0.0, value)))
    }
}
