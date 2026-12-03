import Foundation
import UIKit

// MARK: - Score model

enum InstrumentFamily: String, Codable, CaseIterable {
    case marimba
    case drum
    case horn
    case disc
    case keys
    case strings
    case shaker
    case gong
}

struct HitEvent: Codable, Identifiable {
    var id = UUID()
    var t: Double
    var family: InstrumentFamily
    var pitch: Int
    var velocity: Float

    enum CodingKeys: String, CodingKey {
        case t, family, pitch, velocity
    }

    init(t: Double, family: InstrumentFamily, pitch: Int, velocity: Float) {
        self.t = t
        self.family = family
        self.pitch = pitch
        self.velocity = velocity
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        t = try c.decode(Double.self, forKey: .t)
        family = try c.decode(InstrumentFamily.self, forKey: .family)
        pitch = try c.decode(Int.self, forKey: .pitch)
        velocity = try c.decode(Float.self, forKey: .velocity)
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(t, forKey: .t)
        try c.encode(family, forKey: .family)
        try c.encode(pitch, forKey: .pitch)
        try c.encode(velocity, forKey: .velocity)
    }
}

struct DemoScore: Codable {
    var title: String
    var bpm: Double
    var duration: Double
    var events: [HitEvent]
}

// MARK: - Colour helpers

enum MMColor {
    static func hex(_ value: UInt32, alpha: CGFloat = 1.0) -> UIColor {
        UIColor(
            red: CGFloat((value >> 16) & 0xFF) / 255.0,
            green: CGFloat((value >> 8) & 0xFF) / 255.0,
            blue: CGFloat(value & 0xFF) / 255.0,
            alpha: alpha
        )
    }

    static func mix(_ a: UIColor, _ b: UIColor, _ amount: CGFloat) -> UIColor {
        let t = max(0, min(1, amount))
        var r1: CGFloat = 0, g1: CGFloat = 0, b1: CGFloat = 0, a1: CGFloat = 1
        var r2: CGFloat = 0, g2: CGFloat = 0, b2: CGFloat = 0, a2: CGFloat = 1
        _ = a.getRed(&r1, green: &g1, blue: &b1, alpha: &a1)
        _ = b.getRed(&r2, green: &g2, blue: &b2, alpha: &a2)
        return UIColor(
            red: r1 + (r2 - r1) * t,
            green: g1 + (g2 - g1) * t,
            blue: b1 + (b2 - b1) * t,
            alpha: a1 + (a2 - a1) * t
        )
    }

    static func lighten(_ color: UIColor, _ amount: CGFloat) -> UIColor {
        mix(color, .white, amount)
    }

    static func darken(_ color: UIColor, _ amount: CGFloat) -> UIColor {
        mix(color, .black, amount)
    }
}

// MARK: - Mood palettes

struct MoodPalette {
    let name: String
    let wallTint: UIColor
    let ambient: UIColor
    let accentA: UIColor
    let accentB: UIColor
    let key: UIColor
    let washA: UIColor
    let washB: UIColor
}

