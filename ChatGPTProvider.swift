import Foundation
import AppKit
import Network
import CryptoKit
import Security
import Darwin

// Direct, public OSS Sign in with ChatGPT. No app-server, no borrowed client
// registration, and no code path that accepts screen observation.
private enum GooseChatGPTError:LocalizedError {
    case storage, invalidCallback, denied, timeout, invalidIdentity, missingScope, invalidToken, busy, disconnected, invalidResponse, incomplete, emptyResponse, tooLarge, remoteLogoutUnconfirmed
    case server(Int,String)
    case protocolFailure(String)
    var errorDescription:String? {
        switch self {
        case .storage:return "Не удалось безопасно сохранить регистрацию ChatGPT."
        case .invalidCallback:return "Не удалось подтвердить ответ авторизации ChatGPT."
        case .denied:return "Вход или разрешение использования подписки отменено."
        case .timeout:return "Время входа в ChatGPT истекло."
        case .invalidIdentity:return "Не удалось проверить подлинность аккаунта ChatGPT."
        case .missingScope:return "Аккаунт подтверждён, но использование плана ChatGPT не разрешено. Повтори вход и предоставь разрешение."
        case .invalidToken:return "Не удалось получить действительную сессию ChatGPT."
        case .busy:return "Другая операция ChatGPT уже выполняется."
        case .disconnected:return "Войди в ChatGPT, чтобы использовать свою подписку."
        case .invalidResponse:return "ChatGPT вернул неподдерживаемый ответ."
        case .protocolFailure(let code):return "Не удалось обработать ответ ChatGPT (\(code))."
        case .incomplete:return "Поток ответа ChatGPT завершился преждевременно."
        case .emptyResponse:return "ChatGPT завершил ответ без текста."
        case .tooLarge:return "Запрос или ответ ChatGPT слишком большой."
        case .remoteLogoutUnconfirmed:return "Выход выполнен на Mac, но серверное отключение не подтверждено. При необходимости отключи приложение в настройках ChatGPT."
        case .server(let status,let code):
            switch code {
            case "subscription_sharing_usage_limit_exceeded":return "Достигнут лимит использования ChatGPT. Проверь лимиты в настройках подписки."
            case "subscription_sharing_user_not_eligible":return "Использование плана ChatGPT не разрешено для этого аккаунта или рабочей области."
            case "subscription_sharing_usage_unavailable","subscription_sharing_user_unavailable":return "Использование плана ChatGPT временно недоступно. Попробуй позже."
            case "invalid_grant","invalid_refresh_token","token_expired","refresh_token_expired","refresh_token_invalidated","refresh_token_reused","subscription_sharing_invalid_user":return "Сессия ChatGPT недействительна. Выполни вход заново."
            case "chatpass_v2_scope_not_authorized","chatpass_v2_invalid_authorization_context":return "Недостаточные разрешения ChatGPT. Проверь разрешения приложения."
            default:return "Ошибка ChatGPT (HTTP \(status))."
            }
        }
    }
    var terminalRefresh:Bool {
        if case .server(_,let code)=self {return ["invalid_grant","invalid_refresh_token","token_expired","refresh_token_expired","refresh_token_invalidated","refresh_token_reused"].contains(code)}
        return false
    }
}
private enum GooseChatGPTOAuth {
    static let issuer="https://auth.openai.com"
    static let auth=URL(string:issuer+"/api/accounts/authorize")!
    static let token=URL(string:issuer+"/api/accounts/oauth/token")!
    static let discovery=URL(string:issuer+"/.well-known/openid-configuration")!
    static let resource="https://api.openai.com/v1"
    static let modelURL=URL(string:resource+"/models")!
    static let responseURL=URL(string:resource+"/responses")!
    static let allScopes:Set<String>=["openid","profile","email","offline_access","resource.invoke","chatgpt.tokens.use.direct"]
    static let planScopes:Set<String>=["offline_access","resource.invoke","chatgpt.tokens.use.direct"]
    static func random() throws->String {
        var bytes=[UInt8](repeating:0,count:32)
        guard SecRandomCopyBytes(kSecRandomDefault,bytes.count,&bytes)==errSecSuccess else{throw GooseChatGPTError.invalidToken}
        return base64URL(Data(bytes))
    }
    static func base64URL(_ d:Data)->String{d.base64EncodedString().replacingOccurrences(of:"+",with:"-").replacingOccurrences(of:"/",with:"_").replacingOccurrences(of:"=",with:"")}
    static func decode64(_ s:String)->Data? {
        guard s.range(of:#"^[A-Za-z0-9_-]+$"#,options:.regularExpression) != nil,s.count % 4 != 1 else{return nil}
        var value=s.replacingOccurrences(of:"-",with:"+").replacingOccurrences(of:"_",with:"/")
        while value.count % 4 != 0 {value+="="}
        return Data(base64Encoded:value)
    }
    static func challenge(_ verifier:String)->String{base64URL(Data(SHA256.hash(data:Data(verifier.utf8))))}
    static func issuedID(_ id:String)->Bool{id.range(of:#"^oaiapp_[A-Za-z0-9_-]{3,240}$"#,options:.regularExpression) != nil}
    static func scopeSet(_ scope:String?)->Set<String>{Set((scope ?? "").split(separator:" ").map(String.init))}
    static func authorizationURL(client:String,host:String,redirect:String,state:String,nonce:String,verifier:String,email:String?=nil,hint:String?=nil,consent:Bool=false)->URL {
        var parts=URLComponents(url:auth,resolvingAgainstBaseURL:false)!
        var values=["client_id":client,"ext_agent_host_id":host,"response_type":"code","redirect_uri":redirect,
                    "scope":allScopes.sorted().joined(separator:" "),"resource":resource,"state":state,"nonce":nonce,"code_challenge_method":"S256","code_challenge":challenge(verifier)]
        if client=="dynamic_agent_client" {values["agent_name_hint"]="Yet Another Goose"}
        else {
            if let email {values["login_hint"]=email}
            if let hint {values["id_token_hint"]=hint}
            if consent {values["prompt"]="consent"}
        }
        parts.queryItems=values.sorted{$0.key<$1.key}.map{URLQueryItem(name:$0.key,value:$0.value)}
        // RFC 3986 query encoding: remove literal '+' to avoid form parsers interpreting it as space.
        parts.percentEncodedQuery=parts.percentEncodedQuery?.replacingOccurrences(of:"+",with:"%2B")
        return parts.url!
    }
    static func form(_ fields:[String:String])->Data {
        let allowed=CharacterSet(charactersIn:"ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~")
        func encode(_ s:String)->String{s.addingPercentEncoding(withAllowedCharacters:allowed) ?? ""}
        return Data(fields.sorted{$0.key<$1.key}.map{encode($0.key)+"="+encode($0.value)}.joined(separator:"&").utf8)
    }
    struct Callback {let code:String;let client:String}
    static func callback(_ raw:String,state:String,client:String)->Result<Callback,GooseChatGPTError>? {
        guard raw.utf8.count<=32768,raw.hasPrefix("/auth/callback?"),let p=URLComponents(string:"http://127.0.0.1"+raw),
              p.path=="/auth/callback",p.fragment==nil,let items=p.queryItems else{return nil}
        var fields=[String:String]()
        for item in items {guard fields[item.name]==nil,let value=item.value else{return nil};fields[item.name]=value}
        guard let supplied=fields["state"],supplied==state else{return nil}
        if fields["error"] != nil {return .failure(.denied)}
        guard let code=fields["code"],!code.isEmpty,code.utf8.count<16384 else{return .failure(.invalidCallback)}
        let issued=fields["client_id"] ?? client
        guard issuedID(issued),client=="dynamic_agent_client" || client==issued else{return .failure(.invalidCallback)}
        return .success(.init(code:code,client:issued))
    }
    static func trustedAuthURL(_ raw:String)->URL? {
        guard let u=URL(string:raw),u.scheme=="https",u.host=="auth.openai.com",u.port==nil,u.user==nil,u.password==nil,u.query==nil,u.fragment==nil else{return nil}
        return u
    }
}

// Listener binds only 127.0.0.1 and accepts one state-bound HTTP callback.
private final class GooseChatGPTLoopback:@unchecked Sendable {
    private let queue=DispatchQueue(label:"goose.chatgpt.loopback")
    private var listener:NWListener?
    private var startWait:CheckedContinuation<UInt16,Error>?
    private var resultWait:CheckedContinuation<GooseChatGPTOAuth.Callback,Error>?
    private var result:Result<GooseChatGPTOAuth.Callback,Error>?
    private var connections:[ObjectIdentifier:NWConnection]=[:]
    private var state=""
    private var client=""
    func start(state:String,client:String) async throws->UInt16 {
        try await withTaskCancellationHandler(operation:{
            try await withCheckedThrowingContinuation { continuation in
                queue.async { [self] in
                    if self.result != nil {continuation.resume(throwing:CancellationError());return}
                    self.state=state;self.client=client;self.startWait=continuation
                    do {
                        let parameters=NWParameters.tcp
                        parameters.requiredLocalEndpoint = .hostPort(host:.ipv4(IPv4Address("127.0.0.1")!),port:.any)
                        let l=try NWListener(using:parameters,on:.any)
                        self.listener=l
                        l.stateUpdateHandler={ [weak self=self] state in
                            guard let self else{return}
                            switch state {
                            case .ready:
                                if let port=self.listener?.port?.rawValue {self.startWait?.resume(returning:port);self.startWait=nil}
                                else {self.finish(.failure(GooseChatGPTError.invalidCallback))}
                            case .failed: self.finish(.failure(GooseChatGPTError.invalidCallback))
                            default:break
                            }
                        }
                        l.newConnectionHandler={ [weak self=self] c in self?.accept(c) }
                        l.start(queue:self.queue)
                        self.queue.asyncAfter(deadline:.now()+180){[weak self=self] in self?.finish(.failure(GooseChatGPTError.timeout))}
                    }catch{self.finish(.failure(error))}
                }
            }
        },onCancel:{self.cancel()})
    }
    func wait() async throws->GooseChatGPTOAuth.Callback {
        try await withTaskCancellationHandler(operation:{
            try await withCheckedThrowingContinuation { continuation in
                queue.async {
                    if let result=self.result{continuation.resume(with:result)}
                    else {self.resultWait=continuation}
                }
            }
        },onCancel:{self.cancel()})
    }
    func cancel(){queue.async{self.finish(.failure(CancellationError()))}}
    private func finish(_ value:Result<GooseChatGPTOAuth.Callback,Error>){
        guard result==nil else{return}
        result=value;listener?.cancel();listener=nil
        for c in connections.values{c.cancel()};connections.removeAll()
        if let c=startWait {c.resume(throwing:GooseChatGPTError.invalidCallback);startWait=nil}
        resultWait?.resume(with:value);resultWait=nil
    }
    private func accept(_ c:NWConnection){
        guard result==nil,connections.count<12 else{c.cancel();return}
        let id=ObjectIdentifier(c);connections[id]=c
        c.stateUpdateHandler={[weak self] state in
            switch state {case .failed,.cancelled:self?.connections.removeValue(forKey:id);default:break}
        }
        c.start(queue:queue);read(c,data:Data())
        queue.asyncAfter(deadline:.now()+8){[weak self,weak c] in if let c,self?.connections[id] != nil {c.cancel();self?.connections.removeValue(forKey:id)}}
    }
    private func read(_ c:NWConnection,data:Data){
        c.receive(minimumIncompleteLength:1,maximumLength:4096){[weak self] chunk,_,ended,error in
            guard let self,self.result==nil else{c.cancel();return}
            var buffer=data;buffer.append(chunk ?? Data())
            guard buffer.count<=32768,error==nil else{c.cancel();return}
            if let end=buffer.range(of:Data("\r\n\r\n".utf8)){
                guard let header=String(data:buffer[..<end.lowerBound],encoding:.utf8),
                      let line=header.components(separatedBy:"\r\n").first else{c.cancel();return}
                let parts=line.split(separator:" ")
                let value = parts.count==3 && parts[0]=="GET" ? GooseChatGPTOAuth.callback(String(parts[1]),state:self.state,client:self.client):nil
                let okay:Bool
                if case .success?=value {okay=true}else{okay=false}
                let text=okay ? "Authorization received. Return to Yet Another Goose to finish." : "Authorization was not accepted. Return to Yet Another Goose."
                let body=Data(text.utf8)
                let headers="HTTP/1.1 \(okay ? "200 OK":"400 Bad Request")\r\nContent-Type: text/plain; charset=utf-8\r\nContent-Length: \(body.count)\r\nCache-Control: no-store\r\nReferrer-Policy: no-referrer\r\nConnection: close\r\n\r\n"
                var response=Data(headers.utf8);response.append(body)
                c.send(content:response,completion:.contentProcessed{[weak self] _ in
                    c.cancel();self?.connections.removeValue(forKey:ObjectIdentifier(c))
                    if let value{
                        self?.finish(value.mapError{$0 as Error})
                    }
                })
            }else if ended{c.cancel()}else{self.read(c,data:buffer)}
        }
    }
}

private struct GooseChatGPTToken:Codable {
    let access_token:String?
    let refresh_token:String?
    let id_token:String?
    let token_type:String?
    let expires_in:Double?
    let scope:String?
    let earliest_refresh_at:Double?
}
private struct GooseChatGPTRegistration:Codable {
    let issuer:String
    let subject:String
    let clientID:String
    var email:String?
    var access:String?
    var refresh:String?
    var idToken:String?
    var scopes:Set<String>
    var expiresAt:Date?
    var earliestRefreshAt:Date?
    var planEnabled:Bool{GooseChatGPTOAuth.planScopes.isSubset(of:scopes)}
    var connected:Bool{planEnabled && access?.isEmpty==false && refresh?.isEmpty==false}
    mutating func clearTokens(){access=nil;refresh=nil;idToken=nil;expiresAt=nil;earliestRefreshAt=nil;scopes=[]}
}
private struct GooseChatGPTState:Codable {
    var hostID:String="urn:uuid:"+UUID().uuidString.lowercased()
    var activeID:String?
    var accounts:[GooseChatGPTRegistration]=[]
    var active:GooseChatGPTRegistration?{accounts.first{$0.clientID==activeID}}
    mutating func set(_ account:GooseChatGPTRegistration){
        if let i=accounts.firstIndex(where:{$0.clientID==account.clientID}){accounts[i]=account}
        else {accounts.append(account)}
        activeID=account.clientID
    }
}

// Owner-only storage and a process-wide advisory lock. Atomic replace
// prevents a rotated token from becoming a partially-written credential.
private struct GooseChatGPTStorage {
    let directory:URL
    var file:URL{directory.appendingPathComponent("registrations.json")}
    func prepare() throws {
        try FileManager.default.createDirectory(at:directory,withIntermediateDirectories:true,attributes:[.posixPermissions:0o700])
        var info=stat()
        guard lstat(directory.path,&info)==0,info.st_uid==getuid(),(info.st_mode&S_IFMT)==S_IFDIR,(info.st_mode&0o077)==0 else{throw GooseChatGPTError.storage}
    }
    func lock() throws->Int32 {
        try prepare()
        let fd=open(directory.appendingPathComponent("oauth.lock").path,O_RDWR|O_CREAT|O_NOFOLLOW,0o600)
        guard fd>=0 else{throw GooseChatGPTError.storage}
        var info=stat()
        guard fstat(fd,&info)==0,info.st_uid==getuid(),(info.st_mode&S_IFMT)==S_IFREG,(info.st_mode&0o077)==0,info.st_nlink==1 else{close(fd);throw GooseChatGPTError.storage}
        guard flock(fd,LOCK_EX|LOCK_NB)==0 else{close(fd);throw GooseChatGPTError.busy}
        return fd
    }
    func unlock(_ fd:Int32){_ = flock(fd,LOCK_UN);close(fd)}
    func read() throws->GooseChatGPTState {
        try prepare()
        let fd=open(file.path,O_RDONLY|O_NOFOLLOW)
        if fd<0 && errno==ENOENT{return GooseChatGPTState()}
        guard fd>=0 else{throw GooseChatGPTError.storage}
        let handle=FileHandle(fileDescriptor:fd,closeOnDealloc:true)
        defer{try? handle.close()}
        var info=stat()
        guard fstat(fd,&info)==0,info.st_uid==getuid(),(info.st_mode&S_IFMT)==S_IFREG,(info.st_mode&0o077)==0,info.st_nlink==1,info.st_size<=2_097_152 else{throw GooseChatGPTError.storage}
        let state=try JSONDecoder().decode(GooseChatGPTState.self,from:handle.readToEnd() ?? Data())
        guard state.hostID.hasPrefix("urn:uuid:"),UUID(uuidString:String(state.hostID.dropFirst(9))) != nil,
              Set(state.accounts.map{$0.clientID}).count==state.accounts.count,
              state.accounts.allSatisfy({GooseChatGPTOAuth.issuedID($0.clientID) && !$0.subject.isEmpty && $0.issuer==GooseChatGPTOAuth.issuer}),
              state.activeID==nil || state.active != nil else{throw GooseChatGPTError.storage}
        return state
    }
    func write(_ state:GooseChatGPTState) throws {
        try prepare()
        let data=try JSONEncoder().encode(state)
        guard data.count<=2_097_152 else{throw GooseChatGPTError.storage}
        let tmp=directory.appendingPathComponent(".credentials-"+UUID().uuidString)
        let fd=open(tmp.path,O_WRONLY|O_CREAT|O_EXCL|O_NOFOLLOW,0o600)
        guard fd>=0 else{throw GooseChatGPTError.storage}
        let handle=FileHandle(fileDescriptor:fd,closeOnDealloc:true)
        defer{try? handle.close();_ = unlink(tmp.path)}
        try handle.write(contentsOf:data);try handle.synchronize()
        guard fchmod(fd,0o600)==0,rename(tmp.path,file.path)==0 else{throw GooseChatGPTError.storage}
        let dirfd=open(directory.path,O_RDONLY|O_DIRECTORY|O_NOFOLLOW)
        if dirfd>=0{_ = fsync(dirfd);close(dirfd)}
    }
}

private enum GooseChatGPTJWT {
    struct Identity{let sub:String;let email:String?}
    static func derLength(_ n:Int)->Data {
        if n<128{return Data([UInt8(n)])}
        var v=n,bytes=[UInt8]();while v>0{bytes.insert(UInt8(v&255),at:0);v>>=8}
        return Data([0x80|UInt8(bytes.count)]+bytes)
    }
    static func der(_ tag:UInt8,_ payload:Data)->Data{Data([tag])+derLength(payload.count)+payload}
    static func integer(_ data:Data)->Data {
        var bytes=Array(data);while bytes.count>1 && bytes.first==0{bytes.removeFirst()}
        if bytes.first.map({$0&0x80 != 0})==true{bytes.insert(0,at:0)}
        return der(2,Data(bytes))
    }
    static func publicRSA(_ modulus:Data,_ exponent:Data)->SecKey? {
        guard modulus.count>=256,modulus.count<=1024,exponent.count>=1,exponent.count<=8 else{return nil}
        let key=der(0x30,integer(modulus)+integer(exponent))
        let attr=[kSecAttrKeyType:kSecAttrKeyTypeRSA,kSecAttrKeyClass:kSecAttrKeyClassPublic,kSecAttrKeySizeInBits:modulus.count*8] as CFDictionary
        return SecKeyCreateWithData(key as CFData,attr,nil)
    }
    static func verify(_ token:String,jwks:Data,client:String,nonce:String?,expectedSubject:String?=nil,now:Date=Date()) throws->Identity {
        guard token.utf8.count<65536 else{throw GooseChatGPTError.invalidIdentity}
        let parts=token.split(separator:".",omittingEmptySubsequences:false).map(String.init)
        guard parts.count==3,let headerData=GooseChatGPTOAuth.decode64(parts[0]),let claimsData=GooseChatGPTOAuth.decode64(parts[1]),let signature=GooseChatGPTOAuth.decode64(parts[2]),
              let header=try? JSONSerialization.jsonObject(with:headerData) as? [String:Any],
              header["alg"] as? String=="RS256",let kid=header["kid"] as? String,!kid.isEmpty,
              header["crit"]==nil,header["jku"]==nil,header["jwk"]==nil,header["x5u"]==nil,
              let object=try? JSONSerialization.jsonObject(with:jwks) as? [String:Any],
              let keys=object["keys"] as? [[String:Any]] else{throw GooseChatGPTError.invalidIdentity}
        let matching=keys.filter{$0["kid"] as? String==kid && $0["kty"] as? String=="RSA" && ($0["alg"]==nil || $0["alg"] as? String=="RS256") && ($0["use"]==nil || $0["use"] as? String=="sig")}
        guard matching.count==1,let jwk=matching.first,let n=jwk["n"] as? String,let e=jwk["e"] as? String,let modulus=GooseChatGPTOAuth.decode64(n),let exponent=GooseChatGPTOAuth.decode64(e),
              let key=publicRSA(modulus,exponent),SecKeyVerifySignature(key,.rsaSignatureMessagePKCS1v15SHA256,Data((parts[0]+"."+parts[1]).utf8) as CFData,signature as CFData,nil),
              let claims=try? JSONSerialization.jsonObject(with:claimsData) as? [String:Any],
              claims["iss"] as? String==GooseChatGPTOAuth.issuer,let sub=claims["sub"] as? String,!sub.isEmpty,sub.count<2048,
              expectedSubject==nil || sub==expectedSubject,
              let exp=claims["exp"] as? Double,exp.isFinite,exp>now.timeIntervalSince1970-30,
              let iat=claims["iat"] as? Double,iat.isFinite,iat<=now.timeIntervalSince1970+30,
              (claims["nbf"] as? Double ?? 0)<=now.timeIntervalSince1970+30,
              nonce==nil || claims["nonce"] as? String==nonce else{throw GooseChatGPTError.invalidIdentity}
        let audience=(claims["aud"] as? [String]) ?? (claims["aud"] as? String).map{[$0]} ?? []
        guard audience.contains(client),audience.count==1 || claims["azp"] as? String==client,
              claims["azp"]==nil || claims["azp"] as? String==client else{throw GooseChatGPTError.invalidIdentity}
        let email=(claims["email_verified"] as? Bool)==true ? claims["email"] as? String:nil
        return .init(sub:sub,email:email)
    }
}

// Only fixed diagnostic labels are shown. Neither server-supplied event
// strings, response bodies nor message text enter the error description.
private enum GooseChatGPTWire {
    enum Media:String {
        case sse="SSE",json="JSON",html="HTML",text="TEXT",binary="BINARY",missing="NO_CONTENT_TYPE",other="OTHER"
    }
    static func media(_ response:HTTPURLResponse)->Media {
        let raw=response.value(forHTTPHeaderField:"Content-Type") ?? response.mimeType ?? ""
        let value=raw.split(separator:";",maxSplits:1).first?.trimmingCharacters(in:.whitespacesAndNewlines).lowercased() ?? ""
        switch value {
        case "text/event-stream":return .sse
        case "application/json","application/problem+json":return .json
        case "text/html","application/xhtml+xml":return .html
        case "text/plain":return .text
        case "application/octet-stream":return .binary
        case "":return .missing
        default:return .other
        }
    }
    static func sameEndpoint(_ received:URL?,_ requested:URL?)->Bool {
        guard let received,let requested,let lhs=URLComponents(url:received,resolvingAgainstBaseURL:false),let rhs=URLComponents(url:requested,resolvingAgainstBaseURL:false) else{return false}
        return lhs.scheme?.lowercased()=="https" && rhs.scheme?.lowercased()=="https" &&
        lhs.host?.lowercased()==rhs.host?.lowercased() && (lhs.port ?? 443)==(rhs.port ?? 443) &&
        lhs.user==nil && lhs.password==nil && lhs.fragment==nil &&
        lhs.percentEncodedPath==rhs.percentEncodedPath && lhs.percentEncodedQuery==rhs.percentEncodedQuery
    }
    static func category(_ type:String?)->String {
        switch type {
        case "response.output_text.delta":return "TEXT_DELTA"
        case "response.output_text.done":return "TEXT_DONE"
        case "response.completed":return "COMPLETED"
        case "response.failed","error":return "FAILED"
        case "response.incomplete":return "INCOMPLETE"
        case "response.created","response.in_progress":return "START"
        case "ping","heartbeat","keepalive":return "HEARTBEAT"
        case nil:return "NO_EVENT"
        default:return "OTHER_EVENT"
        }
    }
}

// Strict terminal validation with compatibility for standard event-name
// headers, optional final text events, CR/CRLF line endings and keepalives.
private struct GooseChatGPTSSE {
    var eventData:[String]=[]
    var eventName:String?
    var eventBytes=0
    var output=""
    var finalText:[Int:String]=[:]
    var completed=false
    var sawFrame=false
    var lastCategory="NO_EVENT"
    var firstLine=true
    let diagnosticPrefix:String
    init(diagnosticPrefix:String="HTTP 200/SSE"){self.diagnosticPrefix=diagnosticPrefix}
    private func failure(_ code:String)->GooseChatGPTError{.protocolFailure(diagnosticPrefix+"/"+code)}
    mutating func line(_ received:String)throws {
        guard !completed else{return}
        var line=received
        if firstLine {firstLine=false;if line.hasPrefix("\u{FEFF}") {line.removeFirst()}}
        if line.isEmpty {try dispatch();return}
        if line.hasPrefix(":"){sawFrame=true;return}
        let separator=line.firstIndex(of:":")
        let field=separator.map{String(line[..<$0])} ?? line
        var value=separator.map{String(line[line.index(after:$0)...])} ?? ""
        if value.hasPrefix(" "){value.removeFirst()}
        switch field {
        case "event":sawFrame=true;eventName=value
        case "data":
            sawFrame=true;eventBytes+=value.utf8.count
            guard eventBytes<=1_048_576,eventData.count<16384 else{throw GooseChatGPTError.tooLarge}
            eventData.append(value)
        case "id","retry":break
        default:
            // Unknown SSE fields are normally ignored. But a raw JSON/HTML
            // payload before any framing is not an SSE response.
            if !sawFrame && (line.hasPrefix("{") || line.hasPrefix("[") || line.hasPrefix("<")){
                throw failure("NOT_SSE")
            }
        }
    }
    mutating func dispatch()throws {
        let name=eventName,raw=eventData.joined(separator:"\n")
        eventData=[];eventName=nil;eventBytes=0
        if raw.isEmpty || raw=="[DONE]"{return}
        if ["ping","heartbeat","keepalive"].contains(name ?? ""){lastCategory="HEARTBEAT";return}
        guard let obj=try? JSONSerialization.jsonObject(with:Data(raw.utf8)) as? [String:Any] else {
            throw failure("INVALID_JSON/"+GooseChatGPTWire.category(name))
        }
        let payloadType=obj["type"] as? String
        if let name,name.hasPrefix("response."),let payloadType,payloadType != name {
            throw failure("EVENT_MISMATCH/"+GooseChatGPTWire.category(name))
        }
        // SSE event name is authoritative when the JSON omits a type.
        guard let type=payloadType ?? name else {
            if let inner=obj["error"] as? [String:Any],let code=inner["code"] as? String {throw GooseChatGPTError.server(400,code)}
            throw failure("MISSING_EVENT_TYPE")
        }
        lastCategory=GooseChatGPTWire.category(type)
        switch type {
        case "response.output_text.delta":
            guard let delta=obj["delta"] as? String else{throw failure("INVALID_TEXT_DELTA")}
            output+=delta
            if output.utf8.count>512_000 {throw GooseChatGPTError.tooLarge}
        case "response.output_text.done":
            if let text=obj["text"] as? String {
                let oi=obj["output_index"] as? Int ?? 0,ci=obj["content_index"] as? Int ?? 0
                if (0..<1000).contains(oi),(0..<1000).contains(ci) {finalText[oi*1000+ci]=text}
                if finalText.values.reduce(0,{$0+$1.utf8.count})>512_000 {throw GooseChatGPTError.tooLarge}
            }
        case "response.completed":
            let response=obj["response"] as? [String:Any]
            if let status=response?["status"] as? String,status != "completed" {throw failure("COMPLETED_STATUS_MISMATCH")}
            // Some streams send only final text items without deltas.
            // Use the completed response's output_text content if present;
            // never expose reasoning, tool outputs, or a partial result.
            if output.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty {
                let items=response?["output"] as? [[String:Any]] ?? []
                let text=items.filter{$0["type"] as? String=="message" && $0["role"] as? String=="assistant"}.flatMap{$0["content"] as? [[String:Any]] ?? []}.filter{$0["type"] as? String=="output_text"}.compactMap{$0["text"] as? String}.joined(separator:"\n")
                output=text.isEmpty ? finalText.keys.sorted().compactMap{finalText[$0]}.joined(separator:"\n"):text
                if output.utf8.count>512_000 {throw GooseChatGPTError.tooLarge}
            }
            completed=true
        case "response.failed","response.incomplete","error":
            let response=obj["response"] as? [String:Any],error=(response?["error"] as? [String:Any]) ?? (obj["error"] as? [String:Any])
            if let code=error?["code"] as? String ?? obj["code"] as? String {throw GooseChatGPTError.server(400,code)}
            throw failure("TERMINAL_FAILURE/"+lastCategory)
        default:break
        }
    }
    mutating func finish()throws->String {
        try dispatch()
        guard completed else{throw failure("NO_COMPLETED/"+lastCategory)}
        let text=output.trimmingCharacters(in:.whitespacesAndNewlines)
        guard !text.isEmpty else{throw failure("COMPLETED_WITHOUT_TEXT")}
        return text
    }
}

private final class GooseChatGPTNoRedirect:NSObject,URLSessionTaskDelegate,@unchecked Sendable {
    func urlSession(_ session:URLSession,task:URLSessionTask,willPerformHTTPRedirection response:HTTPURLResponse,newRequest request:URLRequest,completionHandler:@escaping(URLRequest?)->Void){completionHandler(nil)}
}

actor GooseChatGPT {
    static let shared=GooseChatGPT()
    struct AccountSummary:Identifiable,Sendable {
        let id:String;let email:String?;let label:String;let active:Bool;let connected:Bool
    }
    private let storage:GooseChatGPTStorage
    private let session:URLSession
    private var mutating=false
        private var currentRequests=0
    init(directory:URL?=nil,configuration:URLSessionConfiguration?=nil) {
        let base=FileManager.default.urls(for:.applicationSupportDirectory,in:.userDomainMask).first!
        storage=GooseChatGPTStorage(directory:directory ?? base.appendingPathComponent("Yet Another Goose/chatgpt-oauth",isDirectory:true))
        let config=configuration ?? .ephemeral
        config.urlCache=nil;config.httpCookieStorage=nil;config.httpShouldSetCookies=false;config.urlCredentialStorage=nil
        config.timeoutIntervalForRequest=45;config.timeoutIntervalForResource=150
        session=URLSession(configuration:config,delegate:GooseChatGPTNoRedirect(),delegateQueue:nil)
    }
    func status()->(connected:Bool,email:String?,detail:String) {
        guard let state=try? storage.read(),let active=state.active else{return (false,nil,"Вход в ChatGPT не выполнен.")}
        if mutating{return (false,active.email,"Выполняется операция входа или выхода.")}
        if active.connected{return (true,active.email,"Подключена подписка ChatGPT.")}
        if !active.planEnabled,active.idToken != nil{return (false,active.email,GooseChatGPTError.missingScope.localizedDescription)}
        return (false,active.email,"Войди заново в сохранённый аккаунт ChatGPT.")
    }
    func accounts()->[AccountSummary] {
        guard let state=try? storage.read() else{return []}
        return state.accounts.map{a in .init(id:a.clientID,email:a.email,label:(a.email ?? "Аккаунт ChatGPT")+" · "+String(a.clientID.suffix(6)),active:a.clientID==state.activeID,connected:a.connected)}
    }
    func switchAccount(id:String)throws {
        guard !mutating,currentRequests==0 else{throw GooseChatGPTError.busy}
        let fd=try storage.lock();defer{storage.unlock(fd)}
        var state=try storage.read()
        guard state.accounts.contains(where:{$0.clientID==id}) else{throw GooseChatGPTError.disconnected}
        state.activeID=id;try storage.write(state)
    }
    func signIn() async throws {try await signIn(accountID:try storage.read().activeID)}
    func signInNewAccount() async throws {try await signIn(accountID:nil)}
    func signIn(accountID:String?) async throws {
        guard !mutating,currentRequests==0 else{throw GooseChatGPTError.busy}
        mutating=true;defer{mutating=false}
        let fd=try storage.lock();defer{storage.unlock(fd)}
        var state=try storage.read()
        let saved=state.accounts.first{$0.clientID==accountID}
        guard accountID==nil || saved != nil else{throw GooseChatGPTError.disconnected}
        // Persist the stable host ID before the first authorization.
        try storage.write(state)
        // On invalid_grant the one-time code cannot be reused. Retry one
        // fresh authorization with the issued client ID retained in memory.
        var client=saved?.clientID ?? "dynamic_agent_client"
        var lastResponse:GooseChatGPTOAuth.Callback?,lastNonce:String?,lastToken:GooseChatGPTToken?
        for attempt in 0..<2 {
            let randomState=try GooseChatGPTOAuth.random(),nonce=try GooseChatGPTOAuth.random(),verifier=try GooseChatGPTOAuth.random()
            let callback=GooseChatGPTLoopback();defer{callback.cancel()}
            let port=try await callback.start(state:randomState,client:client)
            let redirect="http://127.0.0.1:\(port)/auth/callback"
            let url=GooseChatGPTOAuth.authorizationURL(client:client,host:state.hostID,redirect:redirect,state:randomState,nonce:nonce,verifier:verifier,email:saved?.email,hint:saved?.idToken,consent:saved?.planEnabled==false)
            let opened=await MainActor.run{NSWorkspace.shared.open(url)}
            guard opened else{throw GooseChatGPTError.invalidCallback}
            let response=try await callback.wait()
            do {
                lastToken=try await exchange(["grant_type":"authorization_code","client_id":response.client,"code":response.code,"code_verifier":verifier,"redirect_uri":redirect,"resource":GooseChatGPTOAuth.resource])
                lastResponse=response;lastNonce=nonce;break
            }catch {
                if attempt==0,let e=error as? GooseChatGPTError,case .server(_,"invalid_grant")=e {
                    client=response.client;continue
                }
                throw error
            }
        }
        guard let token=lastToken,let response=lastResponse,let nonce=lastNonce else{throw GooseChatGPTError.invalidToken}
        guard let idToken=token.id_token else{throw GooseChatGPTError.invalidIdentity}
        let identity=try await validate(idToken,client:response.client,nonce:nonce,subject:saved?.subject)
        guard !state.accounts.contains(where:{$0.clientID==response.client && $0.subject != identity.sub}) else{throw GooseChatGPTError.invalidIdentity}
        var account=GooseChatGPTRegistration(issuer:GooseChatGPTOAuth.issuer,subject:identity.sub,clientID:response.client,email:identity.email,access:nil,refresh:nil,idToken:idToken,scopes:GooseChatGPTOAuth.scopeSet(token.scope),expiresAt:nil,earliestRefreshAt:nil)
        if account.planEnabled {try Self.applyTokens(token,to:&account,requireScope:true)}
        else if let refresh=token.refresh_token,Self.safeCredential(refresh) {
            // A declined plan grant can still have a renewable identity
            // session. Store only its refresh token for explicit revocation;
            // never expose it to inference, as connected is scope-gated.
            account.refresh=refresh
        }
        state.set(account);try storage.write(state)
        if !account.planEnabled{throw GooseChatGPTError.missingScope}
    }
    private func discovery() async throws->[String:Any] {
        let data=try await bounded(URLRequest(url:GooseChatGPTOAuth.discovery),limit:262144)
        guard let obj=try JSONSerialization.jsonObject(with:data) as? [String:Any],obj["issuer"] as? String==GooseChatGPTOAuth.issuer else{throw GooseChatGPTError.invalidIdentity}
        return obj
    }
    private func validate(_ token:String,client:String,nonce:String?,subject:String?) async throws->GooseChatGPTJWT.Identity {
        let config=try await discovery()
        guard let jwks=config["jwks_uri"] as? String,let url=GooseChatGPTOAuth.trustedAuthURL(jwks) else{throw GooseChatGPTError.invalidIdentity}
        let data=try await bounded(URLRequest(url:url),limit:524288)
        return try GooseChatGPTJWT.verify(token,jwks:data,client:client,nonce:nonce,expectedSubject:subject)
    }
    private func exchange(_ fields:[String:String]) async throws->GooseChatGPTToken {
        var req=URLRequest(url:GooseChatGPTOAuth.token);req.httpMethod="POST";req.setValue("application/x-www-form-urlencoded",forHTTPHeaderField:"Content-Type");req.httpBody=GooseChatGPTOAuth.form(fields)
        return try JSONDecoder().decode(GooseChatGPTToken.self,from:await bounded(req,limit:262144))
    }
    private static func safeCredential(_ token:String)->Bool {
        !token.isEmpty && token.utf8.count<=65536 && token.utf8.allSatisfy{$0>=33 && $0<=126}
    }
    private static func applyTokens(_ token:GooseChatGPTToken,to account:inout GooseChatGPTRegistration,requireScope:Bool)throws {
        guard token.token_type?.lowercased()=="bearer",let access=token.access_token,!access.isEmpty,let refresh=token.refresh_token,!refresh.isEmpty,
              safeCredential(access),safeCredential(refresh),
              let expires=token.expires_in,expires.isFinite,expires>0,expires<=86400 else{throw GooseChatGPTError.invalidToken}
        if let scope=token.scope{account.scopes=GooseChatGPTOAuth.scopeSet(scope)}
        else if requireScope{throw GooseChatGPTError.missingScope}
        guard account.planEnabled else{throw GooseChatGPTError.missingScope}
        account.access=access;account.refresh=refresh
        account.expiresAt=Date().addingTimeInterval(expires)
        account.earliestRefreshAt=token.earliest_refresh_at.flatMap{$0.isFinite ? Date(timeIntervalSince1970:$0):nil}
    }
    // Only one refresh per account/process at once; other requests wait briefly.
    private func accessToken(expectedAccountID:String?=nil) async throws->String {
        while mutating {try Task.checkCancellation();try await Task.sleep(for:.milliseconds(150))}
        let fd=try storage.lock();defer{storage.unlock(fd)}
        var state=try storage.read()
        guard expectedAccountID==nil || expectedAccountID==state.activeID else{throw GooseChatGPTError.disconnected}
        guard var active=state.active,active.connected,let access=active.access,let refresh=active.refresh else{throw GooseChatGPTError.disconnected}
        let now=Date()
        if let expiry=active.expiresAt,expiry.timeIntervalSince(now)>90 || (expiry>now && (active.earliestRefreshAt ?? .distantPast)>now){return access}
        mutating=true;defer{mutating=false}
        do {
            let token=try await exchange(["grant_type":"refresh_token","client_id":active.clientID,"refresh_token":refresh,"resource":GooseChatGPTOAuth.resource])
            if let id=token.id_token {
                let identity=try await validate(id,client:active.clientID,nonce:nil,subject:active.subject)
                active.idToken=id;active.email=identity.email ?? active.email
            }
            try Self.applyTokens(token,to:&active,requireScope:false)
            state.set(active);try storage.write(state)
            return active.access!
        } catch {
            if let e=error as? GooseChatGPTError,e.terminalRefresh {active.clearTokens();state.set(active);try storage.write(state)}
            if let e=error as? GooseChatGPTError {
                switch e {
                case .missingScope,.invalidIdentity,.invalidToken:
                    active.clearTokens();state.set(active);try storage.write(state)
                default:break
                }
            }
            throw error
        }
    }
    func signOut() async throws {
        guard !mutating,currentRequests==0 else{throw GooseChatGPTError.busy}
        mutating=true;defer{mutating=false}
        let fd=try storage.lock();defer{storage.unlock(fd)}
        var state=try storage.read()
        guard var active=state.active else{return}
        var revoked=true
        if let refresh=active.refresh {
            revoked=false
            for attempt in 0..<3 {
                do {
                    let metadata=try await discovery()
                    guard let raw=metadata["revocation_endpoint"] as? String,let endpoint=GooseChatGPTOAuth.trustedAuthURL(raw) else{throw GooseChatGPTError.invalidIdentity}
                    var req=URLRequest(url:endpoint);req.httpMethod="POST";req.setValue("application/x-www-form-urlencoded",forHTTPHeaderField:"Content-Type");req.httpBody=GooseChatGPTOAuth.form(["token":refresh,"token_type_hint":"refresh_token","client_id":active.clientID])
                    _=try await bounded(req,limit:65536);revoked=true;break
                }catch {
                    if let e=error as? GooseChatGPTError,case .server(let status,_)=e,status<500{break}
                    if Task.isCancelled{break}
                    if attempt<2{try? await Task.sleep(for:.seconds(attempt+1))}
                }
            }
        }
        active.clearTokens();state.set(active);try storage.write(state)
        if !revoked{throw GooseChatGPTError.remoteLogoutUnconfirmed}
    }
    private func serverError(_ status:Int,data:Data)->GooseChatGPTError {
        let object=(try? JSONSerialization.jsonObject(with:data)) as? [String:Any]
        let inner=object?["error"] as? [String:Any]
        let code=(inner?["code"] as? String) ?? (object?["error"] as? String) ?? "unknown"
        return .server(status,code)
    }
    private func bounded(_ request:URLRequest,limit:Int) async throws->Data {
        let (bytes,response)=try await session.bytes(for:request)
        guard let http=response as? HTTPURLResponse else{throw GooseChatGPTError.protocolFailure("NON_HTTP_RESPONSE")}
        guard GooseChatGPTWire.sameEndpoint(http.url,request.url) else{throw GooseChatGPTError.protocolFailure("HTTP \(http.statusCode)/ENDPOINT_MISMATCH")}
        guard http.expectedContentLength<=Int64(limit) else{throw GooseChatGPTError.tooLarge}
        var data=Data()
        for try await b in bytes {try Task.checkCancellation();guard data.count<limit else{throw GooseChatGPTError.tooLarge};data.append(b)}
        guard http.statusCode==200 else{throw serverError(http.statusCode,data:data)}
        return data
    }
    func models() async throws->[GooseProviderModel] {
        guard !mutating || currentRequests>0 else{throw GooseChatGPTError.busy}
        currentRequests+=1;defer{currentRequests-=1}
        let token=try await accessToken()
        var req=URLRequest(url:GooseChatGPTOAuth.modelURL);req.setValue("Bearer "+token,forHTTPHeaderField:"Authorization")
        let data=try await bounded(req,limit:1_048_576)
        guard let obj=try JSONSerialization.jsonObject(with:data) as? [String:Any],let models=obj["models"] as? [[String:Any]] else{throw GooseChatGPTError.protocolFailure("MODELS/INVALID_JSON_SCHEMA")}
        var seen=Set<String>()
        return models.compactMap {m in
            guard m["visibility"] as? String=="list",let slug=m["slug"] as? String,let name=m["display_name"] as? String,!slug.isEmpty,!name.isEmpty,seen.insert(slug).inserted else{return nil}
            return GooseProviderModel(id:slug,name:name)
        }
    }
    func respond(model:String,instructions:String,messages:[GooseProviderMessage],expectedAccountID:String?=nil) async throws->String {
        guard !mutating || currentRequests>0 else{throw GooseChatGPTError.busy}
        guard !model.isEmpty,model.count<=240,!messages.isEmpty,messages.count<=100,messages.allSatisfy({["user","assistant"].contains($0.role)}),messages.last?.role=="user" else{throw GooseChatGPTError.protocolFailure("INVALID_LOCAL_INPUT")}
        let payload:[String:Any]=["model":model,"instructions":instructions,"input":messages.map{["role":$0.role,"content":$0.content]},"store":false,"stream":true]
        let data=try JSONSerialization.data(withJSONObject:payload)
        guard data.count<=524288 else{throw GooseChatGPTError.tooLarge}
        if let expectedAccountID,expectedAccountID != (try storage.read()).activeID {throw GooseChatGPTError.disconnected}
        currentRequests+=1;defer{currentRequests-=1}
        let token=try await accessToken(expectedAccountID:expectedAccountID)
        var req=URLRequest(url:GooseChatGPTOAuth.responseURL);req.httpMethod="POST";req.setValue("Bearer "+token,forHTTPHeaderField:"Authorization");req.setValue("application/json",forHTTPHeaderField:"Content-Type");req.setValue("text/event-stream",forHTTPHeaderField:"Accept");req.httpBody=data
        let (bytes,response)=try await session.bytes(for:req)
        guard let http=response as? HTTPURLResponse else{throw GooseChatGPTError.protocolFailure("NON_HTTP_RESPONSE")}
        guard GooseChatGPTWire.sameEndpoint(http.url,req.url) else{throw GooseChatGPTError.protocolFailure("HTTP \(http.statusCode)/ENDPOINT_MISMATCH")}
        if http.statusCode != 200 {
            var raw=Data();for try await b in bytes{guard raw.count<65536 else{break};raw.append(b)}
            let failure=serverError(http.statusCode,data:raw)
            if case .server(_,let code)=failure,code=="unknown" {
                throw GooseChatGPTError.protocolFailure("HTTP \(http.statusCode)/"+GooseChatGPTWire.media(http).rawValue+"/ADMISSION")
            }
            throw failure
        }
        let media=GooseChatGPTWire.media(http)
        let diagnostic="HTTP \(http.statusCode)/"+media.rawValue
        // Never treat a successful HTTP JSON/HTML body as a completed stream.
        // A nonstandard MIME header may still contain SSE; inspect only its
        // framing and completed event rather than trusting the header alone.
        if media == .html {throw GooseChatGPTError.protocolFailure(diagnostic+"/NOT_SSE")}
        var parser=GooseChatGPTSSE(diagnosticPrefix:diagnostic),line=Data(),total=0,previousCR=false
        for try await b in bytes {
            try Task.checkCancellation();total+=1;guard total<=4_194_304 else{throw GooseChatGPTError.tooLarge}
            if b==10 && previousCR {previousCR=false;continue}
            previousCR=(b==13)
            if b==10 || b==13 {
                guard let text=String(data:line,encoding:.utf8) else{throw GooseChatGPTError.protocolFailure(diagnostic+"/INVALID_UTF8")}
                try parser.line(text);line.removeAll(keepingCapacity:true)
                if parser.completed {break}
            }else{
                guard line.count<1_048_576 else{throw GooseChatGPTError.tooLarge}
                line.append(b)
            }
        }
        if !line.isEmpty {
            guard let text=String(data:line,encoding:.utf8) else{throw GooseChatGPTError.protocolFailure(diagnostic+"/INVALID_UTF8")}
            try parser.line(text)
        }
        return try parser.finish()
    }
}

// All fixtures use generated test identities, synthetic content and a
// private temporary directory; no account credentials, browser or OpenAI requests.
extension GooseChatGPT {
    static func fixtureChecks()->Bool {
        do {
            let state="state-fixture",client="oaiapp_fixture"
            guard GooseChatGPTOAuth.challenge("dBjftJeZ4CVP-mB92K27uhbUJU1p1r_wW1gFWFOEjXk")=="E9Melhoa2OwvFrEMTJguCHaoeK1t8URWbuGJSstw-cM",
                  GooseChatGPTOAuth.callback("/auth/callback?state=wrong&code=x&client_id=oaiapp_other",state:state,client:client)==nil,
                  GooseChatGPTOAuth.callback("/auth/callback?state=state-fixture&state=state-fixture&code=x",state:state,client:client)==nil,
                  GooseChatGPTOAuth.callback("/bad?state=state-fixture&code=x",state:state,client:client)==nil else{return false}
            guard case .success(let cb)?=GooseChatGPTOAuth.callback("/auth/callback?state=state-fixture&code=test&client_id=oaiapp_fixture",state:state,client:"dynamic_agent_client"),cb.client==client,cb.code=="test",
                  case .failure?=GooseChatGPTOAuth.callback("/auth/callback?state=state-fixture&error=access_denied",state:state,client:client),
                  case .failure?=GooseChatGPTOAuth.callback("/auth/callback?state=state-fixture&code=x&client_id=oaiapp_other",state:state,client:client),
                  case .failure?=GooseChatGPTOAuth.callback("/auth/callback?state=state-fixture&code=x",state:state,client:"dynamic_agent_client") else{return false}
            let url=GooseChatGPTOAuth.authorizationURL(client:"dynamic_agent_client",host:"urn:uuid:fixture",redirect:"http://127.0.0.1:2345/auth/callback",state:state,nonce:"nonce-fixture",verifier:"verifier")
            let query=URLComponents(url:url,resolvingAgainstBaseURL:false)?.queryItems ?? []
            guard query.contains(where:{$0.name=="agent_name_hint" && $0.value=="Yet Another Goose"}),query.contains(where:{$0.name=="resource" && $0.value=="https://api.openai.com/v1"}),
                  !query.contains(where:{$0.name=="client_secret"}),GooseChatGPTOAuth.trustedAuthURL("https://auth.openai.com.evil.test/.well-known/jwks.json")==nil else{return false}
            guard GooseChatGPTWire.sameEndpoint(URL(string:"https://API.OPENAI.COM:443/v1/responses"),GooseChatGPTOAuth.responseURL),
                  !GooseChatGPTWire.sameEndpoint(URL(string:"https://api.openai.com.evil.invalid/v1/responses"),GooseChatGPTOAuth.responseURL),
                  !GooseChatGPTWire.sameEndpoint(URL(string:"https://api.openai.com/backend-api/responses"),GooseChatGPTOAuth.responseURL) else{return false}
            var parser=GooseChatGPTSSE()
            try parser.line(#"data: {"type":"response.output_text.delta","delta":"Hello"}"#);try parser.line("")
            try parser.line(#"data: {"type":"response.output_text.delta","delta":" world"}"#);try parser.line("")
            try parser.line(#"data: {"type":"response.completed","response":{"status":"completed"}}"#);try parser.line("")
            guard try parser.finish()=="Hello world" else{return false}
            var incomplete=GooseChatGPTSSE();try incomplete.line(#"data: {"type":"response.output_text.delta","delta":"partial"}"#)
            guard (try? incomplete.finish())==nil else{return false}
            var failed=GooseChatGPTSSE();try failed.line(#"data: {"type":"response.failed","response":{"error":{"code":"subscription_sharing_usage_limit_exceeded"}}}"#)
            guard (try? failed.finish())==nil else{return false}

            // Create a synthetic RSA key and export the modulus/exponent from
            // the SecKey public representation for a local JWKS.
            let attr=[kSecAttrKeyType:kSecAttrKeyTypeRSA,kSecAttrKeySizeInBits:2048] as CFDictionary
            guard let privateKey=SecKeyCreateRandomKey(attr,nil),let publicKey=SecKeyCopyPublicKey(privateKey),let publicData=SecKeyCopyExternalRepresentation(publicKey,nil) as Data? else{return false}
            var pos=0;let raw=Array(publicData)
            func element(_ tag:UInt8)->Data? {
                guard pos+2<=raw.count,raw[pos]==tag else{return nil};pos+=1
                let first=Int(raw[pos]);pos+=1;var len=first
                if first&128 != 0 {
                    len=0;let bytes=first&127
                    guard bytes>0,bytes<=4,pos+bytes<=raw.count else{return nil}
                    for _ in 0..<bytes {len=(len<<8)|Int(raw[pos]);pos+=1}
                }
                guard len>=0,pos+len<=raw.count else{return nil}
                let data=Data(raw[pos..<(pos+len)]);pos+=len;return data
            }
            // PKCS#1 sequence contains two INTEGERs.
            guard raw.first==0x30,element(0x30) != nil else{return false}
            pos=1;let first=Int(raw[pos]);pos+=1;if first&128 != 0 {pos+=first&127}
            guard let n=element(2),let e=element(2) else{return false}
            let modulus=Data(n.drop(while:{$0==0}))
            let jwks=try JSONSerialization.data(withJSONObject:["keys":[["kid":"fixture-key","kty":"RSA","alg":"RS256","use":"sig","n":GooseChatGPTOAuth.base64URL(modulus),"e":GooseChatGPTOAuth.base64URL(e)]]])
            let now=Date()
            let claims:[String:Any]=["iss":GooseChatGPTOAuth.issuer,"sub":"test-subject","aud":client,"exp":now.timeIntervalSince1970+300,"iat":now.timeIntervalSince1970,"nonce":"fixture-nonce","email":"fixture@example.invalid","email_verified":true]
            func signed(_ claims:[String:Any])->String? {
                guard let head=try? JSONSerialization.data(withJSONObject:["alg":"RS256","kid":"fixture-key"]),let body=try? JSONSerialization.data(withJSONObject:claims) else{return nil}
                let input=GooseChatGPTOAuth.base64URL(head)+"."+GooseChatGPTOAuth.base64URL(body)
                guard let signature=SecKeyCreateSignature(privateKey,.rsaSignatureMessagePKCS1v15SHA256,Data(input.utf8) as CFData,nil) as Data? else{return nil}
                return input+"."+GooseChatGPTOAuth.base64URL(signature)
            }
            guard let token=signed(claims),try GooseChatGPTJWT.verify(token,jwks:jwks,client:client,nonce:"fixture-nonce",now:now).email=="fixture@example.invalid",
                  (try? GooseChatGPTJWT.verify(token,jwks:jwks,client:client,nonce:"wrong",now:now))==nil,
                  (try? GooseChatGPTJWT.verify(token,jwks:jwks,client:"oaiapp_wrong",nonce:"fixture-nonce",now:now))==nil,
                  (try? GooseChatGPTJWT.verify(token,jwks:jwks,client:client,nonce:nil,expectedSubject:"wrong",now:now))==nil else{return false}
            var expired=claims;expired["exp"]=now.timeIntervalSince1970-100
            guard let expiredToken=signed(expired),(try? GooseChatGPTJWT.verify(expiredToken,jwks:jwks,client:client,nonce:"fixture-nonce",now:now))==nil else{return false}
            let segments=token.split(separator:".")
            let bad=String(segments[0])+"."+String(segments[1])+"."+GooseChatGPTOAuth.base64URL(Data(repeating:0,count:256))
            guard (try? GooseChatGPTJWT.verify(bad,jwks:jwks,client:client,nonce:"fixture-nonce",now:now))==nil else{return false}

            let temp=FileManager.default.temporaryDirectory.appendingPathComponent("goose-auth-fixture-"+UUID().uuidString,isDirectory:true)
            defer{try? FileManager.default.removeItem(at:temp)}
            let store=GooseChatGPTStorage(directory:temp);let fd=try store.lock();defer{store.unlock(fd)}
            var settings=GooseChatGPTState()
            var a=GooseChatGPTRegistration(issuer:GooseChatGPTOAuth.issuer,subject:"fixture",clientID:client,email:"fixture@example.invalid",access:nil,refresh:nil,idToken:nil,scopes:GooseChatGPTOAuth.allScopes,expiresAt:nil,earliestRefreshAt:nil)
            let response=GooseChatGPTToken(access_token:"fixture-access-1",refresh_token:"fixture-refresh-1",id_token:nil,token_type:"Bearer",expires_in:3600,scope:GooseChatGPTOAuth.allScopes.sorted().joined(separator:" "),earliest_refresh_at:nil)
            try applyTokens(response,to:&a,requireScope:true);settings.set(a);try store.write(settings)
            guard try store.read().active?.refresh=="fixture-refresh-1",a.connected else{return false}
            let rotated=GooseChatGPTToken(access_token:"fixture-access-2",refresh_token:"fixture-refresh-2",id_token:nil,token_type:"Bearer",expires_in:3600,scope:nil,earliest_refresh_at:nil)
            try applyTokens(rotated,to:&a,requireScope:false);settings.set(a);try store.write(settings)
            var info=stat()
            guard lstat(store.file.path,&info)==0,(info.st_mode&0o777)==0o600,try store.read().active?.refresh=="fixture-refresh-2" else{return false}
            a.clearTokens();settings.set(a);try store.write(settings)
            guard try store.read().active?.clientID==client,try store.read().active?.connected==false else{return false}
            return true
        }catch{return false}
    }
}

private final class GooseChatGPTFixtureProtocol:URLProtocol,@unchecked Sendable {
    override class func canInit(with request:URLRequest)->Bool{true}
    override class func canonicalRequest(for request:URLRequest)->URLRequest{request}
    override func stopLoading(){}
    override func startLoading(){
        // Synthetic transport only. Never falls through to the network.
        let url=request.url!
        var bodyData=request.httpBody ?? Data()
        if bodyData.isEmpty,let stream=request.httpBodyStream {
            stream.open();defer{stream.close()}
            var buffer=[UInt8](repeating:0,count:4096)
            while stream.hasBytesAvailable {
                let n=stream.read(&buffer,maxLength:buffer.count)
                if n<=0{break}
                bodyData.append(contentsOf:buffer.prefix(n))
            }
        }
        let body=String(data:bodyData,encoding:.utf8) ?? ""
        let bearer=request.value(forHTTPHeaderField:"Authorization")
        let response:String
        var mime="application/json",status=200
        switch url.absoluteString {
        case GooseChatGPTOAuth.token.absoluteString where request.httpMethod=="POST" && body.contains("grant_type=refresh_token") && body.contains("refresh_token=fixture-old-refresh"):
            response=#"{"access_token":"fixture-access","refresh_token":"fixture-refresh","token_type":"Bearer","expires_in":3600}"#
        case GooseChatGPTOAuth.modelURL.absoluteString where bearer=="Bearer fixture-access":
            response=#"{"models":[{"slug":"fixture-hidden","display_name":"Hidden","visibility":"hidden"},{"slug":"fixture-model","display_name":"Fixture","visibility":"list"}]}"#
        case GooseChatGPTOAuth.responseURL.absoluteString where bearer=="Bearer fixture-access" && request.httpMethod=="POST":
            let obj=(try? JSONSerialization.jsonObject(with:bodyData)) as? [String:Any]
            if obj?["store"] as? Bool==false,obj?["stream"] as? Bool==true,obj?["temperature"]==nil,obj?["max_output_tokens"]==nil,let list=obj?["input"] as? [[String:Any]],list.last?["content"] as? String=="Synthetic only" {
                switch obj?["model"] as? String {
                case "fixture-model":
                    mime="text/event-stream; charset=UTF-8"
                    response="data: {\"type\":\"response.output_text.delta\",\"delta\":\"Synthetic reply\"}\n\ndata: {\"type\":\"response.completed\",\"response\":{\"status\":\"completed\"}}\n\n"
                case "fixture-framing":
                    // Valid SSE despite proxy-like media label, CR line
                    // endings, BOM and event type provided by SSE headers.
                    mime="text/plain; charset=utf-8"
                    response="\u{FEFF}: ping\r\revent: ping\rdata: keepalive\r\revent: response.output_text.delta\rdata: {\"delta\":\"Header reply\"}\r\revent: response.completed\rdata: {\"response\":{\"status\":\"completed\"}}\r\r"
                case "fixture-final":
                    mime="text/event-stream"
                    response=#"data: {"type":"response.completed","response":{"status":"completed","output":[{"type":"message","role":"assistant","content":[{"type":"output_text","text":"Final reply"}]}]}}"#+"\r\n\r\n"
                case "fixture-not-stream":
                    response=#"{"secret":"PRIVATE_FIXTURE_BODY","type":"not-stream"}"#
                case "fixture-partial":
                    mime="text/event-stream"
                    response=#"data: {"type":"response.output_text.delta","delta":"PRIVATE_FIXTURE_BODY"}"#+"\n\n"
                case "fixture-unknown-event":
                    mime="text/event-stream"
                    response="event: PRIVATE_FIXTURE_EVENT\ndata: PRIVATE_FIXTURE_BODY\n\n"
                default:status=400;response=#"{"error":"fixture_invalid_model"}"#
                }
            }else{status=400;response=#"{"error":"fixture_invalid_payload"}"#}
        case GooseChatGPTOAuth.discovery.absoluteString:
            response=#"{"issuer":"https://auth.openai.com","revocation_endpoint":"https://auth.openai.com/test-revocation"}"#
        case "https://auth.openai.com/test-revocation" where request.httpMethod=="POST" && body.contains("token=fixture-refresh") && body.contains("client_id=oaiapp_fixture"):
            response=""
        default:status=400;response=#"{"error":"fixture_unexpected_request"}"#
        }
        let headers=["Content-Type":mime]
        client?.urlProtocol(self,didReceive:HTTPURLResponse(url:url,statusCode:status,httpVersion:"HTTP/1.1",headerFields:headers)!,cacheStoragePolicy:.notAllowed)
        client?.urlProtocol(self,didLoad:Data(response.utf8));client?.urlProtocolDidFinishLoading(self)
    }
}

extension GooseChatGPT {
    static func mockFixtureChecks() async->Bool {
        let temp=FileManager.default.temporaryDirectory.appendingPathComponent("goose-http-fixture-"+UUID().uuidString,isDirectory:true)
        defer{try? FileManager.default.removeItem(at:temp)}
        do {
            let store=GooseChatGPTStorage(directory:temp)
            var state=GooseChatGPTState()
            state.set(.init(issuer:GooseChatGPTOAuth.issuer,subject:"fixture",clientID:"oaiapp_fixture",email:"fixture@example.invalid",access:"fixture-old-access",refresh:"fixture-old-refresh",idToken:nil,scopes:GooseChatGPTOAuth.allScopes,expiresAt:.distantPast,earliestRefreshAt:nil))
            let fd=try store.lock();do{defer{store.unlock(fd)};try store.write(state)}
            let c=URLSessionConfiguration.ephemeral;c.protocolClasses=[GooseChatGPTFixtureProtocol.self]
            let actor=GooseChatGPT(directory:temp,configuration:c)
            let models=try await actor.models()
            guard models.count==1,models.first?.id=="fixture-model",try store.read().active?.refresh=="fixture-refresh" else{return false}
            let messages=[GooseProviderMessage(role:"user",content:"Synthetic only")]
            guard (try? await actor.respond(model:"fixture-model",instructions:"Synthetic",messages:messages,expectedAccountID:"oaiapp_wrong"))==nil else{return false}
            let reply=try await actor.respond(model:"fixture-model",instructions:"Synthetic",messages:messages,expectedAccountID:"oaiapp_fixture")
            guard reply=="Synthetic reply" else{return false}
            guard try await actor.respond(model:"fixture-framing",instructions:"Synthetic",messages:messages)=="Header reply",
                  try await actor.respond(model:"fixture-final",instructions:"Synthetic",messages:messages)=="Final reply" else{return false}
            for (model,diagnostic) in [("fixture-not-stream","HTTP 200/JSON/NOT_SSE"),("fixture-partial","HTTP 200/SSE/NO_COMPLETED/TEXT_DELTA"),("fixture-unknown-event","HTTP 200/SSE/INVALID_JSON/OTHER_EVENT")] {
                do {
                    _=try await actor.respond(model:model,instructions:"Synthetic",messages:messages)
                    return false
                }catch {
                    let description=error.localizedDescription
                    guard description.contains(diagnostic),!description.contains("PRIVATE_FIXTURE_") else{return false}
                }
            }
            try await actor.signOut()
            let status=await actor.status()
            guard !status.connected,try store.read().active?.refresh==nil,try store.read().active?.clientID=="oaiapp_fixture" else{return false}
            return true
        }catch{return false}
    }
}

extension GooseChatGPT {
    static func loopbackFixtureChecks() async->Bool {
        let listener=GooseChatGPTLoopback()
        defer{listener.cancel()}
        do {
            let port=try await listener.start(state:"fixture-state",client:"dynamic_agent_client")
            let config=URLSessionConfiguration.ephemeral;config.timeoutIntervalForRequest=3;config.timeoutIntervalForResource=5
            let session=URLSession(configuration:config)
            defer{session.invalidateAndCancel()}
            let wrong=URL(string:"http://127.0.0.1:\(port)/auth/callback?state=wrong&code=fixture&client_id=oaiapp_fixture")!
            let (_,badResponse)=try await session.data(from:wrong)
            guard (badResponse as? HTTPURLResponse)?.statusCode==400 else{return false}
            let good=URL(string:"http://127.0.0.1:\(port)/auth/callback?state=fixture-state&code=fixture&client_id=oaiapp_fixture")!
            let (_,ok)=try await session.data(from:good)
            guard (ok as? HTTPURLResponse)?.statusCode==200 else{return false}
            let callback=try await listener.wait()
            return callback.client=="oaiapp_fixture" && callback.code=="fixture"
        }catch{return false}
    }
}
