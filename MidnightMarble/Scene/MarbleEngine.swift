import Foundation
import Combine
import UIKit
import SceneKit
import AVFoundation
import QuartzCore
import simd

struct EngineAlert: Identifiable {
    let id = UUID()
    let title: String
    let message: String
}

final class MarbleEngine: NSObject, ObservableObject, AVAudioPlayerDelegate {

    // MARK: UI state
    @Published var currentTime: Double = 0
    @Published var duration: Double = 0
    @Published var trackTitle: String = "Midnight Marble"
    @Published var isDemo: Bool = true
    @Published var isPlaying: Bool = false
    @Published var isAnalyzing: Bool = false
    @Published var showIntro: Bool = true
    @Published var ended: Bool = false
    @Published var accentColor: UIColor = MoodPalette.all[0].accentA
    @Published var noteCount: Int = 0
    @Published var moodName: String = MoodPalette.all[0].name
    @Published var alert: EngineAlert?

    // MARK: Scene
    let scene = SCNScene()
    private let materials = MaterialLibrary()
    private let sceneRoot = SCNNode()
    private let cameraRig = SCNNode()
    private let cameraNode = SCNNode()
    private let keyLightNode = SCNNode()
    private let washANode = SCNNode()
    private let washBNode = SCNNode()
    private let ambientNode = SCNNode()
    private let fillNode = SCNNode()
    private let rimNode = SCNNode()
    private let wallNode = SCNNode()
    private let machineRoot = SCNNode()
    private let railRoot = SCNNode()
    private let decorRoot = SCNNode()
    private let fxRoot = SCNNode()
    private let ballRoot = SCNNode()
    private let ballCore = SCNNode()
    private let ballShell = SCNNode()
    private let ballShadow = SCNNode()
    private var flashPool: [FlashRig] = []
    private var cameraNodeReference: SCNCamera?

    private var wallMaterial: SCNMaterial { materials.wall }

    // MARK: Course + audio
    private var course: MachineCourse?
    private var score: [HitEvent] = []
    private var player: AVAudioPlayer?
    private var trackURL: URL?
    private var displayLink: CADisplayLink?
    private weak var sceneView: SCNView?

    private var timeline: Double = 0
    private var lastTick: CFTimeInterval = 0
    private var lastUIUpdate: Double = 0
    private var lastMoodUpdate: Double = 0
    private var lastMoodIndex: Int = -1
    private var lastEventTime: Double = -1
    private var nextEventIndex: Int = 0
    private var lastHapticTime: Double = -1
    private var outputLatency: Double = 0.02
    private var hasBegun = false
    private var isSeekInProgress = false

    private var activeRigs: [Int: StationRig] = [:]
    private var activeRails: [Int: SCNNode] = [:]
    private var activeDecor: [Int: SCNNode] = [:]

    private var cameraPosition = SIMD3<Float>(0, 3, 11.5)
    private var cameraTarget = SIMD3<Float>(0, 0, 0.9)
    private var cameraInitialised = false
    private var idleClock: Double = 0
    private var shakeAmount: Float = 0
    private var shakePhase: Double = 0
    private var ballSpin = simd_quatf(angle: 0, axis: SIMD3(0, 1, 0))
    private var previousBallPosition: SIMD3<Float>?
    private var lastBallVelocityY: Float = 0
    private var landingTime: Double = -1000
    private var currentPalette = MoodPalette.all[0]

    // MARK: quality
    private var renderScale: CGFloat = 2.5
    private var qualityAccumulator: CFTimeInterval = 0
    private var qualityFrames: Int = 0
    private var lastQualityCheck: CFTimeInterval = 0
    private var lastScaleChange: CFTimeInterval = 0

    private let haptics = UIImpactFeedbackGenerator(style: .soft)
    private let ballRadius: Float = 0.26

    // MARK: - lifecycle

    override init() {
        super.init()
        // The audio session is activated on the first play, so opening the app
        // (and browsing the title screen) does not interrupt other audio.
        buildScene()
        registerObservers()
        haptics.prepare()
        loadDemo()
    }

    deinit {
        displayLink?.invalidate()
        NotificationCenter.default.removeObserver(self)
    }

    // MARK: - scene assembly

    private func buildScene() {
        scene.background.contents = UIColor(red: 0.05, green: 0.045, blue: 0.06, alpha: 1)
        scene.lightingEnvironment.contents = TextureFactory.environmentMap()
        scene.lightingEnvironment.intensity = 1.15

        sceneRoot.name = "engineRoot"
        scene.rootNode.addChildNode(sceneRoot)

        // Wall — a vast, softly imperfect studio surface.
        let wallGeometry = SCNPlane(width: 140, height: 1400)
        wallGeometry.widthSegmentCount = 1
        wallGeometry.heightSegmentCount = 1
        wallGeometry.firstMaterial = materials.wall
        wallNode.geometry = wallGeometry
        wallNode.castsShadow = false
        wallNode.simdPosition = SIMD3(0, -600, 0)
        sceneRoot.addChildNode(wallNode)

        machineRoot.name = "stations"
        railRoot.name = "rails"
        decorRoot.name = "decor"
        fxRoot.name = "fx"
        sceneRoot.addChildNode(machineRoot)
        sceneRoot.addChildNode(railRoot)
        sceneRoot.addChildNode(decorRoot)
        sceneRoot.addChildNode(fxRoot)

        buildCamera()
        buildLights()
        buildBall()
        buildAtmosphere()
        buildFlashPool()
    }

