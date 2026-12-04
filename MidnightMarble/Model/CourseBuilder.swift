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
    /// The opening roll-in. This is the only segment with a full rail.
    case rail
    /// A free bounce between two instruments.
    case flight
    /// A segment that contains a turn/drop. No rail; the marble falls.
    case drop
    /// The run-out after the final note.
    case tail
}

struct CourseSegment {
    let startTime: Double
    let endTime: Double
    let start: SIMD3<Float>
    let end: SIMD3<Float>
    let kind: CourseSegmentKind
    /// Height of the bounce above the straight line between the two stations.
    let arc: Float
}

struct PathPoint {
    var time: Double
    var position: SIMD3<Float>
    var tangent: SIMD3<Float> = .zero
    var kind: CourseSegmentKind = .flight
}

struct CourseSample {
    let position: SIMD3<Float>
    let velocity: SIMD3<Float>
    var speed: Float { simd_length(velocity) }
}

/// The shape of the run. The marble travels along a serpentine in the x/z
/// plane at a strictly constant horizontal speed, while the height drops
/// smoothly through every turn. That gives the constant fast pace, the depth
/// (near/far lanes) and the recurring free-fall drops in one path.
struct CourseGeometry {
    let speed: Float
    let laneHalfWidth: Float
    let zNear: Float
    let zFar: Float
    let turnRadius: Float
    let laneLength: Float
    let turnLength: Float
    let descentRate: Float
    let turnDrop: Float

    init(
        speed: Float,
        laneHalfWidth: Float,
        zNear: Float,
        zFar: Float,
        turnRadius: Float,
        descentRate: Float,
        turnDrop: Float
    ) {
        self.speed = speed
        self.laneHalfWidth = laneHalfWidth
        self.zNear = zNear
        self.zFar = zFar
        self.turnRadius = turnRadius
        self.laneLength = 2 * laneHalfWidth
        self.turnLength = Float.pi * turnRadius
        self.descentRate = descentRate
        self.turnDrop = turnDrop
    }

    var halfLoop: Float { laneLength + turnLength }
    var loopLength: Float { 2 * halfLoop }

    func distance(at time: Double) -> Float {
        max(0, speed * Float(time))
    }

    struct Horizontal {
        let x: Float
        let z: Float
        /// 0 on a straight lane, 0...1 through a turn.
        let turnProgress: Float
        /// Number of completed half-loops before this point.
        let halfLoops: Int
    }

    /// Exact arc-length position on the serpentine. The four pieces per loop
    /// are: near lane, right turn, far lane, left turn.
    func horizontal(at s: Float) -> Horizontal {
        let safe = max(0, s)
        let n = Int((safe / halfLoop).rounded(.down))
        var q = safe - Float(n) * halfLoop
        if q < 0 { q = 0 }

        if q < laneLength {
            return Horizontal(
                x: -laneHalfWidth + q,
                z: zNear,
                turnProgress: 0,
                halfLoops: n
            )
        }
        q -= laneLength

        if q < turnLength {
            let a = q / turnLength
            let theta = Float.pi / 2 - Float.pi * a
            let cz = (zNear + zFar) / 2
            return Horizontal(
                x: laneHalfWidth + turnRadius * cos(theta),
                z: cz + turnRadius * sin(theta),
                turnProgress: a,
                halfLoops: n
            )
        }
        q -= turnLength

        if q < laneLength {
            return Horizontal(
                x: laneHalfWidth - q,
                z: zFar,
                turnProgress: 0,
                halfLoops: n
            )
        }
        q -= laneLength

        let a = min(1, max(0, q / turnLength))
        let theta = -Float.pi / 2 - Float.pi * a
        let cz = (zNear + zFar) / 2
        return Horizontal(
            x: -laneHalfWidth + turnRadius * cos(theta),
            z: cz + turnRadius * sin(theta),
            turnProgress: a,
            halfLoops: n
        )
    }

    /// Height of the run at arc length `s`. Straight lanes drift down gently;
    /// each turn adds a real drop, accelerating into the next lane.
    func baseY(at s: Float) -> Float {
        let h = horizontal(at: s)
        let p = h.turnProgress
        let turns = Float(h.halfLoops) + p * p
        return -descentRate * max(0, s) - turnDrop * turns
    }

    /// Times at which the marble is at the apex of a turn.
    func turnTimes(from start: Double, to end: Double) -> [Double] {
        guard end > start else { return [] }
        var times: [Double] = []
        var n = 0
        while n < 4000 {
            let s = Float(n) * halfLoop + laneLength + turnLength / 2
            let t = Double(s / speed)
            if t > end { break }
            if t >= start { times.append(t) }
            n += 1
        }
        return times
    }
}

