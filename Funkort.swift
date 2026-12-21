import SwiftUI
import MapKit
import Foundation

typealias Row = [String:Any]
struct Problem: LocalizedError {
    let message: String
    init(_ text:String) { message = text }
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
struct Fix {
    let point:CLLocationCoordinate2D
    let accuracy:Double?
    let time:Date?
    init?(_ row:Row) {
        let v = row["location"] as? Row ?? row
        guard let a = Double(v.field("latitude","lat") ?? ""),
              let b = Double(v.field("longitude","lng","lon") ?? ""),
              abs(a) <= 90, abs(b) <= 180, a != 0 || b != 0 else { return nil }
        point = .init(latitude:a,longitude:b)
        accuracy = Double(v.field("horizontalAccuracy","accuracy") ?? "").flatMap { $0 > 0 && $0.isFinite ? $0 : nil }
        let raw = v.field("gpsTime","timestamp","timeStamp","time","createTime","updateTime") ?? ""
        if let n = Double(raw), n.isFinite, n > 0, n < 1e13 {
            time = Date(timeIntervalSince1970:n > 1e11 ? n/1000 : n)
        } else { time = ISO8601DateFormatter().date(from:raw) }
    }
}
struct Radio:Identifiable {
    let id:String
    let name:String
    let model:String
    let group:String
    let shared:Bool
    let battery:Int?
    let online:Bool?
    let fix:Fix?
    static func key(_ r:Row) -> String? { r.field("uid","userId","pttID","deviceId","imei","id") }
    init?(_ r:Row, location:Row? = nil, from:String? = nil) {
        guard let key = Self.key(r) else { return nil }
        shared = from != nil
        id = (from ?? "own") + "|" + key
        name = r.field("deviceName","name","uname","UName","nickName","username") ?? "Funkgerät " + String(key.suffix(4))
        model = r.field("model","deviceModel","modelName") ?? (shared ? "Gruppenmitglied" : "PoC")
        group = from ?? r.field("groupName","gname","defaultGroupName") ?? "Eigene Geräte"
        battery = Int(r.field("battery","deviceBattery","batteryLevel") ?? location?.field("battery") ?? "").flatMap { (0...100).contains($0) ? $0 : nil }
        switch r.field("online","isOnLine","isOnline")?.lowercased() {
        case "1","true","online": online = true
        case "0","false","offline": online = false
        default: online = nil
        }
        fix = location.flatMap { Fix($0) } ?? Fix(r)
    }
    static let sample = [
        Radio(["uid":1,"name":"Atlas","model":"POC-AT1","battery":82,"online":true,"lat":51.434,"lng":6.762,"accuracy":48,"timestamp":Date.now.timeIntervalSince1970-180])!,
        Radio(["uid":2,"name":"Nova","model":"POC-AT1","battery":29,"online":false,"lat":51.438,"lng":6.77,"accuracy":95,"timestamp":Date.now.timeIntervalSince1970-2400],from:"Team West")!
    ]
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
            if mentions(["captcha","security verification","人机验证"]) { reason = "Hinweis auf eine Sicherheitsprüfung. Diese wird in Funkort noch nicht unterstützt." }
            else if mentions(["too many","rate limit","frequent","频繁"]) { reason = "Hinweis auf ein Anfragelimit. Bitte vor weiteren Versuchen warten." }
            else if mentions(["missing parameter","required field","invalid parameter","参数错误"]) { reason = "Der Anbieter meldet ein Problem mit den Anfragefeldern." }
            else if mentions(["invalid client","unauthorized_client","unsupported_client"]) { reason = "Hinweis auf eine fehlende App-Zulassung." }
            else if mentions(["invalid email","email format"]) { reason = "Hinweis auf das Format der E-Mail-Adresse." }
        } else if let prefix = String(data:data.prefix(128),encoding:.utf8)?.lowercased(), prefix.contains("<html") || prefix.contains("<!doctype html") {
            kind = "HTML"
        }
        let tip = status == 403 ? " Zugriff abgelehnt. Bitte verwende vorerst Ola Radio. Ein Passwortwechsel ist aus dieser Meldung nicht ableitbar." : ""
        return Problem("\(step) · HTTP \(status) · \(kind)\(provider)\n\(reason)\(tip)")
    }
}

