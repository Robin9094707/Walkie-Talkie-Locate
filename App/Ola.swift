import Foundation

typealias Row = [String:Any]
struct Problem: LocalizedError {
    let message: String
    let status: Int
    init(_ text:String,status:Int = 0) { message = text; self.status = status }
    var errorDescription:String? { message }
}
extension Dictionary where Key == String, Value == Any {
    func field(_ names:String...) -> String? {
        for name in names {
            if let s = self[name] as? String, !s.isEmpty { return s }
            if let n = self[name] as? NSNumber { return n.stringValue }
        }
        return nil
    }
}
extension Position {
    init?(row:Row) {
        let v = row["location"] as? Row ?? row
        guard let a = Double(v.field("latitude","lat") ?? ""),
              let b = Double(v.field("longitude","lng","lon") ?? ""), Self.valid(a,b) else { return nil }
        let raw = v.field("gpsTime","timestamp","timeStamp","time","createTime","updateTime") ?? ""
        var when:Date?
        if let n = Double(raw), n.isFinite, n > 0, n < 1e13 {
            when = Date(timeIntervalSince1970:n > 1e11 ? n/1000 : n)
        } else { when = ISO8601DateFormatter().date(from:raw) }  // no guess for times without a zone
        self.init(latitude:a,longitude:b,
                  accuracy:Double(v.field("horizontalAccuracy","accuracy") ?? "").flatMap { $0 > 0 && $0.isFinite ? $0 : nil },
                  time:when,source:.server)
    }
}
extension Device {
    static func key(_ r:Row) -> String? { r.field("uid","userId","pttID","deviceId","imei","id") }
    init?(row r:Row, location:Row? = nil, from:String? = nil) {
        guard let key = Self.key(r) else { return nil }
        self.init()
        origin = .ola
        shared = from != nil
        id = (from ?? "own") + "|" + key
        name = r.field("deviceName","name","uname","UName","nickName","username") ?? "Funkgerät " + String(key.suffix(4))
        model = r.field("model","deviceModel","modelName") ?? (shared ? "Gruppenmitglied" : "PoC")
        group = from ?? r.field("groupName","gname","defaultGroupName") ?? ""
        tint = shared ? "indigo" : "blue"
        symbol = shared ? "person.fill" : symbol
        imei = r.field("imei") ?? ""
        battery = Int(r.field("battery","deviceBattery","batteryLevel") ?? location?.field("battery") ?? "").flatMap { (0...100).contains($0) ? $0 : nil }
        switch r.field("online","isOnLine","isOnline")?.lowercased() {
        case "1","true","online": online = true
        case "0","false","offline": online = false
        default: online = nil
        }
        if let p = location.flatMap({ Position(row:$0) }) ?? Position(row:r) { add(p) }
    }
}

final class NoRedirect:NSObject,URLSessionTaskDelegate {
    func urlSession(_ session:URLSession, task:URLSessionTask, willPerformHTTPRedirection response:HTTPURLResponse, newRequest request:URLRequest, completionHandler:@escaping (URLRequest?) -> Void) { completionHandler(nil) }
}
enum ResponseIssue {
    static func describe(_ data:Data, status:Int, step:String) -> Problem {
        var kind = data.isEmpty ? "Leer" : "Text"
        var reason = "Keine eindeutige Begründung."
        var provider = ""
        if let obj = try? JSONSerialization.jsonObject(with:data) as? Row {
            kind = "JSON"
            if let code = obj.field("code","error_code","errorCode"), code.count <= 6, let number = Int(code) {
                provider = " · Anbieter \(number)"
            }
            // Only return a fixed category. Server text may contain account data.
            let msg = ["message","msg","detail","error","error_description"].compactMap { obj[$0] as? String }.joined(separator:" ").lowercased()
            func mentions(_ words:[String]) -> Bool { words.contains { msg.contains($0) } }
            if mentions(["captcha","security verification","人机验证"]) { reason = "Hinweis auf eine Sicherheitsprüfung. Diese wird in Funkort nicht unterstützt." }
            else if mentions(["too many","rate limit","frequent","频繁"]) { reason = "Hinweis auf ein Anfragelimit. Bitte vor weiteren Versuchen warten." }
            else if mentions(["missing parameter","required field","invalid parameter","参数错误"]) { reason = "Der Anbieter meldet ein Problem mit den Anfragefeldern." }
            else if mentions(["invalid client","unauthorized_client","unsupported_client"]) { reason = "Hinweis auf eine fehlende App-Zulassung." }
            else if mentions(["invalid email","email format"]) { reason = "Hinweis auf das Format der E-Mail-Adresse." }
        } else if let prefix = String(data:data.prefix(128),encoding:.utf8)?.lowercased(), prefix.contains("<html") || prefix.contains("<!doctype html") {
            kind = "HTML"
        }
        if status == 403 && kind == "HTML" {
            return Problem("Der Ola-Server sperrt den Zugang, bevor er Konto und Passwort prüft (HTTP 403). An deinem Passwort liegt es nicht. Deine Geräte in Funkort kannst du weiter ohne Ola verwalten.",status:status)
        }
        return Problem("\(step) · HTTP \(status) · \(kind)\(provider)\n\(reason)",status:status)
    }
}

