import AppKit
let folder = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
func paint(_ n: Int) -> Data {
    let rep = NSBitmapImageRep(bitmapDataPlanes:nil, pixelsWide:n, pixelsHigh:n, bitsPerSample:8, samplesPerPixel:4, hasAlpha:true, isPlanar:false, colorSpaceName:.deviceRGB, bytesPerRow:0, bitsPerPixel:0)!
    let canvas = NSGraphicsContext(bitmapImageRep:rep)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = canvas
    let c = canvas.cgContext, s = CGFloat(n)/1024
    c.scaleBy(x:s, y:s)
    let tile = NSBezierPath(roundedRect:NSRect(x:100,y:100,width:824,height:824), xRadius:191, yRadius:191)
    c.saveGState()
    c.setShadow(offset:CGSize(width:0,height:-12*s),blur:23*s,color:NSColor.black.withAlphaComponent(0.23).cgColor)
    NSColor.systemGreen.setFill()
    tile.fill()
    c.restoreGState()
    NSGradient(colors: [
      NSColor(srgbRed:0,green:0.53,blue:0.41,alpha:1),
      NSColor(srgbRed:0.02,green:0.72,blue:0.48,alpha:1),
      NSColor(srgbRed:0.19,green:0.85,blue:0.58,alpha:1)
    ])!.draw(in:tile,angle:71)
    NSColor.white.withAlphaComponent(0.24).setStroke()
    tile.lineWidth=5
    tile.stroke()
    let small = n < 32
    c.setShadow(offset:CGSize(width:0,height:-5*s),blur:10*s,color:NSColor.black.withAlphaComponent(0.1).cgColor)
    NSColor.white.setStroke()
    let body = NSBezierPath(roundedRect:NSRect(x:310,y:224,width:404,height:576),xRadius:202,yRadius:202)
    body.lineWidth = small ? 66 : 52
    body.stroke()
    let wave = NSBezierPath()
    wave.lineWidth = small ? 54 : 39
    wave.lineCapStyle = .round
    let lengths: [CGFloat] = small ? [78,201,99] : [42,122,210,86,38]
    for (i,h) in lengths.enumerated() {
        let x: CGFloat = 512 + CGFloat(i - (lengths.count-1)/2) * (small ? 84 : 61)
        wave.move(to:NSPoint(x:x,y:574-h/2))
        wave.line(to:NSPoint(x:x,y:574+h/2))
    }
    wave.stroke()
    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using:.png,properties:[:])!
}
for n in [16,32,128,256,512] {
    for scale in 1...2 {
        let file = "icon_\(n)x\(n)" + (scale == 2 ? "@2x" : "") + ".png"
        try paint(n*scale).write(to:folder.appendingPathComponent(file))
    }
}
