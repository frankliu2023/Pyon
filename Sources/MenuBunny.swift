// Copyright (C) 2026 Pyon contributors
// SPDX-License-Identifier: GPL-3.0-only
import AppKit

enum MenuBunny {
    static let awake = icon(paused: false)
    static let asleep = icon(paused: true)

    private static func icon(paused: Bool) -> NSImage {
        let image = NSImage(size: NSSize(width: 20, height: 18), flipped: false) { _ in
            guard let context = NSGraphicsContext.current?.cgContext else { return false }
            draw(context, paused: paused)
            return true
        }
        image.isTemplate = true
        return image
    }

    static func draw(_ c: CGContext, paused: Bool) {
        c.saveGState()
        defer { c.restoreGState() }
        c.setFillColor(CGColor(gray: 0, alpha: 1))
        // One continuous silhouette keeps the ear roots soft at 1x.
        c.move(to: CGPoint(x: 10.5, y: 0.5))
        func curve(_ a: CGFloat, _ b: CGFloat, _ d: CGFloat, _ e: CGFloat, _ x: CGFloat, _ y: CGFloat) {
            c.addCurve(to: CGPoint(x:x,y:y), control1: CGPoint(x:a,y:b), control2: CGPoint(x:d,y:e))
        }
        curve(5,0.5, 2.5,2.3, 2.5,5.6)
        curve(2.5,7, 3.1,8.1, 4.2,9.2)
        curve(4.5,9.5, 4.4,9.7, 4,10.1)
        curve(-1.6,16, 3.5,19.5, 8,12)
        curve(8.4,11.3, 8.4,11.4, 9.3,11.5)
        curve(9.8,11.6, 9.8,11.7, 9.8,12.3)
        curve(9.6,19.9, 16.1,19.2, 14.7,10.9)
        curve(14.6,10.4, 14.8,10.3, 15.2,10.1)
        curve(17.2,9, 18.4,7.4, 18.4,5.6)
        curve(18.4,2.3, 15.5,0.5, 10.5,0.5)
        c.closePath()
        c.fillPath()
        c.setBlendMode(.clear)
        for x in [7.0, 14.0] {
            if paused {
                c.setLineCap(.round)
                c.setLineWidth(1.5)
                c.move(to: CGPoint(x:x-1.1, y:5.6))
                c.addQuadCurve(to: CGPoint(x:x+1.1, y:5.6), control: CGPoint(x:x,y:4.4))
                c.strokePath()
            } else {
                c.fillEllipse(in: CGRect(x:x-1.15,y:4.25,width:2.3,height:2.75))
            }
        }
    }
}
