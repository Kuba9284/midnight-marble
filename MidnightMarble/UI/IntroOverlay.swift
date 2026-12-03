import SwiftUI
import UIKit

struct IntroOverlay: View {
    @ObservedObject var engine: MarbleEngine
    let onImport: () -> Void

    @State private var appeared = false
    @State private var pulse = false
    @State private var spin = false

    private var accent: Color { Color(uiColor: engine.accentColor) }
    private var accentLight: Color {
        Color(uiColor: MMColor.lighten(engine.accentColor, 0.24))
    }

    var body: some View {
        ZStack {
            LinearGradient(
                colors: [
                    Color.black.opacity(0.96),
                    Color.black.opacity(0.62),
                    Color.black.opacity(0.92)
                ],
                startPoint: .top,
                endPoint: .bottom
            )
            .ignoresSafeArea()

            RadialGradient(
                colors: [accent.opacity(0.18), .clear],
                center: UnitPoint(x: 0.5, y: 0.26),
                startRadius: 8,
                endRadius: 420
            )
            .ignoresSafeArea()
            .allowsHitTesting(false)

            VStack(spacing: 0) {
                Spacer(minLength: 20)

                emblem
                    .padding(.bottom, 30)

                Text("MIDNIGHT")
                    .font(.system(size: 42, weight: .black, design: .rounded))
                    .tracking(7)
                    .foregroundStyle(
                        LinearGradient(
                            colors: [.white, .white.opacity(0.62)],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )

                Text("MARBLE")
                    .font(.system(size: 42, weight: .black, design: .rounded))
                    .tracking(15)
                    .foregroundStyle(
                        LinearGradient(
                            colors: [accentLight, accent],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
                    .padding(.top, 1)

                HStack(spacing: 10) {
                    Rectangle()
                        .fill(accent.opacity(0.6))
                        .frame(width: 28, height: 1)
                    Circle()
                        .fill(accent)
                        .frame(width: 4, height: 4)
                        .shadow(color: accent, radius: 6)
                    Rectangle()
                        .fill(accent.opacity(0.6))
                        .frame(width: 28, height: 1)
                }
                .padding(.top, 20)

                Text("A kinetic marble machine\nthat plays your music.")
                    .font(.system(size: 15, weight: .regular, design: .rounded))
                    .multilineTextAlignment(.center)
                    .lineSpacing(3)
                    .foregroundStyle(.white.opacity(0.62))
                    .padding(.top, 16)

                HStack(spacing: 7) {
                    chip("circle.grid.2x2", "GRAVITY")
                    chip("music.note", "ON THE BEAT")
                    chip("waveform", "YOUR TRACK")
                }
                .padding(.top, 22)

                Spacer(minLength: 26)

                VStack(spacing: 11) {
                    Button {
                        engine.play()
                    } label: {
                        HStack(spacing: 9) {
                            Image(systemName: "play.fill")
                                .font(.system(size: 13, weight: .heavy))
                            Text("RUN THE MACHINE")
                                .font(.system(size: 13, weight: .heavy, design: .rounded))
                                .tracking(1.7)
                        }
                        .foregroundStyle(Color.black.opacity(0.84))
                        .frame(maxWidth: .infinity)
                        .frame(height: 56)
                        .background(
                            Capsule().fill(
                                LinearGradient(
                                    colors: [accentLight, accent],
                                    startPoint: .topLeading,
                                    endPoint: .bottomTrailing
                                )
                            )
                        )
                        .overlay(Capsule().strokeBorder(.white.opacity(0.28), lineWidth: 1))
                        .shadow(color: accent.opacity(0.5), radius: 22, y: 8)
                    }
                    .buttonStyle(.plain)

                    Button(action: onImport) {
                        HStack(spacing: 9) {
                            Image(systemName: "square.and.arrow.down")
                                .font(.system(size: 13, weight: .bold))
                            Text("IMPORT YOUR TRACK")
                                .font(.system(size: 12, weight: .bold, design: .rounded))
                                .tracking(1.5)
                        }
                        .foregroundStyle(.white.opacity(0.86))
                        .frame(maxWidth: .infinity)
                        .frame(height: 52)
                        .background(Capsule().fill(.white.opacity(0.065)))
                        .overlay(Capsule().strokeBorder(.white.opacity(0.14), lineWidth: 1))
                    }
                    .buttonStyle(.plain)
                }

                Text("MP3  ·  WAV  ·  YOUR FILES STAY ON THIS IPHONE")
                    .font(.system(size: 8.5, weight: .semibold, design: .rounded))
                    .tracking(1.5)
                    .foregroundStyle(.white.opacity(0.3))
                    .padding(.top, 18)

                Spacer(minLength: 6)
            }
            .padding(.horizontal, 30)
            .padding(.vertical, 18)
            .opacity(appeared ? 1 : 0)
            .offset(y: appeared ? 0 : 18)
        }
        .onAppear {
            withAnimation(.easeOut(duration: 0.9)) {
                appeared = true
            }
            withAnimation(.easeInOut(duration: 2.8).repeatForever(autoreverses: true)) {
                pulse = true
            }
            withAnimation(.linear(duration: 18).repeatForever(autoreverses: false)) {
                spin = true
            }
        }
    }

    private var emblem: some View {
        ZStack {
            Circle()
                .fill(
                    RadialGradient(
                        colors: [accent.opacity(0.26), .clear],
                        center: .center,
                        startRadius: 4,
                        endRadius: 92
                    )
                )
                .frame(width: 196, height: 196)
                .scaleEffect(pulse ? 1.08 : 0.94)

            Circle()
                .stroke(
                    AngularGradient(
                        colors: [
                            accent.opacity(0.95),
                            .white.opacity(0.16),
                            accent.opacity(0.95)
                        ],
                        center: .center
                    ),
                    lineWidth: 1.2
                )
                .frame(width: 126, height: 126)
                .rotationEffect(.degrees(spin ? 360 : 0))

            Circle()
                .strokeBorder(.white.opacity(0.1), lineWidth: 1)
                .frame(width: 100, height: 100)

            // Tiny neon satellites.
            ForEach(0..<4, id: \.self) { index in
                Circle()
                    .fill(index % 2 == 0 ? accent : .white.opacity(0.9))
                    .frame(width: index % 2 == 0 ? 5 : 3.5, height: index % 2 == 0 ? 5 : 3.5)
                    .shadow(color: accent.opacity(0.8), radius: 5)
                    .offset(y: -63)
                    .rotationEffect(.degrees(Double(index) * 90))
            }
            .rotationEffect(.degrees(spin ? -360 : 0))

            Circle()
                .fill(
                    RadialGradient(
                        colors: [.white, Color(white: 0.62), Color(white: 0.12)],
                        center: UnitPoint(x: 0.33, y: 0.27),
                        startRadius: 1,
                        endRadius: 46
                    )
                )
                .frame(width: 58, height: 58)
                .overlay(
                    Circle().strokeBorder(.white.opacity(0.35), lineWidth: 0.8)
                )
                .shadow(color: .black.opacity(0.6), radius: 14, y: 8)
        }
        .frame(width: 200, height: 200)
    }

    private func chip(_ symbol: String, _ title: String) -> some View {
        HStack(spacing: 5) {
            Image(systemName: symbol)
                .font(.system(size: 8, weight: .bold))
            Text(title)
                .font(.system(size: 8, weight: .heavy, design: .rounded))
                .tracking(0.9)
        }
        .foregroundStyle(.white.opacity(0.5))
        .padding(.horizontal, 9)
        .padding(.vertical, 6)
        .background(Capsule().fill(.white.opacity(0.05)))
        .overlay(Capsule().stroke(.white.opacity(0.09), lineWidth: 1))
    }
}

// MARK: - Analysis overlay

struct AnalyzingOverlay: View {
    let accent: Color
    @State private var breathe = false

    var body: some View {
        ZStack {
            Color.black.opacity(0.64)
                .ignoresSafeArea()

            VStack(spacing: 16) {
                ZStack {
                    Circle()
                        .stroke(accent.opacity(0.22), lineWidth: 1)
                        .frame(width: 104, height: 104)
                        .scaleEffect(breathe ? 1.08 : 0.92)

                    Circle()
                        .stroke(accent.opacity(0.12), lineWidth: 1)
                        .frame(width: 84, height: 84)

                    ProgressView()
                        .progressViewStyle(.circular)
                        .tint(accent)
                        .scaleEffect(1.2)
                }

                Text("CHOREOGRAPHING")
                    .font(.system(size: 12, weight: .heavy, design: .rounded))
                    .tracking(2.6)
                    .foregroundStyle(.white.opacity(0.9))

                Text("Finding every hit in your track…")
                    .font(.system(size: 12, weight: .regular, design: .rounded))
                    .foregroundStyle(.white.opacity(0.5))
            }
            .padding(.horizontal, 34)
            .padding(.vertical, 30)
            .background(
                RoundedRectangle(cornerRadius: 28, style: .continuous)
                    .fill(.ultraThinMaterial)
                    .overlay(
                        RoundedRectangle(cornerRadius: 28, style: .continuous)
                            .strokeBorder(.white.opacity(0.12), lineWidth: 1)
                    )
            )
            .shadow(color: .black.opacity(0.55), radius: 30, y: 16)
        }
        .onAppear {
            withAnimation(.easeInOut(duration: 1.6).repeatForever(autoreverses: true)) {
                breathe = true
            }
        }
    }
}
