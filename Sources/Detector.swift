// Copyright (C) 2026 Pyon contributors
// SPDX-License-Identifier: GPL-3.0-only
import Foundation

protocol Accessible: Equatable {
    func string(_ key: String) -> String?
    var children: [Self] { get }
    var actionable: Bool { get }
    func press() -> Bool
}

enum Outcome: String {
    case ad = "Ad playing"
    case waitingPlayer = "Looking for the player"
    case retried = "Retried Skip"
    case retry = "Ad still playing. Retrying soon…"
    case idle = "Open a YouTube video"
    case background = "Switch to a supported browser"
    case scanning = "Waiting for a Skip button"
    case skipped = "Clicked Skip"
    case failed = "Couldn’t skip this ad"
    case noWindow = "No browser window found"
    case unavailable = "Waiting for browser controls"
    case noAddress = "Can’t verify the page address"
    case limited = "Scan limit reached. Retrying…"
}

struct Detector<Node: Accessible> {
    private var last: Node?
    private var lastDocument: Node?
    private var lastAddress: String?
    private var lastPress = Date.distantPast
    private var pendingSeconds = 0
    private var muted: Node?
    private var restoreUntil: Date?
    private var retryRestore = Date.distantPast
    private var attempts = 0
    private var silenceOverride = false
    private var lastVisual = Date.distantPast
    private(set) var saved = 0
    private(set) var confirmed = false
    private(set) var pressed = false
    private(set) var usedVision = false
    private(set) var hasPlayer = false
    private(set) var sawAd = false
    var ownsMute: Bool { muted != nil }
    var autoMute = false
    var visualLabel: ((Node) -> String?)?
    private let skipLabels = ["skip ad", "skip ads", "skip advertisement", "跳过广告", "略過廣告", "跳過廣告", "広告をスキップ", "광고 건너뛰기", "omitir anuncio", "überspringen", "ignorer l’annonce", "skip", "跳过", "略過", "跳過", "スキップ", "건너뛰기", "omitir", "ignorer"]
    private let adLabels = ["my ad center", "我的广告中心", "我的廣告中心", "about this ad", "关于此广告", "關於這則廣告", "sponsored", "赞助商广告", "贊助商廣告", "広告について", "スポンサー", "mi centro de anuncios", "mein anzeigen-center"]
    private let muteLabels = ["mute (m)", "mute", "静音 (m)", "靜音 (m)", "静音", "靜音", "ミュート (m)"]
    private let unmuteLabels = ["unmute (m)", "unmute", "取消静音 (m)", "取消靜音 (m)", "取消静音", "取消靜音", "ミュートを解除 (m)"]
    private var nextAttempt = Date.distantPast
    private let paths = ["/live/", "/shorts/", "/embed/"]
    func video(_ address: String?) -> Bool {
        guard let address, let url = URL(string: address),
              url.scheme == "https", let host = url.host?.lowercased(),
              ["www.youtube.com", "youtube.com", "m.youtube.com"].contains(host) else { return false }
        return url.path == "/watch" ? URLComponents(url: url, resolvingAgainstBaseURL: false)?
            .queryItems?.contains(where: { $0.name == "v" && !($0.value ?? "").isEmpty }) == true
            : paths.contains { url.path.hasPrefix($0) && url.path.count > $0.count }
    }

    private func label(_ node: Node) -> String {
        for key in ["AXTitle", "AXDescription", "AXHelp", "AXValue"] {
            if let s = node.string(key)?.trimmingCharacters(in: .whitespacesAndNewlines), !s.isEmpty {
                return s.lowercased()
            }
        }
        return ""
    }

    private mutating func forgetMute() {
        muted = nil
        restoreUntil = nil
        retryRestore = .distantPast
    }

    // Only use a replacement control from the same validated video document.
    // AXPress can succeed before YouTube updates its label. Verify on a later poll.
    private mutating func restore(_ control: Node?, now: Date) {
        guard muted != nil else { return }
        if restoreUntil == nil { restoreUntil = now.addingTimeInterval(8) }
        guard let deadline = restoreUntil, now <= deadline else { forgetMute(); return }
        guard let control else { return }
        let name = label(control)
        if muteLabels.contains(name) { forgetMute(); return }
        guard unmuteLabels.contains(name), control.actionable, now >= retryRestore else { return }
        muted = control
        if control.press() { retryRestore = now.addingTimeInterval(1.4) }
    }

    mutating func suspend() {
        // On leaving the page only the original, still-live toggle is safe.
        if let own = muted, Date() >= retryRestore, own.actionable, unmuteLabels.contains(label(own)) {
            _ = own.press()
        }
        forgetMute()
        confirmed = false
        pressed = false
        saved = 0
        sawAd = false
        usedVision = false
        hasPlayer = false
        lastAddress = nil
        lastDocument = nil
        last = nil
        attempts = 0
        pendingSeconds = 0
        silenceOverride = false
    }

    static func remaining(_ text: String) -> Int? {
        let parts = text.components(separatedBy: " / ")
        let english = text.lowercased().components(separatedBy: " of ")
        func seconds(_ part: String) -> Int? {
            let numbers = part.split(whereSeparator: { !$0.isNumber }).compactMap { Int($0) }
            guard numbers.count == 2, numbers[1] < 60, numbers[0] <= 10 else { return nil }
            return numbers[0] * 60 + numbers[1]
        }
        let pair = parts.count == 2 ? parts : english
        guard pair.count == 2, let elapsed = seconds(pair[0]), let total = seconds(pair[1]),
              total <= 600, total > elapsed else { return nil }
        return total - elapsed
    }

    private func url(_ page: Node, window: Node) -> String? {
        for value in [page.string("AXURL"), page.string("AXDocument")] {
            if let value, !value.isEmpty { return value }
        }
        return window.string("AXDocument")
    }

