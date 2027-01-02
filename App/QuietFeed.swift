import SwiftUI
import WebKit
import AVFoundation

/// The website's look: ink on white, one typeface, colour only from the logos.
extension Color {
    static let sun = Color(hex:"FFD045")
    static let coral = Color(hex:"FF5633")
    static let ink = Color(hex:"17151C")
    static let switchedOn = Color(hex:"2F7D4F")
    static let page = either("FFFFFF","17151C")
    static let words = either("17151C","F4F3F6")
    static let soft = either("66626F","AAA6B4")
    static let rule = either("D9D7DE","3B3843")
    private static func either(_ light: String,_ dark: String) -> Color {
        Color(uiColor:UIColor { UIColor(Color(hex:$0.userInterfaceStyle == .dark ? dark : light)) })
    }
}

extension Font {
    // Loaded straight from the files. Looking these up by name gave every
    // weight the regular one.
    private static let files: [String:CGFont] = Dictionary(uniqueKeysWithValues:["Regular","SemiBold","Loud"].compactMap { name in
        guard let url = Bundle.main.url(forResource:"Archivo-" + name,withExtension:"ttf"),
              let data = CGDataProvider(url:url as CFURL), let font = CGFont(data) else { return nil }
        return (name,font)
    })
    private static func archivo(_ name: String,_ size: CGFloat,_ style: UIFont.TextStyle) -> Font {
        let scaled = UIFontMetrics(forTextStyle:style).scaledValue(for:size)
        guard let file = files[name] else { return .system(size:scaled) }
        return Font(CTFontCreateWithGraphicsFont(file,scaled,nil,nil))
    }
    private static let dialFile: CGFont? = Bundle.main.url(forResource:"Archivo-Variable",withExtension:"ttf")
        .flatMap { CGDataProvider(url:$0 as CFURL) }.flatMap { CGFont($0) }
    /// Heavy and wide when nothing is filtered, plain when everything is.
    static func dial(_ size: CGFloat, quiet: Double) -> Font {
        let scaled = UIFontMetrics(forTextStyle:.largeTitle).scaledValue(for:size)
        let axes = ["Weight": 860 - 460 * quiet, "Width": 114 - 14 * quiet] as CFDictionary
        guard let font = dialFile?.copy(withVariations:axes) else { return loud(size) }
        return Font(CTFontCreateWithGraphicsFont(font,scaled,nil,nil))
    }
    static func loud(_ size: CGFloat) -> Font { archivo("Loud",size,.largeTitle) }
    static func strong(_ size: CGFloat) -> Font { archivo("SemiBold",size,.body) }
    static func plain(_ size: CGFloat) -> Font { archivo("Regular",size,.body) }
}

struct Rule: View { var body: some View { Color.rule.frame(height:1) } }

@main
struct QuietFeedApp: App {
    @StateObject private var choices = Choices()
    @StateObject private var updates = Updates()
    @StateObject private var logos = Logos()
    @Environment(\.scenePhase) private var phase

    // Media keeps playing with the screen locked. Set without starting, so
    // opening Quiet Feed doesn't stop music from other apps.
    init() { try? AVAudioSession.sharedInstance().setCategory(.playback,mode:.moviePlayback) }

    var body: some Scene {
        WindowGroup {
            Root()
                .environmentObject(choices)
                .environmentObject(updates)
                .environmentObject(logos)
                .tint(.words)
                .task { await updates.check() }
                .task { await logos.load() }
                .onChange(of:phase) { value in
                    if value == .active { Task { await updates.check() } }
                }
        }
    }
}

struct Route: Hashable {
    let site: String
    var path: String?
    // Opening a shortcut twice should load it twice.
    var id = UUID()
}

struct Root: View {
    @EnvironmentObject private var choices: Choices
    @StateObject private var player = Player()
    @StateObject private var offline = OfflineLibrary()
    @State private var route: [Route] = []

    private var youtube: [String:Bool] { choices.settings(for:Site.find("youtube")!) }

