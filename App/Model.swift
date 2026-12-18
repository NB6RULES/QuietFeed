import SwiftUI

enum SiteGesture {
    case menu, back, allSites

    // Require a deliberate inward swipe. A vertical scroll near the edge
    // or a drag that returns to its starting point should leave the page alone.
    static func action(fromRight: Bool, dx: CGFloat, dy: CGFloat, canGoBack: Bool) -> SiteGesture? {
        let inward = fromRight ? -dx : dx
        guard inward >= 40, inward > abs(dy) else { return nil }
        if fromRight { return .menu }
        return canGoBack ? .back : .allSites
    }
}

struct Site: Codable, Identifiable {
    struct Group: Codable {
        let name: String
        let items: [Rule]
    }
    struct Rule: Codable, Identifiable {
        let id, label, css, note: String
        let on: Bool
        let path: String?
    }
    let id, name, domain: String
    let groups: [Group]
    let links: [[String]]
    var rules: [Rule] { groups.flatMap(\.items) }
    var root: String { domain.split(separator: ".").suffix(2).joined(separator: ".") }
    func owns(host: String) -> Bool { host == root || host.hasSuffix("." + root) }
    func url(_ path: String = "/") -> URL { URL(string: "https://" + domain + path)! }
    var symbol: String {
        switch id {
        case "youtube": return "play.rectangle.fill"
        case "instagram": return "camera.fill"
        case "facebook": return "person.2.fill"
        case "tiktok": return "music.note"
        case "x": return "bubble.left.fill"
        default: return "bubble.left.and.bubble.right.fill"
        }
    }
    var color: Color {
        switch id {
        case "youtube": return .red
        case "instagram": return .pink
        case "facebook": return .blue
        case "tiktok": return .purple
        case "x": return .primary
        default: return .orange
        }
    }
    static let all = try! JSONDecoder().decode([Site].self, from: Data(contentsOf: Bundle.main.url(forResource: "Sites", withExtension: "json")!))
}

@MainActor final class Choices: ObservableObject {
    @Published private var values = UserDefaults.standard.dictionary(forKey: "filters") as? [String:Bool] ?? [:]
    func settings(for site: Site) -> [String:Bool] {
        Dictionary(uniqueKeysWithValues: site.rules.map { ($0.id, values[site.id+"."+$0.id] ?? $0.on) })
    }
    func binding(_ site: Site, _ item: Site.Rule) -> Binding<Bool> {
        let key = site.id + "." + item.id
        return Binding(get: { self.values[key] ?? item.on }, set: { enabled in
            self.values[key] = enabled
            UserDefaults.standard.set(self.values, forKey: "filters")
        })
    }
    func reset(_ site: Site) {
        for rule in site.rules { values.removeValue(forKey: site.id + "." + rule.id) }
        UserDefaults.standard.set(values, forKey: "filters")
    }
}

enum Distribution {
    static let base = "https://github.com/NB6RULES/QuietFeed/releases/latest"
    static let source = URL(string: base + "/download/source.json")!
    static let release = URL(string: base)!
    static let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as! String
    static let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as! String
}

struct Catalog: Decodable {
    struct Entry: Decodable {
        struct Version: Decodable { let version: String }
        let bundleIdentifier: String
        let versions: [Version]
    }
    let apps: [Entry]

    func latest() throws -> String {
        // Sideloading tools may re-sign the app with a different identifier.
        guard let version = apps.first(where: { $0.bundleIdentifier == "com.nb6rules.quietfeed" })?.versions.first?.version,
              version.range(of: #"^[0-9]{1,5}\.[0-9]{1,5}\.[0-9]{1,5}$"#, options: .regularExpression) != nil
        else { throw URLError(.cannotParseResponse) }
        return version
    }
    static func newer(_ remote: String, than local: String) -> Bool {
        let numbers = { (value: String) in value.split(separator: ".").compactMap { Int($0) } }
        return numbers(local).lexicographicallyPrecedes(numbers(remote))
    }
}

@MainActor final class Updates: ObservableObject {
    struct Notice: Identifiable {
        let id = UUID()
        let title: String
        let text: String
        var available = false
    }
    @Published var notice: Notice?
    @Published var checking = false
    private var lastCheck: Date?
    func check(manual: Bool = false) async {
        guard !checking else { return }
        if !manual, let last = lastCheck, Date().timeIntervalSince(last) < 3600 { return }
        checking = true
        defer { checking = false }
        do {
            let request = URLRequest(url: Distribution.source, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 12)
            let (data, response) = try await URLSession.shared.data(for: request)
            guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
            let latest = try JSONDecoder().decode(Catalog.self, from: data).latest()
            lastCheck = Date()
            if Catalog.newer(latest, than: Distribution.version) {
                let key = "update-notice-" + latest
                if !manual, let last = UserDefaults.standard.object(forKey:key) as? Date,
                   Date().timeIntervalSince(last) < 86400 { return }
                notice = Notice(title: "Quiet Feed \(latest) is available",
                        text: "You’re running \(Distribution.version). Refresh your source in AltStore or SideStore, or view the new release.",
                        available: true)
                UserDefaults.standard.set(Date(), forKey:key)
            } else if manual {
                notice = Notice(title:"You’re up to date", text:"Quiet Feed \(Distribution.version) · Build \(Distribution.build)")
            }
        } catch {
            if manual { notice = Notice(title:"Couldn’t check for updates",text:"Check your connection and try again later.") }
        }
    }
}
