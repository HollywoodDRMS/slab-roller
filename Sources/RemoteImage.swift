import SwiftUI
import UIKit

/// Keeps pictures in memory while the app runs (the disk cache is URLCache)
enum PictureCache {
    static let memory: NSCache<NSURL, UIImage> = {
        let cache = NSCache<NSURL, UIImage>()
        cache.countLimit = 400
        return cache
    }()

    /// Downloads a picture ahead of time (first link that works) so it's ready when needed
    static func prefetch(_ urls: [URL]) {
        Task {
            for url in urls {
                if memory.object(forKey: url as NSURL) != nil { return }
                var request = URLRequest(url: url)
                request.timeoutInterval = 20
                if let (data, response) = try? await URLSession.shared.data(for: request),
                   (response as? HTTPURLResponse)?.statusCode == 200,
                   let picture = UIImage(data: data) {
                    // decode it now, off the main thread, so showing it later doesn't stutter
                    let ready = await picture.byPreparingForDisplay() ?? picture
                    memory.setObject(ready, forKey: url as NSURL)
                    return
                }
            }
        }
    }
}

/// Loads a card picture, trying each link in order, with a retry for each.
/// Unlike AsyncImage, it starts again when a scrolled-away card comes back,
/// so pictures in grids don't get stuck blank.
struct RemoteImage<Placeholder: View>: View {
    let urls: [URL]
    @ViewBuilder var placeholder: () -> Placeholder
    @State private var image: UIImage?

    init(urls: [URL], @ViewBuilder placeholder: @escaping () -> Placeholder) {
        self.urls = urls
        self.placeholder = placeholder
        var cached: UIImage?
        for url in urls {
            if let hit = PictureCache.memory.object(forKey: url as NSURL) {
                cached = hit
                break
            }
        }
        _image = State(initialValue: cached)
    }

    var body: some View {
        Group {
            if let image {
                Image(uiImage: image).resizable().scaledToFit()
            } else {
                placeholder()
            }
        }
        .task(id: urls) { await load() }
    }

    private func load() async {
        if let first = urls.first(where: { PictureCache.memory.object(forKey: $0 as NSURL) != nil }),
           let cached = PictureCache.memory.object(forKey: first as NSURL) {
            image = cached
            return
        }
        for url in urls {
            // pictures that ship inside the app (our grail cards)
            if url.isFileURL {
                if let picture = UIImage(contentsOfFile: url.path) {
                    PictureCache.memory.setObject(picture, forKey: url as NSURL)
                    image = picture
                    return
                }
                continue
            }
            for attempt in 0..<2 {
                if Task.isCancelled { return }
                var request = URLRequest(url: url)
                request.timeoutInterval = 20
                if let (data, response) = try? await URLSession.shared.data(for: request),
                   (response as? HTTPURLResponse)?.statusCode == 200,
                   let picture = UIImage(data: data) {
                    let ready = await picture.byPreparingForDisplay() ?? picture
                    PictureCache.memory.setObject(ready, forKey: url as NSURL)
                    image = ready
                    return
                }
                if attempt == 0 { try? await Task.sleep(nanoseconds: 500_000_000) }
            }
        }
    }
}

extension RemoteImage where Placeholder == CardBack {
    init(urls: [URL]) {
        self.init(urls: urls) { CardBack() }
    }
}
