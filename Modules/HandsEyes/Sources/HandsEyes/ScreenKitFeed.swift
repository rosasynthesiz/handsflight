#if canImport(AppKit)
import AppKit
import CoreMedia
import HandsCore
import ScreenCaptureKit

/// Live capture of one display through ScreenCaptureKit.
actor ScreenKitFeed: FrameFeed {
    private let choice: DisplayChoice
    private let maxSide: Int
    private let windows: WindowScanner
    private let queue = DispatchQueue(label: "hands.eyes", qos: .userInteractive)

    private var sink: (@Sendable (FeedEvent) -> Void)?
    private var stream: SCStream?
    private var output: StreamOutput?
    private var display: CGDirectDisplayID = 0
    private var bounds = CGRect.zero
    private var gate: FilterGuard?
    private var appsObserver: NSKeyValueObservation?
    private var frontObserver: NSObjectProtocol?
    private var ticker: Task<Void, Never>?
    private var session = 0
    private var refreshing = false
    private var again = false

    init(display: DisplayChoice, maxSide: Int, excluding: [String], mayLook: @escaping @Sendable (String, String) -> Bool) {
        choice = display
        self.maxSide = maxSide
        windows = WindowScanner(rule: WindowRule(excluded: Set(excluding), mayLook: mayLook))
    }

    func start(_ sink: @escaping @Sendable (FeedEvent) -> Void) async throws {
        guard CGPreflightScreenCaptureAccess() else { throw EyesError.noPermission }
        await stop()
        self.sink = sink
        try await open(try await content())
        watch()
    }

    func stop() async {
        session += 1
        sink = nil
        ticker?.cancel()
        ticker = nil
        appsObserver = nil
        if let frontObserver { NSWorkspace.shared.notificationCenter.removeObserver(frontObserver) }
        frontObserver = nil
        await close()
    }

    private func close() async {
        let old = stream
        output?.retire()
        stream = nil
        output = nil
        gate = nil
        try? await old?.stopCapture()
    }

    private func content() async throws -> SCShareableContent {
        try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: false)
    }

    private func blocked(in content: SCShareableContent) -> [SCWindow] {
        windows.rule.blocked(content.windows) { ($0.owningApplication?.bundleIdentifier ?? "", $0.title ?? "") }
    }

    private func wantedDisplay(_ content: SCShareableContent) -> SCDisplay? {
        let displays = content.displays
        switch choice {
        case .display(let id):
            return displays.first { $0.displayID == id }
        case .automatic:
            let unseen = Set(blocked(in: content).map(\.windowID))
            let all = displays.map { (id: $0.displayID, bounds: CGDisplayBounds($0.displayID)) }
            let id = frontWindow(skipping: unseen).flatMap { displayHolding($0, among: all) }
                ?? (display != 0 && all.contains { $0.id == display } ? display : CGMainDisplayID())
            return displays.first { $0.displayID == id } ?? displays.first
        }
    }

    private func frontWindow(skipping: Set<CGWindowID>) -> CGRect? {
        guard let front = NSWorkspace.shared.frontmostApplication?.processIdentifier else { return nil }
        return windows.onScreen().first { $0.pid == front && $0.layer == 0 && !skipping.contains($0.id) }?.frame
    }

    private func open(_ content: SCShareableContent) async throws {
        guard let sink, let target = wantedDisplay(content) else { throw EyesError.noDisplay }
        let mine = session
        let out = blocked(in: content)
        let filter = SCContentFilter(display: target, excludingWindows: out)
        let area = CGDisplayBounds(target.displayID)
        let size = outputSize(points: area.size, scale: CGFloat(filter.pointPixelScale), maxSide: maxSide)
        let config = SCStreamConfiguration()
        config.width = size.width
        config.height = size.height
        config.minimumFrameInterval = CMTime(value: 1, timescale: 30)
        config.queueDepth = 3
        config.showsCursor = false
        config.pixelFormat = kCVPixelFormatType_32BGRA
        config.colorSpaceName = CGColorSpace.sRGB
        let newGate = FilterGuard(leftOut: Set(out.map(\.windowID)), sink: sink)
        let reader = StreamOutput(bounds: area, gate: newGate, windows: windows) { [weak self] in
            Task { await self?.refresh() }
        }
        let new = SCStream(filter: filter, configuration: config, delegate: reader)
        try new.addStreamOutput(reader, type: .screen, sampleHandlerQueue: queue)
        do {
            try await new.startCapture()
        } catch {
            throw EyesError(captureError: error)
        }
        guard mine == session else {
            try? await new.stopCapture()
            return
        }
        stream = new
        output = reader
        gate = newGate
        display = target.displayID
        bounds = area
    }

    func closeUp(_ area: CGRect) async -> CGImage? {
        guard let gate, !gate.isHeld, let content = try? await content(), let target = content.displays.first(where: { $0.displayID == display }) else { return nil }
        let filter = SCContentFilter(display: target, excludingWindows: blocked(in: content)), config = SCStreamConfiguration()
        let size = outputSize(points: area.size, scale: CGFloat(filter.pointPixelScale), maxSide: 2000)
        config.sourceRect = area.offsetBy(dx: -bounds.minX, dy: -bounds.minY)
        (config.width, config.height) = (size.width, size.height)
        config.showsCursor = false
        config.colorSpaceName = CGColorSpace.sRGB
        return try? await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config)
    }

    private func watch() {
        appsObserver = NSWorkspace.shared.observe(\.runningApplications) { [weak self, windows] _, _ in
            windows.forgetApps()
            Task { await self?.refresh() }
        }
        frontObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: nil
        ) { [weak self] _ in Task { await self?.refresh() } }
        // Catches what neither a notice nor a new picture shows: a window on another Space or display,
        // a changed resolution, a changed mayLook answer.
        ticker = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(1))
                if Task.isCancelled { return }
                await self?.refresh()
            }
        }
    }

    private func refresh() async {
        if refreshing { again = true; return }
        refreshing = true
        defer { refreshing = false }
        repeat {
            again = false
            await update()
        } while again
    }

    private func update() async {
        let mine = session
        guard let stream, let content = try? await content(), mine == session, let target = wantedDisplay(content) else {
            if mine == session, self.stream != nil, case .display(let id) = choice, CGDisplayIsOnline(id) == 0 {
                sink?(.failed(.noDisplay))
            }
            return
        }
        if target.displayID != display || CGDisplayBounds(target.displayID) != bounds {
            // A new stream, so no picture of the old display can carry the new bounds.
            await close()
            guard mine == session else { return }
            do { try await open(content) } catch { sink?(.failed(error as? EyesError ?? .noDisplay)) }
            return
        }
        guard let gate else { return }
        let out = blocked(in: content)
        let ids = Set(out.map(\.windowID))
        let old = gate.leftOut
        guard ids != old || gate.isHeld else { return }
        if !ids.isSubset(of: old) { gate.hold() }
        do {
            if ids != old {
                try await stream.updateContentFilter(SCContentFilter(display: target, excludingWindows: out))
            }
            if mine == session { gate.applied(leftOut: ids, at: Mono.now) }
        } catch {
            // Stays held; the restart makes a fresh filter.
            if mine == session { sink?(.failed(EyesError(captureError: error))) }
        }
    }
}

