import AppKit

// Off-screen only. --live reads the system Dock footprint but never moves
// the cursor or changes any desktop, Dock, or user preference.
@main @MainActor struct DockTests {
    static func main() {
        _=NSApplication.shared.setActivationPolicy(.prohibited)
        let frame=CGRect(x:0,y:0,width:1920,height:1080)
        let work=CGRect(x:0,y:85,width:1920,height:970)
        let bottom=DockBand(frame:frame,visible:work)!
        precondition(bottom.edge == .bottom && bottom.depth==85)
        precondition(bottom.captures(CGPoint(x:1400,y:80),attached:false))
        precondition(!bottom.captures(CGPoint(x:1400,y:90),attached:false))
        precondition(bottom.captures(CGPoint(x:1400,y:90),attached:true))
        precondition(!bottom.captures(CGPoint(x:1400,y:120),attached:true))
        precondition(DockBand(frame:frame,visible:frame)==nil)
        let hidden=DockBand(frame:frame,visible:frame,hiddenEdge:.bottom,hiddenDepth:86)!
        precondition(hidden.occupied(hit:{_ in false})==nil)
        let safe=hidden.landing(fraction:0.25,diameter:124,occupied:nil)
        precondition(safe.location=="inward" && safe.area.minY>86)
        let measured=bottom.occupied {p in (280...1640).contains(p.x)}
        precondition(measured!.lowerBound<=280 && measured!.upperBound>=1640 && measured!.lowerBound>=278)
        let screens=[frame,CGRect(x:-1680,y:-410,width:1680,height:980),
                     CGRect(x:1920,y:750,width:1024,height:706)]
        var cases=0
        for screen in screens {
            for edge in [DockBand.Edge.bottom,.left,.right] {
                for depth:CGFloat in [40,64,85,112,168] {
                    var visible=screen
                    visible.size.height-=25
                    switch edge {
                    case .bottom:visible.origin.y+=depth;visible.size.height-=depth
                    case .left:visible.origin.x+=depth;visible.size.width-=depth
                    case .right:visible.size.width-=depth
                    }
                    let band=DockBand(frame:screen,visible:visible)!
                    precondition(band.edge==edge && band.depth==depth)
                    for (a,b) in [(0.0,0.0),(0.02,0.02),(0.15,0.15),(0.05,0.30),(0.29,0.03),(0.32,0.35)] {
                        let lo=band.start+(band.end-band.start)*a
                        let hi=band.end-(band.end-band.start)*b
                        let range=lo...hi
                        let footprint=band.occupied {range.contains(band.along($0))}!
                        precondition(footprint.lowerBound<=lo && footprint.upperBound>=hi)
                        for f:CGFloat in [0.05,0.49,0.51,0.95] {
                            let target=band.landing(fraction:f,diameter:124,occupied:footprint)
                            for total in [0,1,8,21,120,401] {
                                let plan=OrbitLayout(center:target.center,diameter:target.diameter,count:total,in:target.area)
                                let r=plan.frame
                                precondition(screen.contains(r) && plan.steps.count==total)
                                switch target.location {
                                case "start":precondition((band.horizontal ? r.maxX:r.maxY)<=lo-10)
                                case "end":precondition((band.horizontal ? r.minX:r.minY)>=hi+10)
                                default:precondition(visible.contains(r))
                                }
                                precondition(plan.steps.allSatisfy {r.contains($0)})
                                precondition(visible.contains(Placement.details(near:plan.hub,in:Placement.usable(visible))))
                                cases+=1
                            }
                        }
                    }
                }
            }
        }
        print("PASS ·",cases,"dock placements, no overlap including hover bounds, side docks, negative origins, narrow and hidden Dock")
        let name="within.progress.dock."+UUID().uuidString
        let prefs=UserDefaults(suiteName:name)!
        defer {prefs.removePersistentDomain(forName:name)}
        let orbit=OrbitWindow(defaults:prefs)
        orbit.update(.sample,locked:false)
        var reads=0
        func drag(_ x:CGFloat,_ y:CGFloat,finish:Bool=true,icons:ClosedRange<CGFloat>?=280...1640) {
            let p=CGPoint(x:x,y:y)
            orbit.move(to:p,pointer:p,work:work,band:bottom,finished:finish) {_ in
                reads+=1
                return icons
            }
        }
        drag(30,40,finish:false)
        precondition(orbit.dockPosition=="start" && orbit.panel.frame.maxX<280)
        drag(1890,40,finish:false)
        precondition(orbit.dockPosition=="end" && orbit.panel.frame.minX>1640)
        precondition(reads==1)
        drag(1890,40)
        precondition(reads==2 && orbit.view.geometry?.hub.width==77)
        precondition((prefs.dictionary(forKey:"orbitAnchor")?["dockFraction"] as? Double ?? 0)>0.9)
        drag(1890,40,icons:88...1832)
        precondition(orbit.dockPosition=="end" && orbit.view.geometry!.hub.width==63)
        precondition(orbit.panel.frame.minX>=1843 && orbit.panel.frame.maxX<=1912)
        drag(1890,40,icons:15...1900)
        precondition(orbit.dockPosition=="inward" && work.contains(orbit.panel.frame))
        drag(1890,40,icons:nil)
        precondition(orbit.dockPosition=="inward" && work.contains(orbit.panel.frame))
        drag(600,300)
        precondition(!orbit.docked && orbit.view.geometry!.hub.width==124)
        precondition(prefs.dictionary(forKey:"orbitAnchor")?["dockFraction"]==nil)
        precondition(!orbit.panel.isVisible && orbit.panel.level.rawValue<Int(CGWindowLevelForKey(.dockWindow)))
        print("PASS · drag to either end, cached drag metrics, remeasure on drop, fallback, undock and size restoration")

        if CommandLine.arguments.contains("--live") {
            var tested=false
            for screen in NSScreen.screens {
                guard let band=DockGeometry.band(on:screen),let occupied=DockGeometry.footprint(band) else {continue}
                for f:CGFloat in [0.1,0.9] {
                    let target=band.landing(fraction:f,diameter:124,occupied:occupied)
                    let p=band.point(band.start+(band.end-band.start)*f,band.depth/2)
                    orbit.move(to:p,pointer:p,work:screen.visibleFrame,band:band,finished:true,measure:DockGeometry.footprint)
                    let rest=orbit.panel.frame
                    orbit.refreshDock(expanded:true)
                    precondition(orbit.expanded && orbit.panel.frame.contains(rest) && target.area.contains(orbit.panel.frame))
                    print("LIVE",band.edge,occupied,target.location,rest,orbit.panel.frame)
                    orbit.fold()
                    let restored=OrbitWindow(defaults:prefs)
                    restored.place()
                    precondition(restored.panel.frame==rest && restored.docked && !restored.panel.isVisible)
                    tested=true
                }
            }
            precondition(tested,"No visible Dock")
            print("PASS · real Dock geometry and rediscovery from isolated preferences")
        }
    }
}
