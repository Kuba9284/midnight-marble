import UIKit
import SceneKit

// MARK: - Generated textures

enum TextureFactory {

    /// A soft studio environment used for image based lighting and reflections.
    static func environmentMap(size: CGSize = CGSize(width: 1024, height: 512)) -> UIImage {
        let format = UIGraphicsImageRendererFormat.default()
        format.scale = 1
        format.opaque = true
        let renderer = UIGraphicsImageRenderer(size: size, format: format)

        return renderer.image { context in
            let cg = context.cgContext
            let space = CGColorSpaceCreateDeviceRGB()
            let w = size.width
            let h = size.height

            // Deep cool base with a warm bounce at the bottom.
            let baseColors = [
                MMColor.hex(0x101017).cgColor,
                MMColor.hex(0x24212B).cgColor,
                MMColor.hex(0x59505A).cgColor
            ] as CFArray
            if let gradient = CGGradient(colorsSpace: space, colors: baseColors, locations: [0, 0.62, 1]) {
                cg.drawLinearGradient(
                    gradient,
                    start: CGPoint(x: 0, y: 0),
                    end: CGPoint(x: 0, y: h),
                    options: []
                )
            }

            func glow(center: CGPoint, radius: CGFloat, color: UIColor) {
                let colors = [
                    color.withAlphaComponent(0.95).cgColor,
                    color.withAlphaComponent(0.32).cgColor,
                    color.withAlphaComponent(0.0).cgColor
                ] as CFArray
                if let gradient = CGGradient(colorsSpace: space, colors: colors, locations: [0, 0.35, 1]) {
                    cg.saveGState()
                    cg.setBlendMode(.screen)
                    cg.drawRadialGradient(
                        gradient,
                        startCenter: center,
                        startRadius: 0,
                        endCenter: center,
                        endRadius: radius,
                        options: []
                    )
                    cg.restoreGState()
                }
            }

            // Overhead softbox and side strips, the shapes that make chrome look chrome.
            glow(center: CGPoint(x: w * 0.48, y: h * 0.16), radius: w * 0.40, color: .white)
            glow(center: CGPoint(x: w * 0.06, y: h * 0.40), radius: w * 0.30, color: MMColor.hex(0x7D8DFF))
            glow(center: CGPoint(x: w * 0.94, y: h * 0.36), radius: w * 0.30, color: MMColor.hex(0xFF5A9E))
            glow(center: CGPoint(x: w * 0.74, y: h * 0.78), radius: w * 0.26, color: MMColor.hex(0xFFB17A))

            cg.saveGState()
            cg.setBlendMode(.screen)
            cg.setFillColor(UIColor.white.withAlphaComponent(0.55).cgColor)
            cg.fill(CGRect(x: w * 0.33, y: h * 0.035, width: w * 0.30, height: h * 0.055))
            cg.setFillColor(MMColor.hex(0xFF5A9E).withAlphaComponent(0.30).cgColor)
            cg.fill(CGRect(x: 0, y: h * 0.30, width: w * 0.10, height: h * 0.26))
            cg.setFillColor(MMColor.hex(0x4FD8FF).withAlphaComponent(0.28).cgColor)
            cg.fill(CGRect(x: w * 0.90, y: h * 0.25, width: w * 0.10, height: h * 0.30))
            cg.restoreGState()

            // A faint horizon line so the chrome picks up a believable world.
            cg.setFillColor(UIColor.white.withAlphaComponent(0.10).cgColor)
            cg.fill(CGRect(x: 0, y: h * 0.68, width: w, height: 1.5))
        }
    }

