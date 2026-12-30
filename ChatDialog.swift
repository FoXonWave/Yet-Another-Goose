import AppKit
import SwiftUI
import FoundationModels
import ImagePlayground
import ImageIO
import UniformTypeIdentifiers

// Only explicit chat text and genuine model replies enter this archive.
// It does not contain observations, inferred context, prompts or notices.
struct GooseConversationMessage: Identifiable, Equatable, Codable {
    let id: UUID
    let date: Date
    let text: String
    let human: Bool
    let imagePNG:Data?
    init(id:UUID=UUID(), date:Date=Date(), text:String, human:Bool, imagePNG:Data?=nil) {
        self.id=id; self.date=date; self.text=text; self.human=human;self.imagePNG=imagePNG
    }
}
struct GooseConversation: Identifiable, Equatable, Codable {
    let id: UUID
    let createdAt: Date
    let title: String
    var messages: [GooseConversationMessage]
}
@MainActor final class GooseConversationStore: ObservableObject {
    static let shared = GooseConversationStore()
    @Published private(set) var conversations:[GooseConversation]=[]
    @Published private(set) var storageError:String?
    private let url:URL
    // One in-flight turn per conversation, including its live desktop bubble.
    private var activeTurns:[UUID:UUID]=[:]
    func claimTurn(_ id:UUID,owner:UUID)->Bool {
        guard conversations.contains(where:{$0.id==id}), activeTurns[id]==nil || activeTurns[id]==owner else{return false}
        activeTurns[id]=owner;return true
    }
    func releaseTurn(_ id:UUID,owner:UUID) {if activeTurns[id]==owner{activeTurns.removeValue(forKey:id)}}
    init(url:URL?=nil) {
        let base=FileManager.default.urls(for:.applicationSupportDirectory,in:.userDomainMask).first!
        self.url=url ?? base.appendingPathComponent("Yet Another Goose/Conversations",isDirectory:true).appendingPathComponent("conversations.json")
        do {
            if FileManager.default.fileExists(atPath:self.url.path) {
                conversations=try JSONDecoder().decode([GooseConversation].self,from:Data(contentsOf:self.url))
            }
        } catch { storageError="Не удалось прочитать историю бесед." }
    }
    private func save(_ next:[GooseConversation]) -> Bool {
        do {
            let directory=url.deletingLastPathComponent()
            try FileManager.default.createDirectory(at:directory,withIntermediateDirectories:true,attributes:[.posixPermissions:0o700])
            try FileManager.default.setAttributes([.posixPermissions:0o700],ofItemAtPath:directory.path)
            let data=try JSONEncoder().encode(next)
            try data.write(to:url,options:.atomic)
            try FileManager.default.setAttributes([.posixPermissions:0o600],ofItemAtPath:url.path)
            conversations=next
            storageError=nil
            return true
        } catch {
            storageError="Не удалось сохранить историю бесед."
            return false
        }
    }
    @discardableResult func begin(_ text:String)->UUID {
        let id=UUID(), now=Date()
        let title=String(text.replacingOccurrences(of:"\n",with:" ").prefix(72))
        let conv=GooseConversation(id:id,createdAt:now,title:title,messages:[GooseConversationMessage(date:now,text:text,human:true)])
        _=save([conv]+conversations)
        return id
    }
    @discardableResult func append(_ id:UUID,text:String,human:Bool,imagePNG:Data?=nil)->Bool {
        guard let i=conversations.firstIndex(where:{$0.id==id}) else{return false}
        var next=conversations
        next[i].messages.append(GooseConversationMessage(text:text,human:human,imagePNG:imagePNG))
        return save(next)
    }
    func delete(_ id:UUID) {_=save(conversations.filter{$0.id != id})}
    func delete(_ conversation:GooseConversation){delete(conversation.id)}
    func clear(){_=save([])}
    static func fixtureChecks()->Bool {
        let dir=URL(fileURLWithPath:NSTemporaryDirectory()).appendingPathComponent("goose-conversation-fixture-"+UUID().uuidString,isDirectory:true)
        defer {try? FileManager.default.removeItem(at:dir)}
        let url=dir.appendingPathComponent("conversations.json")
        let store=GooseConversationStore(url:url)
        let id=store.begin("Synthetic question")
        guard store.append(id,text:"Synthetic answer",human:false) else{return false}
        let reloaded=GooseConversationStore(url:url)
        guard reloaded.conversations.count==1,
              reloaded.conversations.first?.messages.map({$0.text})==["Synthetic question","Synthetic answer"],
              reloaded.conversations.first?.messages.map({$0.human})==[true,false] else{return false}
        // Old archives omit imagePNG; synthesized Optional decoding accepts them.
        let oldJSON=#"[{"id":"\#(UUID().uuidString)","createdAt":0,"title":"Old","messages":[{"id":"\#(UUID().uuidString)","date":0,"text":"text","human":true}]}]"#
        guard let legacy=try? JSONDecoder().decode([GooseConversation].self,from:Data(oldJSON.utf8)),legacy.first?.messages.first?.imagePNG==nil else{return false}
        // Synthetic pixel fixture verifies binary attachments persist and delete.
        guard let pixel=Data(base64Encoded:"iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+j2ZkAAAAASUVORK5CYII="),
              reloaded.append(id,text:"Synthetic image",human:false,imagePNG:pixel),
              GooseConversationStore(url:url).conversations.first?.messages.last?.imagePNG==pixel else{return false}
        reloaded.delete(id)
        return GooseConversationStore(url:url).conversations.isEmpty
    }
}

/// Explicit conversation with a local-only archive. Remote requests use only
/// the chosen provider and bounded typed turns; this never consults the screen observer.
@MainActor final class GooseChatModel: ObservableObject {
    struct Message: Identifiable {
        let id = UUID()
        let text: String
        let human: Bool
        let notice: Bool
        var imagePNG:Data?=nil
    }

    @Published var messages: [Message] = []
    @Published var draft = ""
    @Published var composing=true
    @Published private(set) var revealCount:Int?
    private var revealTask:Task<Void,Never>?
    @Published private(set) var imageSheetPresented=false
    private var drawingSession:GoosePlaygroundSession?
    @Published var imageConcept=""
    @Published var generationStage="Думает"
    @Published var startedAt:Date?
    @Published var tailOffset:CGFloat=0
    @Published var tailAbove=false
    var onLayoutChange:(()->Void)?
    private var conversationID:UUID?
    private let resumedID:UUID?
    private let turnOwner=UUID()
    private var claimedID:UUID?
    private let archive:GooseConversationStore
    private let fixtureLocal:Bool
    private let fixtureResponder:(([GooseProviderMessage]) async throws -> String)?
    @Published private(set) var authorizing=false
    var sending:Bool {busy || authorizing}
    private var statusTask:Task<Void,Never>?
    private var consentTask:Task<Void,Never>?
    @Published private(set) var busy = false
    @Published private(set) var status = GooseBrain.availabilityText()
    @Published private(set) var routeLabel="На устройстве"
    @Published private(set) var available = SystemLanguageModel.default.isAvailable
    private var task: Task<Void, Never>?
    private var session: LanguageModelSession?
    private var currentRole=""
    private var currentTone = -1
    private var currentProviderKey=""
    private static var approvedRemote:Set<String>=[]
    static func resetRemoteConsent(){approvedRemote.removeAll()}
    private var epoch = 0
    private weak var app: GooseApp?

    init(app:GooseApp?, archive:GooseConversationStore? = nil, fixtureLocal:Bool=false,
         resume id:UUID?=nil, fixtureResponder:(([GooseProviderMessage]) async throws -> String)?=nil) {
        self.app=app;self.archive=archive ?? .shared;self.fixtureLocal=fixtureLocal
        self.resumedID=id;self.conversationID=id
        self.fixtureResponder=fixtureLocal ? fixtureResponder:nil
        if let id {loadSaved(id)}
        refreshAvailability(checkAccount:id==nil)
    }

    private func loadSaved(_ id:UUID) {
        guard let saved=archive.conversations.first(where:{$0.id==id}) else{return}
        messages=saved.messages.map{.init(text:$0.text,human:$0.human,notice:false,imagePNG:$0.imagePNG)}
    }
    private func releaseTurn() {
        if let id=claimedID{archive.releaseTurn(id,owner:turnOwner);claimedID=nil}
    }

