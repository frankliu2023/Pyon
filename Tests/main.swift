// Copyright (C) 2026 Pyon contributors
// SPDX-License-Identifier: GPL-3.0-only
import Foundation

final class Item: Accessible {
    static func == (lhs: Item, rhs: Item) -> Bool { lhs === rhs }
    var attributes: [String: String]
    var actionable = true
    var children: [Item]
    var clicks = 0
    var succeeds = true
    init(_ role: String, _ title: String = "", _ children: [Item] = []) {
        attributes = ["AXRole": role, "AXTitle": title]
        self.children = children
    }
    func string(_ key: String) -> String? { attributes[key] }
    func press() -> Bool { clicks += 1; return succeeds }
}
let button = Item("AXButton","Skip Ad")
let group = Item("AXGroup","",[button])
let page = Item("AXWebArea","",[group])
let window = Item("AXWindow","",[page])
let url = "https://www.youtube.com/watch?v=test"
var detector = Detector<Item>()
var now = Date()
var checks = 0
func expect(_ expected: Outcome, active: Bool = true, after: Double = 3) {
    now.addTimeInterval(after)
    let result = detector.scan(window: window, now: now) { active }
    precondition(result == expected, "Case \(checks + 1): \(result)")
    checks += 1
}
expect(.noAddress)
for bad in ["https://youtube.com.example.com/watch?v=123","https://example.com","https://youtube.com/","https://youtube.com/watch","http://youtube.com/watch?v=test"] {
    page.attributes["AXURL"] = bad
    expect(.idle)
}
page.attributes["AXURL"] = url
expect(.waitingPlayer)
group.attributes["AXDOMIdentifier"] = "movie_player"
expect(.idle, active: false)
button.actionable = false
expect(.scanning)
button.actionable = true
for name in ["Skip navigation","Skip intro","Skip Ad in 5","跳过片头","Skip Ads now"] {
    button.attributes["AXTitle"] = name
    expect(.scanning)
}
precondition(button.clicks == 0)
button.attributes["AXTitle"] = "Skip"
group.attributes["AXDOMIdentifier"] = "movie_player"
expect(.skipped)
expect(.scanning, after: 0.5)
expect(.scanning, after: 1)
precondition(button.clicks == 1)
group.children = []
expect(.scanning)
group.children = [button]
button.attributes["AXTitle"] = "跳过广告"
expect(.skipped)
let other = Item("AXButton", "Skip Ads")
group.children = [other]
expect(.scanning, after: 0.5)
other.succeeds = false
expect(.failed)
other.succeeds = true
expect(.retried)
group.children = [Item("AXWebArea","",[button])]
expect(.scanning)
precondition(button.clicks == 2)
window.children = []
expect(.unavailable)
page.attributes["AXURL"] = nil
window.attributes["AXDocument"] = url
group.children = [button]
now.addTimeInterval(5)
func focusCase(_ expected: Outcome) {
    now.addTimeInterval(3)
    let result = detector.scan(window: window, focusedPage: page, now: now) { true }
    precondition(result == expected)
    checks += 1
}
page.attributes["AXURL"] = "https://example.org/"
focusCase(.idle)
page.attributes["AXURL"] = nil
focusCase(.skipped)
window.attributes["AXDocument"] = nil
focusCase(.noAddress)
page.attributes["AXDocument"] = url
group.children = [Item("AXButton","Skip")]
focusCase(.skipped)
// A transiently empty Chrome window can regain its scroll area after activation.
window.children = [Item("AXGroup", "", [Item("AXScrollArea", "", [page])])]
group.children = [Item("AXButton", "Skip navigation")]
expect(.scanning)
page.attributes["AXURL"] = "https://www.youtube.com/"
expect(.idle)
page.attributes["AXURL"] = url
group.children = [Item("AXButton", "Skip")]
expect(.skipped)
let unrelated = Item("AXButton", "Skip Ad")
page.children = [group, unrelated] + Array(repeating: Item("AXGroup"), count: 1000)
group.children = [Item("AXButton", "Pause")]
expect(.scanning)
precondition(unrelated.clicks == 0)
group.children = [Item("AXButton", "Skip")]
expect(.skipped)
// Reused button, rejected first action, and a later mid-roll on the same page.
let reused = group.children[0]
expect(.retried, after: 3.2)
expect(.retried, after: 3.2)
expect(.failed, after: 3.2)
precondition(reused.clicks == 3)
expect(.skipped, after: 180)
let ad = Item("AXButton", "My Ad Center")
let sound = Item("AXButton", "Mute (m)")
let elapsed = Item("AXButton", "0 Minutes 5 Seconds of 0 Minutes 30 Seconds")
group.children = [ad,sound,elapsed]
expect(.ad)
precondition(sound.clicks == 0)
detector.autoMute = true
expect(.ad)
precondition(sound.clicks == 1 && detector.ownsMute)
sound.attributes["AXTitle"] = "Unmute (m)"
group.children.append(reused)
expect(.skipped)
group.children = [sound, Item("AXSlider", "Seek slider")]
expect(.scanning)
precondition(detector.saved == 25 && detector.confirmed && sound.clicks == 2)
sound.attributes["AXTitle"] = "Mute (m)"
expect(.scanning)
precondition(detector.saved == 0 && !detector.confirmed)
sound.attributes["AXTitle"] = "Unmute (m)"
group.children = [sound,ad]
expect(.ad)
detector.suspend()
precondition(sound.clicks == 2)
let blank = Item("AXButton")
group.children = [blank]
detector.visualLabel = { _ in "Skip" }
expect(.scanning)
group.children.append(ad)
expect(.skipped)
precondition(detector.usedVision && blank.clicks == 1)
detector.visualLabel = { _ in "Shop now" }
expect(.ad)
precondition(blank.clicks == 1)
precondition(Detector<Item>.remaining("0:05 / 1:30") == 85)
precondition(Detector<Item>.remaining("0:10 / 13:45") == nil)
// No statistics may leak into the next poll when a browser window closes.
detector.suspend()
precondition(!detector.confirmed && !detector.pressed && !detector.hasPlayer)
group.children = [reused,ad,elapsed]
expect(.skipped)
group.children = [Item("AXButton","Skip"),ad,elapsed]
expect(.retry, after:2.1)
precondition(!detector.pressed)
expect(.retried, after:1.2)
precondition(detector.pressed)
group.children = [Item("AXSlider","Seek slider")]
expect(.scanning)
precondition(detector.saved == 25)
detector.suspend()
precondition(detector.saved == 0 && !detector.confirmed)
group.children = [sound,ad]
sound.attributes["AXTitle"] = "Mute (m)"
expect(.ad, active:false)
precondition(!detector.ownsMute)
expect(.ad)
precondition(detector.ownsMute)
sound.attributes["AXTitle"] = "Unmute (m)"
detector.suspend()
precondition(sound.clicks == 4)
sound.attributes["AXTitle"] = "Mute (m)"
expect(.ad)
expect(.ad)
precondition(!detector.ownsMute && sound.clicks == 5)
group.children = [Item("AXButton","Skip Ad in 3"),ad]
expect(.ad)
precondition(!detector.pressed)
group.children = [Item("AXButton","Skip")]
page.attributes["AXURL"] = "https://www.youtube.com.evil.test/watch?v=test"
expect(.idle)
precondition(!detector.pressed)
// Skip can destroy the ad controls before the content player is ready.
page.attributes["AXURL"] = url
let oldVolume = Item("AXButton","Mute (m)")
group.children = [oldVolume,ad]
expect(.ad)
oldVolume.attributes["AXTitle"] = "Unmute (m)"
group.children.append(reused)
expect(.skipped)
oldVolume.actionable = false
group.children = []
expect(.scanning, after:1)
precondition(detector.ownsMute)
let newVolume = Item("AXButton","Unmute (m)")
newVolume.succeeds = false
group.children = [newVolume]
expect(.scanning, after:1)
precondition(detector.ownsMute && newVolume.clicks == 1)
newVolume.succeeds = true
expect(.scanning, after:1)
precondition(newVolume.clicks == 2)
// AXPress can report success without changing the player.
expect(.scanning, after:1.5)
precondition(newVolume.clicks == 3)
newVolume.attributes["AXTitle"] = "Mute (m)"
expect(.scanning, after:1)
precondition(!detector.ownsMute && newVolume.clicks == 3)
// Never claim a pre-muted video, including consecutive ads.
newVolume.attributes["AXTitle"] = "Unmute (m)"
group.children.append(ad)
expect(.ad)
expect(.ad)
group.children = [newVolume]
expect(.scanning)
precondition(!detector.ownsMute && newVolume.clicks == 3)
// A different video must never inherit a pending restore.
newVolume.attributes["AXTitle"] = "Mute (m)"
group.children.append(ad)
expect(.ad)
newVolume.actionable = false
let otherVolume = Item("AXButton","Unmute (m)")
group.children = [otherVolume]
page.attributes["AXURL"] = url + "2"
expect(.scanning)
precondition(!detector.ownsMute && otherVolume.clicks == 0)
// A late manual mute must not be undone after the recovery window.
otherVolume.attributes["AXTitle"] = "Mute (m)"
group.children.append(ad)
expect(.ad)
group.children = []
expect(.scanning)
otherVolume.attributes["AXTitle"] = "Unmute (m)"
group.children = [otherVolume]
expect(.scanning, after:10)
precondition(!detector.ownsMute && otherVolume.clicks == 1)
// When the ad ends naturally the same replacement recovery applies.
otherVolume.attributes["AXTitle"] = "Mute (m)"
group.children.append(ad)
expect(.ad)
group.children = [Item("AXButton","Unmute (m)")]
expect(.scanning, active:false)
precondition(group.children[0].clicks == 0)
expect(.scanning)
precondition(group.children[0].clicks == 1)
group.children[0].attributes["AXTitle"] = "Mute (m)"
expect(.scanning)
precondition(!detector.ownsMute)
// Cancel at the first visual lookup, both with and without a pending Skip result.
for reason in ["pause", "permission", "window", "disableOCR", "navigation"] {
    for hit in [false, true] {
        var probe = Detector<Item>()
        var active = true
        var calls = 0
        let controls = [Item("AXButton"), Item("AXButton"), Item("AXButton")]
        group.children = [ad] + controls
        page.attributes["AXURL"] = url
        probe.visualLabel = { _ in
            calls += 1
            if reason == "navigation" { page.attributes["AXURL"] = url + "2" }
            else { active = false }
            return hit ? "Skip" : nil
        }
        let outcome = probe.scan(window: window, now: now) { active }
        precondition(outcome == .idle && calls == 1 && !probe.pressed && !probe.usedVision)
        precondition(controls.allSatisfy { $0.clicks == 0 })
        checks += 1
    }
}
print("Passed \(checks) detector cases")