    var body: some View {
        ZStack {
            NavigationStack(path:$route) {
                Home(open:show)
                    .navigationDestination(for:Route.self) { item in
                        Reader(browser:Pool.shared.browser(for:Site.find(item.site)!,path:nil),go:show)
                            .id(item.id)
                    }
            }
            if let browser = player.browser {
                PlayerView(player:player,browser:browser) { site,path in
                    player.shrink()
                    show(site,path)
                }.transition(.move(edge:.bottom))
            }
        }
        .environmentObject(player)
        .environmentObject(offline)
        .onChange(of:youtube) { player.browser?.configure($0) }
        .onAppear {
            Browser.command = { browser,kind,path in
                switch kind {
                case "watch": withAnimation(.easeOut(duration:0.2)) { player.open(path,settings:youtube) }
                case "browse": player.shrink(); show(browser.site,path)
                case "leave": player.close(); show(browser.site,path)
                default: break
                }
            }
            // Lets the build check photograph a screen. Example: -open youtube
            let test = UserDefaults.standard
            if route.isEmpty, let id = test.string(forKey:"open"), let site = Site.find(id) { show(site,nil) }
            if let id = test.string(forKey:"watch") {
                player.open("/watch?v=" + id,settings:youtube)
                if test.bool(forKey:"mini") { Task { try? await Task.sleep(nanoseconds:22_000_000_000); player.shrink() } }
            }
        }
    }

    /// Opens an app, or returns home when there is none.
    private func show(_ site: Site?, _ path: String?) {
        guard let site else { route = []; return }
        choices.opened(site)
        _ = Pool.shared.browser(for:site,path:path)
        route = [Route(site:site.id,path:path)]
    }
}

/// Fills the screen, or sits in the corner over whatever else is open.
struct PlayerView: View {
    @ObservedObject var player: Player
    @ObservedObject var browser: Browser
    let go: (Site?,String?) -> Void
    @State private var menu = false
    @State private var showOffline = false

    var body: some View {
        GeometryReader { area in
            let small = player.small
            let width = small ? min(230,area.size.width * 0.56) : area.size.width
            let scale = width / max(area.size.width,1)
            let height = small ? player.height * scale : area.size.height
            Page(web:browser.web) { if $0 == .menu { menu = true } else { player.shrink() } }
                .frame(width:area.size.width,height:area.size.height)
                // Shrunk, the page is still full size behind its clipped corner. Without
                // this its hidden part takes taps meant for the app underneath.
                .allowsHitTesting(!small)
                .offset(y:small ? -player.top : 0)
                .scaleEffect(scale,anchor:.topLeading)
                .frame(width:width,height:height,alignment:.topLeading)
                .clipShape(RoundedRectangle(cornerRadius:small ? 8 : 0))
                .overlay { if small { controls } else if let failure = browser.failure { failed(failure) } }
                .overlay(alignment:.leading) { if !small { EdgeSwipe(fromRight:false) { player.shrink() }.padding(.top,60) } }
                .overlay(alignment:.trailing) { if !small { EdgeSwipe(fromRight:true) { menu = true }.padding(.top,60) } }
                .overlay(alignment:.topLeading) {
                    if !small {
                        HStack(spacing:0) {
                            Button { player.shrink() } label: {
                                tool("chevron.down")
                            }.accessibilityLabel("Make the video small")
                            Button { showOffline = true } label: {
                                tool("arrow.down")
                            }.accessibilityLabel("Offline downloads")
                        }
                    }
                }
                .shadow(color:.black.opacity(small ? 0.35 : 0),radius:10,y:3)
                .padding(.trailing,small ? 12 : 0).padding(.bottom,small ? 62 : 0)
                .frame(maxWidth:.infinity,maxHeight:.infinity,alignment:.bottomTrailing)
        }
        .background { if !player.small { PageEdges(color:browser.pageColor) } }
        .sheet(isPresented:$showOffline) { OfflineView(browser:browser) }
        .sheet(isPresented:$menu) { Controls(site:browser.site,browser:browser,go:{ site,path in menu = false; go(site,path) }) }
        .onChange(of:browser.loads) { _ in player.settle() }
        .modifier(Outside(browser:browser))
    }

    private func tool(_ symbol: String) -> some View {
        Image(systemName:symbol).font(.system(size:17,weight:.bold)).foregroundColor(.white)
            .frame(width:34,height:34).background(Color.black.opacity(0.55),in:Circle())
            .frame(width:48,height:48).contentShape(Rectangle())
    }

