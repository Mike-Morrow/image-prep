import SwiftUI
import AppKit
import Combine
import ImageIO
import UniformTypeIdentifiers

// MARK: - Output formats

enum OutFormat: String, CaseIterable, Identifiable {
    case jpeg = "JPEG", png = "PNG", webp = "WebP", heic = "HEIC", avif = "AVIF", tiff = "TIFF", gif = "GIF", bmp = "BMP"
    var id: String { rawValue }

    var ext: String {
        switch self {
        case .jpeg: "jpg"
        case .png: "png"
        case .webp: "webp"
        case .heic: "heic"
        case .avif: "avif"
        case .tiff: "tiff"
        case .gif: "gif"
        case .bmp: "bmp"
        }
    }

    var imageIOType: String {
        switch self {
        case .jpeg: "public.jpeg"
        case .png: "public.png"
        case .webp: "org.webmproject.webp"
        case .heic: "public.heic"
        case .avif: "public.avif"
        case .tiff: "public.tiff"
        case .gif: "com.compuserve.gif"
        case .bmp: "com.microsoft.bmp"
        }
    }

    var utType: UTType { UTType(filenameExtension: ext) ?? .image }
    var lossy: Bool { [.jpeg, .webp, .heic, .avif].contains(self) }
    var keepsAlpha: Bool { ![.jpeg, .bmp].contains(self) }

    /// WebP encoding needs the `cwebp` tool (Homebrew `webp`); macOS can't write WebP itself.
    static let cwebpPath: String? = ["/opt/homebrew/bin/cwebp", "/usr/local/bin/cwebp"]
        .first { FileManager.default.isExecutableFile(atPath: $0) }

    static var available: [OutFormat] { allCases.filter { $0 != .webp || cwebpPath != nil } }

    static func from(typeIdentifier: String?) -> OutFormat? {
        guard let t = typeIdentifier else { return nil }
        return available.first { $0.imageIOType == t }
    }
}

// MARK: - Size presets

struct SizePreset: Hashable, Identifiable {
    let name: String
    let w: Int
    let h: Int
    var id: String { name }
    var label: String { "\(name)  ·  \(w)×\(h)" }
}

struct PresetGroup: Identifiable {
    let name: String
    let items: [SizePreset]
    var id: String { name }
}

let presetGroups: [PresetGroup] = [
    PresetGroup(name: "Slides", items: [
        SizePreset(name: "Slide 16:9 (PowerPoint, Keynote, Google)", w: 1920, h: 1080),
        SizePreset(name: "Slide 16:9, 4K", w: 3840, h: 2160),
        SizePreset(name: "Slide 4:3", w: 1440, h: 1080),
    ]),
    PresetGroup(name: "Thumbnails & icons", items: [
        SizePreset(name: "Small thumbnail", w: 150, h: 150),
        SizePreset(name: "Thumbnail", w: 300, h: 300),
        SizePreset(name: "Profile photo", w: 400, h: 400),
        SizePreset(name: "Favicon", w: 32, h: 32),
        SizePreset(name: "App icon", w: 1024, h: 1024),
    ]),
    PresetGroup(name: "Screens & video", items: [
        SizePreset(name: "HD 720p", w: 1280, h: 720),
        SizePreset(name: "Full HD 1080p", w: 1920, h: 1080),
        SizePreset(name: "QHD 1440p", w: 2560, h: 1440),
        SizePreset(name: "4K UHD", w: 3840, h: 2160),
    ]),
    PresetGroup(name: "Social", items: [
        SizePreset(name: "Instagram square", w: 1080, h: 1080),
        SizePreset(name: "Instagram portrait", w: 1080, h: 1350),
        SizePreset(name: "Story / Reel / TikTok", w: 1080, h: 1920),
        SizePreset(name: "YouTube thumbnail", w: 1280, h: 720),
        SizePreset(name: "X / Twitter post", w: 1600, h: 900),
        SizePreset(name: "LinkedIn post", w: 1200, h: 627),
        SizePreset(name: "LinkedIn banner", w: 1584, h: 396),
        SizePreset(name: "Facebook cover", w: 851, h: 315),
        SizePreset(name: "Link preview (Open Graph)", w: 1200, h: 630),
    ]),
    PresetGroup(name: "Web & email", items: [
        SizePreset(name: "Website hero", w: 1920, h: 800),
        SizePreset(name: "Blog image", w: 1200, h: 800),
        SizePreset(name: "Email header", w: 600, h: 200),
    ]),
    PresetGroup(name: "Print (300 dpi)", items: [
        SizePreset(name: "4×6 in photo", w: 1800, h: 1200),
        SizePreset(name: "US Letter", w: 2550, h: 3300),
        SizePreset(name: "A4", w: 2480, h: 3508),
    ]),
]

