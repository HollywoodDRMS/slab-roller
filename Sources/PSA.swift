import SwiftUI
import Security

/// A real slab looked up from PSA by its cert number
struct CertSlab: Identifiable, Codable, Hashable {
    var id: String { cert }
    let cert: String
    let year: String
    let brand: String
    let subject: String
    let cardNumber: String
    let variety: String
    let gradeText: String      // e.g. "GEM MT 10"
    let imageURL: String?
    let price: Double?         // only when it matches a card in our PriceCharting list
    let date: Date

    var gradeNumber: String { gradeText.split(separator: " ").last.map(String.init) ?? "" }
    var gradeWords: String { gradeText.split(separator: " ").dropLast().joined(separator: " ") }
    var title: String { subject.capitalized }
    var psaLink: URL? { URL(string: "https://www.psacard.com/cert/\(cert)") }
}

enum CertError: LocalizedError {
    case noKey, badKey, limit, network, nothingFound

    var errorDescription: String? {
        switch self {
        case .noKey: return "Add your PSA key in More first."
        case .badKey: return "PSA didn't accept your key. Check it in More."
        case .limit: return "Out of PSA lookups for today. They reset tomorrow."
        case .network: return "Couldn't reach PSA. Check your internet and try again."
        case .nothingFound: return "No Pokémon slab this time (hit other cards). Try again."
        }
    }
}

/// Talks to PSA's public API
actor PSAService {
    static let shared = PSAService()
    private let base = "https://api.psacard.com/publicapi/cert"

    private func get(_ path: String, key: String) async throws -> Any? {
        guard let url = URL(string: "\(base)/\(path)") else { return nil }
        var request = URLRequest(url: url)
        request.setValue("bearer \(key)", forHTTPHeaderField: "Authorization")
        request.timeoutInterval = 20
        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await URLSession.shared.data(for: request)
        } catch {
            throw CertError.network
        }
        let code = (response as? HTTPURLResponse)?.statusCode ?? 0
        if code == 401 || code == 403 { throw CertError.badKey }
        if code == 429 { throw CertError.limit }
        guard code == 200 else { return nil }
        return try? JSONSerialization.jsonObject(with: data)
    }

    /// The cert's details, or nil if that number isn't a real cert
    func lookup(_ cert: Int, key: String) async throws -> [String: Any]? {
        guard let json = try await get("GetByCertNumber/\(cert)", key: key) as? [String: Any] else { return nil }
        if let valid = json["IsValidRequest"] as? Bool, !valid { return nil }
        return json["PSACert"] as? [String: Any]
    }

    /// The front photo of the slab, if PSA has one
    func frontImage(_ cert: Int, key: String) async throws -> String? {
        guard let list = try await get("GetImagesByCertNumber/\(cert)", key: key) as? [[String: Any]] else { return nil }
        let front = list.first { ($0["IsFrontImage"] as? Bool) == true } ?? list.first
        return front?["ImageURL"] as? String
    }
}

/// Reads the first field that has a value (PSA's field names vary a little)
func field(_ info: [String: Any], _ keys: [String]) -> String {
    for key in keys {
        if let s = info[key] as? String, !s.isEmpty { return s }
        if let n = info[key] as? NSNumber { return n.stringValue }
    }
    return ""
}

/// Finds a PriceCharting price if this cert is one of our 28 cards at grade 7–10
func matchPrice(year: String, subject: String, cardNumber: String, gradeText: String) -> Double? {
    let gradeString = gradeText.split(separator: " ").last.map(String.init) ?? ""
    guard let grade = Int(gradeString), (7...10).contains(grade) else { return nil }
    let subjectUpper = subject.uppercased()
    for card in Catalog.cards {
        let baseName = card.name.replacingOccurrences(of: " ★", with: "").uppercased()
        if String(card.year) == year, card.number == cardNumber, subjectUpper.contains(baseName) {
            return card.price(grade: grade)
        }
    }
    return nil
}

/// Keeps the PSA key safely in the iPhone's Keychain
enum Keychain {
    private static let service = "com.slabroller.app"

    static func save(_ value: String, account: String) {
        let base: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
        ]
        SecItemDelete(base as CFDictionary)
        guard !value.isEmpty else { return }
        var add = base
        add[kSecValueData as String] = Data(value.utf8)
        SecItemAdd(add as CFDictionary, nil)
    }

    static func load(account: String) -> String? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne,
        ]
        var result: AnyObject?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess,
              let data = result as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }
}

/// A real PSA slab: PSA's own photo when there is one, otherwise a drawn slab with the real label
struct CertSlabView: View {
    let cert: CertSlab
    var compact = false

    var body: some View {
        Group {
            if let s = cert.imageURL, let url = URL(string: s) {
                AsyncImage(url: url) { phase in
                    if let image = phase.image {
                        image.resizable().scaledToFit()
                            .clipShape(RoundedRectangle(cornerRadius: compact ? 6 : 12))
                    } else {
                        drawn
                    }
                }
            } else {
                drawn
            }
        }
        .aspectRatio(0.62, contentMode: .fit)
    }

    private var drawn: some View {
        VStack(spacing: compact ? 4 : 8) {
            if compact {
                RoundedRectangle(cornerRadius: 2).fill(.white)
                    .overlay(RoundedRectangle(cornerRadius: 2).stroke(Theme.red, lineWidth: 2))
                    .frame(height: 14)
            } else {
                HStack(spacing: 6) {
                    VStack(alignment: .leading, spacing: 1) {
                        Text("\(cert.year) \(cert.brand)").lineLimit(1).minimumScaleFactor(0.6)
                        Text("\(cert.subject) #\(cert.cardNumber)")
                            .font(.system(size: 13, weight: .heavy))
                            .lineLimit(1).minimumScaleFactor(0.6)
                        Text(cert.cert)
                    }
                    .font(.system(size: 10, weight: .semibold))
                    Spacer(minLength: 4)
                    VStack(alignment: .trailing, spacing: 0) {
                        Text(cert.gradeWords).font(.system(size: 10, weight: .bold)).lineLimit(1)
                        Text(cert.gradeNumber).font(.system(size: 22, weight: .heavy))
                    }
                }
                .foregroundStyle(Color(hex: 0x111111))
                .padding(.horizontal, 8).padding(.vertical, 5)
                .background(RoundedRectangle(cornerRadius: 4).fill(.white))
                .overlay(RoundedRectangle(cornerRadius: 4).stroke(Theme.red, lineWidth: 3))
            }
            ZStack {
                RoundedRectangle(cornerRadius: compact ? 3 : 6).fill(Color(hex: 0x0e1012))
                VStack(spacing: 6) {
                    Image(systemName: "photo")
                        .font(.system(size: compact ? 18 : 34))
                    if !compact {
                        Text("PSA has no photo\nfor this slab")
                            .font(.system(size: 12))
                            .multilineTextAlignment(.center)
                    }
                }
                .foregroundStyle(Theme.soft)
            }
        }
        .padding(compact ? 5 : 10)
        .background(
            RoundedRectangle(cornerRadius: compact ? 8 : 16)
                .fill(LinearGradient(
                    colors: [Color(hex: 0xc9d0d8), Color(hex: 0x7d8791), Color(hex: 0xaab3bd), Color(hex: 0x59626b)],
                    startPoint: .topLeading, endPoint: .bottomTrailing))
        )
    }
}