/// Reads window numbers, owners, titles and frames. Titles go to `mayLook` and nowhere else.
private final class WindowScanner: @unchecked Sendable {
    struct Window {
        let id: CGWindowID
        let pid: pid_t
        let layer: Int
        let title: String
        let frame: CGRect
    }

    let rule: WindowRule
    private let lock = NSLock()
    private var bundles: [pid_t: String] = [:]

    init(rule: WindowRule) { self.rule = rule }

    func forgetApps() { lock.withLock { bundles = [:] } }

    /// Visible windows, front first.
    func onScreen() -> [Window] {
        let list = CGWindowListCopyWindowInfo(.optionOnScreenOnly, kCGNullWindowID) as? [[String: Any]] ?? []
        return list.compactMap { w in
            guard let id = w[kCGWindowNumber as String] as? CGWindowID,
                  let pid = w[kCGWindowOwnerPID as String] as? pid_t,
                  let box = w[kCGWindowBounds as String] as? NSDictionary,
                  let frame = CGRect(dictionaryRepresentation: box), !frame.isEmpty,
                  (w[kCGWindowAlpha as String] as? Double ?? 1) > 0
            else { return nil }
            return Window(id: id, pid: pid, layer: w[kCGWindowLayer as String] as? Int ?? 0,
                          title: w[kCGWindowName as String] as? String ?? "", frame: frame)
        }
    }

    func blocked(on area: CGRect) -> Set<CGWindowID> {
        Set(rule.blocked(onScreen()) { (bundle($0.pid), $0.title) }.filter { $0.frame.intersects(area) }.map(\.id))
    }

