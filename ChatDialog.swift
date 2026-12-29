import AppKit
import SwiftUI
import FoundationModels

/// An explicit, RAM-only conversation. Never consults the screen observer,
/// network meme provider or activity logs. Nothing is written to preferences.
@MainActor final class GooseChatModel: ObservableObject {
    struct Message: Identifiable {
        let id = UUID()
        let text: String
        let human: Bool
        let notice: Bool
    }

    @Published var messages: [Message] = []
    @Published var draft = ""
    @Published private(set) var busy = false
    @Published private(set) var status = GooseBrain.availabilityText()
    @Published private(set) var available = SystemLanguageModel.default.isAvailable
    private var task: Task<Void, Never>?
    private var session: LanguageModelSession?
    private var currentRole=""
    private var currentTone = -1
    private var epoch = 0
    private weak var app: GooseApp?

    init(app: GooseApp) { self.app = app }

    static func instructions(sarcasm: Int, role:String="") -> String {
        let tones = ["gentle and sincere", "warm with occasional wit", "playful", "dry and mischievous", "sharply sarcastic, still kind", "delightfully savage about choices, never about the person's identity or vulnerabilities"]
        return """
        You are a friendly talking desktop goose. Answer the human's actual questions accurately and naturally, help them think and write, and have a coherent conversation. Keep the goose personality with witty observations when appropriate, but be sincere for serious questions. Your style is \(tones[max(0,min(5,sarcasm))]). Respect the user's language, and say when facts are uncertain. Do not pretend to see the screen, browse the web, control applications or perform actions. You have no external tools. Never claim to have done something outside this chat. Use plain paragraphs, short lists, and code blocks where useful. The user may customize your role; act on that preference unless it conflicts with accuracy or safety. User's role: \(String(role.prefix(1500))).
        """
    }

    func refreshAvailability() {
        available = SystemLanguageModel.default.isAvailable
        status = GooseBrain.availabilityText()
    }

    func clear() {
        epoch += 1
        task?.cancel(); task = nil; session = nil
        messages.removeAll(); draft = ""; busy = false
        refreshAvailability()
    }

    func send() {
        let text = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, !busy else { return }
        draft = ""
        messages.append(Message(text: text, human: true, notice: false))
        refreshAvailability()
        guard available else {
            messages.append(Message(text: "Сейчас я не могу ответить через Apple Intelligence. \(status). Проверь «Системные настройки → Apple Intelligence и Siri», а затем попробуй ещё раз. Это сообщение о состоянии, не ответ AI.", human: false, notice: true))
            return
        }
        guard text.count <= 6000 else {
            messages.append(Message(text: "Сообщение слишком длинное для локальной модели. Раздели его на части до 6000 символов.", human: false, notice: true))
            return
        }
        busy = true
        let current = epoch
        let sarcasm = app?.sarcasmLevel ?? 2
        let role = app?.gooseRole ?? ""
        task = Task { [weak self] in
            guard let self else { return }
            defer {
                if self.epoch == current { self.busy = false; self.task = nil; self.refreshAvailability() }
            }
            let needsTranslation = GooseBrain.containsCyrillic(text) && !GooseBrain.supportsRussian()
            var prompt = text
            if needsTranslation {
                guard let translated = await GooseBrain.localTranslation(text, from: "ru", to: "en") else {
                    guard self.epoch == current, !Task.isCancelled else { return }
                    self.messages.append(Message(text: "Локальная модель не поддерживает русский язык, а пакет локального перевода не установлен. Можно написать по-английски или установить русский и английский пакеты в настройках macOS. Никакие данные не отправлены наружу.", human: false, notice: true))
                    return
                }
                prompt = translated
            }
            guard self.epoch == current, !Task.isCancelled else { return }
            if self.session == nil || self.currentRole != role || self.currentTone != sarcasm {
                self.currentRole=role;self.currentTone=sarcasm
                self.session = LanguageModelSession(model: SystemLanguageModel.default, instructions: Self.instructions(sarcasm: sarcasm,role:role))
            }
            let localSession = self.session!
            do {
                let reply = try await localSession.respond(
                    to: needsTranslation ? "Answer this in English; the answer will be translated locally. \n\n" + prompt : prompt,
                    options: GenerationOptions(temperature: 0.7, maximumResponseTokens: 900)
                )
                var answer = reply.content.trimmingCharacters(in: .whitespacesAndNewlines)
                if needsTranslation {
                    if let translated = await GooseBrain.localTranslation(answer, from: "en", to: "ru") {
                        answer = translated
                    } else {
                        answer += "\n\n[Локальный перевод ответа недоступен.]"
                    }
                }
                guard self.epoch == current, !Task.isCancelled else { return }
                if answer.isEmpty {
                    self.messages.append(Message(text: "Гусь не получил ответа от модели. Попробуй переформулировать вопрос.", human: false, notice: true))
                } else {
                    self.messages.append(Message(text: answer, human: false, notice: false))
                }
            } catch {
                guard self.epoch == current, !Task.isCancelled else { return }
                self.messages.append(Message(text: "Локальная модель не смогла закончить ответ. Попробуй переформулировать запрос. Если диалог стал длинным, очисти его и начни заново.", human: false, notice: true))
            }
        }
    }

