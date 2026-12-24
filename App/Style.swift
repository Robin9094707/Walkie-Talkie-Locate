import SwiftUI
import MapKit

enum Look {
    static let tints:[(String,Color,String)] = [("blue",.blue,"Blau"),("teal",.teal,"Türkis"),("green",.green,"Grün"),("orange",.orange,"Orange"),
                                                ("red",.red,"Rot"),("pink",.pink,"Rosa"),("purple",.purple,"Lila"),("indigo",.indigo,"Indigo")]
    static let symbols:[(String,String)] = [("antenna.radiowaves.left.and.right","Funkgerät"),("person.fill","Person"),("figure.hiking","Wandern"),("figure.child","Kind"),
                                            ("car.fill","Auto"),("bicycle","Fahrrad"),("tent.fill","Zelt"),("house.fill","Haus"),("backpack.fill","Rucksack"),("dog.fill","Hund")]
}
extension Device {
    var color:Color { Look.tints.first { $0.0 == tint }?.1 ?? .blue }
    var coordinate:CLLocationCoordinate2D? { latest.map(\.coordinate) }
}
extension Position {
    var coordinate:CLLocationCoordinate2D { .init(latitude:latitude,longitude:longitude) }
    var sourceName:String {
        switch source { case .server: "Ola-Server"; case .manual: "Eingetragen"; case .phone: "Vom iPhone" }
    }
}

struct Avatar:View {
    let device:Device
    var size:CGFloat = 46
    var ring = false
    var body:some View {
        Image(systemName:device.symbol).font(.system(size:size*0.42,weight:.semibold)).foregroundStyle(.white)
            .frame(width:size,height:size).background(device.color.gradient,in:Circle())
            .overlay { if ring { Circle().stroke(.white,lineWidth:3) } }
            .overlay(alignment:.bottomTrailing) {
                if let online = device.online {
                    Circle().fill(online ? Color.green : Color.gray).frame(width:size*0.27,height:size*0.27)
                        .overlay(Circle().stroke(Color(uiColor:.systemBackground),lineWidth:2))
                }
            }.accessibilityHidden(true)
    }
}
struct Battery:View {
    let level:Int
    var body:some View {
        Label("\(level) %",systemImage:"battery.\(min(100,((level+12)/25)*25))percent")
            .monospacedDigit().foregroundStyle(level < 20 ? Color.red : Color.secondary)
            .accessibilityLabel("Akku \(level) Prozent")
    }
}
/// Age of the position. Never presents an unknown time as current.
struct Age:View {
    let position:Position?
    var body:some View {
        if let p = position {
            if let t = p.time { Text(t,format:.relative(presentation:.named)) } else { Text("Messzeit unbekannt") }
        } else { Text("Noch keine Position") }
    }
}
struct Marker3D:View {
    let device:Device
    let selected:Bool
    var body:some View {
        VStack(spacing:-3) {
            Avatar(device:device,size:selected ? 54 : 42,ring:true)
            Image(systemName:"triangle.fill").font(.system(size:11)).rotationEffect(.degrees(180)).foregroundStyle(.white)
        }
        .shadow(color:.black.opacity(0.3),radius:5,y:3)
        .animation(.spring(duration:0.3),value:selected)
    }
}
struct PrivacyCover:ViewModifier {
    @Environment(\.scenePhase) private var phase
    func body(content:Content) -> some View {
        content.overlay {
            if phase != .active {
                ZStack {
                    Color(uiColor:.systemBackground)
                    Image(systemName:"antenna.radiowaves.left.and.right").font(.system(size:54,weight:.semibold)).foregroundStyle(.tint)
                }.ignoresSafeArea()
            }
        }
    }
}
extension View { func privacyCover() -> some View { modifier(PrivacyCover()) } }

func openRoute(_ device:Device,_ p:Position) {
    let item = MKMapItem(location:CLLocation(latitude:p.latitude,longitude:p.longitude),address:nil)
    item.name = device.title
    item.openInMaps(launchOptions:[MKLaunchOptionsDirectionsModeKey:MKLaunchOptionsDirectionsModeDefault])
}