    private func bundle(_ pid: pid_t) -> String {
        if let known = lock.withLock({ bundles[pid] }) { return known }
        let found = NSRunningApplication(processIdentifier: pid)?.bundleIdentifier ?? ""
        lock.withLock { bundles[pid] = found }
        return found
    }
}

extension EyesError {
    init(captureError error: Error) {
        let e = error as NSError
        switch SCStreamError.Code(rawValue: e.code) {
        case .userDeclined: self = .noPermission
        case .userStopped: self = .stoppedByUser
        default: self = .streamStopped(code: e.code)
        }
    }
}

private final class StreamOutput: NSObject, SCStreamOutput, SCStreamDelegate, @unchecked Sendable {
    private let bounds: CGRect
    private let gate: FilterGuard
    private let windows: WindowScanner
    private let refilter: @Sendable () -> Void
    private let lock = NSLock()
    private var retired = false
    /// The newest picture, touched only by the stream's queue.
    private var last: Pixels?

    private struct Pixels {
        var data: Data, width: Int, height: Int, row: Int
        func isLike(_ o: Pixels) -> Bool { width == o.width && height == o.height && row == o.row }
    }

    init(bounds: CGRect, gate: FilterGuard, windows: WindowScanner, refilter: @escaping @Sendable () -> Void) {
        self.bounds = bounds
        self.gate = gate
        self.windows = windows
        self.refilter = refilter
    }

    func retire() { lock.withLock { retired = true } }

    private func send(_ event: FeedEvent, blocked: Set<CGWindowID> = []) {
        if lock.withLock({ retired }) { return }
        if gate.deliver(event, blocked: blocked) { refilter() }
    }

    func stream(_ stream: SCStream, didStopWithError error: Error) { send(.failed(EyesError(captureError: error))) }

    func stream(_ stream: SCStream, didOutputSampleBuffer buffer: CMSampleBuffer, of type: SCStreamOutputType) {
        guard type == .screen,
              let info = (CMSampleBufferGetSampleAttachmentsArray(buffer, createIfNecessary: false)
                  as? [[SCStreamFrameInfo: Any]])?.first,
              let raw = info[.status] as? Int, let status = SCFrameStatus(rawValue: raw)
        else { return }
        let pts = CMSampleBufferGetPresentationTimeStamp(buffer)
        guard pts.isNumeric else { return }
        let time = monoTime(presented: pts.seconds, hostNow: CMClockGetTime(CMClockGetHostTimeClock()).seconds, monoNow: Mono.now)
        switch status {
        case .idle:
            send(.idle(time: time))
        case .complete, .started:
            guard let buffer = CMSampleBufferGetImageBuffer(buffer), let pixels = copy(buffer) else { return }
            var areas = (info[.dirtyRects] as? [Any])?.compactMap { value -> CGRect? in
                if let v = value as? NSValue { return v.rectValue }
                return (value as? NSDictionary).flatMap { CGRect(dictionaryRepresentation: $0) }
            }
            if let last, last.isLike(pixels) {
                areas = PixelDiff.real(areas, old: last.data, new: pixels.data, row: pixels.row, size: (pixels.width, pixels.height))
            }
            last = pixels
            // Looked up after the capture, so a window already in the picture is in the list.
            let blocked = windows.blocked(on: bounds)
            if areas?.isEmpty == true, !gate.wantsPicture { return send(.idle(time: time), blocked: blocked) }
            guard let image = image(pixels) else { return }
            let size = CGSize(width: pixels.width, height: pixels.height)
            send(.picture(image: image, time: time, bounds: bounds, dirty: areas?.map { globalRect(pixels: $0, buffer: size, bounds: bounds) }), blocked: blocked)
        default:
            break
        }
    }

    /// A copy, so keeping a frame never holds one of the stream's few buffers.
    private func copy(_ buffer: CVPixelBuffer) -> Pixels? {
        CVPixelBufferLockBaseAddress(buffer, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(buffer, .readOnly) }
        guard let base = CVPixelBufferGetBaseAddress(buffer) else { return nil }
        let height = CVPixelBufferGetHeight(buffer), row = CVPixelBufferGetBytesPerRow(buffer)
        return Pixels(data: Data(bytes: base, count: row * height), width: CVPixelBufferGetWidth(buffer), height: height, row: row)
    }

    private func image(_ p: Pixels) -> CGImage? {
        guard let space = CGColorSpace(name: CGColorSpace.sRGB), let provider = CGDataProvider(data: p.data as CFData) else { return nil }
        let layout = CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)
        return CGImage(width: p.width, height: p.height, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: p.row, space: space,
                       bitmapInfo: layout, provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent)
    }
}
#endif
