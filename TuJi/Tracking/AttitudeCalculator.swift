import Foundation

struct EulerAngles: Equatable {
    let pitchDegrees: Double
    let rollDegrees: Double
    let azimuthDegrees: Double
}

struct AttitudeMath: Equatable {
    let euler: EulerAngles
    let quaternion: Quaternion?
}

/// Pure-math orientation helpers.
///
/// The rotation matrix `R` maps vectors from device coordinates into an East-North-Up (ENU)
/// world frame. This matches Android's rotation vector and lets the TXT convention stay stable:
///  - pitch: top edge raised is positive, top edge down-tilted is negative; flat = 0, upright ≈ +90.
///  - roll: left edge raised (right edge down) is positive.
///  - yaw: clockwise from magnetic north to the device's +Y (top) axis, in [0, 360).
enum AttitudeCalculator {
    private static let sqrtHalf = sqrt(0.5)

    static func fromRotationVector(_ values: [Double]) -> AttitudeMath? {
        guard values.count >= 4 else { return nil }
        let x = values[0], y = values[1], z = values[2], w = values[3]
        guard x.isFinite, y.isFinite, z.isFinite, w.isFinite else { return nil }
        let norm = sqrt(w * w + x * x + y * y + z * z)
        guard norm.isFinite, norm > 1e-6 else { return nil }
        let q = Quaternion(w: w / norm, x: x / norm, y: y / norm, z: z / norm)
        return AttitudeMath(
            euler: eulerFromRotationMatrix(rotationMatrixFromQuaternion(q)),
            quaternion: q
        )
    }

    /// Converts a CoreMotion `CMAttitude.quaternion` into the app's device-to-ENU convention.
    ///
    /// CoreMotion's `.xMagneticNorthZVertical` reference frame is North-West-Up: +X is magnetic
    /// north, +Y is west, +Z is up. CoreMotion describes the device relative to that frame with the
    /// same device-to-reference convention as Android's rotation vector. Rotating the reference
    /// axes by +90° about Z changes NWU into ENU, hence q_ENU = q_z(+90°) * q_CoreMotion.
    static func fromCoreMotionQuaternion(w: Double, x: Double, y: Double, z: Double) -> AttitudeMath? {
        guard w.isFinite, x.isFinite, y.isFinite, z.isFinite else { return nil }
        let norm = sqrt(w * w + x * x + y * y + z * z)
        guard norm.isFinite, norm > 1e-6 else { return nil }
        let cw = w / norm, cx = x / norm, cy = y / norm, cz = z / norm
        // Hamilton product q_s * q_cm, where q_s = (sqrt(1/2), 0, 0, sqrt(1/2)).
        let ew = sqrtHalf * cw - sqrtHalf * cz
        let ex = sqrtHalf * cx - sqrtHalf * cy
        let ey = sqrtHalf * cy + sqrtHalf * cx
        let ez = sqrtHalf * cz + sqrtHalf * cw
        let enuNorm = sqrt(ew * ew + ex * ex + ey * ey + ez * ez)
        guard enuNorm.isFinite, enuNorm > 1e-6 else { return nil }
        let q = Quaternion(w: ew / enuNorm, x: ex / enuNorm, y: ey / enuNorm, z: ez / enuNorm)
        return AttitudeMath(
            euler: eulerFromRotationMatrix(rotationMatrixFromQuaternion(q)),
            quaternion: q
        )
    }

    /// Fallback for devices without magnetic device-motion. `accel` uses the Android sign
    /// convention (at rest, screen up, z ≈ +9.81 m/s²) and `mag` is in device axes.
    static func fromAccelMag(accel: [Double], mag: [Double]) -> AttitudeMath? {
        guard let r = rotationMatrixFromAccelMag(accel: accel, mag: mag) else { return nil }
        return AttitudeMath(euler: eulerFromRotationMatrix(r), quaternion: nil)
    }

    static func rotationMatrixFromQuaternion(_ q: Quaternion) -> [Double] {
        let sqX = 2.0 * q.x * q.x
        let sqY = 2.0 * q.y * q.y
        let sqZ = 2.0 * q.z * q.z
        let xY = 2.0 * q.x * q.y
        let zW = 2.0 * q.z * q.w
        let xZ = 2.0 * q.x * q.z
        let yW = 2.0 * q.y * q.w
        let yZ = 2.0 * q.y * q.z
        let xW = 2.0 * q.x * q.w
        return [
            1.0 - sqY - sqZ, xY - zW, xZ + yW,
            xY + zW, 1.0 - sqX - sqZ, yZ - xW,
            xZ - yW, yZ + xW, 1.0 - sqX - sqY,
        ]
    }

    static func rotationMatrixFromAccelMag(accel: [Double], mag: [Double]) -> [Double]? {
        guard accel.count >= 3, mag.count >= 3 else { return nil }
        var ax = accel[0], ay = accel[1], az = accel[2]
        let gravityNormSq = ax * ax + ay * ay + az * az
        guard gravityNormSq.isFinite, gravityNormSq >= 0.01 * 9.81 * 9.81 else { return nil }

        let ex = mag[0], ey = mag[1], ez = mag[2]
        guard ex.isFinite, ey.isFinite, ez.isFinite else { return nil }

        var hx = ey * az - ez * ay
        var hy = ez * ax - ex * az
        var hz = ex * ay - ey * ax
        let hNorm = sqrt(hx * hx + hy * hy + hz * hz)
        guard hNorm.isFinite, hNorm >= 0.1 else { return nil }
        hx /= hNorm
        hy /= hNorm
        hz /= hNorm

        let aNorm = sqrt(gravityNormSq)
        ax /= aNorm
        ay /= aNorm
        az /= aNorm

        let mx = ay * hz - az * hy
        let my = az * hx - ax * hz
        let mz = ax * hy - ay * hx
        return [
            hx, hy, hz,
            mx, my, mz,
            ax, ay, az,
        ]
    }

    static func eulerFromRotationMatrix(_ r: [Double]) -> EulerAngles {
        precondition(r.count == 9, "Expected a 3x3 rotation matrix")
        let azimuth = atan2(r[1], r[4]) * 180.0 / Double.pi
        // Android's SensorManager uses asin(-R[7]); this app intentionally uses the opposite sign
        // so top edge raised is positive.
        let pitch = asin(min(1.0, max(-1.0, r[7]))) * 180.0 / Double.pi
        let roll = atan2(-r[6], r[8]) * 180.0 / Double.pi
        return EulerAngles(
            pitchDegrees: pitch,
            rollDegrees: roll,
            azimuthDegrees: normalizeHeading(azimuth)
        )
    }

    static func normalizeHeading(_ degrees: Double) -> Double {
        guard degrees.isFinite else { return 0.0 }
        var value = degrees.truncatingRemainder(dividingBy: 360.0)
        if value < 0.0 { value += 360.0 }
        if value >= 360.0 - 1e-4 { value = 0.0 }
        return value == 0.0 ? 0.0 : value
    }

    /// Normalizes an angle to [-180, 180), used for east-positive magnetic declination.
    static func normalizeSignedDegrees(_ degrees: Double) -> Double {
        guard degrees.isFinite else { return 0.0 }
        var value = degrees.truncatingRemainder(dividingBy: 360.0)
        if value >= 180.0 { value -= 360.0 }
        if value < -180.0 { value += 360.0 }
        return value == 0.0 ? 0.0 : value
    }
}
