import AppKit
import Carbon.HIToolbox
import CoreGraphics
import ImageIO

// Fixed public template catalog. Neither the user's screen text nor the
// generated caption is sent to the image service.
struct MemeTemplate: Decodable {
    let id:String
    let name:String
    let url:String
}
struct MemeResponse: Decodable {
    let success:Bool
    struct Payload:Decodable {let memes:[MemeTemplate]}
    let data:Payload
}
struct MemeAsset {
    let image:NSImage
    let name:String
    let sourceURL:URL
    var animatedData:Data?=nil
    var matchSummary:String=""
    var searchTerms:[String]=[]
    var isAnimated:Bool {animatedData != nil}
    var sourceName:String {sourceURL.host?.hasSuffix(".giphy.com")==true ? "GIPHY" : "Imgflip"}
}
final class NoRedirect: NSObject, URLSessionTaskDelegate {
    func urlSession(_ session:URLSession,task:URLSessionTask,willPerformHTTPRedirection response:HTTPURLResponse,newRequest request:URLRequest,completionHandler:@escaping (URLRequest?)->Void) { completionHandler(nil) }
}
@MainActor final class MemeProvider {
    enum Failure:Error {case invalid,tooLarge,notAvailable}
    static let allowed:Set<String>=["55311130","89370399","87743020","181913649","112126428","222403160","217743513","252600902","322841258","131940431","155067746","27813981","188390779","129242436","61579","8072285","180190441","101716","97984","1035805","226297822","135256802","124822590","131087935","224015000","91538330","4087833","80707627","161865971","309868304","124055727","102156234","505705955","177682295","427308417","100777631","101470","79132341","67452763","28251713","3218037","247375501","178591752","93895088","370867422","284929871","77045868","533936279","148909805","84341851","354700819","206151308","163573","187102311","61585","316466202","119215120","166969924","259237855","129315248","99683372","110133729","114585149","61556","133946291","145139900","162372564","101956210","72525473","61520","5496396","119139145","91998305","142009471","309668311","16464531","123999232","14371066","29617627","170049790"]
    // CDN URLs from the public catalog; fallback if the catalog is temporarily unavailable.
    static let fixed:[MemeTemplate]=[
        .init(id:"181913649",name:"Drake Hotline Bling",url:"https://i.imgflip.com/30b1gx.jpg"),
        .init(id:"87743020",name:"Two Buttons",url:"https://i.imgflip.com/1g8my4.jpg"),
        .init(id:"112126428",name:"Distracted Boyfriend",url:"https://i.imgflip.com/1ur9b0.jpg"),
        .init(id:"217743513",name:"UNO Draw 25 Cards",url:"https://i.imgflip.com/3lmzyx.jpg"),
        .init(id:"252600902",name:"Always Has Been",url:"https://i.imgflip.com/46e43q.png"),
        .init(id:"322841258",name:"Anakin Padme 4 Panel",url:"https://i.imgflip.com/5c7lwq.png"),
        .init(id:"131940431",name:"Gru's Plan",url:"https://i.imgflip.com/26jxvz.jpg"),
        .init(id:"188390779",name:"Woman Yelling At Cat",url:"https://i.imgflip.com/345v97.jpg"),
        .init(id:"247375501",name:"Buff Doge vs. Cheems",url:"https://i.imgflip.com/43a45p.png")
    ]
    private let session:URLSession
    private var catalog:[MemeTemplate]=[]
    private var recentIDs:[String]=[]
    private var recentGIFs:[String]=[]
    private var recentTrendingGIFs:[String]=Array((UserDefaults.standard.stringArray(forKey:"recentTrendingGIFs") ?? []).suffix(90))
    private var rankedTrending:[(URL,String)]=[]
    private var rankedTrendingAt:Double=0
    private(set) var trendingCount=0
    init() {
        let c=URLSessionConfiguration.ephemeral
        c.timeoutIntervalForRequest=12;c.timeoutIntervalForResource=18
        c.requestCachePolicy = .reloadIgnoringLocalCacheData
        c.urlCache=nil;c.httpCookieStorage=nil;c.httpShouldSetCookies=false
        c.urlCredentialStorage=nil
        session=URLSession(configuration:c,delegate:NoRedirect(),delegateQueue:nil)
    }
    static func safeImageURL(_ raw:String)->URL? {
        guard let u=URL(string:raw),u.scheme=="https",u.host=="i.imgflip.com",
              u.port==nil,u.user==nil,u.password==nil,u.query==nil,u.fragment==nil,
              u.path.range(of:#"^/[A-Za-z0-9_-]+\.(jpg|jpeg|png|webp|gif)$"#,options:.regularExpression) != nil else{return nil}
        return u
    }
    private func download(_ url:URL,limit:Int,types:Set<String>) async throws -> Data {
        var req=URLRequest(url:url)
        req.setValue("YetAnotherGoose/0.10",forHTTPHeaderField:"User-Agent")
        let (bytes,response)=try await session.bytes(for:req)
        guard let http=response as? HTTPURLResponse,http.statusCode==200,
              http.url?.host==url.host,types.contains(http.mimeType ?? "") else{throw Failure.invalid}
        if http.expectedContentLength>Int64(limit){throw Failure.tooLarge}
        var data=Data();data.reserveCapacity(min(65_536,limit))
        for try await byte in bytes {
            if Task.isCancelled {throw CancellationError()}
            guard data.count<limit else{throw Failure.tooLarge}
            data.append(byte)
        }
        return data
    }
    static func safeGIFURL(_ raw:String)->URL? {
        guard let u=URL(string:raw),u.scheme=="https",let host=u.host,
              host.range(of:#"^media[0-9]*\.giphy\.com$"#,options:.regularExpression) != nil,
              u.user==nil,u.password==nil,u.port==nil,u.query==nil,u.fragment==nil,
              u.path.range(of:#"^/media/(?:v1\.[A-Za-z0-9_-]+/)?[A-Za-z0-9]+/(?:200|giphy)\.gif$"#,options:.regularExpression) != nil else{return nil}
        return u
    }
    static func gifTopicWords(_ category:String)->[String] {
        if let subject=GooseBrain.subject(category){return subject.mediaAliases}
        switch category {
        case "food ordering":return ["food","pizza","eat","burger","hungry","hunger","cooking","chef","snack","restaurant","dinner","chew"]
        case "software development and tasks":return ["code","coding","programmer","computer","keyboard","work","developer","typing","laptop","debug","programming","bug","error"]
        case "online shopping":return ["shopping","shop","buy","money","cart","package","sale","checkout"]
        case "video or gaming":return ["gaming","game","gamer","controller","play","video","victory","esports","watching"]
        case "planning or meeting":return ["meeting","office","work","calendar","typing","conference","boss","planning","schedule"]
        case "writing or reading":return ["book","reading","writing","study","studying","document","reader","typing"]
        case "communication":return ["chat","typing","email","message","texting","messaging","phone"]
        case "creative work":return ["drawing","art","design","artist","photo","camera","music","editing"]
        case "computer files and settings":return ["computer","keyboard","mouse","desktop","typing","loading","waiting","files"]
        default:return []
        }
    }
    static let aliases:[String:[String]]=[
        "food":["food","eating","eat","meal","dinner","snack","restaurant"],
        "pizza":["pizza","pizzeria","slice"],"burger":["burger","hamburger"],
        "delivery":["delivery","courier","package","takeout"],"cooking":["cooking","cook","chef","recipe"],
        "coding":["coding","code","programming","programmer","developer","software"],
        "debugging":["debug","debugging","bug","error","broken","computer"],
        "testing":["testing","test","tests","qa"],"keyboard":["keyboard","typing","computer","laptop"],
        "work":["work","working","office","computer","desk"],
        "shopping":["shopping","shop","store","buy","cart"],"checkout":["checkout","cart","payment","shopping"],
        "comparison":["comparison","compare","choose","choice","decision","thinking"],
        "gaming":["gaming","game","gamer","controller","playing","esports"],"video":["video","movie","watching","tv","cinema"],
        "meeting":["meeting","conference","office","zoom"],"calendar":["calendar","schedule","date"],"planning":["planning","plan","thinking","organizing"],
        "writing":["writing","writer","typing","notebook"],"reading":["reading","book","reader","article"],"studying":["study","studying","student","learning"],
        "typing":["typing","keyboard","computer","texting"],"email":["email","mail","message","inbox"],
        "design":["design","drawing","painting","artist","art"],"photo":["photo","camera","photography"],"music":["music","singing","song","listening","dance"],
        "computer":["computer","laptop","desktop","keyboard"],"browser":["browser","internet","computer"],"desktop":["desktop","computer","desk"],
        "goose":["goose","geese","honking","honk"],"bird":["bird","goose","duck","geese"],"mischief":["mischief","mischievous","prank","sneaky"],
        "confused":["confused","confusion","what","huh","puzzled"],"frustrated":["frustrated","annoyed","angry","upset"],
        "thinking":["thinking","think","hmm","thinking hard","ponders"],"surprised":["surprised","surprise","shocked","wow","omg"],
        "excited":["excited","excitement","happy","yay"],"laughing":["laughing","laugh","lol","laughter","haha","funny"],
        "waiting":["waiting","wait","loading","bored","patience"],"celebration":["celebration","celebrate","celebrating","victory","win","success","party"],
        "facepalm":["facepalm","face palm","frustrated","oops"],"side eye":["side eye","sideeye","judging","skeptical"],
        "shrug":["shrug","shrugging","idk"],"disbelief":["disbelief","unbelievable","seriously","skeptical"],
        "sleepy":["sleepy","sleep","tired","nap","yawn"],"smug":["smug","smirk","proud","confident"],
        "nope":["nope","no","refuse"],"yes":["yes","agree","approval","thumbs up"],
        "hungry":["hungry","hunger","eating","eat","food"]
    ]
    static func metadataMatches(_ term:String,name:String)->Bool {
        if let subject=GooseBrain.subjectForTag(term) {
            return subject.mediaAliases.contains{GooseBrain.subjectMatches($0,in:name)}
        }
        return (aliases[term] ?? [term]).contains(where:{GooseBrain.matchesAlias($0,in:name)})
    }
    static func safeGIFCaption(_ value:String)->Bool {
        let lower=value.lowercased().trimmingCharacters(in:.whitespacesAndNewlines)
        guard !lower.isEmpty else{return false}
        return !["sex","nude","violent","blood","kill","gun","nsfw","explicit","hate","gore","porn"].contains(where:{GooseBrain.matchesAlias($0,in:lower)})
    }
    static func decodedLabel(_ raw:String)->String {
        raw.replacingOccurrences(of:"&amp;",with:"&").replacingOccurrences(of:"&quot;",with:"\"").replacingOccurrences(of:"&#39;",with:"'").replacingOccurrences(of:"&lt;",with:"<").replacingOccurrences(of:"&gt;",with:">")
    }
    // Public pages often have transient CDN tracking queries. Never follow or
    // transmit them: validate the canonical path and construct a clean URL.
    static func cleanPageMedia(_ raw:String)->URL? {
        guard var parts=URLComponents(string:decodedLabel(raw)),parts.scheme=="https",
              let host=parts.host,host.range(of:#"^media[0-9]*\.giphy\.com$"#,options:.regularExpression) != nil,
              parts.user==nil,parts.password==nil,parts.port==nil else{return nil}
        parts.query=nil;parts.fragment=nil
        guard let clean=parts.string else{return nil}
        return safeGIFURL(clean)
    }
    static func publicTrendingGIFs(_ html:String,category:String="general computer use")->[(URL,String)] {
        // Ordinary public HTML, not an API token or hidden endpoint.
        let tags=(try? NSRegularExpression(pattern:#"(?i)<img\b[^>]{1,3000}>"#))?.matches(in:html,range:NSRange(html.startIndex...,in:html)) ?? []
        var seen=Set<String>(),out:[(URL,String)]=[]
        for match in tags.prefix(350) {
            guard let range=Range(match.range,in:html) else{continue}
            let tag=String(html[range])
            func attr(_ name:String)->String? {
                let pattern="(?i)(?:^|\\s)"+NSRegularExpression.escapedPattern(for:name)+#"\s*=\s*(?:"([^"]*)"|'([^']*)')"#
                guard let re=try? NSRegularExpression(pattern:pattern),let m=re.firstMatch(in:tag,range:NSRange(tag.startIndex...,in:tag)) else{return nil}
                for index in [1,2] {
                    if let r=Range(m.range(at:index),in:tag){return decodedLabel(String(tag[r]))}
                }
                return nil
            }
            let media=[attr("data-src"),attr("src")].compactMap{$0}
            guard let url=media.compactMap({cleanPageMedia($0)}).first,
                  let alt=attr("alt") ?? attr("aria-label") ?? attr("title"),
                  safeGIFCaption(alt) else{continue}
            let id=gifID(url)
            if seen.insert(id).inserted {out.append((url,String(alt.prefix(240))))}
            if out.count>=100{break}
        }
        return out
    }
    static func gifFeed(category:String)->URL {
        if let subject=GooseBrain.subject(category){return publicSearchURL(terms:[subject.tag])!}
        let slug:String
        switch category {
        case "food ordering":slug="food"
        case "software development and tasks":slug="coding"
        case "online shopping":slug="shopping"
        case "video or gaming":slug="gaming"
        case "planning or meeting":slug="office"
        case "writing or reading":slug="reading"
        case "communication":slug="typing"
        case "creative work":slug="design"
        case "computer files and settings":slug="computer"
        default:return URL(string:"https://giphy.com/trending-gifs")!
        }
        return URL(string:"https://giphy.com/explore/"+slug)!
    }
    static func slug(_ term:String)->String {term.replacingOccurrences(of:" ",with:"-")}
    static func publicSearchURL(terms:[String])->URL? {
        let safe=Array(GooseBrain.allowedSearchTerms(terms).prefix(2))
        guard !safe.isEmpty else{return nil}
        return URL(string:"https://giphy.com/search/"+safe.map(slug).joined(separator:"-"))
    }
    static func safePublicPage(_ url:URL)->Bool {
        guard url.scheme=="https",url.host=="giphy.com",url.port==nil,url.user==nil,url.password==nil,url.query==nil,url.fragment==nil else{return false}
        let path=url.path.trimmingCharacters(in:CharacterSet(charactersIn:"/"))
        if path=="trending-gifs"{return true}
        if path.hasPrefix("explore/"){
            return ["food","coding","shopping","gaming","office","reading","typing","design","computer"].contains(String(path.dropFirst(8)))
        }
        guard path.hasPrefix("search/") else{return false}
        let value=String(path.dropFirst(7))
        let allowed=Set(GooseBrain.topicTerms.union(GooseBrain.reactionTerms).map(slug))
        if allowed.contains(value){return true}
        return allowed.contains(where:{first in value.hasPrefix(first+"-") && allowed.contains(String(value.dropFirst(first.count+1)))})
    }
    static func gifID(_ url:URL)->String {url.deletingLastPathComponent().lastPathComponent}

    struct Match {
        let url:URL
        let label:String
        let score:Int
        let summary:String
    }
    static func intendedTerms(category:String,requested:[String])->[String] {
        let safe=GooseBrain.allowedSearchTerms(requested)
        let context=GooseBrain.categoryTopics(category)
        var selected:[String]=[]
        if let subject=GooseBrain.subject(category) {selected.append(subject.tag)}
        else if let primary=safe.first(where:{context.contains($0) || (context.isEmpty && GooseBrain.topicTerms.contains($0))}){
            selected.append(primary)
        }else if let primary=context.first {selected.append(primary)}
        if let reaction=safe.first(where:{GooseBrain.reactionTerms.contains($0) && !selected.contains($0)}){
            selected.append(reaction)
        }
        if context.isEmpty && selected.isEmpty{return safe}
        return GooseBrain.allowedSearchTerms(selected+safe.filter{context.contains($0)})
    }
    static func relevantGIFs(_ candidates:[(URL,String)],category:String,terms:[String])->[Match] {
        let selected=intendedTerms(category:category,requested:terms)
        let broad=gifTopicWords(category)
        let specifiedTopic=selected.first(where:{GooseBrain.topicTerms.contains($0)})
        let reactions=selected.filter{GooseBrain.reactionTerms.contains($0) && $0 != specifiedTopic}
        return candidates.compactMap{url,label in
            guard safeGIFURL(url.absoluteString) != nil,safeGIFCaption(label) else{return nil}
            if selected.isEmpty && broad.isEmpty{return Match(url:url,label:label,score:1,summary:"Тренды · без контекста")}
            let topicHit=specifiedTopic.map{metadataMatches($0,name:label)} ?? false
            // A specific subject must be visible in public metadata. A generic
            // facepalm reaction cannot substitute for an actual cat/dog/etc.
            if GooseBrain.subject(category) != nil && !topicHit{return nil}
            let broadHit=broad.contains(where:{GooseBrain.matchesAlias($0,in:label)})
            let reactionHits=reactions.filter{metadataMatches($0,name:label)}.count
            // No unrelated random fallback. A reaction without topic is
            // acceptable only when it matches the generated caption's tag.
            if topicHit {
                return Match(url:url,label:label,score:12+reactionHits*5,summary:reactionHits>0 ? "По теме и реакции" : "По теме")
            }
            if broadHit {return Match(url:url,label:label,score:6+reactionHits*4,summary:reactionHits>0 ? "По общей теме и реакции":"По общей теме")}
            if reactionHits>0{return Match(url:url,label:label,score:3+reactionHits,summary:"Общая реакция на шутку")}
            return nil
        }.sorted{$0.score>$1.score}
    }
    private func publicCandidates(url:URL,count:Int=36,polls:Int=6) async throws->[(URL,String)] {
        guard Self.safePublicPage(url) else{throw Failure.invalid}
        var candidates:[(URL,String)]=[]
        do {
            let bytes=try await download(url,limit:2_000_000,types:["text/html"])
            candidates=Self.publicTrendingGIFs(String(decoding:bytes,as:UTF8.self))
        } catch {if Task.isCancelled{throw CancellationError()}}
        // Some public pages populate their cards client-side. The isolated
        // public page reader uses a nonpersistent webview and safe URL only.
        if candidates.count<min(8,count) {
            let rendered=await PublicTrendingPage().load(url:url,targetCount:count,polls:polls)
            if rendered.count>candidates.count{candidates=rendered}
        }
        try Task.checkCancellation()
        return candidates
    }
    private func downloadMatch(_ m:Match,terms:[String],isTrending:Bool) async throws->MemeAsset? {
        do {
            let bytes=try await download(m.url,limit:5_000_000,types:["image/gif"])
            guard let src=CGImageSourceCreateWithData(bytes as CFData,nil),CGImageSourceGetCount(src)>1,
                  CGImageSourceGetCount(src)<=150,
                  let props=CGImageSourceCopyPropertiesAtIndex(src,0,nil) as? [CFString:Any],
                  let w=props[kCGImagePropertyPixelWidth] as? Int,let h=props[kCGImagePropertyPixelHeight] as? Int,
                  w>0,h>0,w<=600,h<=600,w*h*CGImageSourceGetCount(src)<=15_000_000,
                  let first=CGImageSourceCreateImageAtIndex(src,0,nil) else{return nil}
            let id=Self.gifID(m.url)
            recentGIFs.removeAll{$0==id};recentGIFs.append(id)
            if recentGIFs.count>72{recentGIFs.removeFirst()}
            if isTrending{
                recentTrendingGIFs.removeAll{$0==id};recentTrendingGIFs.append(id)
                if recentTrendingGIFs.count>90{recentTrendingGIFs.removeFirst()}
                if !CommandLine.arguments.contains(where:{$0.hasPrefix("--probe")}){
                    UserDefaults.standard.set(recentTrendingGIFs,forKey:"recentTrendingGIFs")
                }
            }
            return MemeAsset(image:NSImage(cgImage:first,size:CGSize(width:w,height:h)),name:String(m.label.prefix(100)),sourceURL:m.url,animatedData:bytes,matchSummary:m.summary,searchTerms:GooseBrain.allowedSearchTerms(terms))
        }catch{if Task.isCancelled{throw CancellationError()};return nil}
    }
    private func nonRepeating(_ matches:[Match])->[Match] {
        let history=recentTrendingGIFs+recentGIFs
        let fresh=matches.filter{!history.contains(Self.gifID($0.url))}
        let last=Set(history.suffix(8))
        let older=matches.filter{!last.contains(Self.gifID($0.url))}
        let source=fresh.isEmpty ? older:fresh
        // Keep strong matches ahead of broad ones; vary equal-score images.
        return source.shuffled().sorted{$0.score>$1.score}
    }
    func fetchTrending(category:String="general computer use",searchTerms:[String]=[]) async throws->MemeAsset {
        let category=GooseBrain.knownCategory(category)
        let selected=Self.intendedTerms(category:category,requested:searchTerms)
        let isTrending=selected.isEmpty && Self.gifTopicWords(category).isEmpty
        if isTrending {
            let now=Date().timeIntervalSinceReferenceDate
            if rankedTrending.isEmpty || now-rankedTrendingAt>600 {
                var result=await PublicTrendingPage().load()
                try Task.checkCancellation()
                if result.isEmpty{
                    result=try await publicCandidates(url:Self.gifFeed(category:category),count:100,polls:12)
                }
                trendingCount=result.count
                rankedTrending=result.filter{Self.safeGIFCaption($0.1)}
                rankedTrendingAt=now
            }
            for match in nonRepeating(Self.relevantGIFs(rankedTrending,category:category,terms:[])).prefix(6) {
                if let asset=try await downloadMatch(match,terms:[],isTrending:true){return asset}
            }
            throw Failure.notAvailable
        }
        // Actual externally sent values are exclusively known, fixed activity
        // and reaction words. No raw title, OCR, caption, name or role.
        let query=GooseBrain.subject(category).map{[$0.tag]} ?? Array(selected.prefix(2))
        if let page=Self.publicSearchURL(terms:query) {
            let candidates=try await publicCandidates(url:page)
            for match in nonRepeating(Self.relevantGIFs(candidates,category:category,terms:selected)).prefix(5){
                if let asset=try await downloadMatch(match,terms:query,isTrending:false){return asset}
            }
        }
        // Fallback to the fixed category's public feed, still relevance
        // filtered against the joke. Never random from the trending list.
        let feed=Self.gifFeed(category:category)
        if feed.path.hasPrefix("/explore/") {
            let candidates=try await publicCandidates(url:feed,count:36,polls:5)
            let actual=GooseBrain.allowedSearchTerms([feed.lastPathComponent])
            for match in nonRepeating(Self.relevantGIFs(candidates,category:category,terms:selected)).prefix(4){
                if let asset=try await downloadMatch(match,terms:actual,isTrending:false){return asset}
            }
        }
        throw Failure.notAvailable
    }
    private static let categoryTemplates:[String:Set<String>]=[
        "food ordering":["181913649","87743020","155067746","188390779","112126428"],
        "software development and tasks":["55311130","131940431","226297822","89370399","1035805"],
        "online shopping":["87743020","222403160","181913649","217743513"],
        "planning or meeting":["131940431","87743020","55311130"],
        "writing or reading":["87743020","131940431"],"communication":["87743020","112126428"],
        "video or gaming":["217743513","131940431","87743020"],"creative work":["131940431","322841258"]
    ]
    private static let reactionTemplates:[String:Set<String>]=[
        "thinking":["87743020","131940431"],"confused":["87743020","322841258","61579"],"facepalm":["131940431","87743020","1035805"],
        "surprised":["252600902","322841258","89370399"],"disbelief":["252600902","322841258","89370399"],
        "nope":["181913649","87743020"],"yes":["181913649","131940431"],"smug":["181913649","131940431"],
        "side eye":["112126428","181913649"],"waiting":["87743020","217743513"],"frustrated":["87743020","217743513"]
    ]
    func fetch(category:String,preferGIF:Bool=false,searchTerms:[String]=[]) async throws->MemeAsset {
        let category=GooseBrain.knownCategory(category)
        let selected=Self.intendedTerms(category:category,requested:searchTerms)
        let contextual=category != "general computer use" || !selected.isEmpty
        // Static memes and animated GIFs have independent timers and switches.
        // Never send a GIF from the static meme path.
        if preferGIF {return try await fetchTrending(category:category,searchTerms:selected)}
        if catalog.isEmpty {
            do {
                let raw=try await download(URL(string:"https://api.imgflip.com/get_memes")!,limit:750_000,types:["application/json"])
                let payload=try JSONDecoder().decode(MemeResponse.self,from:raw)
                if payload.success{catalog=payload.data.memes.filter{Self.allowed.contains($0.id) && Self.safeImageURL($0.url) != nil}}
            }catch{if Task.isCancelled{throw CancellationError()}}
            if catalog.isEmpty{catalog=Self.fixed}
        }
        let subject=GooseBrain.subject(category)
        if let subject {
            for template in Self.fixed where Self.metadataMatches(subject.tag,name:template.name) && !catalog.contains(where:{$0.id==template.id}) {catalog.append(template)}
        }
        let preferred=Self.categoryTemplates[category] ?? []
        let reactionIDs=selected.reduce(into:Set<String>()){$0.formUnion(Self.reactionTemplates[$1] ?? [])}
        let matches=catalog.compactMap{template->(MemeTemplate,Int,String)? in
            if let subject {
                guard Self.metadataMatches(subject.tag,name:template.name),Self.safeGIFCaption(template.name) else{return nil}
                return (template,12,"Шаблон · по теме")
            }
            if preferred.contains(template.id) {
                return (template,reactionIDs.contains(template.id) ? 9:6,"Шаблон · по общей теме")
            }
            if reactionIDs.contains(template.id){return(template,3,"Шаблон · общая реакция")}
            return contextual ? nil:(template,1,"Шаблон · без контекста")
        }
        let fresh=matches.filter{!recentIDs.contains($0.0.id)}
        let last=Set(recentIDs.suffix(5))
        let candidates=(subject != nil ? fresh:(fresh.isEmpty ? matches.filter{!last.contains($0.0.id)}:fresh)).shuffled().sorted{$0.1>$1.1}
        for (template,_,summary) in candidates.prefix(5){
            try Task.checkCancellation()
            guard let url=Self.safeImageURL(template.url) else{continue}
            do{
                let bytes=try await download(url,limit:5_000_000,types:["image/jpeg","image/png","image/gif","image/webp"])
                guard let src=CGImageSourceCreateWithData(bytes as CFData,nil),
                      let props=CGImageSourceCopyPropertiesAtIndex(src,0,nil) as? [CFString:Any],
                      let w=props[kCGImagePropertyPixelWidth] as? Int,let h=props[kCGImagePropertyPixelHeight] as? Int,
                      w>0,h>0,w<=8000,h<=8000,w*h<=32_000_000,
                      let img=CGImageSourceCreateThumbnailAtIndex(src,0,[kCGImageSourceCreateThumbnailFromImageAlways:true,kCGImageSourceThumbnailMaxPixelSize:1024,kCGImageSourceCreateThumbnailWithTransform:true] as CFDictionary) else{continue}
                recentIDs.append(template.id);if recentIDs.count>36{recentIDs.removeFirst()}
                return MemeAsset(image:NSImage(cgImage:img,size:NSSize(width:img.width,height:img.height)),name:String(template.name.prefix(80)),sourceURL:url,matchSummary:summary,searchTerms:subject.map{[$0.tag]} ?? [])
            }catch{if Task.isCancelled{throw CancellationError()}}
        }
        // The generic template catalog is small. For specific subjects,
        // obtain the first frame of a genuinely matched public GIF, not an
        // unrelated reaction picture. It remains a static meme with a caption.
        if subject != nil {
            if var matched=try? await fetchTrending(category:category,searchTerms:selected) {
                matched.animatedData=nil;matched.matchSummary="Статичный кадр · по теме"
                return matched
            }
            try Task.checkCancellation()
        }
        // Main presents the goose's text-only note with an explicit source.
        throw Failure.notAvailable
    }

}

final class InternetMemeView:NSView {
    var asset:MemeAsset? {didSet {configureGIF()}}
    private var gifView:NSImageView?
    func configureGIF(){
        gifView?.removeFromSuperview();gifView=nil
        guard let data=asset?.animatedData,let image=NSImage(data:data) else{return}
        let v=NSImageView();v.imageScaling = .scaleProportionallyUpOrDown;v.image=image;v.animates=true
        addSubview(v);gifView=v;needsLayout=true;needsDisplay=true
    }
    var caption="" {didSet{needsLayout=true;needsDisplay=true}}
    var aiSource=""
    var nativeStyle=false
    var textOnly=false
    var parody=false
    override var isFlipped:Bool {true}
    override var isOpaque:Bool {false}
    override func setFrameSize(_ newSize:NSSize){super.setFrameSize(newSize);needsDisplay=true;needsLayout=true}
    func preferredSize()->CGSize {
        let maxW:CGFloat=315
        if textOnly {
            let style=NSMutableParagraphStyle();style.lineSpacing=4
            let h=(caption as NSString).boundingRect(with:CGSize(width:275,height:270),options:[.usesLineFragmentOrigin,.usesFontLeading],attributes:[.font:NSFont.systemFont(ofSize:18,weight:.medium),.paragraphStyle:style]).height
            return CGSize(width:315,height:max(120,min(290,ceil(h)+56)))
        }
        let ratio=(asset.map{$0.image.size.height/max(1,$0.image.size.width)}) ?? 0.6
        let imageH=max(128,min(235,(maxW-24)*ratio))
        let style=NSMutableParagraphStyle();style.lineSpacing=2
        let a:[NSAttributedString.Key:Any]=[.font:NSFont.systemFont(ofSize:15,weight:.semibold),.paragraphStyle:style]
        let textH=(caption as NSString).boundingRect(with:NSSize(width:maxW-32,height:200),options:[.usesLineFragmentOrigin,.usesFontLeading],attributes:a).height
        return CGSize(width:maxW,height:parody ? imageH+44:28+imageH+max(32,min(100,ceil(textH)))+22)
    }
    func imageArea()->CGRect {
        if parody{return CGRect(x:12,y:10,width:max(1,bounds.width-24),height:max(30,bounds.height-34))}
        let font=NSFont.systemFont(ofSize:15,weight:.semibold)
        let captionHeight=max(42,min(bounds.height*0.42,ceil((caption as NSString).boundingRect(with:CGSize(width:max(1,bounds.width-32),height:300),options:[.usesLineFragmentOrigin,.usesFontLeading],attributes:[.font:font]).height)+18))
        return CGRect(x:12,y:10,width:max(1,bounds.width-24),height:max(30,bounds.height-captionHeight-31))
    }
    override func layout(){super.layout();gifView?.frame=imageArea()}
    override func draw(_ dirtyRect:CGRect) {
        let r=bounds.insetBy(dx:4,dy:4),p=NSBezierPath(roundedRect:r,xRadius:10,yRadius:10)
        if nativeStyle {NSColor.windowBackgroundColor.setFill();NSBezierPath(rect:bounds).fill()}
        else {rgb(0xfffcf4).setFill();p.fill();rgb(0x30343b).setStroke();p.lineWidth=1.4;p.stroke()}
        if textOnly {
            let style=NSMutableParagraphStyle();style.alignment = .center;style.lineSpacing=4;style.lineBreakMode = .byWordWrapping
            let attrs:[NSAttributedString.Key:Any]=[.font:NSFont.systemFont(ofSize:18,weight:.medium),.foregroundColor:nativeStyle ? NSColor.labelColor:rgb(0x20242a),.paragraphStyle:style]
            let area=bounds.insetBy(dx:20,dy:20)
            let h=(caption as NSString).boundingRect(with:CGSize(width:area.width,height:area.height),options:[.usesLineFragmentOrigin,.usesFontLeading],attributes:attrs).height
            (caption as NSString).draw(with:CGRect(x:area.minX,y:area.midY-h/2,width:area.width,height:min(h+4,area.height)),options:[.usesLineFragmentOrigin,.usesFontLeading,.truncatesLastVisibleLine],attributes:attrs)
            return
        }
        let imgArea=imageArea()
        if let asset {
            let scale=min(imgArea.width/max(1,asset.image.size.width),imgArea.height/max(1,asset.image.size.height))
            let fit=CGSize(width:asset.image.size.width*scale,height:asset.image.size.height*scale)
            let rect=CGRect(x:imgArea.midX-fit.width/2,y:imgArea.midY-fit.height/2,width:fit.width,height:fit.height)
            NSGraphicsContext.saveGraphicsState()
            NSBezierPath(roundedRect:imgArea,xRadius:6,yRadius:6).addClip()
            (nativeStyle ? NSColor.controlBackgroundColor:rgb(0xf0ede7)).setFill();NSBezierPath(rect:imgArea).fill()
            if gifView==nil {asset.image.draw(in:rect,from:.zero,operation:.sourceOver,fraction:1,respectFlipped:true,hints:nil)}
            if parody && gifView==nil {
                let parts=caption.components(separatedBy:"\n")
                let top=parts.first ?? "",bottom=parts.dropFirst().joined(separator:" ")
                let para=NSMutableParagraphStyle();para.alignment = .center;para.lineBreakMode = .byWordWrapping
                let fontSize=max(13,min(24,rect.width/14))
                // Build a rounded silhouette from offset filled text, then draw
                // white ink once. This avoids per-glyph stroke overlaps and
                // pointed miter joins on Cyrillic letters such as М and Х.
                let attrs:[NSAttributedString.Key:Any]=[.font:NSFont.systemFont(ofSize:fontSize,weight:.black),.foregroundColor:NSColor.white,.kern:fontSize*0.035,.paragraphStyle:para]
                var outline=attrs
                outline[.foregroundColor]=NSColor.black
                func write(_ txt:String,atTop:Bool){
                    let h=(txt as NSString).boundingRect(with:CGSize(width:max(1,rect.width-12),height:rect.height*0.45),options:[.usesLineFragmentOrigin,.usesFontLeading],attributes:attrs).height
                    let frame=CGRect(x:rect.minX+6,y:atTop ? rect.minY+5:rect.maxY-h-7,width:max(1,rect.width-12),height:h+3)
                    let options:NSString.DrawingOptions=[.usesLineFragmentOrigin,.usesFontLeading,.truncatesLastVisibleLine]
                    let radius=max(0.85,fontSize*0.065)
                    for n in 0..<12 {
                        let angle=CGFloat(n)*2*CGFloat.pi/12
                        (txt as NSString).draw(with:frame.offsetBy(dx:cos(angle)*radius,dy:sin(angle)*radius),options:options,attributes:outline)
                    }
                    (txt as NSString).draw(with:frame,options:options,attributes:attrs)
                }
                write(top,atTop:true);if !bottom.isEmpty{write(bottom,atTop:false)}
            }
            NSGraphicsContext.restoreGraphicsState()
        }
        let style=NSMutableParagraphStyle();style.alignment = .center;style.lineSpacing=2;style.lineBreakMode = .byWordWrapping
        let a:[NSAttributedString.Key:Any]=[.font:NSFont.systemFont(ofSize:15,weight:.semibold),.foregroundColor:nativeStyle ? NSColor.labelColor:rgb(0x20242a),.paragraphStyle:style]
        if !parody {(caption as NSString).draw(with:CGRect(x:16,y:imgArea.maxY+9,width:bounds.width-32,height:bounds.height-imgArea.maxY-30),options:[.usesLineFragmentOrigin,.usesFontLeading,.truncatesLastVisibleLine],attributes:a)}
        let source=(asset?.sourceName ?? "Интернет")+" · "+(asset?.name ?? "Мем")
        (source as NSString).draw(with:CGRect(x:12,y:bounds.height-19,width:bounds.width-24,height:13),options:[.truncatesLastVisibleLine],attributes:[.font:NSFont.systemFont(ofSize:9),.foregroundColor:nativeStyle ? NSColor.secondaryLabelColor:rgb(0x8b7762)])
    }
}

struct MemeJourney {
    enum Phase {case outbound,waiting,returning}
    var phase:Phase = .outbound
    let screen:CGRect
    let side:CGFloat // left = -1, right = 1
    var exit:CGPoint
    var drop:CGPoint = .zero
    let verticalExit:Bool
    var motion:GooseDeliveryMotion
    var edgeAt:Double=0
    let started:Double
    var remark:GooseRemark
    var asset:MemeAsset?
    var failed=false
    var note=false
    var coinEligible=true
    var coinManual=false
    var statisticsKind:GooseContentKind?
    var hasCard:Bool {note || asset != nil}
    static func make(screen:CGRect,position:CGPoint,goose:CGSize,remark:GooseRemark,now:Double,
                     physical:CGRect?=nil,otherFrames:[CGRect]=[])->MemeJourney {
        let edge=GooseDeliveryExit.choose(screen:screen,physical:physical ?? screen,otherFrames:otherFrames,
                                          position:position,pet:goose,jitter:CGFloat.random(in:-65...65))
        let curve=GooseDeliveryCurve(from:position,to:edge.point,screen:screen,pet:goose,vertical:edge.vertical,
                                     seed:UInt64.random(in:UInt64.min...UInt64.max))
        return MemeJourney(screen:screen,side:edge.side,exit:edge.point,verticalExit:edge.vertical,
                           motion:GooseDeliveryMotion(curve:curve,speed:CGFloat.random(in:211...242)),started:now,remark:remark)
    }
    mutating func beginReturn(goose:CGSize) {
        let curve=GooseDeliveryCurve(from:exit,to:drop,screen:screen,pet:goose,vertical:verticalExit,
                                     seed:UInt64.random(in:UInt64.min...UInt64.max))
        motion=GooseDeliveryMotion(curve:curve,speed:CGFloat.random(in:180...205))
        phase = .returning
    }
    func destination(goose:CGSize,card:CGSize)->CGPoint {
        let w=goose.width
        let x=side<0 ? screen.minX+card.width+w*0.24+55 : screen.maxX-card.width-w-55
        let y=max(screen.minY+16,min(exit.y,screen.maxY-card.height-30))
        return P(max(screen.minX+12,min(screen.maxX-w-12,x)),y)
    }
    func cardOrigin(position:CGPoint,goose:CGSize,card:CGSize)->CGPoint {
        P(side<0 ? position.x-card.width+goose.width*0.13 : position.x+goose.width*0.85,position.y+goose.height*0.33)
    }
}

struct PullPlan {
    let origin:CGPoint
    let end:CGPoint
    let start:Double
    let duration:Double
    func point(at now:Double)->CGPoint {
        let t=max(0,min(1,(now-start)/duration))
        let smooth=t*t*(3-2*t)
        return P(origin.x+(end.x-origin.x)*smooth,origin.y+(end.y-origin.y)*smooth)
    }
    static func create(at mouse:CGPoint,in frame:CGRect,time:Double)->PullPlan {
        let safe=frame.insetBy(dx:28,dy:28)
        let requested=CGFloat.random(in:100...800)
        let inward=atan2(safe.midY-mouse.y,safe.midX-mouse.x)
        var options:[(CGPoint,CGFloat)]=[]
        for i in 0..<16 {
            let angle=inward+CGFloat(i)*2 * .pi/16
            let dx=cos(angle),dy=sin(angle)
            let maxX=dx>0 ? (safe.maxX-mouse.x)/dx : dx<0 ? (safe.minX-mouse.x)/dx : CGFloat.infinity
            let maxY=dy>0 ? (safe.maxY-mouse.y)/dy : dy<0 ? (safe.minY-mouse.y)/dy : CGFloat.infinity
            let available=max(0,min(maxX,maxY))
            let length=min(requested,available)
            if length>=100 {options.append((P(mouse.x+dx*length,mouse.y+dy*length),length))}
        }
        let best=options.filter{$0.1>=requested-0.1}
        let target=(best.randomElement() ?? options.max(by:{$0.1<$1.1}))?.0 ?? P(safe.midX,safe.midY)
        let distance=min(800,hypot(target.x-mouse.x,target.y-mouse.y))
        // Distance determines duration; capped to preserve the escape behavior.
        return PullPlan(origin:mouse,end:target,start:time,duration:max(1,min(5,Double(distance/160))))
    }
}

final class GooseHotkey {
    private var ref:EventHotKeyRef?
    private var handler:EventHandlerRef?
    var registered:Bool {ref != nil}
    static let signature:OSType=0x474f4f53 // GOOS
    func register()->Bool {
        if registered{return true}
        var spec=EventTypeSpec(eventClass:OSType(kEventClassKeyboard),eventKind:UInt32(kEventHotKeyPressed))
        let callback:EventHandlerUPP={_,event,_ in
            guard let event else{return OSStatus(eventNotHandledErr)}
            var id=EventHotKeyID()
            let rc=GetEventParameter(event,EventParamName(kEventParamDirectObject),EventParamType(typeEventHotKeyID),nil,MemoryLayout<EventHotKeyID>.size,nil,&id)
            guard rc==noErr,id.signature==GooseHotkey.signature,id.id==1 else{return OSStatus(eventNotHandledErr)}
            DispatchQueue.main.async {
                if let d=NSApp.delegate as? GooseApp {d.quit()} else {NSApp.terminate(nil)}
            }
            return noErr
        }
        let h=InstallEventHandler(GetApplicationEventTarget(),callback,1,&spec,nil,&handler)
        guard h==noErr else{return false}
        let id=EventHotKeyID(signature:Self.signature,id:1)
        let status=RegisterEventHotKey(UInt32(kVK_ANSI_G),UInt32(cmdKey),id,GetApplicationEventTarget(),0,&ref)
        if status != noErr {unregister();return false}
        return true
    }
    func unregister(){if let ref{UnregisterEventHotKey(ref)};ref=nil;if let handler{RemoveEventHandler(handler)};handler=nil}
    deinit{unregister()}
}
