import SwiftUI
import MapKit

struct DeviceList:View {
    @Environment(Model.self) private var model
    let show:(String) -> Void
    @State private var query = ""
    @State private var adding = false
    @State private var doomed:Device?
    @AppStorage("sort") private var sort = 0
    @AppStorage("filter") private var filter = 0

    private var visible:[Device] {
        model.devices.filter { d in
            (filter == 0 || (filter == 1 && d.favorite) || (filter == 2 && !d.shared) || (filter == 3 && d.shared)) &&
            (query.isEmpty || [d.title,d.name,d.model,d.group,d.note].joined(separator:" ").localizedCaseInsensitiveContains(query))
        }.sorted { a,b in
            if a.favorite != b.favorite { return a.favorite }
            if sort == 1, a.battery != b.battery { return (a.battery ?? 101) < (b.battery ?? 101) }
            if sort == 2, a.latest?.sortDate != b.latest?.sortDate { return (a.latest?.sortDate ?? .distantPast) > (b.latest?.sortDate ?? .distantPast) }
            return a.title.localizedStandardCompare(b.title) == .orderedAscending
        }
    }
    var body:some View {
        NavigationStack {
            List {
                if !model.storageError.isEmpty { Label(model.storageError,systemImage:"exclamationmark.triangle.fill").foregroundStyle(.red).font(.footnote) }
                ForEach(visible) { d in
                    NavigationLink(value:d.id) { row(d) }
                        .swipeActions(edge:.leading) {
                            Button(d.favorite ? "Kein Favorit" : "Favorit",systemImage:d.favorite ? "star.slash" : "star.fill") { model.change(d.id) { $0.favorite.toggle() } }.tint(.yellow)
                        }
                        .swipeActions {
                            if d.origin != .ola { Button("Löschen",systemImage:"trash") { doomed = d }.tint(.red) }
                            if d.latest != nil { Button("Karte",systemImage:"map") { show(d.id) }.tint(.blue) }
                        }
                }
            }
            .overlay {
                if visible.isEmpty {
                    if model.devices.isEmpty {
                        ContentUnavailableView { Label("Noch keine Geräte",systemImage:"antenna.radiowaves.left.and.right") }
                            description: { Text("Lege dein erstes Funkgerät an.") }
                            actions: { Button("Gerät hinzufügen") { adding = true }.buttonStyle(.glassProminent) }
                    } else { ContentUnavailableView("Keine Treffer",systemImage:"magnifyingglass",description:Text("Ändere Suche oder Filter.")) }
                }
            }
            .navigationTitle(model.demo ? "Beispielgeräte" : "Geräte")
            .searchable(text:$query,prompt:"Name, Gruppe oder Notiz")
            .refreshable { await model.refresh() }
            .navigationDestination(for:String.self) { DeviceDetail(id:$0) }
            .toolbar {
                ToolbarItem(placement:.topBarLeading) {
                    Menu {
                        Picker("Anzeigen",selection:$filter) { Text("Alle").tag(0); Text("Favoriten").tag(1); Text("Eigene").tag(2); Text("Geteilte").tag(3) }
                        Picker("Sortieren",selection:$sort) { Text("Name").tag(0); Text("Niedrigster Akku zuerst").tag(1); Text("Letzte Position").tag(2) }
                    } label: { Label("Filter und Sortierung",systemImage:"line.3.horizontal.decrease") }
                }
                ToolbarItem(placement:.topBarTrailing) { Button("Gerät hinzufügen",systemImage:"plus") { adding = true } }
            }
            .sheet(isPresented:$adding) { DeviceEditor(device:Device()).privacyCover() }
            .confirmationDialog("„\(doomed?.title ?? "")“ löschen?",isPresented:Binding(get:{ doomed != nil },set:{ if !$0 { doomed = nil } }),titleVisibility:.visible,presenting:doomed) { d in
                Button("Löschen",role:.destructive) { model.delete(d.id) }
            } message: { _ in Text("Der Positionsverlauf wird auch gelöscht.") }
        }
    }
    private func row(_ d:Device) -> some View {
        HStack(spacing:14) {
            Avatar(device:d)
            VStack(alignment:.leading,spacing:3) {
                HStack(spacing:5) {
                    Text(d.title).font(.headline)
                    if d.favorite { Image(systemName:"star.fill").font(.caption2).foregroundStyle(.yellow).accessibilityLabel("Favorit") }
                }
                if !d.group.isEmpty { Text(d.group).font(.subheadline).foregroundStyle(.secondary) }
                Age(position:d.latest).font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            if let b = d.battery { Battery(level:b).font(.caption) }
        }.padding(.vertical,4).alignmentGuide(.listRowSeparatorLeading) { _ in 60 }
    }
}

struct DeviceDetail:View {
    @Environment(Model.self) private var model
    @Environment(\.dismiss) private var dismiss
    let id:String
    @State private var editing = false
    @State private var placing = false
    @State private var deleting = false
    @State private var clearing = false
    @State private var saved = 0

