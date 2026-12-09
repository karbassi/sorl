import AVFoundation
import Combine
import Foundation
import Observation
import SorlCore
import os

@Observable
final class PlayerEngine {
    private(set) var track: Track?
    private(set) var upNext: UpNext {
        didSet { settings.upNext = upNext }
    }
    private(set) var isResolving = false
    private(set) var resolvingTitle: String?
    private(set) var isPlaying = false
    private(set) var isBuffering = false
    private(set) var hasEnded = false
    private(set) var currentTime: Double = 0
    private(set) var chapter: Chapter?
    private(set) var seekGeneration = 0
    private(set) var speed: PlaybackSpeed
    private(set) var repeatMode: RepeatMode
    private(set) var isMuted = false
    private(set) var errorMessage: String?
    private(set) var errorSuggestion: String?
    private(set) var notice: String?
    private(set) var audioCacheBytes: Int64 = 0
    private(set) var downloadedKeys: Set<String> = []
    private(set) var cacheState: AudioCacheState = .none
    private(set) var bufferedRanges: [ClosedRange<Double>] = []

    var volume: Float {
        didSet {
            player.volume = isMuted ? 0 : volume
            persistVolumeTask?.cancel()
            persistVolumeTask = Task { [weak self] in
                try? await Task.sleep(for: .milliseconds(300))
                guard let self, !Task.isCancelled else { return }
                self.settings.volume = Double(self.volume)
            }
        }
    }

    var livePosition: Double {
        guard player.currentItem != nil else { return currentTime }
        let t = player.currentTime()
        return t.isNumeric ? t.seconds : currentTime
    }

    var effectiveVolume: Float { isMuted ? 0 : volume }

    var volumeSymbol: String {
        if isMuted || volume == 0 { return "speaker.slash.fill" }
        if volume < 0.34 { return "speaker.wave.1.fill" }
        if volume < 0.67 { return "speaker.wave.2.fill" }
        return "speaker.wave.3.fill"
    }

    var duration: Double? {
        if let d = track?.duration, d > 0 { return d }
        guard let t = player.currentItem?.duration, t.isNumeric, t.seconds.isFinite, t.seconds > 0 else { return nil }
        return t.seconds
    }

    var shownDuration: Double? { duration ?? (track == nil ? upNext.current?.duration : nil) }

    var shownTime: Double {
        guard track == nil, !isResolving, let current = upNext.current else { return currentTime }
        return settings.positions.position(for: current.url)?.seconds ?? 0
    }

    @ObservationIgnored let player = AVPlayer()
    @ObservationIgnored private let settings: AppSettings
    @ObservationIgnored private let service: YTDLPService
    @ObservationIgnored private let log = Logger(subsystem: "com.karbassi.sorl", category: "player")
    @ObservationIgnored private var timeObserver: Any?
    @ObservationIgnored private var playerStateTask: Task<Void, Never>?
    @ObservationIgnored private var itemStatusTask: Task<Void, Never>?
    @ObservationIgnored private var endObserver: NSObjectProtocol?
    @ObservationIgnored private var resolveTask: Task<Void, Never>?
    @ObservationIgnored private var backgroundResolves: [String: Task<Track?, Never>] = [:]
    @ObservationIgnored private var backgroundOwners: [String: Int] = [:]
    @ObservationIgnored private var backgroundGeneration = 0
    @ObservationIgnored private var pendingCommit: ((inout UpNext, Track) -> Void)?
    @ObservationIgnored private var pendingTargetID: QueueItem.ID?
    @ObservationIgnored private var consecutiveQueueSkips = 0
    @ObservationIgnored private var currentLink: MediaLink?
    @ObservationIgnored private var pastedLink: MediaLink?
    @ObservationIgnored private var retryLoad: (() -> Void)?
    @ObservationIgnored private var recoveryAttempts = 0
    @ObservationIgnored private var lastLoadedKey: String?
    @ObservationIgnored private var progressTracking = false
    @ObservationIgnored private var idleUnloadTask: Task<Void, Never>?
    @ObservationIgnored private var isIdleUnloaded = false
    @ObservationIgnored private var persistVolumeTask: Task<Void, Never>?
    @ObservationIgnored private var stateSyncTask: Task<Void, Never>?
    @ObservationIgnored private var failedWarmKeys: [String: Date] = [:]
    @ObservationIgnored private var streamLoader: (any AVAssetResourceLoaderDelegate)?
    @ObservationIgnored private var positionObserver: Any?
    @ObservationIgnored private var pendingSeekTarget: Double?
    @ObservationIgnored private var seekCount = 0
    @ObservationIgnored private(set) var audioCache: AudioCache
    @ObservationIgnored private var downloadTask: Task<Void, Never>?
    @ObservationIgnored private var downloadKey: String?
    @ObservationIgnored private var playingCachedFile = false
    static let audioCacheDelay: Duration = .seconds(20)
    @ObservationIgnored private var chapterObserver: Any?
    static let positionSaveInterval: Double = 15
    static let maxConsecutiveSkips = 5
    static let maxRecoveries = 2

