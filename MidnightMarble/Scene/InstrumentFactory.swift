import Foundation
import UIKit
import SceneKit
import simd

// MARK: - A single playable station

final class StationRig {
    let station: Station
    let node: SCNNode
    let inner: SCNNode
    let palette: MoodPalette
    let neonA: SCNMaterial
    let neonB: SCNMaterial
    let rippleMaterial: SCNMaterial

    private enum Motion {
        case pad(SCNNode)
        case drum(skin: SCNNode, ripple: SCNNode)
        case key(SCNNode)
        case horn(SCNNode)
        case disc(SCNNode)
        case strings([SCNNode], baseX: [Float])
        case frog(SCNNode)
        case gong(SCNNode)
    }

    private var motion: Motion = .pad(SCNNode())
    private var padBase: SIMD3<Float> = .zero
    private var skinBase: SIMD3<Float> = .zero
    private var frogBase: SIMD3<Float> = .zero
    private var stringBase: [SIMD3<Float>] = []
    private var hitTime: Double = -1000
    private var strength: Float = 0
    private var settled = true
    private var spin: Float = 0
    private var spinVelocity: Float = 0
    private var lastUpdate: Double = -1
    private var lastRipple: Double = -1000
    private var spawnTime: Double = -1000

    private let baseNeonA: CGFloat
    private let baseNeonB: CGFloat
    private let baseScale: Float = 0.76

    // MARK: build

    init(station: Station, palette: MoodPalette, library: MaterialLibrary) {
        self.station = station
        self.palette = palette
        node = SCNNode()
        node.name = "station-\(station.index)-\(station.family.rawValue)"
        node.simdPosition = station.position
        inner = SCNNode()
        inner.scale = SCNVector3(0.76, 0.76, 0.76)
        node.addChildNode(inner)
        neonA = library.makeNeon(palette.accentA, intensity: 2.4)
        neonB = library.makeNeon(palette.accentB, intensity: 1.9)
        rippleMaterial = library.makeNeon(palette.accentA, intensity: 3.0)
        rippleMaterial.transparency = 0
        baseNeonA = 2.4
        baseNeonB = 1.9

        var motion: Motion = .pad(SCNNode())
        let pitchScale = max(0.86, min(1.14, 0.94 + Float(station.pitch - 60) * 0.0035))

        buildCommon(library: library, pitchScale: pitchScale)

        switch station.family {
        case .marimba:
            let parts = buildMarimba(library: library, scale: pitchScale)
            motion = .pad(parts)
            padBase = parts.simdPosition
        case .drum:
            let parts = buildDrum(library: library, scale: pitchScale)
            motion = .drum(skin: parts.skin, ripple: parts.ripple)
            skinBase = parts.skin.simdPosition
        case .keys:
            motion = .key(buildKeys(library: library, scale: pitchScale))
        case .horn:
            motion = .horn(buildHorn(library: library, scale: pitchScale))
        case .disc:
            motion = .disc(buildDisc(library: library, scale: pitchScale))
        case .strings:
            let parts = buildStrings(library: library, scale: pitchScale)
            motion = .strings(parts.nodes, baseX: parts.baseX)
            stringBase = parts.nodes.map { $0.simdPosition }
        case .shaker:
            let frog = buildFrog(library: library, scale: pitchScale)
            motion = .frog(frog)
            frogBase = frog.simdPosition
        case .gong:
            motion = .gong(buildGong(library: library, scale: pitchScale))
        }
        self.motion = motion
    }

    // MARK: common sculptural mount

