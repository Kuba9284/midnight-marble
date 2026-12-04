import SwiftUI
import UIKit
import UniformTypeIdentifiers

struct ContentView: View {
    @ObservedObject var engine: MarbleEngine

    @State private var showImporter = false
    @State private var scrubValue: Double = 0
    @State private var scrubbing = false
    @State private var resumeAfterScrub = false

    private var accent: Color { Color(uiColor: engine.accentColor) }

    var body: some View {
        ZStack {
            Color(red: 0.035, green: 0.031, blue: 0.043)
                .ignoresSafeArea()

            SceneContainer(engine: engine)
                .ignoresSafeArea()

            // Cinematic edge falloff so the controls always stay legible.
            LinearGradient(
                colors: [Color.black.opacity(0.62), .clear],
                startPoint: .top,
                endPoint: .center
            )
            .frame(maxHeight: .infinity, alignment: .top)
            .ignoresSafeArea()
            .allowsHitTesting(false)

            LinearGradient(
                colors: [.clear, Color.black.opacity(0.68)],
                startPoint: .center,
                endPoint: .bottom
            )
            .frame(maxHeight: .infinity, alignment: .bottom)
            .frame(height: 320)
            .ignoresSafeArea()
            .allowsHitTesting(false)

            VStack(spacing: 0) {
                topBar
                Spacer(minLength: 0)
                if !engine.showIntro {
                    bottomPanel
                        .padding(.bottom, 10)
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                }
            }
            .padding(.horizontal, 18)
            .padding(.top, 8)

            if engine.isAnalyzing {
                AnalyzingOverlay(accent: accent)
                    .transition(.opacity)
            }

            if engine.showIntro {
                IntroOverlay(engine: engine) {
                    showImporter = true
                }
                .transition(.opacity)
            }
        }
        .animation(.easeInOut(duration: 0.35), value: engine.isAnalyzing)
        .animation(.spring(response: 0.55, dampingFraction: 0.88), value: engine.showIntro)
        .fileImporter(
            isPresented: $showImporter,
            allowedContentTypes: [.audio],
            allowsMultipleSelection: false
        ) { result in
            switch result {
            case .success(let urls):
                if let url = urls.first {
                    engine.importAudio(from: url)
                }
            case .failure(let error):
                engine.alert = EngineAlert(
                    title: "Couldn't open that file",
                    message: error.localizedDescription
                )
            }
        }
        .alert(
            engine.alert?.title ?? "Something went wrong",
            isPresented: Binding(
                get: { engine.alert != nil },
                set: { presenting in
                    if !presenting { engine.alert = nil }
                }
            )
        ) {
            Button("OK", role: .cancel) {
                engine.alert = nil
            }
        } message: {
            Text(engine.alert?.message ?? "")
        }
        .onAppear {
            UIApplication.shared.isIdleTimerDisabled = true
            scrubValue = engine.currentTime
            #if DEBUG
            applyDebugLaunchArguments()
            #endif
        }
        .onDisappear {
            UIApplication.shared.isIdleTimerDisabled = false
        }
        .onChange(of: engine.currentTime) { value in
            if !scrubbing {
                scrubValue = value
            }
        }
        .onChange(of: engine.duration) { value in
            if !scrubbing {
                scrubValue = min(scrubValue, value)
            }
        }
    }

    // MARK: - top bar

