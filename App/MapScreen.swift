import SwiftUI
import MapKit

struct Pick:Identifiable { let id:String }

struct MapScreen:View {
    @Environment(Model.self) private var model
    @Binding var selected:String?
    @Binding var tab:Int
    @AppStorage("satellite") private var satellite = false
    @State private var camera:MapCameraPosition = .automatic
    @State private var detail:Pick?
    @State private var adding = false

    private var ordered:[Device] {
        model.devices.sorted {
            if $0.favorite != $1.favorite { return $0.favorite }
            return ($0.latest?.sortDate ?? .distantPast) > ($1.latest?.sortDate ?? .distantPast)
        }
    }
    var body:some View {
        Map(position:$camera) {
            UserAnnotation()
            if let d = model.device(selected), let p = d.latest {
                if d.positions.count > 1 {
                    MapPolyline(coordinates:d.positions.map(\.coordinate)).stroke(d.color.opacity(0.75),style:StrokeStyle(lineWidth:4,lineCap:.round,lineJoin:.round,dash:[1,8]))
                }
                if let r = p.accuracy {
                    MapCircle(center:p.coordinate,radius:r).foregroundStyle(d.color.opacity(0.15)).stroke(d.color.opacity(0.6),lineWidth:1)
                }
            }
            ForEach(model.devices) { d in
                if let c = d.coordinate {
                    Annotation(d.title,coordinate:c,anchor:.bottom) {
                        Button { focus(d.id) } label: { Marker3D(device:d,selected:selected == d.id) }
                            .buttonStyle(.plain).accessibilityLabel(d.title)
                    }
                }
            }
        }
        .mapStyle(satellite ? .hybrid(elevation:.realistic) : .standard(elevation:.realistic))
        .mapControls { MapCompass(); MapScaleView() }
        .safeAreaInset(edge:.bottom,spacing:0) { bottom }
        .overlay(alignment:.topTrailing) { controls }
        .overlay(alignment:.topLeading) {
            if model.demo {
                Label("Beispieldaten",systemImage:"eye").font(.footnote.weight(.semibold)).padding(.horizontal,14).padding(.vertical,9).glassEffect().padding(.leading)
            }
        }
        .onAppear { if let selected { focus(selected) } }
        .onChange(of:selected) { _,id in if let id { focus(id) } }
        .onChange(of:model.demo) { selected = nil; camera = .automatic }
        .sheet(item:$detail) { pick in
            NavigationStack { DeviceDetail(id:pick.id) }.presentationDetents([.medium,.large]).privacyCover()
        }
        .sheet(isPresented:$adding) { DeviceEditor(device:Device()).privacyCover() }
    }
    private var controls:some View {
        GlassEffectContainer(spacing:10) {
            VStack(spacing:10) {
                Button { satellite.toggle() } label: { Label(satellite ? "Standardkarte" : "Satellit",systemImage:satellite ? "map" : "globe.europe.africa.fill").frame(width:26,height:30) }
                Button { withAnimation { selected = nil; camera = .automatic } } label: { Label("Alle anzeigen",systemImage:"arrow.up.left.and.arrow.down.right").frame(width:26,height:30) }
                Button {
                    model.locator.start()
                    withAnimation { camera = .userLocation(fallback:.automatic) }
                } label: { Label("Mein Standort",systemImage:"location.fill").frame(width:26,height:30) }
                if model.connected && !model.demo {
                    Button { Task { await model.refresh() } } label: {
                        if model.busy { ProgressView().frame(width:26,height:30) }
                        else { Label("Aktualisieren",systemImage:"arrow.clockwise").frame(width:26,height:30) }
                    }.disabled(model.busy)
                }
            }
        }
        .labelStyle(.iconOnly).buttonStyle(.glass).padding(.trailing,12).padding(.top,54)
    }
    @ViewBuilder private var bottom:some View {
        if model.devices.isEmpty {
            VStack(spacing:14) {
                Text("Wo sind deine Funkgeräte?").font(.title3.bold())
                Text("Lege ein Gerät an und merke dir seinen Ort. Dafür brauchst du kein Konto.").font(.subheadline).foregroundStyle(.secondary).multilineTextAlignment(.center)
                Button { adding = true } label: { Text("Gerät hinzufügen").frame(maxWidth:.infinity) }.buttonStyle(.glassProminent).controlSize(.large)
                HStack {
                    Button("Mit Ola verbinden") { tab = 2 }
                    Spacer()
                    Button("Beispiel ansehen") { model.startDemo() }
                }.font(.subheadline)
            }
            .padding(22).glassEffect(.regular,in:RoundedRectangle(cornerRadius:30)).padding()
        } else {
            ScrollViewReader { reader in
                ScrollView(.horizontal) {
                    LazyHStack(spacing:12) { ForEach(ordered) { card($0).id($0.id) } }.padding(.horizontal).padding(.vertical,10)
                }
                .scrollIndicators(.hidden).frame(height:112)
                .onChange(of:selected) { _,id in withAnimation { if let id { reader.scrollTo(id,anchor:.center) } } }
            }
        }
    }
    private func card(_ d:Device) -> some View {
        HStack(spacing:12) {
            Button { d.latest == nil ? (detail = Pick(id:d.id)) : focus(d.id) } label: {
                HStack(spacing:12) {
                    Avatar(device:d)
                    VStack(alignment:.leading,spacing:3) {
                        Text(d.title).font(.headline).lineLimit(1)
                        Age(position:d.latest).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                        HStack(spacing:8) {
                            if let p = d.latest, let far = model.locator.distance(to:p) { Label(far,systemImage:"location").foregroundStyle(.secondary) }
                            if let b = d.battery { Battery(level:b) }
                        }.font(.caption2.weight(.medium)).lineLimit(1)
                    }
                    Spacer(minLength:0)
                }.contentShape(Rectangle())
            }.buttonStyle(.plain)
            Button { detail = Pick(id:d.id) } label: { Image(systemName:"chevron.up.circle.fill").font(.title2).symbolRenderingMode(.hierarchical).frame(width:44,height:44) }
                .buttonStyle(.plain).foregroundStyle(d.color).accessibilityLabel("Details zu " + d.title)
        }
        .padding(.leading,14).padding(.trailing,6).frame(width:272,height:88)
        .glassEffect(selected == d.id ? .regular.tint(d.color.opacity(0.22)) : .regular,in:RoundedRectangle(cornerRadius:26))
    }
    private func focus(_ id:String) {
        selected = id
        guard let d = model.device(id), let p = d.latest else { return }
        let span = max(900,min(2_000_000,(p.accuracy ?? 0)*5))
        withAnimation(.easeInOut) { camera = .region(MKCoordinateRegion(center:p.coordinate,latitudinalMeters:span,longitudinalMeters:span)) }
    }
}