    private func buildCommon(library: MaterialLibrary, pitchScale: Float) {
        // Backplate, bolted to the wall.
        let plate = makeBox(0.58, 0.48, 0.055, chamfer: 0.02, material: library.satinBlack)
        plate.simdPosition = SIMD3(0.06, 0.12, -0.60)
        inner.addChildNode(plate)

        let backRim = makeBox(0.64, 0.54, 0.02, chamfer: 0.025, material: library.glossBlack)
        backRim.simdPosition = SIMD3(0.06, 0.12, -0.635)
        inner.addChildNode(backRim)

        // Black arm from the wall to the instrument. Stations on the near lane
        // sit further off the wall, so the arm grows to keep every piece
        // physically hung from the surface. The rig is scaled, so convert the
        // world-space wall distance into local units.
        let localWallZ = -(max(0.36, station.position.z - 0.02)) / baseScale
        let arm = makeRod(
            from: SIMD3(0.02, 0.52, localWallZ),
            to: SIMD3(0.02, 0.38, -0.40),
            radius: 0.032,
            material: library.glossBlack
        )
        inner.addChildNode(arm)

        let anchor = makeSphere(radius: 0.055, material: library.chrome, segments: 10)
        anchor.simdPosition = SIMD3(0.02, 0.52, localWallZ + 0.012 / baseScale)
        inner.addChildNode(anchor)

        // Signature rod with chrome weights, echoing the reference sculpture.
        let side: Float = station.index % 2 == 0 ? -1 : 1
        let rodY: Float = 0.58 + (station.index % 3 == 0 ? 0.05 : 0)
        let decor = makeRod(
            from: SIMD3(side * 0.82, rodY, -0.48),
            to: SIMD3(-side * 0.80, rodY - 0.05, -0.48),
            radius: 0.017,
            material: library.chrome
        )
        inner.addChildNode(decor)
        for x in [side * 0.82, -side * 0.80] {
            let ball = makeSphere(radius: 0.048, material: library.chrome, segments: 10)
            ball.simdPosition = SIMD3(x, rodY, -0.48)
            inner.addChildNode(ball)
        }

        let lower = makeRod(
            from: SIMD3(side * 0.62, -0.46, -0.57),
            to: SIMD3(-side * 0.36, -0.51, -0.57),
            radius: 0.014,
            material: library.chrome
        )
        inner.addChildNode(lower)
        for x in [side * 0.62, -side * 0.36] {
            let ball = makeSphere(radius: 0.032, material: library.chrome, segments: 8)
            ball.simdPosition = SIMD3(x, x == side * 0.62 ? -0.46 : -0.51, -0.57)
            inner.addChildNode(ball)
        }

        // Small neon underline.
        let underline = makeBox(0.72, 0.014, 0.014, chamfer: 0.005, material: neonA)
        underline.simdPosition = SIMD3(0.02, -0.43, -0.50)
        underline.castsShadow = false
        inner.addChildNode(underline)

        // An occasional neon halo behind the instrument.
        if station.index % 3 == 1 {
            let torus = SCNTorus(ringRadius: 0.60, pipeRadius: 0.008)
            torus.ringSegmentCount = 48
            torus.pipeSegmentCount = 6
            let halo = SCNNode(geometry: torus)
            halo.geometry?.firstMaterial = neonB
            halo.simdPosition = SIMD3(0.02, 0.10, -0.66)
            halo.eulerAngles.x = Float.pi / 2
            halo.scale = SCNVector3(1.0, 0.72, 1.0)
            halo.castsShadow = false
            inner.addChildNode(halo)
        }
    }

    // MARK: family builders

    private func buildMarimba(library: MaterialLibrary, scale: Float) -> SCNNode {
        let frame = makeBox(1.16 * scale, 0.80, 0.10, chamfer: 0.035, material: library.glossBlack)
        frame.simdPosition = SIMD3(0, 0.02, -0.47)
        inner.addChildNode(frame)

        let padGroup = SCNNode()
        padGroup.simdPosition = SIMD3(0, 0.02, -0.29)

        let pad = makeBox(0.92 * scale, 0.56, 0.045, chamfer: 0.018, material: neonA)
        pad.castsShadow = false
        padGroup.addChildNode(pad)

        for i in -1...1 {
            let divider = makeRod(
                from: SIMD3(-0.42 * scale, Float(i) * 0.145, 0.045),
                to: SIMD3(0.42 * scale, Float(i) * 0.145, 0.045),
                radius: 0.008,
                material: library.chrome
            )
            padGroup.addChildNode(divider)
        }

        let lip = makeBox(0.94 * scale, 0.06, 0.06, chamfer: 0.015, material: library.brushedSteel)
        lip.simdPosition = SIMD3(0, -0.31, -0.02)
        padGroup.addChildNode(lip)
        inner.addChildNode(padGroup)

        for x in [-0.48 * scale, 0.48 * scale] {
            let bolt = makeSphere(radius: 0.034, material: library.chrome, segments: 8)
            bolt.simdPosition = SIMD3(x, 0.40, -0.47)
            inner.addChildNode(bolt)
        }
        return padGroup
    }

