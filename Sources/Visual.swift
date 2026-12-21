// Copyright (C) 2026 Pyon contributors
// SPDX-License-Identifier: GPL-3.0-only
import AppKit
import ScreenCaptureKit
import Vision

extension Element {
    var bounds: CGRect? {
        guard let p = read("AXPosition"), let s = read("AXSize"),
              CFGetTypeID(p) == AXValueGetTypeID(), CFGetTypeID(s) == AXValueGetTypeID() else { return nil }
        var origin = CGPoint.zero
        var size = CGSize.zero
        guard AXValueGetValue(p as! AXValue, .cgPoint, &origin),
              AXValueGetValue(s as! AXValue, .cgSize, &size) else { return nil }
        return CGRect(origin: origin, size: size)
    }
}

// Called only on the serial AX worker and only for unlabeled controls in an ad.
enum Visual {
    static func label(_ item: Element, window: Element, pid: pid_t,
                      active: @escaping () -> Bool, samePage: @escaping () -> Bool) -> String? {
        guard #available(macOS 14, *), active(), CGPreflightScreenCaptureAccess(),
              let rect = item.bounds, let frame = window.bounds, frame.contains(rect),
              (45...340).contains(rect.width), (20...110).contains(rect.height) else { return nil }
        let done = DispatchSemaphore(value: 0)
        let deadline = DispatchTime.now() + 0.9
        var result: String?
        SCShareableContent.getExcludingDesktopWindows(true, onScreenWindowsOnly: true) { content, _ in
            let matches = content?.windows.filter {
                $0.owningApplication?.processID == pid && $0.windowLayer == 0 &&
                abs($0.frame.minX - frame.minX) < 3 && abs($0.frame.minY - frame.minY) < 3 &&
                abs($0.frame.width - frame.width) < 3 && abs($0.frame.height - frame.height) < 3
            } ?? []
            guard matches.count == 1, let target = matches.first, DispatchTime.now() < deadline,
                  samePage(), window.bounds == frame, item.bounds == rect else { done.signal(); return }
            let config = SCStreamConfiguration()
            config.sourceRect = rect.offsetBy(dx: -target.frame.minX, dy: -target.frame.minY)
            config.width = Int(rect.width * 2)
            config.height = Int(rect.height * 2)
            config.showsCursor = false
            config.ignoreShadowsSingleWindow = true
            let filter = SCContentFilter(desktopIndependentWindow: target)
            // Serialize capture submission with pause, quit and OCR preference changes.
            DispatchQueue.main.async {
                guard active(), DispatchTime.now() < deadline else { done.signal(); return }
                SCScreenshotManager.captureImage(contentFilter: filter, configuration: config) { image, _ in
                    defer { done.signal() }
                    guard let image, DispatchTime.now() < deadline, active() else { return }
                    let request = VNRecognizeTextRequest()
                    request.recognitionLanguages = ["en-US", "zh-Hans", "zh-Hant", "ja-JP"]
                    request.usesLanguageCorrection = false
                    try? VNImageRequestHandler(cgImage: image).perform([request])
                    guard let lines = request.results, lines.count == 1,
                          let hit = lines.first?.topCandidates(1).first, hit.confidence >= 0.85 else { return }
                    result = hit.string.trimmingCharacters(in: .whitespacesAndNewlines)
                }
            }
        }
        guard done.wait(timeout: deadline) == .success, active(), samePage(), item.bounds == rect else { return nil }
        return result
    }
}
