import Foundation
import Combine
import CryptoKit
import NaturalLanguage

/// A session-scoped, immutable authorization for one context request.
/// Values come only from the configured provider that the user explicitly
/// approved in the current app session. The credential is inaccessible to UI.
struct GooseExternalContextSelection:Sendable {
    fileprivate let token:UUID
    let profile:GooseProviderProfile
    fileprivate let accountID:String?
    fileprivate let apiKey:String
    fileprivate var keyDigest:Data{Data(SHA256.hash(data:Data(apiKey.utf8)))}
    var source:String {
        let model=profile.models.first(where:{$0.id==profile.modelID})?.name ?? profile.modelID
        return String((profile.name+" · "+model).prefix(180))
    }
}

/// Separate from typed conversations. Never persisted; every app launch
/// begins on Apple Intelligence even if the typed-chat provider is remote.
@MainActor final class GooseContextProviderStore:ObservableObject {
    static let shared=GooseContextProviderStore()
    @Published private(set) var selectedID=GooseProviderProfile.apple.id
    @Published private(set) var status="Контекст обрабатывается на устройстве."
    private var approved:GooseExternalContextSelection?
    private var revision=UUID()
    private let providers:GooseProviderStore
    private let connectedAccount:() async->String?
    private var subscription:AnyCancellable?
    var selectedProfile:GooseProviderProfile {
        approved?.profile ?? .apple
    }

    init(providers:GooseProviderStore?=nil,connectedAccount:(() async->String?)?=nil) {
        self.providers=providers ?? .shared
        self.connectedAccount=connectedAccount ?? {
            await GooseChatGPT.shared.accounts().first(where:{$0.active && $0.connected})?.id
        }
        subscription=self.providers.$profiles.dropFirst().sink{[weak self] profiles in
            // The store publishes profiles before atomically updating its in-
            // memory credential map. Check immediately for profile changes,
            // then after commit for a changed API key. A pending request always
            // independently checks the same immutable binding.
            guard let self,let approved=self.approved else{return}
            if profiles.first(where:{$0.id==approved.profile.id}) != approved.profile {
                self.resetToLocal(reason:"Настройки провайдера изменились. Контекст снова локальный.")
                return
            }
            Task{@MainActor [weak self] in
                guard let self,let current=self.approved,current.token==approved.token else{return}
                if !self.matchesLocalConfiguration(current){
                    self.resetToLocal(reason:"Учётные данные провайдера изменились. Контекст снова локальный.")
                }
            }
        }
    }

    /// Call only AFTER a separate UI consent for automatic context usage of
    /// this exact account/model/endpoint. The store itself never shows UI.
    func select(_ profile:GooseProviderProfile) async throws {
        if profile.kind == .apple {resetToLocal();return}
        let requestRevision=UUID()
        revision=requestRevision
        defer {
            if revision==requestRevision,approved?.token != requestRevision {
                resetToLocal(reason:"Не удалось подтвердить провайдера. Контекст снова локальный.")
            }
        }
        guard let current=providers.profiles.first(where:{$0.id==profile.id}),current==profile else{throw GooseProviderError.profileChanged}
        guard GooseCompatibleClient.validModelID(current.modelID) else{throw GooseProviderError.invalidModel}
        var key="",account:String?
        switch current.kind {
        case .compatible:
            _=try GooseCompatibleEndpoint(current.baseURL)
            key=try GooseCompatibleClient.validateKey(providers.apiKey(for:current.id))
        case .chatgpt:
            account=await connectedAccount()
            guard account != nil else{throw GooseProviderError.unauthorized}
        case .apple:return
        }
        guard revision==requestRevision,providers.profiles.first(where:{$0.id==current.id})==current,
              current.kind != .compatible || providers.apiKey(for:current.id)==key else{throw GooseProviderError.profileChanged}
        let selection=GooseExternalContextSelection(token:requestRevision,profile:current,accountID:account,apiKey:key)
        approved=selection
        selectedID=current.id
        status="Контекст: "+selection.source+" · до паузы, выхода или изменения настроек."
    }