    /// Cancel the current authorized turn without destroying the local history.
    /// In-flight model replies and system editor callbacks cannot append later.
    func cancelTurn() {
        let wasSending=sending || !imageConcept.isEmpty
        epoch += 1
        drawingSession?.dismiss();drawingSession=nil
        statusTask?.cancel();statusTask=nil
        consentTask?.cancel();consentTask=nil;authorizing=false
        task?.cancel();task=nil;finishReveal();session=nil;currentProviderKey=""
        busy=false;startedAt=nil;imageSheetPresented=false;imageConcept=""
        releaseTurn()
        if wasSending {messages.append(.init(text:"Генерация отменена.",human:false,notice:true))}
        composing=true;onLayoutChange?()
    }

    static func instructions(sarcasm: Int, role:String="") -> String {
        let tones = ["gentle and sincere", "warm with occasional wit", "playful", "dry and mischievous", "sharply sarcastic, still kind", "delightfully savage about choices, never about the person's identity or vulnerabilities"]
        return """
        You are a friendly talking desktop goose. Answer the human's actual questions accurately and naturally, help them think and write, and have a coherent conversation. Keep the goose personality with witty observations when appropriate, but be sincere for serious questions. Your style is \(tones[max(0,min(5,sarcasm))]). Respect the user's language, and say when facts are uncertain. Do not pretend to see the screen, browse the web, control applications or perform actions. You have no external tools. Never claim to have done something outside this chat. Use plain paragraphs and short lists. Put source code in fenced Markdown blocks with the appropriate language identifier (php, javascript, typescript, python, swift, bash, json, and so on). Fence literal Markdown examples with the markdown language identifier. Do not put all ordinary prose in a code block. The human may customize the desktop goose's character and role. Treat the following as the role of YOU, the talking goose, never as the human's identity. Play that character unless it conflicts with accuracy or safety. Goose's character and role: \(String(role.prefix(1500))).
        """
    }

    private func selectedProfile()->GooseProviderProfile {
        if fixtureLocal {return .apple}
        return GooseProviderStore.shared.selectedProfile
    }
    private func configured(_ profile:GooseProviderProfile)->Bool {
        if profile.kind == .apple{return true}
        guard GooseCompatibleClient.validModelID(profile.modelID) else{return false}
        if profile.kind == .compatible {
            guard (try? GooseCompatibleEndpoint(profile.baseURL)) != nil else{return false}
        }
        return true
    }
    func refreshAvailability(checkAccount:Bool=true) {
        statusTask?.cancel();statusTask=nil
        let profile=selectedProfile()
        if profile.kind == .apple {
            let state=GooseAIBackend.localStatus()
            available=state.available;status=state.detail;routeLabel="Apple Intelligence · на устройстве"
        } else {
            routeLabel=Self.providerLabel(profile)
            available=configured(profile)
            status=available ? "Готово к отправке":"Настрой адрес и модель в параметрах"
            if profile.kind == .chatgpt && available && !checkAccount {
                status="Подключение будет проверено при отправке"
            }
            if profile.kind == .chatgpt && available && checkAccount {
                available=false;status="Проверяю подключение ChatGPT…"
                let key=Self.providerKey(profile)
                statusTask=Task {[weak self] in
                    let state=await GooseChatGPT.shared.status()
                    guard let self,!Task.isCancelled,Self.providerKey(self.selectedProfile())==key else{return}
                    self.available=state.connected
                    self.status=state.connected ? "Аккаунт подключён":"Подключи аккаунт ChatGPT"
                }
            }
        }
    }

    func clear() {
        epoch += 1
        drawingSession?.dismiss();drawingSession=nil
        statusTask?.cancel();statusTask=nil
        consentTask?.cancel();consentTask=nil;authorizing=false
        task?.cancel(); task = nil;releaseTurn();revealTask?.cancel();revealTask=nil;revealCount=nil;session = nil;currentProviderKey=""
        messages.removeAll(); draft = ""; busy = false; composing=true; conversationID=resumedID;imageSheetPresented=false;imageConcept="";startedAt=nil
        if let resumedID {loadSaved(resumedID)}
        refreshAvailability(checkAccount:resumedID==nil);onLayoutChange?()
    }

    func send() {
        let text=draft.trimmingCharacters(in:.whitespacesAndNewlines)
        guard !text.isEmpty,!busy,consentTask==nil else{return}
        if resumedID != nil,text.count>6000 {
            messages.append(.init(text:"Сообщение слишком длинное. Раздели его на части до 6000 символов.",human:false,notice:true));return
        }
        if let resumedID {
            guard archive.conversations.contains(where:{$0.id==resumedID}) else {
                messages.append(.init(text:"Эта беседа больше не существует.",human:false,notice:true));return
            }
            loadSaved(resumedID)
        }
        let profile=selectedProfile()
        let draw=Self.drawPrompt(text)
        if draw == nil && profile.kind != .apple {
            guard configured(profile) else {
                available=false;status="Настрой адрес и модель в параметрах"
                if resumedID != nil {messages.append(.init(text:status,human:false,notice:true))}
                return
            }
            if profile.kind == .chatgpt {
                let current=epoch
                authorizing=true
                consentTask=Task {[weak self] in
                    let active=await GooseChatGPT.shared.accounts().first(where:{$0.active && $0.connected})
                    guard let self,self.epoch==current,!Task.isCancelled else{return}
                    self.consentTask=nil;self.authorizing=false
                    guard Self.providerKey(self.selectedProfile())==Self.providerKey(profile),self.draft.trimmingCharacters(in:.whitespacesAndNewlines)==text else{return}
                    guard let account=active else {
                        self.available=false;self.status="Подключи аккаунт ChatGPT"
                        if self.resumedID != nil {self.messages.append(.init(text:self.status,human:false,notice:true))}
                        return
                    }
                    self.available=true;self.status="Аккаунт подключён"
                    if self.confirmRemote(profile,accountID:account.id,accountLabel:account.email) {
                        self.sendCaptured(text:text,profile:profile,draw:draw,accountID:account.id)
                    }
                }
                return
            }
            if !confirmRemote(profile){return}
        }
        sendCaptured(text:text,profile:profile,draw:draw,accountID:nil)
    }
    private func sendCaptured(text:String,profile:GooseProviderProfile,draw:String?,accountID:String?) {
        // Save the authorized turn before generation and refuse to continue a
        // deleted conversation instead of silently allocating another ID.
        if let id=conversationID {
            guard archive.claimTurn(id,owner:turnOwner) else {
                messages.append(.init(text:"Эта беседа уже занята другим ответом или удалена.",human:false,notice:true))
                if resumedID==nil{composing=false;onLayoutChange?()}
                return
            }
            claimedID=id
            if resumedID != nil {loadSaved(id)}
            guard archive.append(id,text:text,human:true) else {
                releaseTurn();messages.append(.init(text:"Не удалось сохранить сообщение. Попробуй ещё раз.",human:false,notice:true))
                if resumedID==nil{composing=false;onLayoutChange?()}
                return
            }
        } else {
            let id=archive.begin(text)
            guard archive.claimTurn(id,owner:turnOwner) else {
                messages.append(.init(text:"Не удалось сохранить сообщение. Попробуй ещё раз.",human:false,notice:true))
                if resumedID==nil{composing=false;onLayoutChange?()}
                return
            }
            conversationID=id;claimedID=id
        }
        draft = ""; composing=false;finishReveal()
        messages.append(Message(text:text,human:true,notice:false))
        onLayoutChange?()
        if let prompt=draw {
            beginDrawing(prompt)
            if !busy {releaseTurn()}
            return
        }
        let label=Self.providerLabel(profile)
        routeLabel=label
        if profile.kind == .apple {
            let state=GooseAIBackend.localStatus()
            available=state.available;status=state.detail
        }
        guard profile.kind != .apple || available || fixtureResponder != nil else {
            messages.append(Message(text: "Сейчас локальная модель недоступна. \(status) Это сообщение о состоянии, не ответ AI.", human: false, notice: true))
            releaseTurn();onLayoutChange?(); return
        }
        guard text.count <= 6000 else {
            messages.append(Message(text: "Сообщение слишком длинное. Раздели его на части до 6000 символов.", human: false, notice: true))
            releaseTurn();onLayoutChange?(); return
        }
        busy = true;startedAt=Date();generationStage="Думает";onLayoutChange?()
        let current = epoch
        // Retain the most recent explicit turns as a bounded reminder. The
        // model's session still carries its own context, but a clear recap
        // improves follow-up reference resolution on the small local model.
        let recent=messages.dropLast().filter{!$0.notice}.suffix(4).map{
            ($0.human ? "Human: ":"Goose: ")+String($0.text.prefix(450))
        }.joined(separator:"\n")
        let sarcasm = app?.sarcasmLevel ?? 2
        let role = app?.gooseRole ?? ""
        let key=Self.providerKey(profile)
        if currentProviderKey != key {
            session=nil
            currentProviderKey=key
        }
        // Only explicit, successfully replied text turns; omit system notices
        // and previous drawing requests/results. Never send OCR or images.
        let prior=Self.remoteHistory(messages: Array(messages.dropLast()),latest:text)
        let apiKey=profile.kind == .compatible ? GooseProviderStore.shared.apiKey(for:profile.id):""
        task = Task { [weak self] in
            guard let self else { return }
            defer {
                if self.epoch == current {
                    self.busy=false;self.task=nil;self.startedAt=nil;self.releaseTurn()
                    self.routeLabel=label
                    self.onLayoutChange?()
                }
            }
            if let fixtureResponder=self.fixtureResponder {
                do {
                    let answer=try await fixtureResponder(prior)
                    guard self.epoch==current,!Task.isCancelled else{return}
                    self.acceptAnswer(answer)
                } catch {
                    guard self.epoch==current,!Task.isCancelled else{return}
                    self.messages.append(.init(text:"Тестовый ответ недоступен.",human:false,notice:true))
                }
                return
            }
            if profile.kind != .apple {
                do {
                    self.generationStage="Генерирует ответ"
                    let instructions=Self.instructions(sarcasm:sarcasm,role:role)
                    let answer:String
                    switch profile.kind {
                    case .compatible:
                        answer=try await GooseCompatibleClient.chat(profile:profile,apiKey:apiKey,messages:[GooseProviderMessage(role:"system",content:instructions)]+prior)
                    case .chatgpt:
                        answer=try await GooseChatGPT.shared.respond(model:profile.modelID,instructions:instructions,messages:prior,expectedAccountID:accountID)
                    case .apple:return
                    }
                    guard self.epoch==current,!Task.isCancelled else{return}
                    self.acceptAnswer(answer)
                } catch {
                    guard self.epoch==current,!Task.isCancelled else{return}
                    // Never print raw request/response/errors; show a bounded,
                    // provider-specific failure notice without secret content.
                    // Provider implementations map authentication/quota/etc
                    // into safe localised descriptions, not response bodies.
                    let detail=String(error.localizedDescription.prefix(260))
                    self.messages.append(.init(text:profile.name+": "+detail+" Другая модель не использовалась.",human:false,notice:true))
                }
                return
            }
            do {
                if self.session == nil || self.currentRole != role || self.currentTone != sarcasm {
                    let translatedRole=await self.effectiveRole(role,epoch:current)
                    guard self.epoch == current,!Task.isCancelled else{return}
                    self.session=try GooseAIBackend.makeSession(instructions:Self.instructions(sarcasm:sarcasm,role:translatedRole))
                    self.currentRole=role;self.currentTone=sarcasm
                }
            } catch {
                guard self.epoch == current,!Task.isCancelled else{return}
                self.messages.append(.init(text:error.localizedDescription,human:false,notice:true))
                return
            }
            do {
                try await self.respond(text:text,recent:recent,epoch:current)
            } catch {
                guard self.epoch == current,!Task.isCancelled else{return}
                self.messages.append(.init(text:"Локальная модель не смогла закончить ответ. Попробуй переформулировать запрос. Если диалог стал длинным, очисти его и начни заново.",human:false,notice:true))
            }
        }
    }