    private var topBar: some View {
        HStack(spacing: 12) {
            LogoMark(accent: accent)

            VStack(alignment: .leading, spacing: 3) {
                Text("MIDNIGHT MARBLE")
                    .font(.system(size: 12.5, weight: .heavy, design: .rounded))
                    .tracking(2.5)
                    .foregroundStyle(.white.opacity(0.92))

                Text(topSubtitle)
                    .font(.system(size: 9.5, weight: .semibold, design: .rounded))
                    .tracking(1.4)
                    .foregroundStyle(.white.opacity(0.42))
                    .lineLimit(1)
            }

            Spacer(minLength: 8)

            Button {
                showImporter = true
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "plus")
                        .font(.system(size: 11, weight: .heavy))
                    Text("IMPORT")
                        .font(.system(size: 10, weight: .heavy, design: .rounded))
                        .tracking(1.2)
                }
                .foregroundStyle(.white.opacity(0.86))
                .padding(.horizontal, 13)
                .padding(.vertical, 9)
                .background(Capsule().fill(.white.opacity(0.075)))
                .overlay(Capsule().stroke(.white.opacity(0.14), lineWidth: 1))
            }
            .buttonStyle(.plain)
            .disabled(engine.isAnalyzing)
            .opacity(engine.isAnalyzing ? 0.35 : 1)
            .accessibilityLabel("Import an audio track")
        }
        .padding(.horizontal, 4)
        .opacity(engine.showIntro ? 0 : 1)
        .animation(.easeInOut(duration: 0.35), value: engine.showIntro)
    }

    private var topSubtitle: String {
        if engine.isDemo {
            return "BUILT-IN SCORE · \(engine.moodName.uppercased())"
        }
        return engine.trackTitle.uppercased()
    }

    // MARK: - bottom panel

    private var bottomPanel: some View {
        VStack(spacing: 14) {
            Scrubber(
                duration: max(engine.duration, 0.1),
                value: $scrubValue,
                accent: accent
            ) { editing in
                if editing {
                    scrubbing = true
                    resumeAfterScrub = engine.isPlaying
                    engine.pause()
                } else {
                    scrubbing = false
                    engine.seek(to: scrubValue)
                    if resumeAfterScrub {
                        engine.play()
                    }
                    resumeAfterScrub = false
                }
            }

            HStack(spacing: 14) {
                playButton

                VStack(alignment: .leading, spacing: 3) {
                    Text(timecode(scrubValue))
                        .font(.system(size: 19, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(.white)

                    Text(bottomSubtitle)
                        .font(.system(size: 9.5, weight: .semibold, design: .rounded))
                        .tracking(1.15)
                        .foregroundStyle(.white.opacity(0.42))
                        .lineLimit(1)
                }

                Spacer(minLength: 6)

                iconButton("arrow.counterclockwise", label: "Restart") {
                    engine.seek(to: 0)
                    engine.play()
                }

                iconButton("square.and.arrow.down", label: "Import a track") {
                    showImporter = true
                }
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 15)
        .background(
            RoundedRectangle(cornerRadius: 27, style: .continuous)
                .fill(.ultraThinMaterial)
                .overlay(
                    RoundedRectangle(cornerRadius: 27, style: .continuous)
                        .fill(Color.black.opacity(0.16))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 27, style: .continuous)
                        .strokeBorder(
                            LinearGradient(
                                colors: [.white.opacity(0.22), .white.opacity(0.02)],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            ),
                            lineWidth: 1
                        )
                )
                .shadow(color: .black.opacity(0.55), radius: 26, y: 14)
        )
    }

    private var bottomSubtitle: String {
        if engine.noteCount > 0 {
            return "\(engine.noteCount) STRIKES · \(timecode(engine.duration)) · \(engine.moodName.uppercased())"
        }
        return "READY WHEN YOU ARE"
    }

    private var playButton: some View {
        Button {
            engine.togglePlay()
        } label: {
            ZStack {
                Circle()
                    .fill(
                        LinearGradient(
                            colors: [accent, accent.opacity(0.55)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                Circle()
                    .strokeBorder(.white.opacity(0.3), lineWidth: 1)

                Image(systemName: engine.isPlaying ? "pause.fill" : "play.fill")
                    .font(.system(size: 19, weight: .bold))
                    .foregroundStyle(Color.black.opacity(0.82))
                    .offset(x: engine.isPlaying ? 0 : 1.5)
            }
            .frame(width: 56, height: 56)
            .shadow(color: accent.opacity(0.45), radius: 16, y: 4)
        }
        .buttonStyle(.plain)
        .disabled(engine.isAnalyzing)
        .opacity(engine.isAnalyzing ? 0.35 : 1)
        .accessibilityLabel(engine.isPlaying ? "Pause" : "Play")
    }

    private func iconButton(_ symbol: String, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(.white.opacity(0.72))
                .frame(width: 40, height: 40)
                .background(Circle().fill(.white.opacity(0.07)))
                .overlay(Circle().stroke(.white.opacity(0.12), lineWidth: 1))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }

    private func timecode(_ value: Double) -> String {
        let clamped = max(0, value.isFinite ? value : 0)
        let total = Int(clamped.rounded(.down))
        return String(format: "%d:%02d", total / 60, total % 60)
    }

    #if DEBUG
    /// Used by the simulator screenshot smoke test; harmless in normal runs.
    private func applyDebugLaunchArguments() {
        let arguments = ProcessInfo.processInfo.arguments
        if let index = arguments.firstIndex(of: "--seek"),
           index + 1 < arguments.count,
           let time = Double(arguments[index + 1]) {
            engine.seek(to: time)
            engine.play()
        } else if arguments.contains("--autoplay") {
            engine.play()
        }
    }
    #endif
}

// MARK: - Scrubber

private struct Scrubber: View {
    let duration: Double
    @Binding var value: Double
    let accent: Color
    let onEditingChanged: (Bool) -> Void

    @State private var dragging = false

    var body: some View {
        GeometryReader { geometry in
            let width = max(1, geometry.size.width)
            let progress = duration > 0 ? min(1, max(0, value / duration)) : 0
            let knobSize: CGFloat = dragging ? 18 : 13

            ZStack(alignment: .leading) {
                Capsule()
                    .fill(Color.white.opacity(0.13))
                    .frame(height: 4)

                Capsule()
                    .fill(
                        LinearGradient(
                            colors: [accent.opacity(0.9), .white.opacity(0.92)],
                            startPoint: .leading,
                            endPoint: .trailing
                        )
                    )
                    .frame(width: max(4, width * progress), height: 4)

                Circle()
                    .fill(Color.white)
                    .frame(width: knobSize, height: knobSize)
                    .shadow(color: accent.opacity(0.85), radius: 9)
                    .offset(x: min(width - knobSize, max(0, width * progress - knobSize / 2)))
            }
            .frame(maxHeight: .infinity, alignment: .center)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { gesture in
                        if !dragging {
                            dragging = true
                            onEditingChanged(true)
                        }
                        let fraction = min(1, max(0, gesture.location.x / width))
                        value = fraction * duration
                    }
                    .onEnded { _ in
                        dragging = false
                        onEditingChanged(false)
                    }
            )
        }
        .frame(height: 26)
        .accessibilityElement()
        .accessibilityLabel("Playback position")
        .accessibilityValue(Text(String(format: "%d seconds", Int(value))))
    }
}

// MARK: - Small chrome logo

private struct LogoMark: View {
    let accent: Color

    var body: some View {
        ZStack {
            Circle()
                .stroke(
                    LinearGradient(
                        colors: [.white.opacity(0.7), accent.opacity(0.9)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ),
                    lineWidth: 1.1
                )
                .frame(width: 30, height: 30)

            Circle()
                .fill(
                    RadialGradient(
                        colors: [.white, Color(white: 0.58), Color(white: 0.1)],
                        center: UnitPoint(x: 0.34, y: 0.3),
                        startRadius: 1,
                        endRadius: 17
                    )
                )
                .frame(width: 18, height: 18)
                .shadow(color: accent.opacity(0.65), radius: 6)
        }
        .frame(width: 38, height: 38)
    }
}
