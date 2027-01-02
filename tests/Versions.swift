import Foundation
@main enum Versions {
    static func main() throws {
        for link in ["https://m.youtube.com/watch?list=abc&v=a-b_c123456&t=60",
                     "https://youtu.be/a-b_c123456?si=abc", "https://www.youtube.com/shorts/a-b_c123456",
                     "https://music.youtube.com/watch?v=a-b_c123456", "https://youtube.com/live/a-b_c123456",
                     "https://www.youtube-nocookie.com/embed/a-b_c123456"] {
            precondition(YouTubeLink.id(URL(string:link)) == "a-b_c123456")
        }
        for link in ["https://youtube.com.example.org/watch?v=a-b_c123456", "https://youtu.be/short",
                     "https://youtube.com/watch?v=../bad", "https://youtube.com/playlist?list=a-b_c123456",
                     "file://youtube.com/watch?v=a-b_c123456"] {
            precondition(YouTubeLink.id(URL(string:link)) == nil)
        }
        // The page gets normal scrolling and short or cancelled edge drags.
        precondition(SiteGesture.action(fromRight:true,dx:-80,dy:6,canGoBack:true) == .menu)
        precondition(SiteGesture.action(fromRight:false,dx:90,dy:-10,canGoBack:true) == .back)
        precondition(SiteGesture.action(fromRight:false,dx:80,dy:0,canGoBack:false) == .allSites)
        precondition(SiteGesture.action(fromRight:true,dx:-50,dy:130,canGoBack:true) == nil)
        precondition(SiteGesture.action(fromRight:false,dx:24,dy:1,canGoBack:false) == nil)
        precondition(SiteGesture.action(fromRight:true,dx:50,dy:0,canGoBack:true) == nil)
        precondition(SiteGesture.action(fromRight:false,dx:20,dy:4,canGoBack:true,speed:900) == .back)
        precondition(SiteGesture.action(fromRight:false,dx:20,dy:4,canGoBack:true,speed:100) == nil)
        precondition(Catalog.newer("1.10.0",than:"1.9.9"))
        precondition(Catalog.newer("2.0.0",than:"1.99.99"))
        precondition(!Catalog.newer("1.0.0",than:"1.0.0"))
        precondition(!Catalog.newer("1.0.1",than:"1.0.2"))
        precondition((try? Catalog.valid("1.2.3")) == "1.2.3" && (try? Catalog.valid("1.2")) == nil && (try? Catalog.valid(nil)) == nil)
        precondition(Day.number(Date(timeIntervalSince1970: 86399)) == 0 && Day.number(Date(timeIntervalSince1970: 86400)) == 1)
        // The banner follows recent habits, not an old record.
        var usage = Usage()
        let day = { (n: Double) in Date(timeIntervalSince1970: n * 86400) }
        precondition(usage.top(at: day(0)) == nil)
        for _ in 0..<6 { usage.open("youtube", at: day(1)) }
        usage.open("reddit", at: day(2))
        precondition(usage.top(at: day(2)) == "youtube")
        for n in 0..<3 { usage.open("reddit", at: day(30 + Double(n))) }
        precondition(usage.top(at: day(33)) == "reddit")
        let sample = #"{"apps":[{"bundleIdentifier":"com.nb6rules.quietfeed","versions":[{"version":"1.2.3"}]}]}"#
        let latest = try JSONDecoder().decode(Catalog.self,from:Data(sample.utf8)).latest()
        precondition(latest == "1.2.3")
    }
}