struct MachineCourse {
    let stations: [Station]
    let path: [PathPoint]
    let segments: [CourseSegment]
    let duration: Double
    let startTime: Double
    let geometry: CourseGeometry
    let turnTimes: [Double]
    let turnOwners: [Int]

    var startPosition: SIMD3<Float> {
        path.first?.position ?? .zero
    }

    /// Samples the run at a moment in the performance. Horizontal motion is a
    /// pure function of distance (constant speed); vertical motion is the lane
    /// descent plus a bounce arc between stations.
    func sample(at time: Double) -> CourseSample {
        guard !segments.isEmpty else {
            return CourseSample(
                position: path.first?.position ?? .zero,
                velocity: .zero
            )
        }
        let t = min(max(time, segments[0].startTime), segments[segments.count - 1].endTime)
        var low = 0
        var high = segments.count - 1
        while low < high {
            let mid = (low + high) / 2
            if segments[mid].endTime <= t {
                low = mid + 1
            } else {
                high = mid
            }
        }
        let segment = segments[low]
        let dt = max(0.0001, segment.endTime - segment.startTime)
        let u = min(max((t - segment.startTime) / dt, 0), 1)
        let uf = Float(u)

        let s = geometry.distance(at: t)
        let h = geometry.horizontal(at: s)
        let ds: Float = 0.02
        let s0 = max(0, s - ds)
        let s1 = s + ds
        let inv = 1 / max(0.0001, s1 - s0)
        let h0 = geometry.horizontal(at: s0)
        let h1 = geometry.horizontal(at: s1)
        let vx = (h1.x - h0.x) * inv * geometry.speed
        let vz = (h1.z - h0.z) * inv * geometry.speed

        var y: Float
        var vy: Float
        if segment.kind == .rail {
            // The opening ramp is a straight, readable slope.
            y = segment.start.y + (segment.end.y - segment.start.y) * uf
            vy = (segment.end.y - segment.start.y) / Float(dt)
        } else {
            let base = geometry.baseY(at: s)
            let baseY0 = geometry.baseY(at: s0)
            let baseY1 = geometry.baseY(at: s1)
            let hop = segment.arc * 4 * uf * (1 - uf)
            let hopVy = segment.arc * 4 * (1 - 2 * uf) / Float(dt)
            y = base + hop
            vy = (baseY1 - baseY0) * inv * geometry.speed + hopVy
        }

        return CourseSample(
            position: SIMD3(h.x, y, h.z),
            velocity: SIMD3(vx, vy, vz)
        )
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

    /// Vertical level the camera follows. It holds the last instrument level
    /// through a turn so the drop is visible, then eases to the new level.
    func shelfY(at time: Double) -> Float {
        guard !stations.isEmpty else { return 0 }
        if let last = stations.last, time > last.time {
            return sample(at: time).position.y
        }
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

    /// The turn guard that belongs to a given station, if any. Assigning each
    /// turn to its nearest station keeps rails from being built twice.
    func turnTime(ownedBy stationIndex: Int) -> Double? {
        for (index, owner) in turnOwners.enumerated() where owner == stationIndex {
            return turnTimes[index]
        }
        return nil
    }
}

// MARK: - Builder

enum CourseBuilder {

    /// Builds the run. Every station is reached exactly on its note; the
    /// marble travels between them at a constant horizontal speed and drops
    /// through each turn. Only the opening ramp and the turn apexes get rails.
    static func build(events: [HitEvent], audioDuration: Double) -> MachineCourse {
        let notes = events
            .filter { $0.t.isFinite }
            .sorted { $0.t < $1.t }
        guard !notes.isEmpty else {
            return emptyCourse(duration: max(audioDuration, 8))
        }

        let geometry = CourseGeometry(
            speed: 4.6,
            laneHalfWidth: 2.35,
            zNear: 1.75,
            zFar: 0.65,
            turnRadius: 0.55,
            descentRate: 0.05,
            turnDrop: 1.20
        )

        // Station times stay locked to the music. A tiny minimum keeps two
        // simultaneous notes from landing on the same point.
        var times: [Double] = []
        times.reserveCapacity(notes.count)
        for (index, note) in notes.enumerated() {
            let t: Double
            if index == 0 {
                t = max(0.08, note.t)
            } else {
                t = max(note.t, times[index - 1] + 0.06)
            }
            times.append(t)
        }

        let sectionLength = MoodDirector.sectionLength
        var stations: [Station] = []
        var positions: [SIMD3<Float>] = []
        stations.reserveCapacity(notes.count)
        positions.reserveCapacity(notes.count)

        for (index, note) in notes.enumerated() {
            let t = times[index]
            let s = geometry.distance(at: t)
            let h = geometry.horizontal(at: s)
            let position = SIMD3<Float>(h.x, geometry.baseY(at: s), h.z)

            let ds: Float = 0.02
            let a = geometry.horizontal(at: max(0, s - ds))
            let b = geometry.horizontal(at: s + ds)
            let direction: Float = (b.x - a.x) >= 0 ? 1 : -1

            positions.append(position)
            stations.append(Station(
                index: index,
                time: t,
                position: position,
                family: note.family,
                pitch: note.pitch,
                velocity: note.velocity,
                mood: Int(max(0, t) / sectionLength) % MoodPalette.all.count,
                row: Int((s / geometry.halfLoop).rounded(.down)),
                direction: direction
            ))
        }

        // Opening ramp: the marble waits high above the first lane and rolls
        // down onto it, arriving exactly with the first note.
        let startTime = 0.0
        let startS = geometry.distance(at: times[0])
        let startH = geometry.horizontal(at: 0)
        let startY = geometry.baseY(at: startS) + 1.9
        let startPosition = SIMD3<Float>(startH.x, startY, startH.z)

        var path: [PathPoint] = [
            PathPoint(time: startTime, position: startPosition, kind: .rail)
        ]
        path.append(contentsOf: zip(times, positions).map {
            PathPoint(time: $0.0, position: $0.1, kind: .flight)
        })

        let lastTime = times[times.count - 1]
        let turns = geometry.turnTimes(from: times[0], to: lastTime)

        var segments: [CourseSegment] = []
        segments.reserveCapacity(times.count + 1)
        segments.append(CourseSegment(
            startTime: startTime,
            endTime: times[0],
            start: startPosition,
            end: positions[0],
            kind: .rail,
            arc: 0
        ))

        for index in 1..<times.count {
            let start = times[index - 1]
            let finish = times[index]
            let containsTurn = turns.contains { $0 >= start && $0 <= finish }
            segments.append(CourseSegment(
                startTime: start,
                endTime: finish,
                start: positions[index - 1],
                end: positions[index],
                kind: containsTurn ? .drop : .flight,
                arc: containsTurn ? 0 : 0.52
            ))
        }

        let end = max(audioDuration, lastTime + 2.4)
        let endS = geometry.distance(at: end)
        let endH = geometry.horizontal(at: endS)
        let endPosition = SIMD3<Float>(endH.x, geometry.baseY(at: endS), endH.z)
        path.append(PathPoint(time: end, position: endPosition, kind: .tail))
        segments.append(CourseSegment(
            startTime: lastTime,
            endTime: end,
            start: positions[positions.count - 1],
            end: endPosition,
            kind: .tail,
            arc: 0
        ))

        var owners: [Int] = []
        owners.reserveCapacity(turns.count)
        for turn in turns {
            var best = 0
            var bestDistance = Double.greatestFiniteMagnitude
            for (index, t) in times.enumerated() {
                let distance = abs(t - turn)
                if distance < bestDistance {
                    bestDistance = distance
                    best = index
                }
            }
            owners.append(best)
        }

        return MachineCourse(
            stations: stations,
            path: path,
            segments: segments,
            duration: end,
            startTime: startTime,
            geometry: geometry,
            turnTimes: turns,
            turnOwners: owners
        )
    }

    private static func emptyCourse(duration: Double) -> MachineCourse {
        let geometry = CourseGeometry(
            speed: 4.6,
            laneHalfWidth: 2.35,
            zNear: 1.75,
            zFar: 0.65,
            turnRadius: 0.55,
            descentRate: 0.05,
            turnDrop: 1.20
        )
        let points = [
            PathPoint(time: 0, position: SIMD3(-2.6, 1.9, 1.75), tangent: SIMD3(0, 0, 0)),
            PathPoint(time: duration, position: SIMD3(2.6, -2, 0.55), tangent: SIMD3(0, 0, 0), kind: .tail)
        ]
        let segments = [
            CourseSegment(
                startTime: 0,
                endTime: duration,
                start: points[0].position,
                end: points[1].position,
                kind: .tail,
                arc: 0
            )
        ]
        return MachineCourse(
            stations: [],
            path: points,
            segments: segments,
            duration: duration,
            startTime: 0,
            geometry: geometry,
            turnTimes: [],
            turnOwners: []
        )
    }
}
