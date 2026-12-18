import SwiftUI
import WebKit

extension Color {
    static let pine = Color(red:0.045, green:0.225, blue:0.194)
    static let sprout = Color(red:0.73, green:0.97, blue:0.78)
    static let leaf = Color(red:0.08, green:0.56, blue:0.45)
}

@main
struct QuietFeedApp: App {
    @StateObject private var choices = Choices()
    @StateObject private var updates = Updates()
    @Environment(\.scenePhase) private var phase

    var body: some Scene {
        WindowGroup {
            Home()
                .environmentObject(choices)
                .environmentObject(updates)
                .tint(.leaf)
                .task { await updates.check() }
                .onChange(of:phase) { value in
                    if value == .active { Task { await updates.check() } }
                }
                .alert(item:$updates.notice) { item in
                    if item.available {
                        return Alert(title:Text(item.title),message:Text(item.text),
                          primaryButton:.default(Text("View release")) { UIApplication.shared.open(Distribution.release) },
                          secondaryButton:.cancel(Text("Later")))
                    }
                    return Alert(title:Text(item.title),message:Text(item.text),dismissButton:.default(Text("OK")))
                }
        }
    }
}

struct Home: View {
    @EnvironmentObject var choices: Choices
    private let youtube = Site.all[0]
    @State private var selected: Site?
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment:.leading,spacing:18) {
                    HStack(spacing:12) {
                        Image("Mark").resizable().frame(width:44,height:44).clipShape(RoundedRectangle(cornerRadius:13))
                        Text("Quiet Feed").font(.system(size:29,weight:.bold,design:.rounded)).tracking(-1)
                        Spacer()
                        NavigationLink { SettingsView() } label: {
                            Image(systemName:"gearshape").font(.title3).frame(width:44,height:44).background(Color(uiColor:.secondarySystemGroupedBackground),in:Circle())
                        }.accessibilityLabel("Settings")
                    }
                    hero
                    Text("More sites").font(.title3.bold()).padding(.top,6)
                    VStack(spacing:0) {
                        ForEach(Array(Site.all.dropFirst())) { site in
                            HStack(spacing:0) {
                                NavigationLink { Reader(site:site) } label: {
                                    HStack(spacing:13) {
                                        Image(systemName:site.symbol).font(.title3).foregroundColor(site.color)
                                            .frame(width:43,height:43).background(site.color.opacity(0.10),in:RoundedRectangle(cornerRadius:13))
                                        VStack(alignment:.leading,spacing:3) {
                                            Text(site.name).font(.headline)
                                            Text(summary(site)).font(.subheadline).foregroundStyle(.secondary).lineLimit(2)
                                        }
                                        Spacer()
                                    }.padding(.vertical,13).contentShape(Rectangle())
                                }
                                filterButton(site)
                            }
                            if site.id != Site.all.last?.id { Divider().padding(.leading,56) }
                        }
                    }.padding(.horizontal,15).background(Color(uiColor:.secondarySystemGroupedBackground),in:RoundedRectangle(cornerRadius:23))
                    Text("Quiet Feed \(Distribution.version)  ·  Build \(Distribution.build)").font(.caption).foregroundStyle(.secondary).frame(maxWidth:.infinity)
                }.padding(.horizontal,18).padding(.vertical,16)
            }
            .background((scheme == .dark ? Color(uiColor:.systemGroupedBackground) : Color(red:0.94,green:0.96,blue:0.95)).ignoresSafeArea())
            .buttonStyle(.plain)
            .toolbar(.hidden,for:.navigationBar)
            .sheet(item:$selected) { site in FilterSheet(site:site) }
        }
    }

    private func summary(_ site:Site) -> String {
        let p = choices.settings(for:site)
        let count = p.values.filter { $0 }.count
        if count == 0 { return "No filters active" }
        let labels = [("reels","Reels hidden"),("shorts","Shorts hidden"),("foryou","For You hidden"),("explore","Explore hidden"),("popular","Popular hidden"),("home","Home hidden")]
        if let active = labels.first(where:{ p[$0.0] == true }) {
            return active.1 + (p["ads"] == true ? " · Ad blocker on" : "")
        }
        return count == 1 ? "1 active filter" : "\(count) active filters"
    }

    private func filterButton(_ site:Site) -> some View {
        Button { selected = site } label: {
            Image(systemName:"slider.horizontal.3").font(.system(size:18,weight:.medium))
                .frame(width:44,height:44).contentShape(Rectangle())
        }.accessibilityLabel("\(site.name) filters")
    }

    private var hero: some View {
        VStack(alignment:.leading,spacing:18) {
            HStack {
                Text("QUICK ACCESS").font(.caption.bold()).tracking(1.5).foregroundColor(.sprout)
                Spacer()
                filterButton(youtube).background(Color.white.opacity(0.12),in:Circle())
            }
            NavigationLink { Reader(site:youtube) } label: {
                VStack(alignment:.leading,spacing:5) {
                    HStack(spacing:10) {
                        Image(systemName:"play.rectangle.fill").foregroundColor(.sprout)
                        Text("YouTube").tracking(-0.8)
                        Spacer()
                        Image(systemName:"arrow.up.right").font(.title3)
                    }.font(.system(size:29,weight:.bold))
                    Text(summary(youtube)).font(.subheadline).foregroundColor(.white.opacity(0.85))
                }.contentShape(Rectangle())
            }
            NavigationLink { Reader(site:youtube,path:"/feed/subscriptions") } label: {
                Label("Subscriptions",systemImage:"rectangle.stack.fill").font(.headline)
                    .frame(maxWidth:.infinity,minHeight:48).foregroundColor(.pine).background(Color.sprout,in:Capsule())
            }
        }.padding(20).foregroundColor(.white)
        .background {
            ZStack {
                LinearGradient(colors:[.pine,Color(red:0.04,green:0.33,blue:0.29)],startPoint:.leading,endPoint:.trailing)
                ForEach(0..<5,id:\.self) { i in
                    Circle().stroke(Color.sprout.opacity(0.12),lineWidth:1.5).scaleEffect(0.50 + CGFloat(i)*0.20).offset(x:136,y:5)
                }
            }
        }.clipShape(RoundedRectangle(cornerRadius:26))
    }
}