extension MoodPalette {
    static let all: [MoodPalette] = [
        MoodPalette(
            name: "Orchid",
            wallTint: MMColor.hex(0xB7AEC2),
            ambient: MMColor.hex(0x241A2B),
            accentA: MMColor.hex(0xFF2E7E),
            accentB: MMColor.hex(0x00E5FF),
            key: MMColor.hex(0xFFF3E9),
            washA: MMColor.hex(0xFF2E7E),
            washB: MMColor.hex(0x8A5CFF)
        ),
        MoodPalette(
            name: "Sage",
            wallTint: MMColor.hex(0x9EAE9F),
            ambient: MMColor.hex(0x1C2A25),
            accentA: MMColor.hex(0xB6FF1A),
            accentB: MMColor.hex(0x18FFC2),
            key: MMColor.hex(0xEEFFF1),
            washA: MMColor.hex(0x7CFF3A),
            washB: MMColor.hex(0x00C2A8)
        ),
        MoodPalette(
            name: "Amber",
            wallTint: MMColor.hex(0xB3A783),
            ambient: MMColor.hex(0x2C2314),
            accentA: MMColor.hex(0xFFC400),
            accentB: MMColor.hex(0xFF5A00),
            key: MMColor.hex(0xFFF6DF),
            washA: MMColor.hex(0xFFC400),
            washB: MMColor.hex(0xFF7A2F)
        ),
        MoodPalette(
            name: "Signal",
            wallTint: MMColor.hex(0x9AA4B2),
            ambient: MMColor.hex(0x19222E),
            accentA: MMColor.hex(0xFF3344),
            accentB: MMColor.hex(0x22D9FF),
            key: MMColor.hex(0xF2F8FF),
            washA: MMColor.hex(0xFF3344),
            washB: MMColor.hex(0x22D9FF)
        ),
        MoodPalette(
            name: "Copper",
            wallTint: MMColor.hex(0xB4A5A4),
            ambient: MMColor.hex(0x2A1D1C),
            accentA: MMColor.hex(0xFF6A00),
            accentB: MMColor.hex(0xFF2E7E),
            key: MMColor.hex(0xFFF1E4),
            washA: MMColor.hex(0xFF8A3D),
            washB: MMColor.hex(0xFF2E7E)
        ),
        MoodPalette(
            name: "Ultraviolet",
            wallTint: MMColor.hex(0x9E93B9),
            ambient: MMColor.hex(0x211832),
            accentA: MMColor.hex(0x7C2BFF),
            accentB: MMColor.hex(0x00FFA3),
            key: MMColor.hex(0xF0E8FF),
            washA: MMColor.hex(0x9B5CFF),
            washB: MMColor.hex(0x00FFB0)
        ),
        MoodPalette(
            name: "Azure",
            wallTint: MMColor.hex(0x96A6BC),
            ambient: MMColor.hex(0x17222F),
            accentA: MMColor.hex(0x0A84FF),
            accentB: MMColor.hex(0x6EE7FF),
            key: MMColor.hex(0xEFFFFF),
            washA: MMColor.hex(0x0A84FF),
            washB: MMColor.hex(0x6EE7FF)
        ),
        MoodPalette(
            name: "Dusk",
            wallTint: MMColor.hex(0xB2A1B6),
            ambient: MMColor.hex(0x271A24),
            accentA: MMColor.hex(0xFF3D8A),
            accentB: MMColor.hex(0xFFD400),
            key: MMColor.hex(0xFFF2F4),
            washA: MMColor.hex(0xFF3D8A),
            washB: MMColor.hex(0xFFC400)
        )
    ]

    static func blended(at time: Double) -> MoodPalette {
        let sectionLength = MoodDirector.sectionLength
        let crossfade = MoodDirector.crossfade
        let raw = max(0, time) / sectionLength
        let base = Int(floor(raw))
        let index = ((base % all.count) + all.count) % all.count
        let nextIndex = (index + 1) % all.count
        let into = (raw - floor(raw)) * sectionLength
        let transitionStart = sectionLength - crossfade
        let blend: CGFloat
        if into > transitionStart {
            let f = (into - transitionStart) / crossfade
            blend = CGFloat(f * f * (3 - 2 * f))
        } else {
            blend = 0
        }
        return mix(all[index], all[nextIndex], blend)
    }

    static func mix(_ a: MoodPalette, _ b: MoodPalette, _ amount: CGFloat) -> MoodPalette {
        let t = max(0, min(1, amount))
        return MoodPalette(
            name: t < 0.5 ? a.name : b.name,
            wallTint: MMColor.mix(a.wallTint, b.wallTint, t),
            ambient: MMColor.mix(a.ambient, b.ambient, t),
            accentA: MMColor.mix(a.accentA, b.accentA, t),
            accentB: MMColor.mix(a.accentB, b.accentB, t),
            key: MMColor.mix(a.key, b.key, t),
            washA: MMColor.mix(a.washA, b.washA, t),
            washB: MMColor.mix(a.washB, b.washB, t)
        )
    }
}

enum MoodDirector {
    static let sectionLength = 8.4
    static let crossfade = 1.45

    static func sectionIndex(at time: Double) -> Int {
        let i = Int(floor(max(0, time) / sectionLength))
        return ((i % MoodPalette.all.count) + MoodPalette.all.count) % MoodPalette.all.count
    }

    static func palette(at time: Double) -> MoodPalette {
        MoodPalette.blended(at: time)
    }
}