struct Ola {
    static let accountBase = "https://international.olaradio.top/alervites_radio_en/api/"
    static let pttBase = "https://euweb2c.olaradio.top:7002/"
    static let session:URLSession = {
        let c = URLSessionConfiguration.ephemeral
        c.urlCache = nil
        c.httpCookieStorage = nil
        c.urlCredentialStorage = nil
        c.timeoutIntervalForRequest = 18
        return URLSession(configuration:c,delegate:NoRedirect(),delegateQueue:nil)
    }()
    let token:String

    // The gateway rejects any request without this header with HTTP 403, before it reads
    // the account. Confirmed against the live server, December 2026. See Ola.headers.
    static let appServId = "alervites_radio_en"
    // Difference between the server clock and ours, learned from a 10004 reply (milliseconds).
    nonisolated(unsafe) static var clockOffset:Int64 = 0

    private static var deviceId:String {
        if let id = UserDefaults.standard.string(forKey:"ola.device") { return id }
        let id = "ios-" + UUID().uuidString.lowercased()
        UserDefaults.standard.set(id,forKey:"ola.device")
        return id
    }
    /// The headers the Android app 2.5.11 sends on every request.
    static func headers(_ token:String = "") -> [String:String] {
        let ms = Int64(Date().timeIntervalSince1970 * 1000) + clockOffset
        var h = ["Accept":"application/json","x-appserv-id":appServId,"x-timestamp":String(ms),
                 "x-lang":"en","x-device-id":deviceId,"accept-language":"en"]
        if !token.isEmpty { h["Authorization"] = "Bearer " + token }
        return h
    }
    func call(_ path:String, _ step:String, body:Row? = nil) async throws -> Any {
        let base = path.hasPrefix("user/") ? Self.accountBase : Self.pttBase
        var req = URLRequest(url:URL(string:base + path)!)
        for (k,v) in Self.headers(token) { req.setValue(v,forHTTPHeaderField:k) }
        if let body {
            req.httpMethod = "POST"
            req.setValue("application/json",forHTTPHeaderField:"Content-Type")
            req.httpBody = try JSONSerialization.data(withJSONObject:body)
        }
        var (data,response) = try await Self.session.data(for:req)
        var status = (response as? HTTPURLResponse)?.statusCode ?? 0
        // Our clock is off: adopt the server time and try once more.
        if let obj = try? JSONSerialization.jsonObject(with:data) as? Row, obj.field("code") == "10004",
           let sys = (obj["data"] as? Row)?.field("sysTime"), let serverMs = Int64(sys) {
            Self.clockOffset = serverMs - Int64(Date().timeIntervalSince1970 * 1000)
            for (k,v) in Self.headers(token) { req.setValue(v,forHTTPHeaderField:k) }
            (data,response) = try await Self.session.data(for:req)
            status = (response as? HTTPURLResponse)?.statusCode ?? 0
        }
        guard (200...299).contains(status) else { throw ResponseIssue.describe(data,status:status,step:step) }
        guard let raw = try? JSONSerialization.jsonObject(with:data) else { throw Problem("\(step) · Antwort nicht lesbar") }
        if let obj = raw as? Row {
            if let c = obj.field("code"), !["0","200","000000"].contains(c) {
                if c == "10005" {
                    throw Problem("Der Ola-Server erwartet verschlüsselte Anfragen (Code 10005). Dieses Verfahren kennt Funkort noch nicht, deshalb ist die Anmeldung über Ola zurzeit nicht möglich. Deine Geräte verwaltest du weiter ohne Ola.",status:200)
                }
                throw Problem("\(step) · Anbieter-Code \(Int(c).map { String($0) } ?? "unbekannt")",status:200)
            }
            return obj["data"] ?? obj["result"] ?? obj
        }
        return raw
    }
    static func login(_ email:String,_ value:String,code:Bool) async throws -> Ola {
        let body:Row = ["email":email, (code ? "verifiCode" : "password"):value]
        let reply = try await Ola(token:"").call("user/login","Anmeldung",body:body)
        guard let token = (reply as? Row)?.field("token","accessToken","access_token"),
              !token.contains("\n"), !token.contains("\r") else { throw Problem("Anmeldung · Keine unterstützte Sitzung erhalten.") }
        return Ola(token:token)
    }
    func list(_ path:String,_ label:String) async throws -> [Row] {
        let raw = try await call(path,label)
        if let rows = raw as? [Row] { return rows }
        if let obj = raw as? Row {
            for k in ["list","records","items","devices","groups","coords"] {
                if let rows = obj[k] as? [Row] { return rows }
            }
        }
        throw Problem("\(label) · Unbekanntes Datenformat")
    }
    func load() async throws -> ([Device],String) {
        let own = try await list("api/app/ptt/list","Geräte")
        var notes = [String]()
        var coords = [Row]()
        do { coords = try await list("api/location/getLatestCoords","Positionen") }
        catch { notes.append(error.localizedDescription) }
        var result = own.compactMap { row -> Device? in
            let pos = coords.first { loc in
                for k in ["uid","userId","pttID","deviceId","imei"] {
                    if let id = row.field(k), loc.field(k) == id { return true }
                }
                return false
            }
            return Device(row:row,location:pos)
        }
        if result.count != own.count { notes.append("Einige Geräte konnten nicht zugeordnet werden.") }
        do {
            let groups = try await list("api/app/group/list","Gruppen")
            for g in groups {
                try Task.checkCancellation()
                guard let gid = g.field("gid","groupId","id"), UInt64(gid) != nil else { notes.append("Unbekannte Gruppenkennung"); continue }
                let title = g.field("gname","groupName","name") ?? "Gruppe " + gid
                do {
                    let members = try await list("api/location/getLatestCoordsByGid/"+gid,"Freigaben")
                    for m in members {
                        if ["false","0"].contains(m.field("gpsShare")?.lowercased() ?? "") { continue }
                        if let uid = m.field("uid","userId"), own.contains(where: { $0.field("uid","userId") == uid }) { continue }
                        if let radio = Device(row:m,from:title), radio.latest != nil { result.append(radio) }
                    }
                } catch { notes.append(error.localizedDescription) }
            }
        } catch { notes.append(error.localizedDescription) }
        var seen = Set<String>()
        return (result.filter { seen.insert($0.id).inserted },notes.joined(separator:"\n"))
    }