    init(settings: AppSettings, service: YTDLPService) {
        self.settings = settings
        self.service = service
        audioCache = AudioCache.standard(bundleIdentifier: Bundle.main.bundleIdentifier,
                                         capacity: Int64(settings.downloadsLimitGB) * 1_000_000_000)
        speed = settings.speed
        upNext = settings.upNext
        repeatMode = settings.repeatMode
        volume = Float(settings.volume)
        player.volume = volume
        player.defaultRate = Float(speed.rawValue)
        player.actionAtItemEnd = .pause
        player.automaticallyWaitsToMinimizeStalling = true

        playerStateTask = Task { [weak self] in
            guard let player = self?.player else { return }
            for await _ in player.publisher(for: \.timeControlStatus).values {
                guard let self else { return }
                self.syncPlaybackState()
            }
        }

        let interval = CMTime(seconds: Self.positionSaveInterval, preferredTimescale: 1)
        positionObserver = player.addPeriodicTimeObserver(forInterval: interval, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.savePosition() }
        }

        let cache = audioCache
        Task { [weak self] in
            let (bytes, keys) = await Self.sweep(cache)
            self?.audioCacheBytes = bytes
            self?.downloadedKeys = keys
        }
    }

    @concurrent private static func sweep(_ cache: AudioCache) async -> (Int64, Set<String>) {
        cache.sweep()
        cache.evict()
        return (cache.totalSize, Set(cache.usage().map(\.key)))
    }

    @concurrent private static func measure(_ cache: AudioCache) async -> (Int64, Set<String>) {
        (cache.totalSize, Set(cache.usage().map(\.key)))
    }

    func refreshAudioCacheSize() {
        let cache = audioCache
        Task { [weak self] in
            let (bytes, keys) = await Self.measure(cache)
            guard let self, !self.isDemo else { return }
            self.audioCacheBytes = bytes
            self.downloadedKeys = keys
        }
    }

    @discardableResult
    func setDownloadsLimit(_ gigabytes: Int) -> Bool {
        settings.downloadsLimitGB = gigabytes
        audioCache = audioCache.withCapacity(Int64(gigabytes) * 1_000_000_000)
        guard audioCacheBytes > audioCache.capacity else { return false }
        let cache = audioCache
        let keep = currentLink?.cacheKey
        Task { [weak self] in
            await Task.detached { cache.evict(keeping: keep) }.value
            self?.refreshAudioCacheSize()
        }
        return true
    }

    func clearAudioCache() {
        downloadTask?.cancel()
        downloadTask = nil
        downloadKey = nil
        audioCache.removeAll()
        audioCacheBytes = 0
        downloadedKeys = []
        if cacheState != .playingFromCache { cacheState = .none }
    }

    private func scheduleAudioDownload(_ track: Track, key: String) {
        if downloadKey == key, downloadTask != nil { return }
        downloadTask?.cancel()
        downloadTask = nil
        downloadKey = nil
        guard track.duration != nil, !track.isExpired(margin: 15 * 60) else {
            cacheState = .none
            return
        }
        downloadKey = key
        cacheState = .caching(0)
        let cache = audioCache
        downloadTask = Task { [weak self] in
            defer {
                if self?.downloadKey == key {
                    self?.downloadTask = nil
                    self?.downloadKey = nil
                }
            }
            try? await Task.sleep(for: Self.audioCacheDelay)
            guard !Task.isCancelled else { return }
            guard !cache.contains(key) else {
                self?.cacheState = .cached
                return
            }
            do {
                try await AudioDownloader.download(track, key: key, into: cache) { [weak self] written, total in
                    Task { @MainActor [weak self] in self?.downloadProgressed(key: key, fraction: Double(written) / Double(total)) }
                }
                if self?.downloadKey == key { self?.cacheState = .cached }
                self?.refreshAudioCacheSize()
            } catch is CancellationError {
            } catch let error as URLError where error.code == .cancelled {
            } catch {
                if self?.downloadKey == key { self?.cacheState = .none }
                self?.log.notice("audio cache download of \(key, privacy: .public) failed: \(String(describing: error), privacy: .public)")
            }
        }
    }

    private func downloadProgressed(key: String, fraction: Double) {
        guard downloadKey == key, case .caching(let shown) = cacheState, fraction > shown else { return }
        cacheState = .caching(min(fraction, 1))
    }

    private func refreshBufferedRanges() {
        var ranges: [ClosedRange<Double>] = []
        if let item = player.currentItem, let d = duration, d > 0 {
            for value in item.loadedTimeRanges {
                let range = value.timeRangeValue
                let start = range.start.seconds, end = range.end.seconds
                guard start.isFinite, end.isFinite, end > start else { continue }
                ranges.append(max(0, start / d)...min(1, max(0, end / d)))
            }
        }
        if ranges != bufferedRanges { bufferedRanges = ranges }
    }

    func savePosition(at seconds: Double? = nil) {
        guard track != nil, let key = currentLink?.cacheKey else { return }
        if let position = seconds ?? pendingSeekTarget {
            settings.positions.record(position, duration: duration, forKey: key)
            return
        }
        if let item = player.currentItem, item.status != .readyToPlay { return }
        settings.positions.record(livePosition, duration: duration, forKey: key)
    }

    private func seekPlayer(to target: Double, toleranceAfter: CMTime) {
        seekCount += 1
        let id = seekCount
        pendingSeekTarget = target
        player.seek(to: CMTime(seconds: target, preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: toleranceAfter) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, self.seekCount == id else { return }
                self.pendingSeekTarget = nil
            }
        }
    }

    var savableTrack: (url: URL, title: String)? {
        guard let track else { return nil }
        let url = track.webpageURL ?? URL(string: "https://www.youtube.com/watch?v=\(track.id)")!
        return (url, track.title)
    }

    var savableQueue: (url: URL, title: String)? {
        guard let url = upNext.sourceURL else { return nil }
        return (url, upNext.sourceTitle ?? (upNext.sourceIsMix ? "Mix" : "Playlist"))
    }

    var isMixLoaded: Bool { upNext.sourceURL != nil && upNext.sourceIsMix }

    var isTrackSaved: Bool { savableTrack.map { settings.saved.contains($0.url) } ?? false }
    var isQueueSaved: Bool { savableQueue.map { settings.saved.contains($0.url) } ?? false }

    func toggleSavedTrack() {
        guard let item = savableTrack else { return }
        settings.saved.toggle(url: item.url, title: item.title, kind: .video, duration: duration)
    }

    func toggleSavedQueue() {
        guard let item = savableQueue else { return }
        let count = upNext.played.count + (upNext.current == nil ? 0 : 1) + upNext.upcoming.count
        settings.saved.toggle(url: item.url, title: item.title, kind: isMixLoaded ? .mix : .playlist, count: count)
    }

    enum OpenMode { case playNow, playNext, addToEnd }

    enum OpenResult {
        case playing
        case replaced(count: Int, snapshot: UpNext)
        case queued(count: Int, title: String, playlist: String?, mode: OpenMode, snapshot: UpNext)
        case alreadyPlaying
        case failed
    }

    func open(_ text: String, mode: OpenMode = .playNow, completion: ((OpenResult) -> Void)? = nil) {
        guard let link = LinkParser.parse(text) else {
            fail("That doesn't look like a link.", suggestion: "Paste a link from YouTube, SoundCloud and more.")
            completion?(.failed)
            return
        }
        open(link, mode: mode, completion: completion)
    }

    func open(_ link: MediaLink, mode: OpenMode = .playNow, completion: ((OpenResult) -> Void)? = nil) {
        if mode != .playNow {
            enqueue(link, mode: mode, completion: completion)
            return
        }
        if !link.isPlaylist, link.kind.isMix == false, track != nil, currentLink?.cacheKey == link.cacheKey {
            completion?(.alreadyPlaying)
            return
        }
        resolveTask?.cancel()
        cancelBackgroundResolves(except: link.cacheKey)
        clearError()
        notice = nil
        pastedLink = link
        settings.lastLink = link.original.absoluteString
        log.notice("open \(link.original.absoluteString, privacy: .public)")

        if case .mix = link.kind {
            openPlaylist(link, limit: Self.mixLimit, completion: completion)
        } else if link.isPlaylist {
            openPlaylist(link, completion: completion)
        } else {
            playSingle(link, startAt: settings.positions.start(forKey: link.cacheKey, linkStart: link.startTime))
            completion?(.playing)
        }
    }

    private func playSingle(_ link: MediaLink, startAt: Double?) {
        resolveAndPlay(link, startAt: startAt) { q, track in
            q.playNow(QueueItem(videoID: link.videoID, url: link.resolvedURL, title: track.title, duration: track.duration))
        }
    }

    static let mixLimit = 50

    private func openPlaylist(_ link: MediaLink, limit: Int = UpNext.limit, completion: ((OpenResult) -> Void)?) {
        let isMix = link.kind.isMix
        isResolving = true
        resolvingTitle = isMix ? "Loading mix…" : "Loading playlist…"
        resolveTask = Task { [weak self] in
            guard let self else { return }
            do {
                guard let client = await self.service.readyClient() else { self.handle(YTDLPFailure.notInstalled); return }
                let entries: [PlaylistEntry]
                do {
                    entries = try await client.playlistEntries(link, limit: limit)
                } catch where isMix && !Task.isCancelled {
                    self.notice = "Couldn't load the Mix, so just this video plays."
                    let video = MediaLink(original: link.original, kind: .video(id: link.videoID ?? ""))
                    self.playSingle(video, startAt: self.settings.positions.start(forKey: video.cacheKey, linkStart: link.startTime))
                    completion?(.playing)
                    return
                }
                guard !Task.isCancelled else { return }
                if isMix, entries.count <= 1, let seed = link.videoID {
                    self.notice = "YouTube has no Mix for this video, so just this video plays."
                    let video = MediaLink(original: link.original, kind: .video(id: seed))
                    self.playSingle(video, startAt: self.settings.positions.start(forKey: video.cacheKey, linkStart: link.startTime))
                    completion?(.playing)
                    return
                }
                var startVideo = link.videoID
                var startIndex: Int?
                if case .playlist(_, let v, let i) = link.kind {
                    startVideo = v
                    startIndex = i
                }
                var preview = UpNext()
                guard let first = preview.replace(with: entries, title: nil, sourceURL: link.resolvedURL, isMix: isMix,
                                                  startVideoID: startVideo, startIndex: startIndex) else {
                    throw YTDLPFailure.unavailable(message: "No playable videos in that playlist.")
                }
                let title = preview.sourceTitle ?? (isMix ? "Mix" : "Playlist")
                self.settings.recent.record(url: link.resolvedURL, title: title, kind: isMix ? .mix : .playlist,
                                            count: entries.filter(\.isAvailable).count)
                let snapshot = self.upNext
                let replacedCount = snapshot.upcoming.count
                self.resolveAndPlay(first.link, startAt: self.settings.positions.start(forKey: first.cacheKey, linkStart: link.startTime)) { q, _ in
                    q.replace(with: entries, title: nil, sourceURL: link.resolvedURL, isMix: isMix,
                              startVideoID: startVideo, startIndex: startIndex)
                }
                self.resolvingTitle = first.title
                completion?(.replaced(count: replacedCount, snapshot: snapshot))
            } catch {
                self.handle(error)
                completion?(.failed)
            }
        }
    }

    private func enqueue(_ link: MediaLink, mode: OpenMode, completion: ((OpenResult) -> Void)?) {
        if !link.isPlaylist, !link.kind.isMix, track != nil, currentLink?.cacheKey == link.cacheKey {
            completion?(.alreadyPlaying)
            return
        }
        Task { [weak self] in
            guard let self else { return }
            do {
                guard let client = await self.service.readyClient() else { throw YTDLPFailure.notInstalled }
                var items: [QueueItem]
                var playlist: String?
                if link.isPlaylist || link.kind.isMix {
                    let entries = try await client.playlistEntries(link, limit: link.kind.isMix ? Self.mixLimit : UpNext.limit)
                    playlist = entries.first?.playlistTitle ?? (link.kind.isMix ? "Mix" : "Playlist")
                    items = entries.filter(\.isAvailable).map { QueueItem($0, source: playlist) }
                } else {
                    let key = link.cacheKey
                    var track = self.settings.streamCache.track(forKey: key) ?? self.audioCache.entry(forKey: key)?.track
                    if track == nil {
                        let resolved = try await client.resolve(link)
                        self.settings.streamCache.store(resolved, forKey: key)
                        track = resolved
                    }
                    guard let track else { throw YTDLPFailure.unavailable(message: "That video isn't available.") }
                    items = [QueueItem(videoID: link.videoID, url: link.resolvedURL, title: track.title, duration: track.duration)]
                }
                guard !items.isEmpty else { throw YTDLPFailure.unavailable(message: "No playable videos in that playlist.") }
                let snapshot = self.upNext
                let count = mode == .playNext ? self.upNext.insertNext(items) : self.upNext.append(items)
                self.prefetchNext()
                completion?(.queued(count: count, title: items[0].title, playlist: playlist, mode: mode, snapshot: snapshot))
            } catch {
                self.handle(error)
                completion?(.failed)
            }
        }
    }

    func knownTitle(for link: MediaLink) -> (title: String, duration: Double?)? {
        let key = link.cacheKey
        if !link.isPlaylist, !link.kind.isMix,
           let track = settings.streamCache.track(forKey: key) ?? audioCache.entry(forKey: key)?.track {
            return (track.title, track.duration)
        }
        func matches(_ url: URL) -> Bool { LinkParser.parse(url.absoluteString)?.cacheKey == key }
        if let saved = settings.saved.items.first(where: { matches($0.url) }) { return (saved.title, saved.duration) }
        if let recent = settings.recent.items.first(where: { matches($0.url) }) { return (recent.title, recent.duration) }
        return nil
    }

    func lookup(_ link: MediaLink) async -> (title: String, duration: Double?)? {
        guard !link.isPlaylist, !link.kind.isMix else { return nil }
        let key = link.cacheKey
        if let track = settings.streamCache.track(forKey: key) ?? audioCache.entry(forKey: key)?.track {
            return (track.title, track.duration)
        }
        guard let client = await service.readyClient(), let track = try? await client.resolve(link) else { return nil }
        settings.streamCache.store(track, forKey: key)
        return (track.title, track.duration)
    }

    func playQueued(_ id: QueueItem.ID) {
        guard let i = upNext.index(of: id) else { return }
        let item = upNext.upcoming[i]
        resolveAndPlay(item.link) { q, _ in q.jump(to: id) }
    }

    func playNow(_ item: QueueItem, startAt: Double? = nil) {
        resolveAndPlay(item.link, startAt: startAt) { q, track in
            var item = item
            item.title = track.title
            item.duration = track.duration
            q.playNow(item)
        }
    }

    @discardableResult
    func editQueue(_ change: (inout UpNext) -> Void) -> UpNext {
        let snapshot = upNext
        change(&upNext)
        if upNext.next?.id != snapshot.next?.id { prefetchNext() }
        return snapshot
    }

    func restoreQueue(from snapshot: UpNext) {
        upNext.restoreQueue(from: snapshot)
    }

    private func resolveAndPlay(_ link: MediaLink, startAt: Double? = nil, target: QueueItem.ID? = nil,
                                commit: ((inout UpNext, Track) -> Void)? = nil) {
        resolveTask?.cancel()
        let key = link.cacheKey
        pendingCommit = commit
        pendingTargetID = target
        retryLoad = { [weak self] in self?.resolveAndPlay(link, startAt: startAt, target: target, commit: commit) }

        if let hit = audioCache.entry(forKey: key) {
            log.notice("audio cache hit \(key, privacy: .public)")
            audioCache.touch(key)
            var track = hit.track
            track.expiresAt = nil
            load(track, source: StreamSource(asset: AVURLAsset(url: hit.file), loader: nil),
                 link: link, startAt: startAt, fromCache: true)
            return
        }

        let cached = settings.streamCache.track(forKey: key)
        if cached != nil { log.notice("cache hit \(key, privacy: .public)") }
        isResolving = true
        if let target, let i = upNext.index(of: target) {
            resolvingTitle = upNext.upcoming[i].title
        } else {
            resolvingTitle = cached?.title ?? upNext.current?.title ?? "Resolving…"
        }
        let inFlight = cached == nil ? backgroundResolves[key] : nil
        resolveTask = Task { [weak self] in
            guard let self else { return }
            do {
                var track = cached
                if let inFlight {
                    track = await inFlight.value
                }
                if track == nil {
                    guard let client = await self.service.readyClient() else { self.handle(YTDLPFailure.notInstalled); return }
                    track = try await client.resolve(link)
                }
                guard var track, !Task.isCancelled else { return }
                if cached == nil { self.settings.streamCache.store(track, forKey: key) }
                let source: StreamSource
                do {
                    guard let prepared = try await self.streamSource(for: track), !Task.isCancelled else { return }
                    source = prepared
                } catch let refused as StreamRefused {
                    guard !Task.isCancelled else { return }
                    self.log.notice("stream refused (HTTP \(refused.statusCode)); re-resolving")
                    self.settings.streamCache.remove(forKey: key)
                    guard let client = await self.service.readyClient() else { self.handle(YTDLPFailure.notInstalled); return }
                    track = try await client.resolve(link)
                    guard !Task.isCancelled else { return }
                    self.settings.streamCache.store(track, forKey: key)
                    guard let prepared = try await self.streamSource(for: track), !Task.isCancelled else { return }
                    source = prepared
                }
                self.load(track, source: source, link: link, startAt: startAt)
            } catch {
                self.handle(error)
            }
        }
    }

    private func streamSource(for track: Track) async throws -> StreamSource? {
        var options: [String: Any] = [:]
        if let userAgent = track.userAgent { options[AVURLAssetHTTPUserAgentKey] = userAgent }
        guard track.isYouTube else {
            return StreamSource(asset: AVURLAsset(url: track.streamURL, options: options), loader: nil)
        }
        if let loader = try await SegmentedStreamLoader.load(streamURL: track.streamURL, headers: track.httpHeaders) {
            let asset = AVURLAsset(url: loader.assetURL, options: options)
            asset.resourceLoader.setDelegate(loader, queue: loader.queue)
            return StreamSource(asset: asset, loader: loader)
        }
        guard !Task.isCancelled else { return nil }
        let loader = ChunkedStreamLoader(streamURL: track.streamURL, headers: track.httpHeaders, fileExtension: track.streamExtension) { [weak self] loader, refused in
            let id = ObjectIdentifier(loader)
            Task { @MainActor in self?.streamRefused(refused, by: id) }
        }
        let asset = AVURLAsset(url: loader.assetURL)
        asset.resourceLoader.setDelegate(loader, queue: loader.queue)
        return StreamSource(asset: asset, loader: loader)
    }

    func warm(_ text: String) {
        guard let link = LinkParser.parse(text), !link.isPlaylist, link.kind.isMix == false,
              link.videoID != nil || !link.isYouTube else { return }
        let key = link.cacheKey
        guard key != track?.id else { return }
        if let failedAt = failedWarmKeys[key], Date().timeIntervalSince(failedAt) < 10 * 60 { return }
        backgroundResolve(link, delay: .milliseconds(700), isWarmUp: true)
    }

    private func backgroundResolve(_ link: MediaLink, delay: Duration, isWarmUp: Bool) {
        let key = link.cacheKey
        guard backgroundResolves[key] == nil, backgroundResolves.isEmpty, !isResolving,
              !settings.streamCache.contains(key), let client = service.client else { return }
        backgroundGeneration += 1
        let generation = backgroundGeneration
        backgroundOwners[key] = generation
        backgroundResolves[key] = Task { [weak self] in
            defer {
                if self?.backgroundOwners[key] == generation {
                    self?.backgroundResolves[key] = nil
                    self?.backgroundOwners[key] = nil
                }
            }
            try? await Task.sleep(for: delay)
            guard !Task.isCancelled, self?.isResolving == false else { return nil }
            guard let track = try? await client.resolve(link), !Task.isCancelled else {
                if !Task.isCancelled, isWarmUp { self?.failedWarmKeys[key] = Date() }
                return nil
            }
            self?.settings.streamCache.store(track, forKey: key)
            self?.log.notice("\(isWarmUp ? "warmed" : "prefetched", privacy: .public) \(key, privacy: .public)")
            return track
        }
    }

    private func cancelBackgroundResolves(except keep: String? = nil) {
        for (key, task) in backgroundResolves where key != keep {
            task.cancel()
            backgroundResolves[key] = nil
            backgroundOwners[key] = nil
        }
    }

    private func load(_ track: Track, source: StreamSource, link: MediaLink, startAt: Double?, fromCache: Bool = false) {
        if let current = currentLink, current.cacheKey != link.cacheKey { savePosition() }
        let startAt = startAt ?? settings.positions[link.cacheKey]?.seconds
        teardownItem()
        idleUnloadTask?.cancel()
        isIdleUnloaded = false
        let isNewTrack = lastLoadedKey != link.cacheKey
        if isNewTrack {
            recoveryAttempts = 0
            lastLoadedKey = link.cacheKey
        }
        currentLink = link
        playingCachedFile = fromCache
        consecutiveQueueSkips = 0
        if let commit = pendingCommit {
            commit(&upNext, track)
        }
        if let current = upNext.current, current.cacheKey == link.cacheKey {
            upNext.update(current.id, title: track.title, duration: track.duration)
        }
        pendingCommit = nil
        pendingTargetID = nil
        self.track = track
        hasEnded = false
        isResolving = false
        resolvingTitle = nil
        currentTime = startAt ?? 0
        log.notice("loaded \(track.title, privacy: .public) [\(track.streamExtension ?? "?", privacy: .public) \(track.audioCodec ?? "?", privacy: .public)] duration \(track.duration ?? -1) start \(startAt ?? 0)")

        streamLoader = source.loader
        let item = AVPlayerItem(asset: source.asset)
        item.audioTimePitchAlgorithm = .spectral
        if source.loader is SegmentedStreamLoader {
            item.preferredForwardBufferDuration = SegmentedStreamLoader.forwardBufferDuration
        }
        if let d = track.duration, d > 0 {
            item.forwardPlaybackEndTime = CMTime(seconds: d, preferredTimescale: 600)
        }
        observe(item)
        player.replaceCurrentItem(with: item)
        if let startAt, startAt > 0 { seekPlayer(to: startAt, toleranceAfter: .positiveInfinity) }
        play()

        if isNewTrack { recordInRecent() }
        prefetchNext()
        bufferedRanges = []
        if fromCache {
            cacheState = .playingFromCache
            if downloadKey != link.cacheKey { downloadTask?.cancel(); downloadTask = nil; downloadKey = nil }
        } else {
            scheduleAudioDownload(track, key: link.cacheKey)
        }
    }

    private func observe(_ item: AVPlayerItem) {
        itemStatusTask = Task { [weak self] in
            for await status in item.publisher(for: \.status).values {
                guard let self else { return }
                if status == .failed { self.itemFailed(item.error) }
            }
        }
        endObserver = NotificationCenter.default.addObserver(forName: AVPlayerItem.didPlayToEndTimeNotification, object: item, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.trackEnded() }
        }
        observeChapters()
    }

    private func teardownItem() {
        itemStatusTask?.cancel()
        itemStatusTask = nil
        if let endObserver { NotificationCenter.default.removeObserver(endObserver) }
        endObserver = nil
        (streamLoader as? ChunkedStreamLoader)?.cancelAll()
        streamLoader = nil
        pendingSeekTarget = nil
        if let chapterObserver { player.removeTimeObserver(chapterObserver) }
        chapterObserver = nil
    }

    private func syncPlaybackState() {
        guard !isDemo else { return }
        let status = player.timeControlStatus
        let playing = status != .paused
        let buffering = status == .waitingToPlayAtSpecifiedRate
        if playing != isPlaying {
            isPlaying = playing
            log.notice("playback \(playing ? "playing" : "paused", privacy: .public) rate \(self.player.rate)")
            if playing {
                idleUnloadTask?.cancel()
                idleUnloadTask = nil
            } else if track != nil, !isIdleUnloaded {
                scheduleIdleUnload()
            }
        }
        if buffering != isBuffering { isBuffering = buffering }
    }

    private func scheduleStateSync() {
        stateSyncTask?.cancel()
        stateSyncTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(150))
            guard !Task.isCancelled else { return }
            self?.syncPlaybackState()
        }
    }

    func setProgressTracking(_ enabled: Bool) {
        guard enabled != progressTracking else { return }
        progressTracking = enabled
        if enabled {
            currentTime = livePosition
            refreshBufferedRanges()
            timeObserver = player.addPeriodicTimeObserver(forInterval: CMTime(value: 1, timescale: 2), queue: .main) { [weak self] time in
                MainActor.assumeIsolated {
                    guard let self, time.isNumeric else { return }
                    self.currentTime = time.seconds
                    self.syncPlaybackState()
                    self.refreshBufferedRanges()
                }
            }
        } else if let timeObserver {
            player.removeTimeObserver(timeObserver)
            self.timeObserver = nil
        }
    }

    private func scheduleIdleUnload() {
        idleUnloadTask?.cancel()
        let delay = max(30, settings.idleUnloadSeconds)
        idleUnloadTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(delay))
            guard !Task.isCancelled, let self, !self.isPlaying, self.track != nil, !self.isIdleUnloaded else { return }
            self.unloadForIdle()
        }
    }

    private func unloadForIdle() {
        savePosition()
        let position = livePosition
        teardownItem()
        player.replaceCurrentItem(with: nil)
        currentTime = position
        isIdleUnloaded = true
        log.notice("idle: released the player item after a long pause at \(Int(position))s")
    }

    var skipsByChapter: Bool { track?.chapters.isEmpty == false }

    var hasNext: Bool { (skipsByChapter && chapter != track?.chapters.last) || !upNext.isEmpty }

    var hasPrevious: Bool { skipsByChapter || !upNext.played.isEmpty }

    private var targetPosition: Double { pendingSeekTarget ?? livePosition }

    private func observeChapters() {
        updateChapter(at: currentTime)
        let starts = track?.chapters.map(\.start).filter { $0 > 0 } ?? []
        guard !starts.isEmpty else { return }
        let times = starts.map { NSValue(time: CMTime(seconds: $0, preferredTimescale: 600)) }
        chapterObserver = player.addBoundaryTimeObserver(forTimes: times, queue: .main) { [weak self] in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.updateChapter(at: self.livePosition)
            }
        }
    }

    private func updateChapter(at seconds: Double) {
        let current = track?.chapter(at: seconds)
        if current != chapter { chapter = current }
    }

    func play() {
        guard let track else {
            guard !isResolving else { return }
            if let current = upNext.current {
                resolveAndPlay(current.link)
            } else if let last = settings.lastLink {
                open(last)
            }
            return
        }
        if isIdleUnloaded, let link = currentLink {
            isIdleUnloaded = false
            if hasEnded { hasEnded = false; currentTime = 0 }
            resolveAndPlay(link, startAt: currentTime)
            return
        }
        if track.isExpired(), let link = currentLink {
            guard recoveryAttempts < Self.maxRecoveries else {
                fail("The stream expired and could not be refreshed.", suggestion: "Paste the link again.")
                return
            }
            recoveryAttempts += 1
            log.notice("stream expired; re-resolving")
            settings.streamCache.remove(forKey: link.cacheKey)
            resolveAndPlay(link, startAt: livePosition)
            return
        }
        if hasEnded {
            hasEnded = false
            currentTime = 0
            recordInRecent()
            if replayFromAudioCache() { return }
            updateChapter(at: 0)
            player.seek(to: .zero)
        }
        player.defaultRate = Float(speed.rawValue)
        player.play()
        scheduleStateSync()
    }

    func pause() {
        player.pause()
        savePosition()
        scheduleStateSync()
    }

    func togglePlayPause() {
        if isPlaying { pause() } else { play() }
    }

    func setSpeed(_ newSpeed: PlaybackSpeed) {
        speed = newSpeed
        settings.speed = newSpeed
        player.defaultRate = Float(newSpeed.rawValue)
        if isPlaying { player.rate = Float(newSpeed.rawValue) }
        scheduleStateSync()
    }

    func cycleSpeed() {
        setSpeed(speed.next)
    }

    func cycleSpeedDown() {
        setSpeed(speed.previous)
    }

    func setRepeatMode(_ mode: RepeatMode) {
        repeatMode = mode
        settings.repeatMode = mode
    }

    func cycleRepeatMode() {
        setRepeatMode(repeatMode.next)
    }

    func setVolume(_ value: Float) {
        let clamped = max(0, min(1, value))
        if isMuted, clamped > 0 { isMuted = false }
        volume = clamped
    }

    func toggleMute() {
        isMuted.toggle()
        player.volume = isMuted ? 0 : volume
    }

    func seek(to seconds: Double) {
        guard track != nil else { return }
        let upper = (duration ?? .infinity) - 0.25
        let target = max(0, min(seconds, upper))
        currentTime = target
        updateChapter(at: target)
        savePosition(at: target)
        hasEnded = false
        if !isIdleUnloaded { seekPlayer(to: target, toleranceAfter: .zero) }
        seekGeneration += 1
    }

    func skip(by delta: Double) {
        seek(to: livePosition + delta)
    }

    func next() {
        if pendingTargetID == nil, let start = track?.nextChapterStart(after: targetPosition) {
            seek(to: start)
            return
        }
        let from = pendingTargetID.flatMap { upNext.index(of: $0) }.map { $0 + 1 } ?? 0
        guard upNext.upcoming.indices.contains(from) else { return }
        playFromQueue(upNext.upcoming[from])
    }

    func previous() {
        if pendingTargetID != nil { cancelResolving() }
        let position = targetPosition
        if let start = track?.previousChapterStart(from: position), start > 0 || position > 3 {
            seek(to: start)
            return
        }
        guard position <= 3, let back = upNext.played.last else {
            seek(to: 0)
            return
        }
        resolveAndPlay(back.link, startAt: 0) { q, _ in q.goBack() }
    }

    private func playFromQueue(_ item: QueueItem) {
        let id = item.id
        resolveAndPlay(item.link, target: id) { q, _ in q.advance(through: id) }
    }

    func cancelResolving() {
        resolveTask?.cancel()
        resolveTask = nil
        pendingCommit = nil
        pendingTargetID = nil
        isResolving = false
        resolvingTitle = nil
    }

    func stop() {
        savePosition()
        resolveTask?.cancel()
        cancelBackgroundResolves()
        pendingCommit = nil
        pendingTargetID = nil
        idleUnloadTask?.cancel()
        isIdleUnloaded = false
        failedWarmKeys.removeAll()
        downloadTask?.cancel()
        downloadTask = nil
        downloadKey = nil
        playingCachedFile = false
        cacheState = .none
        bufferedRanges = []
        teardownItem()
        player.pause()
        player.replaceCurrentItem(with: nil)
        track = nil
        chapter = nil
        currentLink = nil
        isResolving = false
        resolvingTitle = nil
        hasEnded = false
        currentTime = 0
    }

    @ObservationIgnored private(set) var isDemo = false

    func loadDemo(track: Track?, upNext: UpNext, position: Double, playing: Bool, downloaded: Set<String>, cacheBytes: Int64) {
        stop()
        isDemo = true
        self.track = track
        self.upNext = upNext
        currentLink = track.map { MediaLink(original: $0.webpageURL ?? $0.streamURL, kind: .video(id: $0.id)) }
        currentTime = position
        updateChapter(at: position)
        isPlaying = playing
        downloadedKeys = downloaded
        audioCacheBytes = cacheBytes
        clearError()
        notice = nil
    }

    func showDemoFailure() {
        fail("Couldn't load this video", suggestion: nil)
    }

    func shutdown() {
        stop()
        playerStateTask?.cancel()
        if let timeObserver { player.removeTimeObserver(timeObserver) }
        timeObserver = nil
        if let positionObserver { player.removeTimeObserver(positionObserver) }
        positionObserver = nil
    }

    func clearError() {
        errorMessage = nil
        errorSuggestion = nil
    }

    func clearNotice() {
        notice = nil
    }

    func retry() {
        clearError()
        if let retryLoad {
            retryLoad()
        } else if let link = currentLink ?? upNext.current?.link {
            resolveAndPlay(link, startAt: currentTime > 0 ? currentTime : nil)
        }
    }

    private func trackEnded() {
        log.notice("ended \(self.track?.title ?? "", privacy: .public) repeat=\(self.repeatMode.rawValue, privacy: .public)")
        if let link = currentLink {
            settings.positions.forget(link.cacheKey)
            settings.recent.markFinished(link.resolvedURL)
        }
        if repeatMode == .one {
            restartCurrentTrack()
        } else if let next = upNext.next {
            playFromQueue(next)
        } else if repeatMode == .all, let first = upNext.played.first {
            resolveAndPlay(first.link, startAt: 0) { q, _ in q.wrapAround() }
        } else if repeatMode == .all {
            restartCurrentTrack()
        } else {
            upNext.finish()
            stop()
        }
    }

    private func recordInRecent() {
        guard let track, let link = currentLink else { return }
        settings.recent.record(url: link.resolvedURL, title: track.title, kind: .video, duration: track.duration)
    }

    private func restartCurrentTrack() {
        recordInRecent()
        hasEnded = false
        currentTime = 0
        if replayFromAudioCache() { return }
        updateChapter(at: 0)
        player.seek(to: .zero, toleranceBefore: .zero, toleranceAfter: .zero)
        player.defaultRate = Float(speed.rawValue)
        player.play()
        seekGeneration += 1
        scheduleStateSync()
    }

    private func replayFromAudioCache() -> Bool {
        guard !playingCachedFile, let link = currentLink, audioCache.contains(link.cacheKey) else { return false }
        resolveAndPlay(link, startAt: 0)
        return true
    }

    private func streamRefused(_ refused: StreamRefused, by loader: ObjectIdentifier) {
        guard let current = streamLoader, ObjectIdentifier(current) == loader else { return }
        itemFailed(refused)
    }

    private func itemFailed(_ error: Error?) {
        guard !isResolving else { return }
        let description = error?.localizedDescription ?? "unknown error"
        log.error("item failed: \(description, privacy: .public)")
        if playingCachedFile, let link = currentLink {
            audioCache.remove(forKey: link.cacheKey)
            playingCachedFile = false
            cacheState = .none
            refreshAudioCacheSize()
        }
        if recoveryAttempts < Self.maxRecoveries, let link = currentLink {
            recoveryAttempts += 1
            settings.streamCache.remove(forKey: link.cacheKey)
            let position = livePosition
            resolveAndPlay(link, startAt: position > 1 ? position : nil)
        } else {
            fail("Playback failed: \(description)", suggestion: "Try again. If it keeps failing: \(service.commands.updateYTDLP)")
        }
    }

    private func prefetchNext() {
        guard let nextEntry = upNext.next else { return }
        backgroundResolve(nextEntry.link, delay: .seconds(2), isWarmUp: false)
    }

    private func handle(_ error: Error) {
        if error is CancellationError || (error as? YTDLPFailure) == .cancelled { return }
        isResolving = false
        resolvingTitle = nil
        if let failed = pendingTargetID, case .unavailable? = error as? YTDLPFailure,
           consecutiveQueueSkips < Self.maxConsecutiveSkips, let i = upNext.index(of: failed) {
            consecutiveQueueSkips += 1
            upNext.remove(failed)
            pendingCommit = nil
            pendingTargetID = nil
            if upNext.upcoming.indices.contains(i) {
                notice = "Skipped an unavailable video in up next."
                log.notice("skipping unavailable queue entry")
                playFromQueue(upNext.upcoming[i])
                return
            }
        }
        pendingCommit = nil
        pendingTargetID = nil
        if case .unsupported? = error as? YTDLPFailure, let link = pastedLink,
           settings.lastLink == link.original.absoluteString {
            settings.lastLink = nil
        }
        if let failure = error as? YTDLPFailure {
            fail(failure.message, suggestion: failure.suggestion(using: service.commands))
        } else {
            fail(error.localizedDescription, suggestion: nil)
        }
    }

    private func fail(_ message: String, suggestion: String?) {
        errorMessage = message
        errorSuggestion = suggestion
        log.error("\(message, privacy: .public)")
    }
}

enum AudioCacheState: Equatable {
    case none
    case caching(Double)
    case cached
    case playingFromCache

    var fraction: Double {
        switch self {
        case .none: 0
        case .caching(let f): f
        case .cached, .playingFromCache: 1
        }
    }
}

private struct StreamSource {
    let asset: AVURLAsset
    let loader: (any AVAssetResourceLoaderDelegate)?
}
