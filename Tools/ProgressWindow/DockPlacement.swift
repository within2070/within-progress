import AppKit

// Along the bottom the long axis is X; on the sides it's Y, from bottom to top.
// Coordinates are AppKit points on the actual screen, including negative origins.
struct DockBand:Equatable {
    enum Edge:String {case bottom,left,right}
    struct Landing:Equatable {
        let center:CGPoint
        let area:CGRect
        let diameter:CGFloat
        let location:String
    }
    let edge:Edge
    let frame,work:CGRect
    let depth:CGFloat
    var horizontal:Bool {edge == .bottom}
    var start:CGFloat {horizontal ? frame.minX:work.minY}
    var end:CGFloat {horizontal ? frame.maxX:work.maxY}

    init?(frame:CGRect,visible:CGRect,hiddenEdge:Edge?=nil,hiddenDepth:CGFloat=0) {
        guard frame.width>=120,frame.height>=120 else {return nil}
        let insets:[(Edge,CGFloat)]=[(.bottom,visible.minY-frame.minY),(.left,visible.minX-frame.minX),
                                    (.right,frame.maxX-visible.maxX)]
        guard let largest=insets.max(by:{$0.1<$1.1}) else {return nil}
        var safe=visible
        if largest.1>8 {edge=largest.0;depth=largest.1}
        else if let hiddenEdge,hiddenDepth>=24 {
            edge=hiddenEdge
            depth=min(hiddenDepth,min(frame.width,frame.height)/3)
            switch edge {
            case .bottom:safe.origin.y=frame.minY+depth;safe.size.height=visible.maxY-safe.minY
            case .left:safe.origin.x=frame.minX+depth;safe.size.width=visible.maxX-safe.minX
            case .right:safe.size.width=frame.maxX-depth-visible.minX
            }
        } else {return nil}
        self.frame=frame
        self.work=safe
    }

    func along(_ p:CGPoint)->CGFloat {horizontal ? p.x:p.y}
    func fraction(_ p:CGPoint)->CGFloat {max(0,min(1,(along(p)-start)/max(1,end-start)))}
    func distance(_ p:CGPoint)->CGFloat {
        switch edge {
        case .bottom:p.y-frame.minY
        case .left:p.x-frame.minX
        case .right:frame.maxX-p.x
        }
    }
    func captures(_ p:CGPoint,attached:Bool)->Bool {
        distance(p)<=depth+(attached ? 14:1)
    }
    func point(_ a:CGFloat,_ inset:CGFloat)->CGPoint {
        switch edge {
        case .bottom:CGPoint(x:a,y:frame.minY+inset)
        case .left:CGPoint(x:frame.minX+inset,y:a)
        case .right:CGPoint(x:frame.maxX-inset,y:a)
        }
    }

    // The system Dock can report a full-display window. Test the actual
    // interactive footprint rather than treating all of that window as icons.
    func occupied(hit:(CGPoint)->Bool)->ClosedRange<CGFloat>? {
        let increment=max(8,min(24,depth/3))
        var low=CGFloat.infinity, high = -CGFloat.infinity
        for fraction in [0.32,0.62] as [CGFloat] {
            let offset=depth*fraction
            func limit(from first:CGFloat,step:CGFloat)->CGFloat? {
                var current=first
                while current>=start && current<=end {
                    if hit(point(current,offset)) {
                        var inside=current, outside=current-step
                        while abs(inside-outside)>0.5 {
                            let middle=(inside+outside)/2
                            if hit(point(middle,offset)) {inside=middle}
                            else {outside=middle}
                        }
                        return outside
                    }
                    current+=step
                }
                return nil
            }
            guard let first=limit(from:start+1,step:increment),let last=limit(from:end-1,step:-increment),
                  last-first>=min(60,depth) else {return nil}
            low=min(low,first)
            high=max(high,last)
        }
        return max(start,floor(low))...min(end,ceil(high))
    }

    func landing(fraction:CGFloat,diameter:CGFloat,occupied:ClosedRange<CGFloat>?)->Landing {
        let coordinate=start+min(1,max(0,fraction))*(end-start)
        if let occupied {
            let left=occupied.lowerBound, right=occupied.upperBound
            let nearer=coordinate < (left+right)/2
            for before in [nearer,!nearer] {
                let lo=before ? start+8:right+11
                let hi=before ? left-11:end-8
                // A side corridor bounds the entire transparent window, not just the hub.
                // Hovering and opening the fan cannot capture clicks over Dock icons.
                let d=floor(min(diameter,86,max(64,depth-8),hi-lo-6))
                guard d>=60 else {continue}
                let area:CGRect
                if horizontal {
                    area=CGRect(x:lo,y:frame.minY+1,width:hi-lo,height:work.maxY-frame.minY-9)
                } else {
                    area=CGRect(x:frame.minX+1,y:lo,width:frame.width-2,height:hi-lo)
                }
                let a=before ? hi-3-d/2:lo+3+d/2
                return Landing(center:point(a,max(depth/2,4+d/2)),area:area,diameter:d,
                               location:before ? "start":"end")
            }
        }
        // Unknown or crowded Dock: stay immediately on the desktop side.
        let area=Placement.usable(work)
        let origin=point(coordinate,depth+11+diameter/2)
        return Landing(center:origin,area:area,diameter:diameter,location:"inward")
    }
}

@MainActor
enum DockGeometry {
    static func band(on screen:NSScreen)->DockBand? {
        if let visible=DockBand(frame:screen.frame,visible:screen.visibleFrame) {return visible}
        let prefs=UserDefaults.standard.persistentDomain(forName:"com.apple.dock")
        guard prefs?["autohide"] as? Bool==true else {return nil}
        let edge=DockBand.Edge(rawValue:prefs?["orientation"] as? String ?? "bottom") ?? .bottom
        let size=(prefs?["tilesize"] as? NSNumber)?.doubleValue ?? 64
        return DockBand(frame:screen.frame,visible:screen.visibleFrame,hiddenEdge:edge,hiddenDepth:size+22)
    }

    static func footprint(_ band:DockBand)->ClosedRange<CGFloat>? {
        let owners=Set(NSRunningApplication.runningApplications(withBundleIdentifier:"com.apple.dock")
            .map {Int($0.processIdentifier)})
        guard !owners.isEmpty,
              let entries=CGWindowListCopyWindowInfo(.optionOnScreenOnly,kCGNullWindowID) as? [[String:Any]] else {return nil}
        let ids=Set(entries.compactMap { entry -> Int? in
            guard let pid=entry[kCGWindowOwnerPID as String] as? Int,owners.contains(pid),
                  entry[kCGWindowLayer as String] as? Int==Int(CGWindowLevelForKey(.dockWindow)) else {return nil}
            return entry[kCGWindowNumber as String] as? Int
        })
        guard !ids.isEmpty else {return nil}
        return band.occupied {ids.contains(NSWindow.windowNumber(at:$0,belowWindowWithWindowNumber:0))}
    }
}