    private func buildCamera() {
        let camera = SCNCamera()
        camera.fieldOfView = 55
        camera.projectionDirection = .vertical
        camera.zNear = 0.05
        camera.zFar = 300
        camera.wantsHDR = true
        camera.wantsExposureAdaptation = false
        camera.exposureOffset = 0.12
        camera.bloomIntensity = 0.72
        camera.bloomThreshold = 0.78
        camera.bloomBlurRadius = 13
        camera.vignettingIntensity = 0.12
        camera.vignettingPower = 4.6
        camera.motionBlurIntensity = 0.06
        camera.saturation = 1.05
        camera.contrast = 0.03
        // A touch of lens character: fine grain and a hint of colour fringing.
        camera.grainIntensity = 0.045
        camera.grainIsColored = false
        camera.grainScale = 1.4
        camera.colorFringeIntensity = 0.18
        camera.colorFringeStrength = 0.9
        camera.wantsDepthOfField = true
        camera.fStop = 3.2
        camera.apertureBladeCount = 7
        camera.focusDistance = 9.5
        camera.screenSpaceAmbientOcclusionIntensity = 0.85
        camera.screenSpaceAmbientOcclusionRadius = 0.55
        cameraNode.camera = camera
        cameraNodeReference = camera
        cameraRig.addChildNode(cameraNode)
        sceneRoot.addChildNode(cameraRig)

        // A weak on-camera fill gives chrome and lacquer a crisp highlight.
        let fill = SCNLight()
        fill.type = .omni
        fill.color = UIColor(white: 1.0, alpha: 1.0)
        fill.intensity = 95
        fill.attenuationStartDistance = 2
        fill.attenuationEndDistance = 24
        fillNode.light = fill
        fillNode.simdPosition = SIMD3(0.4, 1.2, 1.8)
        cameraRig.addChildNode(fillNode)
    }

    private func buildLights() {
        let ambient = SCNLight()
        ambient.type = .ambient
        ambient.color = UIColor(white: 0.55, alpha: 1)
        ambient.intensity = 130
        ambientNode.light = ambient
        sceneRoot.addChildNode(ambientNode)

        let key = SCNLight()
        key.type = .directional
        key.color = UIColor(white: 1.0, alpha: 1)
        key.intensity = 780
        key.castsShadow = true
        key.shadowMode = .deferred
        key.shadowMapSize = CGSize(width: 2048, height: 2048)
        key.shadowSampleCount = 8
        key.shadowRadius = 5.5
        key.shadowBias = 0.0025
        key.shadowColor = UIColor.black.withAlphaComponent(0.62)
        key.orthographicScale = 9.5
        key.zNear = 0.5
        key.zFar = 40
        keyLightNode.light = key
        sceneRoot.addChildNode(keyLightNode)

        let washA = SCNLight()
        washA.type = .spot
        washA.color = MoodPalette.all[0].washA
        washA.intensity = 520
        washA.spotInnerAngle = 32
        washA.spotOuterAngle = 92
        washA.attenuationStartDistance = 2
        washA.attenuationEndDistance = 26
        washA.castsShadow = false
        washANode.light = washA
        sceneRoot.addChildNode(washANode)

        let washB = SCNLight()
        washB.type = .spot
        washB.color = MoodPalette.all[0].washB
        washB.intensity = 470
        washB.spotInnerAngle = 30
        washB.spotOuterAngle = 88
        washB.attenuationStartDistance = 2
        washB.attenuationEndDistance = 26
        washB.castsShadow = false
        washBNode.light = washB
        sceneRoot.addChildNode(washBNode)

        // Cool rim light from behind the machine, so glossy black edges catch a
        // thin highlight and separate from the pastel wall.
        let rim = SCNLight()
        rim.type = .directional
        rim.color = UIColor(red: 0.74, green: 0.82, blue: 1.0, alpha: 1)
        rim.intensity = 240
        rim.castsShadow = false
        rimNode.light = rim
        sceneRoot.addChildNode(rimNode)
    }

    private func buildBall() {
        let core = SCNSphere(radius: CGFloat(ballRadius * 0.80))
        core.segmentCount = 48
        core.firstMaterial = materials.chromeCore
        ballCore.geometry = core
        ballCore.castsShadow = false
        ballRoot.addChildNode(ballCore)

        let shell = SCNSphere(radius: CGFloat(ballRadius))
        shell.segmentCount = 64
        shell.firstMaterial = materials.glassShell
        ballShell.geometry = shell
        ballShell.castsShadow = true
        ballShell.renderingOrder = 10
        ballRoot.addChildNode(ballShell)

        // A tiny highlight bead keeps the marble legible against dark props.
        let bead = SCNSphere(radius: 0.045)
        bead.segmentCount = 16
        let beadMaterial = SCNMaterial()
        beadMaterial.lightingModel = .constant
        beadMaterial.diffuse.contents = UIColor.black
        beadMaterial.emission.contents = UIColor(white: 1.0, alpha: 1)
        beadMaterial.emission.intensity = 2.4
        bead.firstMaterial = beadMaterial
        let beadNode = SCNNode(geometry: bead)
        beadNode.simdPosition = SIMD3(-0.09, 0.12, 0.22)
        beadNode.castsShadow = false
        ballRoot.addChildNode(beadNode)

        // Soft contact shadow on the wall. It sits just in front of the wall and
        // tracks the marble, growing softer and larger as the marble lifts away.
        let shadowMaterial = SCNMaterial()
        shadowMaterial.lightingModel = .constant
        shadowMaterial.diffuse.contents = TextureFactory.radialGlow(
            size: 128,
            inner: UIColor(white: 0, alpha: 0.72),
            outer: UIColor(white: 0, alpha: 0)
        )
        shadowMaterial.transparency = 1
        shadowMaterial.blendMode = .alpha
        shadowMaterial.writesToDepthBuffer = false
        shadowMaterial.isDoubleSided = true
        let shadowPlane = SCNPlane(width: 1.05, height: 1.05)
        shadowPlane.firstMaterial = shadowMaterial
        ballShadow.geometry = shadowPlane
        ballShadow.simdPosition = SIMD3(0, 0, 0.02)
        ballShadow.castsShadow = false
        ballShadow.renderingOrder = 6
        sceneRoot.addChildNode(ballShadow)

        sceneRoot.addChildNode(ballRoot)
    }