struct Ola {
    static let session:URLSession = {
        let c = URLSessionConfiguration.ephemeral
        c.urlCache = nil
        c.httpCookieStorage = nil
        c.urlCredentialStorage = nil
        c.timeoutIntervalForRequest = 18
        return URLSession(configuration:c,delegate:NoRedirect(),delegateQueue:nil)
    }()
    let token:String
    func call(_ path:String, _ step:String, body:Row? = nil) async throws -> Any {
        let base = path.hasPrefix("user/") ? "https://international.olaradio.top/alervites_radio_en/api/" : "https://euweb2c.olaradio.top:7002/"
        var req = URLRequest(url:URL(string:base + path)!)
        req.setValue("application/json",forHTTPHeaderField:"Accept")
        if !token.isEmpty { req.setValue("Bearer " + token,forHTTPHeaderField:"Authorization") }
        if let body {
            req.httpMethod = "POST"
            req.setValue("application/json",forHTTPHeaderField:"Content-Type")
            req.httpBody = try JSONSerialization.data(withJSONObject:body)
        }
        let (data,response) = try await Self.session.data(for:req)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard (200...299).contains(status) else { throw ResponseIssue.describe(data,status:status,step:step) }
        guard let raw = try? JSONSerialization.jsonObject(with:data) else { throw Problem("\(step) · Antwort nicht lesbar") }
        if let obj = raw as? Row {
            if let c = obj.field("code"), !["0","200","000000"].contains(c) {
                throw Problem("\(step) · Anbieter-Code \(Int(c).map { String($0) } ?? "unbekannt")")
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
    func load() async throws -> ([Radio],String) {
        let own = try await list("api/app/ptt/list","Geräte")
        var notes = [String]()
        var coords = [Row]()
        do { coords = try await list("api/location/getLatestCoords","Positionen") }
        catch { notes.append(error.localizedDescription) }
        var result = own.compactMap { row -> Radio? in
            let pos = coords.first { loc in
                for k in ["uid","userId","pttID","deviceId","imei"] {
                    if let id = row.field(k), loc.field(k) == id { return true }
                }
                return false
            }
            return Radio(row,location:pos)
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
                        if let radio = Radio(m,from:title), radio.fix != nil { result.append(radio) }
                    }
                } catch { notes.append(error.localizedDescription) }
            }
        } catch { notes.append(error.localizedDescription) }
        var seen = Set<String>()
        return (result.filter { seen.insert($0.id).inserted },notes.joined(separator:"\n"))
    }
}