    private var controls: some View {
        Button { player.expand() } label: { Color.black.opacity(0.001) }
            .accessibilityLabel("Open the video")
            .overlay(alignment:.topLeading) { button(player.paused ? "play.fill" : "pause.fill",player.paused ? "Play" : "Pause") { player.toggle() } }
            .overlay(alignment:.topTrailing) { button("xmark","Close the video") { withAnimation { player.close() } } }
    }
    private func button(_ symbol: String,_ name: String,_ action: @escaping () -> Void) -> some View {
        Button(action:action) {
            Image(systemName:symbol).font(.system(size:18,weight:.bold)).foregroundColor(.white)
                .shadow(color:.black,radius:3).frame(width:46,height:46).contentShape(Rectangle())
        }.accessibilityLabel(name)
    }
    private func failed(_ reason: String) -> some View {
        VStack(alignment:.leading,spacing:14) {
            Text("This video didn’t open.").font(.loud(34)).tracking(-0.8)
            Text(reason).font(.plain(17)).foregroundColor(.soft)
            HStack(spacing:24) {
                Button("Try again") { browser.reload() }.font(.strong(17))
                Button("Close") { player.close() }.font(.plain(17))
            }
        }.padding(20).frame(maxWidth:.infinity,maxHeight:.infinity,alignment:.leading).foregroundColor(.words).background(Color.page)
    }
}

/// Continues the page's own colour behind the clock and the home bar. Where that
/// would hide the clock, the top keeps the app's.
struct PageEdges: View {
    let color: UIColor
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        VStack(spacing:0) {
            color.isDark == (scheme == .dark) ? Color(uiColor:color) : Color.page
            Color(uiColor:color)
        }.ignoresSafeArea()
    }
}

struct Outside: ViewModifier {
    @ObservedObject var browser: Browser
    func body(content: Content) -> some View {
        content.alert("Open outside Quiet Feed?",isPresented:Binding(get:{ browser.external != nil },set:{ if !$0 { browser.external = nil } })) {
            if let url = browser.external { Link("Open link",destination:url) }
            Button("Cancel",role:.cancel) {}
        } message: { Text(browser.external?.host ?? "") }
    }
}

/// The sleepy stack of feed cards from the app icon.
struct Mascot: View {
    var size: CGFloat
    @Environment(\.accessibilityReduceMotion) private var still
    @State private var breathe = false

    private func card(_ x: CGFloat,_ y: CGFloat,_ w: CGFloat,_ h: CGFloat,_ r: CGFloat,_ color: String) -> some View {
        RoundedRectangle(cornerRadius:r*size/100,style:.continuous).fill(Color(hex:color))
            .frame(width:w*size/100,height:h*size/100)
            .position(x:(x+w/2)*size/100,y:(y+h/2)*size/100)
    }
    private func smile(_ x: CGFloat,_ y: CGFloat,_ w: CGFloat,_ line: CGFloat) -> some View {
        Path { p in
            let k = size/100
            p.move(to:CGPoint(x:x*k,y:y*k))
            p.addQuadCurve(to:CGPoint(x:(x+w)*k,y:y*k),control:CGPoint(x:(x+w/2)*k,y:(y+w*0.6)*k))
        }.stroke(Color.ink,style:StrokeStyle(lineWidth:line*size/100,lineCap:.round))
    }

    var body: some View {
        ZStack {
            card(26,12,48,40,10,"FFB199").offset(y:breathe ? -size*0.05 : 0)
            card(19,19.5,62,45,12,"FFD045").offset(y:breathe ? -size*0.025 : 0)
            card(11,28,78,60,17,"FFFAF2")
            Ellipse().fill(Color(hex:"FFAF98")).frame(width:size*0.11,height:size*0.074).position(x:size*0.26,y:size*0.67)
            Ellipse().fill(Color(hex:"FFAF98")).frame(width:size*0.11,height:size*0.074).position(x:size*0.74,y:size*0.67)
            smile(27,53.5,15,5.5)
            smile(58,53.5,15,5.5)
            smile(45.5,70,9,4.5)
        }
        .frame(width:size,height:size)
        .accessibilityHidden(true)
        .onAppear {
            guard !still else { return }
            withAnimation(.easeInOut(duration:2.2).repeatForever(autoreverses:true)) { breathe = true }
        }
    }
}

