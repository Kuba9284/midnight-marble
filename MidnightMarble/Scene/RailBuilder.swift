import Foundation
import SceneKit
import simd

// MARK: - Mesh accumulation

final class MeshBuilder {
    private var vertices: [Float] = []
    private var normals: [Float] = []
    private var indices: [UInt32] = []

    var isEmpty: Bool { indices.isEmpty }

    private func appendVertex(_ p: SIMD3<Float>, _ n: SIMD3<Float>) {
        vertices.append(p.x)
        vertices.append(p.y)
        vertices.append(p.z)
        normals.append(n.x)
        normals.append(n.y)
        normals.append(n.z)
    }

    private func appendIndex(_ i: UInt32) {
        indices.append(i)
    }

    func addTriangle(
        _ a: SIMD3<Float>,
        _ b: SIMD3<Float>,
        _ c: SIMD3<Float>,
        normal: SIMD3<Float>
    ) {
        let base = UInt32(vertices.count / 3)
        appendVertex(a, normal)
        appendVertex(b, normal)
        appendVertex(c, normal)
        appendIndex(base)
        appendIndex(base + 1)
        appendIndex(base + 2)
    }

    func addQuad(
        _ a: SIMD3<Float>,
        _ b: SIMD3<Float>,
        _ c: SIMD3<Float>,
        _ d: SIMD3<Float>,
        normal: SIMD3<Float>
    ) {
        let base = UInt32(vertices.count / 3)
        appendVertex(a, normal)
        appendVertex(b, normal)
        appendVertex(c, normal)
        appendVertex(d, normal)
        appendIndex(base)
        appendIndex(base + 1)
        appendIndex(base + 2)
        appendIndex(base)
        appendIndex(base + 2)
        appendIndex(base + 3)
    }

    func addTube(points: [SIMD3<Float>], radius: Float, sides: Int = 6) {
        guard points.count >= 2 else { return }
        let sides = max(3, sides)
        var rings: [[SIMD3<Float>]] = []
        var ringNormals: [[SIMD3<Float>]] = []

        for i in points.indices {
            let prev = points[max(0, i - 1)]
            let next = points[min(points.count - 1, i + 1)]
            var tangent = next - prev
            if simd_length(tangent) < 1e-5 {
                tangent = SIMD3<Float>(1, 0, 0)
            }
            tangent = simd_normalize(tangent)
            let reference = abs(simd_dot(tangent, SIMD3<Float>(0, 0, 1))) > 0.88
                ? SIMD3<Float>(0, 1, 0)
                : SIMD3<Float>(0, 0, 1)
            let side = simd_normalize(simd_cross(tangent, reference))
            let up = simd_normalize(simd_cross(side, tangent))
            var ring: [SIMD3<Float>] = []
            var ringN: [SIMD3<Float>] = []
            for s in 0..<sides {
                let angle = Float(s) / Float(sides) * Float.pi * 2
                let normal = side * cos(angle) + up * sin(angle)
                ring.append(points[i] + normal * radius)
                ringN.append(normal)
            }
            rings.append(ring)
            ringNormals.append(ringN)
        }

        for i in 0..<(rings.count - 1) {
            let r0 = rings[i]
            let r1 = rings[i + 1]
            let n0 = ringNormals[i]
            let n1 = ringNormals[i + 1]
            for s in 0..<sides {
                let s2 = (s + 1) % sides
                let base = UInt32(vertices.count / 3)
                appendVertex(r0[s], n0[s])
                appendVertex(r0[s2], n0[s2])
                appendVertex(r1[s], n1[s])
                appendVertex(r1[s2], n1[s2])
                appendIndex(base)
                appendIndex(base + 1)
                appendIndex(base + 2)
                appendIndex(base + 1)
                appendIndex(base + 3)
                appendIndex(base + 2)
            }
        }
    }