    /// A tiny tiling normal map. Used as micro texture on metal so large flat
    /// surfaces still break up light the way real materials do.
    static func microNormal(size: Int = 256, strength: CGFloat = 12) -> UIImage {
        var pixels = [UInt8](repeating: 0, count: size * size * 4)
        var seed: UInt32 = 0x9E3779B9
        func random() -> CGFloat {
            seed = seed &* 1664525 &+ 1013904223
            return CGFloat((seed >> 8) & 0xFFFF) / 65535.0
        }
        let s = Float(strength)
        for y in 0..<size {
            for x in 0..<size {
                let i = (y * size + x) * 4
                let nx = 128.0 + (Float(random()) - 0.5) * s
                let ny = 128.0 + (Float(random()) - 0.5) * s
                let nz = 255.0 - abs(nx - 128.0) * 0.25 - abs(ny - 128.0) * 0.25
                pixels[i] = UInt8(max(0, min(255, nx)))
                pixels[i + 1] = UInt8(max(0, min(255, ny)))
                pixels[i + 2] = UInt8(max(0, min(255, nz)))
                pixels[i + 3] = 255
            }
        }
        let space = CGColorSpaceCreateDeviceRGB()
        let info = CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue)
        var image: UIImage?
        pixels.withUnsafeMutableBytes { raw in
            if let ctx = CGContext(
                data: raw.baseAddress,
                width: size,
                height: size,
                bitsPerComponent: 8,
                bytesPerRow: size * 4,
                space: space,
                bitmapInfo: info.rawValue
            ), let cgImage = ctx.makeImage() {
                image = UIImage(cgImage: cgImage)
            }
        }
        return image ?? UIImage()
    }

    /// Soft radial alpha used for little contact shadows and glows.
    static func radialGlow(size: CGFloat = 128, inner: UIColor, outer: UIColor = .clear) -> UIImage {
        let format = UIGraphicsImageRendererFormat.default()
        format.scale = 1
        let renderer = UIGraphicsImageRenderer(size: CGSize(width: size, height: size), format: format)
        return renderer.image { context in
            let cg = context.cgContext
            let space = CGColorSpaceCreateDeviceRGB()
            let colors = [inner.cgColor, outer.cgColor] as CFArray
            if let gradient = CGGradient(colorsSpace: space, colors: colors, locations: [0, 1]) {
                cg.drawRadialGradient(
                    gradient,
                    startCenter: CGPoint(x: size / 2, y: size / 2),
                    startRadius: 0,
                    endCenter: CGPoint(x: size / 2, y: size / 2),
                    endRadius: size / 2,
                    options: []
                )
            }
        }
    }
}

// MARK: - Material library

final class MaterialLibrary {
    let wall: SCNMaterial
    let glossBlack: SCNMaterial
    let satinBlack: SCNMaterial
    let chrome: SCNMaterial
    let brushedSteel: SCNMaterial
    let copper: SCNMaterial
    let cream: SCNMaterial
    let rubber: SCNMaterial
    let greenCeramic: SCNMaterial
    let greenLight: SCNMaterial
    let gold: SCNMaterial
    let glassShell: SCNMaterial
    let chromeCore: SCNMaterial
    let neonStudMaterialCache = NSMutableDictionary()

    private let microNormal: UIImage