@main struct Funkort:App {
    var body:some Scene { WindowGroup { Home().environment(\.locale,Locale(identifier:"de_DE")) } }
}
struct Home:View {
    @State private var email = ""
    @State private var secret = ""
    @State private var useCode = false
    @State private var service: Ola?
    @State private var demo = false
    @State private var busy = false
    @State private var note = ""
    @State private var devices:[Radio] = []
    @State private var scope = 0
    @State private var query = ""
    @State private var selected:String?
    @State private var favorites = Set<String>()
    @State private var sort = 0
    @State private var logout = false
    @State private var camera:MapCameraPosition = .automatic
    @State private var satellite = false
    @State private var showList = true
    @State private var height:PresentationDetent = .medium
    @Environment(\.scenePhase) private var phase
    var active:Bool { demo || service != nil }
    var filtered:[Radio] {
        devices.filter { item in
            (scope == 0 || (scope == 1 && !item.shared) || (scope == 2 && item.shared) || (scope == 3 && favorites.contains(item.id))) &&
            (query.isEmpty || [item.name,item.model,item.group].joined(separator:" ").localizedCaseInsensitiveContains(query))
        }.sorted { a,b in
            if favorites.contains(a.id) != favorites.contains(b.id) { return favorites.contains(a.id) }
            if sort == 1 && a.battery != b.battery { return (a.battery ?? -1) > (b.battery ?? -1) }
            if sort == 2 && a.fix?.time != b.fix?.time { return (a.fix?.time ?? .distantPast) > (b.fix?.time ?? .distantPast) }
            return a.name.localizedStandardCompare(b.name) == .orderedAscending
        }
    }
    var current:Radio? { filtered.first { $0.id == selected } }
    var body:some View {
        Group {
            if active {
                mapView.sheet(isPresented:$showList) {
                    panel.presentationDetents([.height(148),.medium,.large],selection:$height)
                        .presentationBackgroundInteraction(.enabled(upThrough:.medium))
                        .presentationDragIndicator(.visible)
                        .interactiveDismissDisabled()
                        .privacySensitive()
                        .overlay { if phase != .active { Color(uiColor:.systemBackground).ignoresSafeArea() } }
                }
            } else { signIn }
        }
        .overlay { if phase != .active { Color(uiColor:.systemBackground).ignoresSafeArea() } }
    }
    var signIn:some View {
        ZStack {
            LinearGradient(colors:[.cyan.opacity(0.23),Color(uiColor:.systemBackground),.indigo.opacity(0.17)],startPoint:.topLeading,endPoint:.bottomTrailing).ignoresSafeArea()
            ScrollView {
                VStack(spacing:18) {
                    Image(systemName:"antenna.radiowaves.left.and.right.circle.fill").font(.system(size:84)).foregroundStyle(.white,.blue.gradient)
                    Text("Funkort").font(.largeTitle.bold())
                    Text("Diagnoseversion · Deine Funkgeräte auf einer Karte").foregroundStyle(.secondary)
                    Picker("Zugang",selection:$useCode) {
                        Text("Passwort").tag(false)
                        Text("E-Mail-Code").tag(true)
                    }.pickerStyle(.segmented).onChange(of:useCode) { secret = ""; note = "" }
                    VStack {
                        TextField("E-Mail-Adresse",text:$email).keyboardType(.emailAddress).textContentType(.username).textInputAutocapitalization(.never).autocorrectionDisabled()
                        Divider()
                        if useCode {
                            TextField("Bestätigungscode",text:$secret).textContentType(.oneTimeCode).keyboardType(.numberPad)
                        } else { SecureField("Passwort",text:$secret).textContentType(.password) }
                    }.padding(20).background(.regularMaterial,in:RoundedRectangle(cornerRadius:24))
                    if useCode { Button("Code anfordern") { Task { await enter(send:true) } }.disabled(email.isEmpty) }
                    Text("Experimenteller Zugang für Ola Radio. Die Anmeldung ist unbestätigt. Zugangsdaten gehen direkt an international.olaradio.top, der Sitzungstoken auch an euweb2c.olaradio.top. Die App speichert kein Passwort.").font(.footnote).foregroundStyle(.secondary)
                    if !note.isEmpty { Text(note).font(.callout).foregroundStyle(.orange).textSelection(.enabled) }
                    if busy { ProgressView() }
                    Button { Task { await enter(send:false) } } label: { Text("Anmelden").frame(maxWidth:.infinity) }
                        .buttonStyle(.glassProminent).controlSize(.large).disabled(email.isEmpty || secret.isEmpty)
                    Button("Mit Beispieldaten ansehen") {
                        demo = true; devices = Radio.sample; note = ""; secret = ""; showList = true
                    }.buttonStyle(.glass).controlSize(.large)
                    Link("Ola Radio im App Store",destination:URL(string:"https://apps.apple.com/de/app/id6740220159")!).font(.footnote)
                }.disabled(busy).padding(26).padding(.top,30).frame(maxWidth:510)
            }.scrollDismissesKeyboard(.interactively)
        }
    }
    var mapView:some View {
        Map(position:$camera) {
            ForEach(filtered) { item in
                if let fix = item.fix {
                    if let radius = fix.accuracy, selected == item.id {
                        MapCircle(center:fix.point,radius:radius).foregroundStyle(.blue.opacity(0.13)).stroke(.blue.opacity(0.6),lineWidth:1)
                    }
                    Annotation(item.name,coordinate:fix.point) {
                        Button { focus(item) } label: {
                            Image(systemName:item.shared ? "person.fill" : "antenna.radiowaves.left.and.right")
                                .font(.title3.bold()).foregroundStyle(.white).frame(width:44,height:44)
                                .background(item.shared ? Color.indigo : Color.blue,in:Circle())
                                .overlay(Circle().stroke(.white,lineWidth:selected == item.id ? 4 : 2)).shadow(radius:4,y:2)
                        }.accessibilityLabel(item.name)
                    }
                }
            }
        }
        .mapStyle(satellite ? .hybrid : .standard)
        .mapControls { MapCompass(); MapScaleView() }
        .safeAreaInset(edge:.bottom) { Color.clear.frame(height:height == .medium ? 320 : 140).allowsHitTesting(false) }
        .overlay(alignment:.topLeading) {
            HStack {
                Button { satellite.toggle() } label: { Label("Kartenstil",systemImage:"map") }
                Button { camera = .automatic; selected = nil } label: { Label("Alle anzeigen",systemImage:"viewfinder") }
            }.labelStyle(.iconOnly).buttonStyle(.glass).controlSize(.large).padding()
        }
    }
    var panel:some View {
        NavigationStack {
            List {
                if !note.isEmpty { Text(note).font(.footnote).foregroundStyle(.orange).textSelection(.enabled) }
                if let item = current {
                    Section {
                        row(item)
                        if let fix = item.fix {
                            LabeledContent("Letzte Ortung",value:fix.time?.formatted(date:.abbreviated,time:.standard) ?? "Unbekannt")
                            LabeledContent("Genauigkeit",value:fix.accuracy.map { "± " + $0.formatted(.number.precision(.fractionLength(0...1))) + " m" } ?? "Nicht gemeldet")
                            Text(String(format:"%.6f, %.6f",fix.point.latitude,fix.point.longitude)).monospacedDigit().textSelection(.enabled)
                            Button("In Karten öffnen",systemImage:"arrow.triangle.turn.up.right.diamond.fill") {
                                let mapItem = MKMapItem(placemark:MKPlacemark(coordinate:fix.point))
                                mapItem.name = item.name
                                mapItem.openInMaps()
                            }
                        } else { Label("Keine Position gemeldet",systemImage:"location.slash") }
                        Button(favorites.contains(item.id) ? "Favorit entfernen" : "Als Favorit markieren",systemImage:"star") {
                            if !favorites.insert(item.id).inserted { favorites.remove(item.id) }
                        }
                    } footer: { Text("Aktualisieren lädt den letzten Serverstand. Die Messzeit kann älter sein.") }
                } else {
                    Picker("Filter",selection:$scope) {
                        Text("Alle").tag(0); Text("Eigene").tag(1); Text("Geteilt").tag(2); Image(systemName:"star.fill").tag(3)
                    }.pickerStyle(.segmented).listRowBackground(Color.clear).listRowInsets(EdgeInsets())
                    HStack { Image(systemName:"magnifyingglass"); TextField("Name, Modell oder Gruppe",text:$query).autocorrectionDisabled() }
                    if filtered.isEmpty { ContentUnavailableView("Keine Geräte",systemImage:"antenna.radiowaves.left.and.right.slash",description:Text("Filter, Freigaben und Verbindung prüfen.")) }
                    ForEach(filtered) { item in
                        Button { focus(item) } label: { row(item) }.buttonStyle(.plain)
                    }
                }
            }
            .navigationTitle(demo ? "Vorschau · Beispieldaten" : "Funkgeräte")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement:.topBarLeading) {
                    if current != nil {
                        Button("Zurück",systemImage:"chevron.left") { selected = nil; camera = .automatic }
                    } else {
                        Menu {
                            Picker("Sortieren",selection:$sort) {
                                Text("Name").tag(0); Text("Akkustand").tag(1); Text("Letzte Ortung").tag(2)
                            }
                            Button(demo ? "Vorschau beenden" : "Abmelden",systemImage:"rectangle.portrait.and.arrow.right",role:.destructive) { logout = true }
                        } label: { Image(systemName:"ellipsis") }.disabled(busy)
                    }
                }
                ToolbarItem(placement:.topBarTrailing) {
                    if busy { ProgressView() }
                    else { Button("Aktualisieren",systemImage:"arrow.clockwise") { Task { await refresh() } }.disabled(demo) }
                }
            }
            .confirmationDialog("Sitzung beenden?",isPresented:$logout) {
                Button("Beenden",role:.destructive) { leave() }
            }
        }
    }
    func row(_ item:Radio) -> some View {
        HStack(spacing:12) {
            Image(systemName:item.shared ? "person.2.fill" : "antenna.radiowaves.left.and.right").foregroundStyle(item.shared ? Color.indigo : Color.blue).frame(width:42,height:42).background(.quaternary,in:Circle())
            VStack(alignment:.leading,spacing:4) {
                Text((favorites.contains(item.id) ? "★ " : "") + item.name).font(.headline)
                Text(item.model + " · " + item.group).font(.caption).foregroundStyle(.secondary)
                HStack(spacing:4) {
                    Circle().fill(item.online == true ? Color.green : Color.secondary).frame(width:7,height:7)
                    Text(item.online.map { $0 ? "Online" : "Offline" } ?? "Status offen")
                    if let t = item.fix?.time { Text(t,style:.relative) }
                }.font(.caption2).foregroundStyle(.secondary)
            }
            Spacer()
            if let b = item.battery {
                VStack {
                    Image(systemName:"battery.\(min(100,((b+12)/25)*25))percent").foregroundStyle(b < 20 ? Color.red : Color.green)
                    Text("\(b) %").font(.caption.monospacedDigit())
                }
            } else { Text("Akku –").font(.caption) }
        }.contentShape(Rectangle())
    }
    func focus(_ item:Radio) {
        selected = item.id; height = .medium
        if let fix = item.fix {
            let span = max(500,min(20000000,(fix.accuracy ?? 0)*4))
            withAnimation { camera = .region(MKCoordinateRegion(center:fix.point,latitudinalMeters:span,longitudinalMeters:span)) }
        }
    }
    func enter(send:Bool) async {
        guard !busy else { return }
        busy = true; note = ""
        defer { busy = false }
        let address = email.trimmingCharacters(in:.whitespacesAndNewlines)
        do {
            if send {
                _ = try await Ola(token:"").call("user/send-verification-code","Code",body:["email":address,"type":"login"])
                note = "Anfrage übermittelt. Bitte prüfe dein Postfach."
            } else {
                let api = try await Ola.login(address,secret,code:useCode)
                secret = ""; service = api; showList = true
                await fetch(api)
            }
        } catch { secret = ""; note = error.localizedDescription }
    }
    func refresh() async {
        guard !busy,let api = service else { return }
        busy = true
        await fetch(api)
        busy = false
    }
    func fetch(_ api:Ola) async {
        devices.removeAll { $0.shared }
        do {
            let (items,warning) = try await api.load()
            devices = items; note = warning
            if let current { focus(current) } else { selected = nil; camera = .automatic }
        } catch { note = error.localizedDescription + " · Vorherige eigene Daten können veraltet sein." }
    }
    func leave() {
        let api = service
        service = nil; demo = false; devices = []; selected = nil; favorites = []
        email = ""; secret = ""; query = ""; scope = 0; note = ""; camera = .automatic
        if let api {
            Task {
                do { _ = try await api.call("user/logout","Abmeldung",body:[:]) }
                catch { if !active { note = "Lokal abgemeldet. Serverabmeldung unbestätigt." } }
            }
        }
    }
}