    func addSphere(center: SIMD3<Float>, radius: Float, segments: Int = 8, rings: Int = 6) {
        let segments = max(4, segments)
        let rings = max(3, rings)
        var grid: [[SIMD3<Float>]] = []
        var normalsGrid: [[SIMD3<Float>]] = []
        for r in 0...rings {
            let v = Float(r) / Float(rings)
            let phi = v * Float.pi
            var row: [SIMD3<Float>] = []
            var nrow: [SIMD3<Float>] = []
            for s in 0...segments {
                let u = Float(s) / Float(segments)
                let theta = u * Float.pi * 2
                let n = SIMD3<Float>(
                    sin(phi) * cos(theta),
                    cos(phi),
                    sin(phi) * sin(theta)
                )
                row.append(center + n * radius)
                nrow.append(n)
            }
            grid.append(row)
            normalsGrid.append(nrow)
        }
        for r in 0..<rings {
            for s in 0..<segments {
                let p00 = grid[r][s]
                let p10 = grid[r][s + 1]
                let p01 = grid[r + 1][s]
                let p11 = grid[r + 1][s + 1]
                let n00 = normalsGrid[r][s]
                let n10 = normalsGrid[r][s + 1]
                let n01 = normalsGrid[r + 1][s]
                let n11 = normalsGrid[r + 1][s + 1]
                let base = UInt32(vertices.count / 3)
                appendVertex(p00, n00)
                appendVertex(p01, n01)
                appendVertex(p10, n10)
                appendVertex(p11, n11)
                appendIndex(base)
                appendIndex(base + 1)
                appendIndex(base + 2)
                appendIndex(base + 2)
                appendIndex(base + 1)
                appendIndex(base + 3)
            }
        }
    }

    func addBox(
        center: SIMD3<Float>,
        halfExtents: SIMD3<Float>,
        xAxis: SIMD3<Float>,
        yAxis: SIMD3<Float>,
        zAxis: SIMD3<Float>
    ) {
        let cx = simd_normalize(xAxis) * halfExtents.x
        let cy = simd_normalize(yAxis) * halfExtents.y
        let cz = simd_normalize(zAxis) * halfExtents.z
        let nx = simd_normalize(xAxis)
        let ny = simd_normalize(yAxis)
        let nz = simd_normalize(zAxis)

        let p000 = center - cx - cy - cz
        let p100 = center + cx - cy - cz
        let p010 = center - cx + cy - cz
        let p110 = center + cx + cy - cz
        let p001 = center - cx - cy + cz
        let p101 = center + cx - cy + cz
        let p011 = center - cx + cy + cz
        let p111 = center + cx + cy + cz

        addQuad(p001, p101, p111, p011, normal: nz)
        addQuad(p100, p000, p010, p110, normal: -nz)
        addQuad(p101, p001, p000, p100, normal: -ny)
        addQuad(p011, p111, p110, p010, normal: ny)
        addQuad(p100, p110, p111, p101, normal: nx)
        addQuad(p000, p001, p011, p010, normal: -nx)
    }

    func buildGeometry() -> SCNGeometry? {
        guard !indices.isEmpty else { return nil }
        let vertexData = vertices.withUnsafeBufferPointer { Data(buffer: $0) }
        let normalData = normals.withUnsafeBufferPointer { Data(buffer: $0) }
        let vertexSource = SCNGeometrySource(
            data: vertexData,
            semantic: .vertex,
            vectorCount: vertices.count / 3,
            usesFloatComponents: true,
            componentsPerVector: 3,
            bytesPerComponent: MemoryLayout<Float>.size,
            dataOffset: 0,
            dataStride: MemoryLayout<Float>.size * 3
        )
        let normalSource = SCNGeometrySource(
            data: normalData,
            semantic: .normal,
            vectorCount: normals.count / 3,
            usesFloatComponents: true,
            componentsPerVector: 3,
            bytesPerComponent: MemoryLayout<Float>.size,
            dataOffset: 0,
            dataStride: MemoryLayout<Float>.size * 3
        )
        let element = SCNGeometryElement(indices: indices, primitiveType: .triangles)
        return SCNGeometry(sources: [vertexSource, normalSource], elements: [element])
    }
}