/// Each site's own icon, fetched the way a browser shows one for a tab. Saved
/// on the phone and renewed monthly. Sent without cookies.
@MainActor final class Logos: ObservableObject {
    @Published private(set) var images: [String:UIImage] = [:]

    private func file(_ site: Site) -> URL {
        URL.applicationSupportDirectory.appendingPathComponent("logo-" + site.id)
    }
    func load() async {
        try? FileManager.default.createDirectory(at:.applicationSupportDirectory,withIntermediateDirectories:true)
        for site in Site.all {
            if let data = try? Data(contentsOf:file(site)) { images[site.id] = UIImage(data:data) }
        }
        let session = URLSession(configuration:.ephemeral)
        for site in Site.all {
            let saved = (try? file(site).resourceValues(forKeys:[.contentModificationDateKey]))?.contentModificationDate
            if images[site.id] != nil, let saved, Date().timeIntervalSince(saved) < 30 * 86400 { continue }
            guard let url = URL(string:"https://www.google.com/s2/favicons?sz=128&domain=" + site.icon),
                  let (data,response) = try? await session.data(from:url),
                  (response as? HTTPURLResponse)?.statusCode == 200, let image = UIImage(data:data) else { continue }
            images[site.id] = image
            try? data.write(to:file(site),options:.atomic)
        }
    }
}

struct Logo: View {
    let site: Site
    let size: CGFloat
    @EnvironmentObject private var logos: Logos

    var body: some View {
        if let image = logos.images[site.id] {
            Image(uiImage:image).resizable().interpolation(.high).scaledToFit()
                .clipShape(RoundedRectangle(cornerRadius:size*0.23,style:.continuous))
                .frame(width:size,height:size)
        } else {
            Image(systemName:site.symbol).font(.system(size:size*0.45,weight:.bold)).foregroundColor(.white)
                .frame(width:size,height:size).background(site.color,in:RoundedRectangle(cornerRadius:size*0.23,style:.continuous))
        }
    }
}

/// A thin strip along the screen edge that catches the swipe before the page
/// can. YouTube's player takes touches for itself and used to swallow it.
/// It's a plain UIKit view: a SwiftUI gesture here would sit on the whole
/// screen and cancel the page's taps.
struct EdgeSwipe: View {
    let fromRight: Bool
    let act: () -> Void

    var body: some View {
        EdgeStrip(fromRight:fromRight,act:act).frame(width:18).frame(maxHeight:.infinity)
            .accessibilityHidden(true)
    }
}

private struct EdgeStrip: UIViewRepresentable {
    let fromRight: Bool
    let act: () -> Void

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> UIView {
        let view = UIView()
        view.backgroundColor = .clear
        let pan = UIPanGestureRecognizer(target:context.coordinator,action:#selector(Coordinator.pan(_:)))
        view.addGestureRecognizer(pan)
        return view
    }

    func updateUIView(_ view: UIView, context: Context) {
        context.coordinator.fromRight = fromRight
        context.coordinator.act = act
    }

    final class Coordinator: NSObject {
        var fromRight = false
        var act: () -> Void = {}
        private var fired = false

        @objc func pan(_ pan: UIPanGestureRecognizer) {
            let moved = pan.translation(in:pan.view?.window)
            let inward = fromRight ? -moved.x : moved.x
            switch pan.state {
            case .changed:
                if !fired, inward > 34, inward > abs(moved.y) { fired = true; act() }
            case .ended:
                // A quick flick counts too.
                let speed = pan.velocity(in:pan.view?.window).x * (fromRight ? -1 : 1)
                if !fired, inward + speed * 0.15 > 90, abs(moved.y) < 60 { act() }
                fired = false
            case .cancelled, .failed:
                fired = false
            default:
                break
            }
        }
    }
}

struct Press: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .opacity(configuration.isPressed ? 0.45 : 1)
    }
}

struct Home: View {
    @EnvironmentObject var choices: Choices
    @EnvironmentObject var updates: Updates
    let open: (Site?,String?) -> Void
    @State private var filters: Site?
    @State private var showOffline = false
    @State private var settings = UserDefaults.standard.bool(forKey:"settings")

