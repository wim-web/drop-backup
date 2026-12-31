import AppKit

func color(_ hex: Int) -> NSColor {
    NSColor(srgbRed:CGFloat((hex >> 16) & 255)/255, green:CGFloat((hex >> 8) & 255)/255, blue:CGFloat(hex & 255)/255, alpha:1)
}
func tile(_ x:CGFloat,_ y:CGFloat,_ w:CGFloat,_ h:CGFloat,_ r:CGFloat) -> NSBezierPath {
    NSBezierPath(roundedRect:NSMakeRect(x,y,w,h), xRadius:r, yRadius:r)
}
func paint(_ n:Int) -> Data {
    let image = NSImage(size:NSSize(width:n,height:n))
    image.lockFocus()
    let context = NSGraphicsContext.current!.cgContext
    context.scaleBy(x:CGFloat(n)/1024,y:CGFloat(n)/1024)
    let bg=tile(99,99,826,826,188)
    context.saveGState()
    context.setShadow(offset:CGSize(width:0,height:-14),blur:26,color:NSColor.black.withAlphaComponent(0.25).cgColor)
    color(0x1643ad).setFill()
    bg.fill()
    context.restoreGState()
    NSGradient(colors:[color(0x58c8ff),color(0x267cf8),color(0x2542b4)])!.draw(in:bg,angle:-74)
    NSColor.white.withAlphaComponent(0.4).setStroke()
    bg.lineWidth=5
    bg.stroke()
    context.saveGState()
    context.setShadow(offset:CGSize(width:0,height:-18),blur:16,color:color(0x133d97).withAlphaComponent(0.52).cgColor)
    color(0xf5fbff).setFill()
    let body=tile(205,238,614,205,68)
    body.fill()
    context.restoreGState()
    NSGradient(colors:[color(0xf9feff),color(0xbed9fc)])!.draw(in:body,angle:-90)
    color(0x134189).setFill()
    tile(243,270,538,140,42).fill()
    color(0x6cf9c8).setFill()
    NSBezierPath(ovalIn:NSMakeRect(674,319,44,44)).fill()
    color(0xadceff).setFill()
    for x in [315,363,411,459] { tile(CGFloat(x),307,18,66,9).fill() }
    let arrow=NSBezierPath()
    arrow.lineCapStyle = .round
    arrow.lineJoinStyle = .round
    arrow.lineWidth=80
    arrow.move(to:NSPoint(x:512,y:768))
    arrow.line(to:NSPoint(x:512,y:527))
    arrow.move(to:NSPoint(x:369,y:657))
    arrow.line(to:NSPoint(x:512,y:514))
    arrow.line(to:NSPoint(x:655,y:657))
    NSColor.white.setStroke()
    arrow.stroke()
    image.unlockFocus()
    let rep=NSBitmapImageRep(data:image.tiffRepresentation!)!
    return rep.representation(using:.png,properties:[:])!
}
try paint(1024).write(to: URL(fileURLWithPath:".build/icon.png"))
