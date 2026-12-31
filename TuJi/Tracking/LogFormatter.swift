import Foundation

/// Formats the complete UTF-8 TXT log. Pure Foundation so the exact output can be unit-tested.
/// The 36-column layout is intentionally identical to the Android app's v1.0.1+ files.
enum LogFormatter {
    static let columns: [String] = [
        "record_index",
        "local_time",
        "utc_time",
        "elapsed_ms",
        "save_interval_ms",
        "gnss_valid",
        "gnss_age_ms",
        "provider",
        "latitude_deg",
        "longitude_deg",
        "altitude_m",
        "speed_mps",
        "bearing_deg",
        "accuracy_m",
        "satellites_used",
        "satellites_visible",
        "gnss_time_utc",
        "imu_valid",
        "imu_age_ms",
        "pitch_deg",
        "roll_deg",
        "yaw_mag_deg",
        "yaw_true_deg",
        "mag_declination_deg",
        "quat_w",
        "quat_x",
        "quat_y",
        "quat_z",
        "gyro_x",
        "gyro_y",
        "gyro_z",
        "accel_x",
        "accel_y",
        "accel_z",
        "imu_source",
        "imu_accuracy",
    ]

    static var csvHeader: String { columns.joined(separator: ",") }

    static func header(meta: LogMetadata, zone: TimeZone = .current) -> String {
        var lines: [String] = []
        lines.append("# 途迹 GNSS/IMU 记录文件")
        lines.append("# 应用版本: \(clean(meta.appVersion))")
        lines.append("# 设备: \(clean(meta.device))")
        lines.append("# 系统: \(clean(meta.systemVersion))")
        lines.append("# 记录开始本地时间: \(TimeFormat.localIso(meta.startedUtcMillis, timeZone: zone))")
        lines.append("# 初始保存间隔: 每 \(RecordInterval.secondsLabel(meta.logIntervalMillis)) 秒（约 \(RecordInterval.frequencyLabel(meta.logIntervalMillis)) Hz）写入一行同步快照（系统定时器，非硬实时）")
        lines.append("# save_interval_ms 为写入该行时生效的保存间隔（毫秒）；记录中修改保存间隔后立即重新计时，从下一保存时刻起按新间隔写入")
        lines.append("# 开始记录时立即写入首行（elapsed_ms=0），之后按当前保存间隔写入；传感器按原生频率采样，界面约10Hz刷新，不受保存间隔限制")
        lines.append("# 坐标系: WGS84；latitude_deg/longitude_deg 为十进制度，altitude_m 为椭球高(m)")
        lines.append("# GNSS 来源: iOS CoreLocation（系统可能融合 Wi-Fi/蜂窝辅助定位，不等同于纯 GNSS 原始观测）；speed_mps 为 m/s，bearing_deg 为真北顺时针方向(°)")
        lines.append("# satellite 字段: iOS 未提供公开的卫星计数接口，因此 satellites_used/satellites_visible 留空")
        lines.append("# 地图显示使用 WGS84→GCJ-02 转换坐标，本文件仅记录原始 WGS84")
        lines.append("# 姿态角单位: 度；pitch_deg 绕设备X轴，顶部向地面倾斜为负（顶部抬起为正），范围[-90,90]，平放为0、竖直握持约+90")
        lines.append("# roll_deg 绕设备Y轴，左侧抬起为正（右边缘向地面倾斜为正），范围[-180,180]")
        lines.append("# yaw_mag_deg: 设备顶部(+Y)相对磁北的顺时针航向[0,360)；yaw_true_deg 为加磁偏角后的真北航向[0,360)")
        lines.append("# yaw_true_deg = yaw_mag_deg + mag_declination_deg；磁偏角由 CoreLocation 的 trueHeading - magneticHeading 估算，东偏为正")
        lines.append("# quat_w/x/y/z: 设备系到东-北-天(ENU)系的四元数，由 CoreMotion deviceMotion（磁北参考系）换算")
        lines.append("# gyro_x/y/z: 陀螺仪角速度(rad/s，设备轴)；accel_x/y/z: CoreMotion 加速度计(含重力，设备轴，g×9.80665 换算为 m/s²)")
        lines.append("# accel_x/y/z 符号约定与 Android 版一致：屏幕朝上静置约 (0,0,+9.81)，即已对 CoreMotion 原始加速度取反")
        lines.append("# imu_source: core_motion（CoreMotion 融合姿态） / accel_magnetometer（加速度计+磁力计回退）")
        lines.append("# imu_accuracy: 姿态传感器精度代码（3=高，2=中，1=低，0=不可靠或回退算法）")
        lines.append("# 有效性: gnss_valid=1 表示最近\(gnssValidWindowMillis) ms内收到有效定位；imu_valid=1 表示最近\(imuValidWindowMillis) ms内收到姿态")
        lines.append("# 对应有效性为0时，其数据字段留空，不会用旧数据填充")
        lines.append("# 原始陀螺仪/加速度计字段仅在姿态有效且该传感器最近1.5秒内有更新时填写；对应传感器过期时留空")
        lines.append("# local_time 为手机本地时间(ISO 8601含偏移)，utc_time 为UTC，elapsed_ms 为自记录开始的单调时长")
        lines.append(csvHeader)
        return lines.joined(separator: "\n") + "\n"
    }