    var body: some View {
        ScrollView {
            VStack(alignment:.leading,spacing:0) {
                HStack(spacing:10) {
                    Image("Mark").resizable().frame(width:30,height:30).clipShape(RoundedRectangle(cornerRadius:7,style:.continuous)).accessibilityHidden(true)
                    Text("Quiet Feed").font(.strong(17))
                    Spacer()
                    Button { showOffline = true } label: {
                        Image(systemName:"arrow.down.circle").font(.system(size:21)).frame(width:44,height:44)
                    }.accessibilityLabel("Offline downloads")
                    Button { settings = true } label: { Text("Settings").font(.plain(17)).underline(color:.rule).frame(minHeight:44) }
                }
                if let version = updates.available { update(version).padding(.top,14) }
                top.padding(.top,40).padding(.bottom,38)
                ForEach(Site.all) { row($0) }
                Rule()
            }.padding(.horizontal,20).padding(.vertical,8)
        }
        .foregroundColor(.words)
        .background(Color.page.ignoresSafeArea())
        .buttonStyle(Press())
        .toolbar(.hidden,for:.navigationBar)
        .sheet(isPresented:$showOffline) { OfflineView() }
        .sheet(item:$filters) { Controls(site:$0) }
        .sheet(isPresented:$settings) { SettingsView() }
    }

    @ViewBuilder private var top: some View {
        if let site = choices.favourite {
            VStack(alignment:.leading,spacing:0) {
                Button { open(site,nil) } label: {
                    VStack(alignment:.leading,spacing:6) {
                        Text("Most used").font(.plain(17)).foregroundColor(.soft)
                        Text(site.name).font(.loud(60)).tracking(-1.8).lineLimit(1).minimumScaleFactor(0.5)
                    }.frame(maxWidth:.infinity,alignment:.leading).contentShape(Rectangle())
                }
                HStack(spacing:10) {
                    ForEach(site.links.filter { $0[1] != "/" },id:\.self) { link in
                        Button { open(site,link[1]) } label: {
                            Text(link[0]).font(.strong(16)).padding(.horizontal,16).frame(minHeight:46)
                                .overlay { RoundedRectangle(cornerRadius:8).stroke(Color.words,lineWidth:1.5) }
                        }
                    }
                }.padding(.top,20)
            }
        } else {
            VStack(alignment:.leading,spacing:12) {
                Text("Pick an app.").font(.loud(44)).tracking(-1.2).minimumScaleFactor(0.6).lineLimit(1)
                Text("The one you open most goes up here.").font(.plain(18)).foregroundColor(.soft)
            }
        }
    }

    private func row(_ site: Site) -> some View {
        let count = choices.settings(for:site).values.filter { $0 }.count
        return HStack(spacing:0) {
            Button { open(site,nil) } label: {
                HStack(spacing:16) {
                    Logo(site:site,size:34)
                    Text(site.name).font(.strong(21))
                    Spacer(minLength:0)
                }.frame(minHeight:68).contentShape(Rectangle())
            }
            Button { filters = site } label: {
                Text(count == 1 ? "1 filter" : "\(count) filters").font(.plain(16)).foregroundColor(.soft)
                    .underline(color:.rule).frame(minHeight:68).padding(.leading,16).contentShape(Rectangle())
            }.accessibilityLabel("\(site.name), \(count) filters on. Change filters")
        }.overlay(alignment:.top) { Rule() }
    }

    private func update(_ version: String) -> some View {
        HStack {
            Text("Version \(version) is ready").font(.plain(17))
            Spacer()
            Button { updates.install() } label: { Text("Update").font(.strong(17)).underline().frame(minHeight:50).padding(.leading,20) }
        }
        .foregroundColor(.page).padding(.horizontal,16)
        .background(Color.words,in:RoundedRectangle(cornerRadius:8))
    }
}

extension Updates {
    /// iOS does not let an app replace itself. Hand the new version to the
    /// store that can, or show the release page when neither is installed.
    func install() {
        let app = UIApplication.shared
        app.open(URL(string:"altstore://install?url=" + Distribution.ipa)!) { done in
            guard !done else { return }
            app.open(URL(string:"sidestore://install?url=" + Distribution.ipa)!) { done in
                if !done { app.open(Distribution.release) }
            }
        }
    }
}