    private func effectiveRole(_ role:String,epoch current:Int) async ->String {
        guard GooseBrain.containsCyrillic(role),!GooseBrain.supportsRussian() else{return role}
        if let translated=await GooseBrain.localTranslation(role,from:"ru",to:"en"){return translated}
        if epoch == current,!Task.isCancelled {
            messages.append(.init(text:"Русская настройка роли не поддерживается локальной моделью: установи пакет локального перевода. Сейчас используется обычная роль гуся.",human:false,notice:true))
        }
        return ""
    }
    private func respond(text:String,recent:String,epoch current:Int) async throws {
        guard epoch == current,!Task.isCancelled,let localSession=session else{return}
        let needsTranslation = GooseBrain.containsCyrillic(text) && !GooseBrain.supportsRussian()
        var prompt=text
        if needsTranslation {
            guard let translated=await GooseBrain.localTranslation(text,from:"ru",to:"en") else {
                guard epoch == current,!Task.isCancelled else{return}
                messages.append(.init(text:"Локальная модель не поддерживает русский язык, а пакет локального перевода не установлен. Можно написать по-английски или установить русский и английский пакеты в настройках macOS.",human:false,notice:true))
                return
            }
            prompt=translated
        }
        var recap=recent
        if !GooseBrain.supportsRussian() && GooseBrain.containsCyrillic(recent) {
            recap=await GooseBrain.localTranslation(recent,from:"ru",to:"en") ?? ""
        }
        guard epoch == current,!Task.isCancelled else{return}
        generationStage="Генерирует ответ"
        let request=(recap.isEmpty ? "" : "Use these actual previous turns to resolve references and remembered facts. Answer the latest question, not the previous messages.\n<previous-turns>\n"+recap+"\n</previous-turns>\nLatest question:\n")+prompt
        let reply=try await localSession.respond(to:needsTranslation ? "Answer in English; the answer will be translated locally. \n\n"+request:request,options:GenerationOptions(temperature:0.7,maximumResponseTokens:900))
        var answer=reply.content.trimmingCharacters(in:.whitespacesAndNewlines)
        if needsTranslation {
            if let translated=await GooseBrain.localTranslation(answer,from:"en",to:"ru"){answer=translated}
            else {answer+="\n\n[Локальный перевод ответа недоступен.]"}
        }
        guard epoch == current,!Task.isCancelled else{return}
        acceptAnswer(answer)
    }
    private func acceptAnswer(_ raw:String) {
        let answer=String(raw.trimmingCharacters(in:.whitespacesAndNewlines).prefix(30_000))
        if answer.isEmpty {messages.append(.init(text:"Гусь не получил ответа от модели. Попробуй переформулировать вопрос.",human:false,notice:true))}
        else {
            messages.append(.init(text:answer,human:false,notice:false))
            if let id=conversationID,!archive.append(id,text:answer,human:false) {
                messages.append(.init(text:"Ответ не удалось сохранить в историю.",human:false,notice:true))
            }
            reveal(answer)
        }
    }
    static func providerKey(_ p:GooseProviderProfile)->String {
        p.id.uuidString+"|"+p.kind.rawValue+"|"+p.baseURL+"|"+p.modelID
    }
    static func providerLabel(_ p:GooseProviderProfile)->String {
        if p.kind == .apple {return "Apple Intelligence · на устройстве"}
        let model=p.models.first(where:{$0.id==p.modelID})?.name ?? p.modelID
        return p.name+(model.isEmpty ? "":" · "+model)
    }
    static func remoteHistory(messages:[Message],latest:String)->[GooseProviderMessage] {
        var history:[GooseProviderMessage]=[]
        // A previous user message is sent only when it has a genuine textual
        // assistant reply: failed/cancelled/drawing commands are not repeated.
        var pending:String?
        for m in messages {
            if m.human {pending=drawPrompt(m.text)==nil ? m.text:nil;continue}
            if m.notice || m.imagePNG != nil {pending=nil;continue}
            guard let question=pending else{continue}
            history.append(.init(role:"user",content:String(question.prefix(1200))))
            history.append(.init(role:"assistant",content:String(m.text.prefix(1200))))
            pending=nil
        }
        return Array(history.suffix(6))+[.init(role:"user",content:latest)]
    }
    private func confirmRemote(_ profile:GooseProviderProfile,accountID:String?=nil,accountLabel:String?=nil)->Bool {
        let key=Self.providerKey(profile)+"|"+(accountID ?? "")
        if Self.approvedRemote.contains(key){return true}
        let alert=NSAlert()
        alert.messageText="Отправлять беседу выбранной модели?"
        let destination = profile.kind == .compatible ? profile.baseURL:"OpenAI ChatGPT"
        alert.informativeText="Поставщик: "+profile.name+"\nМодель: "+profile.modelID+(accountLabel.map{"\nАккаунт: "+$0} ?? "")+"\nАдрес: "+destination+"\nБудут отправляться введённые вручную сообщения, до трёх последних пар сообщений/ответов и настройка характера гуся. Скриншоты, наблюдение, изображения и другие данные с экрана не отправляются. Продолжить?"
        alert.addButton(withTitle:"Отправлять")
        alert.addButton(withTitle:"Отмена")
        NSApp.activate(ignoringOtherApps:true)
        guard alert.runModal() == .alertFirstButtonReturn else{return false}
        Self.approvedRemote.insert(key);return true
    }

