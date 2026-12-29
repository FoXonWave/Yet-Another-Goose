import Foundation
import Combine
import Darwin

struct GooseProviderModel: Identifiable, Codable, Equatable, Sendable {
    let id: String
    let name: String
}
struct GooseProviderMessage: Codable, Equatable, Sendable {
    let role: String
    let content: String
}

enum GooseProviderKind: String, Codable, CaseIterable, Identifiable, Sendable {
    case apple, chatgpt, compatible
    var id: String { rawValue }
    var title: String {
        switch self {
        case .apple: return "Apple Intelligence"
        case .chatgpt: return "ChatGPT"
        case .compatible: return "OpenAI-compatible"
        }
    }
}

struct GooseProviderProfile: Identifiable, Codable, Equatable, Sendable {
    let id: UUID
    var kind: GooseProviderKind
    var name: String
    var baseURL: String
    var modelID: String
    var models: [GooseProviderModel]
    init(id: UUID = UUID(), kind: GooseProviderKind, name: String,
         baseURL: String = "", modelID: String = "", models: [GooseProviderModel] = []) {
        self.id=id; self.kind=kind; self.name=name; self.baseURL=baseURL
        self.modelID=modelID; self.models=models
    }
    // Stable identifiers preserve the selection and avoid accidental duplicate built-ins.
    static let apple = GooseProviderProfile(id: UUID(uuidString:"4DE4A464-7F16-4348-AE51-000000000001")!,
                                            kind:.apple, name:"Apple Intelligence")
    static let chatGPT = GooseProviderProfile(id: UUID(uuidString:"4DE4A464-7F16-4348-AE51-000000000002")!,
                                              kind:.chatgpt, name:"ChatGPT")
    static func ollama() -> Self {
        .init(kind:.compatible,name:"Ollama",baseURL:"http://localhost:11434/v1")
    }
    static func lmStudio() -> Self {
        .init(kind:.compatible,name:"LM Studio",baseURL:"http://localhost:1234/v1")
    }
    var isRemote: Bool {
        switch kind {
        case .apple: return false
        case .chatgpt: return true
        case .compatible: return (try? GooseCompatibleEndpoint(baseURL).isLoopback) != true
        }
    }
}

enum GooseProviderError: LocalizedError, Equatable, Sendable {
    case invalidURL, invalidName, invalidModel, invalidKey, insecureURL, protectedProfile
    case noProfile, profileChanged, unsupported, storage, invalidMessages, responseTooLarge
    case unreachable, timeout, invalidResponse, noText, unauthorized, rateLimited, unavailable
    case noModels, modelNotListed
    case httpStatus(Int)
    var errorDescription: String? {
        switch self {
        case .invalidURL: return "Укажи полный адрес API, например http://localhost:11434/v1."
        case .invalidName: return "Название провайдера не должно быть пустым или длиннее 80 символов."
        case .invalidModel: return "Выбери модель или введи её точный ID."
        case .invalidKey: return "Ключ API содержит недопустимые символы или слишком длинный."
        case .insecureURL: return "HTTP разрешён только для localhost, 127.0.0.1 и ::1. Для удалённых серверов используй HTTPS."
        case .protectedProfile: return "Встроенный провайдер нельзя изменить или удалить."
        case .noProfile: return "Этот провайдер больше не существует."
        case .profileChanged: return "Настройки провайдера изменились во время запроса. Попробуй ещё раз."
        case .unsupported: return "Этот провайдер использует отдельный способ подключения."
        case .storage: return "Не удалось сохранить безопасные настройки провайдера."
        case .invalidMessages: return "Сообщения превышают допустимый размер или имеют неверный формат."
        case .responseTooLarge: return "Ответ сервера слишком большой."
        case .unreachable: return "Сервер недоступен. Проверь адрес и убедись, что API запущен."
        case .timeout: return "Сервер не ответил вовремя. Попробуй ещё раз."
        case .invalidResponse: return "Сервер вернул ответ неизвестного формата."
        case .noText: return "Модель не вернула текстовый ответ."
        case .noModels: return "Сервер доступен, но список моделей пуст. Загрузи или активируй модель в LM Studio / Ollama."
        case .modelNotListed: return "Сервер доступен, но выбранной модели нет в его списке. Выбери доступную модель."
        case .unauthorized: return "Сервер отклонил авторизацию. Проверь ключ API и разрешения."
        case .rateLimited: return "Сервер ограничил частоту запросов. Попробуй позже."
        case .unavailable: return "Сервер временно недоступен."
        case .httpStatus(let code): return "API вернул ошибку HTTP \(code). Проверь конфигурацию провайдера."
        }
    }
}

/// A single explicit API origin. Credentials are never accepted from URL
/// userinfo or query strings. The local HTTP exception is deliberately narrow.
struct GooseCompatibleEndpoint: Sendable {
    let url: URL
    let isLoopback: Bool
    var normalized: String { url.absoluteString }

