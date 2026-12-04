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

enum CourseSegmentKind: Equatable {
    /// The marble is held on a rail for this segment.
    case rail
    /// The marble leaves the rail and falls to the next shelf.
    case drop
    /// The run-out after the final note; no rail is built.
    case tail
}

struct CourseSegment {
    let startTime: Double
    let endTime: Double
    let start: SIMD3<Float>
    let end: SIMD3<Float>
    let kind: CourseSegmentKind
}

struct PathPoint {
    var time: Double
    var position: SIMD3<Float>
    var tangent: SIMD3<Float> = .zero
    /// Kind of the segment that ends at this point.
    var kind: CourseSegmentKind = .rail
}

struct CourseSample {
    let position: SIMD3<Float>
    let velocity: SIMD3<Float>
    var speed: Float { simd_length(velocity) }
}

struct MachineCourse {
    let stations: [Station]
    let path: [PathPoint]
    let segments: [CourseSegment]
    let duration: Double
    let startTime: Double

    var startPosition: SIMD3<Float> {
        path.first?.position ?? .zero
    }

    /// Samples the course at a moment in the performance. Rail segments use a
    /// smooth Hermite curve; drop segments use a gentler-than-real gravity
    /// curve so a fall reads as weight without turning into a teleport.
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

        if p1.kind == .drop {
            return dropSample(from: p0.position, to: p1.position, u: Float(u), dt: dt)
        }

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

    private func dropSample(
        from start: SIMD3<Float>,
        to end: SIMD3<Float>,
        u: Float,
        dt: Double
    ) -> CourseSample {
        // Horizontal motion stays roughly constant; vertical motion eases in.
        // The exponent is lower than true gravity so short drops do not read as
        // a snap on a phone screen.
        let fall = Float(pow(Double(u), 1.55))
        let position = SIMD3<Float>(
            start.x + (end.x - start.x) * u,
            start.y + (end.y - start.y) * fall,
            start.z + (end.z - start.z) * u
        )
        let speedFactor = Float(1.55 * pow(Double(max(u, 0.0001)), 0.55))
        let velocity = SIMD3<Float>(
            (end.x - start.x) / Float(dt),
            (end.y - start.y) * speedFactor / Float(dt),
            (end.z - start.z) / Float(dt)
        )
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

    /// Index of the most recent station at or before `time`.
    func stationIndex(atOrBefore time: Double) -> Int {
        guard !stations.isEmpty else { return 0 }
        var low = 0
        var high = stations.count
        while low < high {
            let mid = (low + high) / 2
            if stations[mid].time <= time {
                low = mid + 1
            } else {
                high = mid
            }
        }
        return max(0, min(stations.count - 1, low - 1))
    }

    /// Vertical level of the shelf the marble is currently riding. The camera
    /// follows this instead of the ball's exact height, so a free-fall drop is
    /// visible on screen rather than being cancelled out by camera motion.
    func shelfY(at time: Double) -> Float {
        guard !stations.isEmpty else { return 0 }
        return stations[stationIndex(atOrBefore: time)].position.y
    }

    /// Index of the segment whose end time matches a station (or comes close).
    func segmentIndex(endingAt time: Double) -> Int? {
        guard !segments.isEmpty else { return nil }
        var low = 0
        var high = segments.count - 1
        while low < high {
            let mid = (low + high) / 2
            if segments[mid].endTime < time {
                low = mid + 1
            } else {
                high = mid
            }
        }
        let candidates = [
            low,
            max(0, low - 1),
            min(segments.count - 1, low + 1)
        ]
        for index in candidates where abs(segments[index].endTime - time) < 0.03 {
            return index
        }
        return nil
    }
}

// MARK: - Builder

enum CourseBuilder {