/// Everything in one place: jump to another app, and filter this one.
struct Controls: View {
    let site: Site
    @AppStorage("directMusicTaps") private var directMusicTaps = true
    var browser: Browser?
    var switchMusicSession: (() -> Void)?
    @State private var showOffline = false
    var go: ((Site?,String?) -> Void)?
    @EnvironmentObject private var choices: Choices

    var body: some View {
        let total = site.rules.count
        let off = choices.settings(for:site).values.filter { $0 }.count
        ScrollView {
            VStack(alignment:.leading,spacing:0) {
                if go != nil { switcher.padding(.bottom,30) }
                // The name gets quieter as you switch things off, like the website.
                Text(site.name).font(.dial(54,quiet:Double(off) / Double(max(total,1))))
                    .tracking(-1.4).lineLimit(1).minimumScaleFactor(0.5).accessibilityAddTraits(.isHeader)
                    .animation(.easeInOut(duration:0.3),value:off)
                HStack {
                    Text(off == total ? "All quiet" : "\(total - off) still showing").font(.plain(17)).foregroundColor(.soft)
                    Spacer()
                    Button {
                        if off == total { choices.reset(site) } else { choices.setAll(site,true) }
                    } label: {
                        Text(off == total ? "Reset" : "Switch all off").font(.plain(17)).underline(color:.rule).frame(minHeight:44)
                    }
                }
                if browser != nil && site.root == "youtube.com" {
                    Button { showOffline = true } label: {
                        Label("Offline downloads",systemImage:"arrow.down.circle").font(.strong(17)).frame(minHeight:48)
                    }
                }
                if site.id == "ytmusic" {
                    Toggle("Direct taps",isOn:$directMusicTaps)
                        .tint(.switchedOn).frame(minHeight:52)
                    Text("Activate Music controls as soon as you lift your finger. Turn off to use the website’s own touch handling.")
                        .font(.plain(15)).foregroundColor(.soft)
                }
                if let browser, site.id == "ytmusic", let switchMusicSession {
                    Button(action:switchMusicSession) {
                        Label(browser.temporaryMusic ? "Return to saved session" : "Try a fresh Music session",
                              systemImage:"arrow.clockwise").font(.strong(17)).frame(minHeight:44)
                    }
                    Text(browser.temporaryMusic
                         ? "Music is using temporary site data. Returning discards this session."
                         : "If taps stop working, reopen Music signed out. Your usual sign-in stays saved.")
                        .font(.plain(15)).foregroundColor(.soft)
                }
                ForEach(site.groups,id:\.name) { group in
                    Text(group.name).font(.strong(15)).foregroundColor(.soft).padding(.top,22).padding(.bottom,4)
                    ForEach(group.items) { rule in
                        Toggle(isOn:choices.binding(site,rule)) { Text(rule.label).font(.plain(18)) }
                            .tint(.switchedOn).frame(minHeight:54)
                            .overlay(alignment:.top) { Rule() }
                            .accessibilityHint(rule.note)
                    }
                    Rule()
                }
            }.padding(.horizontal,20).padding(.top,24).padding(.bottom,16)
        }
        .foregroundColor(.words)
        .background(Color.page.ignoresSafeArea())
        .buttonStyle(Press())
        .sheet(isPresented:$showOffline) { OfflineView(browser:browser) }
        .presentationDetents([.fraction(0.7),.large])
        .presentationDragIndicator(.visible)
    }

    private var switcher: some View {
        HStack(alignment:.top,spacing:0) {
            spot("Home",selected:false) { go?(nil,nil) } icon: { Image(systemName:"house.fill").font(.system(size:22)).frame(width:34,height:34) }
            ForEach(Site.all) { other in
                spot(other.label,selected:other.id == site.id) { go?(other,nil) } icon: { Logo(site:other,size:34) }
            }
        }
    }

