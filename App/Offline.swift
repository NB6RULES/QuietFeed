import AVKit
import SwiftUI
import WebKit
import YouTubeKit

struct OfflineItem: Identifiable {
    let id: String
    let title: String
    let music: Bool

    var name: String { id + (music ? ".m4a" : ".mp4") }
    var url: URL { OfflineLibrary.directory.appendingPathComponent(name) }
    var key: String { "offline." + name }
}

@MainActor final class OfflineLibrary: ObservableObject {
    nonisolated static let directory = URL.applicationSupportDirectory.appendingPathComponent("Offline")
    @Published private(set) var saved: [OfflineItem] = []
    @Published private(set) var current: OfflineItem?
    @Published private(set) var message = ""
    private var task: Task<Void,Never>?

    init() {
        let files = (try? FileManager.default.contentsOfDirectory(at:Self.directory,includingPropertiesForKeys:nil)) ?? []
        saved = files.compactMap { file -> OfflineItem? in
            guard ["mp4","m4a"].contains(file.pathExtension) else { return nil }
            let title = UserDefaults.standard.string(forKey:"offline." + file.lastPathComponent)
            let id = file.deletingPathExtension().lastPathComponent
            return OfflineItem(id:id,title:title ?? id,music:file.pathExtension == "m4a")
        }.sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
    }

    func remove(_ item: OfflineItem) {
        do {
            try FileManager.default.removeItem(at:item.url)
            UserDefaults.standard.removeObject(forKey:item.key)
            saved.removeAll { $0.name == item.name }
            message = ""
        } catch { message = "Couldn’t remove this download." }
    }

    func cancel() { task?.cancel() }

    func save(_ item: OfflineItem) {
        guard current == nil, !saved.contains(where:{ $0.name == item.name }) else { return }
        current = item
        message = "Preparing…"
        task = Task {
            defer { current = nil; task = nil }
            do {
                let streams = try await YouTube(videoID:item.id,methods:[.local]).streams
                    .filter { $0.isNativelyPlayable }
                let stream = item.music
                    ? streams.filterAudioOnly().filter { $0.fileExtension == .m4a }.highestAudioBitrateStream()
                    : streams.filterVideoAndAudio().filter { $0.fileExtension == .mp4 }.highestResolutionStream()
                guard let stream, stream.url.scheme == "https" else { throw URLError(.unsupportedURL) }
                try await stream.waitUntilAvailable()
                try Task.checkCancellation()
                message = "Downloading…"
                let (temp,response) = try await URLSession.shared.download(from:stream.url)
                defer { try? FileManager.default.removeItem(at:temp) }
                guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
                let asset = AVURLAsset(url:temp)
                let playable = try await asset.load(.isPlayable)
                let tracks = try await asset.load(.tracks)
                guard playable, tracks.contains(where:{ $0.mediaType == .audio }),
                      item.music || tracks.contains(where:{ $0.mediaType == .video })
                else { throw URLError(.cannotDecodeContentData) }
                try Task.checkCancellation()
                var folder = Self.directory
                try FileManager.default.createDirectory(at:folder,withIntermediateDirectories:true)
                var flags = URLResourceValues()
                flags.isExcludedFromBackup = true
                try folder.setResourceValues(flags)
                try FileManager.default.moveItem(at:temp,to:item.url)
                UserDefaults.standard.set(item.title,forKey:item.key)
                saved.insert(item,at:0)
                message = "Saved on this iPhone."
            } catch {
                message = Task.isCancelled ? "Cancelled." : "Couldn’t save this item. Check availability, connection and storage."
            }
        }
    }
}

struct OfflineView: View {
    var browser: Browser?
    @EnvironmentObject private var library: OfflineLibrary
    @EnvironmentObject private var player: Player
    @Environment(\.dismiss) private var dismiss
    @State private var item: OfflineItem?
    @State private var playing: OfflineItem?
    @State private var removing: OfflineItem?
    @State private var checking = true

    var body: some View {
        NavigationStack {
            List {
                if let current = library.current {
                    Section {
                        Text(current.title)
                        HStack {
                            ProgressView()
                            Text(library.message)
                            Spacer()
                            Button("Cancel",role:.cancel) { library.cancel() }
                        }
                    }
                } else {
                    if browser != nil {
                        Section {
                            if let item {
                                Text(item.title)
                                if library.saved.contains(where:{ $0.name == item.name }) {
                                    Label("Already saved",systemImage:"checkmark")
                                } else {
                                    Button { library.save(item) } label: {
                                        Label(item.music ? "Download audio" : "Download video",systemImage:"arrow.down.circle")
                                    }
                                }
                            } else { Text(checking ? "Checking player…" : "Open a video or song to download it.") }
                        } footer: { Text("Only save media you have permission to download.") }
                    }
                    if !library.message.isEmpty { Text(library.message).foregroundColor(.secondary) }
                }
                Section("On this iPhone") {
                    if library.saved.isEmpty { Text("No downloads yet").foregroundColor(.secondary) }
                    ForEach(library.saved,id:\.name) { entry in
                        Button {
                            Pool.shared.pauseAll()
                            player.browser?.web.pauseAllMediaPlayback(completionHandler:nil)
                            playing = entry
                        } label: {
                            Label(entry.title,systemImage:entry.music ? "music.note" : "film")
                        }.swipeActions {
                            Button("Remove",role:.destructive) { removing = entry }
                        }
                    }
                }
            }
            .navigationTitle("Offline")
            .toolbar { Button("Done") { dismiss() } }
            .confirmationDialog("Remove download?",isPresented:Binding(get:{ removing != nil },set:{ if !$0 { removing = nil } }),presenting:removing) { entry in
                Button("Remove",role:.destructive) { library.remove(entry) }
            } message: { entry in Text(entry.title) }
            .sheet(item:$playing) { entry in OfflinePlayer(item:entry) }
            .task {
                defer { checking = false }
                guard let browser,
                      let result = try? await browser.web.evaluateJavaScript("globalThis.quietFeedItem?.()",in:nil,in:.defaultClient) as? [String:String],
                      let id = result["id"], id.range(of:"^[a-zA-Z0-9_-]{11}$",options:.regularExpression) != nil, id.count == 11 else { return }
                item = OfflineItem(id:id,title:result["title"] ?? id,music:browser.site.id == "ytmusic")
            }
        }
    }
}

private struct OfflinePlayer: View {
    let item: OfflineItem
    @State private var player = AVPlayer()
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack {
            HStack {
                Text(item.title).font(.strong(17))
                Spacer()
                Button("Done") { dismiss() }
            }.padding()
            VideoPlayer(player:player)
        }
        .onAppear { player.replaceCurrentItem(with:AVPlayerItem(url:item.url)); player.play() }
        .onDisappear { player.pause() }
    }
}
