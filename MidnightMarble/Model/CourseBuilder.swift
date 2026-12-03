import Foundation
import simd

// MARK: - Course model

struct Station {
    let index: Int
    let time: Double
    let position: SIMD3<Float>
    let family: InstrumentFamily
    let pitch: Int
    let velocity: Float
    let mood: Int
    let row: Int
    let direction: Float
}

struct PathPoint {
    var time: Double
    var position: SIMD3<Float>
    var tangent: SIMD3<Float> = .zero
}

struct CourseSample {
    let position: SIMD3<Float>
    let velocity: SIMD3<Float>
    var speed: Float { simd_length(velocity) }
}

struct MachineCourse {
    let stations: [Station]
    let path: [PathPoint]
    let duration: Double
    let startTime: Double

    /// Samples the smooth rail path at a moment in the performance.
    func sample(at time: Double) -> CourseSample {
        guard path.count >= 2 else {
            return CourseSample(
                position: path.first?.position ?? .zero,
                velocity: .zero
            )
        }
        let t = min(max(time, path[0].time), path[path.count - 1].time)
        var low = 0
        var high = path.count - 1
        while high - low > 1 {
            let mid = (low + high) / 2
            if path[mid].time <= t {
                low = mid
            } else {
                high = mid
            }
        }
        let p0 = path[low]
        let p1 = path[high]
        let dt = max(0.0001, p1.time - p0.time)
        let u = min(max((t - p0.time) / dt, 0), 1)
        let u2 = u * u
        let u3 = u2 * u
        let h00 = 2 * u3 - 3 * u2 + 1
        let h10 = u3 - 2 * u2 + u
        let h01 = -2 * u3 + 3 * u2
        let h11 = u3 - u2
        let position = p0.position * Float(h00)
            + p0.tangent * Float(dt * h10)
            + p1.position * Float(h01)
            + p1.tangent * Float(dt * h11)

        let d00 = 6 * u2 - 6 * u
        let d10 = 3 * u2 - 4 * u + 1
        let d01 = -6 * u2 + 6 * u
        let d11 = 3 * u2 - 2 * u
        let velocity = (
            p0.position * Float(d00)
            + p0.tangent * Float(dt * d10)
            + p1.position * Float(d01)
            + p1.tangent * Float(dt * d11)
        ) / Float(dt)
        return CourseSample(position: position, velocity: velocity)
    }

    func stationIndex(atOrAfter time: Double) -> Int {
        var low = 0
        var high = stations.count
        while low < high {
            let mid = (low + high) / 2
            if stations[mid].time < time {
                low = mid + 1
            } else {
                high = mid
            }
        }
        return min(low, max(0, stations.count - 1))
    }
}

// MARK: - Builder

enum CourseBuilder {