    /// A few slow dust motes in front of the lens. Barely visible on their own,
    /// but they give the empty air depth and catch the bloom.
    private func buildAtmosphere() {
        let dust = SCNParticleSystem()
        dust.particleImage = TextureFactory.radialGlow(
            size: 32,
            inner: UIColor(white: 1, alpha: 0.9),
            outer: UIColor(white: 1, alpha: 0)
        )
        dust.birthRate = 7
        dust.particleLifeSpan = 14
        dust.particleLifeSpanVariation = 6
        dust.particleSize = 0.028
        dust.particleSizeVariation = 0.016
        dust.particleColor = UIColor(white: 1, alpha: 0.24)
        dust.particleColorVariation = SCNVector4(0, 0, 0, 0.12)
        dust.particleVelocity = 0.03
        dust.particleVelocityVariation = 0.025
        dust.emitterShape = SCNBox(width: 10, height: 9, length: 5, chamferRadius: 0)
        dust.birthLocation = .volume
        dust.spreadingAngle = 180
        dust.isAffectedByGravity = false
        dust.blendMode = .alpha
        dust.isLocal = false
        dust.orientationMode = .billboardScreenAligned
        let node = SCNNode()
        node.name = "atmosphere"
        node.simdPosition = SIMD3(0, 0, -1.5)
        node.addParticleSystem(dust)
        cameraRig.addChildNode(node)
    }

    private func buildFlashPool() {
        for _ in 0..<4 {
            let flash = FlashRig(library: materials)
            fxRoot.addChildNode(flash.node)
            flashPool.append(flash)
        }
    }

    // MARK: - loading content

    private func loadDemo() {
        guard let audioURL = Bundle.main.url(forResource: "demo", withExtension: "m4a"),
              let scoreURL = Bundle.main.url(forResource: "demo_score", withExtension: "json") else {
            alert = EngineAlert(title: "Demo missing", message: "The built-in demo audio could not be found.")
            return
        }
        do {
            let data = try Data(contentsOf: scoreURL)
            let demo = try JSONDecoder().decode(DemoScore.self, from: data)
            let audio = try AVAudioPlayer(contentsOf: audioURL)
            audio.delegate = self
            audio.prepareToPlay()
            applyTrack(
                events: demo.events,
                audio: audio,
                url: audioURL,
                title: "Midnight Marble",
                demo: true
            )
        } catch {
            alert = EngineAlert(title: "Demo unavailable", message: error.localizedDescription)
        }
    }

    private func applyTrack(
        events: [HitEvent],
        audio: AVAudioPlayer,
        url: URL,
        title: String,
        demo: Bool
    ) {
        player?.stop()
        player = audio
        trackURL = url
        score = events.sorted { $0.t < $1.t }
        noteCount = score.count
        trackTitle = title
        isDemo = demo
        duration = max(audio.duration, score.last?.t ?? 0)
        currentTime = 0
        timeline = 0
        ended = false
        hasBegun = false
        cameraInitialised = false
        resetBallMotion()
        clearDynamicContent()
        course = CourseBuilder.build(events: score, audioDuration: duration)
        updateMood(at: 0, force: true)
        buildStartSet()
        resetEventCursor(at: 0)
        snapCamera(at: 0)
        if let course {
            prewarm(course: course, around: course.startTime)
        }
        updateStreaming(at: 0, force: true)
        applyBall(at: 0, dt: 0.016)
        if !demo {
            showIntro = false
        }
        sceneView?.setNeedsDisplay()
    }

    private func clearDynamicContent() {
        activeRigs.values.forEach { $0.node.removeFromParentNode() }
        activeRigs.removeAll()
        activeRails.values.forEach { $0.removeFromParentNode() }
        activeRails.removeAll()
        activeDecor.values.forEach { $0.removeFromParentNode() }
        activeDecor.removeAll()
        machineRoot.childNodes.forEach { $0.removeFromParentNode() }
        railRoot.childNodes.forEach { $0.removeFromParentNode() }
    }

    // MARK: - scene host

    func attach(view: SCNView) {
        sceneView = view
        view.scene = scene
        view.pointOfView = cameraNode
        view.autoenablesDefaultLighting = false
        view.backgroundColor = UIColor(red: 0.05, green: 0.045, blue: 0.06, alpha: 1)
        view.antialiasingMode = ProcessInfo.processInfo.isLowPowerModeEnabled ? .none : .multisampling2X
        view.preferredFramesPerSecond = 60
        view.rendersContinuously = false
        view.isPlaying = true
        let maxScale = min(2.5, UIScreen.main.scale)
        renderScale = ProcessInfo.processInfo.isLowPowerModeEnabled ? 2.0 : maxScale
        view.contentScaleFactor = renderScale
        outputLatency = max(0.008, AVAudioSession.sharedInstance().outputLatency)
        snapCamera(at: timeline)
        updateStreaming(at: timeline, force: true)
        startDisplayLink()
    }

    func detach() {
        displayLink?.invalidate()
        displayLink = nil
        sceneView = nil
    }

