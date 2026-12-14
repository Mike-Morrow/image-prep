import SwiftUI
import AppKit

struct ContentView: View {
    @ObservedObject var doc: Doc
    // State used directly: the @State macro plugin ships only with full Xcode.
    private let dropTargetedState = State(initialValue: false)
    private var dropTargeted: Bool { dropTargetedState.wrappedValue }

    var body: some View {
        HStack(spacing: 0) {
            canvas
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            Divider()
            Sidebar(doc: doc)
                .frame(width: 310)
        }
        .frame(minWidth: 940, minHeight: 620)
        .dropDestination(for: URL.self) { urls, _ in
            guard let url = urls.first else { return false }
            doc.load(url)
            return true
        } isTargeted: { dropTargetedState.wrappedValue = $0 }
    }

    private var canvas: some View {
        ZStack {
            Color(nsColor: .underPageBackgroundColor)
            if let img = doc.image {
                VStack(spacing: 10) {
                    DragHandle(doc: doc)
                    CropView(image: img, crop: $doc.crop, aspect: doc.activeAspect)
                        .id(doc.imageID)
                }
                .padding(.horizontal, 32)
                .padding(.top, 14)
                .padding(.bottom, 32)
            } else {
                DropZone(error: doc.loadError, onChoose: doc.openPanel,
                         onPaste: { doc.pasteFromClipboard() })
            }
            if doc.upscaling {
                VStack(spacing: 10) {
                    ProgressView().controlSize(.large)
                    Text("Upscaling…").font(.headline)
                }
                .padding(24)
                .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 14))
                .transition(.opacity)
            }
            if dropTargeted {
                RoundedRectangle(cornerRadius: 14)
                    .strokeBorder(Color.accentColor, lineWidth: 3)
                    .padding(10)
                    .allowsHitTesting(false)
            }
        }
        .overlay(alignment: .bottom) {
            if let t = doc.toast {
                ToastView(toast: t)
                    .padding(.bottom, 18)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
                    .id(t.id)
            }
        }
        .animation(.spring(duration: 0.35), value: doc.toast)
        .animation(.easeInOut(duration: 0.2), value: doc.upscaling)
    }
}

struct ToastView: View {
    let toast: Doc.Toast

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: toast.isError ? "exclamationmark.circle.fill" : "checkmark.circle.fill")
                .foregroundStyle(toast.isError ? .orange : .green)
                .font(.system(size: 16, weight: .semibold))
            Text(toast.message).font(.callout.weight(.medium))
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(.regularMaterial, in: Capsule())
        .overlay(Capsule().strokeBorder(Color.primary.opacity(0.08)))
        .shadow(color: .black.opacity(0.18), radius: 10, y: 4)
        .allowsHitTesting(false)
    }
}

struct DropZone: View {
    let error: String?
    let onChoose: () -> Void
    let onPaste: () -> Void

    var body: some View {
        VStack(spacing: 14) {
            Image(systemName: "photo.on.rectangle.angled")
                .font(.system(size: 46, weight: .light))
                .foregroundStyle(.secondary)
            Text("Drop an image here")
                .font(.title2.weight(.medium))
            Text("JPEG, PNG, HEIC, WebP, TIFF, GIF, AVIF…")
                .font(.callout)
                .foregroundStyle(.secondary)
            HStack(spacing: 10) {
                Button("Choose File…", action: onChoose)
                Button("Paste Image", action: onPaste)
            }
            .controlSize(.large)
            .padding(.top, 4)
            Text("or press ⌘V to paste from the clipboard")
                .font(.caption)
                .foregroundStyle(.secondary)
            if let error {
                Text(error).font(.callout).foregroundStyle(.red)
            }
        }
        .frame(width: 420, height: 320)
        .background(
            RoundedRectangle(cornerRadius: 16)
                .strokeBorder(style: StrokeStyle(lineWidth: 2, dash: [8, 6]))
                .foregroundStyle(.tertiary)
        )
    }
}

// MARK: - Crop

struct CropView: View {
    let image: CGImage
    @Binding var crop: CGRect
    let aspect: CGFloat?
    private let startState = State<CGRect?>(initialValue: nil)
    private var start: CGRect? {
        get { startState.wrappedValue }
        nonmutating set { startState.wrappedValue = newValue }
    }