    private func buildDrum(library: MaterialLibrary, scale: Float) -> (skin: SCNNode, ripple: SCNNode) {
        let radius = 0.36 * scale
        let body = SCNCylinder(radius: CGFloat(radius), height: 0.34)
        body.radialSegmentCount = 32
        let bodyNode = SCNNode(geometry: body)
        bodyNode.geometry?.firstMaterial = library.satinBlack
        bodyNode.simdPosition = SIMD3(0, 0.02, -0.45)
        bodyNode.eulerAngles.x = Float.pi / 2
        bodyNode.castsShadow = true
        inner.addChildNode(bodyNode)

        let skinGroup = SCNNode()
        skinGroup.simdPosition = SIMD3(0, 0.02, -0.27)

        let skin = SCNCylinder(radius: CGFloat(radius * 0.94), height: 0.012)
        skin.radialSegmentCount = 40
        let skinNode = SCNNode(geometry: skin)
        skinNode.geometry?.firstMaterial = library.cream
        skinNode.eulerAngles.x = Float.pi / 2
        skinNode.castsShadow = false
        skinGroup.addChildNode(skinNode)

        let rim = SCNTorus(ringRadius: CGFloat(radius * 0.98), pipeRadius: 0.025)
        rim.ringSegmentCount = 40
        rim.pipeSegmentCount = 8
        let rimNode = SCNNode(geometry: rim)
        rimNode.geometry?.firstMaterial = library.chrome
        rimNode.eulerAngles.x = Float.pi / 2
        rimNode.simdPosition = SIMD3(0, 0, 0.006)
        skinGroup.addChildNode(rimNode)

        let neonRim = SCNTorus(ringRadius: CGFloat(radius * 1.02), pipeRadius: 0.009)
        neonRim.ringSegmentCount = 40
        neonRim.pipeSegmentCount = 6
        let neonNode = SCNNode(geometry: neonRim)
        neonNode.geometry?.firstMaterial = neonA
        neonNode.eulerAngles.x = Float.pi / 2
        neonNode.simdPosition = SIMD3(0, 0, 0.012)
        neonNode.castsShadow = false
        skinGroup.addChildNode(neonNode)
        inner.addChildNode(skinGroup)

        let ripple = SCNTorus(ringRadius: CGFloat(radius * 0.62), pipeRadius: 0.006)
        ripple.ringSegmentCount = 32
        ripple.pipeSegmentCount = 6
        let rippleNode = SCNNode(geometry: ripple)
        rippleNode.geometry?.firstMaterial = rippleMaterial
        rippleNode.eulerAngles.x = Float.pi / 2
        rippleNode.simdPosition = SIMD3(0, 0.02, -0.25)
        rippleNode.castsShadow = false
        rippleNode.scale = SCNVector3(0.6, 0.6, 0.6)
        inner.addChildNode(rippleNode)

        return (skinGroup, rippleNode)
    }

    private func buildKeys(library: MaterialLibrary, scale: Float) -> SCNNode {
        let cube = makeBox(0.52, 0.52, 0.52, chamfer: 0.035, material: library.glossBlack)
        cube.simdPosition = SIMD3(0.37, 0.15, -0.52)
        inner.addChildNode(cube)

        let face = makeBox(0.32, 0.32, 0.02, chamfer: 0.012, material: neonB)
        face.simdPosition = SIMD3(0.37, 0.15, -0.247)
        face.castsShadow = false
        inner.addChildNode(face)

        let sidePanel = makeBox(0.02, 0.28, 0.28, chamfer: 0.01, material: neonA)
        sidePanel.simdPosition = SIMD3(0.626, 0.15, -0.52)
        sidePanel.castsShadow = false
        inner.addChildNode(sidePanel)

        let pivot = SCNNode()
        pivot.simdPosition = SIMD3(0.64, -0.12, -0.30)
        let key = makeBox(0.62, 0.075, 0.055, chamfer: 0.012, material: library.satinBlack)
        key.simdPosition = SIMD3(-0.31, 0, 0.0)
        pivot.addChildNode(key)
        let tip = makeSphere(radius: 0.038, material: library.chrome, segments: 10)
        tip.simdPosition = SIMD3(-0.61, 0.02, 0.0)
        pivot.addChildNode(tip)
        let hinge = makeCylinder(radius: 0.035, height: 0.12, material: library.chrome)
        hinge.eulerAngles.x = Float.pi / 2
        hinge.simdPosition = SIMD3(0, 0, 0)
        pivot.addChildNode(hinge)
        inner.addChildNode(pivot)
        return pivot
    }