    private func startDisplayLink() {
        displayLink?.invalidate()
        let link = CADisplayLink(target: self, selector: #selector(tick(_:)))
        link.preferredFramesPerSecond = 60
        link.add(to: .main, forMode: .common)
        displayLink = link
        lastTick = CACurrentMediaTime()
    }

    @objc private func tick(_ link: CADisplayLink) {
        let now = CACurrentMediaTime()
        let dt = min(0.05, max(0.001, now - lastTick))
        lastTick = now

        if isAnalyzing { return }

        if isPlaying {
            guard let player else { return }
            let rawTime = player.currentTime
            let visual = max(0, rawTime - outputLatency)
            timeline = min(visual, duration)
            updateScene(at: timeline, dt: dt, triggers: true)
            if now - lastUIUpdate > 0.1 {
                lastUIUpdate = now
                currentTime = timeline
            }
        } else if showIntro {
            idleClock += dt
            updateScene(at: 0, dt: dt, triggers: false)
        } else {
            // Paused: leave the final frame displayed.
        }
        updateQuality(dt: dt, now: now)
    }

    // MARK: - playback control

    func play() {
        if isAnalyzing { return }
        guard let player else { return }
        configureAudioSession()
        if ended || player.currentTime >= duration - 0.08 {
            player.currentTime = 0
            timeline = 0
            resetEventCursor(at: 0)
            clearDynamicContent()
            updateMood(at: 0, force: true)
            buildStartSet()
            if let course {
                prewarm(course: course, around: course.startTime)
            }
            ended = false
            cameraInitialised = false
            resetBallMotion()
            snapCamera(at: 0)
        }
        player.prepareToPlay()
        player.play()
        isPlaying = true
        showIntro = false
        hasBegun = true
        if let view = sceneView {
            view.isPlaying = true
        }
        if let link = displayLink, link.isPaused {
            link.isPaused = false
        }
        lastTick = CACurrentMediaTime()
        lastEventTime = max(0, player.currentTime - outputLatency)
        nextEventIndex = max(0, nextEventIndex)
        viewNeedsImmediateUpdate()
    }

    func pause() {
        guard isPlaying else {
            if showIntro { return }
            return
        }
        player?.pause()
        isPlaying = false
        sceneView?.setNeedsDisplay()
        sceneView?.isPlaying = false
        if let link = displayLink {
            link.isPaused = true
        }
        currentTime = timeline
    }

    func togglePlay() {
        if isPlaying {
            pause()
        } else {
            play()
        }
    }

    func seek(to time: Double) {
        guard let player else { return }
        let target = max(0, min(duration, time))
        player.currentTime = target
        timeline = target
        currentTime = target
        ended = false
        resetEventCursor(at: target)
        clearDynamicContent()
        resetBallMotion()
        if let course {
            prewarm(course: course, around: target)
        }
        updateStreaming(at: target, force: true)
        applyBall(at: target, dt: 0.016)
        cameraInitialised = false
        snapCamera(at: target)
        updateMood(at: target, force: true)
        updateScene(at: target, dt: 0.016, triggers: false)
        if !isPlaying {
            sceneView?.setNeedsDisplay()
        }
    }

    func restart() {
        seek(to: 0)
        play()
    }

    func loadDemoAgain() {
        pause()
        showIntro = false
        if let url = Bundle.main.url(forResource: "demo", withExtension: "m4a"),
           let scoreURL = Bundle.main.url(forResource: "demo_score", withExtension: "json"),
           let data = try? Data(contentsOf: scoreURL),
           let demo = try? JSONDecoder().decode(DemoScore.self, from: data),
           let audio = try? AVAudioPlayer(contentsOf: url) {
            audio.delegate = self
            audio.prepareToPlay()
            applyTrack(events: demo.events, audio: audio, url: url, title: "Midnight Marble", demo: true)
            play()
        }
    }

    // MARK: - import

    func importAudio(from url: URL) {
        let hasAccess = url.startAccessingSecurityScopedResource()
        defer { if hasAccess { url.stopAccessingSecurityScopedResource() } }

        let fileManager = FileManager.default
        let directory = fileManager.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("MarbleImports", isDirectory: true)
        do {
            try fileManager.createDirectory(at: directory, withIntermediateDirectories: true)
        } catch {
            alert = EngineAlert(title: "Import failed", message: error.localizedDescription)
            return
        }
        let ext = url.pathExtension.isEmpty ? "audio" : url.pathExtension
        let destination = directory
            .appendingPathComponent(UUID().uuidString)
            .appendingPathExtension(ext)
        do {
            try fileManager.copyItem(at: url, to: destination)
        } catch {
            alert = EngineAlert(title: "Import failed", message: error.localizedDescription)
            return
        }

        pause()
        isAnalyzing = true
        showIntro = false
        ended = false
        let title = url.deletingPathExtension().lastPathComponent

        DispatchQueue.global(qos: .userInitiated).async {
            do {
                let result = try AudioAnalyzer.analyze(url: destination)
                DispatchQueue.main.async {
                    self.installImportedTrack(result: result, url: destination, title: title)
                }
            } catch {
                DispatchQueue.main.async {
                    self.isAnalyzing = false
                    self.alert = EngineAlert(
                        title: "Couldn't build a course",
                        message: error.localizedDescription
                    )
                }
            }
        }
    }

    private func installImportedTrack(
        result: (events: [HitEvent], duration: Double),
        url: URL,
        title: String
    ) {
        do {
            let audio = try AVAudioPlayer(contentsOf: url)
            audio.delegate = self
            audio.prepareToPlay()
            applyTrack(
                events: result.events,
                audio: audio,
                url: url,
                title: title,
                demo: false
            )
            isAnalyzing = false
            play()
        } catch {
            isAnalyzing = false
            alert = EngineAlert(title: "Playback failed", message: error.localizedDescription)
        }
    }

    // MARK: - frame update

    private func updateScene(at time: Double, dt: Double, triggers: Bool) {
        guard let course else { return }
        applyBall(at: time, dt: dt)
        updateStreaming(at: time)
        if triggers {
            fireEvents(upTo: time)
        }
        for rig in activeRigs.values {
            rig.update(now: time)
        }
        updateCamera(at: time, dt: dt)
        updateLights(at: time)
        updateMood(at: time, force: false)
        updateFlashes(at: time)
        updateQualityAnchor(at: time)
        shakeAmount *= Float(exp(-5.5 * dt))
        shakePhase += dt * 9.0

        if let camera = cameraNodeReference {
            let distance = simd_length(cameraPosition - course.sample(at: time).position)
            camera.focusDistance = CGFloat(max(2, distance))
        }
        if abs(time - duration) < 0.03 && isPlaying {
            // The delegate normally handles this, this is a safety net.
            if player?.isPlaying == false {
                finishPlayback()
            }
        }
    }

    private func resetBallMotion() {
        ballSpin = simd_quatf(angle: 0, axis: SIMD3(0, 1, 0))
        previousBallPosition = nil
        lastBallVelocityY = 0
        landingTime = -1000
    }

    private func applyBall(at time: Double, dt: Double) {
        guard let course else { return }
        let sample = course.sample(at: time)
        var position = sample.position
        if let previous = previousBallPosition {
            let delta = position - previous
            let distance = simd_length(delta)
            if distance > 0.0001 {
                let direction = simd_normalize(delta)
                var axis = simd_cross(SIMD3<Float>(0, 0, 1), direction)
                if simd_length(axis) < 0.001 {
                    axis = SIMD3<Float>(0, 1, 0)
                }
                axis = simd_normalize(axis)
                let angle = distance / max(0.05, ballRadius)
                ballSpin = simd_quatf(angle: angle, axis: axis) * ballSpin
            }

            // A real marble compresses the moment it lands and rebounds a little.
            // Detect the transition from falling to riding the new shelf.
            let speedY = delta.y / max(0.001, Float(dt))
            if lastBallVelocityY < -0.45 && speedY > -0.12 {
                landingTime = time
                shakeAmount = min(0.05, shakeAmount + 0.012)
            }
            lastBallVelocityY = speedY
        }
        previousBallPosition = position

        // Small decaying rebound on the frame after a landing. The course itself
        // stays exact, so seek and pause remain deterministic.
        let sinceLanding = time - landingTime
        if sinceLanding >= 0 && sinceLanding < 0.55 {
            let t = sinceLanding
            let bounce = Float(exp(-11 * t) * sin(t * 42)) * 0.035
            position.y += bounce
        }

        ballRoot.simdPosition = position
        ballRoot.simdOrientation = ballSpin

        // Contact shadow: offset away from the key light and softened with height.
        let lift = max(0, position.z)
        let shadowScale = 0.9 + lift * 0.5
        ballShadow.simdPosition = SIMD3(position.x - 0.24, position.y - 0.30, 0.02)
        ballShadow.simdScale = SIMD3(shadowScale, shadowScale, 1)
        ballShadow.geometry?.firstMaterial?.transparency = CGFloat(max(0.10, 0.60 - lift * 0.22))
    }

    private func updateCamera(at time: Double, dt: Double) {
        guard let course else { return }
        let sample = course.sample(at: time)
        let intro = !hasBegun && showIntro
        let shelfY = course.shelfY(at: time)
        let drift = intro ? idleClock * 0.055 : time * 0.045
        let orbitX = sin(Float(drift) * 1.7) * 0.22
        let orbitY = cos(Float(drift) * 1.13) * 0.18
        let dolly = sin(Float(drift) * 0.73) * 0.38

        // Follow the shelf level, not the ball's exact height. During a drop the
        // ball falls through the frame while the camera holds, then eases down
        // to the new shelf — a drop you can actually see. A little depth follow
        // keeps the marble from growing or shrinking as it weaves between lanes.
        let depthOffset = sample.position.z - 0.85
        let target = SIMD3<Float>(
            sample.position.x * 0.70 + 0.08,
            shelfY + (intro ? 0.55 : 0.30),
            0.85 + depthOffset * 0.35
        )
        let desiredPosition = SIMD3<Float>(
            sample.position.x * 0.68 + orbitX,
            shelfY + (intro ? 2.05 : 1.85) + orbitY,
            8.4 + dolly + depthOffset * 0.35 + (intro ? 0.7 : 0)
        )

        if !cameraInitialised {
            cameraPosition = desiredPosition
            cameraTarget = target
            cameraInitialised = true
        } else {
            let alpha = 1 - exp(-3.3 * dt)
            cameraPosition += (desiredPosition - cameraPosition) * Float(alpha)
            cameraTarget += (target - cameraTarget) * Float(alpha * 0.85)
        }

        let shakeScale = min(0.05, shakeAmount)
        let shakeOffset = SIMD3<Float>(
            Float(sin(shakePhase * 1.7)) * shakeScale,
            Float(cos(shakePhase * 2.3)) * shakeScale,
            Float(sin(shakePhase * 0.9)) * shakeScale * 0.6
        )
        // A very small handheld drift keeps the shot from feeling like a tripod.
        let handheld = SIMD3<Float>(
            Float(sin(idleClock * 5.3 + 0.7)) * 0.006,
            Float(cos(idleClock * 4.1 + 2.1)) * 0.006,
            0
        )
        cameraRig.simdPosition = cameraPosition + shakeOffset + handheld
        cameraRig.look(
            at: SCNVector3(cameraTarget.x, cameraTarget.y, cameraTarget.z),
            up: SCNVector3(0, 1, 0),
            localFront: SCNVector3(0, 0, -1)
        )
        cameraNode.eulerAngles.z = -0.022 + Float(sin(drift * 0.9)) * 0.018 + Float(cos(shakePhase * 1.1)) * shakeScale * 0.10
        cameraNodeReference?.focusDistance = CGFloat(max(2, simd_length(cameraPosition - sample.position)))
    }

    private func snapCamera(at time: Double) {
        guard let course else { return }
        let sample = course.sample(at: time)
        let shelfY = course.shelfY(at: time)
        let target = SIMD3<Float>(
            sample.position.x * 0.58 + 0.08,
            shelfY + 0.30,
            0.85
        )
        cameraPosition = SIMD3<Float>(sample.position.x * 0.52, shelfY + 1.95, 9.8)
        cameraTarget = target
        cameraInitialised = true
        cameraRig.simdPosition = cameraPosition
        cameraRig.look(
            at: SCNVector3(cameraTarget.x, cameraTarget.y, cameraTarget.z),
            up: SCNVector3(0, 1, 0),
            localFront: SCNVector3(0, 0, -1)
        )
        cameraNode.eulerAngles.z = -0.022
    }

    private func updateLights(at time: Double) {
        let focus = cameraTarget
        keyLightNode.simdPosition = focus + SIMD3(5.0, 7.5, 8.5)
        keyLightNode.look(
            at: SCNVector3(focus.x, focus.y, focus.z),
            up: SCNVector3(0, 1, 0),
            localFront: SCNVector3(0, 0, -1)
        )
        keyLightNode.light?.orthographicScale = 9.5

        washANode.simdPosition = focus + SIMD3(-4.0, 2.6, 4.6)
        washANode.look(
            at: SCNVector3(focus.x - 1.4, focus.y - 0.2, 0),
            up: SCNVector3(0, 1, 0),
            localFront: SCNVector3(0, 0, -1)
        )

        washBNode.simdPosition = focus + SIMD3(4.2, -2.2, 4.2)
        washBNode.look(
            at: SCNVector3(focus.x + 1.4, focus.y + 0.3, 0),
            up: SCNVector3(0, 1, 0),
            localFront: SCNVector3(0, 0, -1)
        )

        rimNode.simdPosition = focus + SIMD3(4.6, 6.2, -7.0)
        rimNode.look(
            at: SCNVector3(focus.x, focus.y, focus.z),
            up: SCNVector3(0, 1, 0),
            localFront: SCNVector3(0, 0, -1)
        )
    }

    private func updateMood(at time: Double, force: Bool) {
        if !force && time - lastMoodUpdate < 0.11 { return }
        lastMoodUpdate = time
        let palette = MoodPalette.blended(at: time)
        currentPalette = palette

        ambientNode.light?.color = MMColor.mix(MMColor.hex(0xE8E4EE), palette.wallTint, 0.50)
        washANode.light?.color = palette.washA
        washBNode.light?.color = palette.washB
        keyLightNode.light?.color = palette.key
        wallMaterial.diffuse.contents = MMColor.mix(MMColor.hex(0xC7C1C7), palette.wallTint, 0.35)

        if moodName != palette.name {
            moodName = palette.name
        }
        let index = MoodDirector.sectionIndex(at: time)
        if index != lastMoodIndex || force {
            lastMoodIndex = index
            accentColor = palette.accentA
        }
    }

    // MARK: - streaming

    private func updateStreaming(at time: Double, force: Bool = false) {
        guard let course else { return }
        let lowCut = time - 3.0
        let highCut = time + 5.5
        var built = 0
        for station in course.stations {
            let active = station.time >= lowCut && station.time <= highCut
            if active {
                if activeRigs[station.index] == nil {
                    let limit = force ? 64 : 2
                    if built < limit {
                        buildStation(station)
                        built += 1
                    }
                }
            } else if activeRigs[station.index] != nil {
                if station.time < time - 6.0 || station.time > time + 8.5 {
                    removeStation(station.index)
                }
            }
        }
    }

    private func buildStation(_ station: Station) {
        guard activeRigs[station.index] == nil else { return }
        let palette = MoodPalette.all[((station.mood % MoodPalette.all.count) + MoodPalette.all.count) % MoodPalette.all.count]
        let rig = StationRig(station: station, palette: palette, library: materials)
        // Streamed stations can be built seconds ahead of their note. Anchor the
        // pop to the moment just before the hit so every instrument snaps into
        // place on the beat, not when the chunk happened to load.
        rig.beginSpawn(at: station.time - 0.65)
        machineRoot.addChildNode(rig.node)
        activeRigs[station.index] = rig

        if let course {
            let accent = materials.makeCachedNeon(mood: station.mood, useB: station.index % 2 == 0)
            if let rail = RailFactory.makeConnector(
                course: course,
                stationIndex: station.index,
                railMaterial: materials.glossBlack,
                chromeMaterial: materials.chrome,
                accentMaterial: accent
            ) {
                railRoot.addChildNode(rail)
                activeRails[station.index] = rail
            }
        }
    }

    private func removeStation(_ index: Int) {
        if let rig = activeRigs[index] {
            rig.node.removeFromParentNode()
            activeRigs[index] = nil
        }
        if let rail = activeRails[index] {
            rail.removeFromParentNode()
            activeRails[index] = nil
        }
        if let decor = activeDecor[index] {
            decor.removeFromParentNode()
            activeDecor[index] = nil
        }
    }

    private func prewarm(course: MachineCourse, around time: Double) {
        for station in course.stations where station.time >= time - 0.8 && station.time <= time + 3.6 {
            buildStation(station)
        }
    }

    private func ensureStationBuilt(_ index: Int) {
        guard activeRigs[index] == nil, let course, course.stations.indices.contains(index) else { return }
        buildStation(course.stations[index])
    }

    // MARK: - events

    private func resetEventCursor(at time: Double) {
        // Fire against the course's station times rather than the raw score
        // times. The two are normally identical, but the course enforces a
        // minimum spacing so it can nudge the first of two near-simultaneous
        // notes; the marble still has to arrive at the station before the hit.
        let times: [Double]
        if let course, !course.stations.isEmpty {
            times = course.stations.map { $0.time }
        } else {
            times = score.map { $0.t }
        }
        var low = 0
        var high = times.count
        while low < high {
            let mid = (low + high) / 2
            if times[mid] < time {
                low = mid + 1
            } else {
                high = mid
            }
        }
        nextEventIndex = low
        lastEventTime = time
    }

    private func fireEvents(upTo time: Double) {
        guard let course, !score.isEmpty else { return }
        // A large backwards jump (loop, seek) resets the cursor.
        if time < lastEventTime - 0.35 {
            resetEventCursor(at: time)
        }
        let count = min(score.count, course.stations.count)
        while nextEventIndex < count && course.stations[nextEventIndex].time <= time {
            let event = score[nextEventIndex]
            ensureStationBuilt(nextEventIndex)
            fire(event: event, at: time, stationIndex: nextEventIndex)
            nextEventIndex += 1
        }
        lastEventTime = time
    }

    private func fire(event: HitEvent, at time: Double, stationIndex: Int) {
        guard let course, course.stations.indices.contains(stationIndex) else { return }
        let station = course.stations[stationIndex]
        if let rig = activeRigs[station.index] {
            rig.hit(at: time, strength: event.velocity)
        }
        let flashColor = currentPalette.accentA
        spawnFlash(at: station.position + SIMD3(0.05, 0.02, -0.22), color: flashColor, strength: event.velocity)
        if event.velocity > 0.55 {
            shakeAmount = min(0.05, shakeAmount + 0.009 * event.velocity)
            if time - lastHapticTime > 0.10 {
                lastHapticTime = time
                haptics.impactOccurred(intensity: CGFloat(min(1, 0.28 + event.velocity * 0.55)))
                haptics.prepare()
            }
        }
    }

    private func spawnFlash(at position: SIMD3<Float>, color: UIColor, strength: Float) {
        guard !flashPool.isEmpty else { return }
        let flash = flashPool.first { $0.isAvailable(at: timeline) } ?? flashPool[0]
        flash.fire(at: position, time: timeline, color: color, strength: strength)
    }

    private func updateFlashes(at time: Double) {
        for flash in flashPool {
            flash.update(now: time)
        }
    }

    // MARK: - start set (gate + logo)

    private func buildStartSet() {
        decorRoot.childNodes.forEach { $0.removeFromParentNode() }
        guard let course, let first = course.stations.first else { return }
        let start = course.startPosition

        // Gate ring the marble emerges from.
        let gateRoot = SCNNode()
        gateRoot.simdPosition = start
        let ring = SCNTorus(ringRadius: 0.58, pipeRadius: 0.035)
        ring.ringSegmentCount = 48
        ring.pipeSegmentCount = 8
        let ringNode = SCNNode(geometry: ring)
        ringNode.geometry?.firstMaterial = materials.brushedSteel
        ringNode.eulerAngles.x = Float.pi / 2
        ringNode.castsShadow = true
        gateRoot.addChildNode(ringNode)

        let glow = SCNTorus(ringRadius: 0.62, pipeRadius: 0.011)
        glow.ringSegmentCount = 48
        glow.pipeSegmentCount = 6
        let glowNode = SCNNode(geometry: glow)
        glowNode.geometry?.firstMaterial = materials.makeCachedNeon(mood: MoodDirector.sectionIndex(at: first.time), useB: true)
        glowNode.eulerAngles.x = Float.pi / 2
        glowNode.simdPosition = SIMD3(0, 0, 0.04)
        glowNode.castsShadow = false
        gateRoot.addChildNode(glowNode)

        for angle in stride(from: 0.0, to: Double.pi * 2, by: Double.pi / 2) {
            let x = Float(cos(angle)) * 0.58
            let y = Float(sin(angle)) * 0.58
            let arm = makeRod(
                from: SIMD3(x, y, -0.55),
                to: SIMD3(x, y, -0.06),
                radius: 0.018,
                material: materials.chrome
            )
            gateRoot.addChildNode(arm)
            let ball = makeSphere(radius: 0.035, material: materials.chrome, segments: 8)
            ball.simdPosition = SIMD3(x, y, -0.55)
            gateRoot.addChildNode(ball)
        }
        decorRoot.addChildNode(gateRoot)

        // Neon "MMM" signature high above the start.
        let logoRoot = SCNNode()
        logoRoot.simdPosition = SIMD3(0.25, first.position.y + 2.55, 0.10)
        let text = SCNText(string: "MMM", extrusionDepth: 0.045)
        text.font = UIFont.systemFont(ofSize: 1.0, weight: .black)
        text.flatness = 0.08
        let neon = materials.makeNeon(currentPalette.accentB, intensity: 3.2)
        text.firstMaterial = neon
        let textNode = SCNNode(geometry: text)
        let textBox = textNode.boundingBox
        textNode.pivot = SCNMatrix4MakeTranslation(
            (textBox.min.x + textBox.max.x) * 0.5,
            (textBox.min.y + textBox.max.y) * 0.5,
            0
        )
        textNode.scale = SCNVector3(0.82, 0.82, 0.82)
        textNode.castsShadow = false
        logoRoot.addChildNode(textNode)

        let halo = SCNTorus(ringRadius: 1.55, pipeRadius: 0.014)
        halo.ringSegmentCount = 64
        halo.pipeSegmentCount = 6
        let haloNode = SCNNode(geometry: halo)
        haloNode.geometry?.firstMaterial = materials.makeNeon(currentPalette.accentA, intensity: 2.4)
        haloNode.eulerAngles.x = Float.pi / 2
        haloNode.scale = SCNVector3(1.35, 1.0, 0.72)
        haloNode.simdPosition = SIMD3(0, 0.05, 0.02)
        haloNode.castsShadow = false
        logoRoot.addChildNode(haloNode)

        let sub = SCNText(string: "MIDNIGHT MARBLE", extrusionDepth: 0.012)
        sub.font = UIFont.systemFont(ofSize: 0.16, weight: .semibold)
        sub.flatness = 0.2
        sub.firstMaterial = materials.makeGlow(currentPalette.key, intensity: 1.2)
        let subNode = SCNNode(geometry: sub)
        let subBox = subNode.boundingBox
        subNode.pivot = SCNMatrix4MakeTranslation(
            (subBox.min.x + subBox.max.x) * 0.5,
            (subBox.min.y + subBox.max.y) * 0.5,
            0
        )
        subNode.simdPosition = SIMD3(0, -0.95, 0.04)
        subNode.castsShadow = false
        logoRoot.addChildNode(subNode)
        decorRoot.addChildNode(logoRoot)
    }

    // MARK: - audio delegate

    func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        if self.player === player {
            finishPlayback()
        }
    }

