import SwiftUI

// Shared links, the native player and the WebView all use the same ID check.
// No URL supplied by the page or clipboard goes to the downloader.
enum YouTubeLink {
    static func valid(_ value: String?) -> String? {
        guard let value, value.utf8.count == 11,
              value.range(of:"^[A-Za-z0-9_-]{11}$",options:.regularExpression) != nil else { return nil }
        return value
    }

    static func id(_ url: URL?) -> String? {
        guard let url, ["http","https"].contains(url.scheme?.lowercased() ?? ""),
              let host = url.host?.lowercased() else { return nil }
        let parts = url.path.split(separator:"/")
        if host == "youtu.be" || host == "www.youtu.be" {
            return parts.count == 1 ? valid(String(parts[0])) : nil
        }
        guard ["youtube.com","www.youtube.com","m.youtube.com","music.youtube.com",
               "youtube-nocookie.com","www.youtube-nocookie.com"].contains(host) else { return nil }
        if parts.count == 2, ["shorts","live","embed","v"].contains(String(parts[0])) {
            return valid(String(parts[1]))
        }
        guard parts == ["watch"] else { return nil }
        let query = URLComponents(url:url,resolvingAgainstBaseURL:false)?.queryItems
        return valid(query?.first(where:{ $0.name == "v" })?.value)
    }
}

enum SiteGesture {
    case menu, back, allSites

    // Require a deliberate inward swipe. A vertical scroll near the edge
    // or a drag that returns to its starting point should leave the page alone.
    // A quick flick counts sooner than a slow drag.
    static func action(fromRight: Bool, dx: CGFloat, dy: CGFloat, canGoBack: Bool, speed: CGFloat = 0) -> SiteGesture? {
        let inward = fromRight ? -dx : dx
        let fast = (fromRight ? -speed : speed) > 450
        guard inward >= 40 || fast && inward >= 14, inward > abs(dy) else { return nil }
        if fromRight { return .menu }
        return canGoBack ? .back : .allSites
    }
}

extension Color {
    init(hex: String) {
        let n = Int(hex, radix: 16) ?? 0
        self.init(red: Double(n >> 16 & 255) / 255, green: Double(n >> 8 & 255) / 255, blue: Double(n & 255) / 255)
    }
}

// Ranks apps by how often they are opened. Each open loses half its weight
// every week, so the banner follows current habits.
struct Usage: Codable, Equatable {
    private var score: [String: Double] = [:]
    private var stamp: [String: Double] = [:]
    static let halfLife = 7.0 * 86400

