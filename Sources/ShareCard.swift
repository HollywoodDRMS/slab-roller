import SwiftUI
import UIKit

// Share card picture: makes a nice picture of a card or slab to send in iMessage (or anywhere).

struct ShareInfo {
    let name: String
    let setLine: String
    let price: Double
    let grade: Int?
    let images: [URL]
    var note: String = "Pulled in Slab Roller"
}

/// The picture that gets shared (drawn off screen at 1080 × 1350)
struct ShareCardPicture: View {
    let info: ShareInfo
    let card: UIImage?

    static let size = CGSize(width: 360, height: 450)

    var body: some View {
        ZStack {
            Theme.bg
            RadialGradient(colors: [Theme.accent.opacity(0.42), .clear], center: .topLeading, startRadius: 0, endRadius: 300)
            RadialGradient(colors: [Theme.value.opacity(0.30), .clear], center: .bottomTrailing, startRadius: 0, endRadius: 270)
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .strokeBorder(Color.white.opacity(0.12), lineWidth: 1)
                .padding(8)
            VStack(spacing: 10) {
                ZStack(alignment: .top) {
                    if info.grade != nil {
                        // a simple slab: clear case with a label
                        RoundedRectangle(cornerRadius: 12)
                            .fill(LinearGradient(colors: [Color.white.opacity(0.32), Color.white.opacity(0.12)],
                                                 startPoint: .topLeading, endPoint: .bottomTrailing))
                            .overlay(RoundedRectangle(cornerRadius: 12).stroke(Color.white.opacity(0.6), lineWidth: 1.2))
                            .frame(width: 186, height: 300)
                        HStack {
                            Text(info.name)
                                .font(.system(size: 8, weight: .bold))
                                .lineLimit(2)
                                .foregroundStyle(Color.black)
                            Spacer(minLength: 4)
                            VStack(spacing: 0) {
                                Text(gradeWord(info.grade ?? 0)).font(.system(size: 6, weight: .bold))
                                Text("\(info.grade ?? 0)").font(.system(size: 16, weight: .heavy))
                            }
                            .foregroundStyle(Color.black)
                        }
                        .padding(.horizontal, 8)
                        .frame(width: 170, height: 34)
                        .background(RoundedRectangle(cornerRadius: 4).fill(Color.white))
                        .overlay(RoundedRectangle(cornerRadius: 4).stroke(Theme.red, lineWidth: 2))
                        .padding(.top, 8)
                    }
                    Group {
                        if let card {
                            Image(uiImage: card).resizable().scaledToFit()
                        } else {
                            CardBack()
                        }
                    }
                    .frame(width: info.grade == nil ? 180 : 156, height: info.grade == nil ? 251 : 218)
                    .clipShape(RoundedRectangle(cornerRadius: 8))
                    .padding(.top, info.grade == nil ? 0 : 52)
                }
                .shadow(color: .black.opacity(0.55), radius: 16, y: 12)
                .padding(.top, 22)
                Text(info.name)
                    .font(.system(size: 17, weight: .bold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                    .padding(.horizontal, 20)
                Text(money(info.price))
                    .font(.system(size: 30, weight: .heavy))
                    .foregroundStyle(Theme.value)
                    .shadow(color: Theme.value.opacity(0.5), radius: 10)
                Text(info.setLine)
                    .font(.system(size: 11))
                    .foregroundStyle(Theme.soft)
                    .lineLimit(1)
                    .padding(.horizontal, 20)
                Spacer(minLength: 0)
                HStack(spacing: 5) {
                    Image(systemName: "sparkles")
                    Text(info.note + " · play money")
                }
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(Color.white.opacity(0.6))
                .padding(.bottom, 14)
            }
            .foregroundStyle(Color.white)
        }
        .frame(width: ShareCardPicture.size.width, height: ShareCardPicture.size.height)
    }

    /// Downloads the card picture, then draws the share picture
    @MainActor
    static func render(_ info: ShareInfo) async -> UIImage? {
        var card: UIImage?
        for url in info.images {
            if let hit = PictureCache.memory.object(forKey: url as NSURL) { card = hit; break }
            if url.isFileURL {
                if let img = UIImage(contentsOfFile: url.path) { card = img; break }
                continue
            }
            var request = URLRequest(url: url)
            request.timeoutInterval = 15
            if let (data, response) = try? await URLSession.shared.data(for: request),
               (response as? HTTPURLResponse)?.statusCode == 200, let img = UIImage(data: data) {
                card = img
                break
            }
        }
        let renderer = ImageRenderer(content: ShareCardPicture(info: info, card: card))
        renderer.scale = 3
        return renderer.uiImage
    }
}

/// The iPhone share sheet
struct ActivitySheet: UIViewControllerRepresentable {
    let items: [Any]

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: items, applicationActivities: nil)
    }

    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}

/// A round button that makes the picture and opens the share sheet
struct ShareCardButton: View {
    let info: ShareInfo
    @State private var picture: SharedPicture?
    @State private var working = false

    var body: some View {
        Button {
            guard !working else { return }
            working = true
            Task {
                let img = await ShareCardPicture.render(info)
                working = false
                if let img {
                    picture = SharedPicture(image: img)
                    if UserDefaults.standard.bool(forKey: "autoShare") { savePreview(img) }
                }
            }
        } label: {
            ZStack {
                if working {
                    ProgressView().tint(Color.white)
                } else {
                    Image(systemName: "square.and.arrow.up")
                        .font(.system(size: 16, weight: .bold))
                }
            }
            .foregroundColor(Color.white)
            .frame(width: 40, height: 40)
            .background(Circle().fill(Color.white.opacity(0.08)))
        }
        .accessibilityLabel("Share a picture")
        .onAppear {
            // screenshot step only: share by itself
            if UserDefaults.standard.bool(forKey: "autoShare") {
                DispatchQueue.main.asyncAfter(deadline: .now() + 3) {
                    Task {
                        if let img = await ShareCardPicture.render(info) {
                            savePreview(img)
                            picture = SharedPicture(image: img)
                        }
                    }
                }
            }
        }
        .sheet(item: $picture) { p in
            ActivitySheet(items: [p.image])
                .presentationDetents([.medium, .large])
        }
    }

    /// Screenshot step only: saves the picture so it can be checked
    private func savePreview(_ img: UIImage) {
        let folder = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        try? img.pngData()?.write(to: folder.appendingPathComponent("share-preview.png"))
    }
}

struct SharedPicture: Identifiable {
    let id = UUID()
    let image: UIImage
}
