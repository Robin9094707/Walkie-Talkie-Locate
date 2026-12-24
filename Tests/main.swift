import Foundation

var failures = 0
func expect(_ ok:Bool,_ label:String) { print(ok ? "ok   " : "FAIL ",label); if !ok { failures += 1 } }
func near(_ r:(Double,Double)?,_ a:Double,_ b:Double) -> Bool { r.map { abs($0.0-a) < 1e-4 && abs($0.1-b) < 1e-4 } ?? false }

expect(near(Coordinates.parse("51.4340, 6.7620"),51.434,6.762),"decimal")
expect(near(Coordinates.parse("51.434,6.762"),51.434,6.762),"decimal without space")
expect(near(Coordinates.parse("51,434 6,762"),51.434,6.762),"German decimal comma")
expect(near(Coordinates.parse("51,434, 6,762"),51.434,6.762),"German decimal comma with separator")
expect(near(Coordinates.parse("N51.434 E6.762"),51.434,6.762),"prefix letters")
expect(near(Coordinates.parse("33.5 S 70.6 W"),-33.5,-70.6),"suffix letters")
expect(near(Coordinates.parse("51°26'02.4\"N 6°45'43.2\"E"),51.434,6.762),"degrees minutes seconds")
expect(near(Coordinates.parse("https://maps.apple.com/?ll=51.434,6.762&q=Atlas"),51.434,6.762),"Apple link")
expect(near(Coordinates.parse("https://www.google.com/maps?q=51.434%2C6.762"),51.434,6.762),"Google link")
expect(near(Coordinates.parse("https://www.google.com/maps/@51.434,6.762,15z"),51.434,6.762),"Google view link")
expect(near(Coordinates.parse("geo:51.434,6.762"),51.434,6.762),"geo link")
for bad in ["","Hallo","51.434","91.5, 6.7","6.7 E 51.4 N","0.0, 0.0","https://maps.app.goo.gl/abc1.5,2.5"] {
    expect(Coordinates.parse(bad) == nil,"rejects '\(bad)'")
}
expect(IMEI.valid("490154203237518"),"IMEI valid")
expect(!IMEI.valid("490154203237519"),"IMEI checksum")
expect(!IMEI.valid("49015420323751"),"IMEI length")

let row:Row = ["uid":7,"name":"Atlas","battery":82,"online":1,"lat":51.4,"lng":6.7,"timestamp":1_700_000_000_000]
var d = Device(row:row)!
expect(d.id == "own|7" && d.battery == 82 && d.online == true,"server row")
expect(d.latest?.time == Date(timeIntervalSince1970:1_700_000_000),"milliseconds")
expect(Device(row:["uid":7,"lat":51.4,"lng":6.7,"time":"2026-01-01 10:00:00"])?.latest?.time == nil,"no guessed time zone")
expect(Device(row:["name":"x"]) == nil,"row without identifier")
d.alias = "Mein Funk"; d.note = "Rucksack"
let same = [d].merged(with:[Device(row:row)!])
expect(same.count == 1 && same[0].title == "Mein Funk" && same[0].note == "Rucksack" && same[0].positions.count == 1,"merge keeps own data, no duplicate fix")
var moved = row; moved["lat"] = 51.5; moved["timestamp"] = 1_700_000_100_000
expect([d].merged(with:[Device(row:moved)!])[0].positions.map(\.latitude) == [51.5,51.4],"history newest first")
let local = Device(name:"Lokal")
expect([local,d].merged(with:[]).map(\.id) == [local.id],"local devices survive, removed server devices go")
let other = Device(row:row,from:"Team")!
expect([d,other].persistable.map(\.id) == [d.id] && [d].persistable[0].online == nil,"shared people are not stored")
for i in 0..<400 { d.add(Position(latitude:1,longitude:Double(i)/10+1,time:Date(timeIntervalSince1970:Double(i)),source:.manual)) }
expect(d.positions.count == Device.historyLimit,"history limit")
let copy = try JSONDecoder().decode([Device].self,from:JSONEncoder().encode([local]))
expect(copy == [local],"storage round trip")
expect(GPX.make(Device(name:"A & <B>")).contains("A &amp; &lt;B&gt;"),"GPX escaping")

func issue(_ s:String,_ code:Int) -> String { ResponseIssue.describe(Data(s.utf8),status:code,step:"Anmeldung").message }
expect(issue("<html>\r\n<head><title>403 Forbidden",403).contains("bevor er Konto"),"gateway block is named")
expect(!issue("{\"message\":\"secret@example.org\"}",400).contains("secret"),"server text is not shown")
exit(failures == 0 ? 0 : 1)