    var body:some View {
        if let d = model.device(id) { content(d) }
        else { ContentUnavailableView("Gerät nicht mehr vorhanden",systemImage:"antenna.radiowaves.left.and.right.slash") }
    }
    private func content(_ d:Device) -> some View {
        List {
            Section {
                VStack(spacing:10) {
                    Avatar(device:d,size:84)
                    Text(d.title).font(.title2.bold())
                    Text([d.model,d.group].filter { !$0.isEmpty }.joined(separator:" · ")).font(.subheadline).foregroundStyle(.secondary)
                    HStack(spacing:14) {
                        if let o = d.online { Label(o ? "Online" : "Offline",systemImage:"circle.fill").foregroundStyle(o ? Color.green : Color.secondary) }
                        if let b = d.battery { Battery(level:b) }
                        if let p = d.latest, let far = model.locator.distance(to:p) { Label(far,systemImage:"location").foregroundStyle(.secondary) }
                    }.font(.subheadline.weight(.medium))
                }.frame(maxWidth:.infinity)
            }.listRowBackground(Color.clear)
            Section {
                if let p = d.latest {
                    Map(initialPosition:.region(MKCoordinateRegion(center:p.coordinate,latitudinalMeters:900,longitudinalMeters:900)),interactionModes:[]) {
                        Annotation("",coordinate:p.coordinate,anchor:.bottom) { Marker3D(device:d,selected:false) }
                    }.id(p.id).frame(height:170).listRowInsets(EdgeInsets()).accessibilityHidden(true)
                    LabeledContent("Gemessen") { Age(position:p) }
                    if let t = p.time { LabeledContent("Zeitpunkt",value:t.formatted(date:.abbreviated,time:.shortened)) }
                    LabeledContent("Genauigkeit",value:p.accuracy.map { "± \(Int($0.rounded())) m" } ?? "Nicht bekannt")
                    LabeledContent("Quelle",value:p.sourceName)
                    LabeledContent("Koordinaten") { Text(p.text).monospacedDigit().textSelection(.enabled) }
                    Button("Route in Apple Karten",systemImage:"arrow.triangle.turn.up.right.diamond.fill") { openRoute(d,p) }
                    ShareLink(item:URL(string:"https://maps.apple.com/?ll=\(p.latitude),\(p.longitude)")!) { Label("Ort teilen",systemImage:"square.and.arrow.up") }
                } else { Text("Noch keine Position gespeichert.").foregroundStyle(.secondary) }
            } header: { Text("Letzte Position") }
            if !d.shared {
                Section {
                    Button("Gerät ist hier bei mir",systemImage:"iphone.radiowaves.left.and.right") { markHere() }
                    Button("Koordinaten eintragen",systemImage:"mappin.and.ellipse") { placing = true }
                    if model.locator.denied { Text("Erlaube Funkort den Standortzugriff in den iPhone-Einstellungen, um den eigenen Ort zu übernehmen.").font(.footnote).foregroundStyle(.orange) }
                } header: { Text("Position festhalten") }
                    footer: { Text("„Hier bei mir“ speichert den Ort deines iPhones für dieses Gerät. Das Funkgerät selbst wird dabei nicht abgefragt.") }
            }
            if !d.note.isEmpty || !d.imei.isEmpty || !d.simNumber.isEmpty {
                Section("Angaben") {
                    if !d.imei.isEmpty { LabeledContent("IMEI") { Text(d.imei).monospacedDigit().textSelection(.enabled) } }
                    if !d.simNumber.isEmpty { LabeledContent("SIM-Nummer") { Text(d.simNumber).textSelection(.enabled) } }
                    if !d.note.isEmpty { Text(d.note) }
                }
            }
            if d.positions.count > 1 {
                Section("Verlauf") {
                    ForEach(d.positions.dropFirst().prefix(20)) { p in
                        Button { openRoute(d,p) } label: {
                            VStack(alignment:.leading,spacing:2) {
                                Text(p.time?.formatted(date:.abbreviated,time:.shortened) ?? "Messzeit unbekannt")
                                Text(p.text + " · " + p.sourceName).font(.caption).foregroundStyle(.secondary).monospacedDigit()
                            }
                        }.tint(.primary)
                    }
                    ShareLink(item:GPX.make(d),preview:SharePreview("Verlauf " + d.title)) { Label("Verlauf als GPX teilen",systemImage:"point.topleft.down.to.point.bottomright.curvepath") }
                    if !d.shared { Button("Verlauf löschen",systemImage:"clock.badge.xmark",role:.destructive) { clearing = true } }
                }
            }
            if d.origin != .ola {
                Section { Button("Gerät löschen",systemImage:"trash",role:.destructive) { deleting = true } }
            }
        }
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement:.topBarTrailing) {
                Button(d.favorite ? "Favorit entfernen" : "Als Favorit markieren",systemImage:d.favorite ? "star.fill" : "star") { model.change(id) { $0.favorite.toggle() } }
            }
            ToolbarItem(placement:.topBarTrailing) { if !d.shared { Button("Bearbeiten") { editing = true } } }
        }
        .sensoryFeedback(.success,trigger:saved)
        .sheet(isPresented:$editing) { DeviceEditor(device:d,isNew:false).privacyCover() }
        .sheet(isPresented:$placing) { PositionEditor(id:id).privacyCover() }
        .confirmationDialog("Gerät und Verlauf löschen?",isPresented:$deleting,titleVisibility:.visible) {
            Button("Löschen",role:.destructive) { model.delete(id); dismiss() }
        }
        .confirmationDialog("Verlauf bis auf die letzte Position löschen?",isPresented:$clearing,titleVisibility:.visible) {
            Button("Löschen",role:.destructive) { model.change(id) { $0.positions = Array($0.positions.prefix(1)) } }
        }
        .onChange(of:model.locator.here) { if waiting { markHere() } }
    }
    @State private var waiting = false
    private func markHere() {
        // Only accept a fresh fix, never a cached one from somewhere else.
        guard let here = model.locator.here, here.timestamp.timeIntervalSinceNow > -30, here.horizontalAccuracy > 0 else {
            waiting = true; model.locator.start(); return
        }
        waiting = false
        model.change(id) { $0.add(Position(latitude:here.coordinate.latitude,longitude:here.coordinate.longitude,accuracy:here.horizontalAccuracy,time:here.timestamp,source:.phone)) }
        saved += 1
    }
}

