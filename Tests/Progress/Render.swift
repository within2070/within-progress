import AppKit

// Draw the shipping views into a local bitmap. No screenshot or window server UI.
@main @MainActor struct Render {
    static func main() throws {
        let args=CommandLine.arguments
        let input=try Data(contentsOf:URL(fileURLWithPath:args[1]))
        let note=try JSONDecoder().decode(ProgressNote.self,from:input)
        precondition(note.valid)
        let scale=2, width=600,height=1024
        let rep=NSBitmapImageRep(bitmapDataPlanes:nil,pixelsWide:width*scale,pixelsHigh:height*scale,
            bitsPerSample:8,samplesPerPixel:4,hasAlpha:true,isPlanar:false,colorSpaceName:.deviceRGB,bytesPerRow:0,bitsPerPixel:0)!
        let bitmap=NSGraphicsContext(bitmapImageRep:rep)!
        let ctx=bitmap.cgContext
        ctx.translateBy(x:0,y:CGFloat(height*scale))
        ctx.scaleBy(x:CGFloat(scale),y:-CGFloat(scale))
        NSGraphicsContext.current=NSGraphicsContext(cgContext:ctx,flipped:true)
        let dark=args[3]=="dark"
        NSColor(white:dark ? 0.08:0.94,alpha:1).setFill()
        CGRect(x:0,y:0,width:width,height:height).fill()
        let ink=Paint(dark:dark)
        let multi=args.count>4 && args[4]=="projects"
        func tile(_ x:CGFloat,_ y:CGFloat,_ block:()->Void) {
            ctx.saveGState()
            ctx.translateBy(x:x,y:y)
            block()
            ctx.restoreGState()
        }
        var y:CGFloat=17
        for kind in StripSize.allCases {
            let names=["新项目示例","项目进度","Demo"]
            let name=multi ? names[kind.rawValue]:"项目进度"
            let pinned=multi && kind != .large
            let size=ink.fittedSize(kind.dimensions,available:CGSize(width:580,height:720),
                                    project:name,pinned:pinned,note:note)
            tile((600-size.width)/2,y) {
                ink.strip(size,reading:.ready(note),goal:false,locked:kind == .large,
                          project:name,pinned:pinned,diameter:CGFloat(kind.dimensions.diameter))
            }
            y+=size.height+12
        }
        let size=StripSize.regular.size
        tile(66,y) { ink.strip(size,reading:.ready(note),goal:true,locked:false,hoveringMenu:true,pinned:multi) }
        y+=size.height+6
        tile(66,y) {
            let width=size.width, height:CGFloat=496
            ink.details(CGRect(x:0,y:0,width:width,height:height),note:note,locked:false,pinned:multi)
            ctx.clip(to:CGRect(x:1,y:Paint.headerHeight,width:width-2,height:height-Paint.headerHeight-Paint.footerHeight))
            var top=Paint.headerHeight
            for (index,group) in note.groups.enumerated() where top<height {
                tile(1,top) {ink.heading(group,CGRect(x:0,y:0,width:width-2,height:31))}
                top+=31
                for (row,item) in group.items.enumerated() where top<height {
                    let open=index==0 && row==0
                    let rowH=open ? ink.height(item,width:width-2):35
                    tile(1,top) { ink.entry(item,in:CGRect(x:0,y:0,width:width-2,height:rowH),open:open,hot:false) }
                    top+=rowH
                }
            }
        }
        tile(66,y+510) {
            ink.strip(size,reading:.problem("便签不可用，请检查文稿权限"),goal:false,locked:false)
        }
        NSGraphicsContext.current=nil
        try rep.representation(using:.png,properties:[:])!.write(to:URL(fileURLWithPath:args[2]))
    }
}
