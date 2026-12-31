import Foundation
import SwiftUI

/// Compact artificial horizon matching the Android attitude instrument. Positive pitch lowers
/// the horizon; positive roll (left edge raised / right edge down) rotates it anticlockwise.
struct AttitudeDialView: View {
    let pitch: Double?
    let roll: Double?

    var body: some View {
        Canvas { context, size in
            draw(&context, in: size)
        }
        .frame(width: 96, height: 96)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityText)
    }

    private var validAngles: (pitch: Double, roll: Double)? {
        guard let pitch, let roll, pitch.isFinite, roll.isFinite else { return nil }
        return (pitch, roll)
    }

    private var accessibilityText: String {
        guard let angles = validAngles else { return "姿态仪等待数据" }
        return "姿态仪：俯仰 \(DisplayFormat.fixed(angles.pitch, decimals: 1)) 度，横滚 \(DisplayFormat.fixed(angles.roll, decimals: 1)) 度"
    }

    private func draw(_ context: inout GraphicsContext, in size: CGSize) {
        let cx = size.width / 2.0
        let cy = size.height / 2.0
        let radius = min(size.width, size.height) / 2.0 - 1.5
        guard radius > 0 else { return }
        let center = CGPoint(x: cx, y: cy)
        let circle = Path(ellipseIn: CGRect(x: cx - radius, y: cy - radius, width: radius * 2, height: radius * 2))

        context.fill(circle, with: .color(.brandDark))

        guard let angles = validAngles else {
            drawFixedMarks(&context, center: center, radius: radius)
            drawAircraft(&context, center: center)
            context.stroke(circle, with: .color(.white.opacity(0.14)), lineWidth: 1.4)
            return
        }

        var clipped = context
        clipped.clip(to: circle)

        var horizon = clipped
        horizon.translateBy(x: cx, y: cy)
        // Positive roll is an anticlockwise visual rotation of the horizon in SwiftUI's y-down space.
        horizon.rotate(by: .degrees(-angles.roll))
        let horizonY = CGFloat(min(1.0, max(-1.0, angles.pitch / 90.0))) * radius * 0.92

        var sky = Path()
        sky.addRect(CGRect(x: -radius * 2, y: -radius * 2, width: radius * 4, height: horizonY + radius * 2))
        horizon.fill(sky, with: .color(.dialSky))

        var ground = Path()
        ground.addRect(CGRect(x: -radius * 2, y: horizonY, width: radius * 4, height: radius * 2 - horizonY))
        horizon.fill(ground, with: .color(.dialGround))

        var horizonLine = Path()
        horizonLine.move(to: CGPoint(x: -radius * 1.5, y: horizonY))
        horizonLine.addLine(to: CGPoint(x: radius * 1.5, y: horizonY))
        horizon.stroke(horizonLine, with: .color(.white.opacity(0.9)), lineWidth: 1.6)

        for mark in [-20, -10, 10, 20] {
            let y = horizonY + CGFloat(mark) / 90.0 * radius * 0.92
            let half = radius * (abs(mark) == 20 ? 0.22 : 0.13)
            var ladder = Path()
            ladder.move(to: CGPoint(x: -half, y: y))
            ladder.addLine(to: CGPoint(x: half, y: y))
            horizon.stroke(ladder, with: .color(.white.opacity(0.4)), lineWidth: 1.1)
        }

        drawFixedMarks(&context, center: center, radius: radius)
        drawAircraft(&context, center: center)
        context.stroke(circle, with: .color(.white.opacity(0.14)), lineWidth: 1.4)
    }

    private func drawFixedMarks(_ context: inout GraphicsContext, center: CGPoint, radius: CGFloat) {
        for angle in [-60, -30, -15, 0, 15, 30, 60] {
            let radians = Double(angle) * Double.pi / 180.0
            let inner = radius - (angle == 0 ? 10.0 : 7.0)
            let outer = radius - 3.0
            var tick = Path()
            tick.move(to: CGPoint(
                x: center.x + inner * CGFloat(sin(radians)),
                y: center.y - inner * CGFloat(cos(radians))
            ))
            tick.addLine(to: CGPoint(
                x: center.x + outer * CGFloat(sin(radians)),
                y: center.y - outer * CGFloat(cos(radians))
            ))
            context.stroke(
                tick,
                with: .color(.white.opacity(0.6)),
                style: StrokeStyle(lineWidth: 1.2, lineCap: .round)
            )
        }
    }

    private func drawAircraft(_ context: inout GraphicsContext, center: CGPoint) {
        let wingHalf: CGFloat = 23
        let gap: CGFloat = 6
        let thickness: CGFloat = 4.2
        let leftWing = Path(
            roundedRect: CGRect(x: center.x - wingHalf, y: center.y - thickness / 2, width: wingHalf - gap, height: thickness),
            cornerRadius: thickness / 2
        )
        let rightWing = Path(
            roundedRect: CGRect(x: center.x + gap, y: center.y - thickness / 2, width: wingHalf - gap, height: thickness),
            cornerRadius: thickness / 2
        )
        context.fill(leftWing, with: .color(.white))
        context.fill(rightWing, with: .color(.white))
        let dot = Path(ellipseIn: CGRect(x: center.x - 3.2, y: center.y - 3.2, width: 6.4, height: 6.4))
        context.fill(dot, with: .color(.brandLime))
    }
}