struct DeviceEditor:View {
    @Environment(Model.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State var device:Device
    var isNew = true
    private var fromOla:Bool { device.origin == .ola }

    var body:some View {
        NavigationStack {
            Form {
                Section { Avatar(device:device,size:84).frame(maxWidth:.infinity) }.listRowBackground(Color.clear)
                Section {
                    if fromOla { TextField(device.name,text:$device.alias) }
                    else {
                        TextField("Name",text:$device.name)
                        TextField("Modell",text:$device.model)
                        TextField("Gruppe",text:$device.group)
                    }
                } header: { Text(fromOla ? "Eigener Name" : "Gerät") }
                    footer: { if fromOla { Text("Gilt nur in Funkort. Der Name in Ola Radio bleibt unverändert.") } }
                Section("Farbe") { grid(Look.tints.map { ($0.0,$0.2) },selection:$device.tint) { key in Circle().fill((Look.tints.first { $0.0 == key }?.1 ?? .blue).gradient).frame(width:34,height:34) } }
                Section("Symbol") { grid(Look.symbols,selection:$device.symbol) { Image(systemName:$0).font(.title3).frame(width:34,height:34) } }
                Section {
                    if !fromOla { TextField("IMEI",text:$device.imei).keyboardType(.numberPad) }
                    TextField("SIM-Nummer",text:$device.simNumber).keyboardType(.phonePad)
                    TextField("Notiz",text:$device.note,axis:.vertical).lineLimit(2...6)
                } header: { Text("Angaben") } footer: {
                    if !fromOla, !device.imei.isEmpty, !IMEI.valid(device.imei) { Text("Diese IMEI ist ungültig. Sie hat 15 Ziffern und steht am Gerät unter „About“.").foregroundStyle(.orange) }
                    else { Text("Bleibt auf diesem iPhone. Die IMEI zeigt das Funkgerät im Menü „About“.") }
                }
            }
            .navigationTitle(isNew ? "Neues Gerät" : "Bearbeiten").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement:.cancellationAction) { Button("Abbrechen") { dismiss() } }
                ToolbarItem(placement:.confirmationAction) {
                    Button("Sichern") {
                        // A refresh may have added positions while the editor was open.
                        if let live = model.device(device.id) { device.positions = live.positions; device.battery = live.battery; device.online = live.online }
                        if model.demo { device.origin = .demo }
                        model.put(device); dismiss()
                    }.disabled(!fromOla && device.name.trimmingCharacters(in:.whitespaces).isEmpty)
                }
            }
        }
    }
    private func grid<V:View>(_ items:[(String,String)],selection:Binding<String>,@ViewBuilder _ content:@escaping (String) -> V) -> some View {
        LazyVGrid(columns:[GridItem(.adaptive(minimum:50))],spacing:10) {
            ForEach(items,id:\.0) { item in
                Button { selection.wrappedValue = item.0 } label: {
                    content(item.0).frame(width:46,height:46)
                        .overlay(Circle().stroke(selection.wrappedValue == item.0 ? Color.primary : .clear,lineWidth:2.5))
                }.buttonStyle(.plain).accessibilityLabel(item.1).accessibilityAddTraits(selection.wrappedValue == item.0 ? .isSelected : [])
            }
        }.padding(.vertical,4)
    }
}

