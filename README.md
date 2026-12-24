# Funkort • Walkie Talkie Locate

Unabhängige iPhone-App (iOS 26+) zum Verwalten und Wiederfinden von Funkgeräten wie dem Alervites PoC-AT1. SwiftUI und MapKit, nur Apple-Frameworks.

## Was ohne Ola-Konto geht

- Geräte mit Name, Farbe, Symbol, Gruppe, IMEI, SIM-Nummer und Notiz anlegen
- Position festhalten: Ort des iPhones übernehmen, Koordinaten eintragen oder einen Kartenlink einfügen
- Karte mit Verlauf, Entfernung, Route und GPX-Export

Das ist keine Fernortung. Das Funkgerät meldet seinen Standort nur an den Ola-Server.

## Ola-Anbindung (experimentell)

Die Pfade und das Verhalten stammen aus Ola Radio für Android 2.5.11. Stand Dezember 2026 ist der Ablauf so weit bekannt:

1. Ohne den Header `x-appserv-id: alervites_radio_en` antwortet der Gateway mit HTTP 403, bevor er irgendetwas prüft. Funkort sendet diesen Header jetzt.
2. Mit dem Header prüft der Server den Zeitstempel (`x-timestamp`, Millisekunden). Funkort gleicht die Uhr bei Bedarf am Server ab.
3. Danach verlangt der Server **verschlüsselte Anfragen** und antwortet sonst mit `{"code":10005,"msg":"Illegal Access!"}`. Die App verschlüsselt den Anfrageinhalt (AES-CBC, Schlüssel über ein Feld `encryptionIdx`, zusätzlich RSA). Dieses Verfahren ist aus der stripped-Firmware/Binärdatei nicht zuverlässig rekonstruierbar.

Deshalb funktioniert die Ola-Anmeldung in Funkort noch nicht. „Verbindung prüfen“ in der App zeigt genau, an welcher dieser Stufen es steht. Um weiterzukommen, bräuchte es einen Mitschnitt einer echten, entschlüsselten App-Anfrage (Flutter-Apps umgehen System-Proxy und Nutzer-Zertifikate, das ist aufwändig).

Die Firmware V26032 des AT1 hilft dabei nicht: Das Gerät spricht mit `eu-access2c.olaradio.top` über ein eigenes Protobuf-Protokoll (GWPTT), nicht über die Konto-API der App.

## Daten

Eigene Geräte und Verläufe liegen geschützt auf dem iPhone. Positionen anderer Gruppenmitglieder werden nicht gespeichert. Das Passwort wird nie gespeichert, die Sitzung auf Wunsch im Schlüsselbund. Der Standort des iPhones wird nicht an Ola gesendet.

## Installation

Unter Actions den neuesten erfolgreichen iOS-Lauf öffnen, `Funkort-IPA` herunterladen, das ZIP einmal entpacken und `Funkort.ipa` mit eigenem Zertifikat signieren und installieren. Die IPA ist unsigniert. Keine Secrets in GitHub hinterlegen.

## Aufbau

`App/Core.swift` und `App/Ola.swift` enthalten Logik ohne Oberfläche und werden bei jedem Build durch `Tests/main.swift` geprüft. Der zweite Job fotografiert die Oberfläche im Simulator.
