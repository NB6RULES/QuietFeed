import SwiftUI
import WebKit

extension Color {
    static let coral = Color(hex:"FF5633")
    static let sun = Color(hex:"FFD045")
    static let ink = Color(hex:"1D1638")
    static let backdrop = Color(uiColor:UIColor { $0.userInterfaceStyle == .dark ? UIColor(Color(hex:"120D22")) : UIColor(Color(hex:"F5F3FB")) })
    static let card = Color(uiColor:UIColor { $0.userInterfaceStyle == .dark ? UIColor(Color(hex:"241C3F")) : .white })
}

@main
struct QuietFeedApp: App {
    @StateObject private var choices = Choices()
    @StateObject private var updates = Updates()
    @Environment(\.scenePhase) private var phase

    var body: some Scene {
        WindowGroup {
            Root()
                .environmentObject(choices)
                .environmentObject(updates)
                .tint(.coral)
                .task { await updates.check() }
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
    @State private var route: [Route] = []

    var body: some View {
        NavigationStack(path:$route) {
            Home(open:show)
                .navigationDestination(for:Route.self) { item in
                    Reader(browser:Pool.shared.browser(for:Site.find(item.site)!,path:nil),go:show)
                        .id(item.id)
                }
        }
        .onAppear {
            // Lets the build check photograph a screen. Example: -open youtube
            if route.isEmpty, let id = UserDefaults.standard.string(forKey:"open"), let site = Site.find(id) { show(site,nil) }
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

struct Squish: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.95 : 1)
            .animation(.spring(response:0.25,dampingFraction:0.55),value:configuration.isPressed)
    }
}

struct Home: View {
    @EnvironmentObject var choices: Choices
    @EnvironmentObject var updates: Updates
    let open: (Site?,String?) -> Void
    @State private var filters: Site?
    @State private var settings = false

    var body: some View {
        ScrollView {
            VStack(alignment:.leading,spacing:16) {
                HStack(spacing:10) {
                    Mascot(size:50)
                        .padding(6)
                        .background(LinearGradient(colors:[Color(hex:"FF8A3D"),Color(hex:"FF4B2E")],startPoint:.topLeading,endPoint:.bottomTrailing),
                                    in:RoundedRectangle(cornerRadius:19,style:.continuous))
                    Text("Quiet Feed").font(.system(size:30,weight:.heavy,design:.rounded))
                        .minimumScaleFactor(0.7).lineLimit(1)
                    Spacer()
                    Button { settings = true } label: {
                        Image(systemName:"gearshape.fill").font(.title3).frame(width:46,height:46).background(Color.card,in:Circle())
                    }.accessibilityLabel("Settings")
                }
                if let version = updates.available { update(version) }
                if let site = choices.favourite { banner(site) } else {
                    Text("Pick an app to get going. The one you use most will land up here.")
                        .font(.system(.title3,design:.rounded).weight(.semibold))
                        .foregroundStyle(.secondary).padding(.vertical,8)
                }
                LazyVGrid(columns:[GridItem(.adaptive(minimum:150),spacing:12)],spacing:12) {
                    ForEach(Site.all) { tile($0) }
                }
            }.padding(.horizontal,18).padding(.vertical,12)
        }
        .background(Color.backdrop.ignoresSafeArea())
        .buttonStyle(Squish())
        .toolbar(.hidden,for:.navigationBar)
        .sheet(item:$filters) { Controls(site:$0) }
        .sheet(isPresented:$settings) { SettingsView() }
    }

    private func hidden(_ site: Site) -> String {
        let count = choices.settings(for:site).values.filter { $0 }.count
        return count == 0 ? "Nothing filtered" : "\(count) filter\(count == 1 ? "" : "s") on"
    }

    private func banner(_ site: Site) -> some View {
        VStack(alignment:.leading,spacing:16) {
            Button { open(site,nil) } label: {
                VStack(alignment:.leading,spacing:2) {
                    Text("Your most used").font(.system(.subheadline,design:.rounded).weight(.semibold)).opacity(0.9)
                    Text(site.name).font(.system(size:38,weight:.heavy,design:.rounded))
                }.frame(maxWidth:.infinity,alignment:.leading).contentShape(Rectangle())
            }
            HStack(spacing:8) {
                ForEach(site.links.filter { $0[1] != "/" },id:\.self) { link in
                    Button { open(site,link[1]) } label: {
                        Text(link[0]).font(.system(.subheadline,design:.rounded).weight(.bold)).foregroundColor(.ink)
                            .padding(.horizontal,16).frame(minHeight:44).background(Color.white,in:Capsule())
                    }
                }
            }
        }
        .padding(20).foregroundColor(.white)
        .background(alignment:.trailing) {
            Image(systemName:site.symbol).font(.system(size:150,weight:.bold)).foregroundColor(.white.opacity(0.16))
                .rotationEffect(.degrees(-12)).offset(x:34,y:14).accessibilityHidden(true)
        }
        .background(site.gradient)
        .clipShape(RoundedRectangle(cornerRadius:30,style:.continuous))
    }

    private func tile(_ site: Site) -> some View {
        Button { open(site,nil) } label: {
            VStack(alignment:.leading,spacing:0) {
                Image(systemName:site.symbol).font(.system(size:22,weight:.bold)).foregroundColor(.white)
                    .frame(width:48,height:48).background(site.gradient,in:RoundedRectangle(cornerRadius:16,style:.continuous))
                Spacer(minLength:18)
                Text(site.name).font(.system(.title3,design:.rounded).weight(.bold))
                Text(hidden(site)).font(.system(.footnote,design:.rounded)).foregroundStyle(.secondary)
            }
            .padding(16).frame(maxWidth:.infinity,minHeight:136,alignment:.leading)
            .background(Color.card,in:RoundedRectangle(cornerRadius:26,style:.continuous))
            .contentShape(Rectangle())
        }
        .overlay(alignment:.topTrailing) {
            Button { filters = site } label: {
                Image(systemName:"slider.horizontal.3").font(.system(size:17,weight:.semibold)).foregroundStyle(.secondary)
                    .frame(width:48,height:48).contentShape(Rectangle())
            }.padding(6).accessibilityLabel("\(site.name) filters")
        }
    }

    private func update(_ version: String) -> some View {
        HStack {
            Text("Version \(version) is ready").font(.system(.headline,design:.rounded))
            Spacer()
            Button { updates.install() } label: {
                Text("Update").font(.system(.subheadline,design:.rounded).weight(.bold)).foregroundColor(.white)
                    .padding(.horizontal,18).frame(minHeight:44).background(Color.ink,in:Capsule())
            }
        }
        .foregroundColor(.ink).padding(.leading,18).padding(8)
        .background(Color.sun,in:RoundedRectangle(cornerRadius:26,style:.continuous))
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
    var go: ((Site?,String?) -> Void)?
    @EnvironmentObject private var choices: Choices

    var body: some View {
        ScrollView {
            VStack(alignment:.leading,spacing:18) {
                if go != nil { switcher }
                HStack {
                    Text("\(site.name) filters").font(.system(.title2,design:.rounded).weight(.heavy)).accessibilityAddTraits(.isHeader)
                    Spacer()
                    Button("Reset") { choices.reset(site) }
                        .font(.system(.subheadline,design:.rounded).weight(.semibold)).foregroundStyle(.secondary)
                        .frame(minWidth:44,minHeight:44)
                        .accessibilityLabel("Reset \(site.name) filters")
                }
                LazyVGrid(columns:[GridItem(.adaptive(minimum:150),spacing:10)],spacing:10) {
                    ForEach(site.rules) { toggle($0) }
                }
            }.padding(.horizontal,18).padding(.top,26).padding(.bottom,16)
        }
        .background(Color.backdrop.ignoresSafeArea())
        .buttonStyle(Squish())
        .presentationDetents([.fraction(0.66),.large])
        .presentationDragIndicator(.visible)
    }

    private var switcher: some View {
        HStack(spacing:0) {
            spot("Home",selected:false) { go?(nil,nil) } icon: {
                Image(systemName:"house.fill").foregroundColor(.ink).frame(width:44,height:44)
                    .background(Color.sun,in:RoundedRectangle(cornerRadius:15,style:.continuous))
            }
            ForEach(Site.all) { other in
                spot(other.name,selected:other.id == site.id) { go?(other,nil) } icon: {
                    Image(systemName:other.symbol).foregroundColor(.white).frame(width:44,height:44)
                        .background(other.gradient,in:RoundedRectangle(cornerRadius:15,style:.continuous))
                }
            }
        }
    }

    private func spot<Icon:View>(_ name:String, selected:Bool, action:@escaping () -> Void, @ViewBuilder icon:() -> Icon) -> some View {
        Button(action:action) {
            icon().font(.system(size:18,weight:.bold)).padding(3)
                .overlay { if selected { RoundedRectangle(cornerRadius:18,style:.continuous).stroke(Color.coral,lineWidth:3) } }
                .frame(maxWidth:.infinity)
        }
        .accessibilityLabel(name).accessibilityAddTraits(selected ? .isSelected : [])
    }

    private func toggle(_ rule: Site.Rule) -> some View {
        let value = choices.binding(site,rule)
        let on = value.wrappedValue
        return Button {
            UIImpactFeedbackGenerator(style:.light).impactOccurred()
            withAnimation(.spring(response:0.3,dampingFraction:0.7)) { value.wrappedValue.toggle() }
        } label: {
            HStack(spacing:8) {
                Text(rule.label).font(.system(.subheadline,design:.rounded).weight(.semibold)).multilineTextAlignment(.leading)
                Spacer(minLength:0)
                Image(systemName:on ? "checkmark.circle.fill" : "circle").font(.title3).opacity(on ? 1 : 0.35)
            }
            .foregroundColor(on ? .ink : .primary)
            .padding(.horizontal,14).padding(.vertical,9).frame(maxWidth:.infinity,minHeight:58)
            .background(on ? Color.sun : Color.card,in:RoundedRectangle(cornerRadius:19,style:.continuous))
        }
        .accessibilityLabel(rule.label).accessibilityValue(on ? "On" : "Off").accessibilityHint(rule.note)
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

    private var settings: [String:Bool] { choices.settings(for:browser.site) }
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
            Page(web:browser.web, onGesture:handle)
                .frame(maxWidth:.infinity,maxHeight:.infinity)
                .overlay {
                    if let failure = browser.failure {
                        VStack(spacing:14) {
                            Mascot(size:96)
                            Text("Couldn’t open this page").font(.system(.title2,design:.rounded).weight(.heavy))
                            Text(failure).font(.subheadline).multilineTextAlignment(.center)
                            Button("Try again") { browser.reload() }.buttonStyle(.borderedProminent)
                            Button("Go home") { go(nil,nil) }
                        }.padding().frame(maxWidth:.infinity,maxHeight:.infinity).background(Color.backdrop)
                    }
                }
                .overlay(alignment:.trailing) {
                    if needsButton {
                        Button { handle(.menu) } label: {
                            Mascot(size:38).frame(width:50,height:50)
                                .background(Color.coral,in:RoundedRectangle(cornerRadius:17,style:.continuous))
                                .padding(.trailing,4).contentShape(Rectangle())
                        }.accessibilityLabel("Quiet Feed menu")
                    } else if showTip {
                        Button { handle(.menu) } label: {
                            HStack(spacing:10) {
                                Image(systemName:"arrow.left")
                                Text("Swipe in from here for\nfilters and your other apps").multilineTextAlignment(.leading)
                            }
                            .font(.system(.subheadline,design:.rounded).weight(.bold)).foregroundColor(.ink)
                            .padding(.horizontal,16).padding(.vertical,12)
                            .background(Color.sun,in:RoundedRectangle(cornerRadius:20,style:.continuous))
                        }.padding(.trailing,10).transition(.move(edge:.trailing).combined(with:.opacity))
                    }
                }
        }
        .background(Color.backdrop.ignoresSafeArea())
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
            Controls(site:browser.site) { site,path in
                if let site, site.id == browser.site.id { next = { browser.goHome() } }
                else { next = { go(site,path) } }
                showMenu = false
            }
        }
        .alert("Open outside Quiet Feed?",isPresented:Binding(get:{ browser.external != nil },set:{ if !$0 { browser.external = nil } })) {
            if let url = browser.external { Link("Open link",destination:url) }
            Button("Cancel",role:.cancel) {}
        } message: { Text(browser.external?.host ?? "") }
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
    @Environment(\.dismiss) private var dismiss
    @State private var clear = false
    @AppStorage("showSiteMenuButton") private var showButton = false
    @State private var copied = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Toggle("Show menu button",isOn:$showButton)
                } footer: {
                    Text("Swipe in from the right edge for filters and your other apps, or turn this on to keep a button there. Swipe in from the left edge to go back. Pull down to refresh.")
                }
                Section {
                    Button(updates.checking ? "Checking…" : "Check for updates") { Task { await updates.check(manual:true) } }.disabled(updates.checking)
                    if let version = updates.available { Button("Update to \(version)") { updates.install() } }
                    Button(copied ? "Source URL copied" : "Copy AltStore / SideStore source") {
                        UIPasteboard.general.string = Distribution.source.absoluteString
                        copied = true
                    }
                    Link("Star Quiet Feed on GitHub",destination:Distribution.repo)
                } footer: {
                    Text("Version \(Distribution.version), build \(Distribution.build). Quiet Feed checks GitHub for updates when you open it, at most once an hour.")
                }
                Section {
                    Button("Clear website data",role:.destructive) { clear = true }
                } footer: {
                    Text("Signs you out of every app in Quiet Feed. Your filters stay as they are.")
                }
            }
            .navigationTitle("Settings").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement:.confirmationAction) { Button("Done") { dismiss() } } }
            .confirmationDialog("Clear cookies and site data for every app?",isPresented:$clear,titleVisibility:.visible) {
                Button("Clear and sign out",role:.destructive) {
                    Pool.shared.empty()
                    WKWebsiteDataStore.default().removeData(ofTypes:WKWebsiteDataStore.allWebsiteDataTypes(),modifiedSince:.distantPast) {}
                }
            }
            .alert(item:$updates.notice) { Alert(title:Text($0.title),message:Text($0.text)) }
        }
    }
}