    struct Check:Identifiable {
        let id:String
        let good:Bool
        let detail:String
    }
    /// Asks both servers without any account data, so the user can tell a blocked gateway from a wrong password.
    static func check() async -> [Check] {
        @Sendable func status(_ request:URLRequest) async -> (Int,Data,String) {
            do {
                let (data,response) = try await session.data(for:request)
                return ((response as? HTTPURLResponse)?.statusCode ?? 0,data,"")
            } catch { return (0,Data(),error.localizedDescription) }
        }
        var login = URLRequest(url:URL(string:accountBase + "user/login")!)
        login.httpMethod = "POST"
        login.setValue("application/json",forHTTPHeaderField:"Content-Type")
        for (k,v) in headers() { login.setValue(v,forHTTPHeaderField:k) }
        login.httpBody = Data("{}".utf8)
        let probe = login
        async let a = status(probe)
        async let b = status(URLRequest(url:URL(string:pttBase + "api/app/ptt/list")!))
        let (account,ptt) = await (a,b)
        let code = (try? JSONSerialization.jsonObject(with:account.1) as? Row)?.field("code")
        let reached = account.0 == 200   // the gateway let us through to the application
        let accountDetail:String
        switch (account.0,code) {
        case (0,_): accountDetail = "Nicht erreichbar: " + account.2
        case (403,_): accountDetail = "HTTP 403 · Zugang gesperrt (Header fehlt)"
        case (_,"10005"): accountDetail = "Erreicht · erwartet aber verschlüsselte Anfragen"
        case (_,"10004"): accountDetail = "Erreicht · nur die Uhrzeit war nicht synchron"
        case (200,_): accountDetail = "Erreicht · Code \(code ?? "?")"
        default: accountDetail = "HTTP \(account.0)"
        }
        return [
            Check(id:"Konto-Server",good:reached,detail:accountDetail),
            Check(id:"EU-Funkserver",good:ptt.0 != 0 && ptt.0 < 500,
                  detail:ptt.0 == 0 ? "Nicht erreichbar: " + ptt.2 : "HTTP \(ptt.0) · antwortet")
        ]
    }
}
