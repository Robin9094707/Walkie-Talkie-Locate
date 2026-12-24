import SwiftUI

struct AccountScreen:View {
    @Environment(Model.self) private var model
    @AppStorage("interval") private var interval = 60
    @State private var email = ""
    @State private var secret = ""
    @State private var useCode = false
    @State private var remember = true
    @State private var leaving = false
    @State private var checks:[Ola.Check] = []
    @State private var checking = false

    var body:some View {
        NavigationStack {
            Form {
                if model.demo {
                    Section {
                        Button("Beispieldaten beenden",systemImage:"xmark.circle") { model.demo = false }
                    } footer: { Text("Du siehst gerade erfundene Geräte. Deine eigenen sind unverändert gespeichert.") }
                }
                if model.connected { session } else { login }
                if !model.note.isEmpty { Section { Label(model.note,systemImage:"info.circle.fill").font(.callout).foregroundStyle(.orange).textSelection(.enabled) } }
                diagnosis
                Section("Gut zu wissen") {
                    Text("Deine Geräte, Notizen und Verläufe liegen nur auf diesem iPhone. Positionen aus Ola sind der letzte Stand des Servers, Funkort kann das Funkgerät nicht direkt orten.")
                    Text("Geräte binden und Funkgruppen ändern geht weiterhin nur in Ola Radio oder am Funkgerät.")
                    Link("Handbuch zum Alervites AT1",destination:URL(string:"https://baofeng.s3.amazonaws.com/Alervites_AT1_User_Manual_202603.pdf")!)
                }.font(.subheadline)
            }
            .navigationTitle("Verbindung")
            .scrollDismissesKeyboard(.interactively)
        }
    }
    private var session:some View {
        Section {
            Label("Mit Ola verbunden",systemImage:"checkmark.circle.fill").foregroundStyle(.green)
            if let t = model.lastRefresh { LabeledContent("Zuletzt geladen",value:t.formatted(date:.omitted,time:.shortened)) }
            Picker("Automatisch laden",selection:$interval) {
                Text("Aus").tag(0); Text("Alle 30 Sekunden").tag(30); Text("Jede Minute").tag(60); Text("Alle 5 Minuten").tag(300)
            }
            Button("Jetzt laden",systemImage:"arrow.clockwise") { Task { await model.refresh() } }.disabled(model.busy || model.demo)
            Button("Abmelden",systemImage:"rectangle.portrait.and.arrow.right",role:.destructive) { leaving = true }
                .confirmationDialog("Von Ola abmelden?",isPresented:$leaving,titleVisibility:.visible) { Button("Abmelden",role:.destructive) { model.logout() } }
                    message: { Text("Geräte aus Ola und ihr Verlauf werden von diesem iPhone entfernt. Selbst angelegte Geräte bleiben.") }
        } header: { Text("Ola-Konto") } footer: { Text("Lädt nur, solange Funkort geöffnet ist.") }
    }
    @ViewBuilder private var login:some View {
        let address = email.trimmingCharacters(in:.whitespacesAndNewlines)
        Section {
            Picker("Anmeldung",selection:$useCode) { Text("Passwort").tag(false); Text("E-Mail-Code").tag(true) }.pickerStyle(.segmented).onChange(of:useCode) { secret = "" }
            TextField("E-Mail-Adresse",text:$email).keyboardType(.emailAddress).textContentType(.username).textInputAutocapitalization(.never).autocorrectionDisabled()
            if useCode {
                TextField("Code aus der E-Mail",text:$secret).textContentType(.oneTimeCode).keyboardType(.numberPad)
                Button("Code anfordern") { Task { await model.requestCode(address) } }.disabled(address.isEmpty || model.busy)
            } else { SecureField("Passwort",text:$secret).textContentType(.password) }
            Toggle("Angemeldet bleiben",isOn:$remember)
            Button {
                Task {
                    let value = secret
                    secret = ""
                    await model.login(address,value,code:useCode,remember:remember)
                }
            } label: { HStack { Text("Anmelden").frame(maxWidth:.infinity); if model.busy { ProgressView() } } }
                .bold().disabled(address.isEmpty || secret.isEmpty || model.busy)
        } header: { Text("Mit Ola verbinden (experimentell)") } footer: {
            Text("Hinweis: Ola erwartet verschlüsselte Anfragen (Servercode 10005). Dieses Verfahren kennt Funkort noch nicht, deshalb schlägt die Anmeldung zurzeit fehl. Prüfe das unten mit „Verbindung prüfen“. Dein Passwort geht nur an den Ola-Server und wird nie gespeichert. Konten über Apple, Google oder Telefonnummer gehen hier nicht.")
        }
    }
    private var diagnosis:some View {
        Section {
            Button {
                Task { checking = true; checks = await Ola.check(); checking = false }
            } label: { HStack { Label("Verbindung prüfen",systemImage:"stethoscope"); Spacer(); if checking { ProgressView() } } }.disabled(checking)
            ForEach(checks) { c in
                Label {
                    VStack(alignment:.leading) { Text(c.id); Text(c.detail).font(.caption).foregroundStyle(.secondary).textSelection(.enabled) }
                } icon: { Image(systemName:c.good ? "checkmark.circle.fill" : "xmark.octagon.fill").foregroundStyle(c.good ? Color.green : Color.red) }
            }
        } header: { Text("Diagnose") } footer: { Text("Fragt beide Ola-Server ohne E-Mail, Passwort oder Gerätedaten.") }
    }
}
