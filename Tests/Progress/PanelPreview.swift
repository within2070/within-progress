import AppKit
import WebKit

// Snapshot the bundled, offline MCP panel. Only a synthetic host response is supplied.
@main @MainActor final class PanelPreview:NSObject, WKNavigationDelegate {
    static let renderer=PanelPreview()
    let config:WKWebViewConfiguration = {
        let c=WKWebViewConfiguration()
        c.websiteDataStore=WKWebsiteDataStore.nonPersistent()
        return c
    }()
    var page:WKWebView!
    var root=URL(fileURLWithPath:"")
    var dark=false
    var source=""
    static func main()throws{
        _=NSApplication.shared.setActivationPolicy(.prohibited)
        let r=renderer
        r.root=URL(fileURLWithPath:CommandLine.arguments[1],isDirectory:true)
        let html=try String(contentsOf:r.root.appendingPathComponent("plugins/within-progress/view.html"),encoding:.utf8)
        let raw=try String(contentsOfFile:CommandLine.arguments[2],encoding:.utf8)
        let data=try JSONDecoder().decode(ProgressNote.self,from:Data(raw.utf8))
        precondition(data.valid && data.total==8 && data.done==5 && !raw.contains("<"))
        let response="<script>window.openai={toolResponseMetadata:{withinProgress:\(raw)}};</script>"
        r.source=html.replacingOccurrences(of:"</head>",with:response+"</head>")
        r.page=WKWebView(frame:CGRect(x:0,y:0,width:572,height:215),configuration:r.config)
        r.page.navigationDelegate=r
        r.generate()
        DispatchQueue.main.asyncAfter(deadline:.now()+24){exit(1)}
        RunLoop.main.run()
    }
    func generate(){
        page.appearance=NSAppearance(named:dark ? .darkAqua:.aqua)
        page.loadHTMLString(source,baseURL:nil)
    }
    func webView(_ webView:WKWebView,didFinish navigation:WKNavigation!){
        let metrics="({height:document.getElementById('progress').offsetHeight,percentage:document.getElementById('pct').textContent,visible:!document.getElementById('floatRow').hidden})"
        webView.evaluateJavaScript(metrics){result,error in
            guard let data=result as? [String:Any],let height=data["height"] as? Int,
                data["percentage"] as? String=="62.5%", data["visible"] as? Bool==true else{print(String(describing:result));exit(2)}
            let options=WKSnapshotConfiguration()
            options.rect=CGRect(x:0,y:0,width:572,height:height)
            options.snapshotWidth=1144
            webView.takeSnapshot(with:options){ image, _ in
                guard let bytes=image?.tiffRepresentation,
                      let png=NSBitmapImageRep(data:bytes)?.representation(using:.png,properties:[:]) else {exit(3)}
                let name=self.dark ? "panel-dark.png":"panel-light.png"
                do{try png.write(to:self.root.appendingPathComponent("docs/"+name))}
                catch{print(error);exit(4)}
                if self.dark{exit(0)}
                self.dark=true
                self.generate()
            }
        }
    }
}