    private func value(_ id: String, _ now: Date) -> Double {
        guard let score = score[id], let stamp = stamp[id] else { return 0 }
        return score * pow(0.5, max(0, now.timeIntervalSince1970 - stamp) / Self.halfLife)
    }
    mutating func open(_ id: String, at now: Date = Date()) {
        score[id] = value(id, now) + 1
        stamp[id] = now.timeIntervalSince1970
    }
    func top(at now: Date = Date()) -> String? {
        score.keys.sorted().max { value($0, now) < value($1, now) }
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
    /// A shorter name for tight spaces.
    let short: String?
    var label: String { short ?? name }
    /// Host whose icon represents the site.
    let icon: String
    let colors: [String]
    let groups: [Group]
    let links: [[String]]
    var rules: [Rule] { groups.flatMap(\.items) }
    var root: String { domain.split(separator: ".").suffix(2).joined(separator: ".") }
    func owns(host: String) -> Bool { host == root || host.hasSuffix("." + root) }
    func url(_ path: String = "/") -> URL { URL(string: "https://" + domain + path)! }
    var symbol: String {
        switch id {
        case "youtube": return "play.rectangle.fill"
        case "ytmusic": return "music.note.list"
        case "instagram": return "camera.fill"
        case "facebook": return "person.2.fill"
        case "tiktok": return "music.note"
        case "x": return "bubble.left.fill"
        default: return "bubble.left.and.bubble.right.fill"
        }
    }
    var color: Color { Color(hex: colors[0]) }
    static func find(_ id: String) -> Site? { all.first { $0.id == id } }
    static let all = try! JSONDecoder().decode([Site].self, from: Data(contentsOf: Bundle.main.url(forResource: "Sites", withExtension: "json")!))
}

@MainActor final class Choices: ObservableObject {
    @Published private(set) var usage = (UserDefaults.standard.data(forKey: "usage")).flatMap { try? JSONDecoder().decode(Usage.self, from: $0) } ?? Usage()
    var favourite: Site? { usage.top().flatMap(Site.find) }
    func opened(_ site: Site) {
        usage.open(site.id)
        UserDefaults.standard.set(try? JSONEncoder().encode(usage), forKey: "usage")
    }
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
    func setAll(_ site: Site, _ on: Bool) {
        for rule in site.rules { values[site.id + "." + rule.id] = on }
        UserDefaults.standard.set(values, forKey: "filters")
    }
    func reset(_ site: Site) {
        for rule in site.rules { values.removeValue(forKey: site.id + "." + rule.id) }
        UserDefaults.standard.set(values, forKey: "filters")
    }
}

enum Distribution {
    static let base = "https://github.com/NB6RULES/QuietFeed/releases/latest"
    static let source = URL(string: base + "/download/source.json")!
    /// Only the automatic check reads this file, once a day. GitHub counts its
    /// downloads, and that total is the number of phones that opened the app.
    static let daily = URL(string: base + "/download/daily-iphone.json")!
    static let release = URL(string: base)!
    static let ipa = base + "/download/QuietFeed.ipa"
    static let repo = URL(string: "https://github.com/NB6RULES/QuietFeed")!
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
        try Self.valid(apps.first(where: { $0.bundleIdentifier == "com.nb6rules.quietfeed" })?.versions.first?.version)
    }
    static func valid(_ version: String?) throws -> String {
        guard let version, version.range(of: #"^[0-9]{1,5}\.[0-9]{1,5}\.[0-9]{1,5}$"#, options: .regularExpression) != nil
        else { throw URLError(.cannotParseResponse) }
        return version
    }
    static func newer(_ remote: String, than local: String) -> Bool {
        let numbers = { (value: String) in value.split(separator: ".").compactMap { Int($0) } }
        return numbers(local).lexicographicallyPrecedes(numbers(remote))
    }
}

// The same day everywhere, matching the day the stats job counts.
enum Day {
    static func number(_ date: Date = Date()) -> Int { Int(date.timeIntervalSince1970 / 86400) }
}

@MainActor final class Updates: ObservableObject {
    struct Notice: Identifiable {
        let id = UUID()
        let title: String
        let text: String
    }
    @Published var notice: Notice?
    @Published var checking = false
    // Saved, because a day can pass before the next check.
    @Published private(set) var available = UserDefaults.standard.string(forKey: "newVersion")
        .flatMap { Catalog.newer($0, than: Distribution.version) ? $0 : nil }
    func check(manual: Bool = false) async {
        guard !checking else { return }
        let today = Day.number()
        if !manual {
            #if targetEnvironment(simulator)
            return // Build checks are not people.
            #else
            if UserDefaults.standard.integer(forKey: "checkedDay") == today { return }
            #endif
        }
        checking = true
        defer { checking = false }
        do {
            let request = URLRequest(url: manual ? Distribution.source : Distribution.daily, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 12)
            let (data, response) = try await URLSession.shared.data(for: request)
            guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
            let latest = try manual ? JSONDecoder().decode(Catalog.self, from: data).latest()
                : Catalog.valid(JSONDecoder().decode([String: String].self, from: data)["version"])
            if !manual { UserDefaults.standard.set(today, forKey: "checkedDay") }
            UserDefaults.standard.set(latest, forKey: "newVersion")
            if Catalog.newer(latest, than: Distribution.version) {
                available = latest
            } else if manual {
                notice = Notice(title:"You’re up to date", text:"Quiet Feed \(Distribution.version) · Build \(Distribution.build)")
            }
        } catch {
            if manual { notice = Notice(title:"Couldn’t check for updates",text:"Check your connection and try again later.") }
        }
    }
}