    enum Corner: CaseIterable { case tl, tr, bl, br }

    var body: some View {
        GeometryReader { geo in
            let iw = CGFloat(image.width), ih = CGFloat(image.height)
            let s = min(geo.size.width / iw, geo.size.height / ih)
            let size = CGSize(width: max(iw * s, 1), height: max(ih * s, 1))
            let r = CGRect(x: crop.minX * size.width, y: crop.minY * size.height,
                           width: crop.width * size.width, height: crop.height * size.height)

            ZStack(alignment: .topLeading) {
                Image(decorative: image, scale: 1)
                    .resizable()
                    .interpolation(.high)
                    .frame(width: size.width, height: size.height)

                Path { p in
                    p.addRect(CGRect(origin: .zero, size: size))
                    p.addRect(r)
                }
                .fill(Color.black.opacity(0.55), style: FillStyle(eoFill: true))
                .allowsHitTesting(false)

                Path { p in
                    for i in 1...2 {
                        let x = r.minX + r.width * CGFloat(i) / 3
                        let y = r.minY + r.height * CGFloat(i) / 3
                        p.move(to: CGPoint(x: x, y: r.minY)); p.addLine(to: CGPoint(x: x, y: r.maxY))
                        p.move(to: CGPoint(x: r.minX, y: y)); p.addLine(to: CGPoint(x: r.maxX, y: y))
                    }
                }
                .stroke(Color.white.opacity(0.35), lineWidth: 0.5)
                .allowsHitTesting(false)

                Rectangle()
                    .fill(Color.white.opacity(0.001))
                    .frame(width: r.width, height: r.height)
                    .position(x: r.midX, y: r.midY)
                    .gesture(moveGesture(size))

                Rectangle()
                    .strokeBorder(Color.white, lineWidth: 1.5)
                    .frame(width: r.width, height: r.height)
                    .position(x: r.midX, y: r.midY)
                    .allowsHitTesting(false)

                ForEach(Corner.allCases, id: \.self) { c in
                    handle
                        .position(point(c, in: r))
                        .gesture(resizeGesture(c, size))
                }
            }
            .frame(width: size.width, height: size.height)
            .coordinateSpace(name: "crop")
            .position(x: geo.size.width / 2, y: geo.size.height / 2)
        }
    }

    private var handle: some View {
        ZStack {
            Color.white.opacity(0.001)
            RoundedRectangle(cornerRadius: 2)
                .fill(Color.white)
                .frame(width: 12, height: 12)
                .shadow(color: .black.opacity(0.4), radius: 2)
        }
        .frame(width: 26, height: 26)
    }

    private func point(_ c: Corner, in r: CGRect) -> CGPoint {
        switch c {
        case .tl: CGPoint(x: r.minX, y: r.minY)
        case .tr: CGPoint(x: r.maxX, y: r.minY)
        case .bl: CGPoint(x: r.minX, y: r.maxY)
        case .br: CGPoint(x: r.maxX, y: r.maxY)
        }
    }

    private func moveGesture(_ size: CGSize) -> some Gesture {
        DragGesture(minimumDistance: 1, coordinateSpace: .named("crop"))
            .onChanged { v in
                if start == nil { start = crop }
                guard let s0 = start else { return }
                var n = s0.offsetBy(dx: v.translation.width / size.width, dy: v.translation.height / size.height)
                n.origin.x = min(max(0, n.minX), 1 - n.width)
                n.origin.y = min(max(0, n.minY), 1 - n.height)
                crop = n
            }
            .onEnded { _ in start = nil }
    }