    private func spot<Icon:View>(_ name:String, selected:Bool, action:@escaping () -> Void, @ViewBuilder icon:() -> Icon) -> some View {
        Button(action:action) {
            VStack(spacing:6) {
                icon()
                Text(name).font(selected ? .strong(11) : .plain(11)).lineLimit(1).minimumScaleFactor(0.7)
                    .foregroundColor(selected ? .words : .soft)
                (selected ? Color.words : .clear).frame(height:3)
            }.frame(maxWidth:.infinity).padding(.horizontal,1).contentShape(Rectangle())
        }
        .accessibilityLabel(name).accessibilityAddTraits(selected ? .isSelected : [])
    }
}

extension UIColor {
    var isDark: Bool {
        var white: CGFloat = 1
        getWhite(&white,alpha:nil)
        return white < 0.5
    }
}

struct Reader: View {
    @ObservedObject var browser: Browser
    let go: (Site?,String?) -> Void
    @EnvironmentObject private var choices: Choices
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver
    @AppStorage("showSiteMenuButton") private var showButton = false
    @AppStorage("hasSeenSiteMenuTip") private var seenTip = false
    @State private var showTip = false
    @State private var showMenu = UserDefaults.standard.bool(forKey:"menu")
    @State private var adsBefore: Bool?
    @State private var next: (() -> Void)?

    @AppStorage("directMusicTaps") private var directMusicTaps = true
    private var settings: [String:Bool] {
        var values = choices.settings(for:browser.site)
        if browser.site.id == "ytmusic" { values["directTaps"] = directMusicTaps }
        return values
    }
    private var needsButton: Bool {
        showButton || voiceOver || UIAccessibility.isSwitchControlRunning
    }

    var body: some View {
        VStack(spacing: 0) {
            // Identify a separate sign-in provider without putting an address
            // field on the site itself.
            if !browser.address.isEmpty && !browser.site.owns(host: browser.address) {
                Label(browser.address, systemImage:"lock.fill")
                    .font(.caption).padding(6).frame(maxWidth:.infinity).background(.thinMaterial)
            }
            Page(web:browser.web, onGesture:handle, keepsPlaying:browser.site.id == "ytmusic",
                 useWebViewGestures:browser.site.id != "ytmusic")
                .frame(maxWidth:.infinity,maxHeight:.infinity)
                .overlay {
                    if let failure = browser.failure {
                        VStack(alignment:.leading,spacing:14) {
                            Text("This page didn’t open.").font(.loud(34)).tracking(-0.8)
                            Text(failure).font(.plain(17)).foregroundColor(.soft)
                            HStack(spacing:22) {
                                Button { browser.reload() } label: {
                                    Text("Try again").font(.strong(17)).foregroundColor(.page).padding(.horizontal,20).frame(minHeight:50)
                                        .background(Color.words,in:RoundedRectangle(cornerRadius:8))
                                }
                                Button { go(nil,nil) } label: { Text("Go home").font(.plain(17)).underline().frame(minHeight:50) }
                            }.padding(.top,8)
                        }.padding(20).frame(maxWidth:.infinity,maxHeight:.infinity,alignment:.leading).foregroundColor(.words).background(Color.page)
                    }
                }
                .overlay(alignment:.leading) { EdgeSwipe(fromRight:false) { handle(browser.web.canGoBack ? .back : .allSites) } }
                .overlay(alignment:.trailing) { if !needsButton && !showTip { EdgeSwipe(fromRight:true) { handle(.menu) } } }
                .overlay(alignment:.trailing) {
                    if needsButton {
                        Button { handle(.menu) } label: {
                            Mascot(size:38).frame(width:50,height:50)
                                .background(Color.coral,in:RoundedRectangle(cornerRadius:17,style:.continuous))
                                .padding(.trailing,4).contentShape(Rectangle())
                        }.accessibilityLabel("Quiet Feed menu")
                    } else if showTip {
                        Button { handle(.menu) } label: {
                            Text("Swipe in from this edge for\nfilters and your other apps").multilineTextAlignment(.leading)
                                .font(.strong(16)).foregroundColor(.page).padding(16)
                                .background(Color.words,in:RoundedRectangle(cornerRadius:8))
                        }.padding(.trailing,10).transition(.move(edge:.trailing).combined(with:.opacity))
                    }
                }
        }
        .background { PageEdges(color:browser.pageColor) }
        .toolbar(.hidden,for:.navigationBar)
        .onAppear {
            browser.start(settings)
            browser.configure(settings)
        }
        // The page behind the menu changes as each filter is tapped.
        .onChange(of:settings) { browser.configure($0) }
        .task {
            guard !seenTip, !needsButton else { return }
            do {
                try await Task.sleep(nanoseconds:700_000_000)
                guard !showMenu, !seenTip else { return }
                withAnimation(.spring()) { showTip = true }
                try await Task.sleep(nanoseconds:5_000_000_000)
                seenTip = true
                withAnimation { showTip = false }
            } catch { showTip = false }
        }
        .sheet(isPresented:$showMenu,onDismiss:{
            let action = next
            next = nil
            if let action { action() }
            // Network rules only take effect on a fresh load.
            else if let adsBefore, adsBefore != settings["ads"] { browser.reload() }
            adsBefore = nil
        }) {
            Controls(site:browser.site,browser:browser,switchMusicSession:{
                next = {
                    Pool.shared.switchMusicSession(browser)
                    go(browser.site,nil)
                }
                showMenu = false
            }) { site,path in
                if let site, site.id == browser.site.id { next = { browser.goHome() } }
                else { next = { go(site,path) } }
                showMenu = false
            }
        }
        .modifier(Outside(browser:browser))
    }