    static func row(sample: LogSample, zone: TimeZone = .current) -> String {
        let gnss = sample.gnssValid ? sample.gnss : nil
        let attitude = sample.imuValid ? sample.attitude : nil
        var satellitesUsed: Int?
        var satellitesVisible: Int?
        if let gnss {
            satellitesUsed = sample.satellites?.usedInFix ?? gnss.satellitesUsedInFix
            satellitesVisible = sample.satellites?.visible
        }

        var values: [String] = []
        values.reserveCapacity(columns.count)
        values.append(String(sample.recordIndex))
        values.append(TimeFormat.localIso(sample.wallTimeMillis, timeZone: zone))
        values.append(TimeFormat.utcIso(sample.wallTimeMillis))
        values.append(String(sample.elapsedMillis))
        values.append(String(sample.saveIntervalMillis))
        values.append(sample.gnssValid ? "1" : "0")
        values.append(sample.gnssAgeMillis.map { String($0) } ?? "")
        values.append(gnss?.provider ?? "")
        values.append(number(gnss?.latitude, decimals: 8))
        values.append(number(gnss?.longitude, decimals: 8))
        values.append(number(gnss?.altitudeMeters, decimals: 3))
        values.append(number(gnss?.speedMetersPerSecond, decimals: 3))
        values.append(number(gnss?.bearingDegrees, decimals: 2))
        values.append(number(gnss?.accuracyMeters, decimals: 2))
        values.append(satellitesUsed.map { String($0) } ?? "")
        values.append(satellitesVisible.map { String($0) } ?? "")
        values.append(gnss.map { TimeFormat.utcIso($0.timeUtcMillis) } ?? "")
        values.append(sample.imuValid ? "1" : "0")
        values.append(sample.imuAgeMillis.map { String($0) } ?? "")
        values.append(number(attitude?.pitchDegrees, decimals: 3))
        values.append(number(attitude?.rollDegrees, decimals: 3))
        values.append(number(attitude?.yawMagneticDegrees, decimals: 3))
        values.append(number(attitude != nil && sample.declinationDegrees != nil ? sample.yawTrueDegrees : nil, decimals: 3))
        values.append(number(attitude != nil ? sample.declinationDegrees : nil, decimals: 3))
        values.append(number(attitude?.quaternion?.w, decimals: 6))
        values.append(number(attitude?.quaternion?.x, decimals: 6))
        values.append(number(attitude?.quaternion?.y, decimals: 6))
        values.append(number(attitude?.quaternion?.z, decimals: 6))
        values.append(number(attitude != nil ? sample.gyroX : nil, decimals: 4))
        values.append(number(attitude != nil ? sample.gyroY : nil, decimals: 4))
        values.append(number(attitude != nil ? sample.gyroZ : nil, decimals: 4))
        values.append(number(attitude != nil ? sample.accelX : nil, decimals: 4))
        values.append(number(attitude != nil ? sample.accelY : nil, decimals: 4))
        values.append(number(attitude != nil ? sample.accelZ : nil, decimals: 4))
        values.append(attitude?.source.logValue ?? "")
        values.append(attitude.map { String($0.sensorAccuracy) } ?? "")
        return values.joined(separator: ",")
    }

    static func footer(
        endUtcMillis: Int64,
        reason: String,
        durationMillis: Int64,
        rows: Int64,
        zone: TimeZone = .current
    ) -> String {
        var lines: [String] = []
        lines.append("# 记录结束本地时间: \(TimeFormat.localIso(endUtcMillis, timeZone: zone))")
        lines.append("# 记录结束原因: \(clean(reason))")
        lines.append("# 记录时长(ms): \(durationMillis)")
        lines.append("# 采样行数: \(rows)")
        return lines.joined(separator: "\n") + "\n"
    }

    static func number(_ value: Double?, decimals: Int) -> String {
        guard let value, value.isFinite else { return "" }
        var v = value
        let threshold = 0.5 * pow(10.0, -Double(decimals))
        if abs(v) < threshold { v = 0.0 }
        return String(format: "%.\(decimals)f", locale: Locale(identifier: "en_US_POSIX"), v)
    }

    private static func clean(_ text: String) -> String {
        text.replacingOccurrences(of: "\r", with: " ")
            .replacingOccurrences(of: "\n", with: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