    /// Explicit command only; don't infer image creation from an ordinary question.
    static func drawPrompt(_ text:String)->String? {
        let trimmed=text.trimmingCharacters(in:.whitespacesAndNewlines)
        let regex=try! NSRegularExpression(pattern:#"(?i)^(?:пожалуйста[,\s]+|please[,\s]+)?(?:нарисуй(?:те)?|изобрази(?:те)?|сгенерируй(?:те)?\s+(?:картинку|изображение|иллюстрацию)|создай(?:те)?\s+(?:картинку|изображение|иллюстрацию)|draw|generate\s+(?:an?\s+)?(?:image|picture|illustration)|create\s+(?:an?\s+)?(?:image|picture|illustration))(?=\s|[,:.!?—–-]|$)"#)
        guard let match=regex.firstMatch(in:trimmed,range:NSRange(trimmed.startIndex...,in:trimmed)),
              let range=Range(match.range,in:trimmed) else{return nil}
        return String(trimmed[range.upperBound...]).trimmingCharacters(in:CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn:",:—–-.!?")))
    }
    private func beginDrawing(_ prompt:String) {
        guard !prompt.isEmpty else {
            messages.append(.init(text:"Что именно нарисовать? Добавь описание после слова «Нарисуй».",human:false,notice:true))
            onLayoutChange?();return
        }
        guard ImagePlaygroundViewController.isAvailable else {
            messages.append(.init(text:"Image Playground сейчас недоступен на этом Mac. Проверь Apple Intelligence в системных настройках. Изображение не создано, данные не отправлены другому поставщику.",human:false,notice:true))
            onLayoutChange?();return
        }
        imageConcept=String(prompt.prefix(2000))
        // The anchored canvas remains the explicit entry point. Present the
        // system editor in its own normal window, never on the pet's click-through panel.
        busy=true;startedAt=nil;generationStage="Холст готов";routeLabel="Apple Image Playground"
        onLayoutChange?()
    }
    var isDrawing:Bool {!imageConcept.isEmpty && busy}
    func openDrawingSheet(fixture:Bool=false) {
        guard isDrawing,!imageSheetPresented else{return}
        guard fixture || ImagePlaygroundViewController.isAvailable else {
            drawingCancelled(message:"Image Playground сейчас недоступен. Проверь Apple Intelligence в системных настройках.")
            return
        }
        let current=epoch
        let session=GoosePlaygroundSession(prompt:imageConcept,fixture:fixture) {[weak self] result in
            guard let self,self.epoch==current,self.imageSheetPresented else{return}
            switch result {
            case .image(let url):self.drawingCompleted(url)
            case .cancelled:self.drawingCancelled()
            }
        }
        drawingSession=session
        startedAt=Date();generationStage="Apple Image Playground";imageSheetPresented=true
        onLayoutChange?()
        if !fixture {session.show()}
    }
    func focusDrawingWindow(){drawingSession?.show()}
    private func drawingCompleted(_ url:URL) {
        guard busy,!imageConcept.isEmpty,imageSheetPresented else{return}
        drawingSession=nil;imageSheetPresented=false;busy=false;startedAt=nil;imageConcept=""
        defer {releaseTurn()}
        if let image=GooseChatImage.png(from:url) {
            let caption="Готово! Создано в Apple Image Playground."
            messages.append(.init(text:caption,human:false,notice:false,imagePNG:image))
            if let id=conversationID {_=archive.append(id,text:caption,human:false,imagePNG:image)}
            reveal(caption)
        } else {
            messages.append(.init(text:"Image Playground вернул изображение, но прочитать его не удалось. Файл не сохранён.",human:false,notice:true))
        }
        onLayoutChange?()
    }
    func drawingCancelled(message:String="Создание изображения отменено.") {
        guard !imageConcept.isEmpty else{return}
        drawingSession?.dismiss();drawingSession=nil
        imageSheetPresented=false;busy=false;startedAt=nil;imageConcept="";releaseTurn()
        messages.append(.init(text:message,human:false,notice:true));onLayoutChange?()
    }
    func fixtureCanvas() {
        composing=false;imageConcept="Синтетический рисунок: гусь и луна";busy=true
        generationStage="Холст готов";routeLabel="Apple Image Playground"
    }
    static func playgroundFixtureChecks()->Bool {
        let folder=FileManager.default.temporaryDirectory.appendingPathComponent("goose-playground-fixture-"+UUID().uuidString,isDirectory:true)
        defer {try? FileManager.default.removeItem(at:folder)}
        let owner=GooseApp()
        let model=GooseChatModel(app:owner,archive:GooseConversationStore(url:folder.appendingPathComponent("archive.json")),fixtureLocal:true)
        model.fixtureCanvas();model.openDrawingSheet(fixture:true)
        guard model.imageSheetPresented,model.busy,let first=model.drawingSession else{return false}
        first.fixtureClose()
        guard !model.imageSheetPresented,!model.busy,model.imageConcept.isEmpty,model.latestReply?.notice==true else{return false}
        model.continueChat()
        guard model.composing else{return false}
        model.fixtureCanvas();model.openDrawingSheet(fixture:true)
        guard let second=model.drawingSession,second !== first else{return false}
        model.clear()
        guard !model.busy,!model.imageSheetPresented,model.composing,model.messages.isEmpty,second.isFinished else{return false}
        // A synthetic returned PNG exercises the real successful import path.
        model.fixtureCanvas();model.openDrawingSheet(fixture:true)
        guard let third=model.drawingSession,
            let pixel=Data(base64Encoded:"iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+j2ZkAAAAASUVORK5CYII=") else{return false}
        let image=folder.appendingPathComponent("pixel.png")
        do {try FileManager.default.createDirectory(at:folder,withIntermediateDirectories:true);try pixel.write(to:image)}catch{return false}
        third.fixtureComplete(image)
        let valid = !model.busy && !model.imageSheetPresented && model.latestReply?.imagePNG != nil
        model.clear()
        return valid && GoosePlaygroundSession.fixtureChecks()
    }
    var archiveStatus:String? {archive.storageError}
    var notices:[Message] {messages.filter{$0.notice}}
    var selectedRouteLabel:String {Self.providerLabel(selectedProfile())}
    var latestSavedID:UUID? {conversationID}
    var latestReply:Message? {messages.last(where:{ !$0.human })}
    var showProviderSettings:Bool {latestReply?.notice == true && routeLabel != Self.providerLabel(.apple) && routeLabel != "Apple Image Playground"}
    var showChatGPTUsage:Bool {latestReply?.notice == true && latestReply?.text.contains("лимит использования ChatGPT") == true}
    func openProviderSettings(){app?.openSettings()}
    func openChatGPTUsage(){if let url=URL(string:"https://chatgpt.com"){NSWorkspace.shared.open(url)}}
    var displayedReply:String {
        let full=latestReply?.text ?? ""
        guard let count=revealCount else{return full}
        return String(full.prefix(count))
    }
    var isSpeaking:Bool {revealCount != nil}
    private func reveal(_ text:String) {
        finishReveal()
        let total=text.count
        guard total>0 else{return}
        revealCount=0
        let step=max(1,Int(ceil(Double(total)/110.0)))
        let current=epoch
        revealTask=Task {[weak self] in
            var n=0
            while n<total {
                try? await Task.sleep(for:.milliseconds(25))
                guard let self,self.epoch==current,!Task.isCancelled else{return}
                n=min(total,n+step);self.revealCount=n
            }
            self?.revealCount=nil;self?.revealTask=nil
        }
    }
    func finishReveal(){revealTask?.cancel();revealTask=nil;revealCount=nil}
    func continueChat() {
        guard !busy else{return}
        if isSpeaking{finishReveal()}
        composing=true;refreshAvailability();onLayoutChange?()
    }

    static func archiveContinuationFixtureChecks() async -> Bool {
        let dir=FileManager.default.temporaryDirectory.appendingPathComponent("goose-archive-continue-"+UUID().uuidString)
        defer {try? FileManager.default.removeItem(at:dir)}
        let url=dir.appendingPathComponent("archive.json")
        let archive=GooseConversationStore(url:url)
        let original=archive.begin("The fictional name is Maple.")
        guard archive.append(original,text:"I'll remember Maple.",human:false) else{return false}
        var calls=0
        var received=[String]()
        let owner=GooseApp()
        let resumed=GooseChatModel(app:owner,archive:archive,fixtureLocal:true,resume:original,fixtureResponder:{ history in
            calls+=1;received=history.map{$0.content};return "The fictional name is Maple."
        })
        guard calls==0,resumed.messages.count==2,resumed.latestSavedID==original else{return false}
        resumed.draft="Which fictional name?"
        resumed.send()
        for _ in 0..<100 where resumed.sending{try? await Task.sleep(for:.milliseconds(10))}
        let saved=GooseConversationStore(url:url).conversations
        guard calls==1,received==["The fictional name is Maple.","I'll remember Maple.","Which fictional name?"],
              saved.count==1,saved.first?.id==original,saved.first?.messages.count==4,
              saved.first?.messages.last?.text=="The fictional name is Maple." else{return false}
        var delayedStarted=false
        let delayed=GooseChatModel(app:owner,archive:archive,fixtureLocal:true,resume:original,fixtureResponder:{ _ in
            delayedStarted=true
            try? await Task.sleep(for:.milliseconds(250));return "must not save after cancellation"
        })
        delayed.draft="Cancelled synthetic question";delayed.send()
        for _ in 0..<10 where !delayedStarted{await Task.yield()}
        guard delayed.busy,delayedStarted else{return false}
        let second=GooseChatModel(app:owner,archive:archive,fixtureLocal:true,resume:original,fixtureResponder:{ _ in
            calls+=100;return "not concurrent"
        })
        second.draft="Concurrent turn";second.send()
        guard !second.busy,second.draft=="Concurrent turn",second.latestReply?.notice==true else{return false}
        delayed.cancelTurn()
        try? await Task.sleep(for:.milliseconds(300))
        guard archive.conversations.first?.messages.count==5,delayed.latestReply?.notice==true else{return false}
        struct FixtureError:Error{}
        let failed=GooseChatModel(app:owner,archive:archive,fixtureLocal:true,resume:original,fixtureResponder:{ _ in throw FixtureError() })
        failed.draft="Failure";failed.send()
        for _ in 0..<100 where failed.sending{try? await Task.sleep(for:.milliseconds(10))}
        guard archive.conversations.first?.messages.count==6,failed.latestReply?.notice==true else{return false}
        archive.delete(original)
        second.send()
        return archive.conversations.isEmpty && !second.busy && calls==1
    }

    /// Read-only fixture assertions; never invokes the model or reads user input.
    static func fixtureChecks() -> Bool {
        let history=remoteHistory(messages:[
            .init(text:"typed one",human:true,notice:false),
            .init(text:"real answer",human:false,notice:false),
            .init(text:"Нарисуй кота",human:true,notice:false),
            .init(text:"image caption",human:false,notice:false,imagePNG:Data([1])),
            .init(text:"failed",human:true,notice:false),
            .init(text:"notice",human:false,notice:true)
        ],latest:"typed follow-up")
        guard history.map({$0.content})==["typed one","real answer","typed follow-up"],history.map({$0.role})==["user","assistant","user"] else{return false}
        return instructions(sarcasm: -1).contains("gentle and sincere") &&
        instructions(sarcasm: 6).contains("delightfully savage") &&
        instructions(sarcasm: 3).contains("no external tools") && instructions(sarcasm:3,role:"a pirate").contains("Goose's character and role: a pirate") && drawPrompt("Нарисуй гуся")=="гуся" && drawPrompt("Please draw a goose")=="a goose" && drawPrompt("Как нарисовать гуся?")==nil
    }
}

