import SwiftUI
import UIKit

/// Alarm-clock style wheel. A new wheel selection is applied immediately; "完成" only closes.
///
/// The picker deliberately does not observe `TrackingEngine`: persisting a selection publishes a
/// change on the engine, and invalidating a SwiftUI `Picker(.wheel)` during its deceleration used
/// to snap the wheel back and make multiple intervals impossible to reach. A native UIPickerView
/// owns its scrolling state and is only asked to select a row when the selection differs.
struct IntervalPickerSheet: View {
    @Environment(\.dismiss) private var dismiss
    @State private var selectedMillis: Int64
    private let onSelect: (Int64) -> Void

    init(initialMillis: Int64, onSelect: @escaping (Int64) -> Void) {
        self.onSelect = onSelect
        _selectedMillis = State(initialValue: RecordInterval.sanitize(initialMillis))
    }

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

            IntervalWheelPicker(options: RecordInterval.options, selection: $selectedMillis)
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
        .onChange(of: selectedMillis) { newValue in
            onSelect(newValue)
        }
        .presentationDetents([.height(440)])
        .presentationDragIndicator(.hidden)
    }
}

/// Native wheel that keeps its own scroll position while SwiftUI re-renders the surrounding sheet.
private struct IntervalWheelPicker: UIViewRepresentable {
    let options: [Int64]
    @Binding var selection: Int64

    func makeCoordinator() -> Coordinator {
        Coordinator(self)
    }

    func makeUIView(context: Context) -> UIPickerView {
        let picker = UIPickerView()
        picker.dataSource = context.coordinator
        picker.delegate = context.coordinator
        picker.backgroundColor = .clear
        picker.accessibilityIdentifier = "tuji.interval.wheel"
        if let row = options.firstIndex(of: selection) {
            picker.selectRow(row, inComponent: 0, animated: false)
        }
        return picker
    }

    func updateUIView(_ picker: UIPickerView, context: Context) {
        context.coordinator.parent = self
        guard let row = options.firstIndex(of: selection),
              picker.selectedRow(inComponent: 0) != row else { return }
        picker.selectRow(row, inComponent: 0, animated: false)
    }

    final class Coordinator: NSObject, UIPickerViewDataSource, UIPickerViewDelegate {
        var parent: IntervalWheelPicker

        init(_ parent: IntervalWheelPicker) {
            self.parent = parent
        }

        func numberOfComponents(in pickerView: UIPickerView) -> Int {
            1
        }

        func pickerView(_ pickerView: UIPickerView, numberOfRowsInComponent component: Int) -> Int {
            parent.options.count
        }

        func pickerView(_ pickerView: UIPickerView, rowHeightForComponent component: Int) -> CGFloat {
            42
        }

        func pickerView(
            _ pickerView: UIPickerView,
            viewForRow row: Int,
            forComponent component: Int,
            reusing view: UIView?
        ) -> UIView {
            let label: UILabel
            if let existing = view as? UILabel {
                label = existing
            } else {
                label = UILabel()
                label.textAlignment = .center
                label.adjustsFontSizeToFitWidth = true
                label.minimumScaleFactor = 0.8
                label.font = UIFont.monospacedDigitSystemFont(ofSize: 21, weight: .semibold)
                label.textColor = UIColor(red: 21.0 / 255.0, green: 42.0 / 255.0, blue: 36.0 / 255.0, alpha: 1.0)
                label.backgroundColor = .clear
            }
            guard parent.options.indices.contains(row) else { return label }
            let millis = parent.options[row]
            label.text = "\(RecordInterval.secondsLabel(millis)) 秒"
            label.accessibilityLabel = RecordInterval.dialogLabel(millis)
            return label
        }

        func pickerView(_ pickerView: UIPickerView, didSelectRow row: Int, inComponent component: Int) {
            guard parent.options.indices.contains(row) else { return }
            let newValue = parent.options[row]
            if parent.selection != newValue {
                parent.selection = newValue
            }
        }
    }
}