    private func buildHorn(library: MaterialLibrary, scale: Float) -> SCNNode {
        let pivot = SCNNode()
        pivot.simdPosition = SIMD3(0.34, 0.34, -0.40)

        let bell = SCNCone(topRadius: 0.045, bottomRadius: 0.30 * CGFloat(scale), height: 0.34)
        bell.radialSegmentCount = 36
        let bellNode = SCNNode(geometry: bell)
        bellNode.geometry?.firstMaterial = library.copper
        bellNode.eulerAngles.x = -Float.pi / 2
        bellNode.simdPosition = SIMD3(0, 0.02, 0.09)
        bellNode.castsShadow = true
        pivot.addChildNode(bellNode)

        let rim = SCNTorus(ringRadius: 0.30 * CGFloat(scale), pipeRadius: 0.022)
        rim.ringSegmentCount = 36
        rim.pipeSegmentCount = 8
        let rimNode = SCNNode(geometry: rim)
        rimNode.geometry?.firstMaterial = library.copper
        rimNode.eulerAngles.x = Float.pi / 2
        rimNode.simdPosition = SIMD3(0, 0.02, 0.26)
        pivot.addChildNode(rimNode)

        let innerGlow = SCNCylinder(radius: 0.24, height: 0.012)
        innerGlow.radialSegmentCount = 32
        let glowNode = SCNNode(geometry: innerGlow)
        glowNode.geometry?.firstMaterial = neonB
        glowNode.eulerAngles.x = Float.pi / 2
        glowNode.simdPosition = SIMD3(0, 0.02, 0.155)
        glowNode.castsShadow = false
        pivot.addChildNode(glowNode)

        // Curved-ish neck back to the wall.
        let neck = makeRod(
            from: SIMD3(0, 0.02, 0.02),
            to: SIMD3(0, -0.18, -0.30),
            radius: 0.042,
            material: library.copper
        )
        pivot.addChildNode(neck)
        let brace = makeRod(
            from: SIMD3(0, -0.18, -0.30),
            to: SIMD3(0, -0.42, -0.36),
            radius: 0.032,
            material: library.satinBlack
        )
        pivot.addChildNode(brace)

        let contact = makeSphere(radius: 0.042, material: library.chrome, segments: 10)
        contact.simdPosition = SIMD3(-0.19, -0.20, 0.23)
        pivot.addChildNode(contact)
        inner.addChildNode(pivot)
        return pivot
    }

    private func buildDisc(library: MaterialLibrary, scale: Float) -> SCNNode {
        let pivot = SCNNode()
        pivot.simdPosition = SIMD3(0.55, 0.28, -0.30)

        let radius = 0.48 * CGFloat(scale)
        let disc = SCNCylinder(radius: radius, height: 0.055)
        disc.radialSegmentCount = 48
        let discNode = SCNNode(geometry: disc)
        discNode.geometry?.firstMaterial = library.glossBlack
        discNode.eulerAngles.x = Float.pi / 2
        discNode.castsShadow = true
        pivot.addChildNode(discNode)

        let rim = SCNTorus(ringRadius: radius * 0.995, pipeRadius: 0.012)
        rim.ringSegmentCount = 48
        rim.pipeSegmentCount = 6
        let rimNode = SCNNode(geometry: rim)
        rimNode.geometry?.firstMaterial = neonB
        rimNode.eulerAngles.x = Float.pi / 2
        rimNode.simdPosition = SIMD3(0, 0, 0.034)
        rimNode.castsShadow = false
        pivot.addChildNode(rimNode)

        for r in [0.22, 0.34] {
            let groove = SCNTorus(ringRadius: radius * CGFloat(r / 0.48), pipeRadius: 0.0035)
            groove.ringSegmentCount = 40
            groove.pipeSegmentCount = 4
            let node = SCNNode(geometry: groove)
            node.geometry?.firstMaterial = library.brushedSteel
            node.eulerAngles.x = Float.pi / 2
            node.simdPosition = SIMD3(0, 0, 0.033)
            pivot.addChildNode(node)
        }

        let hub = makeCylinder(radius: 0.085, height: 0.07, material: library.chrome)
        hub.eulerAngles.x = Float.pi / 2
        hub.simdPosition = SIMD3(0, 0, 0.04)
        pivot.addChildNode(hub)

        let spindle = makeRod(
            from: SIMD3(0, 0, -0.34),
            to: SIMD3(0, 0, -0.02),
            radius: 0.022,
            material: library.chrome
        )
        pivot.addChildNode(spindle)

        let counterRod = makeRod(
            from: SIMD3(-0.62, 0.55, -0.42),
            to: SIMD3(0.20, 0.74, -0.46),
            radius: 0.014,
            material: library.chrome
        )
        pivot.addChildNode(counterRod)
        let counterBall = makeSphere(radius: 0.038, material: library.chrome, segments: 8)
        counterBall.simdPosition = SIMD3(0.20, 0.74, -0.46)
        pivot.addChildNode(counterBall)

        inner.addChildNode(pivot)
        return pivot
    }

