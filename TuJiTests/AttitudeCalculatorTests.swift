import Foundation
import XCTest
@testable import TuJi

final class AttitudeCalculatorTests: XCTestCase {
    private func rotationVector(
        axisX: Double,
        axisY: Double,
        axisZ: Double,
        angleDegrees: Double
    ) -> [Double] {
        let half = angleDegrees * Double.pi / 360.0
        let s = sin(half)
        return [axisX * s, axisY * s, axisZ * s, cos(half)]
    }

    func testFlatRotationVectorIsIdentity() {
        let result = AttitudeCalculator.fromRotationVector([0, 0, 0, 1])
        XCTAssertNotNil(result)
        XCTAssertEqual(result!.euler.pitchDegrees, 0, accuracy: 1e-7)
        XCTAssertEqual(result!.euler.rollDegrees, 0, accuracy: 1e-7)
        XCTAssertEqual(result!.euler.azimuthDegrees, 0, accuracy: 1e-7)
        XCTAssertEqual(result!.quaternion!.w, 1, accuracy: 1e-9)
    }

    func testRotationVectorSignsMatchTheTxtConvention() {
        let raised = AttitudeCalculator.fromRotationVector(rotationVector(axisX: 1, axisY: 0, axisZ: 0, angleDegrees: 30))!
        XCTAssertEqual(raised.euler.pitchDegrees, 30, accuracy: 1e-5)
        XCTAssertEqual(raised.euler.rollDegrees, 0, accuracy: 1e-5)
        XCTAssertEqual(raised.euler.azimuthDegrees, 0, accuracy: 1e-5)

        let down = AttitudeCalculator.fromRotationVector(rotationVector(axisX: 1, axisY: 0, axisZ: 0, angleDegrees: -25))!
        XCTAssertEqual(down.euler.pitchDegrees, -25, accuracy: 1e-5)

        let rolled = AttitudeCalculator.fromRotationVector(rotationVector(axisX: 0, axisY: 1, axisZ: 0, angleDegrees: 30))!
        XCTAssertEqual(rolled.euler.pitchDegrees, 0, accuracy: 1e-5)
        XCTAssertEqual(rolled.euler.rollDegrees, 30, accuracy: 1e-5)
        XCTAssertEqual(rolled.euler.azimuthDegrees, 0, accuracy: 1e-5)

        let east = AttitudeCalculator.fromRotationVector(rotationVector(axisX: 0, axisY: 0, axisZ: 1, angleDegrees: -90))!
        XCTAssertEqual(east.euler.pitchDegrees, 0, accuracy: 1e-5)
        XCTAssertEqual(east.euler.rollDegrees, 0, accuracy: 1e-5)
        XCTAssertEqual(east.euler.azimuthDegrees, 90, accuracy: 1e-5)
    }

    func testHeadingNormalization() {
        XCTAssertEqual(AttitudeCalculator.normalizeHeading(-0.0), 0.0)
        XCTAssertEqual(AttitudeCalculator.normalizeHeading(360), 0.0)
        XCTAssertEqual(AttitudeCalculator.normalizeHeading(-90), 270.0)
        XCTAssertEqual(AttitudeCalculator.normalizeHeading(720.5), 0.5, accuracy: 1e-9)
        XCTAssertEqual(AttitudeCalculator.normalizeSignedDegrees(350), -10.0, accuracy: 1e-9)
        XCTAssertEqual(AttitudeCalculator.normalizeSignedDegrees(-190), 170.0, accuracy: 1e-9)
    }