// MARK: - Options

enum AspectChoice: String, CaseIterable, Identifiable {
    case free = "Free", original = "Original", square = "1:1", r4x3 = "4:3", r3x2 = "3:2",
         r16x9 = "16:9", r4x5 = "4:5", r9x16 = "9:16"
    var id: String { rawValue }

    func ratio(for size: CGSize) -> CGFloat? {
        switch self {
        case .free: nil
        case .original: size.width / size.height
        case .square: 1
        case .r4x3: 4.0 / 3
        case .r3x2: 3.0 / 2
        case .r16x9: 16.0 / 9
        case .r4x5: 4.0 / 5
        case .r9x16: 9.0 / 16
        }
    }
}

enum SizeMode: String, CaseIterable, Identifiable {
    case original = "Original size", scale = "Scale by %", preset = "Common size", custom = "Custom size"
    var id: String { rawValue }
}

enum CapUnit: String, CaseIterable, Identifiable {
    case kb = "KB", mb = "MB"
    var id: String { rawValue }
    var bytes: Double { self == .kb ? 1_000 : 1_000_000 }
}

let maxOutputSide = 16_000

// MARK: - Document state

final class Doc: ObservableObject {
    static let shared = Doc()

    /// The image being worked on: the original, or the upscaled copy after Upscale.
    @Published var image: CGImage?
    @Published var imageID = UUID()
    @Published var fileURL: URL?
    @Published var sourceName = ""
    @Published var fileBytes = 0
    @Published var loadError: String?

    // Upscale (always computed from the original, so factors never compound)
    @Published private(set) var original: CGImage?
    @Published var upscaleFactor = 2
    @Published private(set) var appliedUpscale: Int?
    @Published private(set) var upscaling = false

    @Published private(set) var toast: Toast?

    @Published var crop = CGRect(x: 0, y: 0, width: 1, height: 1) // normalized, top-left origin
    // Anything that changes the required shape re-fits the crop, so output is never stretched.
    @Published var aspect: AspectChoice = .free { didSet { applyAspect() } }

    @Published var sizeMode: SizeMode = .original { didSet { applyAspect() } }
    @Published var preset: SizePreset = presetGroups[0].items[0] { didSet { applyAspect() } }
    @Published var scalePct: Double = 50
    @Published var customW = 1920 { didSet { applyAspect() } }
    @Published var customH = 1080 { didSet { applyAspect() } }
    @Published var keepProportions = true { didSet { applyAspect() } }

    @Published var format: OutFormat = .jpeg
    @Published var quality: Double = 0.85

    @Published var capOn = false
    @Published var capValue: Double = 1
    @Published var capUnit: CapUnit = .mb

    @Published private(set) var result: ProcessResult?
    @Published private(set) var busy = false

    private var bag = Set<AnyCancellable>()
    private var lastJob: RenderJob?
    private var token: CancelToken?
    private let queue = DispatchQueue(label: "imageprep.work", qos: .userInitiated)

    init() {
        objectWillChange
            .debounce(for: .milliseconds(250), scheduler: RunLoop.main)
            .sink { [weak self] in self?.refresh() }
            .store(in: &bag)
    }

    // MARK: Derived values

    var pixelSize: CGSize {
        guard let image else { return CGSize(width: 1, height: 1) }
        return CGSize(width: image.width, height: image.height)
    }

    var cropPixels: CGRect {
        let s = pixelSize
        var r = CGRect(x: crop.minX * s.width, y: crop.minY * s.height,
                       width: crop.width * s.width, height: crop.height * s.height).integral
        r = r.intersection(CGRect(origin: .zero, size: s))
        if r.width < 1 || r.height < 1 { r = CGRect(origin: .zero, size: s) }
        return r
    }

    /// Aspect ratio forced by the chosen output size, if any.
    var forcedAspect: CGFloat? {
        switch sizeMode {
        case .preset: CGFloat(preset.w) / CGFloat(preset.h)
        case .custom where !keepProportions: CGFloat(max(customW, 1)) / CGFloat(max(customH, 1))
        default: nil
        }
    }

    var activeAspect: CGFloat? { forcedAspect ?? aspect.ratio(for: pixelSize) }

