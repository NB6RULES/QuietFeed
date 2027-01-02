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

    private func download(_ stream: YouTubeKit.Stream, to url: URL) async throws {
        guard stream.url.scheme == "https" else { throw URLError(.unsupportedURL) }
        try Task.checkCancellation()
        try await stream.waitUntilAvailable()
        let (file,response) = try await URLSession.shared.download(from:stream.url)
        defer { try? FileManager.default.removeItem(at:file) }
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
        try Task.checkCancellation()
        // Give AVFoundation the actual media extension, not URLSession's .tmp.
        try FileManager.default.moveItem(at:file,to:url)
    }

    private func validate(_ url: URL, music: Bool) async throws {
        let asset = AVURLAsset(url:url)
        let playable = try await asset.load(.isPlayable)
        let tracks = try await asset.load(.tracks)
        guard playable, tracks.contains(where:{ $0.mediaType == .audio }),
              music || tracks.contains(where:{ $0.mediaType == .video })
        else { throw URLError(.cannotDecodeContentData) }
    }

    // A video may only have separate audio and video streams. Join them on
    // the phone without re-encoding or waiting for playback.
    private func combine(video: URL, audio: URL, output: URL) async throws {
        let composition = AVMutableComposition()
        for (file,type) in [(video,AVMediaType.video),(audio,AVMediaType.audio)] {
            let asset = AVURLAsset(url:file)
            guard let track = try await asset.loadTracks(withMediaType:type).first,
                  let destination = composition.addMutableTrack(withMediaType:type,preferredTrackID:kCMPersistentTrackID_Invalid)
            else { throw URLError(.cannotDecodeContentData) }
            let range = try await track.load(.timeRange)
            try destination.insertTimeRange(range,of:track,at:.zero)
            if type == .video { destination.preferredTransform = try await track.load(.preferredTransform) }
        }
        guard let exporter = AVAssetExportSession(asset:composition,presetName:AVAssetExportPresetPassthrough)
        else { throw URLError(.cannotDecodeContentData) }
        exporter.outputURL = output
        exporter.outputFileType = .mp4
        try Task.checkCancellation()
        await withTaskCancellationHandler {
            await exporter.export()
        } onCancel: { exporter.cancelExport() }
        guard exporter.status == .completed else { throw URLError(.cannotDecodeContentData) }
    }

    private func prepare(_ item: OfflineItem, in folder: URL) async throws -> String {
        let video = YouTube(videoID:item.id,methods:[.local])
        let streams = try await video.streams.filter { $0.isNativelyPlayable }
        let title = item.title == item.id ? (try? await video.metadata?.title) ?? item.title : item.title
        let output = folder.appendingPathComponent(item.name)
        let audio = streams.filterAudioOnly().filter { $0.fileExtension == .m4a }.highestAudioBitrateStream()
        let videos = streams.filter { $0.fileExtension == .mp4 }
        let direct = item.music ? audio : videos.filterVideoAndAudio().highestResolutionStream()
        if let direct {
            do {
                message = "Downloading…"
                try await download(direct,to:output)
                try await validate(output,music:item.music)
                return title
            } catch {
                try Task.checkCancellation()
                guard !item.music, audio != nil, !videos.filterVideoOnly().isEmpty else { throw error }
                try? FileManager.default.removeItem(at:output)
            }
        }
        guard !item.music, let audio, let picture = videos.filterVideoOnly().highestResolutionStream()
        else { throw URLError(.unsupportedURL) }
        let pictureFile = folder.appendingPathComponent("picture.mp4")
        let audioFile = folder.appendingPathComponent("sound.m4a")
        message = "Downloading video…"
        try await download(picture,to:pictureFile)
        message = "Downloading audio…"
        try await download(audio,to:audioFile)
        message = "Combining video and audio…"
        try await combine(video:pictureFile,audio:audioFile,output:output)
        try await validate(output,music:false)
        return title
    }

    func save(_ item: OfflineItem) {
        guard current == nil, !saved.contains(where:{ $0.name == item.name }) else { return }
        current = item
        message = "Preparing…"
        task = Task {
            defer { current = nil; task = nil }
            do {
                let work = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
                try FileManager.default.createDirectory(at:work,withIntermediateDirectories:true)
                defer { try? FileManager.default.removeItem(at:work) }
                let title = try await prepare(item,in:work)
                let temp = work.appendingPathComponent(item.name)
                try Task.checkCancellation()
                var folder = Self.directory
                try FileManager.default.createDirectory(at:folder,withIntermediateDirectories:true)
                var flags = URLResourceValues()
                flags.isExcludedFromBackup = true
                try folder.setResourceValues(flags)
                try FileManager.default.moveItem(at:temp,to:item.url)
                UserDefaults.standard.set(title,forKey:item.key)
                saved.insert(OfflineItem(id:item.id,title:title,music:item.music),at:0)
                message = "Saved on this iPhone."
            } catch {
                if Task.isCancelled { message = "Cancelled." }
                else if let urlError = error as? URLError, urlError.code == .unsupportedURL {
                    message = "No compatible download was available for this item."
                } else if let fileError = error as? CocoaError, fileError.code == .fileWriteOutOfSpace {
                    message = "Free up some space on your iPhone and try again."
                } else { message = "Couldn’t download this item. Check your connection or try another video." }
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
    @State private var playingAudio: OfflineItem?
    @State private var videoHost = UIViewController()
    @State private var removing: OfflineItem?
    @State private var checking = true

    @State private var link = ""
    @State private var retry = 0

    private var source: Browser? {
        // YouTube's feed and the video floating over it are separate WebViews.
        if browser?.site.id == "youtube", let active = player.browser { return active }
        return browser
    }

    private var selection: OfflineItem? {
        let input = link.trimmingCharacters(in:.whitespacesAndNewlines)
        guard !input.isEmpty else { return item }
        guard let url = URL(string:input), let id = YouTubeLink.id(url) else { return nil }
        return OfflineItem(id:id,title:id,music:source?.site.id == "ytmusic" || url.host?.lowercased() == "music.youtube.com")
    }

    @MainActor private func detect() async {
        guard let source else { checking = false; return }
        checking = true
        item = nil
        let music = source.site.id == "ytmusic"
        let web = source.web
        for attempt in 0..<3 {
            if attempt > 0 { try? await Task.sleep(nanoseconds:400_000_000) }
            guard !Task.isCancelled else { return }
            let native = YouTubeLink.id(web.url)
            let requested = source.requestedVideo
            if !music, let id = (web.isLoading ? requested : nil) ?? native ?? requested {
                let label = id == native ? (web.title ?? "").replacingOccurrences(of:" - YouTube",with:"") : ""
                item = OfflineItem(id:id,title:label.isEmpty ? id : label,music:false)
                break
            }
            // The Music player can remain active on a search or library page.
            let js = """
            (() => {
              const data = document.querySelector('#movie_player')?.getVideoData?.();
              return data?.video_id ? {id:data.video_id, title:data.title || document.title} : null;
            })()
            """
            let active = try? await web.evaluateJavaScript(js,in:nil,in:.page) as? [String:String]
            let page = try? await web.evaluateJavaScript("globalThis.quietFeedItem?.()",in:nil,in:.defaultClient) as? [String:String]
            guard !Task.isCancelled else { return }
            if let id = YouTubeLink.valid(active?["id"]) ?? YouTubeLink.valid(page?["id"]) ?? native {
                let title = active?["title"] ?? page?["title"] ?? web.title ?? id
                item = OfflineItem(id:id,title:String(title.prefix(160)),music:music)
                break
            }
        }
        checking = false
    }

    private var download: some View {
        Section {
            if let selected = selection {
                Text(selected.title)
                if library.saved.contains(where:{ $0.name == selected.name }) {
                    Label("Already saved",systemImage:"checkmark")
                } else {
                    Button { library.save(selected) } label: {
                        Label(selected.music ? "Download audio" : "Download video",systemImage:"arrow.down.circle")
                    }
                }
            } else if !link.isEmpty {
                Text("Enter a YouTube video or song link.").foregroundColor(.secondary)
            } else if source != nil {
                if checking { ProgressView("Checking player…") }
                else {
                    Text("Couldn’t identify the current video or song. Paste its link below or try again.")
                    Button("Check player again") { retry += 1 }
                }
            }
            TextField("Paste a YouTube link",text:$link)
                .keyboardType(.URL).textInputAutocapitalization(.never).autocorrectionDisabled()
        } footer: { Text("Only save media you have permission to download.") }
    }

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
                    download
                    if !library.message.isEmpty { Text(library.message).foregroundColor(.secondary) }
                }
                Section("On this iPhone") {
                    if library.saved.isEmpty { Text("No downloads yet").foregroundColor(.secondary) }
                    ForEach(library.saved,id:\.name) { entry in
                        Button {
                            Pool.shared.pauseAll()
                            player.browser?.web.pauseAllMediaPlayback(completionHandler:nil)
                            if entry.music { playingAudio = entry }
                            else { presentVideo(entry) }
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
            .background(VideoHost(controller:videoHost))
            .sheet(item:$playingAudio) { entry in OfflineAudioPlayer(item:entry) }
            .task(id:retry) { await detect() }
        }
    }

    // Present AVKit directly so its close button, transport controls and
    // title share the system's full-screen visibility and tap behavior.
    private func presentVideo(_ item: OfflineItem) {
        guard videoHost.presentedViewController == nil else { return }
        let controller = AVPlayerViewController()
        controller.modalPresentationStyle = .fullScreen
        controller.title = item.title
        controller.player = AVPlayer(url:item.url)
        videoHost.present(controller,animated:true) { controller.player?.play() }
    }
}

private struct VideoHost: UIViewControllerRepresentable {
    let controller: UIViewController

    func makeUIViewController(context: Context) -> UIViewController {
        controller.view.isUserInteractionEnabled = false
        controller.view.backgroundColor = .clear
        return controller
    }

    func updateUIViewController(_ controller: UIViewController, context: Context) {}
}

private struct OfflineAudioPlayer: View {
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