    /// Builds a descending marble run with real free-fall gaps. Every station is
    /// reached exactly on its note; rails exist only on the guided stretches
    /// (including the short launch lip and landing ramp of every drop).
    static func build(events: [HitEvent], audioDuration: Double) -> MachineCourse {
        let notes = events
            .filter { $0.t.isFinite }
            .sorted { $0.t < $1.t }
        guard !notes.isEmpty else {
            return emptyCourse(duration: max(audioDuration, 8))
        }

        let sectionLength = MoodDirector.sectionLength
        let rowHalfWidth: Float = 3.15
        let rowHeight: Float = 2.15
        let stepDropHeight: Float = 1.15
        let shelfLength = 4
        let railZ: Float = 0.79

        var path: [PathPoint] = []
        var stations: [Station] = []

        var x: Float = -rowHalfWidth
        var y: Float = 0
        var z: Float = railZ
        var direction: Float = 1
        var row = 0
        var stationsSinceDrop = 0

        let firstTime = max(0, notes[0].t)
        let rollInStart = 0.0
        let approachTime: Double
        if firstTime > 0.55 {
            approachTime = max(0.20, min(firstTime * 0.55, firstTime - 0.18))
        } else {
            approachTime = 0.10
        }

        // The marble waits high on the wall, above and left of the first note.
        path.append(PathPoint(
            time: rollInStart,
            position: SIMD3(x - 0.25, y + 1.85, z - 0.04)
        ))
        path.append(PathPoint(
            time: approachTime,
            position: SIMD3(x - 0.05, y + 0.72, z),
            kind: .rail
        ))
        var previousTime = approachTime

        for (index, note) in notes.enumerated() {
            // Preserve performance order even if two notes share a timestamp.
            let t = max(note.t, previousTime + 0.055)
            let gap = max(0.001, t - previousTime)
            let dt = max(0.10, gap)
            let step = min(1.15, max(0.55, Float(dt) * 2.2))

            let atRowEnd = (direction > 0 && x + step > rowHalfWidth) ||
                (direction < 0 && x - step < -rowHalfWidth)
            // A drop needs airtime. In fast passages the marble takes a banked
            // rail turn instead, so it is guided through the corner rather than
            // snapped down in a fraction of a beat.
            let canDrop = gap >= 0.52
            // A regular shelf break keeps drops coming even in dense passages.
            let atShelfBreak = !atRowEnd && canDrop && stationsSinceDrop >= shelfLength

            if atRowEnd && !canDrop {
                // Tight U-turn on the rail: reverse and step back from the edge.
                direction *= -1
                x += direction * step
                z = railZ + sin(Float(index) * 0.63) * 0.045
                path.append(PathPoint(
                    time: t,
                    position: SIMD3(x, y, z),
                    kind: .rail
                ))
            } else if atRowEnd || atShelfBreak {
                let dropHeight = atRowEnd ? rowHeight : stepDropHeight
                // Spend most of the note gap in the air. The short lip and
                // landing are the only rail pieces around a drop, so the fall
                // reads as a real gap instead of a continuous track.
                let lipTime = previousTime + max(0.006, gap * 0.12)
                let landTime = min(t - 0.004, previousTime + gap * 0.90)

                let lipX = x + direction * 0.30
                let lipY = y - 0.06
                let landX = lipX + direction * 0.06
                let nextY = y - dropHeight
                let landY = nextY + 0.05

                if landTime > lipTime + 0.003 {
                    path.append(PathPoint(
                        time: lipTime,
                        position: SIMD3(lipX, lipY, z + 0.01),
                        kind: .rail
                    ))
                    path.append(PathPoint(
                        time: landTime,
                        position: SIMD3(landX, landY, z + 0.02),
                        kind: .drop
                    ))
                }

                y = nextY
                stationsSinceDrop = 0
                if atRowEnd {
                    row += 1
                    direction *= -1
                    x = landX + direction * 0.26
                    z = railZ + sin(Float(row) * 0.9) * 0.045
                } else {
                    x = landX + direction * 0.26
                    z = railZ + sin(Float(index) * 0.63) * 0.045
                }

                path.append(PathPoint(
                    time: t,
                    position: SIMD3(x, y, z),
                    kind: .rail
                ))
            } else {
                x += direction * step
                z = railZ + sin(Float(index) * 0.63) * 0.045
                path.append(PathPoint(
                    time: t,
                    position: SIMD3(x, y, z),
                    kind: .rail
                ))
            }

            let position = path[path.count - 1].position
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
            stationsSinceDrop += 1
            previousTime = t
        }

        // Run-out after the final note: no rail, the marble rolls into the dark.
        let lastT = previousTime
        let end = max(audioDuration, lastT + 2.6)
        let mid = min(end - 0.15, lastT + max(0.6, (end - lastT) * 0.42))
        x += direction * 0.85
        y -= 0.30
        path.append(PathPoint(time: mid, position: SIMD3(x, y, z), kind: .tail))
        x += direction * 1.5
        y -= 1.6
        path.append(PathPoint(time: end, position: SIMD3(x, y, z), kind: .tail))

        var smooth = path.sorted { $0.time < $1.time }
        // Remove accidental duplicate timestamps.
        var deduped: [PathPoint] = []
        for point in smooth {
            if let last = deduped.last, abs(last.time - point.time) < 0.002 {
                deduped[deduped.count - 1] = point
            } else {
                deduped.append(point)
            }
        }
        smooth = deduped

        for i in smooth.indices {
            let a = smooth[max(0, i - 1)]
            let b = smooth[min(smooth.count - 1, i + 1)]
            let span = max(0.001, b.time - a.time)
            var tangent = (b.position - a.position) / Float(span)
            let speed = simd_length(tangent)
            if speed > 7.5 {
                tangent *= 7.5 / speed
            }
            smooth[i].tangent = tangent
        }

        var segments: [CourseSegment] = []
        segments.reserveCapacity(max(0, smooth.count - 1))
        for i in 1..<smooth.count {
            let a = smooth[i - 1]
            let b = smooth[i]
            segments.append(CourseSegment(
                startTime: a.time,
                endTime: b.time,
                start: a.position,
                end: b.position,
                kind: b.kind
            ))
        }

        return MachineCourse(
            stations: stations,
            path: smooth,
            segments: segments,
            duration: end,
            startTime: smooth.first?.time ?? 0
        )
    }

    private static func emptyCourse(duration: Double) -> MachineCourse {
        let points = [
            PathPoint(time: 0, position: SIMD3(-3, 2, 0.79), tangent: SIMD3(0, 0, 0)),
            PathPoint(time: duration, position: SIMD3(3, -2, 0.79), tangent: SIMD3(0, 0, 0), kind: .tail)
        ]
        let segments = [
            CourseSegment(
                startTime: 0,
                endTime: duration,
                start: points[0].position,
                end: points[1].position,
                kind: .tail
            )
        ]
        return MachineCourse(
            stations: [],
            path: points,
            segments: segments,
            duration: duration,
            startTime: 0
        )
    }
}