    func resetToLocal(){resetToLocal(reason:"Контекст обрабатывается на устройстве.")}
    private func resetToLocal(reason:String) {
        revision=UUID();approved=nil;selectedID=GooseProviderProfile.apple.id;status=reason
    }

    private func matchesLocalConfiguration(_ selection:GooseExternalContextSelection)->Bool {
        guard providers.profiles.first(where:{$0.id==selection.profile.id})==selection.profile else{return false}
        if selection.profile.kind == .compatible {
            let key=providers.apiKey(for:selection.profile.id)
            let current=Data(SHA256.hash(data:Data(key.utf8)))
            return current==selection.keyDigest
        }
        return selection.profile.kind == .chatgpt && selection.accountID != nil
    }

    private func validate(_ selection:GooseExternalContextSelection) async->Bool {
        guard approved?.token==selection.token,revision==selection.token else{return false}
        guard matchesLocalConfiguration(selection) else {
            resetToLocal(reason:"Провайдер или модель изменились. Контекст снова локальный.");return false
        }
        if selection.profile.kind == .chatgpt {
            let account=await connectedAccount()
            guard approved?.token==selection.token,revision==selection.token else{return false}
            guard account != nil,account==selection.accountID,matchesLocalConfiguration(selection) else {
                resetToLocal(reason:"Аккаунт ChatGPT изменился или отключён. Контекст снова локальный.");return false
            }
        }
        return true
    }

    func snapshot() async -> GooseExternalContextSelection? {
        guard let selected=approved,await validate(selected) else{return nil}
        return selected
    }
    fileprivate func isCurrent(_ selection:GooseExternalContextSelection) async->Bool {
        await validate(selection)
    }
}

enum GooseExternalContext {
    // The input is constructed from this fixed catalog, not interpolated
    // from title, app, OCR, role, or conversation. Brain does classification
    // locally; only the resulting broad label and its allowlisted tags leave.
    private static let categories:[String:String]=[
        "food ordering":"Choosing food, looking at a menu or ordering a meal",
        "software development and tasks":"Software development, coding or technical work",
        "online shopping":"Comparing products, shopping or checking a cart",
        "video or gaming":"Watching a video or playing a game",
        "planning or meeting":"Planning, scheduling, reviewing tasks or attending a meeting",
        "writing or reading":"Reading or writing a document, notes or an article",
        "communication":"Reading or writing messages or email",
        "creative work":"Creating or editing visual, musical or design work",
        "computer files and settings":"Organizing files, working with folders or computer preferences",
        "general computer use":"General computer use; no specific activity is reliably known"
    ]
    struct Request:Sendable {
        let evidence:GooseBrain.Evidence
        let instructions:String
        let messages:[GooseProviderMessage]
    }
    private static func safeEvidence(_ context:ScreenContext)->GooseBrain.Evidence {
        let raw=GooseBrain.evidence(context)
        let category=categories[raw.category] != nil ? GooseBrain.knownCategory(raw.category):"general computer use"
        let permitted=Set(category == "general computer use" ? ["computer","goose","browser","desktop"]:GooseBrain.categoryTopics(category))
        let terms=GooseBrain.allowedSearchTerms(raw.terms.filter{permitted.contains($0)})
        let final=terms.isEmpty ? [GooseBrain.categoryTopics(category).first ?? "computer"]:terms
        return GooseBrain.Evidence(category:category,summary:GooseBrain.categorySummary(category),english:categories[category]!,terms:final)
    }
    static func request(context:ScreenContext,forceMeme:Bool,spicy:Bool,tip:Bool,sarcasmLevel:Int)->Request {
        let e=safeEvidence(context),level=GooseBrain.level(spicy:spicy,sarcasmLevel:sarcasmLevel)
        let instructions="""
        You are a cute mischievous desktop goose. The only context provided is a broad activity label, NOT the user's actual screen or identity. Make a short Russian joke or simple practical tip about the generic activity. Do not invent specific screen content, people, companies, accounts, names, locations, URLs, numbers, filenames, private details, or claim to see anything. Never use tools or request data. Tease harmless choices, never identity or vulnerabilities. Return exactly one JSON object with four strings: caption (one sentence, 4–150 characters), presentation (SAY or MEME), activity (choose only one of the locally listed tags), reaction (choose only one of the allowed reaction tags). No Markdown or extra fields.
        """
        let action=tip ? "SAY; one simple practical tip, not a joke":forceMeme ? "MEME; short meme caption":"SAY or MEME; according to the joke"
        let sample="""
        Broad activity category: \(e.category)
        Broad activity: \(e.english)
        Local activity tags: \(e.terms.joined(separator:", "))
        Allowed reaction tags: \(GooseBrain.reactionTerms.sorted().joined(separator:", "))
        Tone: \(GooseBrain.tone(level))
        Action: \(action)
        """
        return Request(evidence:e,instructions:instructions,messages:[.init(role:"user",content:sample)])
    }