    init(_ rawValue: String) throws {
        let raw=rawValue.trimmingCharacters(in:.whitespacesAndNewlines)
        guard !raw.isEmpty, raw.utf8.count <= 2048,
              !raw.unicodeScalars.contains(where:{CharacterSet.controlCharacters.contains($0) || CharacterSet.whitespacesAndNewlines.contains($0)}),
              var c=URLComponents(string:raw), let scheme=c.scheme?.lowercased(),
              scheme=="http" || scheme=="https",
              let hostValue=c.host, !hostValue.isEmpty,
              c.user==nil,c.password==nil,c.query==nil,c.fragment==nil
        else { throw GooseProviderError.invalidURL }
        let host=hostValue.lowercased()
        let bareHost=host.hasPrefix("[") && host.hasSuffix("]") ? String(host.dropFirst().dropLast()) : host
        let local=["localhost","127.0.0.1","::1"].contains(bareHost)
        guard scheme=="https" || local else { throw GooseProviderError.insecureURL }
        if let port=c.port, !(1...65535).contains(port) {throw GooseProviderError.invalidURL}
        // Avoid disguised separators or path traversal, while supporting
        // legitimate reverse-proxy prefixes such as /api/v1.
        let rawPath=c.percentEncodedPath.lowercased()
        guard !rawPath.contains("%2f"),!rawPath.contains("%5c"),!rawPath.contains("%2e"),
              !c.path.contains("\\"),!c.path.unicodeScalars.contains(where:{CharacterSet.controlCharacters.contains($0)}),
              !c.path.split(separator:"/").contains(where:{$0=="." || $0==".."})
        else {throw GooseProviderError.invalidURL}
        c.scheme=scheme
        c.host=host
        if (scheme=="https" && c.port==443) || (scheme=="http" && c.port==80) {c.port=nil}
        var path=c.percentEncodedPath
        while path.hasSuffix("/") {path.removeLast()}
        // Generic OpenAI-compatible endpoints usually mount under /v1.
        // An explicit custom prefix is preserved exactly.
        if path.isEmpty {path="/v1"}
        c.percentEncodedPath=path
        guard let normalized=c.url, normalized.scheme==scheme else {throw GooseProviderError.invalidURL}
        self.url=normalized; self.isLoopback=local
    }
    func resource(_ path: String) -> URL {
        path.split(separator:"/").reduce(url) { $0.appendingPathComponent(String($1)) }
    }
}

/// Reject *all* redirects. A provider cannot redirect a bearer token or a user's
/// typed conversation to another host, port, protocol or unrelated resource.
private final class GooseProviderNoRedirects: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
        completionHandler(nil)
    }
}

/// Standard OpenAI-compatible HTTP API only. No automatic screen context,
/// system integration, API fallback or hidden network requests are performed.
enum GooseCompatibleClient {
    static func validateKey(_ raw: String) throws -> String {
        let key=raw.trimmingCharacters(in:.whitespacesAndNewlines)
        guard key.utf8.count <= 4096,
              key.utf8.allSatisfy({$0 >= 33 && $0 <= 126}) else {throw GooseProviderError.invalidKey}
        return key
    }
    static func validModelID(_ raw:String) -> Bool {
        !raw.isEmpty && raw.utf8.count<=512 && !raw.unicodeScalars.contains(where:{CharacterSet.controlCharacters.contains($0)})
    }
    private static func validatedEndpoint(_ profile:GooseProviderProfile) throws -> GooseCompatibleEndpoint {
        guard profile.kind == .compatible else {throw GooseProviderError.unsupported}
        return try GooseCompatibleEndpoint(profile.baseURL)
    }
    private static func request(endpoint:URL, apiKey:String, method:String="GET", body:Data?=nil) throws -> URLRequest {
        var req=URLRequest(url:endpoint,timeoutInterval:30)
        req.httpMethod=method
        req.setValue("application/json",forHTTPHeaderField:"Accept")
        req.setValue("Yet-Another-Goose",forHTTPHeaderField:"User-Agent")
        let key=try validateKey(apiKey)
        if !key.isEmpty {req.setValue("Bearer "+key,forHTTPHeaderField:"Authorization")}
        if let body {req.setValue("application/json",forHTTPHeaderField:"Content-Type"); req.httpBody=body}
        return req
    }
    private static func safeError(_ error:Error) -> Error {
        if error is CancellationError || Task.isCancelled {return CancellationError()}
        if let e=error as? GooseProviderError {return e}
        if let e=error as? URLError, e.code == .timedOut {return GooseProviderError.timeout}
        return GooseProviderError.unreachable
    }
    private static func checkStatus(_ status:Int) throws {
        switch status {
        case 200...299: return
        case 401,403: throw GooseProviderError.unauthorized
        case 429: throw GooseProviderError.rateLimited
        case 500...599: throw GooseProviderError.unavailable
        default: throw GooseProviderError.httpStatus(status)
        }
    }

