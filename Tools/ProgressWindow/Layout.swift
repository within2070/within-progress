import Foundation
import CoreGraphics

// The three pre-0.5.6 presets are read only for preference migration.
enum StripSize: Int, CaseIterable {
    case compact, regular, large
    var dimensions: StripDimensions {
        switch self {
        case .compact: StripDimensions(length:368,height:36,diameter:14)!
        case .regular: .standard
        case .large: StripDimensions(length:554,height:46,diameter:16)!
        }
    }
    var size: CGSize { dimensions.size }
}

struct StripDimensions: Equatable, Sendable {
    static let lengths = 280...1920
    static let heights = 32...120
    static let diameters = 10...48
    static let verticalMargin = 8
    static let standard = StripDimensions(length:468,height:40,diameter:15)!
    static let key = "stripDimensions"
    let length, height, diameter: Int
    var size: CGSize { CGSize(width:length,height:height) }

    init?(length:Int, height:Int, diameter:Int) {
        guard Self.lengths.contains(length), Self.heights.contains(height),
              Self.diameters.contains(diameter), diameter+Self.verticalMargin<=height else {return nil}
        self.length=length
        self.height=height
        self.diameter=diameter
    }

    static func load(_ prefs:UserDefaults) -> Self {
        if let values=prefs.dictionary(forKey:key) as? [String:Int],
           let l=values["length"],let h=values["height"],let d=values["diameter"],
           let value=Self(length:l,height:h,diameter:d) {return value}
        if let id=prefs.object(forKey:"stripSize") as? Int, let old=StripSize(rawValue:id) {
            return old.dimensions
        }
        return .standard
    }

    func save(_ prefs:UserDefaults) {
        prefs.set(["length":length,"height":height,"diameter":diameter],forKey:Self.key)
    }
}

enum Placement {
    static let gap: CGFloat = 5
    static func usable(_ frame: CGRect) -> CGRect {
        frame.insetBy(dx: 8, dy: 8)
    }
    static func clamp(_ rect: CGRect, into frame: CGRect) -> CGRect {
        let w = min(rect.width, frame.width), h = min(rect.height, frame.height)
        let x = max(frame.minX, min(rect.minX, frame.maxX - w))
        let y = max(frame.minY, min(rect.minY, frame.maxY - h))
        return CGRect(x:x.rounded(), y:y.rounded(), width:w, height:h)
    }
    // Oversized strips can slide between their two ends. Never squeeze their
    // content into a screen or clamp their width like a checklist.
    static func strip(_ rect:CGRect,in area:CGRect)->CGRect {
        let left=area.minX, right=area.maxX-rect.width
        let x=max(min(left,right),min(max(left,right),rect.minX))
        let y=max(area.minY,min(rect.minY,area.maxY-rect.height))
        return CGRect(x:x.rounded(),y:y.rounded(),width:rect.width,height:rect.height)
    }
    static func initial(_ size: CGSize, in area: CGRect) -> CGRect {
        strip(CGRect(x:area.midX-size.width/2, y:area.maxY-size.height-12,
                     width:size.width, height:size.height), in:area)
    }
    static func details(near bar: CGRect, in area: CGRect) -> CGRect {
        let w = min(area.width, max(446, bar.width))
        let below = max(0, bar.minY - area.minY - gap)
        let above = max(0, area.maxY - bar.maxY - gap)
        let openBelow = below >= 454 || below >= above
        let h = min(496, openBelow ? below : above)
        let y = openBelow ? bar.minY - gap - h : bar.maxY + gap
        return clamp(CGRect(x:bar.midX-w/2, y:y, width:w,height:h), into:area)
    }
}