struct FilterSheet: View {
    let site:Site
    @EnvironmentObject var choices:Choices
    @Environment(\.dismiss) var dismiss

    var body: some View {
        NavigationStack {
            Form {
                ForEach(site.groups,id:\.name) { group in
                    Section(group.name) {
                        ForEach(group.items) { item in
                            Toggle(isOn:choices.binding(site,item)) {
                                VStack(alignment:.leading,spacing:4) {
                                    Text(item.label)
                                    if !item.note.isEmpty { Text(item.note).font(.caption).foregroundStyle(.secondary) }
                                }.padding(.vertical,3)
                            }.tint(.leaf)
                        }
                    }
                }
                Section {
                    Button("Restore \(site.name) defaults") { choices.reset(site) }
                } footer: {
                    Text("Changes are saved on this iPhone. Reload the site to reapply network rules. Some video ads can still play.")
                }
            }.navigationTitle(site.name + " filters").navigationBarTitleDisplayMode(.inline)
                .toolbar { ToolbarItem(placement:.confirmationAction) { Button("Done") { dismiss() } } }
        }.presentationDragIndicator(.visible)
    }
}

struct Reader: View {
    @StateObject private var browser: Browser
    @EnvironmentObject private var choices: Choices
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver
    @AppStorage("showSiteMenuButton") private var showButton = false
    @AppStorage("hasSeenSiteMenuTip") private var seenTip = false
    @State private var showTip = false
    @State private var showMenu = false
    @State private var returnHome = false

    init(site: Site, path: String = "/") {
        _browser = StateObject(wrappedValue:Browser(site:site,startURL:site.url(path)))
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
            Page(web:browser.web, onGesture:handle)
                .frame(maxWidth:.infinity,maxHeight:.infinity)
                .overlay {
                    if let failure = browser.failure {
                        VStack(spacing:15) {
                            Image(systemName:"wifi.exclamationmark").font(.largeTitle)
                            Text("Couldn’t open this page").font(.headline)
                            Text(failure).font(.subheadline).multilineTextAlignment(.center)
                            Button("Try again") { browser.reload() }.buttonStyle(.borderedProminent)
                            Button("All sites") { dismiss() }
                        }.padding().frame(maxWidth:.infinity,maxHeight:.infinity).background(Color(uiColor:.systemBackground))
                    }
                }
                .overlay(alignment:.trailing) {
                    if needsButton {
                        Button { handle(.menu) } label: {
                            Image(systemName:"ellipsis.circle.fill").font(.title2)
                                .symbolRenderingMode(.hierarchical)
                                .foregroundStyle(.primary)
                                .background(.regularMaterial,in:Circle())
                                .frame(width:44,height:44).contentShape(Rectangle())
                        }.accessibilityLabel("Quiet Feed menu")
                    } else if showTip {
                        Button { handle(.menu) } label: {
                            HStack(spacing:10) {
                                Image(systemName:"arrow.left").foregroundColor(.sprout)
                                Text("Swipe in from the right edge\nfor filters and sites")
                                    .multilineTextAlignment(.leading)
                            }
                            .font(.subheadline.weight(.semibold)).foregroundColor(.white)
                            .padding(.horizontal,16).padding(.vertical,12)
                            .background(Color.pine,in:RoundedRectangle(cornerRadius:18))
                        }.padding(.trailing,10).transition(.opacity)
                    }
                }
        }
        .toolbar(.hidden,for:.navigationBar)
        .onAppear { browser.start(choices.settings(for:browser.site)) }
        .task {
            guard !seenTip, !needsButton else { return }
            do {
                try await Task.sleep(nanoseconds:700_000_000)
                guard !showMenu, !seenTip else { return }
                withAnimation { showTip = true }
                try await Task.sleep(nanoseconds:5_000_000_000)
                seenTip = true
                withAnimation { showTip = false }
            } catch { showTip = false }
        }
        .sheet(isPresented:$showMenu,onDismiss:{
            if returnHome { dismiss() }
            else { browser.configure(choices.settings(for:browser.site)) }
        }) {
            SiteMenu(browser:browser, returnHome:$returnHome)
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
            showMenu = true
        case .back: browser.web.goBack()
        case .allSites: dismiss()
        }
    }
}