    private static func fetch(_ req:URLRequest, maxBytes:Int, configuration:URLSessionConfiguration?=nil) async throws -> (Data,Bool) {
        let cfg=configuration ?? .ephemeral
        cfg.timeoutIntervalForRequest=30; cfg.timeoutIntervalForResource=150
        cfg.requestCachePolicy = .reloadIgnoringLocalCacheData
        cfg.urlCache=nil; cfg.urlCredentialStorage=nil;cfg.httpCookieStorage=nil;cfg.httpShouldSetCookies=false
        let session=URLSession(configuration:cfg,delegate:GooseProviderNoRedirects(),delegateQueue:nil)
        defer {session.invalidateAndCancel()}
        do {
            try Task.checkCancellation()
            let (bytes,response)=try await session.bytes(for:req)
            guard let http=response as? HTTPURLResponse else {throw GooseProviderError.invalidResponse}
            try checkStatus(http.statusCode)
            // Even if system networking behavior changes, require the exact
            // requested origin, preventing accidental acceptance of redirects.
            guard http.url == req.url else {throw GooseProviderError.invalidResponse}
            guard http.expectedContentLength <= Int64(maxBytes) else {throw GooseProviderError.responseTooLarge}
            let sse=(http.value(forHTTPHeaderField:"Content-Type") ?? "").lowercased().contains("text/event-stream")
            var data=Data();data.reserveCapacity(min(maxBytes,65536))
            var line=Data()
            for try await byte in bytes {
                guard data.count < maxBytes else {throw GooseProviderError.responseTooLarge}
                data.append(byte)
                if sse {
                    if byte==10 {
                        let value=String(decoding:line,as:UTF8.self).trimmingCharacters(in:.whitespacesAndNewlines)
                        if value=="data: [DONE]" || value=="data:[DONE]" {break}
                        line.removeAll(keepingCapacity:true)
                    } else {
                        guard line.count<maxBytes else{throw GooseProviderError.responseTooLarge}
                        line.append(byte)
                    }
                }
            }
            try Task.checkCancellation()
            return (data,sse)
        } catch {throw safeError(error)}
    }