    init() {
        microNormal = TextureFactory.microNormal()

        func applyNormal(_ material: SCNMaterial, image: UIImage, intensity: CGFloat, scale: Float) {
            material.normal.contents = image
            material.normal.wrapS = .repeat
            material.normal.wrapT = .repeat
            material.normal.contentsTransform = SCNMatrix4MakeScale(scale, scale, 1)
            material.normal.intensity = intensity
        }

        wall = SCNMaterial()
        wall.lightingModel = .physicallyBased
        wall.diffuse.contents = MMColor.hex(0xC7C0C4)
        wall.roughness.contents = 0.86
        wall.metalness.contents = 0.0
        applyNormal(wall, image: microNormal, intensity: 0.12, scale: 18)
        wall.isDoubleSided = false

        glossBlack = SCNMaterial()
        glossBlack.lightingModel = .physicallyBased
        glossBlack.diffuse.contents = MMColor.hex(0x08080B)
        glossBlack.roughness.contents = 0.16
        glossBlack.metalness.contents = 0.28
        applyNormal(glossBlack, image: microNormal, intensity: 0.20, scale: 3)
        glossBlack.isDoubleSided = true

        satinBlack = SCNMaterial()
        satinBlack.lightingModel = .physicallyBased
        satinBlack.diffuse.contents = MMColor.hex(0x101014)
        satinBlack.roughness.contents = 0.42
        satinBlack.metalness.contents = 0.20
        applyNormal(satinBlack, image: microNormal, intensity: 0.30, scale: 5)
        satinBlack.isDoubleSided = true

        chrome = SCNMaterial()
        chrome.lightingModel = .physicallyBased
        chrome.diffuse.contents = MMColor.hex(0xEFEDE7)
        chrome.roughness.contents = 0.035
        chrome.metalness.contents = 1.0
        applyNormal(chrome, image: microNormal, intensity: 0.08, scale: 2)
        chrome.isDoubleSided = true

        brushedSteel = SCNMaterial()
        brushedSteel.lightingModel = .physicallyBased
        brushedSteel.diffuse.contents = MMColor.hex(0xA8A9AD)
        brushedSteel.roughness.contents = 0.26
        brushedSteel.metalness.contents = 0.95
        applyNormal(brushedSteel, image: microNormal, intensity: 0.42, scale: 9)
        brushedSteel.isDoubleSided = true

        copper = SCNMaterial()
        copper.lightingModel = .physicallyBased
        copper.diffuse.contents = MMColor.hex(0xB7632E)
        copper.roughness.contents = 0.24
        copper.metalness.contents = 1.0
        applyNormal(copper, image: microNormal, intensity: 0.16, scale: 4)
        copper.isDoubleSided = true

        cream = SCNMaterial()
        cream.lightingModel = .physicallyBased
        cream.diffuse.contents = MMColor.hex(0xE7DDC9)
        cream.roughness.contents = 0.44
        cream.metalness.contents = 0.0
        applyNormal(cream, image: microNormal, intensity: 0.22, scale: 6)
        cream.isDoubleSided = true

        rubber = SCNMaterial()
        rubber.lightingModel = .physicallyBased
        rubber.diffuse.contents = MMColor.hex(0x151518)
        rubber.roughness.contents = 0.78
        rubber.metalness.contents = 0.0

        greenCeramic = SCNMaterial()
        greenCeramic.lightingModel = .physicallyBased
        greenCeramic.diffuse.contents = MMColor.hex(0x2E9B3D)
        greenCeramic.roughness.contents = 0.18
        greenCeramic.metalness.contents = 0.12
        applyNormal(greenCeramic, image: microNormal, intensity: 0.12, scale: 3)
        greenCeramic.isDoubleSided = true

        greenLight = SCNMaterial()
        greenLight.lightingModel = .physicallyBased
        greenLight.diffuse.contents = MMColor.hex(0x7ED957)
        greenLight.roughness.contents = 0.34
        greenLight.metalness.contents = 0.05

        gold = SCNMaterial()
        gold.lightingModel = .physicallyBased
        gold.diffuse.contents = MMColor.hex(0xD8A64A)
        gold.roughness.contents = 0.22
        gold.metalness.contents = 0.95

        glassShell = SCNMaterial()
        glassShell.lightingModel = .physicallyBased
        glassShell.diffuse.contents = UIColor(red: 0.90, green: 0.95, blue: 1.0, alpha: 1.0)
        glassShell.roughness.contents = 0.015
        glassShell.metalness.contents = 0.0
        glassShell.transparency = 0.30
        glassShell.fresnelExponent = 3.0
        glassShell.isDoubleSided = true
        glassShell.writesToDepthBuffer = false
        glassShell.readsFromDepthBuffer = true
        glassShell.blendMode = .alpha

        chromeCore = SCNMaterial()
        chromeCore.lightingModel = .physicallyBased
        chromeCore.diffuse.contents = MMColor.hex(0xF4F2EC)
        chromeCore.roughness.contents = 0.045
        chromeCore.metalness.contents = 1.0
        chromeCore.emission.contents = UIColor(white: 0.18, alpha: 1.0)
        chromeCore.emission.intensity = 0.22
    }

    func makeNeon(_ color: UIColor, intensity: CGFloat = 2.6) -> SCNMaterial {
        let material = SCNMaterial()
        material.lightingModel = .constant
        material.diffuse.contents = UIColor.black
        material.emission.contents = color
        material.emission.intensity = intensity
        material.isDoubleSided = true
        material.writesToDepthBuffer = true
        material.readsFromDepthBuffer = true
        return material
    }

    func makeGlow(_ color: UIColor, intensity: CGFloat = 3.0) -> SCNMaterial {
        let material = SCNMaterial()
        material.lightingModel = .constant
        material.diffuse.contents = UIColor.black
        material.emission.contents = color
        material.emission.intensity = intensity
        material.isDoubleSided = true
        material.transparency = 1.0
        return material
    }

    func makeCachedNeon(mood: Int, useB: Bool) -> SCNMaterial {
        let key = "\(mood)-\(useB)"
        if let cached = neonStudMaterialCache.object(forKey: key) as? SCNMaterial {
            return cached
        }
        let palette = MoodPalette.all[((mood % MoodPalette.all.count) + MoodPalette.all.count) % MoodPalette.all.count]
        let material = makeGlow(useB ? palette.accentB : palette.accentA, intensity: 2.0)
        neonStudMaterialCache.setObject(material, forKey: key as NSString)
        return material
    }
}