struct SiteMenu: View {
    @ObservedObject var browser: Browser
    @Binding var returnHome: Bool
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var choices: Choices
    @State private var filters = false
    @State private var detent: PresentationDetent = .medium

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Button { filters = true } label: {
                        Label("Filters",systemImage:"slider.horizontal.3")
                    }
                    Button {
                        returnHome = true
                        dismiss()
                    } label: {
                        Label("All sites",systemImage:"square.grid.2x2")
                    }
                } footer: {
                    if browser.rulesFailed && choices.settings(for:browser.site)["ads"] == true {
                        Text("Network rules unavailable. Ad hiding is still on.")
                    }
                }
                Section {
                    HStack {
                        command("Back","chevron.left") { browser.web.goBack() }.disabled(!browser.back)
                        command("Forward","chevron.right") { browser.web.goForward() }.disabled(!browser.forward)
                        command("Reload","arrow.clockwise") { browser.reload() }
                    }.buttonStyle(.borderless)
                }
            }
            .navigationTitle(browser.site.name)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement:.confirmationAction) { Button("Done") { dismiss() } } }
        }
        .presentationDetents([.medium,.large], selection:$detent)
        .presentationDragIndicator(.visible)
        .sheet(isPresented:$filters,onDismiss:{
            browser.configure(choices.settings(for:browser.site))
            dismiss()
        }) {
            FilterSheet(site:browser.site)
        }
    }

    private func command(_ title:String,_ icon:String, action:@escaping () -> Void) -> some View {
        Button {
            action()
            dismiss()
        } label: {
            VStack(spacing:6) {
                Image(systemName:icon).font(.headline)
                Text(title).font(.caption)
            }.frame(maxWidth:.infinity,minHeight:52).contentShape(Rectangle())
        }
    }
}

struct SettingsView: View {
    @EnvironmentObject var updates:Updates
    @State private var clear = false
    @AppStorage("showSiteMenuButton") private var showButton = false
    @State private var copied = false
    @State private var selected:Site?

    var body: some View {
        Form {
            Section {
                Toggle("Show menu button",isOn:$showButton).tint(.leaf)
            } header: { Text("Navigation") } footer: {
                Text("Swipe in from the right edge for filters and sites. Swipe in from the left edge to go back. Turn this on to keep a small menu button at the side.")
            }
            Section("Filters") {
                ForEach(Site.all) { site in
                    Button { selected = site } label: {
                        HStack {
                            Label(site.name,systemImage:site.symbol).foregroundStyle(.primary)
                            Spacer()
                            Image(systemName:"slider.horizontal.3")
                        }
                    }
                }
            }
            Section {
                LabeledContent("Version",value:Distribution.version)
                LabeledContent("Build",value:Distribution.build)
                Button(updates.checking ? "Checking…" : "Check for updates") { Task { await updates.check(manual:true) } }.disabled(updates.checking)
                Button(copied ? "Source URL copied" : "Copy AltStore / SideStore source") {
                    UIPasteboard.general.string = Distribution.source.absoluteString
                    copied = true
                }
                Link("GitHub releases",destination:Distribution.release)
            } header: { Text("Quiet Feed") } footer: {
                Text("Quiet Feed checks GitHub for updates when you open the app, at most once per hour. Use your signing app to install updates.")
            }
            Section {
                Button("Clear website data",role:.destructive) { clear = true }
            } footer: {
                Text("Websites manage sign-in inside the browser. Some may restrict embedded sign-in. Clearing website data signs you out of all sites and keeps your filters.")
            }
        }.navigationTitle("Settings").toolbar(.visible,for:.navigationBar)
        .sheet(item:$selected) { FilterSheet(site:$0) }
        .confirmationDialog("Clear cookies and site data for every site?",isPresented:$clear,titleVisibility:.visible) {
            Button("Clear and sign out",role:.destructive) {
                WKWebsiteDataStore.default().removeData(ofTypes:WKWebsiteDataStore.allWebsiteDataTypes(),modifiedSince:.distantPast) {}
            }
        }
    }
}
