import AppKit

// 静态 Finder 安装窗口，图标由访达自行显示。
let width: CGFloat = 640, height: CGFloat = 382
let scale = Int(CommandLine.arguments[1])!
let bmp = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(width)*scale,
    pixelsHigh: Int(height)*scale, bitsPerSample: 8, samplesPerPixel: 4,
    hasAlpha: true, isPlanar: false, colorSpaceName:.deviceRGB, bytesPerRow:0, bitsPerPixel:0)!
bmp.size = NSSize(width:width, height:height)
NSGraphicsContext.saveGraphicsState()
let canvas = NSGraphicsContext(bitmapImageRep:bmp)!
NSGraphicsContext.current = canvas
canvas.cgContext.scaleBy(x:CGFloat(scale),y:CGFloat(scale))
func color(_ r:CGFloat,_ g:CGFloat,_ b:CGFloat)->NSColor {
    NSColor(srgbRed:r/255,green:g/255,blue:b/255,alpha:1)
}
let ink = color(18,57,49), jade = color(13,139,104), muted = color(61,86,81)
let bounds = NSRect(x:0,y:0,width:width,height:height)
NSGradient(starting:color(241,249,245),ending:color(252,253,252))!.draw(in:bounds, angle:90)
func title(_ t:String,_ midpoint:CGFloat,_ size:CGFloat,_ weight:NSFont.Weight,_ tint:NSColor){
    let text = NSAttributedString(string:t,attributes:[.font:NSFont.systemFont(ofSize:size,weight:weight),.foregroundColor:tint])
    text.draw(at:NSPoint(x:(width-text.size().width)*0.5,y:height-midpoint-text.size().height*0.5))
}
title("滚轮语音",39,26,.semibold,ink)
title("将左侧图标拖到右侧的「应用程序」文件夹",77,15,.medium,muted)
let line = NSBezierPath()
let y = height - 162
line.move(to:NSPoint(x:282,y:y))
line.line(to:NSPoint(x:358,y:y))
line.move(to:NSPoint(x:344,y:y+14))
line.line(to:NSPoint(x:358,y:y))
line.line(to:NSPoint(x:344,y:y-14))
line.lineWidth=4.5
line.lineJoinStyle = .round
line.lineCapStyle = .round
jade.setStroke()
line.stroke()
color(207,226,219).setFill()
NSRect(x:46,y:height-269,width:548,height:1).fill()
title("打开微信输入法，确认 Fn + 空格可以启动语音输入。",305,14,.medium,ink)
title("从「应用程序」启动滚轮语音，按提示设置权限。",333,14,.regular,muted)
NSGraphicsContext.restoreGraphicsState()
try bmp.representation(using:.png,properties:[:])!.write(to:URL(fileURLWithPath:CommandLine.arguments[2]))
