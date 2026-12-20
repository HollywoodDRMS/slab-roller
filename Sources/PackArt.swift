import CryptoKit
import SwiftUI
import UIKit

// Pack pictures come from TCGplayer and don't match each other: about 30 are photos on a white
// square with the pack small in the middle, and many old ones have a thin white rim. Before a pack
// picture is shown it gets cleaned once: the white around the outside is removed (only the white
// touching the edges, so white inside the artwork stays), a soft edge is kept, and the empty
// space is trimmed so every pack fills its spot the same way. Cleaned pictures are saved on the
// phone, so this happens only once per pack.

enum PackArt {
    static let memory: NSCache<NSURL, UIImage> = {
        let cache = NSCache<NSURL, UIImage>()
        cache.countLimit = 150
        return cache
    }()

    private static var folder: URL {
        let dir = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0].appendingPathComponent("packart-v1")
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

    /// Removes the light background touching the edges and trims the empty space around the pack
    static func clean(_ source: UIImage) -> UIImage? {
        guard let cg = source.cgImage else { return nil }
        let scale = min(1, 900 / Double(max(cg.width, cg.height)))
        let w = max(1, Int(Double(cg.width) * scale)), h = max(1, Int(Double(cg.height) * scale))
        var px = [UInt8](repeating: 0, count: w * h * 4)
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let ctx = CGContext(data: &px, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: space,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        ctx.interpolationQuality = .high
        ctx.draw(cg, in: CGRect(x: 0, y: 0, width: w, height: h))

        // what's around the edge?
        var border: [Int] = []
        for x in 0..<w { border.append(x); border.append((h - 1) * w + x) }
        for y in 0..<h { border.append(y * w); border.append(y * w + w - 1) }
        let lightBorder = border.filter { i in
            let o = i * 4
            return px[o + 3] < 20 || (px[o] > 215 && px[o + 1] > 215 && px[o + 2] > 215)
        }
        // only clean when most of the edge is white or see-through (packs printed to the edge stay as they are)
        let hasBackground = Double(lightBorder.count) / Double(border.count) > 0.6

        func distance(_ i: Int) -> Int {
            let o = i * 4
            if px[o + 3] < 20 { return 0 }
            // how far from white
            return 255 - Int(min(px[o], px[o + 1], px[o + 2]))
        }

        if hasBackground {
            let hard = 26, soft = 60
            var gone = [Bool](repeating: false, count: w * h)
            var queue = lightBorder.filter { distance($0) <= hard }
            for i in queue { gone[i] = true }
            var head = 0
            while head < queue.count {
                let i = queue[head]
                head += 1
                let x = i % w, y = i / w
                for n in [x > 0 ? i - 1 : -1, x < w - 1 ? i + 1 : -1, y > 0 ? i - w : -1, y < h - 1 ? i + w : -1] where n >= 0 && !gone[n] {
                    if distance(n) <= hard {
                        gone[n] = true
                        queue.append(n)
                    }
                }
            }
            // clear the background, and fade the light fringe right next to it
            for i in 0..<(w * h) {
                let o = i * 4
                if gone[i] {
                    px[o] = 0; px[o + 1] = 0; px[o + 2] = 0; px[o + 3] = 0
                    continue
                }
                let x = i % w, y = i / w
                let nearGone = (x > 0 && gone[i - 1]) || (x < w - 1 && gone[i + 1]) || (y > 0 && gone[i - w]) || (y < h - 1 && gone[i + w])
                let d = distance(i)
                if nearGone && d < soft {
                    let keep = Double(d - hard) / Double(soft - hard)
                    let a = max(0, min(1, keep))
                    px[o] = UInt8(Double(px[o]) * a)
                    px[o + 1] = UInt8(Double(px[o + 1]) * a)
                    px[o + 2] = UInt8(Double(px[o + 2]) * a)
                    px[o + 3] = UInt8(Double(px[o + 3]) * a)
                }
            }
        }

        // trim to what's left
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
        if Double((maxX - minX) * (maxY - minY)) < Double(w * h) * 0.08 { return nil }
        guard let full = ctx.makeImage(),
              let cropped = full.cropping(to: CGRect(x: minX, y: minY, width: maxX - minX + 1, height: maxY - minY + 1)) else { return nil }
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
        _image = State(initialValue: PackArt.cached(urls))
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
            if image == nil { image = await PackArt.load(urls) }
        }
    }
}

extension PackImage where Placeholder == ProgressView<EmptyView, EmptyView> {
    init(urls: [URL]) {
        self.init(urls: urls) { ProgressView() }
    }
}
