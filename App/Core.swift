import Foundation

// Pure model code without UIKit or SwiftUI. Tests/main.swift runs it on the build host.

struct Position:Codable, Identifiable, Equatable {
    enum Source:String, Codable { case server, manual, phone }
    var id = UUID()
    var latitude:Double
    var longitude:Double
    var accuracy:Double?
    var time:Date?          // measured, if the source reported a readable time
    var received = Date()   // stored in this app
    var source:Source

    var sortDate:Date { time ?? received }
    var text:String { String(format:"%.6f, %.6f",locale:Locale(identifier:"en_US_POSIX"),latitude,longitude) }

    static func valid(_ lat:Double,_ lon:Double) -> Bool {
        lat.isFinite && lon.isFinite && abs(lat) <= 90 && abs(lon) <= 180 && (lat != 0 || lon != 0)
    }
}

struct Device:Codable, Identifiable, Equatable {
    enum Origin:String, Codable { case local, ola, demo }
    static let historyLimit = 300
    var id = UUID().uuidString
    var name = ""
    var alias = ""          // own name for a device whose name comes from Ola
    var model = "Alervites PoC-AT1"
    var group = ""
    var origin = Origin.local
    var shared = false
    var favorite = false
    var tint = "blue"
    var symbol = "antenna.radiowaves.left.and.right"
    var imei = ""
    var simNumber = ""
    var note = ""
    var battery:Int?
    var online:Bool?
    var positions = [Position]()   // newest first

    var title:String { !alias.isEmpty ? alias : (name.isEmpty ? "Funkgerät" : name) }
    var latest:Position? { positions.first }

    mutating func add(_ p:Position) {
        guard Position.valid(p.latitude,p.longitude) else { return }
        // Polling returns the same fix again and again. Keep it once.
        if p.source == .server, positions.contains(where: {
            $0.source == .server && $0.time == p.time && $0.latitude == p.latitude && $0.longitude == p.longitude
        }) { return }
        positions.append(p)
        positions.sort { $0.sortDate > $1.sortDate }
        if positions.count > Self.historyLimit { positions.removeLast(positions.count - Self.historyLimit) }
    }

    /// Takes over server values and keeps everything the user entered.
    mutating func update(from fresh:Device) {
        name = fresh.name; model = fresh.model; group = fresh.group; shared = fresh.shared
        battery = fresh.battery; online = fresh.online
        fresh.positions.forEach { add($0) }
    }
}

extension Array where Element == Device {
    /// Applies a complete server list. Devices the server no longer lists disappear, local ones stay.
    func merged(with fresh:[Device]) -> [Device] {
        let known = Dictionary(filter { $0.origin == .ola }.map { ($0.id,$0) },uniquingKeysWith:{ a,_ in a })
        return filter { $0.origin == .local } + fresh.map { item in
            guard var old = known[item.id] else { return item }
            old.update(from:item)
            return old
        }
    }
    /// What may be written to disk: no demo data, no positions of other people, no stale online flags.
    var persistable:[Device] {
        filter { $0.origin != .demo && !$0.shared }.map { var d = $0; d.online = nil; return d }
    }
}

enum Coordinates {
    private static func matches(_ pattern:String,_ text:String) -> [[String]] {
        guard let regex = try? NSRegularExpression(pattern:pattern) else { return [] }
        return regex.matches(in:text,range:NSRange(text.startIndex...,in:text)).map { m in
            (0..<m.numberOfRanges).map { i in Range(m.range(at:i),in:text).map { String(text[$0]) } ?? "" }
        }
    }
    private static func number(_ s:String) -> Double? { Double(s.replacingOccurrences(of:",",with:".")) }
    private static func pair(_ a:Double?,_ b:Double?) -> (Double,Double)? {
        guard let a, let b, Position.valid(a,b) else { return nil }
        return (a,b)
    }
    private static func signed(_ value:Double?,_ letter:String,latitude:Bool) -> Double? {
        guard let value else { return nil }
        switch letter {
        case "": return value
        case "N" where latitude, "E" where !latitude, "O" where !latitude: return value
        case "S" where latitude, "W" where !latitude: return -value
        default: return nil
        }
    }
    /// Reads decimal degrees (dot or comma), degrees/minutes/seconds and map links.
    static func parse(_ input:String) -> (Double,Double)? {
        let text = input.removingPercentEncoding ?? input
        let dec = "(-?[0-9]{1,3}[.,][0-9]+)"
        let link = "(-?[0-9]{1,3}(?:\\.[0-9]+)?),\\s*\\+?(-?[0-9]{1,3}(?:\\.[0-9]+)?)"
        if text.contains("://") || text.hasPrefix("geo:") {
            for p in ["[?&](?:q|ll|query|coordinate|daddr|destination|center)=(?:loc:)?" + link,"@" + link,"geo:" + link] {
                if let m = matches(p,text).first, let r = pair(Double(m[1]),Double(m[2])) { return r }
            }
            return nil
        }
        let dms = matches("([0-9]{1,3})\\s*°\\s*([0-9]{1,2})\\s*['′’]\\s*([0-9]{1,2}(?:[.,][0-9]+)?)\\s*(?:\"|″|”|'')?\\s*([NSEWO])",text)
        if dms.count == 2 {
            func value(_ m:[String]) -> Double? {
                guard let d = number(m[1]), let min = number(m[2]), let s = number(m[3]), min < 60, s < 60 else { return nil }
                return d + min/60 + s/3600
            }
            return pair(signed(value(dms[0]),dms[0][4],latitude:true),signed(value(dms[1]),dms[1][4],latitude:false))
        }
        let pre = matches("\\b([NSEWO])\\s*:?\\s*" + dec,text)
        if pre.count == 2 { return pair(signed(number(pre[0][2]),pre[0][1],latitude:true),signed(number(pre[1][2]),pre[1][1],latitude:false)) }
        let post = matches(dec + "\\s*°?\\s*(?:([NSEWO])\\b)?",text)
        guard post.count == 2 else { return nil }
        return pair(signed(number(post[0][1]),post[0][2],latitude:true),signed(number(post[1][1]),post[1][2],latitude:false))
    }
}

enum IMEI {
    static func valid(_ s:String) -> Bool {
        guard s.count == 15, s.allSatisfy({ $0.isASCII && $0.isNumber }) else { return false }
        let sum = s.reversed().enumerated().reduce(0) { total,item in
            let d = item.element.wholeNumberValue! * (item.offset % 2 == 1 ? 2 : 1)
            return total + (d > 9 ? d - 9 : d)
        }
        return sum % 10 == 0
    }
}

enum GPX {
    static func make(_ device:Device) -> String {
        func esc(_ s:String) -> String {
            s.replacingOccurrences(of:"&",with:"&amp;").replacingOccurrences(of:"<",with:"&lt;").replacingOccurrences(of:">",with:"&gt;")
        }
        let iso = ISO8601DateFormatter()
        let points = device.positions.reversed().map { p in
            "<trkpt lat=\"\(p.latitude)\" lon=\"\(p.longitude)\">" + (p.time.map { "<time>" + iso.string(from:$0) + "</time>" } ?? "") + "</trkpt>"
        }.joined(separator:"\n")
        return "<?xml version=\"1.0\" encoding=\"UTF-8\"?>\n<gpx version=\"1.1\" creator=\"Funkort\" xmlns=\"http://www.topografix.com/GPX/1/1\"><trk><name>\(esc(device.title))</name><trkseg>\n\(points)\n</trkseg></trk></gpx>\n"
    }
}
