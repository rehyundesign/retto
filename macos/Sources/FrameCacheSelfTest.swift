import AppKit
import Darwin

func runFrameCacheSelfTest() -> Int32 {
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    do {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 4, pixelsHigh: 4,
            bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
            colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        for y in 0..<4 { for x in 0..<4 {
            let offset = y * bitmap.bytesPerRow + x * 4
            bitmap.bitmapData![offset] = UInt8(x * 85)
            bitmap.bitmapData![offset + 1] = UInt8(y * 85)
            bitmap.bitmapData![offset + 2] = 128
            bitmap.bitmapData![offset + 3] = x == 0 ? 0 : 255
        } }
        let data = bitmap.representation(using: .png, properties: [:])!
        let urls = (0..<3).map { directory.appendingPathComponent("\($0).png") }
        for url in urls { try data.write(to: url) }
        let cache = DecodedFrameCache(byteLimit: 4096)
        guard let a = cache.image(at: urls[0]), a.size == NSSize(width: 4, height: 4),
              cache.image(at: urls[0]) === a, cache.decodeCount == 1 else { return 1 }
        _ = cache.image(at: urls[1]); _ = cache.image(at: urls[0])
        guard cache.decodeCount == 2, cache.retainedBytes <= cache.byteLimit else { return 1 }
        let small = DecodedFrameCache(byteLimit: 128)
        _ = small.image(at: urls[0]); _ = small.image(at: urls[1]); _ = small.image(at: urls[0])
        guard small.decodeCount == 3, small.retainedBytes <= small.byteLimit,
              cache.image(at: directory.appendingPathComponent("missing.png")) == nil else { return 1 }
        cache.removeAllObjects()
        guard cache.retainedBytes == 0 else { return 1 }
        let tiny = DecodedFrameCache(byteLimit: 1)
        guard tiny.image(at: urls[0]) != nil, tiny.retainedBytes == 0 else { return 1 }
        // Exercise real lossless compression, decompression and every sample in one complete cycle.
        let real = DecodedFrameCache(byteLimit: 48 * 1024 * 1024)
        for cycle in 0..<2 {
            for index in 0..<64 {
                let url = AngelSkin.root.appendingPathComponent(String(format: "running/%03d.png", index))
                guard let image = real.image(at: url), let original = NSImage(contentsOf: url) else { return 1 }
                func pixels(_ image: NSImage) -> Data {
                    let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 544, pixelsHigh: 544,
                        bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                        colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
                    NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
                    image.draw(in: NSRect(x: 0, y: 0, width: 544, height: 544))
                    NSGraphicsContext.restoreGraphicsState()
                    return Data(bytes: bitmap.bitmapData!, count: bitmap.bytesPerRow * bitmap.pixelsHigh)
                }
                guard autoreleasepool(invoking: { pixels(image) == pixels(original) }),
                      real.retainedBytes <= real.byteLimit else { return 1 }
            }
            guard real.decodeCount == 64 else { print("Repeated PNG decode", cycle, real.decodeCount); return 1 }
        }
        guard AngelSkin.displaySample(row: 11, time: 0.01, alternateIdle: false, flight: false)
                == AngelSkin.displaySample(row: 11, time: 0.06, alternateIdle: false, flight: false),
              AngelSkin.displaySample(row: 7, time: 0.01, alternateIdle: false, flight: false)
                != AngelSkin.displaySample(row: 7, time: 0.06, alternateIdle: false, flight: false) else { return 1 }
        // 줄인 프레임: 동작을 오가도 같은 그림을 다시 줄이지 않고, 한도를 넘기지 않음.
        let canvas = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 400, pixelsHigh: 500,
            bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
            colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        NSGraphicsContext.saveGraphicsState(); defer { NSGraphicsContext.restoreGraphicsState() }
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: canvas)
        ScaledFrameCache.removeAll()
        let rendered = ScaledFrameCache.renderCount
        func play(_ rows: [Int], width: CGFloat) -> Bool {
            for row in rows { for index in 0..<64 {
                guard autoreleasepool(invoking: { AngelSkin.draw(row: row, time: Double(index) * 0.1,
                    in: NSRect(x: 0, y: 0, width: width, height: width * 640 / 448)) }),
                      ScaledFrameCache.retainedBytes <= ScaledFrameCache.byteLimit else { return false }
            } }
            return true
        }
        guard play([0, 7], width: 294) else { return 1 }
        let first = ScaledFrameCache.renderCount
        guard first > rendered, play([0, 7], width: 294), ScaledFrameCache.renderCount == first else {
            print("Scaled frames rendered again", rendered, first, ScaledFrameCache.renderCount); return 1
        }
        // 일곱 동작을 다 돌아 한도를 넘겨도, 방금 그린 동작은 남아 있어야 함.
        guard play([0, 3, 4, 5, 6, 7, 11], width: 336) else { return 1 }
        let filled = ScaledFrameCache.renderCount
        guard play([11], width: 336), ScaledFrameCache.renderCount == filled else { print("Current motion evicted"); return 1 }
        // 한 화면에 폴더 두 개를 겹쳐 그려도 서로를 버리지 않아야 함. 한도를 넘는 양으로 번갈아 그림.
        let sheet = NSImage(contentsOf: AngelSkin.root.appendingPathComponent("running/000.png"))
        func alternate() -> Bool {
            for index in 0..<48 { for folder in ["pair-a", "pair-b"] {
                guard autoreleasepool(invoking: { ScaledFrameCache.draw(named: "\(folder)/\(index)",
                    in: NSRect(x: 0, y: 0, width: 640, height: 640)) { sheet } }),
                      ScaledFrameCache.retainedBytes <= ScaledFrameCache.byteLimit else { return false }
            } }
            return true
        }
        ScaledFrameCache.removeAll()
        guard alternate() else { return 1 }
        let paired = ScaledFrameCache.renderCount
        guard alternate(), ScaledFrameCache.renderCount - paired < 48 else {
            print("Overlapping layers evict each other", ScaledFrameCache.renderCount - paired); return 1
        }
        ScaledFrameCache.removeAll()
        guard ScaledFrameCache.retainedBytes == 0 else { return 1 }
        guard checkRibbonLayer() else { return 1 }
        print("PASS decoded cache: cache hit identity, actual pixel cost, LRU eviction, missing image, oversized image, purge")
        return 0
    } catch { print(error); return 1 }
}