    private func resizeGesture(_ c: Corner, _ size: CGSize) -> some Gesture {
        DragGesture(minimumDistance: 0, coordinateSpace: .named("crop"))
            .onChanged { v in
                if start == nil { start = crop }
                guard let s0 = start else { return }
                let left = c == .tl || c == .bl
                let top = c == .tl || c == .tr
                let fx = left ? s0.maxX : s0.minX
                let fy = top ? s0.maxY : s0.minY
                let mx = (left ? s0.minX : s0.maxX) + v.translation.width / size.width
                let my = (top ? s0.minY : s0.maxY) + v.translation.height / size.height
                let minW = 20 / size.width, minH = 20 / size.height
                var w = max(minW, left ? fx - mx : mx - fx)
                var h = max(minH, top ? fy - my : my - fy)
                let maxW = left ? fx : 1 - fx
                let maxH = top ? fy : 1 - fy
                if let a = aspect {
                    let an = a * size.height / size.width
                    if w / h > an { h = w / an } else { w = h * an }
                    if w > maxW { w = maxW; h = w / an }
                    if h > maxH { h = maxH; w = h * an }
                } else {
                    w = min(w, maxW)
                    h = min(h, maxH)
                }
                crop = CGRect(x: left ? fx - w : fx, y: top ? fy - h : fy, width: w, height: h)
            }
            .onEnded { _ in start = nil }
    }
}

// MARK: - Sidebar

struct Sidebar: View {
    @ObservedObject var doc: Doc

