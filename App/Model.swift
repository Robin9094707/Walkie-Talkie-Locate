import SwiftUI
import CoreLocation
import Security

enum Vault {
    private static let query:[String:Any] = [kSecClass as String:kSecClassGenericPassword,kSecAttrService as String:"funkort.session"]
    static func load() -> String? {
        var out:CFTypeRef?
        let q = query.merging([kSecReturnData as String:true]) { $1 }
        guard SecItemCopyMatching(q as CFDictionary,&out) == errSecSuccess, let data = out as? Data else { return nil }
        return String(data:data,encoding:.utf8)
    }
    static func save(_ token:String) -> Bool {
        clear()
        let q = query.merging([kSecValueData as String:Data(token.utf8),kSecAttrAccessible as String:kSecAttrAccessibleWhenUnlockedThisDeviceOnly]) { $1 }
        return SecItemAdd(q as CFDictionary,nil) == errSecSuccess
    }
    static func clear() { SecItemDelete(query as CFDictionary) }
}

/// The iPhone's own position, only on request and only used on the device.
@Observable final class Locator:NSObject, CLLocationManagerDelegate {
    var here:CLLocation?
    var denied = false
    @ObservationIgnored private let manager = CLLocationManager()
    @ObservationIgnored private var wanted = false
    override init() {
        super.init()
        manager.delegate = self
        manager.distanceFilter = 10
    }
    func start() {
        wanted = true
        if manager.authorizationStatus == .notDetermined { manager.requestWhenInUseAuthorization() }
        else { locationManagerDidChangeAuthorization(manager) }
    }
    func locationManagerDidChangeAuthorization(_ manager:CLLocationManager) {
        switch manager.authorizationStatus {
        case .authorizedAlways,.authorizedWhenInUse:
            denied = false
            if wanted { manager.startUpdatingLocation() }
        case .denied,.restricted: denied = true; here = nil
        default: break
        }
    }
    func locationManager(_ manager:CLLocationManager,didUpdateLocations locations:[CLLocation]) { here = locations.last ?? here }
    func locationManager(_ manager:CLLocationManager,didFailWithError error:Error) {}
    func distance(to p:Position) -> String? {
        here.map { Measurement(value:$0.distance(from:CLLocation(latitude:p.latitude,longitude:p.longitude)),unit:UnitLength.meters)
            .formatted(.measurement(width:.abbreviated,usage:.road)) }
    }
}

@MainActor @Observable final class Model {
    private var saved = [Device]()
    private var samples = [Device]()
    var demo = false
    var busy = false
    var note = ""
    var storageError = ""
    var service:Ola?
    var lastRefresh:Date?
    let locator = Locator()

    var devices:[Device] { demo ? samples : saved }
    var connected:Bool { service != nil }
    private static let file = URL.applicationSupportDirectory.appending(path:"devices.json")

    init() {
        if FileManager.default.fileExists(atPath:Self.file.path) {
            do { saved = try JSONDecoder().decode([Device].self,from:Data(contentsOf:Self.file)) }
            catch {
                // Keep the unreadable file instead of overwriting it with an empty list.
                let copy = Self.file.deletingLastPathComponent().appending(path:"devices-unlesbar-\(Int(Date.now.timeIntervalSince1970)).json")
                try? FileManager.default.moveItem(at:Self.file,to:copy)
                storageError = "Die gespeicherte Geräteliste war nicht lesbar. Eine Kopie wurde aufgehoben."
            }
        }
        if let token = Vault.load() { service = Ola(token:token) }
    }
    private func save() {
        guard !demo else { return }
        do {
            try FileManager.default.createDirectory(at:Self.file.deletingLastPathComponent(),withIntermediateDirectories:true)
            try JSONEncoder().encode(saved.persistable).write(to:Self.file,options:[.atomic,.completeFileProtection])
            storageError = ""
        } catch { storageError = "Speichern fehlgeschlagen: " + error.localizedDescription }
    }
    func device(_ id:String?) -> Device? { devices.first { $0.id == id } }
    func put(_ device:Device) {
        func apply(_ list:inout [Device]) {
            if let i = list.firstIndex(where:{ $0.id == device.id }) { list[i] = device } else { list.append(device) }
        }
        if demo { apply(&samples) } else { apply(&saved); save() }
    }
    func change(_ id:String,_ edit:(inout Device) -> Void) {
        guard var d = device(id) else { return }
        edit(&d); put(d)
    }
    func delete(_ id:String) {
        if demo { samples.removeAll { $0.id == id } } else { saved.removeAll { $0.id == id }; save() }
    }
    func startDemo() { samples = Self.sampleDevices(); demo = true; note = "" }

