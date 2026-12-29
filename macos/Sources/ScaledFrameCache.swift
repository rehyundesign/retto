import AppKit
import ObjectiveC

/// 스킨 프레임을 화면 픽셀 크기로 한 번만 줄여 두고 다시 씀. 캐릭터 그림자도 그때 같이 합쳐 둠.
///
/// 예전에는 그릴 때마다 448x640 원본을 고품질(Lanczos)로 줄이고 그림자 흐림을 새로 계산했음.
/// 1초에 20~25번 그리는 스킨(잔느, 하츄핑핑, 아무, 크리스마스)은 이 두 계산만으로 CPU 를 40% 넘게 씀(2026-12-16).
///
/// 줄인 프레임은 파일 이름으로 따로 보관함. 스킨마다 원본 캐시가 40~50장이라 한 바퀴를 다 못 담는데,
/// 줄인 프레임은 원본의 4분의 1 크기라 같은 메모리로 한 바퀴를 담을 수 있음. 캐시에 있으면 원본을 읽지 않음.
enum ScaledFrameCache {
    /// 캐릭터 그림자. PetView 가 캐릭터를 그리는 동안만 넣어 둠. 값은 포인트 단위.
    struct Shadow: Equatable {
        let blur: CGFloat
        let offsetY: CGFloat
        let alpha: CGFloat
    }
    static var characterShadow: Shadow?
    /// 이번 그리기에서 프레임을 찍은 영역의 합. PetView 가 다음에 다시 그릴 범위를 정할 때 씀.
    static var drawnBounds: NSRect = .null

    /// 줄인 프레임 보관 한도. 투명한 테두리를 잘라 저장해서 효과 레이어는 대부분 원래 크기보다 훨씬 작음.
    static let byteLimit = 96 * 1024 * 1024
    /// 한 동작의 프레임을 순서대로 반복해서 그리기 때문에, 오래된 것부터 버리면 한도를 넘는 순간
    /// 매번 버린 프레임을 다시 찾게 되어 캐시가 하나도 맞지 않음. 그래서 한 장씩 버리지 않고 동작(폴더) 단위로 다룸.
    /// 한도가 차면 가장 오래 안 쓴 다른 동작을 통째로 버리고, 지금 그리는 동작만으로 한도가 차면 더 넣지 않음.
    /// 한 화면에 폴더 두세 개를 겹쳐 그리는 스킨(잔느, 피치, 천사 시선)이 서로를 버리지 않게, 방금 그린 폴더는 남김.
    private static var named: [String: Frame] = [:]
    private static var groups: [String: Group] = [:]
    private static var clock: UInt64 = 0
    private struct Group { var keys: [String] = []; var bytes = 0; var usedAt: UInt64 = 0 }

    /// 이만큼의 그리기 안에 쓴 폴더는 지금 화면에 있는 것으로 봄. 한 화면에 많아야 네 번 그림.
    private static let recentDraws: UInt64 = 16

    private static func groupName(_ name: String) -> String {
        name.lastIndex(of: "/").map { String(name[..<$0]) } ?? name
    }

    private static func store(_ frame: Frame, key: String, group: String) {
        while namedBytes + frame.bytes > byteLimit,
              let oldest = groups.filter({ $0.key != group && $0.value.usedAt + recentDraws < clock }).min(by: { $0.value.usedAt < $1.value.usedAt }) {
            for stale in oldest.value.keys { named.removeValue(forKey: stale) }
            namedBytes -= oldest.value.bytes
            groups.removeValue(forKey: oldest.key)
        }
        guard namedBytes + frame.bytes <= byteLimit else { return }
        named[key] = frame
        namedBytes += frame.bytes
        groups[group, default: Group()].keys.append(key)
        groups[group, default: Group()].bytes += frame.bytes
        groups[group, default: Group()].usedAt = clock
    }
    /// 시험용. 보관한 양과 원본을 다시 줄인 횟수.
    static var retainedBytes: Int { namedBytes }
    private(set) static var renderCount = 0
    private static var namedBytes = 0

    /// 스킨을 바꿀 때 이전 스킨의 줄인 프레임을 비움.
    static func removeAll() { named.removeAll(); groups.removeAll(); namedBytes = 0 }

    /// 줄인 프레임. 투명한 테두리를 잘라 낸 그림과, 잘라 낸 위치(패딩 포함 비트맵 기준 픽셀).
    private final class Frame {
        let image: NSImage?
        let x: Int, y: Int, width: Int, height: Int
        var bytes: Int { width * height * 4 }
        init(image: NSImage?, x: Int, y: Int, width: Int, height: Int) {
            self.image = image; self.x = x; self.y = y; self.width = width; self.height = height
        }
    }

    private struct Geometry {
        let scaleX: CGFloat, scaleY: CGFloat
        let pixelWidth: Int, pixelHeight: Int
        let pad: Int, blurPx: CGFloat, offsetPx: CGFloat, alpha: CGFloat
        var key: String { "\(pixelWidth)x\(pixelHeight)|\(pad),\(blurPx),\(offsetPx),\(alpha)" }
    }