// A marker has the same pitch at every count. The window grows around
// the whole row. Its screen never participates in marker sizing.
struct GoalGrid {
    private let area:CGRect
    private let gap,blockGap:CGFloat
    let count:Int
    let diameter:CGFloat
    private var stride:CGFloat {diameter+gap}
    var rows:Int {count==0 ? 0:1}
    var width:CGFloat {
        count==0 ? 0:CGFloat(count)*stride-gap+CGFloat((count-1)/5)*blockGap
    }
    init(in bounds:CGRect, count:Int, diameter:CGFloat, grouped:Bool) {
        area=bounds
        self.count=max(0,count)
        self.diameter=diameter
        gap=grouped ? 5:4
        blockGap=grouped ? 0:3
    }
    private func cell(_ index:Int)->CGRect {
        let x=area.midX-width/2+CGFloat(index)*stride+CGFloat(index/5)*blockGap
        return CGRect(x:x,y:area.midY-diameter/2,width:diameter,height:diameter)
    }
    func cells()->[(index:Int,rect:CGRect)] {
        (0..<count).map {($0,cell($0))}
    }
    func item(at point:CGPoint)->Int? {
        guard count>0,area.contains(point) else {return nil}
        let offset=point.x-area.midX+width/2+0.8
        guard offset>=0 else {return nil}
        let block=Int(offset/(5*stride+blockGap))
        let column=Int((offset-CGFloat(block)*(5*stride+blockGap))/stride)
        let index=block*5+column
        guard column<5,index<count,cell(index).insetBy(dx:-0.8,dy:-0.8).contains(point) else {return nil}
        return index
    }
}

struct StripLayout {
    let grip, label, body, menu, numeric: CGRect
    let grid:GoalGrid
    private let fixedWidth:CGFloat

    // Use the same metrics for measurement, painting and hit-testing. No width
    // breakpoints here: a change in the number of circles cannot change the font.
    init(_ size:CGSize, projectWidth:CGFloat=75, total:Int=0, grouped:Bool=false,
         diameter:CGFloat=CGFloat(StripDimensions.standard.diameter),numberWidth:CGFloat=52) {
        let h=size.height, w=size.width
        let gripWidth:CGFloat=24, menuWidth:CGFloat=32
        let titleWidth=min(158,ceil(projectWidth))
        grip=CGRect(x:0,y:0,width:gripWidth,height:h)
        label=CGRect(x:gripWidth,y:0,width:titleWidth,height:h)
        menu=CGRect(x:w-menuWidth,y:0,width:menuWidth,height:h)
        body=CGRect(x:label.maxX+7,y:0,width:w-label.maxX-7-menuWidth,height:h)
        numeric=CGRect(x:body.maxX-numberWidth,y:0,width:numberWidth,height:h)
        fixedWidth=gripWidth+titleWidth+14+numberWidth+menuWidth
        let area=CGRect(x:body.minX,y:0,width:max(0,w-fixedWidth),height:h)
        grid=GoalGrid(in:area,count:total,diameter:diameter,grouped:grouped)
    }
    var fittedSize:CGSize {CGSize(width:fixedWidth+grid.width,height:menu.height)}
}

struct RevealState {
    private(set) var visible=false
    private(set) var locked=false
    private(set) var inside=false
    private(set) var suppressed=false
    var mayOpen:Bool { inside && !visible && !suppressed }
    var mayClose:Bool { !inside && visible && !locked }
    mutating func enter() { inside=true }
    mutating func exit() { inside=false; suppressed=false }
    mutating func reveal(locked:Bool) { visible=true; self.locked=locked; suppressed=false }
    mutating func close() { visible=false; locked=false; suppressed=inside }
    mutating func reset() { self = RevealState() }
}

struct Visibility {
    var crossApp=false
    var clientRunning=false
    var clientFrontmost=false
    private(set) var hiddenByUser=false
    private var raised=false
    var show:Bool { clientRunning && !hiddenByUser && (crossApp || raised || clientFrontmost) }
    // Explicit opening works from Finder without changing the user's scope.
    mutating func restore() { hiddenByUser=false;raised=true }
    mutating func hide() { hiddenByUser=true;raised=false }
    mutating func changedApplication() { raised=false }
    mutating func setScope(all:Bool) {
        crossApp=all;hiddenByUser=false;raised=false
    }
}