    static func models(profile:GooseProviderProfile,apiKey:String,configuration:URLSessionConfiguration?=nil) async throws -> [GooseProviderModel] {
        let endpoint=try validatedEndpoint(profile)
        let request=try request(endpoint:endpoint.resource("models"),apiKey:apiKey)
        let (data,sse)=try await fetch(request,maxBytes:2*1024*1024,configuration:configuration)
        guard !sse,let root=(try? JSONSerialization.jsonObject(with:data)) as? [String:Any],
              (root["error"]==nil || root["error"] is NSNull),let items=root["data"] as? [[String:Any]] else {throw GooseProviderError.invalidResponse}
        let entries=items.compactMap { item -> GooseProviderModel? in
            guard let id=item["id"] as? String,validModelID(id) else{return nil}
            let name=(item["display_name"] as? String) ?? (item["name"] as? String) ?? id
            return .init(id:id,name:cleanDisplayName(name,fallback:id))
        }
        return normalizedModels(entries)
    }
    static func cleanDisplayName(_ raw:String,fallback:String)->String {
        let value=String(raw.unicodeScalars.filter{!CharacterSet.controlCharacters.contains($0)}).trimmingCharacters(in:.whitespacesAndNewlines)
        return value.isEmpty ? String(fallback.prefix(160)) : String(value.prefix(160))
    }
    static func normalizedModels(_ input:[GooseProviderModel])->[GooseProviderModel] {
        var seen=Set<String>(); var out:[GooseProviderModel]=[]
        for model in input {
            guard out.count<5000 else{break}
            guard validModelID(model.id),seen.insert(model.id).inserted else{continue}
            out.append(.init(id:model.id,name:cleanDisplayName(model.name,fallback:model.id)))
        }
        return out.sorted{ $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }
    static func chat(profile:GooseProviderProfile,apiKey:String,messages:[GooseProviderMessage]) async throws -> String {
        let endpoint=try validatedEndpoint(profile)
        guard validModelID(profile.modelID) else {throw GooseProviderError.invalidModel}
        guard !messages.isEmpty,messages.count<=80,
              messages.allSatisfy({["system","user","assistant"].contains($0.role) && !$0.content.isEmpty && $0.content.utf8.count<=64*1024}),
              messages.reduce(0,{$0+$1.content.utf8.count})<=256*1024,
              messages.contains(where:{$0.role=="user"}) else{throw GooseProviderError.invalidMessages}
        struct ChatRequest:Codable {let model:String;let messages:[GooseProviderMessage];let stream:Bool}
        let body=try JSONEncoder().encode(ChatRequest(model:profile.modelID,messages:messages,stream:false))
        let req=try request(endpoint:endpoint.resource("chat/completions"),apiKey:apiKey,method:"POST",body:body)
        let (data,sse)=try await fetch(req,maxBytes:4*1024*1024)
        return try parseChat(data,sse:sse)
    }
    /// Explicit connection test: a tiny fixed message, never an archive,
    /// role, OCR or screen prompt. No automatic inference in discovery.
    static func testReply(profile:GooseProviderProfile,apiKey:String,configuration:URLSessionConfiguration?=nil) async throws -> Bool {
        let endpoint=try validatedEndpoint(profile)
        guard validModelID(profile.modelID) else{throw GooseProviderError.invalidModel}
        struct TestRequest:Codable {let model:String;let messages:[GooseProviderMessage];let stream:Bool;let max_tokens:Int}
        let body=try JSONEncoder().encode(TestRequest(model:profile.modelID,messages:[.init(role:"user",content:"Reply with exactly: OK.")],stream:false,max_tokens:64))
        let req=try request(endpoint:endpoint.resource("chat/completions"),apiKey:apiKey,method:"POST",body:body)
        let (data,sse)=try await fetch(req,maxBytes:512*1024,configuration:configuration)
        let reply=try parseChat(data,sse:sse)
        return reply.trimmingCharacters(in:.whitespacesAndNewlines)=="OK"
    }
    private static func content(_ value:Any?) -> String? {
        if let text=value as? String {return text}
        if let parts=value as? [[String:Any]] {
            let texts=parts.compactMap { part -> String? in
                guard (part["type"] as? String)==nil || ["text","output_text"].contains(part["type"] as? String ?? "") else{return nil}
                if let text=part["text"] as? String {return text}
                if let nested=part["text"] as? [String:Any],let text=nested["value"] as? String {return text}
                return nil
            }
            if !texts.isEmpty{return texts.joined()}
        }
        return nil
    }
    private static func firstChoice(_ root:[String:Any]) -> [String:Any]? {
        (root["choices"] as? [[String:Any]])?.first(where:{($0["index"] as? Int)==0}) ??
        (root["choices"] as? [[String:Any]])?.first
    }
    static func parseChat(_ bytes:Data,sse:Bool=false) throws -> String {
        let output:String
        if sse || String(decoding:bytes.prefix(128),as:UTF8.self).trimmingCharacters(in:.whitespacesAndNewlines).hasPrefix("data:") {
            var accumulated=""
            let normalized=String(decoding:bytes,as:UTF8.self).replacingOccurrences(of:"\r\n",with:"\n")
            var dataLines:[String]=[]
            func consume() throws -> Bool {
                guard !dataLines.isEmpty else{return false}
                let payload=dataLines.joined(separator:"\n");dataLines=[]
                if payload.trimmingCharacters(in:.whitespacesAndNewlines)=="[DONE]"{return true}
                guard let root=(try? JSONSerialization.jsonObject(with:Data(payload.utf8))) as? [String:Any],
                      (root["error"]==nil || root["error"] is NSNull) else{throw GooseProviderError.invalidResponse}
                if let choice=firstChoice(root) {
                    let delta=choice["delta"] as? [String:Any]
                    let message=choice["message"] as? [String:Any]
                    if let text=content(delta?["content"]) ?? content(message?["content"]) ?? (choice["text"] as? String) {
                        accumulated+=text
                    }
                }
                return false
            }
            var finished=false
            for line in normalized.split(separator:"\n",omittingEmptySubsequences:false) {
                if line.isEmpty {
                    if try consume(){finished=true;break}
                } else if line.hasPrefix("data:") {
                    var text=String(line.dropFirst(5))
                    if text.hasPrefix(" "){text.removeFirst()}
                    dataLines.append(text)
                }
            }
            if !finished {_=try consume()}
            output=accumulated
        } else {
            guard let root=(try? JSONSerialization.jsonObject(with:bytes)) as? [String:Any],
                  (root["error"]==nil || root["error"] is NSNull),let choice=firstChoice(root) else{throw GooseProviderError.invalidResponse}
            let message=choice["message"] as? [String:Any]
            output=content(message?["content"]) ?? (choice["text"] as? String) ?? ""
        }
        let result=output.trimmingCharacters(in:.whitespacesAndNewlines)
        guard !result.isEmpty else {throw GooseProviderError.noText}
        guard result.utf8.count<=512*1024 else{throw GooseProviderError.responseTooLarge}
        return result
    }
}

/// Dedicated owner-only files; credentials are separate from general settings.
/// Atomic O_EXCL/O_NOFOLLOW creation makes sure a temporary key file is never
/// visible with permissive permissions, and an old path cannot redirect writes.
private struct GooseProviderDisk {
    let directory:URL
    private static let maximumBytes=8*1024*1024
    private func ensureDirectory() throws {
        let fm=FileManager.default
        do {
            try fm.createDirectory(at:directory,withIntermediateDirectories:true,attributes:[.posixPermissions:0o700])
            var info=stat()
            guard lstat(directory.path,&info)==0,info.st_uid==geteuid(),
                  info.st_mode & S_IFMT == S_IFDIR else{throw GooseProviderError.storage}
            guard chmod(directory.path,0o700)==0 else{throw GooseProviderError.storage}
        } catch {throw GooseProviderError.storage}
    }
    func read(_ name:String)throws->Data? {
        let path=directory.appendingPathComponent(name).path
        // Missing storage is normal on first launch, and causes no write.
        let fd=Darwin.open(path,O_RDONLY|O_NOFOLLOW)
        if fd<0 {
            if errno==ENOENT{return nil}
            throw GooseProviderError.storage
        }
        defer{Darwin.close(fd)}
        var info=stat()
        guard fstat(fd,&info)==0,info.st_mode & S_IFMT == S_IFREG,info.st_uid==geteuid(),
              info.st_mode & 0o077 == 0,info.st_size>=0,info.st_size<=Self.maximumBytes else{throw GooseProviderError.storage}
        let handle=FileHandle(fileDescriptor:fd,closeOnDealloc:false)
        guard let bytes=try handle.readToEnd(),bytes.count<=Self.maximumBytes else{throw GooseProviderError.storage}
        return bytes
    }
    func write(_ name:String,bytes:Data)throws {
        guard bytes.count<=Self.maximumBytes else{throw GooseProviderError.storage}
        try ensureDirectory()
        let temporary=directory.appendingPathComponent(".tmp-"+UUID().uuidString).path
        let final=directory.appendingPathComponent(name).path
        let fd=Darwin.open(temporary,O_WRONLY|O_CREAT|O_EXCL|O_NOFOLLOW,0o600)
        guard fd>=0 else{throw GooseProviderError.storage}
        var success=false
        defer{Darwin.close(fd);if !success {unlink(temporary)}}
        try bytes.withUnsafeBytes { raw in
            guard let base=raw.baseAddress else{return}
            var offset=0
            while offset<raw.count {
                let n=Darwin.write(fd,base.advanced(by:offset),raw.count-offset)
                if n<0 && errno==EINTR {continue}
                guard n>0 else{throw GooseProviderError.storage}
                offset+=n
            }
        }
        guard fsync(fd)==0,rename(temporary,final)==0 else{throw GooseProviderError.storage}
        success=true
    }
}

@MainActor final class GooseProviderStore: ObservableObject {
    static let shared=GooseProviderStore()
    @Published private(set) var profiles:[GooseProviderProfile]=[.apple,.chatGPT]
    @Published private(set) var selectedID:UUID=GooseProviderProfile.apple.id
    @Published private(set) var lastError:String?
    var selectedProfile:GooseProviderProfile {profiles.first(where:{$0.id==selectedID}) ?? .apple}