    func requestCode(_ email:String) async {
        guard !busy else { return }
        busy = true; note = ""
        defer { busy = false }
        do {
            _ = try await Ola(token:"").call("user/send-verification-code","Code",body:["email":email,"type":"login"])
            note = "Code angefordert. Bitte prüfe dein Postfach."
        } catch { note = error.localizedDescription }
    }
    func login(_ email:String,_ secret:String,code:Bool,remember:Bool) async {
        guard !busy else { return }
        busy = true; note = ""
        do {
            let api = try await Ola.login(email,secret,code:code)
            demo = false; service = api
            let stored = !remember || Vault.save(api.token)
            busy = false
            await refresh()
            if !stored { note += (note.isEmpty ? "" : "\n") + "Die Sitzung konnte nicht gespeichert werden und gilt nur bis zum Beenden der App." }
        } catch { busy = false; note = error.localizedDescription }
    }
    func refresh() async {
        guard !busy, !demo, let api = service else { return }
        busy = true
        defer { busy = false }
        do {
            let (fresh,warning) = try await api.load()
            guard service?.token == api.token else { return }  // logged out meanwhile
            saved = saved.merged(with:fresh); note = warning; lastRefresh = .now
            save()
        } catch is CancellationError {
        } catch let error as URLError where error.code == .cancelled {
        } catch {
            guard service?.token == api.token else { return }
            if (error as? Problem)?.status == 401 {
                service = nil; Vault.clear()
                note = "Die Ola-Sitzung ist abgelaufen. Bitte neu anmelden."
            } else { note = error.localizedDescription }
        }
    }
    func logout() {
        let api = service
        service = nil; Vault.clear(); note = ""; lastRefresh = nil
        saved.removeAll { $0.origin == .ola }
        save()
        if let api {
            Task {
                do { _ = try await api.call("user/logout","Abmeldung",body:[:]) }
                catch { if service == nil { note = "Auf diesem iPhone abgemeldet. Der Server hat es nicht bestätigt." } }
            }
        }
    }

    static func sampleDevices() -> [Device] {
        func track(_ lat:Double,_ lon:Double,_ age:Double) -> [Position] {
            (0..<8).map { i in
                let k = Double(i)
                return Position(latitude:lat - k*0.0011,longitude:lon - k*0.0016 + sin(k)*0.0009,accuracy:20 + k*4,
                                time:Date.now.addingTimeInterval(-age - k*600),source:.server)
            }
        }
        return [
            Device(id:"demo1",name:"Atlas",group:"Familie",origin:.demo,favorite:true,tint:"blue",note:"Ersatzakku im Rucksack",battery:82,online:true,positions:track(51.4340,6.7620,120)),
            Device(id:"demo2",name:"Nova",group:"Familie",origin:.demo,tint:"orange",symbol:"figure.hiking",battery:17,online:true,positions:track(51.4395,6.7710,900)),
            Device(id:"demo3",name:"Basis",group:"Camp",origin:.demo,tint:"green",symbol:"tent.fill",battery:54,online:false,positions:track(51.4302,6.7745,86400)),
            Device(id:"demo4",name:"Reserve",group:"Camp",origin:.demo,tint:"purple",symbol:"car.fill")
        ]
    }
}