struct PositionEditor:View {
    @Environment(Model.self) private var model
    @Environment(\.dismiss) private var dismiss
    let id:String
    @State private var text = ""
    @State private var time = Date.now
    var body:some View {
        let point = Coordinates.parse(text)
        NavigationStack {
            Form {
                Section {
                    TextField("51.4340, 6.7620",text:$text,axis:.vertical).autocorrectionDisabled().textInputAutocapitalization(.never)
                    PasteButton(payloadType:String.self) { items in if let first = items.first { Task { @MainActor in text = first } } }
                    DatePicker("Zeitpunkt",selection:$time,in:...Date.now)
                } footer: {
                    if !text.isEmpty, point == nil { Text("Darin steckt keine lesbare Position. Kurzlinks bitte erst in der Karten-App öffnen.").foregroundStyle(.orange) }
                    else { Text("Breite zuerst, dann Länge. Links aus Apple Karten und Google Maps gehen auch.") }
                }
                if let point {
                    let c = CLLocationCoordinate2D(latitude:point.0,longitude:point.1)
                    Section("Stimmt der Ort?") {
                        Map(initialPosition:.region(MKCoordinateRegion(center:c,latitudinalMeters:3000,longitudinalMeters:3000))) { Marker(model.device(id)?.title ?? "",coordinate:c) }
                            .id("\(point.0),\(point.1)").frame(height:240).listRowInsets(EdgeInsets())
                    }
                }
            }
            .navigationTitle("Position eintragen").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement:.cancellationAction) { Button("Abbrechen") { dismiss() } }
                ToolbarItem(placement:.confirmationAction) {
                    Button("Sichern") {
                        guard let point else { return }
                        model.change(id) { $0.add(Position(latitude:point.0,longitude:point.1,time:time,source:.manual)) }
                        dismiss()
                    }.disabled(point == nil)
                }
            }
        }
    }
}
