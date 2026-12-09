import Foundation
import MediaPlayer
import os
import SorlCore

@objc(MPNowPlayingPlaybackQueueDataSource) private protocol PlaybackQueueDataSource: NSObjectProtocol {}

nonisolated final class NowPlayingQueue: NSObject, PlaybackQueueDataSource, @unchecked Sendable {
    struct Snapshot: Equatable, @unchecked Sendable {
        var upNext: UpNext
        var title: String
        var subtitle: String?
        var album: String?
        var duration: Double?
        var artwork: MPMediaItemArtwork?
        var elapsed: Double
        var rate: Double
        var defaultRate: Double
        var info: NSDictionary
    }

    private struct State: @unchecked Sendable {
        var snapshot: Snapshot?
        var current: MPContentItem?
    }

    private static let setDataSource = NSSelectorFromString("setPlaybackQueueDataSource:")
    private static let invalidate = NSSelectorFromString("invalidatePlaybackQueue")

    static func isSupported(by center: MPNowPlayingInfoCenter) -> Bool {
        center.responds(to: setDataSource) && center.responds(to: invalidate)
    }

    private var installed = false

    private let state = OSAllocatedUnfairLock(initialState: State())

    func publish(_ next: Snapshot?, to center: MPNowPlayingInfoCenter) {
        let (previous, current) = state.withLockUnchecked { state in
            let previous = state.snapshot
            state.snapshot = next
            if next?.upNext.current?.id != previous?.upNext.current?.id { state.current = nil }
            return (previous, state.current)
        }
        guard next != previous, Self.isSupported(by: center) else { return }
        if let next, let current { Self.apply(next, to: current) }
        if next != nil, !installed {
            installed = true
            center.perform(Self.setDataSource, with: self)
        }
        if let next, next.upNext != previous?.upNext { center.perform(Self.invalidate) }
    }

    @objc(nowPlayingInfoCenter:contentItemIDForOffset:)
    func contentItemID(_ center: MPNowPlayingInfoCenter, forOffset offset: Int) -> String? {
        state.withLock { $0.snapshot?.upNext.item(atOffset: offset)?.id.uuidString }
    }

    @objc(nowPlayingInfoCenter:contentItemIDsFromOffset:toOffset:nowPlayingIndex:)
    func contentItemIDs(_ center: MPNowPlayingInfoCenter, from: Int, to: Int,
                        nowPlayingIndex: UnsafeMutablePointer<Int>?) -> [String] {
        let (items, currentIndex) = state.withLock { $0.snapshot?.upNext.items(fromOffset: from, toOffset: to) } ?? ([], nil)
        nowPlayingIndex?.pointee = currentIndex ?? NSNotFound
        return items.map(\.id.uuidString)
    }

    @objc(nowPlayingInfoCenter:contentItemForID:)
    func contentItem(_ center: MPNowPlayingInfoCenter, forID identifier: String) -> MPContentItem? {
        guard let id = UUID(uuidString: identifier) else { return nil }
        return state.withLockUnchecked { state -> MPContentItem? in
            guard let snapshot = state.snapshot, let item = snapshot.upNext.item(withID: id) else { return nil }
            if item.id == snapshot.upNext.current?.id {
                if let current = state.current { return current }
                guard let content = Self.makeContentItem(identifier) else { return nil }
                Self.apply(snapshot, to: content)
                state.current = content
                return content
            }
            guard let content = Self.makeContentItem(identifier) else { return nil }
            content.title = item.title
            content.isPlayable = true
            Self.set(item.duration, "duration", on: content)
            return content
        }
    }

    private static func apply(_ snapshot: Snapshot, to content: MPContentItem) {
        set(snapshot.info, "nowPlayingInfo", on: content)
        content.title = snapshot.title
        content.isPlayable = true
        set(true, "hasArtwork", on: content)
        if let artwork = snapshot.artwork, content.artwork !== artwork {
            content.artwork = artwork
        }
        set(snapshot.album, "albumName", on: content)
        set(snapshot.subtitle, "trackArtistName", on: content)
        set(snapshot.duration ?? snapshot.upNext.current?.duration, "duration", on: content)
        set(snapshot.defaultRate, "defaultPlaybackRate", on: content)
        set(snapshot.rate, "playbackRate", on: content)
        set(snapshot.elapsed, "elapsedTime", on: content)
    }

    @objc(nowPlayingInfoCenter:artworkForContentItem:size:completion:)
    func artwork(_ center: MPNowPlayingInfoCenter, for item: MPContentItem, size: CGSize,
                 completion: @escaping @convention(block) (AnyObject?, AnyObject?) -> Void) {
        let id = item.identifier
        let current = state.withLock { $0.snapshot }
        let art = current?.upNext.current?.id.uuidString == id ? current?.artwork : nil
        completion(art?.image(at: size), nil)
    }

    private static func makeContentItem(_ identifier: String) -> MPContentItem? {
        guard let type = NSClassFromString("MPNowPlayingContentItem"), type.isSubclass(of: MPContentItem.self) else {
            return MPContentItem(identifier: identifier)
        }
        typealias Alloc = @convention(c) (AnyClass, Selector) -> UnsafeMutableRawPointer?
        typealias Initialize = @convention(c) (UnsafeMutableRawPointer, Selector, NSString) -> Unmanaged<MPContentItem>?
        let alloc = NSSelectorFromString("alloc"), initialize = #selector(MPContentItem.init(identifier:))
        guard class_respondsToSelector(object_getClass(type), alloc), class_respondsToSelector(type, initialize),
              let allocIMP = class_getMethodImplementation(object_getClass(type), alloc),
              let initIMP = class_getMethodImplementation(type, initialize),
              let raw = unsafeBitCast(allocIMP, to: Alloc.self)(type, alloc) else { return MPContentItem(identifier: identifier) }
        return unsafeBitCast(initIMP, to: Initialize.self)(raw, initialize, identifier as NSString)?.takeRetainedValue()
    }

    private static func set(_ value: Any?, _ key: String, on item: MPContentItem) {
        guard let value, item.responds(to: NSSelectorFromString("set\(key.prefix(1).uppercased())\(key.dropFirst()):")) else { return }
        item.setValue(value, forKey: key)
    }
}