    private func buildStrings(library: MaterialLibrary, scale: Float) -> (nodes: [SCNNode], baseX: [Float]) {
        let frame = SCNNode()
        frame.simdPosition = SIMD3(0, 0.02, -0.52)

        for x in [Float(-0.43), 0.43] {
            let post = makeRod(
                from: SIMD3(x, -0.52, 0),
                to: SIMD3(x, 0.56, 0),
                radius: 0.035,
                material: library.glossBlack
            )
            frame.addChildNode(post)
            let cap = makeSphere(radius: 0.055, material: library.chrome, segments: 10)
            cap.simdPosition = SIMD3(x, 0.56, 0)
            frame.addChildNode(cap)
        }
        let top = makeRod(
            from: SIMD3(-0.43, 0.53, 0),
            to: SIMD3(0.43, 0.53, 0),
            radius: 0.025,
            material: library.glossBlack
        )
        frame.addChildNode(top)
        let bottom = makeRod(
            from: SIMD3(-0.43, -0.50, 0),
            to: SIMD3(0.43, -0.50, 0),
            radius: 0.025,
            material: library.glossBlack
        )
        frame.addChildNode(bottom)
        inner.addChildNode(frame)

        var strings: [SCNNode] = []
        var bases: [Float] = []
        for i in 0..<3 {
            let x = (Float(i) - 1) * 0.17
            let string = makeCylinder(radius: 0.0065, height: 1.02, material: library.brushedSteel)
            string.simdPosition = SIMD3(x, 0.02, -0.285)
            string.castsShadow = false
            inner.addChildNode(string)
            strings.append(string)
            bases.append(x)
        }

        let glow = makeBox(0.85, 0.012, 0.012, chamfer: 0.004, material: neonA)
        glow.simdPosition = SIMD3(0, -0.48, -0.47)
        glow.castsShadow = false
        inner.addChildNode(glow)
        return (strings, bases)
    }

    private func buildFrog(library: MaterialLibrary, scale: Float) -> SCNNode {
        let frog = SCNNode()
        frog.simdPosition = SIMD3(0.38, 0.04, -0.52)

        let body = SCNSphere(radius: 0.26)
        body.segmentCount = 28
        let bodyNode = SCNNode(geometry: body)
        bodyNode.geometry?.firstMaterial = library.greenCeramic
        bodyNode.scale = SCNVector3(1.18, 0.88, 1.02)
        bodyNode.castsShadow = true
        frog.addChildNode(bodyNode)

        let belly = SCNSphere(radius: 0.20)
        belly.segmentCount = 24
        let bellyNode = SCNNode(geometry: belly)
        bellyNode.geometry?.firstMaterial = library.greenLight
        bellyNode.scale = SCNVector3(1.05, 0.72, 0.55)
        bellyNode.simdPosition = SIMD3(0, -0.06, 0.16)
        bellyNode.castsShadow = false
        frog.addChildNode(bellyNode)

        for x in [Float(-0.16), 0.16] {
            let eye = SCNSphere(radius: 0.085)
            eye.segmentCount = 20
            let eyeNode = SCNNode(geometry: eye)
            eyeNode.geometry?.firstMaterial = library.cream
            eyeNode.simdPosition = SIMD3(x, 0.20, 0.11)
            eyeNode.castsShadow = true
            frog.addChildNode(eyeNode)

            let pupil = SCNSphere(radius: 0.038)
            pupil.segmentCount = 16
            let pupilNode = SCNNode(geometry: pupil)
            pupilNode.geometry?.firstMaterial = library.rubber
            pupilNode.simdPosition = SIMD3(x, 0.21, 0.185)
            frog.addChildNode(pupilNode)
        }

        let hat = makeCylinder(radius: 0.12, height: 0.045, material: library.gold)
        hat.simdPosition = SIMD3(0, 0.245, 0.02)
        frog.addChildNode(hat)
        let hatTop = makeCylinder(radius: 0.155, height: 0.035, material: library.gold)
        hatTop.simdPosition = SIMD3(0, 0.285, 0.02)
        frog.addChildNode(hatTop)

        for x in [Float(-0.28), 0.28] {
            for z in [Float(-0.10), 0.14] {
                let leg = SCNCapsule(capRadius: 0.045, height: 0.18)
                let legNode = SCNNode(geometry: leg)
                legNode.geometry?.firstMaterial = library.greenCeramic
                legNode.simdPosition = SIMD3(x, -0.20, z)
                legNode.eulerAngles.z = x < 0 ? -0.4 : 0.4
                frog.addChildNode(legNode)
            }
        }

        let base = makeCylinder(radius: 0.34, height: 0.06, material: library.satinBlack)
        base.simdPosition = SIMD3(0.36, -0.30, -0.55)
        inner.addChildNode(base)
        let rod = makeRod(
            from: SIMD3(0.38, -0.28, -0.55),
            to: SIMD3(0.38, -0.10, -0.44),
            radius: 0.022,
            material: library.chrome
        )
        inner.addChildNode(rod)
        let glow = makeBox(0.52, 0.012, 0.012, chamfer: 0.004, material: neonA)
        glow.simdPosition = SIMD3(0.34, -0.25, -0.42)
        glow.castsShadow = false
        inner.addChildNode(glow)

        inner.addChildNode(frog)
        return frog
    }