    private func handle(_ action: SiteGesture) {
        switch action {
        case .menu:
            seenTip = true
            showTip = false
            adsBefore = settings["ads"]
            showMenu = true
        case .back: browser.web.goBack()
        case .allSites: go(nil,nil)
        }
    }
}

struct SettingsView: View {
    @EnvironmentObject var updates:Updates
    @State private var clear = false
    @AppStorage("showSiteMenuButton") private var showButton = false
    @State private var copied = false

    var body: some View {
        ScrollView {
            VStack(alignment:.leading,spacing:0) {
                Text("Settings").font(.loud(34)).tracking(-0.8).padding(.bottom,16).accessibilityAddTraits(.isHeader)
                Toggle(isOn:$showButton) { Text("Show menu button").font(.plain(18)) }
                    .tint(.switchedOn).frame(minHeight:56).overlay(alignment:.top) { Rule() }
                if let version = updates.available { line("Update to \(version)") { updates.install() } }
                else { line(updates.checking ? "Checking…" : "Check for updates") { Task { await updates.check(manual:true) } } }
                line(copied ? "Source URL copied" : "Copy AltStore or SideStore source") {
                    UIPasteboard.general.string = Distribution.source.absoluteString
                    copied = true
                }
                line("Star Quiet Feed on GitHub") { UIApplication.shared.open(Distribution.repo) }
                line("Clear website data",color:Color(hex:"D7263D")) { clear = true }
                Rule()
                VStack(alignment:.leading,spacing:12) {
                    Text("Inside an app, swipe in from the right edge for filters and your other apps. Swipe in from the left to go back. Pull down to refresh.")
                    Text("Version \(Distribution.version), build \(Distribution.build). Quiet Feed checks GitHub for updates once a day. The daily total shows how many people use it, with nothing about you.")
                }.font(.plain(15)).foregroundColor(.soft).padding(.top,18)
            }.padding(20).padding(.top,12)
        }
        .foregroundColor(.words)
        .background(Color.page.ignoresSafeArea())
        .buttonStyle(Press())
        .presentationDetents([.fraction(0.75),.large])
        .presentationDragIndicator(.visible)
        .confirmationDialog("Clear cookies and site data for every app?",isPresented:$clear,titleVisibility:.visible) {
            Button("Clear and sign out",role:.destructive) {
                Pool.shared.empty()
                WKWebsiteDataStore.default().removeData(ofTypes:WKWebsiteDataStore.allWebsiteDataTypes(),modifiedSince:.distantPast) {}
            }
        } message: { Text("This signs you out of every app in Quiet Feed. Your filters stay as they are.") }
        .alert(item:$updates.notice) { Alert(title:Text($0.title),message:Text($0.text)) }
    }

    private func line(_ text: String, color: Color = .words, action: @escaping () -> Void) -> some View {
        Button(action:action) {
            Text(text).font(.plain(18)).foregroundColor(color).frame(maxWidth:.infinity,minHeight:56,alignment:.leading).contentShape(Rectangle())
        }.overlay(alignment:.top) { Rule() }
    }
}
