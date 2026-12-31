import SwiftUI

/// Alarm-clock style wheel. A new wheel selection is applied immediately; "完成" only closes.
struct IntervalPickerSheet: View {
    @EnvironmentObject private var engine: TrackingEngine
    @Environment(\.dismiss) private var dismiss
    @State private var selectedMillis: Int64 = RecordInterval.defaultMillis

    var body: some View {
        VStack(spacing: 0) {
            SheetHandle()
                .padding(.top, 6)

            Text("保存间隔")
                .font(.system(size: 20, weight: .bold))
                .foregroundColor(.textPrimary)
                .padding(.top, 14)

            Text("上下滑动滚轮选择，选到即生效，无需确认\n记录中修改也会立即生效，并从此重新计时")
                .font(.system(size: 11))
                .foregroundColor(.textSecondary)
                .multilineTextAlignment(.center)
                .lineSpacing(2)
                .padding(.top, 4)
                .padding(.horizontal, 22)

            Picker("保存间隔", selection: $selectedMillis) {
                ForEach(RecordInterval.options, id: \.self) { millis in
                    Text(RecordInterval.secondsLabel(millis))
                        .tag(millis)
                }
            }
            .pickerStyle(.wheel)
            .frame(height: 190)
            .clipped()
            .padding(.top, 6)

            Text("每 \(RecordInterval.secondsLabel(selectedMillis)) 秒保存一行（约 \(RecordInterval.frequencyLabel(selectedMillis)) Hz）")
                .font(.system(size: 11, weight: .bold))
                .foregroundColor(.brandTeal)
                .padding(.top, 2)

            TujiButton(title: "完成", systemImage: "checkmark", kind: .primary) {
                dismiss()
            }
            .padding(.top, 14)
        }
        .padding(.horizontal, 22)
        .padding(.bottom, 12)
        .onAppear {
            selectedMillis = engine.activeIntervalMillis
        }
        .onChange(of: selectedMillis) { newValue in
            engine.updateSaveInterval(newValue)
        }
        .presentationDetents([.height(440)])
        .presentationDragIndicator(.hidden)
    }
}
