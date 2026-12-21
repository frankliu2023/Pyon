// Copyright (C) 2026 Pyon contributors
// SPDX-License-Identifier: GPL-3.0-only
import AppKit

func color(_ rgb: Int) -> NSColor {
    NSColor(srgbRed: CGFloat(rgb >> 16) / 255, green: CGFloat(rgb >> 8 & 255) / 255,
            blue: CGFloat(rgb & 255) / 255, alpha: 1)
}
func oval(_ x: Double, _ y: Double, _ w: Double, _ h: Double, _ fill: Int) {
    color(fill).setFill()
    NSBezierPath(ovalIn: NSRect(x:x,y:y,width:w,height:h)).fill()
}
func draw(_ size: Int) throws {
    let bitmap = NSBitmapImageRep(bitmapDataPlanes:nil,pixelsWide:size,pixelsHigh:size,bitsPerSample:8,
        samplesPerPixel:4,hasAlpha:true,isPlanar:false,colorSpaceName:.deviceRGB,bytesPerRow:0,bitsPerPixel:0)!
    let ctx = NSGraphicsContext(bitmapImageRep: bitmap)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = ctx
    let g = ctx.cgContext
    g.scaleBy(x:CGFloat(size)/1024,y:CGFloat(size)/1024)
    let ground = NSBezierPath(roundedRect:NSRect(x:100,y:100,width:824,height:824),xRadius:195,yRadius:195)
    g.saveGState()
    g.setShadow(offset:CGSize(width:0,height:-12),blur:24,color:NSColor.black.withAlphaComponent(0.26).cgColor)
    color(0x5541CE).setFill(); ground.fill()
    g.restoreGState()
    NSGradient(colors:[color(0x302278),color(0x6645DA),color(0xA58AFF)])!.draw(in:ground,angle:65)
    let white = 0xFFFCF8
    g.saveGState()
    g.translateBy(x:485,y:484)
    g.rotate(by:0.25)
    for x in [-104.0,82.0] {
        g.saveGState()
        g.translateBy(x:x,y:20)
        g.rotate(by:x < 0 ? 0.39 : 0.06)
        oval(-78,-90,156,410,white)
        oval(-38,6,76,248,0xFFA6AC)
        g.restoreGState()
    }
    g.restoreGState()
    oval(224,232,519,402,white)
    oval(302,245,367,270,white)
    for x in [398.0,614.0] {
        oval(x,419,37,58,0x302451)
        oval(x+8,451,11,14,0xFFFFFF)
        oval(x-30,374,77,34,0xFFB8B1)
    }
    let nose = NSBezierPath()
    nose.move(to:NSPoint(x:502,y:422))
    nose.curve(to:NSPoint(x:546,y:422),controlPoint1:NSPoint(x:500,y:437),controlPoint2:NSPoint(x:548,y:437))
    nose.curve(to:NSPoint(x:502,y:422),controlPoint1:NSPoint(x:529,y:387),controlPoint2:NSPoint(x:519,y:387))
    color(0x432D59).setFill(); nose.fill()
    oval(595,189,263,263,0xFF895E)
    let arrow = NSBezierPath()
    arrow.move(to:NSPoint(x:677,y:377)); arrow.line(to:NSPoint(x:756,y:321)); arrow.line(to:NSPoint(x:677,y:265))
    arrow.close(); arrow.lineJoinStyle = .round; arrow.lineWidth = 15
    NSColor.white.set(); arrow.fill(); arrow.stroke()
    NSBezierPath(roundedRect:NSRect(x:773,y:258,width:22,height:126),xRadius:10,yRadius:10).fill()
    NSGraphicsContext.restoreGraphicsState()
    let data = bitmap.representation(using:.png,properties:[:])!
    for n in [16,32,128,256,512] {
        if size == n || size == n*2 {
            let suffix = size == n ? "" : "@2x"
            try data.write(to:URL(fileURLWithPath:".build/Pyon.iconset/icon_\(n)x\(n)\(suffix).png"))
        }
    }
}
for n in [16,32,64,128,256,512,1024] { try draw(n) }