    private struct Reply:Decodable {
        let caption:String
        let presentation:String
        let activity:String
        let reaction:String
    }
    // Reject suspicious responses rather than forwarding model text to media
    // search. This validation is local; no private context is returned.
    private static func safeCaption(_ caption:String,context:ScreenContext)->Bool {
        let text=caption.trimmingCharacters(in:.whitespacesAndNewlines)
        guard text.count>=4,text.count<=150,!text.contains("\n"),!text.contains("\r"),
              !text.unicodeScalars.contains(where:{CharacterSet.controlCharacters.contains($0)}),
              !text.contains("{"),!text.contains("}"),!text.contains("`"),!text.contains("|"),
              GooseBrain.sanitize(text,max:150)==text,
              !GooseBrain.sensitiveWords.contains(where:{text.lowercased().contains($0)}) else{return false}
        let patterns=[
            #"(?i)(?:https?://|ftp://|www\.|mailto:|[\p{L}\d._%+-]+@[\p{L}\d.-]+\.[\p{L}]{2,}|\b[\p{L}\d-]+\.(?:ru|com|net|org|dev|io|app|swift|php|js|ts|json|pdf|docx)\b)"#,
            #"(?i)(?:/Users/|/home/|[A-Z]:\\|\b(?:\d[ \-+()]*?){4,}\b|\b(?:\d{1,3}\.){3}\d{1,3}\b)"#,
            #"\b[A-ZА-ЯЁ][a-zа-яё]{2,} [A-ZА-ЯЁ][a-zа-яё]{2,}\b"#,
            #"(?i)\b(?:меня зовут|тебя зовут|ваше имя|your name|my name is|your account|твой аккаунт|ваш аккаунт|твой адрес)\b"#,
            #"(?i)\b(?:имя|фамилия|name|email|e-mail|логин|username|пароль)\s*[:=]"#
        ]
        guard !patterns.contains(where:{text.range(of:$0,options:.regularExpression) != nil}) else{return false}
        // Additional on-device named-entity screening. This is a best-effort
        // filter for invented names; no perfect name recognition is claimed.
        let tagger=NLTagger(tagSchemes:[.nameType])
        tagger.string=text
        var personalName=false
        tagger.enumerateTags(in:text.startIndex..<text.endIndex,unit:.word,scheme:.nameType,options:[.omitWhitespace,.omitPunctuation,.joinNames]){tag,range in
            if tag == .personalName || tag == .placeName || tag == .organizationName {
                if !["гусь","га","goose","honk"].contains(String(text[range]).lowercased()){personalName=true;return false}
            }
            return true
        }
        guard !personalName else{return false}
        // Detect accidental matching private screen phrases only on-device.
        // No excerpt is ever included in Request or in its diagnostic output.
        let local=String(([context.app,context.title,context.centerText,context.peripheralText,context.text].joined(separator:"\n")).prefix(3000))
        if GooseBrain.mayCopyPrivateText(text,from:local){return false}
        // A capitalized user/project identifier from the local context might
        // be copied as a single word; reject it too, except ordinary tags.
        let allowed=Set((categories.values.joined(separator:" ")+" "+GooseBrain.topicTerms.joined(separator:" ")+" гусь га").lowercased().components(separatedBy:CharacterSet.alphanumerics.inverted))
        let words=Set(GooseBrain.normalizedWords(text))
        if let regex=try? NSRegularExpression(pattern:#"\b[\p{Lu}][\p{L}\d_-]{3,}\b"#) {
            for m in regex.matches(in:local,range:NSRange(local.startIndex...,in:local)) {
                if let r=Range(m.range,in:local) {
                    let candidate=local[r].lowercased()
                    if !allowed.contains(candidate),words.contains(candidate){return false}
                }
            }
        }
        return true
    }