    /// Read-only fixture assertions; never invokes the model or reads user input.
    static func fixtureChecks() -> Bool {
        instructions(sarcasm: -1).contains("gentle and sincere") &&
        instructions(sarcasm: 6).contains("delightfully savage") &&
        instructions(sarcasm: 3).contains("no external tools")
    }
}

private struct GooseChatView: View {
    @ObservedObject var model: GooseChatModel
    var onClose: () -> Void
    @FocusState private var focused: Bool
    private let ink = Color(red: 0.22, green: 0.28, blue: 0.24)
    private let sage = Color(red: 0.40, green: 0.51, blue: 0.39)
    private let cream = Color(red: 0.98, green: 0.965, blue: 0.93)
    private let green = Color(red: 0.87, green: 0.91, blue: 0.84)
    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                Text("🪿").font(.system(size: 32))
                    .frame(width: 54, height: 54)
                    .background(green, in: RoundedRectangle(cornerRadius: 16))
                VStack(alignment: .leading, spacing: 5) {
                    Text("Поболтаем?").font(.system(size: 21, weight: .semibold, design: .rounded)).foregroundStyle(ink)
                    HStack(spacing: 5) {
                        Circle().fill(model.available ? sage : Color.orange).frame(width: 7, height: 7)
                        Text(model.status).font(.system(size: 11)).foregroundStyle(sage)
                    }
                }
                Spacer()
                Button { model.clear(); focused = true } label: { Image(systemName:"trash").font(.system(size:14,weight:.medium)).frame(width:32,height:32) }
                    .buttonStyle(.borderless).foregroundStyle(sage).help("Очистить диалог")
                Button(action:onClose) { Image(systemName:"xmark").font(.system(size:14,weight:.semibold)).frame(width:32,height:32) }
                    .buttonStyle(.borderless).foregroundStyle(sage).help("Закрыть")
            }.padding(20)
            Rectangle().fill(sage.opacity(0.16)).frame(height: 1)
            ScrollViewReader { reader in
                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        if model.messages.isEmpty {
                            VStack(alignment:.leading,spacing:9) {
                                Text("Га-га!").font(.system(size:19,weight:.semibold,design:.rounded))
                                Text("Спрашивай что угодно: можешь попросить совета, рассказать что-нибудь или просто поболтать.").font(.system(size:14)).lineSpacing(3)
                            }.foregroundStyle(ink).padding(17)
                                .background(.white.opacity(0.85),in:RoundedRectangle(cornerRadius:16))
                        }
                        ForEach(model.messages) { message in
                            HStack(alignment: .top, spacing: 8) {
                                if message.human { Spacer(minLength:30) }
                                else { Text(message.notice ? "ⓘ" : "🪿").font(.system(size:16)).frame(width:25,height:25) }
                                Text(message.text).font(.system(size:14)).textSelection(.enabled)
                                    .foregroundStyle(ink).lineSpacing(3)
                                    .padding(12)
                                    .background(message.notice ? Color.orange.opacity(0.12) : (message.human ? green : .white.opacity(0.95)),in:RoundedRectangle(cornerRadius:14))
                                if !message.human { Spacer(minLength:30) }
                            }.id(message.id)
                        }
                        if model.busy {
                            HStack(spacing:8) {
                                ProgressView().controlSize(.small)
                                Text("Гусь задумался…").font(.system(size:13)).foregroundStyle(sage)
                            }.padding(10)
                        }
                        Color.clear.frame(height:1).id("bottom")
                    }.padding(20)
                }
                .onChange(of:model.messages.count) { _,_ in withAnimation(.easeOut(duration:0.2)) { reader.scrollTo("bottom",anchor:.bottom) } }
                .onChange(of:model.busy) { _,_ in withAnimation(.easeOut(duration:0.2)) { reader.scrollTo("bottom",anchor:.bottom) } }
            }
            VStack(spacing:9) {
                HStack(alignment:.bottom,spacing:10) {
                    TextField("Напиши гусю…",text:$model.draft,axis:.vertical)
                        .font(.system(size:14)).textFieldStyle(.plain)
                        .lineLimit(1...5).focused($focused).onSubmit { model.send() }
                        .padding(12)
                        .background(.white,in:RoundedRectangle(cornerRadius:12))
                    Button { model.send() } label: {
                        Image(systemName:"arrow.up").font(.system(size:18,weight:.semibold))
                            .foregroundStyle(.white).frame(width:43,height:43)
                            .background(sage,in:RoundedRectangle(cornerRadius:13))
                    }.buttonStyle(.plain)
                        .disabled(model.busy || model.draft.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty)
                        .opacity(model.busy || model.draft.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty ? 0.45 : 1)
                        .keyboardShortcut(.return,modifiers:.command).help("Отправить (⌘↩)")
                }
                HStack(spacing:5) {
                    Image(systemName:"lock.shield").font(.system(size:10))
                    Text("Только на Mac · без доступа к экрану · история удаляется при закрытии").font(.system(size:10))
                    Spacer(minLength:0)
                }.foregroundStyle(sage)
            }.padding(16).background(cream)
        }
        .frame(minWidth:420,minHeight:400)
        .background(cream)
        .onAppear { focused = true }
    }
}