    mutating func scan(window: Node, focusedPage: Node? = nil, now: Date = Date(), current: () -> Bool) -> Outcome {
        saved = 0
        confirmed = false
        pressed = false
        usedVision = false
        sawAd = false
        hasPlayer = false
        var skip: Node?
        var mute: Node?
        var timeLeft: Int?
        var unknown = [Node]()
        var evidence = false
        var playback = false
        var root: Node?
        var incomplete = false
        // Only enter the main document. Do not follow frames, links, or other tabs.
        var queue: [(Node, Bool)] = [(focusedPage ?? window, false)]
        var index = 0
        var document: Node?
        var address: String?
        var playerFound = false
        let start = ProcessInfo.processInfo.systemUptime
        while index < queue.count {
            if index >= 900 || ProcessInfo.processInfo.systemUptime - start > 0.65 { incomplete = true; break }
            let (node, player) = queue[index]
            index += 1
            guard let role = node.string("AXRole") else { continue }
            if role == "AXWebArea" {
                guard document == nil else { continue }
                address = url(node, window: window)
                guard video(address) else { suspend(); return address == nil ? .noAddress : .idle }
                if lastDocument != node || lastAddress != address {
                    suspend()
                    nextAttempt = .distantPast
                    lastDocument = node
                    lastAddress = address
                }
                document = node
                queue = [(node, false)]
                index = 1
            } else if player {
                let name = label(node)
                if adLabels.contains(name) { evidence = true }
                if role == "AXButton" {
                    if skipLabels.contains(name), node.actionable { skip = node }
                    if muteLabels.contains(name) || unmuteLabels.contains(name) { mute = node }
                    if name.isEmpty, visualLabel != nil, unknown.count < 8, node.actionable { unknown.append(node) }
                    if name.contains(" / ") || name.contains(" of ") {
                        timeLeft = Self.remaining(name) ?? timeLeft
                        playback = true
                    }
                }
                if role == "AXSlider", ["seek slider", "进度条", "播放進度"].contains(name), node.actionable {
                    playback = true
                }
            }
            if ["AXButton","AXLink","AXImage","AXStaticText","AXTextField","AXToolbar","AXTabGroupButton","AXMenu","AXDialog","AXSlider"].contains(role) { continue }
            var inside = player
            if document != nil && !inside && ["AXGroup", "AXLandmarkRegion", "AXVideo"].contains(role) {
                inside = node.string("AXDOMIdentifier") == "movie_player" ||
                    node.string("AXDOMClassList")?.split(separator: " ").contains("html5-video-player") == true ||
                    ["youtube video player", "youtube 视频播放器", "youtube 影片播放器"].contains(label(node))
            }
            if inside && !playerFound {
                // All remaining siblings are outside the player (comments, recommendations).
                queue.removeSubrange(index...)
                playerFound = true
                root = node
                hasPlayer = true
            }
            let children = node.children
            if playerFound && children.count > 1200 - queue.count { incomplete = true }
            for child in children.prefix(max(0, 1200 - queue.count)) {
                if inside {
                    queue.insert((child, true), at: index)
                } else {
                    queue.append((child, false))
                }
            }
        }
        guard let document, let address, let root else {
            restore(nil, now: now)
            if incomplete || queue.count >= 1200 { return .limited }
            return document == nil ? .unavailable : .waitingPlayer
        }
        if skip == nil, evidence, !incomplete, !unknown.isEmpty, let visualLabel,
           now.timeIntervalSince(lastVisual) >= 2, current() {
            lastVisual = now
            for candidate in unknown.prefix(3) {
                guard current(), url(document, window: window) == address else { return .idle }
                let name = visualLabel(candidate)
                guard current(), url(document, window: window) == address else { return .idle }
                if let name, skipLabels.contains(name.lowercased()) {
                    skip = candidate
                    usedVision = true
                    break
                }
            }
        }
        sawAd = evidence || skip != nil
        func valid() -> Bool {
            url(document, window: window) == address && root.string("AXRole") != nil && current()
        }
        if muted != nil && (!autoMute || (!sawAd && !incomplete)) && valid() {
            restore(mute, now: now)
        }
        if !sawAd && !incomplete {
            if playback && last != nil && now.timeIntervalSince(lastPress) <= 6 {
                confirmed = true
                saved = pendingSeconds
            }
            silenceOverride = false
        }
        if skip == nil && !incomplete && (playback || !sawAd || now.timeIntervalSince(lastPress) > 6) {
            last = nil
            attempts = 0
            pendingSeconds = 0
        }
        if let skip {
            guard now >= nextAttempt else { return .scanning }
            // A DOM button can be reused across mid-rolls. Bound retries, never blacklist it.
            let repeating = last != nil && now.timeIntervalSince(lastPress) < 15
            if repeating && attempts >= 3 { return .failed }
            if repeating && now.timeIntervalSince(lastPress) < 3 { return .retry }
            guard skip.actionable, (usedVision ? label(skip).isEmpty : skipLabels.contains(label(skip))),
                  valid() else { return .idle }
            nextAttempt = now.addingTimeInterval(2)
            guard skip.press() else { return .failed }
            pressed = true
            attempts = repeating ? attempts + 1 : 1
            lastPress = now
            last = skip
            pendingSeconds = evidence ? (timeLeft ?? 0) : 0
            return repeating ? .retried : .skipped
        }
        if autoMute, evidence, let mute, mute.actionable, muteLabels.contains(label(mute)) {
            if muted != nil { forgetMute(); silenceOverride = true }
            if !silenceOverride, valid(), mute.press() { muted = mute }
        }
        if incomplete || queue.count >= 1200 { return .limited }
        if sawAd { return .ad }
        return .scanning
    }
}