    static func parse(_ raw:String,request:Request,context:ScreenContext,forceMeme:Bool,tip:Bool,source:String)->GooseRemark? {
        guard raw.utf8.count<=4096 else{return nil}
        var text=raw.trimmingCharacters(in:.whitespacesAndNewlines)
        if text.hasPrefix("```json\n"),text.hasSuffix("\n```"){text=String(text.dropFirst(8).dropLast(4)).trimmingCharacters(in:.whitespacesAndNewlines)}
        else if text.hasPrefix("```\n"),text.hasSuffix("\n```"){text=String(text.dropFirst(4).dropLast(4)).trimmingCharacters(in:.whitespacesAndNewlines)}
        let caption:String,kind:String,activity:String,reaction:String
        if text.hasPrefix("{") {
            guard let object=(try? JSONSerialization.jsonObject(with:Data(text.utf8))) as? [String:Any],
                  Set(object.keys)==["caption","presentation","activity","reaction"],
                  let reply=try? JSONDecoder().decode(Reply.self,from:Data(text.utf8)),
                  ["SAY","MEME"].contains(reply.presentation.uppercased()),
                  request.evidence.terms.contains(reply.activity.lowercased()),GooseBrain.reactionTerms.contains(reply.reaction.lowercased()) else{return nil}
            caption=reply.caption;kind=reply.presentation.uppercased();activity=reply.activity.lowercased();reaction=reply.reaction.lowercased()
        }else if text.hasPrefix("SAY|") || text.hasPrefix("MEME|") {
            let split=text.split(separator:"|",maxSplits:1,omittingEmptySubsequences:false)
            guard split.count==2 else{return nil}
            caption=String(split[1]);kind=String(split[0]);activity=request.evidence.terms.first ?? "computer";reaction=GooseBrain.reactionForCaption(caption)
        }else {
            // Only an ordinary short sentence is an acceptable simple
            // fallback. Reject malformed JSON, code and metadata.
            guard !text.contains(":"),!text.contains("|"),!text.contains("["),!text.contains("]") else{return nil}
            caption=text;kind=forceMeme ? "MEME":"SAY";activity=request.evidence.terms.first ?? "computer";reaction=GooseBrain.reactionForCaption(text)
        }
        guard safeCaption(caption,context:context) else{return nil}
        let terms=GooseBrain.searchTerms(for:request.evidence,activity:activity,reaction:reaction,caption:caption)
        return GooseBrain.normalize(caption,forceMeme:!tip && (forceMeme || kind=="MEME"),source:source,
                                    contextSummary:request.evidence.summary,searchTerms:terms,category:request.evidence.category)
    }