// MARK: - Rail factory

enum RailFactory {

    static func makeConnector(
        course: MachineCourse,
        stationIndex: Int,
        railMaterial: SCNMaterial,
        chromeMaterial: SCNMaterial,
        accentMaterial: SCNMaterial
    ) -> SCNNode? {
        let stations = course.stations
        guard stations.indices.contains(stationIndex) else { return nil }
        let station = stations[stationIndex]

        // Rails are deliberately rare: the opening ramp is a short track, and
        // each fast turn gets a single curved chrome bumper. The straights are
        // free flight, so the run reads as a marble bouncing through the
        // instruments rather than a train.
        var trackPieces: [(start: Double, end: Double)] = []
        if stationIndex == 0, course.startTime < station.time - 0.05 {
            trackPieces.append((start: course.startTime, end: station.time - 0.03))
        }
        let guardTurn = course.turnTime(ownedBy: stationIndex)

        guard !trackPieces.isEmpty || guardTurn != nil else { return nil }

        let rails = MeshBuilder()
        let chrome = MeshBuilder()
        let accents = MeshBuilder()
        for piece in trackPieces {
            appendRailPiece(
                course: course,
                startTime: piece.start,
                endTime: piece.end,
                rails: rails,
                chrome: chrome,
                accents: accents
            )
        }
        if let turn = guardTurn {
            appendGuardPiece(
                course: course,
                turn: turn,
                chrome: chrome,
                accents: accents
            )
        }

        let container = SCNNode()
        container.name = "rail-\(stationIndex)"
        if let geometry = rails.buildGeometry() {
            let node = SCNNode(geometry: geometry)
            node.geometry?.firstMaterial = railMaterial
            node.castsShadow = true
            container.addChildNode(node)
        }
        if let geometry = chrome.buildGeometry() {
            let node = SCNNode(geometry: geometry)
            node.geometry?.firstMaterial = chromeMaterial
            node.castsShadow = true
            container.addChildNode(node)
        }
        if let geometry = accents.buildGeometry() {
            let node = SCNNode(geometry: geometry)
            node.geometry?.firstMaterial = accentMaterial
            node.castsShadow = false
            container.addChildNode(node)
        }
        return container
    }

    /// A single curved chrome bumper on the outside of a turn. It is a guide,
    /// not a track: no ties, no second rail, just one polished bar the marble
    /// brushes past as it changes direction.
    private static func appendGuardPiece(
        course: MachineCourse,
        turn: Double,
        chrome: MeshBuilder,
        accents: MeshBuilder
    ) {
        let half: Double = 0.17
        let start = max(course.startTime, turn - half)
        let end = min(course.duration, turn + half)
        let span = end - start
        guard span > 0.01 else { return }

        let sampleCount = max(8, min(28, Int(span * 90) + 8))
        let apex = course.sample(at: turn).position
        let outward: Float = apex.x >= 0 ? 1 : -1

        var guardPoints: [SIMD3<Float>] = []
        guardPoints.reserveCapacity(sampleCount + 1)
        for i in 0...sampleCount {
            let u = Double(i) / Double(sampleCount)
            let p = course.sample(at: start + span * u).position
            guardPoints.append(SIMD3(p.x + outward * 0.30, p.y + 0.04, p.z))
        }
        chrome.addTube(points: guardPoints, radius: 0.028, sides: 6)

        // Anchor the bumper to the wall at both ends and at the apex.
        let anchors = [0, sampleCount / 2, sampleCount]
        for i in anchors {
            let p = guardPoints[i]
            let wall = SIMD3<Float>(p.x, p.y, 0.015)
            chrome.addTube(points: [wall, p], radius: 0.016, sides: 5)
            chrome.addSphere(center: wall + SIMD3(0, 0, 0.01), radius: 0.04, segments: 7, rings: 5)
            accents.addSphere(
                center: p + SIMD3(-outward * 0.018, 0, 0),
                radius: 0.022,
                segments: 6,
                rings: 4
            )
        }
    }