    var body: some View {
        VStack(spacing: 0) {
            Form {
                if let original = doc.original {
                    Section {
                        LabeledContent {
                            Button("Open…", action: doc.openPanel).controlSize(.small)
                        } label: {
                            Text(doc.sourceName).lineLimit(1).truncationMode(.middle)
                            Text("\(original.width) × \(original.height) · \(bytes(doc.fileBytes))")
                        }
                    }
                    upscaleSection
                }

                Section("Crop") {
                    Picker("Aspect ratio", selection: $doc.aspect) {
                        ForEach(AspectChoice.allCases) { Text($0.rawValue).tag($0) }
                    }
                    .disabled(doc.forcedAspect != nil)
                    if doc.forcedAspect != nil {
                        Text("Locked to the shape of the output size.")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    LabeledContent("Crop area") {
                        Text(doc.image == nil ? "—" : "\(Int(doc.cropPixels.width)) × \(Int(doc.cropPixels.height))").monospacedDigit()
                    }
                    Button("Reset Crop", action: doc.resetCrop)
                }

                Section("Size") {
                    Picker("Resize", selection: $doc.sizeMode) {
                        ForEach(SizeMode.allCases) { Text($0.rawValue).tag($0) }
                    }
                    sizeControls
                    LabeledContent("Output") {
                        let o = doc.outputSize
                        Text(doc.image == nil ? "—" : "\(o.w) × \(o.h)\(scaleTag)").monospacedDigit()
                    }
                }

                Section("Format") {
                    Picker("Format", selection: $doc.format) {
                        ForEach(OutFormat.available) { Text($0.rawValue).tag($0) }
                    }
                    if doc.format.lossy {
                        LabeledContent("Quality") {
                            HStack {
                                Slider(value: $doc.quality, in: 0.1...1)
                                Text("\(Int((doc.quality * 100).rounded()))%")
                                    .monospacedDigit().frame(width: 38, alignment: .trailing)
                            }
                        }
                    }
                    if !doc.format.keepsAlpha && doc.sourceHasAlpha {
                        Text("\(doc.format.rawValue) has no transparency; transparent areas become white.")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }

                Section("File size limit") {
                    Toggle("Limit file size", isOn: $doc.capOn)
                    if doc.capOn {
                        LabeledContent("Max size") {
                            HStack(spacing: 6) {
                                TextField("", value: $doc.capValue, format: .number)
                                    .frame(width: 70)
                                    .multilineTextAlignment(.trailing)
                                Picker("", selection: $doc.capUnit) {
                                    ForEach(CapUnit.allCases) { Text($0.rawValue).tag($0) }
                                }
                                .labelsHidden().fixedSize()
                            }
                        }
                        Text(doc.format.lossy
                             ? "Lowers quality first, then shrinks dimensions if needed."
                             : "\(doc.format.rawValue) is lossless, so dimensions shrink to fit.")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
            }
            .formStyle(.grouped)
            .disabled(doc.image == nil)

            Divider()
            footer
        }
    }

    @ViewBuilder private var upscaleSection: some View {
        Section {
            let allowed = doc.allowedUpscales
            if allowed.isEmpty {
                Text("This image is already as large as the app allows (\(maxOutputSide) px per side).")
                    .font(.caption).foregroundStyle(.secondary)
            } else {
                Picker("Amount", selection: $doc.upscaleFactor) {
                    ForEach(Doc.upscaleChoices, id: \.self) { f in
                        Text("\(f)×").tag(f)
                    }
                }
                .pickerStyle(.segmented)
                .disabled(doc.upscaling)

                let f = allowed.contains(doc.upscaleFactor) ? doc.upscaleFactor : allowed.last!
                let s = doc.upscaledSize(f)
                LabeledContent("Result") {
                    Text("\(s.w) × \(s.h)").monospacedDigit()
                }
                if !allowed.contains(doc.upscaleFactor) {
                    Text("\(doc.upscaleFactor)× would be too large for this image, so it will use \(f)×.")
                        .font(.caption).foregroundStyle(.orange)
                }

                HStack {
                    Button {
                        doc.upscale()
                    } label: {
                        HStack(spacing: 6) {
                            if doc.upscaling {
                                ProgressView().controlSize(.small)
                                Text("Upscaling…")
                            } else {
                                Image(systemName: "arrow.up.left.and.arrow.down.right")
                                Text(doc.appliedUpscale == f ? "Upscaled \(f)×" : "Upscale \(f)×")
                            }
                        }
                        .frame(maxWidth: .infinity)
                    }
                    .disabled(doc.upscaling || doc.appliedUpscale == f)

                    if doc.appliedUpscale != nil {
                        Button("Undo", action: doc.revertUpscale)
                            .disabled(doc.upscaling)
                    }
                }
            }

            if let applied = doc.appliedUpscale {
                Label("Working image is upscaled \(applied)× (\(Int(doc.pixelSize.width)) × \(Int(doc.pixelSize.height)))",
                      systemImage: "checkmark.circle.fill")
                    .font(.caption)
                    .foregroundStyle(.green)
            }
        } header: {
            Text("Upscale")
        } footer: {
            Text("Enlarges smoothly and sharpens edges. Capped at 4×: past that there’s no detail left to recover, so images only get bigger and softer.")
                .font(.caption).foregroundStyle(.secondary)
        }
    }

    @ViewBuilder private var sizeControls: some View {
        switch doc.sizeMode {
        case .original:
            EmptyView()
        case .scale:
            LabeledContent("Scale") {
                HStack(spacing: 4) {
                    TextField("", value: $doc.scalePct, format: .number)
                        .frame(width: 60).multilineTextAlignment(.trailing)
                    Text("%")
                }
            }
            HStack {
                ForEach([25.0, 50, 75], id: \.self) { p in
                    Button("\(Int(p))%") { doc.scalePct = p }
                        .controlSize(.small)
                }
            }
            .frame(maxWidth: .infinity, alignment: .trailing)
        case .preset:
            Picker("Size", selection: $doc.preset) {
                ForEach(presetGroups) { g in
                    Section(g.name) {
                        ForEach(g.items) { Text($0.label).tag($0) }
                    }
                }
            }
        case .custom:
            LabeledContent("Width") {
                TextField("", value: $doc.customW, format: .number.grouping(.never))
                    .frame(width: 80).multilineTextAlignment(.trailing)
            }
            LabeledContent("Height") {
                if doc.keepProportions {
                    Text("\(doc.outputSize.h)").monospacedDigit().foregroundStyle(.secondary)
                } else {
                    TextField("", value: $doc.customH, format: .number.grouping(.never))
                        .frame(width: 80).multilineTextAlignment(.trailing)
                }
            }
            Toggle("Keep crop proportions", isOn: $doc.keepProportions)
        }
    }

    private var scaleTag: String {
        let o = doc.outputSize, c = doc.cropPixels.size
        let f = Double(o.w) / Double(c.width)
        if abs(f - 1) < 0.005 { return "" }
        return f > 1 ? "  ↑\(fmt(f))×" : "  ↓\(fmt(f))×"
    }

    private func fmt(_ f: Double) -> String { String(format: f >= 10 ? "%.0f" : "%.2g", f) }

    private var footer: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                if doc.busy { ProgressView().controlSize(.small) }
                Text(status).font(.callout).monospacedDigit()
                Spacer()
            }
            if let note {
                Text(note).font(.caption).foregroundStyle(doc.result?.overLimit == true ? .red : .orange)
            }
            Button(action: doc.export) {
                Text("Export…").frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .disabled(doc.result?.data == nil || doc.busy)
        }
        .padding(16)
        .background(Color(nsColor: .windowBackgroundColor))
    }

    private var status: String {
        if doc.image == nil { return "No image" }
        if doc.busy { return "Processing…" }
        guard let r = doc.result else { return "" }
        if let e = r.error { return e }
        guard let d = r.data else { return "" }
        return "\(r.width) × \(r.height) · \(r.format.rawValue) · \(bytes(d.count))"
    }

    private var note: String? {
        guard !doc.busy, let r = doc.result, r.error == nil else { return nil }
        if r.overLimit { return "Couldn’t get under the size limit." }
        var parts: [String] = []
        if let q = r.qualityUsed, q < r.requestedQuality - 0.005 {
            parts.append("quality lowered to \(Int((q * 100).rounded()))%")
        }
        if r.shrunkToFit { parts.append("shrunk to \(r.width) × \(r.height)") }
        if parts.isEmpty { return nil }
        return "To fit the limit: " + parts.joined(separator: ", ") + "."
    }

    private func bytes(_ n: Int) -> String {
        ByteCountFormatter.string(fromByteCount: Int64(n), countStyle: .file)
    }
}

// MARK: - Drag out

/// A grip handle above the image: drag it into Finder, Mail, Slack, a browser upload box, etc.
/// to drop the finished file there.
struct DragHandle: View {
    @ObservedObject var doc: Doc
    private let hoverState = State(initialValue: false)

    private var ready: Bool { !doc.busy && doc.result?.data != nil }

    var body: some View {
        HStack(spacing: 10) {
            GripDots()
            Text(ready ? "Drag out" : "Preparing…")
                .font(.callout.weight(.semibold))
            if ready, let r = doc.result, let d = r.data {
                Text("\(r.width)×\(r.height) \(r.format.rawValue) · \(ByteCountFormatter.string(fromByteCount: Int64(d.count), countStyle: .file))")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            }
            GripDots()
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 7)
        .background(.regularMaterial, in: Capsule())
        .overlay(
            Capsule()
                .strokeBorder(style: StrokeStyle(lineWidth: 1.2, dash: [4, 3]))
                .foregroundStyle(hoverState.wrappedValue && ready ? Color.accentColor : Color.secondary.opacity(0.6))
        )
        .shadow(color: .black.opacity(0.12), radius: 4, y: 1)
        .opacity(ready ? 1 : 0.55)
        .contentShape(Capsule())
        .onHover { inside in
            hoverState.wrappedValue = inside
            (inside && ready ? NSCursor.openHand : NSCursor.arrow).set()
        }
        .onDrag {
            guard let url = doc.dragFileURL(), let provider = NSItemProvider(contentsOf: url) else {
                return NSItemProvider()
            }
            provider.suggestedName = url.lastPathComponent
            return provider
        } preview: {
            if let p = doc.result?.preview {
                Image(decorative: p, scale: 1)
                    .resizable()
                    .aspectRatio(contentMode: .fit)
                    .frame(maxWidth: 140, maxHeight: 140)
                    .clipShape(RoundedRectangle(cornerRadius: 6))
            }
        }
        .help("Drag into Finder, an email, a chat, or an upload box to drop the finished image")
        .animation(.easeInOut(duration: 0.15), value: ready)
    }
}

/// The classic 2×3 dotted grip.
struct GripDots: View {
    var body: some View {
        Grid(horizontalSpacing: 3, verticalSpacing: 3) {
            ForEach(0..<3, id: \.self) { _ in
                GridRow {
                    Circle().frame(width: 3.5, height: 3.5)
                    Circle().frame(width: 3.5, height: 3.5)
                }
            }
        }
        .foregroundStyle(.secondary)
    }
}