    private static func geometry(for rect: NSRect, in cg: CGContext, shadow: Shadow?) -> Geometry? {
        guard rect.width > 0, rect.height > 0 else { return nil }
        let t = cg.userSpaceToDeviceSpaceTransform
        // 회전이나 기울임이 있으면 픽셀 크기를 정할 수 없어 예전 방식으로 그림.
        guard abs(t.b) < 0.0001, abs(t.c) < 0.0001, abs(t.a) > 0.0001, abs(t.d) > 0.0001 else { return nil }
        let scaleX = abs(t.a), scaleY = abs(t.d)
        let pixelWidth = Int((rect.width * scaleX).rounded()), pixelHeight = Int((rect.height * scaleY).rounded())
        guard pixelWidth > 0, pixelHeight > 0, pixelWidth <= 4096, pixelHeight <= 4096 else { return nil }
        let blurPx = (shadow?.blur ?? 0) * scaleY, offsetPx = (shadow?.offsetY ?? 0) * scaleY
        let pad = shadow == nil ? 0 : Int((blurPx * 2 + abs(offsetPx)).rounded(.up)) + 1
        return Geometry(scaleX: scaleX, scaleY: scaleY, pixelWidth: pixelWidth, pixelHeight: pixelHeight,
                        pad: pad, blurPx: blurPx, offsetPx: offsetPx, alpha: shadow?.alpha ?? 0)
    }

    /// 파일 이름으로 줄인 프레임을 찾아 그림. 없을 때만 `load` 로 원본을 읽음. 원본이 없으면 false.
    @discardableResult
    static func draw(named name: String, in rect: NSRect, from source: NSRect = .zero, load: () -> NSImage?) -> Bool {
        let shadow = characterShadow
        guard let context = NSGraphicsContext.current else { return false }
        guard let g = geometry(for: rect, in: context.cgContext, shadow: shadow) else {
            guard let image = load() else { return false }
            drawDirect(image, in: rect, from: source, shadow: shadow)
            return true
        }
        let key = "\(name)|\(source.minX),\(source.minY),\(source.width),\(source.height)|\(g.key)"
        let group = groupName(name)
        clock &+= 1
        // 보관하지 못한 프레임을 그릴 때도 폴더는 화면에 있는 것이므로 매번 적음.
        groups[group]?.usedAt = clock
        if let frame = named[key] {
            blit(frame, in: rect, geometry: g, context: context.cgContext)
            return true
        }
        guard let image = load() else { return false }
        guard let frame = render(image, from: source == .zero ? NSRect(origin: .zero, size: image.size) : source, geometry: g) else {
            drawDirect(image, in: rect, from: source, shadow: shadow)
            return true
        }
        renderCount += 1
        store(frame, key: key, group: group)
        blit(frame, in: rect, geometry: g, context: context.cgContext)
        return true
    }

    /// 앱이 켜져 있는 동안 계속 들고 있는 원본(스프라이트 시트)용. 줄인 칸을 원본 객체에 붙여 둠.
    /// 원본이 사라지면 줄인 칸도 같이 사라지고, 같은 주소에 새 이미지가 생겨도 엉뚱한 그림을 꺼내지 않음.
    static func draw(_ image: NSImage, in rect: NSRect, from source: NSRect = .zero) {
        let shadow = characterShadow
        guard let context = NSGraphicsContext.current else { return }
        guard let g = geometry(for: rect, in: context.cgContext, shadow: shadow) else {
            drawDirect(image, in: rect, from: source, shadow: shadow)
            return
        }
        let sourceRect = source == .zero ? NSRect(origin: .zero, size: image.size) : source
        let key = "\(sourceRect.minX),\(sourceRect.minY),\(sourceRect.width),\(sourceRect.height)|\(g.key)"
        let store: Store
        if let existing = objc_getAssociatedObject(image, &storeKey) as? Store { store = existing }
        else { store = Store(); objc_setAssociatedObject(image, &storeKey, store, .OBJC_ASSOCIATION_RETAIN_NONATOMIC) }
        if let scaled = store.entries[key] {
            blit(scaled, in: rect, geometry: g, context: context.cgContext)
            return
        }
        guard let scaled = render(image, from: sourceRect, geometry: g) else {
            drawDirect(image, in: rect, from: source, shadow: shadow)
            return
        }
        store.entries[key] = scaled
        store.order.append(key)
        if store.order.count > entriesPerImage { store.entries.removeValue(forKey: store.order.removeFirst()) }
        blit(scaled, in: rect, geometry: g, context: context.cgContext)
    }

    private final class Store {
        var entries: [String: Frame] = [:]
        var order: [String] = []
    }
    private static var storeKey: UInt8 = 0
    /// 스프라이트 시트 하나에 붙는 줄인 칸 수 상한.
    private static let entriesPerImage = 256