    private static func appendRailPiece(
        course: MachineCourse,
        startTime: Double,
        endTime: Double,
        rails: MeshBuilder,
        chrome: MeshBuilder,
        accents: MeshBuilder
    ) {
        let span = endTime - startTime
        guard span > 0.004 else { return }
        let sampleCount = max(10, min(56, Int(span * 42) + 10))

        var centers: [SIMD3<Float>] = []
        var laterals: [SIMD3<Float>] = []
        var tangents: [SIMD3<Float>] = []
        for i in 0...sampleCount {
            let u = Double(i) / Double(sampleCount)
            let time = startTime + span * u
            let sample = course.sample(at: time)
            var tangent = sample.velocity
            if simd_length(tangent) < 1e-5 {
                let a = course.sample(at: max(startTime, time - 0.01)).position
                let b = course.sample(at: min(endTime, time + 0.01)).position
                tangent = b - a
            }
            if simd_length(tangent) < 1e-5 {
                tangent = SIMD3<Float>(1, 0, 0)
            }
            tangent = simd_normalize(tangent)
            var lateral = simd_cross(tangent, SIMD3<Float>(0, 0, 1))
            if simd_length(lateral) < 1e-4 {
                lateral = SIMD3<Float>(1, 0, 0)
            }
            lateral = simd_normalize(lateral)
            centers.append(sample.position)
            laterals.append(lateral)
            tangents.append(tangent)
        }

        let railHeight: Float = 0.17
        let railHalfWidth: Float = 0.205
        var railA: [SIMD3<Float>] = []
        var railB: [SIMD3<Float>] = []
        for i in centers.indices {
            let c = centers[i] - SIMD3<Float>(0, 0, railHeight)
            railA.append(c + laterals[i] * railHalfWidth)
            railB.append(c - laterals[i] * railHalfWidth)
        }

        rails.addTube(points: railA, radius: 0.026, sides: 5)
        rails.addTube(points: railB, radius: 0.026, sides: 5)

        // Cross ties.
        var tieDistance: Float = 0
        for i in 1..<centers.count {
            tieDistance += simd_length(centers[i] - centers[i - 1])
            if tieDistance > 0.62 {
                tieDistance = 0
                let mid = (railA[i] + railB[i]) * 0.5
                chrome.addBox(
                    center: mid,
                    halfExtents: SIMD3<Float>(railHalfWidth + 0.02, 0.018, 0.024),
                    xAxis: laterals[i],
                    yAxis: SIMD3<Float>(0, 0, 1),
                    zAxis: tangents[i]
                )
            }
        }

        // Wall supports and little chrome ball joints.
        var supportDistance: Float = 0
        for i in centers.indices {
            if i > 0 {
                supportDistance += simd_length(centers[i] - centers[i - 1])
            }
            if supportDistance > 1.45 || i == centers.count - 1 {
                supportDistance = 0
                let p = centers[i]
                let wallPoint = SIMD3<Float>(p.x, p.y, 0.015)
                let railPoint = SIMD3<Float>(p.x, p.y, p.z - railHeight - 0.02)
                chrome.addTube(points: [wallPoint, railPoint], radius: 0.017, sides: 5)
                chrome.addSphere(center: wallPoint + SIMD3(0, 0, 0.01), radius: 0.043, segments: 7, rings: 5)
                accents.addSphere(
                    center: railPoint + SIMD3(0, 0, -0.012),
                    radius: 0.026,
                    segments: 6,
                    rings: 4
                )
            }
        }

        // Small glowing studs along the outside of the rail.
        var studDistance: Float = 0
        for i in centers.indices {
            if i > 0 {
                studDistance += simd_length(centers[i] - centers[i - 1])
            }
            if studDistance > 1.35 {
                studDistance = 0
                let side = laterals[i] * 0.335
                let p = centers[i] - SIMD3<Float>(0, 0, railHeight + 0.10) + side
                accents.addSphere(center: p, radius: 0.018, segments: 6, rings: 4)
            }
        }
    }
}