/// 보관한 말풍선 그림이 직접 그린 것과 같은지, 캐릭터만 움직일 때 다시 그리지 않는지 봄.
private func checkRibbonLayer() -> Bool {
    let layout = petLayout(scale: 1)
    let view = RettoView(frame: NSRect(origin: .zero, size: layout.windowSize), spriteSheet: NSImage(size: NSSize(width: 1792, height: 3840)),
                         skin: .angelWings, onOpenClaude: { _, _ in }, onOpenAttention: { _ in })
    func show(_ message: String) {
        let json = "{\"state\":\"waving\",\"sessionId\":\"ribbon\",\"lastAssistantMessage\":\"\(message)\"}"
        guard let payload = try? JSONDecoder().decode(StatePayload.self, from: Data(json.utf8)) else { return }
        view.apply(payload, state: .waving, sessionCount: 2, attentionCount: 2, isPinned: false)
        view.settleAnimations(); view.setAngelTimeForPreview(0.9)
    }
    // 창에 실제로 그려진 픽셀끼리 비교함. 맨 비트맵끼리 비교하면 그림자가 양쪽 다 작아져 차이를 못 잡음.
    typealias Capture = @convention(c) (CGRect, UInt32, UInt32, UInt32) -> Unmanaged<CGImage>?
    guard let symbol = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "CGWindowListCreateImage") else { return true }
    let capture = unsafeBitCast(symbol, to: Capture.self)
    _ = NSApplication.shared
    let window = NSWindow(contentRect: NSRect(origin: NSPoint(x: 40, y: 40), size: layout.windowSize), styleMask: .borderless, backing: .buffered, defer: false)
    window.isOpaque = false; window.backgroundColor = .clear; window.hasShadow = false; window.ignoresMouseEvents = true
    window.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopWindow)) - 1)   // 화면에 번쩍이지 않게 배경 뒤에 둠
    window.isReleasedWhenClosed = false; window.contentView = view
    window.orderFrontRegardless(); defer { window.close() }
    func render() -> [UInt8] {
        view.display(); CATransaction.flush(); RunLoop.main.run(until: Date().addingTimeInterval(0.25))
        guard let image = capture(.null, 8, UInt32(window.windowNumber), 1)?.takeRetainedValue(),
              let cg = CGContext(data: nil, width: image.width, height: image.height, bitsPerComponent: 8, bytesPerRow: image.width * 4,
                                 space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return [] }
        cg.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        return Array(UnsafeBufferPointer(start: cg.data!.assumingMemoryBound(to: UInt8.self), count: image.width * 4 * image.height))
    }
    /// 눈에 띄게(8 넘게) 다른 값의 비율. 곡선 테두리는 그리는 엔진이 달라 0.03% 안팎이 조금씩 다름(2026-12-24 실측, 눈으로 구분 안 됨).
    func distance(_ a: [UInt8], _ b: [UInt8]) -> Double {
        guard a.count == b.count, !a.isEmpty else { return 1 }
        return Double(zip(a, b).reduce(0) { $0 + (abs(Int($1.0) - Int($1.1)) > 8 ? 1 : 0) }) / Double(a.count)
    }
    view.ribbonCaching = false; show("첫 번째 말"); let direct = render()
    guard !direct.isEmpty, direct.contains(where: { $0 != 0 }) else { print("SKIP ribbon layer: 창을 찍을 수 없음"); return true }
    view.ribbonCaching = true; view.needsDisplay = true
    let fresh = render(), drawn = view.ribbonDrawCount
    view.setNeedsDisplay(view.bounds); view.displayIfNeeded()
    let far = distance(direct, fresh)
    guard far < 0.0005, drawn >= 1, view.ribbonDrawCount == drawn else {
        // 어디가 다른지 볼 수 있게 두 그림을 남김.
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("retto-ribbon-diff")
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        for (name, pixels) in [("direct", direct), ("kept", fresh)] { try? Data(pixels).write(to: folder.appendingPathComponent(name + ".rgba")) }
        print("Ribbon layer differs", far, drawn, view.ribbonDrawCount, layout.windowSize, window.backingScaleFactor, folder.path); return false
    }
    show("다른 말로 바뀜"); let changed = render()
    guard view.ribbonDrawCount > drawn, distance(direct, changed) > 0.0005 else { print("Ribbon layer went stale"); return false }
    print("PASS ribbon layer: 창 픽셀 차이 비율 \(far), 배율 \(window.backingScaleFactor)")
    return true
}

/// Same drawing workload in the baseline and optimized binaries; no account data or live UI.
func benchmarkAngelFrames() -> Int32 {
    let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 544, pixelsHigh: 544,
        bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
        colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    let context = NSGraphicsContext(bitmapImageRep: bitmap)!
    NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = context
    defer { NSGraphicsContext.restoreGraphicsState() }
    let start = ProcessInfo.processInfo.systemUptime, cpu = clock()
    for i in 0..<512 {
        autoreleasepool {
            context.cgContext.clear(CGRect(x: 0, y: 0, width: 544, height: 544))
            _ = AngelSkin.draw(row: 7, time: Double(i % 64) * 0.05,
                in: NSRect(x: 0, y: 0, width: 448, height: 640))
        }
    }
    print("{\"frames\":512,\"seconds\":\(ProcessInfo.processInfo.systemUptime-start),\"cpuSeconds\":\(Double(clock()-cpu)/Double(CLOCKS_PER_SEC))}")
    return 0
}
