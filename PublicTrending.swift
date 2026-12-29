import AppKit
import WebKit

/// Nonpersistent, anonymous reader of ordinary public GIF pages.
/// No account, API key, cookies or private screen-derived query.
@MainActor final class PublicTrendingPage:NSObject,WKNavigationDelegate {
    private let web:WKWebView
    override init(){
        let config=WKWebViewConfiguration()
        config.websiteDataStore = .nonPersistent()
        config.preferences.javaScriptCanOpenWindowsAutomatically=false
        web=WKWebView(frame:CGRect(x:0,y:0,width:1200,height:850),configuration:config)
        super.init()
        web.navigationDelegate=self
    }
    func webView(_ webView:WKWebView,decidePolicyFor navigationAction:WKNavigationAction,decisionHandler:@escaping (WKNavigationActionPolicy)->Void){
        if navigationAction.targetFrame?.isMainFrame != false,let u=navigationAction.request.url {
            decisionHandler(MemeProvider.safePublicPage(u) ? .allow:.cancel)
        }else{decisionHandler(.cancel)}
    }
    static func id(link:String)->String? {
        guard let url=URL(string:link),url.scheme=="https",url.host=="giphy.com",url.user==nil,url.password==nil,url.port==nil,
              url.path.hasPrefix("/gifs/"),let id=url.lastPathComponent.split(separator:"-").last.map(String.init),
              id.range(of:"^[A-Za-z0-9]{4,80}$",options:.regularExpression) != nil else{return nil}
        return id
    }
    static func ranked(_ rows:[[String]],limit:Int=100)->[(URL,String)] {
        var seen=Set<String>(),out:[(URL,String)]=[]
        for row in rows where row.count>=2 {
            guard let id=id(link:row[0]),seen.insert(id).inserted,
                  let url=MemeProvider.safeGIFURL("https://media.giphy.com/media/"+id+"/200.gif") else{continue}
            // The public link slug and labels are evidence for relevance. They
            // are not requests: only the validated media ID is downloaded.
            let slug=URL(string:row[0])?.lastPathComponent.split(separator:"-").dropLast().joined(separator:" ") ?? ""
            let metadata=(row[1]+" "+slug).trimmingCharacters(in:.whitespacesAndNewlines)
            guard MemeProvider.safeGIFCaption(metadata) else{continue}
            out.append((url,String(metadata.prefix(240))))
            if out.count==max(1,min(100,limit)){break}
        }
        return out
    }
    func load(url:URL=URL(string:"https://giphy.com/trending-gifs")!,targetCount:Int=100,polls:Int=16) async -> [(URL,String)] {
        guard MemeProvider.safePublicPage(url) else{return []}
        let count=max(1,min(100,targetCount))
        web.load(URLRequest(url:url,cachePolicy:.reloadIgnoringLocalCacheData,timeoutInterval:12))
        defer {web.stopLoading();web.navigationDelegate=nil}
        var rows:[[String]]=[]
        for _ in 0..<max(1,min(16,polls)) {
            if Task.isCancelled{return []}
            try? await Task.sleep(for:.milliseconds(850))
            guard !Task.isCancelled else{return []}
            let js="""
            Array.from(document.querySelectorAll('img.giphy-gif-img, a[href*="/gifs/"] img')).map(x=>{
                const a=x.closest('a'); return [a?.href||'', [x.alt, x.getAttribute('aria-label'), a?.getAttribute('aria-label'), a?.title].filter(Boolean).join(' ')]
            })
            """
            if let values=(try? await web.evaluateJavaScript(js)) as? [[String]] {
                if Self.ranked(values,limit:count).count>=Self.ranked(rows,limit:count).count {rows=values}
                else {rows+=values}
                let ranked=Self.ranked(rows,limit:count)
                if ranked.count>=count{return ranked}
                _=try? await web.evaluateJavaScript("window.scrollTo(0,document.documentElement.scrollHeight);document.querySelectorAll('main,section,div').forEach(e=>{if(e.scrollHeight>e.clientHeight+100&&getComputedStyle(e).overflowY==='auto') e.scrollTop=e.scrollHeight});")
            }
        }
        return Self.ranked(rows,limit:count)
    }
}
