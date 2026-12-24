# Funkort • Walkie Talkie Locate

Unabhängige iPhone-App (iOS 26+) zum Verwalten und Wiederfinden von Funkgeräten wie dem Alervites PoC-AT1. SwiftUI und MapKit, nur Apple-Frameworks.

## Was ohne Ola-Konto geht

- Geräte mit Name, Farbe, Symbol, Gruppe, IMEI, SIM-Nummer und Notiz anlegen
- Position festhalten: Ort des iPhones übernehmen, Koordinaten eintragen oder einen Kartenlink einfügen
- Karte mit Verlauf, Entfernung, Route und GPX-Export

Das ist keine Fernortung. Das Funkgerät meldet seinen Standort nur an den Ola-Server.

## Ola-Anbindung (experimentell)

Die Pfade stammen aus Ola Radio für Android 2.5.11. Stand Dezember 2026 beantwortet der Gateway alles unter `/alervites_radio_en/api/` mit HTTP 403, auch erfundene Pfade und leere Anfragen. Er lehnt also ab, bevor Konto und Passwort geprüft werden. Welche Angaben er erwartet, ist nicht bekannt. „Verbindung prüfen“ in der App testet das ohne Kontodaten. Anmeldung und Datenformate sind deshalb unbestätigt.

Die Firmware V26032 des AT1 hilft dabei nicht: Das Gerät spricht mit `eu-access2c.olaradio.top` über ein eigenes Protobuf-Protokoll (GWPTT), nicht über die Konto-API der App.

## Daten

Eigene Geräte und Verläufe liegen geschützt auf dem iPhone. Positionen anderer Gruppenmitglieder werden nicht gespeichert. Das Passwort wird nie gespeichert, die Sitzung auf Wunsch im Schlüsselbund. Der Standort des iPhones wird nicht an Ola gesendet.

## Installation

Unter Actions den neuesten erfolgreichen iOS-Lauf öffnen, `Funkort-IPA` herunterladen, das ZIP einmal entpacken und `Funkort.ipa` mit eigenem Zertifikat signieren und installieren. Die IPA ist unsigniert. Keine Secrets in GitHub hinterlegen.

## Aufbau

`App/Core.swift` und `App/Ola.swift` enthalten Logik ohne Oberfläche und werden bei jedem Build durch `Tests/main.swift` geprüft. Der zweite Job fotografiert die Oberfläche im Simulator.