@MainActor final class GooseChatController: NSObject, NSWindowDelegate {
    static let shared = GooseChatController()
    private var window: NSWindow?
    private var model: GooseChatModel?
    private weak var app: GooseApp?

    var isVisible: Bool { window?.isVisible == true }
    func open(for app: GooseApp) {
        if let window { NSApp.activate(ignoringOtherApps:true); window.makeKeyAndOrderFront(nil); return }
        app.releaseCursor(); app.endDrag(); app.wakeNap(); app.cancelDelivery()
        if app.activeTask != nil {
            app.generation += 1
            app.activeTask?.cancel()
            app.activeTask = nil
            app.contextThinking = false
            app.goose.thinking = false
            app.recordResult("Прервано диалогом")
        }
        app.chatInProgress = true
        self.app = app
        let model = GooseChatModel(app:app); self.model = model
        let host = NSHostingController(rootView:GooseChatView(model:model,onClose:{ [weak self] in self?.close() }))
        let window = NSWindow(contentRect:NSRect(x:0,y:0,width:490,height:560),
                              styleMask:[.titled,.closable,.resizable,.fullSizeContentView],
                              backing:.buffered,defer:false)
        window.title = "Диалог с гусем"
        window.titleVisibility = .hidden; window.titlebarAppearsTransparent = true
        window.appearance = NSAppearance(named:.aqua)
        window.isReleasedWhenClosed = false; window.isRestorable = false
        window.contentViewController = host
        window.minSize = NSSize(width:420,height:420)
        window.delegate = self
        window.center()
        self.window = window
        NSApp.activate(ignoringOtherApps:true)
        window.makeKeyAndOrderFront(nil)
    }
    func close() { window?.close() }
    func windowWillClose(_ notification: Notification) {
        model?.clear()
        model = nil; window = nil
        app?.chatInProgress = false
        app = nil
    }
}

@MainActor extension GooseApp {
    @objc func openGooseChat() { GooseChatController.shared.open(for:self) }
    func closeGooseChat() { GooseChatController.shared.close() }
    var gooseChatIsVisible: Bool { GooseChatController.shared.isVisible }
}
