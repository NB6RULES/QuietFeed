import Foundation
@main enum Versions {
    static func main() throws {
        precondition(Catalog.newer("1.10.0",than:"1.9.9"))
        precondition(Catalog.newer("2.0.0",than:"1.99.99"))
        precondition(!Catalog.newer("1.0.0",than:"1.0.0"))
        precondition(!Catalog.newer("1.0.1",than:"1.0.2"))
        let sample = #"{"apps":[{"bundleIdentifier":"com.nb6rules.quietfeed","versions":[{"version":"1.2.3"}]}]}"#
        let latest = try JSONDecoder().decode(Catalog.self,from:Data(sample.utf8)).latest()
        precondition(latest == "1.2.3")
    }
}