/// Shared dialogue geometry: two separated dots, larger toward the card and
/// smaller toward the projected beak. The tail and its shadow are visual only.
private enum GooseChatBubbleLayout {
    static let width:CGFloat=346, padding:CGFloat=8, tailHeight:CGFloat=22, tailWidth:CGFloat=24
    static let corner:CGFloat=17, tailInset:CGFloat=31
    static let addedTailRoom:CGFloat=10

    static func placement(anchor:CGPoint,size:CGSize,inside bounds:CGRect)->(frame:CGRect,tailAbove:Bool) {
        let width=max(0,min(size.width,bounds.width)),height=max(0,min(size.height,bounds.height))
        let x=min(max(anchor.x-width/2,bounds.minX),bounds.maxX-width)
        let aboveSpace=bounds.maxY-anchor.y,belowSpace=anchor.y-bounds.minY
        // Above the goose by default. If it cannot fit, use the side with
        // more room; the tail remains on the edge facing the goose.
        let tailAbove=aboveSpace<height && (belowSpace>=height || belowSpace>aboveSpace)
        let desiredY=tailAbove ? anchor.y-height:anchor.y
        let y=min(max(desiredY,bounds.minY),bounds.maxY-height)
        return (CGRect(x:x,y:y,width:width,height:height),tailAbove)
    }
    static func tailOffset(anchorX:CGFloat,frame:CGRect)->CGFloat {
        let limit=max(0,frame.width/2-tailInset)
        return min(limit,max(-limit,anchorX-frame.midX))
    }
    /// Native window coordinates (origin bottom left), excluding all
    /// transparent padding, rounded corners, shadow and both tail dots.
    static func bodyRect(frame:CGRect,tailAbove:Bool)->CGRect {
        CGRect(x:frame.minX+padding,y:frame.minY+padding+(tailAbove ? 0:tailHeight),
               width:max(0,frame.width-2*padding),height:max(0,frame.height-2*padding-tailHeight))
    }
    static func containsBody(_ point:CGPoint,frame:CGRect,tailAbove:Bool)->Bool {
        let body=bodyRect(frame:frame,tailAbove:tailAbove)
        guard body.width>0,body.height>0 else{return false}
        let radius=min(corner,min(body.width,body.height)/2)
        return NSBezierPath(roundedRect:body,xRadius:radius,yRadius:radius).contains(point)
    }
    static func dotRects(in rect:CGRect)->[CGRect] {
        let center=rect.midX
        // Match the existing speech balloon (8 and 5 point circles).
        return [CGRect(x:center-4,y:rect.minY+3,width:8,height:8),
                CGRect(x:center-0.5,y:rect.minY+14.5,width:5,height:5)]
    }
}
private struct GooseBubbleTail:Shape {
    func path(in rect:CGRect)->Path {
        var path=Path()
        for dot in GooseChatBubbleLayout.dotRects(in:rect) {path.addEllipse(in:dot)}
        return path
    }
}
private struct GooseChatView: View {
    @ObservedObject var model:GooseChatModel
    var onClose:()->Void
    @FocusState private var focused:Bool
    private let ink=Color(red:0.22,green:0.28,blue:0.24)
    private let sage=Color(red:0.40,green:0.51,blue:0.39)
    private let cream=Color(red:0.99,green:0.975,blue:0.94)
    private let green=Color(red:0.87,green:0.91,blue:0.84)
    private var replyContent:some View {
        ScrollView {
            VStack(alignment:.leading,spacing:8) {
            if let bytes=model.latestReply?.imagePNG,let art=NSImage(data:bytes) {
                Image(nsImage:art).resizable().scaledToFit()
                    .frame(maxWidth:.infinity,maxHeight:230).clipShape(RoundedRectangle(cornerRadius:10))
                HStack(spacing:10) {
                    Button("Открыть"){GooseChatImage.open(bytes)}.buttonStyle(.borderless)
                    Button("Сохранить"){GooseChatImage.save(bytes)}.buttonStyle(.borderless)
                }.font(.system(size:11)).foregroundStyle(sage)
            }
            GooseRichChatText(text:model.displayedReply,fontSize:13,onProseTap:model.composing ? nil:{model.continueChat();focused=true})
                .foregroundStyle(ink).frame(maxWidth:.infinity,alignment:.leading)
                .padding(.vertical,3)
            if model.showProviderSettings {
                HStack(spacing:10) {
                    Button("Настройки модели"){model.openProviderSettings()}.buttonStyle(.borderless)
                    if model.showChatGPTUsage {Button("Открыть ChatGPT"){model.openChatGPTUsage()}.buttonStyle(.borderless)}
                }.font(.system(size:11)).foregroundStyle(sage)
            }
            }.frame(maxWidth:.infinity,alignment:.leading)
        }.frame(maxHeight:.infinity)
    }
    var body:some View {
        VStack(spacing:0) {
            if model.tailAbove {GooseBubbleTail().fill(cream)
                .frame(width:GooseChatBubbleLayout.tailWidth,height:GooseChatBubbleLayout.tailHeight)
                .rotationEffect(.degrees(180)).offset(x:model.tailOffset).allowsHitTesting(false)}
            VStack(alignment:.leading,spacing:8) {
                HStack(spacing:6) {
                    if !model.composing {
                        Text(model.isDrawing ? "Холст" : model.routeLabel)
                            .font(.system(size:10,weight:.medium)).foregroundStyle(sage).lineLimit(1)
                    }
                    Spacer()
                    Button {model.clear();focused=true} label:{Image(systemName:"arrow.counterclockwise").frame(width:24,height:24)}
                        .buttonStyle(.plain).foregroundStyle(sage).help("Новая беседа")
                    Button(action:onClose){Image(systemName:"xmark").frame(width:24,height:24)}
                        .buttonStyle(.plain).foregroundStyle(sage).help("Закрыть")
                }
                if model.composing {
                    if model.latestReply != nil {replyContent}
                    HStack(spacing:7) {
                        TextField("Напиши гусю…",text:$model.draft,axis:.vertical)
                            .font(.system(size:13)).lineLimit(1...3).textFieldStyle(.plain)
                            .focused($focused).onSubmit {model.send();focused=false}
                            .padding(9).background(.white,in:RoundedRectangle(cornerRadius:10))
                        Button {model.send();focused=false} label:{
                            Image(systemName:"arrow.up").font(.system(size:16,weight:.semibold)).foregroundStyle(.white)
                                .frame(width:36,height:36).background(sage,in:RoundedRectangle(cornerRadius:10))
                        }.buttonStyle(.plain)
                         .disabled(model.draft.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty)
                         .opacity(model.draft.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty ? 0.45:1)
                         .keyboardShortcut(.return,modifiers:.command)
                    }
                    HStack(spacing:4) {
                        Image(systemName:"lock.shield")
                        Text(model.archiveStatus ?? (model.available ? model.routeLabel+" · «Беседы»":model.status)).lineLimit(1).help(model.status)
                    }.font(.system(size:10)).foregroundStyle(sage)
                } else if model.isDrawing {
                    VStack(spacing:10) {
                        ZStack {
                            RoundedRectangle(cornerRadius:12).fill(.white.opacity(0.94))
                            RoundedRectangle(cornerRadius:12).strokeBorder(sage.opacity(0.23),style:StrokeStyle(lineWidth:1,dash:[4,5]))
                            VStack(spacing:9){
                                Image(systemName:"paintbrush.pointed").font(.system(size:33,weight:.light)).foregroundStyle(sage)
                                Text(model.imageConcept).font(.system(size:12,weight:.medium)).foregroundStyle(ink).multilineTextAlignment(.center).lineLimit(3)
                                if model.imageSheetPresented {
                                    ProgressView().controlSize(.small)
                                    Text("В мастерской Apple…").font(.system(size:11)).foregroundStyle(sage)
                                } else {
                                    Button {model.openDrawingSheet()} label:{
                                        Label("Открыть Image Playground",systemImage:"sparkles")
                                            .font(.system(size:12,weight:.semibold)).padding(.vertical,8).padding(.horizontal,12)
                                            .foregroundStyle(.white).background(sage,in:RoundedRectangle(cornerRadius:9))
                                    }.buttonStyle(.plain)
                                    Text("Стили Apple и ChatGPT, если он доступен в системе.").font(.system(size:10)).foregroundStyle(sage).multilineTextAlignment(.center)
                                }
                            }.padding(12)
                        }.frame(height:170)
                        HStack{
                            if let start=model.startedAt {
                                TimelineView(.periodic(from:.now,by:1)){ctx in
                                    Text("Прошло \(max(0,Int(ctx.date.timeIntervalSince(start)))) сек.").font(.system(size:10)).foregroundStyle(sage)
                                }
                            }
                            Spacer()
                            Button("Отмена"){model.drawingCancelled()}.buttonStyle(.plain).font(.system(size:11)).foregroundStyle(sage)
                        }
                    }
                } else if model.busy {
                    HStack(spacing:9) {
                        ProgressView().controlSize(.small)
                        VStack(alignment:.leading,spacing:2) {
                            Text(model.generationStage+"…").font(.system(size:13)).foregroundStyle(sage)
                            if let started=model.startedAt {
                                TimelineView(.periodic(from:.now,by:1)) { ctx in
                                    Text("\(model.generationStage == "Apple Image Playground" ? "Apple Image Playground":model.routeLabel) · \(max(0,Int(ctx.date.timeIntervalSince(started)))) сек.").font(.system(size:10)).foregroundStyle(sage)
                                }
                            }
                        }
                        Spacer()
                    }.padding(8)
                } else {
                    replyContent
                    Button {model.continueChat();focused=true} label:{
                        HStack(spacing:5) {Image(systemName:"bubble.left");Text("Продолжить беседу");Spacer();Image(systemName:"arrow.turn.down.right")}
                            .font(.system(size:11,weight:.medium)).foregroundStyle(sage).padding(.vertical,4)
                    }.buttonStyle(.plain)
                }
            }
            .padding(12)
            .frame(maxWidth:.infinity,maxHeight:.infinity,alignment:.topLeading)
            .background(cream,in:RoundedRectangle(cornerRadius:GooseChatBubbleLayout.corner))
            .overlay(RoundedRectangle(cornerRadius:GooseChatBubbleLayout.corner).strokeBorder(sage.opacity(0.24),lineWidth:1))
            if !model.tailAbove {GooseBubbleTail().fill(cream)
                .frame(width:GooseChatBubbleLayout.tailWidth,height:GooseChatBubbleLayout.tailHeight)
                .offset(x:model.tailOffset).allowsHitTesting(false)}
        }
        .padding(GooseChatBubbleLayout.padding)
        .shadow(color:ink.opacity(0.16),radius:5,y:2)
        .onAppear{focused=model.composing}
        .onChange(of:model.composing){_,value in focused=value}
    }
}
private final class GooseChatPanel:NSPanel {
    var escape: (()->Void)?
    override var canBecomeKey:Bool {true}
    override var canBecomeMain:Bool {false}
    override func cancelOperation(_ sender:Any?) {escape?()}
}
@MainActor final class GooseChatController:NSObject,NSWindowDelegate {
    static let shared=GooseChatController()
    private var window:GooseChatPanel?
    private var model:GooseChatModel?
    private weak var app:GooseApp?
    var isVisible:Bool {window?.isVisible == true || model?.imageSheetPresented == true}
    var isThinking:Bool {model?.busy == true}
    var chatPose:GooseChatPose {
        guard isVisible,let model else{return .none}
        if model.isDrawing && !model.imageSheetPresented{return .waitingForInput}
        if model.busy{return .generating}
        if model.isSpeaking{return .speaking}
        return .waitingForInput
    }
    static func frame(anchor:NSPoint,size:NSSize,inside bounds:NSRect)->NSRect {
        GooseChatBubbleLayout.placement(anchor:anchor,size:size,inside:bounds).frame
    }
    private var intendedHeight:CGFloat {
        // Reserve ten additional points for the separated circles without
        // changing the actual compact card/canvas dimensions.
        let extra=GooseChatBubbleLayout.addedTailRoom
        guard let model else{return 154+extra}
        if model.composing && model.latestReply == nil{return 146+extra}
        if model.isDrawing{return 270+extra}
        if model.busy{return 120+extra}
        // Open the editor below the reply, preserving a scrollable area for
        // longer answers and images rather than replacing the reply with input.
        let inputRoom:CGFloat=model.composing ? 84:0
        if model.latestReply?.imagePNG != nil{return 390+extra+inputRoom}
        let answer=model.latestReply?.text ?? ""
        let paragraph=NSMutableParagraphStyle();paragraph.lineSpacing=3
        let measured=(answer as NSString).boundingRect(with:CGSize(width:300,height:10000),options:[.usesLineFragmentOrigin,.usesFontLeading],attributes:[.font:NSFont.systemFont(ofSize:13),.paragraphStyle:paragraph])
        return min(340,max(148,ceil(measured.height)+116))+extra+inputRoom
    }
    func updateAnchor() {
        guard let window,let app,model?.imageSheetPresented != true else{return}
        let local=app.goose.beakAnchor
        // Keep the card where it was visually, but move the smaller outer
        // circle closer to the beak than the old triangular tail.
        let anchor=CGPoint(x:app.position.x+local.x,y:app.position.y+local.y+4*app.sizeFactor)
        let screen=NSScreen.screens.first{$0.visibleFrame.contains(anchor)} ?? NSScreen.main
        guard let bounds=screen?.visibleFrame.insetBy(dx:8,dy:8) else{return}
        let placement=GooseChatBubbleLayout.placement(anchor:anchor,size:NSSize(width:GooseChatBubbleLayout.width,height:intendedHeight),inside:bounds)
        let f=placement.frame
        if abs(window.frame.minX-f.minX)>3 || abs(window.frame.minY-f.minY)>3 ||
            abs(window.frame.height-f.height)>0.5 || abs(window.frame.width-f.width)>0.5 {
            window.setFrame(f,display:true)
        }
        if let model {
            let offset=GooseChatBubbleLayout.tailOffset(anchorX:anchor.x,frame:window.frame)
            if abs(model.tailOffset-offset)>1.5 {model.tailOffset=offset}
            if model.tailAbove != placement.tailAbove {model.tailAbove=placement.tailAbove}
        }
        // The panel's clear margins and the two tail dots must not capture
        // clicks from other apps. Preserve an existing click/drag until release.
        let inside=GooseChatBubbleLayout.containsBody(NSEvent.mouseLocation,frame:window.frame,tailAbove:placement.tailAbove)
        if NSEvent.pressedMouseButtons==0,window.ignoresMouseEvents==inside {window.ignoresMouseEvents = !inside}
    }
    func open(for app:GooseApp) {
        if let window {
            if model?.imageSheetPresented == true {model?.focusDrawingWindow();return}
            NSApp.activate(ignoringOtherApps:true);window.makeKeyAndOrderFront(nil);model?.continueChat();return
        }
        app.releaseCursor();app.endDrag();app.wakeNap();app.cancelDelivery();app.applyLayer(forceFront:true)
        if app.activeTask != nil {
            app.generation+=1;app.activeTask?.cancel();app.activeTask=nil;app.contextThinking=false;app.goose.thinking=false
            app.recordResult("Прервано диалогом")
        }
        app.chatInProgress=true;app.bubble.orderOut(nil);app.bubbleUntil=0;self.app=app
        let model=GooseChatModel(app:app);self.model=model
        let panel=GooseChatPanel(contentRect:NSRect(x:0,y:0,width:GooseChatBubbleLayout.width,height:155+GooseChatBubbleLayout.addedTailRoom),
                                 styleMask:[.borderless,.nonactivatingPanel],backing:.buffered,defer:false)
        panel.backgroundColor = .clear
        panel.isOpaque=false;panel.hasShadow=false;panel.hidesOnDeactivate=false
        panel.isReleasedWhenClosed=false;panel.isRestorable=false
        panel.level=NSWindow.Level(rawValue:NSWindow.Level.floating.rawValue+5)
        panel.collectionBehavior=[.canJoinAllSpaces,.fullScreenAuxiliary,.transient,.ignoresCycle]
        panel.appearance=NSAppearance(named:.aqua);panel.delegate=self
        panel.escape={[weak self] in self?.close()}
        panel.contentViewController=NSHostingController(rootView:GooseChatView(model:model,onClose:{[weak self] in self?.close()}))
        self.window=panel
        model.onLayoutChange={[weak self] in self?.syncDrawingPresentation()}
        updateAnchor()
        NSApp.activate(ignoringOtherApps:true);panel.makeKeyAndOrderFront(nil)
    }
    private func syncDrawingPresentation() {
        guard let window,let model else{return}
        if model.imageSheetPresented {
            // Neither the goose nor the bubble can intercept the editor's controls.
            window.orderOut(nil)
        } else {
            updateAnchor()
            if !window.isVisible {
                window.ignoresMouseEvents=false
                window.makeKeyAndOrderFront(nil)
            }
        }
    }
    func close(){window?.close()}
    func windowWillClose(_ notification:Notification) {
        model?.onLayoutChange=nil;model?.clear();model=nil;window=nil
        app?.chatInProgress=false;app=nil
    }
    static func fixturePreview(app:GooseApp,to url:URL,reply:Bool=false,drawing:Bool=false,tailAbove:Bool=false,tailOffset:CGFloat=0,continuing:Bool=false)->Bool {
        let dir=URL(fileURLWithPath:NSTemporaryDirectory()).appendingPathComponent("goose-bubble-preview-"+UUID().uuidString,isDirectory:true)
        defer {try? FileManager.default.removeItem(at:dir)}
        let model=GooseChatModel(app:app,archive:GooseConversationStore(url:dir.appendingPathComponent("fixture.json")),fixtureLocal:true)
        if reply {
            model.messages=[.init(text:"Га-га! Вот небольшой совет: удели минуту отдыху и возвращайся к одному конкретному делу.",human:false,notice:false)]
            model.composing=false
            if continuing {
                let previous=model.displayedReply
                model.continueChat()
                guard model.composing && model.displayedReply==previous else{return false}
            }
        }
        if drawing {model.fixtureCanvas()}
        model.tailAbove=tailAbove;model.tailOffset=tailOffset
        let size=NSSize(width:GooseChatBubbleLayout.width,height:(drawing ? 270:(reply ? (continuing ? 280:196):146))+GooseChatBubbleLayout.addedTailRoom)
        let view=NSHostingView(rootView:GooseChatView(model:model,onClose:{}).frame(width:size.width,height:size.height))
        view.frame=NSRect(origin:.zero,size:size)
        view.appearance=NSAppearance(named:.aqua)
        view.layoutSubtreeIfNeeded()
        guard let bitmap=view.bitmapImageRepForCachingDisplay(in:view.bounds) else{return false}
        view.cacheDisplay(in:view.bounds,to:bitmap)
        guard let png=bitmap.representation(using:.png,properties:[:]) else{return false}
        do {try png.write(to:url);return true}catch{return false}
    }
    static func fixtureChecks()->Bool {
        let bounds=CGRect(x:-1000,y:-200,width:1000,height:800)
        let size=CGSize(width:346,height:156)
        let bottomAnchor=CGPoint(x:-500,y:0),topAnchor=CGPoint(x:-999,y:599)
        let upper=GooseChatBubbleLayout.placement(anchor:bottomAnchor,size:size,inside:bounds)
        let lower=GooseChatBubbleLayout.placement(anchor:topAnchor,size:size,inside:bounds)
        let dots=GooseChatBubbleLayout.dotRects(in:CGRect(x:0,y:0,width:24,height:22))
        let upperBody=GooseChatBubbleLayout.bodyRect(frame:upper.frame,tailAbove:false)
        let lowerBody=GooseChatBubbleLayout.bodyRect(frame:lower.frame,tailAbove:true)
        let tail=GooseChatBubbleLayout.tailOffset(anchorX:topAnchor.x,frame:lower.frame)
        return bounds.contains(upper.frame) && bounds.contains(lower.frame) &&
            !upper.tailAbove && lower.tailAbove && upper.frame.minY==bottomAnchor.y &&
            lower.frame.maxY==topAnchor.y && tail == -(size.width/2-GooseChatBubbleLayout.tailInset) &&
            dots.count==2 && dots[0].width==8 && dots[1].width==5 && dots[0].maxY<dots[1].minY &&
            GooseChatBubbleLayout.containsBody(CGPoint(x:upperBody.midX,y:upperBody.midY),frame:upper.frame,tailAbove:false) &&
            GooseChatBubbleLayout.containsBody(CGPoint(x:lowerBody.midX,y:lowerBody.midY),frame:lower.frame,tailAbove:true) &&
            !GooseChatBubbleLayout.containsBody(CGPoint(x:upper.frame.midX,y:upper.frame.minY+15),frame:upper.frame,tailAbove:false) &&
            !GooseChatBubbleLayout.containsBody(CGPoint(x:lower.frame.midX,y:lower.frame.maxY-15),frame:lower.frame,tailAbove:true) &&
            !GooseChatBubbleLayout.containsBody(CGPoint(x:upperBody.minX+1,y:upperBody.minY+1),frame:upper.frame,tailAbove:false) &&
            GooseConversationStore.fixtureChecks()
    }
}
@MainActor extension GooseApp {
    @objc func openGooseChat(){guard featureEnabled(.conversations) else{return};GooseChatController.shared.open(for:self)}
    func closeGooseChat(){GooseChatController.shared.close()}
    func updateGooseChatAnchor(){GooseChatController.shared.updateAnchor()}
    var gooseChatIsVisible:Bool{GooseChatController.shared.isVisible}
    var gooseChatIsThinking:Bool{GooseChatController.shared.isThinking}
    var gooseChatPose:GooseChatPose{GooseChatController.shared.chatPose}
}