    func testAccelerometerMagnetometerFallbackMatchesFusedOrientation() {
        let g = 9.81
        let inclination = 50.0 * Double.pi / 180.0
        let field = 50.0

        let flat = AttitudeCalculator.fromAccelMag(
            accel: [0, 0, g],
            mag: [0, field * cos(inclination), -field * sin(inclination)]
        )!
        XCTAssertEqual(flat.euler.pitchDegrees, 0, accuracy: 1e-3)
        XCTAssertEqual(flat.euler.rollDegrees, 0, accuracy: 1e-3)
        XCTAssertEqual(flat.euler.azimuthDegrees, 0, accuracy: 1e-3)
        XCTAssertNil(flat.quaternion)

        let raised = 30.0 * Double.pi / 180.0
        let raisedResult = AttitudeCalculator.fromAccelMag(
            accel: [0, g * sin(raised), g * cos(raised)],
            mag: [0, field * cos(inclination + raised), -field * sin(inclination + raised)]
        )!
        XCTAssertEqual(raisedResult.euler.pitchDegrees, 30, accuracy: 1e-3)
        XCTAssertEqual(raisedResult.euler.rollDegrees, 0, accuracy: 1e-3)
        XCTAssertEqual(raisedResult.euler.azimuthDegrees, 0, accuracy: 1e-3)

        let rolled = AttitudeCalculator.fromAccelMag(
            accel: [-g * sin(raised), 0, g * cos(raised)],
            mag: [
                field * sin(inclination) * sin(raised),
                field * cos(inclination),
                -field * sin(inclination) * cos(raised),
            ]
        )!
        XCTAssertEqual(rolled.euler.pitchDegrees, 0, accuracy: 1e-3)
        XCTAssertEqual(rolled.euler.rollDegrees, 30, accuracy: 1e-3)
        XCTAssertEqual(rolled.euler.azimuthDegrees, 0, accuracy: 1e-3)
    }

    func testInvalidSensorInputsReturnNil() {
        XCTAssertNil(AttitudeCalculator.fromRotationVector([0, 0, 0, 0]))
        XCTAssertNil(AttitudeCalculator.fromRotationVector([0, 0, 0]))
        XCTAssertNil(AttitudeCalculator.fromAccelMag(accel: [0, 0, 0], mag: [0, 20, -40]))
        XCTAssertNil(AttitudeCalculator.fromAccelMag(accel: [0, 0, 9.81], mag: [0, 0, 0]))
        XCTAssertNil(AttitudeCalculator.fromAccelMag(accel: [0, 0, 9.81], mag: [0, 0, -40]))
    }

    func testCoreMotionNorthWestUpQuaternionIsConvertedToEnu() {
        let half = sqrt(0.5)

        // CoreMotion flat, top pointing north: NWU -> device is -90° about Z.
        let north = AttitudeCalculator.fromCoreMotionQuaternion(w: half, x: 0, y: 0, z: -half)!
        XCTAssertEqual(north.euler.pitchDegrees, 0, accuracy: 1e-6)
        XCTAssertEqual(north.euler.rollDegrees, 0, accuracy: 1e-6)
        XCTAssertEqual(north.euler.azimuthDegrees, 0, accuracy: 1e-6)
        XCTAssertEqual(north.quaternion!.w, 1, accuracy: 1e-6)

        // Top pointing east is 180° about Z in NWU; ENU yaw must be 90°.
        let east = AttitudeCalculator.fromCoreMotionQuaternion(w: 0, x: 0, y: 0, z: 1)!
        XCTAssertEqual(east.euler.pitchDegrees, 0, accuracy: 1e-6)
        XCTAssertEqual(east.euler.rollDegrees, 0, accuracy: 1e-6)
        XCTAssertEqual(east.euler.azimuthDegrees, 90, accuracy: 1e-6)

        // Starting from the flat/top-north pose, tilting the top up 30° about the device X axis
        // is q_cm = q_cm(flat) * q_x(30°). The ENU result must be the same +30° pitch.
        let c = cos(raisedHalf(30))
        let s = sin(raisedHalf(30))
        let raised = AttitudeCalculator.fromCoreMotionQuaternion(
            w: half * c, x: half * s, y: -half * s, z: -half * c
        )!
        XCTAssertEqual(raised.euler.pitchDegrees, 30, accuracy: 1e-5)
        XCTAssertEqual(raised.euler.rollDegrees, 0, accuracy: 1e-5)
        XCTAssertEqual(raised.euler.azimuthDegrees, 0, accuracy: 1e-5)
    }

    private func raisedHalf(_ degrees: Double) -> Double {
        degrees * Double.pi / 360.0
    }
}