    private struct Snapshot:Codable {
        let schema:Int
        let profiles:[GooseProviderProfile]
        let selectedID:UUID
    }
    private struct Credential:Codable {
        let endpoint:String
        let key:String
    }
    private let disk:GooseProviderDisk
    private var credentials:[String:Credential]=[:]
    init(storageDirectory:URL?=nil) {
        let base=FileManager.default.urls(for:.applicationSupportDirectory,in:.userDomainMask).first!
        disk=GooseProviderDisk(directory:storageDirectory ?? base.appendingPathComponent("Yet Another Goose/Providers",isDirectory:true))
        do {
            if let data=try disk.read("profiles.json") {
                let snapshot=try JSONDecoder().decode(Snapshot.self,from:data)
                guard snapshot.schema==1 else{throw GooseProviderError.storage}
                // Built-ins cannot be replaced by data from a custom profile.
                var apple=GooseProviderProfile.apple,chat=GooseProviderProfile.chatGPT
                if let stored=snapshot.profiles.first(where:{$0.id==chat.id && $0.kind == .chatgpt}) {
                    chat.models=GooseCompatibleClient.normalizedModels(stored.models)
                    chat.modelID=GooseCompatibleClient.validModelID(stored.modelID) ? stored.modelID:""
                }
                apple.models=[]
                var next:[GooseProviderProfile]=[apple,chat]
                var ids:Set<UUID>=[apple.id,chat.id]
                for p in snapshot.profiles where p.kind == .compatible {
                    guard ids.insert(p.id).inserted,next.count<102 else{continue}
                    next.append(try Self.normalized(p))
                }
                profiles=next
                if profiles.contains(where:{$0.id==snapshot.selectedID}) {selectedID=snapshot.selectedID}
            }
            if let data=try disk.read("credentials.json") {
                let stored=try JSONDecoder().decode([String:Credential].self,from:data)
                for profile in profiles where profile.kind == .compatible {
                    if let record=stored[profile.id.uuidString], record.endpoint==profile.baseURL,
                       let key=try? GooseCompatibleClient.validateKey(record.key),!key.isEmpty {
                        credentials[profile.id.uuidString]=Credential(endpoint:profile.baseURL,key:key)
                    }
                }
            }
        } catch {
            // Never silently select a remote provider on an invalid migration.
            profiles=[.apple,.chatGPT];selectedID=GooseProviderProfile.apple.id;credentials=[:]
            lastError=GooseProviderError.storage.localizedDescription
        }
    }
    private static func normalized(_ profile:GooseProviderProfile)throws->GooseProviderProfile {
        guard profile.kind == .compatible,profile.id != GooseProviderProfile.apple.id,
              profile.id != GooseProviderProfile.chatGPT.id else{throw GooseProviderError.protectedProfile}
        var p=profile
        let name=p.name.trimmingCharacters(in:.whitespacesAndNewlines)
        guard !name.isEmpty,name.count<=80,
              !name.unicodeScalars.contains(where:{CharacterSet.controlCharacters.contains($0)}) else{throw GooseProviderError.invalidName}
        p.name=name
        p.baseURL=try GooseCompatibleEndpoint(p.baseURL).normalized
        p.modelID=p.modelID.trimmingCharacters(in:.whitespacesAndNewlines)
        guard p.modelID.isEmpty || GooseCompatibleClient.validModelID(p.modelID) else{throw GooseProviderError.invalidModel}
        p.models=GooseCompatibleClient.normalizedModels(p.models)
        return p
    }
    private func encoded<T:Encodable>(_ value:T)throws->Data {
        let encoder=JSONEncoder();encoder.outputFormatting=[.sortedKeys]
        return try encoder.encode(value)
    }
    private func commit(_ next:[GooseProviderProfile],selected:UUID,keys:[String:Credential]?=nil)throws{
        do {
            if let keys {try disk.write("credentials.json",bytes:encoded(keys))}
            do {try disk.write("profiles.json",bytes:encoded(Snapshot(schema:1,profiles:next,selectedID:selected)))}
            catch {
                if keys != nil {try? disk.write("credentials.json",bytes:encoded(credentials))}
                throw error
            }
            profiles=next;selectedID=selected
            if let keys {credentials=keys}
            lastError=nil
        } catch {
            lastError=GooseProviderError.storage.localizedDescription
            throw GooseProviderError.storage
        }
    }
    func select(_ id:UUID) {
        guard profiles.contains(where:{$0.id==id}),selectedID != id else{return}
        do{try commit(profiles,selected:id)}catch{lastError=GooseProviderError.storage.localizedDescription}
    }
    func hasKey(for id:UUID)->Bool {!apiKey(for:id).isEmpty}
    /// Only the typed chat backend should call this; the UI uses hasKey(for:).
    func apiKey(for id:UUID)->String {
        guard let p=profiles.first(where:{$0.id==id && $0.kind == .compatible}),
              let record=credentials[id.uuidString],record.endpoint==p.baseURL else{return ""}
        return record.key
    }
    /// An endpoint change does not carry a previously entered key to that endpoint.
    /// nil preserves only the old key for the exact unchanged normalized API address.
    func upsert(_ profile:GooseProviderProfile,apiKey:String?=nil)throws{
        let p=try Self.normalized(profile)
        guard profiles.count<102 || profiles.contains(where:{$0.id==p.id}) else{throw GooseProviderError.storage}
        var next=profiles,keys=credentials
        let old=next.first(where:{$0.id==p.id})
        if let index=next.firstIndex(where:{$0.id==p.id}) {next[index]=p} else {next.append(p)}
        if let apiKey {
            let cleaned=try GooseCompatibleClient.validateKey(apiKey)
            if cleaned.isEmpty {keys.removeValue(forKey:p.id.uuidString)}
            else {keys[p.id.uuidString]=Credential(endpoint:p.baseURL,key:cleaned)}
        } else if old?.baseURL != p.baseURL {
            keys.removeValue(forKey:p.id.uuidString)
        }
        try commit(next,selected:selectedID,keys:keys)
    }
    func remove(_ id:UUID)throws{
        guard let profile=profiles.first(where:{$0.id==id}) else{return}
        guard profile.kind == .compatible else{throw GooseProviderError.protectedProfile}
        var keys=credentials;keys.removeValue(forKey:id.uuidString)
        try commit(profiles.filter{$0.id != id},selected:selectedID==id ? GooseProviderProfile.apple.id:selectedID,keys:keys)
    }
    func setModel(_ modelID:String,for id:UUID)throws{
        let value=modelID.trimmingCharacters(in:.whitespacesAndNewlines)
        guard value.isEmpty || GooseCompatibleClient.validModelID(value) else{throw GooseProviderError.invalidModel}
        guard let i=profiles.firstIndex(where:{$0.id==id}) else{throw GooseProviderError.noProfile}
        guard profiles[i].kind != .apple else{throw GooseProviderError.protectedProfile}
        var next=profiles;next[i].modelID=value
        try commit(next,selected:selectedID)
    }
    func setAvailableModels(_ models:[GooseProviderModel],for id:UUID)throws{
        guard let i=profiles.firstIndex(where:{$0.id==id}) else{throw GooseProviderError.noProfile}
        guard profiles[i].kind != .apple else{throw GooseProviderError.protectedProfile}
        var next=profiles
        let catalog=GooseCompatibleClient.normalizedModels(models)
        next[i].models=catalog
        // Keep a previously chosen compatible model until the user chooses
        // a replacement. Discovery must never silently switch inference.
        if !catalog.isEmpty && (next[i].modelID.isEmpty || (next[i].kind == .chatgpt && !catalog.contains(where:{$0.id==next[i].modelID}))) {next[i].modelID=catalog[0].id}
        if next != profiles {try commit(next,selected:selectedID)}
    }
    func refreshModels(for id:UUID,configuration:URLSessionConfiguration?=nil) async throws -> [GooseProviderModel] {
        guard let p=profiles.first(where:{$0.id==id}) else{throw GooseProviderError.noProfile}
        guard p.kind == .compatible else{throw GooseProviderError.unsupported}
        let key=apiKey(for:id)
        let catalog=try await GooseCompatibleClient.models(profile:p,apiKey:key,configuration:configuration)
        guard profiles.first(where:{$0.id==id})==p,apiKey(for:id)==key else{throw GooseProviderError.profileChanged}
        try setAvailableModels(catalog,for:id)
        return catalog
    }
    struct ConnectionResult:Sendable {
        let modelCount:Int
        let modelID:String
        let exactReply:Bool
    }
    func testConnection(for id:UUID,configuration:URLSessionConfiguration?=nil) async throws -> ConnectionResult {
        let catalog=try await refreshModels(for:id,configuration:configuration)
        guard !catalog.isEmpty else{throw GooseProviderError.noModels}
        guard let profile=profiles.first(where:{$0.id==id}),profile.kind == .compatible else{throw GooseProviderError.noProfile}
        guard catalog.contains(where:{$0.id==profile.modelID}) else{throw GooseProviderError.modelNotListed}
        let key=apiKey(for:id)
        let exact=try await GooseCompatibleClient.testReply(profile:profile,apiKey:key,configuration:configuration)
        guard profiles.first(where:{$0.id==id})==profile,apiKey(for:id)==key else{throw GooseProviderError.profileChanged}
        return .init(modelCount:catalog.count,modelID:profile.modelID,exactReply:exact)
    }
    static func fixtureChecks()->Bool {
        let directory=FileManager.default.temporaryDirectory.appendingPathComponent("YAG-Providers-Test-"+UUID().uuidString,isDirectory:true)
        defer{try? FileManager.default.removeItem(at:directory)}
        do {
            let store=GooseProviderStore(storageDirectory:directory)
            guard store.selectedProfile.kind == .apple,store.profiles.count==2 else{return false}
            let local=GooseProviderProfile.ollama()
            try store.upsert(local,apiKey:"fixture-placeholder")
            guard store.hasKey(for:local.id),store.apiKey(for:local.id)=="fixture-placeholder",
                  !local.isRemote else{return false}
            let initialMetadata=try Data(contentsOf:directory.appendingPathComponent("profiles.json"))
            guard !String(decoding:initialMetadata,as:UTF8.self).contains("fixture-placeholder") else{return false}
            for name in ["profiles.json","credentials.json"] {
                let attrs=try FileManager.default.attributesOfItem(atPath:directory.appendingPathComponent(name).path)
                guard (attrs[.posixPermissions] as? NSNumber)?.intValue==0o600 else{return false}
            }
            store.select(local.id)
            try store.setAvailableModels([.init(id:"fictional-model",name:"Fixture")],for:local.id)
            let reopened=GooseProviderStore(storageDirectory:directory)
            guard reopened.selectedID==local.id,reopened.selectedProfile.modelID=="fictional-model",
                  reopened.hasKey(for:local.id) else{return false}
            var remote=reopened.selectedProfile;remote.baseURL="https://example.invalid/api/v1"
            try reopened.upsert(remote)
            guard reopened.selectedProfile.isRemote,!reopened.hasKey(for:local.id) else{return false}
            try reopened.remove(local.id)
            guard reopened.selectedProfile.kind == .apple,reopened.profiles.count==2,
                  (try? GooseCompatibleEndpoint("http://example.invalid/v1"))==nil,
                  (try? GooseCompatibleEndpoint("https://a:b@example.invalid/v1"))==nil,
                  (try? GooseCompatibleEndpoint("http://127.0.0.1:1234/v1"))?.isLoopback==true
            else{return false}
            let metadata=try Data(contentsOf:directory.appendingPathComponent("profiles.json"))
            guard !String(decoding:metadata,as:UTF8.self).contains("fixture-placeholder") else{return false}
            for name in ["profiles.json","credentials.json"] {
                let attrs=try FileManager.default.attributesOfItem(atPath:directory.appendingPathComponent(name).path)
                guard (attrs[.posixPermissions] as? NSNumber)?.intValue==0o600 else{return false}
            }
            return true
        } catch {return false}
    }
}

// Synthetic model-list and completion requests; never reaches a real endpoint.
private final class GooseCompatibleDiscoveryFixture:URLProtocol,@unchecked Sendable {
    override class func canInit(with request:URLRequest)->Bool{true}
    override class func canonicalRequest(for request:URLRequest)->URLRequest{request}
    override func stopLoading(){}
    override func startLoading(){
        let url=request.url!
        var data=request.httpBody ?? Data()
        if data.isEmpty,let stream=request.httpBodyStream {
            stream.open();defer{stream.close()}
            var buffer=[UInt8](repeating:0,count:4096)
            while stream.hasBytesAvailable {
                let n=stream.read(&buffer,maxLength:buffer.count)
                if n<=0{break};data.append(contentsOf:buffer.prefix(n))
            }
        }
        let bearer=request.value(forHTTPHeaderField:"Authorization")
        var status=200
        let body:String
        if bearer=="Bearer bad-fixture" {status=401;body=#"{"error":"fixture_invalid_key"}"#}
        else if url.path=="/empty/v1/models",request.httpMethod=="GET"{body=#"{"object":"list","data":[]}"#}
        else if url.path=="/v1/models",request.httpMethod=="GET",data.isEmpty {
            body=#"{"object":"list","data":[{"id":"qwen3:4b"},{"id":"llama3.2:3b","display_name":"Llama"},{"id":"qwen3:4b"},{"name":"invalid"}]}"#
        } else if url.path=="/v1/chat/completions",request.httpMethod=="POST",
                  let decoded=(try? JSONSerialization.jsonObject(with:data)) as? [String:Any],
                  decoded["model"] as? String=="qwen3:4b",decoded["stream"] as? Bool==false,decoded["max_tokens"] as? Int==64,
                  let messages=decoded["messages"] as? [[String:Any]],messages.count==1,
                  messages[0]["role"] as? String=="user",messages[0]["content"] as? String=="Reply with exactly: OK." {
            body=#"{"choices":[{"message":{"role":"assistant","content":"OK"},"finish_reason":"stop"}]}"#
        } else {status=400;body=#"{"error":"fixture_unexpected_request"}"#}
        client?.urlProtocol(self,didReceive:HTTPURLResponse(url:url,statusCode:status,httpVersion:"HTTP/1.1",headerFields:["Content-Type":"application/json"])!,cacheStoragePolicy:.notAllowed)
        client?.urlProtocol(self,didLoad:Data(body.utf8));client?.urlProtocolDidFinishLoading(self)
    }
}
extension GooseProviderStore {
    static func modelDiscoveryFixtureChecks() async->Bool {
        let folder=FileManager.default.temporaryDirectory.appendingPathComponent("goose-models-fixture-"+UUID().uuidString,isDirectory:true)
        defer{try? FileManager.default.removeItem(at:folder)}
        do {
            let store=GooseProviderStore(storageDirectory:folder)
            let profile=GooseProviderProfile.ollama()
            let config=URLSessionConfiguration.ephemeral;config.protocolClasses=[GooseCompatibleDiscoveryFixture.self]
            try store.upsert(profile,apiKey:"fixture-key")
            let catalog=try await store.refreshModels(for:profile.id,configuration:config)
            guard Set(catalog.map{$0.id})==["llama3.2:3b","qwen3:4b"],catalog.count==2 else{return false}
            try store.setModel("qwen3:4b",for:profile.id)
            let test=try await store.testConnection(for:profile.id,configuration:config)
            guard test.exactReply,test.modelID=="qwen3:4b",test.modelCount==2 else{return false}
            // A missing selected model must not silently switch to a different
            // model or send a completion to it.
            try store.setModel("missing-fixture",for:profile.id)
            do{_ = try await store.testConnection(for:profile.id,configuration:config);return false}
            catch GooseProviderError.modelNotListed{}
            guard store.profiles.first(where:{$0.id==profile.id})?.modelID=="missing-fixture" else{return false}
            var remote=GooseProviderProfile.lmStudio();remote.baseURL="http://localhost:1234/empty/v1"
            try store.upsert(remote)
            do{_ = try await store.testConnection(for:remote.id,configuration:config);return false}
            catch GooseProviderError.noModels{}
            var bad=GooseProviderProfile.lmStudio();bad.modelID="qwen3:4b"
            try store.upsert(bad,apiKey:"bad-fixture")
            do{_ = try await store.testConnection(for:bad.id,configuration:config);return false}
            catch GooseProviderError.unauthorized{}
            return true
        }catch{return false}
    }
}
