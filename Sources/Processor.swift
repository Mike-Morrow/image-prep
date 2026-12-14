import Foundation
import CoreImage
import CoreImage.CIFilterBuiltins
import ImageIO

struct RenderJob: Equatable {
    let imageID: UUID
    let crop: CGRect
    let width: Int
    let height: Int
    let format: OutFormat
    let quality: Double
    let cap: Int?
}

struct ProcessResult {
    var data: Data?
    var width = 0
    var height = 0
    var format: OutFormat = .jpeg
    var qualityUsed: Double?
    var requestedQuality: Double = 1
    var shrunkToFit = false
    var overLimit = false
    var error: String?
    /// Small decode of the encoded file, so the drag thumbnail shows the real output.
    var preview: CGImage?
}

final class CancelToken {
    private let lock = NSLock()
    private var flag = false
    func cancel() { lock.lock(); flag = true; lock.unlock() }
    var isCancelled: Bool { lock.lock(); defer { lock.unlock() }; return flag }
}

enum Processor {
    static let context = CIContext(options: [.cacheIntermediates: false])

    static func hasAlpha(_ img: CGImage) -> Bool {
        switch img.alphaInfo {
        case .none, .noneSkipFirst, .noneSkipLast: false
        default: true
        }
    }

    /// Crop, then resample to exactly w×h with Lanczos (plus light sharpening when enlarging).
    static func render(_ src: CGImage, crop: CGRect, w: Int, h: Int, flatten: Bool) -> CGImage? {
        guard let cropped = src.cropping(to: crop) else { return nil }
        let needsResize = w != cropped.width || h != cropped.height
        if !needsResize && !flatten { return cropped }

        let target = CGRect(x: 0, y: 0, width: w, height: h)
        var img = CIImage(cgImage: cropped)
        if needsResize {
            let sx = CGFloat(w) / CGFloat(cropped.width)
            let sy = CGFloat(h) / CGFloat(cropped.height)
            let f = CIFilter.lanczosScaleTransform()
            f.inputImage = img.clampedToExtent()
            f.scale = Float(sy)
            f.aspectRatio = Float(sx / sy)
            guard let out = f.outputImage else { return nil }
            img = out.cropped(to: target)

            let up = min(sx, sy)
            if up > 1.2 {
                let s = CIFilter.unsharpMask()
                s.inputImage = img.clampedToExtent()
                s.radius = Float(min(2.5, 0.6 * up))
                s.intensity = 0.4
                if let sharp = s.outputImage { img = sharp.cropped(to: target) }
            }
        }
        if flatten {
            img = img.composited(over: CIImage(color: .white).cropped(to: target))
        }
        let cs = (cropped.colorSpace?.model == .rgb ? cropped.colorSpace : nil)
            ?? CGColorSpace(name: CGColorSpace.sRGB)!
        return context.createCGImage(img, from: target, format: .RGBA8, colorSpace: cs)
    }

    static func thumbnail(of data: Data, maxSide: Int = 256) -> CGImage? {
        guard let src = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        let opts: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maxSide,
        ]
        return CGImageSourceCreateThumbnailAtIndex(src, 0, opts as CFDictionary)
    }

    static func encode(_ img: CGImage, _ f: OutFormat, _ q: Double) -> Data? {
        if f == .webp { return encodeWebP(img, q) }
        let data = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(data, f.imageIOType as CFString, 1, nil) else { return nil }
        var props: [CFString: Any] = [:]
        if f.lossy { props[kCGImageDestinationLossyCompressionQuality] = q }
        CGImageDestinationAddImage(dest, img, props as CFDictionary)
        guard CGImageDestinationFinalize(dest) else { return nil }
        return data as Data
    }

    private static func encodeWebP(_ img: CGImage, _ q: Double) -> Data? {
        guard let tool = OutFormat.cwebpPath, let png = encode(img, .png, 1) else { return nil }
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("imageprep-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: dir) }
        do {
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            let input = dir.appendingPathComponent("in.png"), output = dir.appendingPathComponent("out.webp")
            try png.write(to: input)
            let p = Process()
            p.executableURL = URL(fileURLWithPath: tool)
            p.arguments = ["-quiet", "-mt", "-q", String(Int((q * 100).rounded())), "-metadata", "none",
                           input.path, "-o", output.path]
            p.standardOutput = FileHandle.nullDevice
            p.standardError = FileHandle.nullDevice
            try p.run()
            p.waitUntilExit()
            guard p.terminationStatus == 0 else { return nil }
            return try Data(contentsOf: output)
        } catch {
            return nil
        }
    }

    /// Produce the output; if a size cap is set, lower quality first (lossy formats, down to 40%),
    /// then shrink dimensions until it fits.
    static func run(_ job: RenderJob, source: CGImage, cancel: CancelToken) -> ProcessResult? {
        var w = job.width, h = job.height
        let fmt = job.format
        let flatten = !fmt.keepsAlpha && hasAlpha(source)
        var r = ProcessResult(format: fmt, requestedQuality: job.quality)

        func done(_ d: Data, _ q: Double?, over: Bool = false) -> ProcessResult {
            r.data = d; r.width = w; r.height = h; r.qualityUsed = q; r.overLimit = over
            r.preview = thumbnail(of: d)
            return r
        }

        for _ in 0..<14 {
            if cancel.isCancelled { return nil }
            guard let img = render(source, crop: job.crop, w: w, h: h, flatten: flatten) else {
                r.error = "Couldn’t process the image."
                return r
            }
            guard let first = encode(img, fmt, job.quality) else {
                r.error = "Couldn’t save as \(fmt.rawValue)."
                return r
            }
            let q: Double? = fmt.lossy ? job.quality : nil
            guard let cap = job.cap, first.count > cap else { return done(first, q) }

            var smallest = first
            if fmt.lossy {
                let floor = min(0.4, job.quality)
                if floor < job.quality, let low = encode(img, fmt, floor) {
                    if low.count <= cap {
                        var lo = floor, hi = job.quality, best = low, bestQ = floor
                        for _ in 0..<6 {
                            if cancel.isCancelled { return nil }
                            let mid = (lo + hi) / 2
                            guard let d = encode(img, fmt, mid) else { break }
                            if d.count <= cap { best = d; bestQ = mid; lo = mid } else { hi = mid }
                        }
                        return done(best, bestQ)
                    }
                    smallest = low
                }
            }

            if w <= 16 || h <= 16 { return done(smallest, q, over: true) }
            let f = max(0.5, min(0.95, (Double(cap) / Double(smallest.count)).squareRoot() * 0.95))
            w = max(1, Int(Double(w) * f))
            h = max(1, Int(Double(h) * f))
            r.shrunkToFit = true
        }
        r.error = "Couldn’t get under the size limit."
        return r
    }
}
