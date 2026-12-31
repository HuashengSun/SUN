import Foundation

/// Maps historical-track points to a 0...1 timeline position.
///
/// When every displayed point has a timestamp and the first/last span positive time, positions are
/// proportional to elapsed GNSS time. Otherwise (legacy files without time columns) positions follow
/// point order uniformly. Distances always use the original valid points, so adding a time axis or
/// thinning display points never changes the reported cumulative distance.
struct TrackTimeline {
    let pointCount: Int
    let startUtcMillis: Int64?
    let endUtcMillis: Int64?
    let hasTimeAxis: Bool
    private let times: [Int64?]
    private let fractions: [Double]
    private let distances: [Double]

    init(
        points: [GeoPoint],
        timestampsUtcMillis: [Int64?],
        distancesFromStartMeters: [Double] = []
    ) {
        let count = points.count
        pointCount = count
        times = (0..<count).map { index in
            index < timestampsUtcMillis.count ? timestampsUtcMillis[index] : nil
        }

        let first = times.first.flatMap { $0 }
        let last = times.last.flatMap { $0 }
        let allTimed = pointCount >= 2 && first != nil && last != nil && first! < last! && times.allSatisfy { $0 != nil }
        hasTimeAxis = allTimed

        if allTimed, let firstMs = first, let lastMs = last {
            startUtcMillis = firstMs
            endUtcMillis = lastMs
            let range = Double(lastMs - firstMs)
            var previous = 0.0
            var built: [Double] = []
            built.reserveCapacity(pointCount)
            for timestamp in times {
                let raw = min(1.0, max(0.0, Double((timestamp ?? firstMs) - firstMs) / range))
                let monotonic = max(previous, raw)
                previous = monotonic
                built.append(monotonic)
            }
            fractions = built
        } else {
            startUtcMillis = nil
            endUtcMillis = nil
            fractions = (0..<count).map { index in
                count <= 1 ? 1.0 : Double(index) / Double(count - 1)
            }
        }

        let rawDistances: [Double]
        if distancesFromStartMeters.count == pointCount {
            rawDistances = distancesFromStartMeters
        } else {
            var total = 0.0
            var built: [Double] = []
            built.reserveCapacity(pointCount)
            for index in 0..<pointCount {
                if index > 0 {
                    total += CoordinateConverter.distanceMeters(from: points[index - 1], to: points[index])
                }
                built.append(total)
            }
            rawDistances = built
        }
        var previousDistance = 0.0
        var safeDistances: [Double] = []
        safeDistances.reserveCapacity(rawDistances.count)
        for raw in rawDistances {
            let safe = raw.isFinite && raw >= 0 ? raw : previousDistance
            let monotonic = max(previousDistance, safe)
            previousDistance = monotonic
            safeDistances.append(monotonic)
        }
        distances = safeDistances
    }

    func fractionAtPoint(index: Int) -> Double {
        guard !fractions.isEmpty else { return 0.0 }
        return fractions[min(max(index, 0), fractions.count - 1)]
    }

    func pointIndexAt(progress: Double) -> Int {
        guard !fractions.isEmpty else { return 0 }
        let target = min(1.0, max(0.0, progress))
        var low = 0
        var high = fractions.count - 1
        var result = 0
        while low <= high {
            let mid = (low + high) / 2
            if fractions[mid] <= target + 1e-6 {
                result = mid
                low = mid + 1
            } else {
                high = mid - 1
            }
        }
        return result
    }

    func timeAtPoint(index: Int) -> Int64? {
        guard hasTimeAxis, !times.isEmpty else { return nil }
        return times[min(max(index, 0), times.count - 1)]
    }

    func distanceAtPoint(index: Int) -> Double {
        guard !distances.isEmpty else { return 0.0 }
        return distances[min(max(index, 0), distances.count - 1)]
    }

    func distanceAtProgress(_ progress: Double) -> Double {
        distanceAtPoint(index: pointIndexAt(progress: progress))
    }
}