    private func finishPlayback() {
        isPlaying = false
        ended = true
        currentTime = duration
        timeline = duration
        sceneView?.isPlaying = false
        displayLink?.isPaused = true
    }

    // MARK: - quality

    private func updateQualityAnchor(at time: Double) {
        // Placeholder hook for future dynamic quality tied to scene events.
    }

    private func updateQuality(dt: CFTimeInterval, now: CFTimeInterval) {
        guard let view = sceneView else { return }
        qualityAccumulator += dt
        qualityFrames += 1
        if now - lastQualityCheck < 2.0 { return }
        let average = qualityAccumulator / Double(max(1, qualityFrames))
        lastQualityCheck = now
        qualityAccumulator = 0
        qualityFrames = 0
        let minimum: CGFloat = 1.75
        let maximum = min(2.5, UIScreen.main.scale)
        if average > 0.022 && renderScale > minimum && now - lastScaleChange > 4.0 {
            renderScale = max(minimum, renderScale - 0.25)
            view.contentScaleFactor = renderScale
            lastScaleChange = now
        } else if average < 0.0135 && renderScale < maximum && now - lastScaleChange > 8.0 {
            renderScale = min(maximum, renderScale + 0.25)
            view.contentScaleFactor = renderScale
            lastScaleChange = now
        }
    }