    private func buildGong(library: MaterialLibrary, scale: Float) -> SCNNode {
        let pivot = SCNNode()
        pivot.simdPosition = SIMD3(0.52, 0.50, -0.30)

        let radius = 0.56 * CGFloat(scale)
        let disc = SCNCylinder(radius: radius, height: 0.035)
        disc.radialSegmentCount = 56
        let discNode = SCNNode(geometry: disc)
        discNode.geometry?.firstMaterial = library.copper
        discNode.eulerAngles.x = Float.pi / 2
        discNode.castsShadow = true
        pivot.addChildNode(discNode)

        for r in [0.22, 0.37, 0.48] {
            let groove = SCNTorus(ringRadius: radius * CGFloat(r), pipeRadius: 0.0035)
            groove.ringSegmentCount = 48
            groove.pipeSegmentCount = 4
            let node = SCNNode(geometry: groove)
            node.geometry?.firstMaterial = library.brushedSteel
            node.eulerAngles.x = Float.pi / 2
            node.simdPosition = SIMD3(0, 0, 0.022)
            pivot.addChildNode(node)
        }

        let rim = SCNTorus(ringRadius: radius * 0.98, pipeRadius: 0.008)
        rim.ringSegmentCount = 48
        rim.pipeSegmentCount = 6
        let rimNode = SCNNode(geometry: rim)
        rimNode.geometry?.firstMaterial = neonB
        rimNode.eulerAngles.x = Float.pi / 2
        rimNode.simdPosition = SIMD3(0, 0, 0.022)
        rimNode.castsShadow = false
        pivot.addChildNode(rimNode)

        let hub = makeCylinder(radius: 0.11, height: 0.08, material: library.gold)
        hub.eulerAngles.x = Float.pi / 2
        hub.simdPosition = SIMD3(0, 0, 0.04)
        pivot.addChildNode(hub)

        let hanger = makeRod(
            from: SIMD3(0.32, 0.84, -0.62),
            to: SIMD3(0.06, 0.30, -0.22),
            radius: 0.02,
            material: library.chrome
        )
        inner.addChildNode(hanger)
        inner.addChildNode(pivot)
        return pivot
    }

    // MARK: performance

    func beginSpawn(at time: Double) {
        spawnTime = time
        inner.scale = SCNVector3(0.01, 0.01, 0.01)
        inner.simdPosition = SIMD3(0, 0, -0.40)
        inner.opacity = 0
    }

    func hit(at time: Double, strength: Float) {
        hitTime = time
        self.strength = max(0.25, min(1.25, strength))
        settled = false
        if case .disc = motion {
            let direction: Float = station.index % 2 == 0 ? 1 : -1
            spinVelocity += direction * (7.5 + self.strength * 12)
            spinVelocity = max(-28, min(28, spinVelocity))
        }
        lastRipple = time
    }