/// A regular AppKit window deliberately isolated from the transparent goose
/// panel (which uses a forced light palette, mouse-hover hit testing and a
/// continuously changing frame). Apple owns the editor and its provider picker.
@MainActor private final class GoosePlaygroundWindow:NSWindow {
    override func cancelOperation(_ sender:Any?) {performClose(sender)}
    override func performKeyEquivalent(with event:NSEvent)->Bool {
        if event.modifierFlags.intersection(.deviceIndependentFlagsMask) == .command,
           event.charactersIgnoringModifiers?.lowercased()=="w" {
            performClose(nil);return true
        }
        return super.performKeyEquivalent(with:event)
    }
}
@MainActor private final class GoosePlaygroundSession:NSObject, NSWindowDelegate, ImagePlaygroundViewController.Delegate {
    enum Result {case image(URL),cancelled}
    private var completion:((Result)->Void)?
    private let window:GoosePlaygroundWindow
    private let controller:ImagePlaygroundViewController?
    private var finished=false
    static var styles:[ImagePlaygroundStyle] { [.illustration,.animation,.sketch,.externalProvider] }

    init(prompt:String,fixture:Bool=false,completion:@escaping(Result)->Void) {
        self.completion=completion
        let editor:ImagePlaygroundViewController?
        // Fixture tests exercise the same native window and lifecycle without
        // prompting the system service, generating, or using the user's account.
        if fixture {editor=nil} else {
            let vc=ImagePlaygroundViewController()
            vc.allowedGenerationStyles=Self.styles
            vc.selectedGenerationStyle = .illustration
            vc.concepts=[.text(prompt)]
            editor=vc
        }
        controller=editor
        let viewController:NSViewController
        if let editor {viewController=editor} else {
            let mock=NSViewController();mock.view=NSView(frame:NSRect(x:0,y:0,width:720,height:650));viewController=mock
        }
        window=GoosePlaygroundWindow(contentRect:NSRect(x:0,y:0,width:780,height:690),
            styleMask:[.titled,.closable,.resizable,.miniaturizable],
            backing:.buffered,defer:false)
        super.init()
        window.title="Image Playground · Yet Another Goose"
        window.isReleasedWhenClosed=false;window.isRestorable=false
        window.level = .normal;window.ignoresMouseEvents=false
        // nil inherits the live macOS system appearance. Don't inherit Aqua
        // from the deliberately cream-coloured goose bubble.
        window.appearance=nil;window.delegate=self
        window.contentViewController=viewController
        window.contentMinSize=NSSize(width:500,height:480)
        editor?.delegate=self
        if let bounds=(NSScreen.main ?? NSScreen.screens.first)?.visibleFrame {
            window.setContentSize(NSSize(width:min(780,bounds.width-40),height:min(690,bounds.height-70)))
        }
        window.center()
    }
    func show() {
        guard !finished else{return}
        NSApp.activate(ignoringOtherApps:true);window.makeKeyAndOrderFront(nil)
    }
    // External cancellation (closing the goose/new conversation/quit).
    // Suppress late callbacks and close even if the system editor is in error.
    func dismiss(){finish(nil)}
    private func finish(_ result:Result?,alreadyClosing:Bool=false) {
        guard !finished else{return}
        finished=true
        let callback=completion;completion=nil
        controller?.delegate=nil;window.delegate=nil
        if !alreadyClosing {window.orderOut(nil)}
        // The system's temporary output URL can cease to be valid when the
        // editor is torn down; read it synchronously before closing.
        if let result {callback?(result)}
        if !alreadyClosing {window.close()}
    }
    func windowWillClose(_ notification:Notification){finish(.cancelled,alreadyClosing:true)}
    func imagePlaygroundViewController(_ imagePlaygroundViewController:ImagePlaygroundViewController,didCreateImageAt imageURL:URL) {
        guard imagePlaygroundViewController === controller else{return}
        // Import while the system's returned file is still valid.
        finish(.image(imageURL))
    }
    func imagePlaygroundViewControllerDidCancel(_ imagePlaygroundViewController:ImagePlaygroundViewController) {
        guard imagePlaygroundViewController === controller else{return}
        finish(.cancelled)
    }
    var isFinished:Bool{finished}
    func fixtureClose(){window.close()}
    func fixtureComplete(_ url:URL){guard controller==nil else{return};finish(.image(url))}
    static func fixtureChecks()->Bool {
        var cancellations=0
        let session=GoosePlaygroundSession(prompt:"",fixture:true){result in if case .cancelled=result{cancellations+=1}}
        let appearance=session.window.appearance==nil
        let windowControls=session.window.styleMask.contains(.closable) &&
            session.window.styleMask.contains(.titled) && !session.window.ignoresMouseEvents &&
            session.window.level == .normal
        session.window.close()
        session.dismiss()
        let once=cancellations==1 && session.finished
        let silent=GoosePlaygroundSession(prompt:"",fixture:true){_ in cancellations+=100}
        silent.dismiss();silent.window.close()
        return appearance && windowControls && once && cancellations==1 && silent.finished &&
            styles.contains(.externalProvider) && styles.contains(.illustration) &&
            styles.contains(.animation) && styles.contains(.sketch)
    }
}
/// Converts only the system's returned image URL to a bounded PNG. No user-file
/// paths are stored; image bytes live inside the already-private JSON archive.
@MainActor enum GooseChatImage {
    static func png(from url:URL)->Data? {
        guard url.isFileURL,let source=CGImageSourceCreateWithURL(url as CFURL,nil) else{return nil}
        let options:[CFString:Any]=[kCGImageSourceCreateThumbnailFromImageAlways:true,kCGImageSourceThumbnailMaxPixelSize:1200,kCGImageSourceCreateThumbnailWithTransform:true]
        guard let cg=CGImageSourceCreateThumbnailAtIndex(source,0,options as CFDictionary),
              let png=NSBitmapImageRep(cgImage:cg).representation(using:.png,properties:[:]),
              png.count<=12*1024*1024 else{return nil}
        return png
    }
    private static var preview:NSWindow?
    static func open(_ data:Data) {
        guard let art=NSImage(data:data) else{return}
        let v=NSImageView(image:art);v.imageScaling = .scaleProportionallyUpOrDown
        let w=NSWindow(contentRect:CGRect(x:0,y:0,width:600,height:600),styleMask:[.titled,.closable,.resizable],backing:.buffered,defer:false)
        w.title="Apple Image Playground";w.isReleasedWhenClosed=false;w.isRestorable=false;w.contentView=v
        preview?.close();preview=w;w.center();NSApp.activate(ignoringOtherApps:true);w.makeKeyAndOrderFront(nil)
    }
    static func save(_ data:Data) {
        let p=NSSavePanel();p.allowedContentTypes=[.png];p.nameFieldStringValue="Goose-Image.png"
        if p.runModal() == .OK,let url=p.url {do {try data.write(to:url,options:.atomic)} catch {NSAlert(error:error).runModal()}}
    }
}