    // MARK: - audio session

    private func configureAudioSession() {
        let session = AVAudioSession.sharedInstance()
        do {
            try session.setCategory(.playback, mode: .default, options: [])
            try session.setActive(true)
        } catch {
            // The demo still animates even if the session cannot be activated.
        }
        outputLatency = max(0.008, session.outputLatency)
    }

    private func registerObservers() {
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleInterruption(_:)),
            name: AVAudioSession.interruptionNotification,
            object: nil
        )
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleRouteChange(_:)),
            name: AVAudioSession.routeChangeNotification,
            object: nil
        )
    }

    @objc private func handleInterruption(_ notification: Notification) {
        guard let info = notification.userInfo,
              let raw = info[AVAudioSessionInterruptionTypeKey] as? UInt,
              let type = AVAudioSession.InterruptionType(rawValue: raw) else { return }
        if type == .began {
            pause()
        }
    }

    @objc private func handleRouteChange(_ notification: Notification) {
        pause()
    }

    func pauseForBackground() {
        pause()
    }

    private func viewNeedsImmediateUpdate() {
        guard let view = sceneView else { return }
        view.isPlaying = true
    }
}

// MARK: - Flash effect

private final class FlashRig {
    let node = SCNNode()
    private let bead = SCNNode()
    private let ring = SCNNode()
    private let beadMaterial: SCNMaterial
    private let ringMaterial: SCNMaterial
    private var startTime: Double = -100
    private var strength: Float = 0