    func update(now: Double) {
        updateSpawn(now: now)

        let u = now - hitTime
        if u < 0 { return }

        // The whole instrument recoils into the wall on impact and springs
        // back. This is what makes a hit feel like it transferred energy.
        if u < 1.2 {
            let recoil = Float(exp(-6.5 * u) * sin(30 * u)) * 0.085
            inner.simdPosition = SIMD3(0, 0, -recoil)
            inner.eulerAngles.x = recoil * 0.45
        }

        if case .disc = motion {
            let elapsed = lastUpdate > 0 ? max(0, min(0.06, now - lastUpdate)) : 0
            lastUpdate = now
            if abs(spinVelocity) > 0.01 {
                spin += spinVelocity * Float(elapsed)
                spinVelocity *= exp(-1.35 * Float(elapsed))
            }
            if let node = discPivot(), u < 8 {
                node.eulerAngles.z = spin
                node.eulerAngles.x = 0.015 * Float(exp(-1.6 * u) * sin(4.2 * u))
            }
        }

        if u < 4.2 {
            let damping: Double
            switch motion {
            case .pad: damping = 9.5
            case .drum: damping = 8.0
            case .key: damping = 10.0
            case .horn: damping = 2.1
            case .disc: damping = 1.4
            case .strings: damping = 3.8
            case .frog: damping = 5.5
            case .gong: damping = 1.25
            }
            let e = exp(-damping * u)
            let amp = Double(strength)

            switch motion {
            case .pad(let pad):
                let amount = Float(abs(e * sin(28 * u))) * Float(amp) * 0.045
                pad.simdPosition = padBase - SIMD3(0, 0, amount)
                pad.scale = SCNVector3(1.0 + Float(e) * 0.012, 1.0 + Float(e) * 0.012, 1.0)
            case .drum(let skin, let ripple):
                let amount = Float(abs(e * sin(32 * u))) * Float(amp) * 0.022
                skin.simdPosition = skinBase - SIMD3(0, 0, amount)
                let progress = min(1.0, u / 0.55)
                let scale = Float(0.6 + progress * 2.0) + Float(amp) * 0.15
                ripple.scale = SCNVector3(scale, scale, scale)
                rippleMaterial.transparency = CGFloat(max(0.0, (1.0 - progress) * 0.8))
                ripple.simdPosition = SIMD3(0, 0.02, -0.25)
            case .key(let pivot):
                let angle = Float(e * sin(24 * u)) * Float(amp) * 0.34
                pivot.eulerAngles = SCNVector3(0, 0, -max(0, angle))
            case .horn(let pivot):
                let angle = Float(e * sin(3.1 * u)) * Float(amp)
                pivot.eulerAngles = SCNVector3(0.12 * angle, 0.02 * angle, 0.16 * angle)
            case .disc:
                break
            case .strings(let nodes, let bases):
                for (i, string) in nodes.enumerated() {
                    let phase = Double(i) * 1.7
                    let wiggle = Float(e * sin(58 * u + phase)) * Float(amp) * 0.016
                    string.simdPosition = SIMD3(
                        bases[i] + wiggle,
                        0.02,
                        -0.285 + wiggle * 0.2
                    )
                }
            case .frog(let frog):
                let hop = Float(abs(e * sin(21 * u))) * Float(amp) * 0.16
                frog.simdPosition = frogBase + SIMD3(0, hop, 0)
                let squash = 1.0 + Float(e * sin(21 * u + 1.0)) * 0.07
                frog.scale = SCNVector3(1.0 / squash, squash, 1.0 / squash)
                frog.eulerAngles.z = Float(e * sin(18 * u)) * 0.05
            case .gong(let pivot):
                let angle = Float(e * sin(2.5 * u)) * Float(amp)
                pivot.eulerAngles = SCNVector3(0.10 * angle, 0.12 * angle, 0.02 * angle)
            }

            let glow = Float(exp(-4.8 * u)) * Float(amp)
            neonA.emission.intensity = baseNeonA + CGFloat(glow * 7.0)
            neonB.emission.intensity = baseNeonB + CGFloat(glow * 5.0)
            if u > 4.1 && !settled {
                settled = true
                resetVisuals()
            }
        } else if !settled {
            settled = true
            resetVisuals()
        }

        if u > 2.0 && rippleMaterial.transparency > 0 {
            rippleMaterial.transparency = 0
        }

        // Slow per-station shimmer so the machine reads as powered even between
        // hits, without washing out the brighter strike glow.
        let idle = 0.12 + 0.07 * sin(now * 1.6 + Double(station.index) * 0.8)
        neonA.emission.intensity = max(neonA.emission.intensity, baseNeonA + CGFloat(idle))
        neonB.emission.intensity = max(
            neonB.emission.intensity,
            baseNeonB + CGFloat(idle * 0.6)
        )
    }

