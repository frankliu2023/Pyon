// Copyright (C) 2026 Pyon contributors
// SPDX-License-Identifier: GPL-3.0-only
import SwiftUI
import ApplicationServices
import ServiceManagement

final class Monitor: ObservableObject {
    static let browsers = ["com.apple.Safari":"Safari", "com.google.Chrome":"Chrome",
                           "com.microsoft.edgemac":"Edge", "com.brave.Browser":"Brave",
                           "company.thebrowser.Browser":"Arc", "com.vivaldi.Vivaldi":"Vivaldi",
                           "org.mozilla.firefox":"Firefox"]
    private let prefs = UserDefaults.standard
    @Published var enabled = !UserDefaults.standard.bool(forKey:"paused") {
        didSet { prefs.set(!enabled, forKey:"paused"); changed() }
    }
    @Published var mute = UserDefaults.standard.bool(forKey:"mute") {
        didSet { prefs.set(mute, forKey:"mute"); changed() }
    }
    @Published var vision = UserDefaults.standard.bool(forKey:"vision") {
        didSet { prefs.set(vision, forKey:"vision"); changed() }
    }
    @Published var trusted = AXIsProcessTrusted()
    @Published var status = Outcome.idle {
        didSet { if prefs.string(forKey:"lastStatus") != status.rawValue { prefs.set(status.rawValue,forKey:"lastStatus") } }
    }
    @Published var count = UserDefaults.standard.integer(forKey:"clicks")
    @Published var confirmed = UserDefaults.standard.integer(forKey:"returns")
    @Published var saved = UserDefaults.standard.integer(forKey:"seconds")
    @Published var login = SMAppService.mainApp.status == .enabled
    @Published var note = ""
    @Published var details = ""
    @Published var history = [String]()
    private var generation = 0
    private var busy = false
    private var watching = false
    private var quitting = false
    private let browser = Browser()
    private let worker = DispatchQueue(label:"Pyon.browser", qos:.utility)
    private var timer: Timer?
    private var lastRecord = ""
    private var recent: pid_t?
    init() {
        timer = Timer.scheduledTimer(withTimeInterval:1.2, repeats:true) { [weak self] _ in self?.tick() }
        timer?.tolerance = 0.15
        tick()
    }
    private func changed() {
        generation += 1
        stopWatching()
        tick()
    }
    private func stopWatching() {
        guard watching else { return }
        watching = false
        worker.async { [browser] in browser.suspend() }
    }
    private func record(_ line: String) {
        guard line != lastRecord else { return }
        lastRecord = line
        let stamp = Date().formatted(.dateTime.hour().minute().second().locale(Locale(identifier:"en_US")))
        history = ["\(stamp)  \(line)"] + history.prefix(11)
    }
    // Main thread only. The frontmost supported browser, else the one used most recently,
    // else any running one. Hidden apps are skipped, so the browser need not be in front.
    private func target() -> NSRunningApplication? {
        let usable = { (app: NSRunningApplication) in
            Self.browsers[app.bundleIdentifier ?? ""] != nil && !app.isTerminated && !app.isHidden
        }
        if let front = NSWorkspace.shared.frontmostApplication, usable(front) {
            recent = front.processIdentifier
            return front
        }
        if let recent, let app = NSRunningApplication(processIdentifier: recent), usable(app) { return app }
        recent = nil
        return NSWorkspace.shared.runningApplications.first(where: usable)
    }
    func tick() {
        let allowed = AXIsProcessTrusted()
        let key = allowed ? "allowed" : "required"
        if prefs.string(forKey:"accessCheck") != key { prefs.set(key,forKey:"accessCheck") }
        if trusted != allowed { trusted = allowed }
        guard !quitting, enabled, allowed else { stopWatching(); return }
        guard !busy else { return }
        guard let app = target(), let title = Self.browsers[app.bundleIdentifier ?? ""] else {
            stopWatching()
            status = .background
            details = ""
            return
        }
        let pid = app.processIdentifier
        let token = generation
        let audio = mute
        let ocr = vision && CGPreflightScreenCaptureAccess()
        busy = true
        watching = true
        worker.async { [self] in
            let result = browser.poll(pid:pid, mute:audio, vision:ocr) {
                let check = { [self] in
                    !quitting && enabled && token == generation && AXIsProcessTrusted() &&
                    (!ocr || (vision && CGPreflightScreenCaptureAccess())) &&
                    target()?.processIdentifier == pid
                }
                return Thread.isMainThread ? check() : DispatchQueue.main.sync(execute: check)
            }
            let d = browser.summary
            DispatchQueue.main.async { [self] in
                busy = false
                guard !quitting, token == generation else { return }
                if d.pressed > 0 {
                    count += d.pressed
                    prefs.set(count,forKey:"clicks")
                }
                if d.confirmed > 0 {
                    confirmed += d.confirmed
                    saved += d.saved
                    prefs.set(confirmed,forKey:"returns")
                    prefs.set(saved,forKey:"seconds")
                }
                status = result
                details = [title, d.hasPlayer ? "Player connected" : "", d.ownsMute ? "Muted" : "",
                           d.usedVision ? "OCR" : ""].filter { !$0.isEmpty }.joined(separator:" · ")
                let message = d.confirmed > 0 ? "Playback resumed after ad" : result.rawValue
                record(title + " · " + message)
            }
        }
    }
    func quit() {
        quitting = true
        timer?.invalidate()
        worker.async { [browser] in
            browser.suspend()
            DispatchQueue.main.async { NSApp.terminate(nil) }
        }
    }
    func authorize() {
        // Open the pane directly so the system does not show a second, localized prompt.
        NSWorkspace.shared.open(URL(string:"x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!)
    }
    func setLogin(_ on: Bool) {
        note = ""
        let service = SMAppService.mainApp
        do {
            if on { try service.register() } else { try service.unregister() }
            if service.status == .requiresApproval {
                note = "Allow Pyon in System Settings → Login Items."
                SMAppService.openSystemSettingsLoginItems()
            }
        } catch { note = "Move Pyon to Applications and try again." }
        login = service.status == .enabled
    }
}

struct PyonSwitch: ToggleStyle {
    func makeBody(configuration: Configuration) -> some View {
        Button {
            configuration.isOn.toggle()
        } label: {
            HStack {
                configuration.label
                Spacer(minLength: 0)
                Capsule().fill(configuration.isOn ? Color(red:0.42,green:0.30,blue:0.88) : Color.secondary.opacity(0.35))
                    .frame(width:35,height:21)
                    .overlay(alignment:configuration.isOn ? .trailing : .leading) {
                        Circle().fill(Color.white).padding(2).shadow(color:.black.opacity(0.18),radius:1,y:1)
                    }
            }.contentShape(Rectangle())
        }.buttonStyle(.plain)
         .accessibilityValue(configuration.isOn ? "On" : "Off")
    }
}

struct Panel: View {
    @ObservedObject var model: Monitor
    @State private var advanced = false
    @State private var diagnostics = false
    @State private var requestVision = false
    let purple = Color(red:0.43,green:0.30,blue:0.88)
    var light: Color {
        if !model.enabled { return .secondary }
        if !model.trusted { return .orange }
        switch model.status {
        case .failed,.unavailable,.limited,.noAddress,.noWindow: return .orange
        case .background,.idle,.waitingPlayer: return .secondary
        default: return .green
        }
    }
    var body: some View {
        VStack(alignment:.leading,spacing:14) {
            HStack(spacing:10) {
                Image(nsImage:NSApp.applicationIconImage).resizable().frame(width:52,height:52)
                VStack(alignment:.leading,spacing:3) {
                    Text("Pyon").font(.system(size:21,weight:.bold,design:.rounded))
                    Text("You watch. Pyon skips.").font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                Toggle(isOn:$model.enabled) { EmptyView() }.frame(width:35).accessibilityLabel("Auto-skip ads").help("Auto-skip ads")
            }
            HStack {
                Circle().fill(light).frame(width:8,height:8)
                Text(!model.enabled ? "Paused" : !model.trusted ? "Accessibility access required" : model.status.rawValue)
                    .fontWeight(.medium)
            }
            if !model.trusted {
                Text("Pyon needs Accessibility access to click Skip on YouTube. In System Settings, turn on Pyon. If it’s missing, click + and select Pyon.app.").fixedSize(horizontal:false,vertical:true)
                Button("Open System Settings", action:model.authorize).buttonStyle(.borderedProminent)
            } else if model.enabled && !model.details.isEmpty {
                Text(model.details).font(.caption).foregroundStyle(.secondary).padding(.top,-7)
            }
            HStack(spacing:0) {
                metric("Skip clicks",String(model.count))
                Divider().frame(height:30)
                metric("Resumed",String(model.confirmed))
                Divider().frame(height:30)
                metric("Est. saved",model.saved > 0 ? (model.saved < 60 ? "\(model.saved)s" : "\(model.saved/60)m \(model.saved%60)s") : "—")
            }.padding(.vertical,14).background(purple.opacity(0.10),in:RoundedRectangle(cornerRadius:14))
            .help("A resume counts when ad indicators disappear and playback controls return within 6 seconds of a click. Time saved uses the remaining ad duration when available.")
            Toggle(isOn:$model.mute) { Label("Mute during ads",systemImage:"speaker.slash") }
            Toggle(isOn:Binding(get:{model.login},set:model.setLogin)) { Label("Launch at login",systemImage:"power") }
            if !model.note.isEmpty { Text(model.note).font(.caption).foregroundStyle(.orange).fixedSize(horizontal:false,vertical:true) }
            DisclosureGroup("Detection & diagnostics",isExpanded:$advanced) {
                VStack(alignment:.leading,spacing:10) {
                    if #available(macOS 14, *) {
                        Toggle("Visual detection (beta)",isOn:Binding(get:{model.vision},set:{
                            if $0 && !CGPreflightScreenCaptureAccess() { requestVision = true }
                            else { model.vision = $0 }
                        }))
                        if model.vision && !CGPreflightScreenCaptureAccess() {
                            Button("Allow screen recording, then reopen Pyon") {
                                NSWorkspace.shared.open(URL(string:"x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture")!)
                            }
                        }
                    }
                    Text("Pyon checks YouTube in the browser you used last, even behind other apps. Chrome and Safari are supported. Edge, Brave, Arc, Vivaldi and Firefox are experimental.")
                        .fixedSize(horizontal:false,vertical:true).foregroundStyle(.secondary)
                    Button(diagnostics ? "Hide activity" : "Show recent activity") { diagnostics.toggle() }
                    if diagnostics {
                        ScrollView {
                            VStack(alignment:.leading,spacing:4) {
                                ForEach(Array(model.history.enumerated()),id:\.offset) { Text($0.element) }
                            }.frame(maxWidth:.infinity,alignment:.leading)
                        }.frame(height:100)
                    }
                }.padding(.top,8).font(.caption)
            }
            Divider()
            HStack {
                Text("Pyon \(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "") · Beta").font(.caption).foregroundStyle(.secondary)
                Spacer()
                Button("GPLv3") {
                    if let file = Bundle.main.url(forResource:"LICENSE", withExtension:nil) {
                        NSWorkspace.shared.activateFileViewerSelecting([file])
                    }
                }.buttonStyle(.plain).foregroundStyle(.secondary).font(.caption)
                Button("Quit Pyon",action:model.quit).buttonStyle(.plain)
            }
        }.toggleStyle(PyonSwitch()).controlSize(.small).tint(purple).padding(20).frame(width:344)
        .onAppear { model.login = SMAppService.mainApp.status == .enabled }
        .alert("Read unlabeled buttons?",isPresented:$requestVision) {
            Button("Cancel",role:.cancel) {}
            Button("Continue") {
                model.vision = CGRequestScreenCaptureAccess()
                if !model.vision { NSWorkspace.shared.open(URL(string:"x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture")!) }
            }
        } message: { Text("Screen Recording access lets Pyon read button images when it detects an ad. Images stay in memory on this Mac and are never saved or uploaded.") }
    }
    func metric(_ title: String,_ value: String) -> some View {
        VStack(spacing:4) {
            Text(value).font(.system(size:18,weight:.bold,design:.rounded)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.6)
            Text(title).font(.caption).foregroundStyle(.secondary)
        }.frame(maxWidth:.infinity)
    }
}
@main
struct Pyon: App {
    @StateObject private var model = Monitor()
    var body: some Scene {
        MenuBarExtra { Panel(model:model).environment(\.locale, Locale(identifier:"en")) } label: {
            Image(nsImage: model.enabled ? MenuBunny.awake : MenuBunny.asleep)
                .renderingMode(.template)
                .accessibilityLabel(model.enabled ? "Pyon, auto-skip on" : "Pyon, paused")
        }.menuBarExtraStyle(.window)
    }
}