    init(library: MaterialLibrary) {
        beadMaterial = SCNMaterial()
        beadMaterial.lightingModel = .constant
        beadMaterial.diffuse.contents = UIColor.black
        beadMaterial.emission.contents = UIColor.white
        beadMaterial.emission.intensity = 4.0
        let sphere = SCNSphere(radius: 0.10)
        sphere.segmentCount = 16
        sphere.firstMaterial = beadMaterial
        bead.geometry = sphere
        bead.castsShadow = false
        node.addChildNode(bead)

        ringMaterial = SCNMaterial()
        ringMaterial.lightingModel = .constant
        ringMaterial.diffuse.contents = UIColor.black
        ringMaterial.emission.contents = UIColor.white
        ringMaterial.emission.intensity = 3.0
        ringMaterial.transparency = 0
        ringMaterial.isDoubleSided = true
        let torus = SCNTorus(ringRadius: 0.28, pipeRadius: 0.008)
        torus.ringSegmentCount = 32
        torus.pipeSegmentCount = 5
        torus.firstMaterial = ringMaterial
        ring.geometry = torus
        ring.eulerAngles.x = Float.pi / 2
        ring.castsShadow = false
        node.addChildNode(ring)
        node.isHidden = true
    }

    func fire(at position: SIMD3<Float>, time: Double, color: UIColor, strength: Float) {
        startTime = time
        self.strength = max(0.3, min(1.3, strength))
        node.simdPosition = position
        node.isHidden = false
        beadMaterial.emission.contents = MMColor.lighten(color, 0.45)
        ringMaterial.emission.contents = color
    }

    func isAvailable(at time: Double) -> Bool {
        time - startTime > 0.45
    }

    func update(now: Double) {
        let elapsed = now - startTime
        guard elapsed >= 0, elapsed < 0.5 else {
            if !node.isHidden { node.isHidden = true }
            return
        }
        let progress = Float(elapsed / 0.45)
        let opacity = max(0, 1 - progress)
        bead.scale = SCNVector3(1 + progress * 1.4, 1 + progress * 1.4, 1 + progress * 1.4)
        ring.scale = SCNVector3(0.4 + progress * 2.7, 0.4 + progress * 2.7, 0.4 + progress * 2.7)
        ringMaterial.transparency = CGFloat(opacity * 0.75)
        beadMaterial.transparency = CGFloat(opacity)
        node.isHidden = false
    }
}
