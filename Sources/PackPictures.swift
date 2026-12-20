import CryptoKit
import SwiftUI
import UIKit

// Pack pictures come from TCGplayer and don't match each other: about 30 are photos on a white
// square with the pack small in the middle, and many old ones have a thin white rim. Before a pack
// picture is shown it gets cleaned once: the white around the outside is removed (only the white
// touching the edges, so white inside the artwork stays), a soft edge is kept, and the empty
// space is trimmed so every pack fills its spot the same way. Cleaned pictures are saved on the
// phone, so this happens only once per pack.

enum PackPictures {
    static let memory: NSCache<NSURL, UIImage> = {
        let cache = NSCache<NSURL, UIImage>()
        cache.countLimit = 150
        return cache
    }()

    private static var folder: URL {
        let dir = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0].appendingPathComponent("packart-v2")
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    private static func file(for url: URL) -> URL {
        let name = SHA256.hash(data: Data(url.absoluteString.utf8)).prefix(12).map { String(format: "%02x", $0) }.joined()
        return folder.appendingPathComponent(name + ".png")
    }

    static func cached(_ urls: [URL]) -> UIImage? {
        guard let key = urls.first else { return nil }
        return memory.object(forKey: key as NSURL)
    }

    /// The cleaned picture: from memory, from the phone, or downloaded and cleaned now
    static func load(_ urls: [URL]) async -> UIImage? {
        guard let key = urls.first else { return nil }
        if let hit = memory.object(forKey: key as NSURL) { return hit }
        let saved = file(for: key)
        if let data = try? Data(contentsOf: saved), let picture = UIImage(data: data) {
            let ready = await picture.byPreparingForDisplay() ?? picture
            memory.setObject(ready, forKey: key as NSURL)
            return ready
        }
        for url in urls {
            for attempt in 0..<2 {
                if Task.isCancelled { return nil }
                var request = URLRequest(url: url)
                request.timeoutInterval = 20
                if let (data, response) = try? await URLSession.shared.data(for: request),
                   (response as? HTTPURLResponse)?.statusCode == 200,
                   let picture = UIImage(data: data) {
                    let cleaned = await Task.detached(priority: .userInitiated) { clean(picture) }.value ?? picture
                    if let png = cleaned.pngData() { try? png.write(to: saved, options: .atomic) }
                    let ready = await cleaned.byPreparingForDisplay() ?? cleaned
                    memory.setObject(ready, forKey: key as NSURL)
                    return ready
                }
                if attempt == 0 { try? await Task.sleep(nanoseconds: 400_000_000) }
            }
        }
        return nil
    }