    /// 기기 픽셀 경계에 맞춰 1:1 로 찍음. 어긋나면 한 번 더 보간되어 흐려짐.
    private static func blit(_ frame: Frame, in rect: NSRect, geometry g: Geometry, context cg: CGContext) {
        guard let image = frame.image else { return }   // 완전히 투명한 프레임
        let padX = CGFloat(g.pad) / g.scaleX, padY = CGFloat(g.pad) / g.scaleY
        let corner = cg.convertToDeviceSpace(CGPoint(x: rect.minX - padX, y: rect.minY - padY))
        let origin = cg.convertToUserSpace(CGPoint(x: corner.x.rounded(), y: corner.y.rounded()))
        let target = NSRect(x: origin.x + CGFloat(frame.x) / g.scaleX, y: origin.y + CGFloat(frame.y) / g.scaleY,
                            width: CGFloat(frame.width) / g.scaleX, height: CGFloat(frame.height) / g.scaleY)
        drawnBounds = drawnBounds.union(target)
        NSGraphicsContext.saveGraphicsState()
        NSShadow().set()
        image.draw(in: target, from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: false,
                   hints: [.interpolation: NSImageInterpolation.none])
        NSGraphicsContext.restoreGraphicsState()
    }

    private static func render(_ image: NSImage, from sourceRect: NSRect, geometry g: Geometry) -> Frame? {
        let width = g.pixelWidth + g.pad * 2, height = g.pixelHeight + g.pad * 2
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let bitmap = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                     space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        bitmap.interpolationQuality = .high
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: bitmap, flipped: false)
        if g.alpha > 0 {
            // 비트맵의 기본 좌표는 픽셀이라 그림자 값도 픽셀로 넣음.
            bitmap.setShadow(offset: CGSize(width: 0, height: g.offsetPx), blur: g.blurPx,
                             color: NSColor.black.withAlphaComponent(g.alpha).cgColor)
        }
        image.draw(in: NSRect(x: g.pad, y: g.pad, width: g.pixelWidth, height: g.pixelHeight), from: sourceRect,
                   operation: .sourceOver, fraction: 1, respectFlipped: false,
                   hints: [.interpolation: NSImageInterpolation.high])
        NSGraphicsContext.restoreGraphicsState()
        // 투명한 테두리를 잘라 냄. 효과 레이어는 반짝이 몇 개만 있는 경우가 많아 메모리와 합성 비용이 크게 줄어듦.
        guard let data = bitmap.data?.assumingMemoryBound(to: UInt8.self) else { return nil }
        let rowBytes = bitmap.bytesPerRow
        var minX = width, maxX = -1, minRow = height, maxRow = -1
        for row in 0..<height {
            let line = data + row * rowBytes
            var x = 0
            while x < width {
                if line[x * 4 + 3] != 0 {
                    if x < minX { minX = x }
                    if x > maxX { maxX = x }
                    if row < minRow { minRow = row }
                    if row > maxRow { maxRow = row }
                }
                x += 1
            }
        }
        guard maxX >= minX, maxRow >= minRow else { return Frame(image: nil, x: 0, y: 0, width: 0, height: 0) }
        // 비트맵 메모리의 첫 줄이 그림의 맨 위. 그리는 좌표는 아래에서 위로 올라감.
        let cropWidth = maxX - minX + 1, cropHeight = maxRow - minRow + 1
        // 남길 부분만 새 메모리로 옮김. `cropping(to:)` 은 원본 비트맵 전체를 계속 붙잡아, 한도 계산보다 메모리를 더 썼음(2026-12-28).
        guard let full = bitmap.makeImage()?.cropping(to: CGRect(x: minX, y: minRow, width: cropWidth, height: cropHeight)),
              let tight = CGContext(data: nil, width: cropWidth, height: cropHeight, bitsPerComponent: 8, bytesPerRow: cropWidth * 4,
                                    space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        tight.interpolationQuality = .none
        tight.draw(full, in: CGRect(x: 0, y: 0, width: cropWidth, height: cropHeight))
        guard let cropped = tight.makeImage() else { return nil }
        return Frame(image: NSImage(cgImage: cropped, size: NSSize(width: cropWidth, height: cropHeight)),
                     x: minX, y: height - maxRow - 1, width: cropWidth, height: cropHeight)
    }

    private static func drawDirect(_ image: NSImage, in rect: NSRect, from source: NSRect, shadow: Shadow?) {
        let spread = shadow.map { $0.blur * 2 + abs($0.offsetY) } ?? 0
        drawnBounds = drawnBounds.union(rect.insetBy(dx: -spread, dy: -spread))
        NSGraphicsContext.saveGraphicsState()
        if let shadow {
            let ns = NSShadow()
            ns.shadowColor = NSColor.black.withAlphaComponent(shadow.alpha)
            ns.shadowBlurRadius = shadow.blur
            ns.shadowOffset = NSSize(width: 0, height: shadow.offsetY)
            ns.set()
        }
        image.draw(in: rect, from: source, operation: .sourceOver, fraction: 1, respectFlipped: false,
                   hints: [.interpolation: NSImageInterpolation.high])
        NSGraphicsContext.restoreGraphicsState()
    }
}