    private func updateSpawn(now: Double) {
        guard spawnTime > -999 else { return }
        let raw = (now - spawnTime) / 0.55
        if raw <= 0 {
            inner.scale = SCNVector3(0.001, 0.001, 0.001)
            inner.simdPosition = SIMD3(0, 0, -0.40)
            inner.opacity = 0
            return
        }
        let p = min(1, raw)
        if p >= 1 {
            inner.scale = SCNVector3(baseScale, baseScale, baseScale)
            inner.simdPosition = .zero
            inner.opacity = 1
            spawnTime = -1000
            return
        }
        let eased = Float(1 - pow(Double(1 - p), 3.0))
        let overshoot = 1 + 0.20 * sin(Float(p) * .pi * 2.4) * (1 - Float(p))
        let s = baseScale * eased * overshoot
        inner.scale = SCNVector3(s, s, s)
        inner.simdPosition = SIMD3(0, 0, -0.40 * (1 - eased))
        inner.opacity = CGFloat(eased)
    }

    private func discPivot() -> SCNNode? {
        if case .disc(let node) = motion { return node }
        return nil
    }

    private func resetVisuals() {
        switch motion {
        case .pad(let pad):
            pad.simdPosition = padBase
            pad.scale = SCNVector3(1, 1, 1)
        case .drum(let skin, let ripple):
            skin.simdPosition = skinBase
            ripple.scale = SCNVector3(0.6, 0.6, 0.6)
            rippleMaterial.transparency = 0
        case .key(let pivot):
            pivot.eulerAngles = SCNVector3(0, 0, 0)
        case .horn(let pivot):
            pivot.eulerAngles = SCNVector3(0, 0, 0)
        case .disc(let pivot):
            pivot.eulerAngles.x = 0
        case .strings(let nodes, let bases):
            for (i, string) in nodes.enumerated() {
                string.simdPosition = SIMD3(bases[i], 0.02, -0.285)
            }
        case .frog(let frog):
            frog.simdPosition = frogBase
            frog.scale = SCNVector3(1, 1, 1)
            frog.eulerAngles.z = 0
        case .gong(let pivot):
            pivot.eulerAngles = SCNVector3(0, 0, 0)
        }
        inner.simdPosition = .zero
        inner.eulerAngles = SCNVector3(0, 0, 0)
        neonA.emission.intensity = baseNeonA
        neonB.emission.intensity = baseNeonB
        rippleMaterial.transparency = 0
    }
}

// MARK: - Node helpers

func makeBox(
    _ width: Float,
    _ height: Float,
    _ length: Float,
    chamfer: Float = 0.02,
    material: SCNMaterial
) -> SCNNode {
    let box = SCNBox(
        width: CGFloat(width),
        height: CGFloat(height),
        length: CGFloat(length),
        chamferRadius: CGFloat(chamfer)
    )
    box.chamferSegmentCount = 3
    box.firstMaterial = material
    let node = SCNNode(geometry: box)
    node.castsShadow = true
    return node
}

func makeCylinder(radius: Float, height: Float, material: SCNMaterial) -> SCNNode {
    let cylinder = SCNCylinder(radius: CGFloat(radius), height: CGFloat(height))
    cylinder.radialSegmentCount = 24
    cylinder.firstMaterial = material
    let node = SCNNode(geometry: cylinder)
    node.castsShadow = true
    return node
}

func makeSphere(radius: Float, material: SCNMaterial, segments: Int = 16) -> SCNNode {
    let sphere = SCNSphere(radius: CGFloat(radius))
    sphere.segmentCount = segments
    sphere.firstMaterial = material
    let node = SCNNode(geometry: sphere)
    node.castsShadow = true
    return node
}

func makeRod(
    from: SIMD3<Float>,
    to: SIMD3<Float>,
    radius: Float,
    material: SCNMaterial
) -> SCNNode {
    let delta = to - from
    let length = simd_length(delta)
    guard length > 1e-5 else { return SCNNode() }
    let cylinder = SCNCylinder(radius: CGFloat(radius), height: CGFloat(length))
    cylinder.radialSegmentCount = 16
    cylinder.firstMaterial = material
    let node = SCNNode(geometry: cylinder)
    node.simdPosition = (from + to) * 0.5
    let yAxis = SIMD3<Float>(0, 1, 0)
    let direction = delta / length
    let dot = min(1, max(-1, simd_dot(yAxis, direction)))
    if dot > 0.9999 {
        // already aligned
    } else if dot < -0.9999 {
        node.simdOrientation = simd_quatf(angle: Float.pi, axis: SIMD3<Float>(1, 0, 0))
    } else {
        let axis = simd_normalize(simd_cross(yAxis, direction))
        node.simdOrientation = simd_quatf(angle: acos(dot), axis: axis)
    }
    node.castsShadow = true
    return node
}