    var outputSize: (w: Int, h: Int) {
        let c = cropPixels.size
        var w: Double, h: Double
        switch sizeMode {
        case .original: (w, h) = (c.width, c.height)
        case .scale:
            let s = max(scalePct, 1) / 100
            (w, h) = (c.width * s, c.height * s)
        case .preset: (w, h) = (Double(preset.w), Double(preset.h))
        case .custom:
            w = Double(max(customW, 1))
            h = keepProportions ? w * c.height / c.width : Double(max(customH, 1))
        }
        let longest = max(w, h)
        if longest > Double(maxOutputSide) {
            let f = Double(maxOutputSide) / longest
            w *= f; h *= f
        }
        return (max(1, Int(w.rounded())), max(1, Int(h.rounded())))
    }

    var capBytes: Int? {
        guard capOn, capValue > 0 else { return nil }
        return Int(capValue * capUnit.bytes)
    }

    var sourceHasAlpha: Bool { image.map(Processor.hasAlpha) ?? false }

    // MARK: Actions

    func openPanel() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.image]
        panel.allowsMultipleSelection = false
        if panel.runModal() == .OK, let url = panel.url { load(url) }
    }

    func load(_ url: URL) {
        guard let src = CGImageSourceCreateWithURL(url as CFURL, nil),
              let cg = Self.decode(src) else {
            loadError = "“\(url.lastPathComponent)” isn’t an image this app can open."
            showToast("Couldn’t open that file", error: true)
            return
        }
        let bytes = (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
        setImage(cg, name: url.lastPathComponent, url: url, bytes: bytes,
                 format: OutFormat.from(typeIdentifier: CGImageSourceGetType(src) as String?) ?? .jpeg)
    }

    /// Paste an image (or a copied image file) from the clipboard. Returns false if there wasn't one.
    @discardableResult
    func pasteFromClipboard(_ pb: NSPasteboard = .general) -> Bool {
        let opts: [NSPasteboard.ReadingOptionKey: Any] = [
            .urlReadingFileURLsOnly: true,
            .urlReadingContentsConformToTypes: [UTType.image.identifier],
        ]
        if let url = (pb.readObjects(forClasses: [NSURL.self], options: opts) as? [URL])?.first {
            load(url)
            return true
        }
        let types: [NSPasteboard.PasteboardType] = [
            .png, .tiff, .init("public.jpeg"), .init("public.heic"), .init("org.webmproject.webp"),
        ]
        for t in types {
            if let data = pb.data(forType: t),
               let src = CGImageSourceCreateWithData(data as CFData, nil),
               let cg = Self.decode(src) {
                setImage(cg, name: "Pasted image", url: nil, bytes: data.count, format: .png)
                showToast("Pasted image from clipboard")
                return true
            }
        }
        showToast("No image on the clipboard", error: true)
        return false
    }

    private func setImage(_ cg: CGImage, name: String, url: URL?, bytes: Int, format fmt: OutFormat) {
        loadError = nil
        original = cg
        image = cg
        appliedUpscale = nil
        imageID = UUID()
        fileURL = url
        sourceName = name
        fileBytes = bytes
        format = fmt
        aspect = .free
        result = nil
        lastJob = nil
        crop = CGRect(x: 0, y: 0, width: 1, height: 1)
        applyAspect()
    }

    private static func decode(_ src: CGImageSource) -> CGImage? {
        guard CGImageSourceGetCount(src) > 0 else { return nil }
        let props = CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as? [CFString: Any]
        let pw = props?[kCGImagePropertyPixelWidth] as? Int ?? 0
        let ph = props?[kCGImagePropertyPixelHeight] as? Int ?? 0
        var cg: CGImage?
        if pw > 0, ph > 0 {
            // Thumbnail API at full size applies the EXIF orientation for us.
            let opts: [CFString: Any] = [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceThumbnailMaxPixelSize: max(pw, ph),
                kCGImageSourceShouldCacheImmediately: true,
            ]
            cg = CGImageSourceCreateThumbnailAtIndex(src, 0, opts as CFDictionary)
        }
        if cg == nil { cg = CGImageSourceCreateImageAtIndex(src, 0, nil) }
        return cg
    }

    // MARK: Upscale

    static let upscaleChoices = [2, 3, 4]

    /// Factors that keep the result within the output limit. Above 4× there's no detail
    /// left to recover, so it only gets bigger and softer.
    var allowedUpscales: [Int] {
        guard let original else { return [] }
        let longest = max(original.width, original.height)
        return Self.upscaleChoices.filter { longest * $0 <= maxOutputSide }
    }

    func upscaledSize(_ f: Int) -> (w: Int, h: Int) {
        guard let original else { return (0, 0) }
        return (original.width * f, original.height * f)
    }

    func upscale() {
        guard let src = original, !upscaling else { return }
        let f = allowedUpscales.contains(upscaleFactor) ? upscaleFactor : (allowedUpscales.last ?? 0)
        guard f > 1 else { return }
        upscaling = true
        let (w, h) = upscaledSize(f)
        queue.async {
            let out = Processor.render(src, crop: CGRect(x: 0, y: 0, width: src.width, height: src.height),
                                       w: w, h: h, flatten: false)
            DispatchQueue.main.async {
                self.upscaling = false
                guard self.original === src else { return } // a new image was loaded meanwhile
                guard let out else {
                    self.showToast("Upscale failed", error: true)
                    return
                }
                self.image = out
                self.appliedUpscale = f
                self.imageID = UUID()
                self.showToast("Upscaled \(f)× to \(w) × \(h)")
                NSSound(named: "Glass")?.play()
                if !NSApp.isActive { NSApp.requestUserAttention(.informationalRequest) }
            }
        }
    }

    func revertUpscale() {
        guard let original, appliedUpscale != nil else { return }
        image = original
        appliedUpscale = nil
        imageID = UUID()
        showToast("Back to the original size")
    }

    // MARK: Toast

    struct Toast: Equatable {
        let id = UUID()
        let message: String
        let isError: Bool
    }

    func showToast(_ message: String, error: Bool = false) {
        let t = Toast(message: message, isError: error)
        toast = t
        DispatchQueue.main.asyncAfter(deadline: .now() + 3) {
            if self.toast?.id == t.id { self.toast = nil }
        }
    }

    func resetCrop() {
        crop = CGRect(x: 0, y: 0, width: 1, height: 1)
        applyAspect()
    }

    /// If an aspect ratio is active and the crop doesn't match it, fit the largest crop of
    /// that ratio, centered on the current crop.
    func applyAspect() {
        guard image != nil, let a = activeAspect else { return }
        let s = pixelSize
        let an = a * s.height / s.width // ratio in normalized units
        if abs(crop.width / crop.height - an) / an < 0.002 { return }
        var w: CGFloat = 1, h: CGFloat = 1 / an
        if h > 1 { h = 1; w = an }
        let cx = crop.midX, cy = crop.midY
        let x = min(max(0, cx - w / 2), 1 - w)
        let y = min(max(0, cy - h / 2), 1 - h)
        crop = CGRect(x: x, y: y, width: w, height: h)
    }

    func outputFileName(_ r: ProcessResult) -> String {
        let base = fileURL?.deletingPathExtension().lastPathComponent ?? "pasted-image"
        return "\(base)-\(r.width)x\(r.height).\(r.format.ext)"
    }

    /// Where drag-out files are staged. The receiving app copies them; cleared on next launch.
    static let dragDirectory = FileManager.default.temporaryDirectory
        .appendingPathComponent("ImagePrep-drag", isDirectory: true)

    /// Writes the current output to a temp file for dragging out of the app.
    func dragFileURL() -> URL? {
        guard let r = result, let data = r.data, !busy else { return nil }
        let dir = Self.dragDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        let url = dir.appendingPathComponent(outputFileName(r))
        do {
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            try data.write(to: url)
            return url
        } catch {
            return nil
        }
    }

    func export() {
        guard let r = result, let data = r.data, !busy else { return }
        let panel = NSSavePanel()
        panel.allowedContentTypes = [r.format.utType]
        panel.nameFieldStringValue = outputFileName(r)
        panel.directoryURL = fileURL?.deletingLastPathComponent()
            ?? FileManager.default.urls(for: .desktopDirectory, in: .userDomainMask).first
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            try data.write(to: url, options: .atomic)
            showToast("Saved \(url.lastPathComponent)")
        } catch {
            NSAlert(error: error).runModal()
        }
    }

    // MARK: Processing

    private func refresh() {
        guard let img = image else { return }
        let (w, h) = outputSize
        let job = RenderJob(imageID: imageID, crop: cropPixels, width: w, height: h,
                      format: format, quality: quality, cap: capBytes)
        guard job != lastJob else { return }
        lastJob = job
        token?.cancel()
        let t = CancelToken()
        token = t
        busy = true
        queue.async {
            let r = Processor.run(job, source: img, cancel: t)
            DispatchQueue.main.async {
                guard self.token === t else { return }
                self.result = r
                self.busy = false
            }
        }
    }
}
