import AppKit
import CoreText

// Single-owner Core Text storage. Do not bridge Swift attribute dictionaries
// through NSStringDrawing while an AppKit item view is being redrawn.
@MainActor
enum PanelText {
    private static let codeFont = CTFontCreateWithName("Menlo-Regular" as CFString,11,nil)

    // The number column used to abort in NSAttributedString.size() on macOS 15.
    // Codes are short identifiers. Draw the glyphs directly, with no typesetter.
    static func code(_ string:String,in rect:CGRect,color:NSColor) {
        guard !string.isEmpty,rect.width>0,let cg=NSGraphicsContext.current?.cgContext else {return}
        let chars=Array((string.count>7 ? String(string.prefix(6))+"…":string).utf16)
        var glyphs=[CGGlyph](repeating:0,count:chars.count)
        guard CTFontGetGlyphsForCharacters(codeFont,chars,&glyphs,chars.count) else {return}
        var advances=[CGSize](repeating:.zero,count:chars.count)
        CTFontGetAdvancesForGlyphs(codeFont,.horizontal,glyphs,&advances,chars.count)
        var x:CGFloat=0, positions=[CGPoint]()
        for advance in advances {
            positions.append(CGPoint(x:x,y:0))
            x+=advance.width
        }
        let baseline=rect.midY+(CTFontGetAscent(codeFont)-CTFontGetDescent(codeFont))/2
        let saved=cg.textMatrix
        cg.saveGState()
        cg.clip(to:rect)
        cg.setFillColor(color.cgColor)
        cg.translateBy(x:rect.minX,y:baseline.rounded())
        cg.scaleBy(x:1,y:-1)
        cg.textMatrix = .identity
        CTFontDrawGlyphs(codeFont,glyphs,positions,glyphs.count,cg)
        cg.restoreGState()
        cg.textMatrix=saved
    }

    private static func attributed(_ string:String, font:NSFont,color:NSColor) -> CFAttributedString? {
        guard !string.isEmpty,let storage=CFAttributedStringCreateMutable(nil,0) else {return nil}
        CFAttributedStringReplaceString(storage,CFRange(location:0,length:0),string as CFString)
        let range=CFRange(location:0,length:CFAttributedStringGetLength(storage))
        CFAttributedStringSetAttribute(storage,range,kCTFontAttributeName,font as CTFont)
        CFAttributedStringSetAttribute(storage,range,kCTForegroundColorAttributeName,color.cgColor)
        return storage
    }

    private static func line(_ string:String,_ font:NSFont,_ color:NSColor) -> CTLine? {
        guard let str=attributed(string,font:font,color:color) else {return nil}
        return CTLineCreateWithAttributedString(str)
    }

    private static func width(_ line:CTLine) -> CGFloat {
        CGFloat(CTLineGetTypographicBounds(line,nil,nil,nil))
    }

    static func measure(_ string:String,_ font:NSFont) -> CGFloat {
        guard let text=line(string,font,.black) else {return 0}
        return ceil(width(text))
    }

    private static func draw(_ line:CTLine,in rect:CGRect,align:NSTextAlignment) {
        guard !rect.isEmpty,let cg=NSGraphicsContext.current?.cgContext else {return}
        var ascent:CGFloat=0,descent:CGFloat=0
        let w=CGFloat(CTLineGetTypographicBounds(line,&ascent,&descent,nil))
        let x=align == .right ? rect.maxX-w:(align == .center ? rect.midX-w/2:rect.minX)
        let y=rect.midY+(ascent-descent)/2
        let saved=cg.textMatrix,point=cg.textPosition
        cg.saveGState()
        cg.clip(to:rect)
        cg.translateBy(x:x.rounded(),y:y.rounded())
        cg.scaleBy(x:1,y:-1)
        cg.textMatrix = .identity
        cg.textPosition = .zero
        CTLineDraw(line,cg)
        cg.restoreGState()
        cg.textMatrix=saved
        cg.textPosition=point
    }

    static func label(_ string:String,in rect:CGRect,font:NSFont,color:NSColor,align:NSTextAlignment) {
        guard !rect.isEmpty,var text=line(string,font,color) else {return}
        if width(text)>rect.width,let dots=line("…",font,color),
           let short=CTLineCreateTruncatedLine(text,Double(rect.width),.end,dots) {text=short}
        draw(text,in:rect,align:align)
    }

    // Use exactly the same line breaks to measure and paint expanded entries.
    @discardableResult
    static func paragraph(_ string:String, in rect:CGRect,font:NSFont,color:NSColor,paint:Bool=true) -> CGFloat {
        guard rect.width>0,let text=attributed(string,font:font,color:color) else {return 0}
        let typesetter=CTTypesetterCreateWithAttributedString(text)
        let length=CFAttributedStringGetLength(text)
        let step=ceil(font.pointSize*1.55)
        var index=0,y:CGFloat=0
        while index<length && y+step<=rect.height {
            let count=CTTypesetterSuggestLineBreak(typesetter,index,Double(rect.width))
            guard count>0 else {break}
            if paint {
                let finalLine=y+2*step>rect.height && index+count<length
                let range=CFRange(location:index,length:finalLine ? length-index:count)
                var textLine=CTTypesetterCreateLine(typesetter,range)
                if finalLine,let dots=line("…",font,color),
                   let last=CTLineCreateTruncatedLine(textLine,Double(rect.width),.end,dots) {
                    textLine=last
                }
                draw(textLine,in:CGRect(x:rect.minX,y:rect.minY+y,width:rect.width,height:step),align:.left)
            }
            index+=count
            y+=step
        }
        return y
    }
}