    /// Trims the white space around the pack, then clears the pure white left right at the edges.
    /// Matches tools/pack_clean_preview.py, which was checked on every pack picture.
    nonisolated static func clean(_ source: UIImage) -> UIImage? {
        guard let cg = source.cgImage else { return nil }
        let scale = min(1, 900 / Double(max(cg.width, cg.height)))
        let fullW = max(1, Int(Double(cg.width) * scale)), fullH = max(1, Int(Double(cg.height) * scale))
        var full = [UInt8](repeating: 0, count: fullW * fullH * 4)
        guard let space = CGColorSpace(name: CGColorSpace.sRGB) else { return nil }
        let drew = full.withUnsafeMutableBytes { buffer -> Bool in
            guard let ctx = CGContext(data: buffer.baseAddress, width: fullW, height: fullH, bitsPerComponent: 8, bytesPerRow: fullW * 4,
                                      space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
            ctx.interpolationQuality = .high
            ctx.draw(cg, in: CGRect(x: 0, y: 0, width: fullW, height: fullH))
            return true
        }
        guard drew else { return nil }

        // 1. trim whole rows and columns that are (almost) all white or see-through
        func blank(_ x: Int, _ y: Int) -> Bool {
            let o = (y * fullW + x) * 4
            return full[o + 3] < 20 || min(full[o], full[o + 1], full[o + 2]) >= 235
        }
        let line = 0.97
        func columnBlank(_ x: Int) -> Bool { Double((0..<fullH).filter { blank(x, $0) }.count) >= line * Double(fullH) }
        func rowBlank(_ y: Int) -> Bool { Double((0..<fullW).filter { blank($0, y) }.count) >= line * Double(fullW) }
        var left = 0, right = fullW - 1, top = 0, bottom = fullH - 1
        while left < right && columnBlank(left) { left += 1 }
        while right > left && columnBlank(right) { right -= 1 }
        while top < bottom && rowBlank(top) { top += 1 }
        while bottom > top && rowBlank(bottom) { bottom -= 1 }

        let w = right - left + 1, h = bottom - top + 1
        var px = [UInt8](repeating: 0, count: w * h * 4)
        for y in 0..<h {
            let from = ((top + y) * fullW + left) * 4
            px.replaceSubrange((y * w * 4)..<((y + 1) * w * 4), with: full[from..<(from + w * 4)])
        }

        // 2. clear pure white touching the edge, only inside a thin band, with a soft fringe
        let hard = 12, soft = 40
        let band = max(2, Int(Double(min(w, h)) * 0.03))
        func distance(_ i: Int) -> Int {
            let o = i * 4
            if px[o + 3] < 20 { return 0 }
            return 255 - Int(min(px[o], px[o + 1], px[o + 2]))
        }
        func inBand(_ x: Int, _ y: Int) -> Bool { x < band || y < band || x >= w - band || y >= h - band }
        var gone = [Bool](repeating: false, count: w * h)
        var queue: [Int] = []
        func seed(_ i: Int) {
            if !gone[i] && distance(i) <= hard { gone[i] = true; queue.append(i) }
        }
        for x in 0..<w { seed(x); seed((h - 1) * w + x) }
        for y in 0..<h { seed(y * w); seed(y * w + w - 1) }
        var head = 0
        while head < queue.count {
            let i = queue[head]
            head += 1
            let x = i % w, y = i / w
            for (nx, ny) in [(x - 1, y), (x + 1, y), (x, y - 1), (x, y + 1)] where nx >= 0 && ny >= 0 && nx < w && ny < h {
                let n = ny * w + nx
                if !gone[n] && inBand(nx, ny) && distance(n) <= hard {
                    gone[n] = true
                    queue.append(n)
                }
            }
        }
        for i in queue {
            let o = i * 4
            px[o] = 0; px[o + 1] = 0; px[o + 2] = 0; px[o + 3] = 0
        }
        for i in queue {
            let x = i % w, y = i / w
            for (nx, ny) in [(x - 1, y), (x + 1, y), (x, y - 1), (x, y + 1)] where nx >= 0 && ny >= 0 && nx < w && ny < h {
                let n = ny * w + nx
                if gone[n] { continue }
                let d = distance(n)
                if d < soft {
                    // colours are premultiplied, so all four channels fade together
                    let keep = max(0, Double(d - hard) / Double(soft - hard))
                    let o = n * 4
                    for c in 0..<4 { px[o + c] = UInt8(Double(px[o + c]) * keep) }
                }
            }
        }

        // 3. crop to what's left
        var minX = w, minY = h, maxX = -1, maxY = -1
        for y in 0..<h {
            for x in 0..<w where px[(y * w + x) * 4 + 3] > 24 {
                if x < minX { minX = x }
                if x > maxX { maxX = x }
                if y < minY { minY = y }
                if y > maxY { maxY = y }
            }
        }
        guard maxX > minX, maxY > minY else { return nil }
        // something went wrong if almost nothing is left
        if Double((maxX - minX) * (maxY - minY)) < Double(fullW * fullH) * 0.08 { return nil }
        guard let provider = CGDataProvider(data: Data(px) as CFData),
              let image = CGImage(width: w, height: h, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: w * 4, space: space,
                                  bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
                                  provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent),
              let cropped = image.cropping(to: CGRect(x: minX, y: minY, width: maxX - minX + 1, height: maxY - minY + 1)) else { return nil }
        return UIImage(cgImage: cropped)
    }
}

/// A pack (or sealed product) picture, cleaned and trimmed
struct PackImage<Placeholder: View>: View {
    let urls: [URL]
    @ViewBuilder var placeholder: () -> Placeholder
    @State private var image: UIImage?

    init(urls: [URL], @ViewBuilder placeholder: @escaping () -> Placeholder) {
        self.urls = urls
        self.placeholder = placeholder
        _image = State(initialValue: PackPictures.cached(urls))
    }

    var body: some View {
        Group {
            if let image {
                Image(uiImage: image).resizable().interpolation(.high).scaledToFit()
            } else {
                placeholder()
            }
        }
        .task(id: urls) {
            if image == nil { image = await PackPictures.load(urls) }
        }
    }
}

extension PackImage where Placeholder == ProgressView<EmptyView, EmptyView> {
    init(urls: [URL]) {
        self.init(urls: urls) { ProgressView() }
    }
}