    /// Builds a long, winding, descending marble course. The ball's journey is
    /// parameterised by the musical timeline: every station is reached exactly
    /// on its note, while the geometry still behaves like a downhill marble run.
    static func build(events: [HitEvent], audioDuration: Double) -> MachineCourse {
        let notes = events
            .filter { $0.t.isFinite }
            .sorted { $0.t < $1.t }
        guard !notes.isEmpty else {
            return emptyCourse(duration: max(audioDuration, 8))
        }

        let sectionLength = MoodDirector.sectionLength
        let rowHalfWidth: Float = 3.4
        let rowHeight: Float = 2.12
        let railZ: Float = 0.79

        var path: [PathPoint] = []
        var stations: [Station] = []

        var x: Float = -rowHalfWidth
        var y: Float = 0
        var z: Float = railZ
        var direction: Float = 1
        var row = 0

        let firstTime = notes[0].t
        // Start the run at the top of the timeline, even when the track has a
        // long intro. The marble eases down from the gate instead of waiting.
        let rollInStart = 0.0
        let approachTime = min(
            max(0.15, firstTime * 0.45),
            max(0.15, firstTime - 0.12)
        )
        // The ball starts high on the wall, just above the first instrument.
        path.append(PathPoint(
            time: rollInStart,
            position: SIMD3(x - 0.12, y + 2.35, z - 0.02)
        ))
        path.append(PathPoint(
            time: approachTime,
            position: SIMD3(x - 0.02, y + 1.05, z)
        ))
        var previousTime = path[path.count - 1].time

        for (index, note) in notes.enumerated() {
            // Preserve the performance order even if two notes share a timestamp.
            let t = max(note.t, previousTime + 0.055)
            let dt = max(0.08, t - previousTime)
            let step = min(1.28, max(0.58, Float(dt) * 2.85))

            if (direction > 0 && x + step > rowHalfWidth) ||
                (direction < 0 && x - step < -rowHalfWidth) {
                // The end of a row: a little cascading U-turn down the wall.
                let topY = y
                let edgeX = (rowHalfWidth + 0.40) * direction
                let tA = previousTime + dt * 0.24
                let tB = previousTime + dt * 0.50
                let tC = previousTime + dt * 0.74
                path.append(PathPoint(
                    time: tA,
                    position: SIMD3(edgeX, topY - 0.10, z + 0.02)
                ))
                path.append(PathPoint(
                    time: tB,
                    position: SIMD3(edgeX + direction * 0.48, topY - 0.88, z + 0.09)
                ))
                path.append(PathPoint(
                    time: tC,
                    position: SIMD3(edgeX - direction * 0.82, topY - 1.54, z + 0.03)
                ))
                row += 1
                y = topY - rowHeight
                direction *= -1
                x = (direction > 0 ? -rowHalfWidth : rowHalfWidth)
                z = railZ + sin(Float(row) * 0.9) * 0.045
            } else {
                x += direction * step
            }

            y -= 0.052
            z = railZ + sin(Float(index) * 0.63) * 0.045

            let position = SIMD3<Float>(x, y, z)

            path.append(PathPoint(time: t, position: position))
            stations.append(Station(
                index: index,
                time: t,
                position: position,
                family: note.family,
                pitch: note.pitch,
                velocity: note.velocity,
                mood: Int(max(0, t) / sectionLength) % MoodPalette.all.count,
                row: row,
                direction: direction
            ))
            previousTime = t
        }

        // Tail: keep the marble travelling during any remaining audio, then roll
        // off into the dark at the end.
        let lastT = previousTime
        let end = max(audioDuration, lastT + 2.6)
        let mid = min(end - 0.2, lastT + max(0.5, (end - lastT) * 0.45))
        x += direction * 0.95
        y -= 0.36
        path.append(PathPoint(time: mid, position: SIMD3(x, y, z)))
        x += direction * 1.6
        y -= 1.9
        path.append(PathPoint(time: end, position: SIMD3(x, y, z)))

        var smooth = path.sorted { $0.time < $1.time }
        // Remove accidental duplicate timestamps.
        var deduped: [PathPoint] = []
        for point in smooth {
            if let last = deduped.last, abs(last.time - point.time) < 0.012 {
                deduped[deduped.count - 1] = point
            } else {
                deduped.append(point)
            }
        }
        smooth = deduped

        for i in smooth.indices {
            let a = smooth[max(0, i - 1)]
            let b = smooth[min(smooth.count - 1, i + 1)]
            let dt = max(0.001, b.time - a.time)
            var tangent = (b.position - a.position) / Float(dt)
            if simd_length(tangent) < 0.001 {
                tangent = .zero
            }
            smooth[i].tangent = tangent
        }

        return MachineCourse(
            stations: stations,
            path: smooth,
            duration: end,
            startTime: smooth.first?.time ?? 0
        )
    }

    private static func emptyCourse(duration: Double) -> MachineCourse {
        let points = [
            PathPoint(time: 0, position: SIMD3(-3, 2, 0.79), tangent: SIMD3(0, 0, 0)),
            PathPoint(time: duration, position: SIMD3(3, -2, 0.79), tangent: SIMD3(0, 0, 0))
        ]
        return MachineCourse(stations: [], path: points, duration: duration, startTime: 0)
    }
}