    @MainActor static func generate(context:ScreenContext,selection:GooseExternalContextSelection,forceMeme:Bool,spicy:Bool,tip:Bool,sarcasmLevel:Int) async->GooseRemark? {
        await generate(context:context,selection:selection,forceMeme:forceMeme,spicy:spicy,tip:tip,sarcasmLevel:sarcasmLevel,store:.shared){payload,selection in
            switch selection.profile.kind {
            case .chatgpt:
                guard let account=selection.accountID else{throw GooseProviderError.unauthorized}
                return try await GooseChatGPT.shared.respond(model:selection.profile.modelID,instructions:payload.instructions,
                     messages:payload.messages,expectedAccountID:account)
            case .compatible:
                return try await GooseCompatibleClient.chat(profile:selection.profile,apiKey:selection.apiKey,
                     messages:[.init(role:"system",content:payload.instructions)]+payload.messages)
            case .apple:throw GooseProviderError.unsupported
            }
        }
    }
    // Injected only for fixture testing; production always goes through the
    // checked provider above and never an arbitrary caller-selected URL.
    @MainActor private static func generate(context:ScreenContext,selection:GooseExternalContextSelection,forceMeme:Bool,spicy:Bool,tip:Bool,sarcasmLevel:Int,store:GooseContextProviderStore,
                          send:(Request,GooseExternalContextSelection) async throws->String) async->GooseRemark? {
        guard !Task.isCancelled,await store.isCurrent(selection) else{return nil}
        let payload=request(context:context,forceMeme:forceMeme,spicy:spicy,tip:tip,sarcasmLevel:sarcasmLevel)
        do {
            let answer=try await send(payload,selection)
            guard !Task.isCancelled,await store.isCurrent(selection) else{return nil}
            return parse(answer,request:payload,context:context,forceMeme:forceMeme,tip:tip,source:"Внешний контекст · "+selection.source)
        }catch{return nil}
    }
}

extension GooseExternalContext {
    // All inputs and the model output are synthetic; no real screen/user
    // preferences, provider account or network requests are used.
    static func fixtureChecks()->Bool {
        let context=ScreenContext(app:"SyntheticSecretApp",title:"Private Project Veil",text:"SECRET_MARKER fixture@example.invalid",
                                  centerText:"Swift compiler code debugging error SyntheticSecretPerson",peripheralText:"PRIVATE_FILE_123456")
        let payload=request(context:context,forceMeme:true,spicy:true,tip:false,sarcasmLevel:4)
        let wire=payload.instructions+" "+payload.messages.map{$0.content}.joined(separator:" ")
        guard payload.evidence.category=="software development and tasks",payload.evidence.terms.contains("debugging"),
              ["SyntheticSecretApp","Private Project Veil","SECRET_MARKER","fixture@example.invalid","Swift compiler","SyntheticSecretPerson","PRIVATE_FILE_123456"].allSatisfy({!wire.contains($0)}),
              wire.contains("Software development, coding or technical work"),
              payload.messages.count==1,payload.messages[0].role=="user" else{return false}
        let activity=payload.evidence.terms.first!
        func parseFixture(_ raw:String,tip:Bool=false)->GooseRemark? {
            parse(raw,request:payload,context:context,forceMeme:true,tip:tip,source:"Fixture Provider · Fixture Model")
        }
        let good="{\"caption\":\"Гусь проверяет код клювом.\",\"presentation\":\"MEME\",\"activity\":\""+activity+"\",\"reaction\":\"goose\"}"
        guard let parsed=parseFixture(good),parsed.meme,parsed.source=="Fixture Provider · Fixture Model",
              parsed.searchTerms.allSatisfy({GooseBrain.isAllowedSearchTerm($0)}),
              parseFixture(good,tip:true)?.meme==false,
              parseFixture("SAY|Гусь проверяет код клювом.") != nil,
              parseFixture("Гусь проверяет код клювом.") != nil,
              parseFixture(good.replacingOccurrences(of:activity,with:"PRIVATE_FILE_123456"))==nil,
              parseFixture(good.replacingOccurrences(of:"goose",with:"https://example.invalid"))==nil,
              parseFixture("{garbage")==nil,
              parseFixture("SAY|Обнови https://example.invalid") == nil,
              parseFixture("SAY|Поговори с SyntheticSecretPerson") == nil,
              parseFixture("SAY|Звони по номеру 123456789") == nil,
              parseFixture("SAY|MEME|Гусь проверяет код") == nil else{return false}
        return true
    }

    @MainActor static func selectionFixtureChecks() async->Bool {
        let folder=FileManager.default.temporaryDirectory.appendingPathComponent("goose-context-provider-fixture-"+UUID().uuidString,isDirectory:true)
        defer{try? FileManager.default.removeItem(at:folder)}
        do {
            let providers=GooseProviderStore(storageDirectory:folder)
            var fakeAccount:String?="fixture-account"
            let store=GooseContextProviderStore(providers:providers,connectedAccount:{fakeAccount})
            let context=ScreenContext(app:"FixtureSecretApp",title:"FixtureSecretTitle",text:"food menu pizza")
            guard store.selectedID==GooseProviderProfile.apple.id,await store.snapshot()==nil else{return false}
            var profile=GooseProviderProfile(kind:.compatible,name:"Mock",baseURL:"https://example.invalid/v1",modelID:"fixture-model")
            try providers.upsert(profile,apiKey:"fixture-key")
            profile=providers.profiles.first(where:{$0.id==profile.id})!
            try await store.select(profile)
            guard let snapshot=await store.snapshot(),snapshot.source=="Mock · fixture-model" else{return false}
            var sent=0
            let result=await generate(context:context,selection:snapshot,forceMeme:false,spicy:false,tip:false,sarcasmLevel:2,store:store){payload,selection in
                sent+=1
                guard selection.apiKey=="fixture-key",selection.profile.baseURL=="https://example.invalid/v1",
                      !payload.messages[0].content.contains("FixtureSecretTitle") else{throw GooseProviderError.invalidResponse}
                return "SAY|Гусь тоже хочет кусочек пиццы."
            }
            guard sent==1,result?.source=="Внешний контекст · Mock · fixture-model" else{return false}
            // Changed key, unchanged profile must still revoke the snapshot.
            try providers.upsert(profile,apiKey:"fixture-key-rotated")
            guard await store.snapshot()==nil,store.selectedID==GooseProviderProfile.apple.id else{return false}
            let stale=await generate(context:context,selection:snapshot,forceMeme:false,spicy:false,tip:false,sarcasmLevel:2,store:store){_,_ in sent+=1;return "Гусь рядом."}
            guard stale==nil,sent==1 else{return false}
            try await store.select(profile)
            guard let beforeChange=await store.snapshot() else{return false}
            try providers.setModel("fixture-model-2",for:profile.id)
            guard await store.snapshot()==nil else{return false}
            let staleModel=await generate(context:context,selection:beforeChange,forceMeme:false,spicy:false,tip:false,sarcasmLevel:2,store:store){_,_ in sent+=1;return "Гусь рядом."}
            guard staleModel==nil,sent==1 else{return false}
            // New store is local independent of selected typed provider.
            providers.select(profile.id)
            let fresh=GooseContextProviderStore(providers:providers,connectedAccount:{fakeAccount})
            guard fresh.selectedID==GooseProviderProfile.apple.id else{return false}
            try providers.setModel("fixture-chat-model",for:GooseProviderProfile.chatGPT.id)
            let chat=providers.profiles.first(where:{$0.kind == .chatgpt})!
            try await store.select(chat)
            guard let chatSnapshot=await store.snapshot(),chatSnapshot.accountID=="fixture-account" else{return false}
            fakeAccount="fixture-other"
            guard await store.snapshot()==nil,store.selectedID==GooseProviderProfile.apple.id else{return false}
            fakeAccount="fixture-account"
            try await store.select(chat)
            guard let inFlight=await store.snapshot() else{return false}
            // Revocation after dispatch must discard the returned remark.
            let discarded=await generate(context:context,selection:inFlight,forceMeme:false,spicy:false,tip:false,sarcasmLevel:2,store:store){_,_ in
                sent+=1;fakeAccount=nil;return "Гусь тоже хочет пиццы."
            }
            return discarded==nil && sent==2 && store.selectedID==GooseProviderProfile.apple.id
        }catch{return false}
    }
}
