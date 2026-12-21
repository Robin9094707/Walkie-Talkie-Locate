# Funkort • Walkie Talkie Locate

Unabhängiger iPhone-Client für das Alervites PoC-AT1, iOS 26+. SwiftUI, MapKit und Liquid Glass. Keine Gerätebindung, Konfigurationsänderung oder Standortübermittlung vom iPhone.

## Status

Experimentell. Die Pfade stammen aus Ola Radio für Android 2.5.11. Es gibt keine bestätigte öffentliche Spezifikation für Parameter, Tokenübergabe zwischen Konto und EU-PTT-Dienst, Gruppen oder Koordinaten. Ein erfolgreicher Build prüft keine Anmeldung. Keine Unterstützung für Drittanbieter-Login, CAPTCHA oder Fernklingeln. Aktualisieren fragt den letzten Serverstand ab. Die lokale Vorschau arbeitet offline mit Beispieldaten (die Apple-Karte benötigt ggf. Netz).

## Installation

Unter Actions den neuesten erfolgreichen iOS-Lauf öffnen, Funkort-IPA herunterladen, ZIP einmal entpacken und Funkort.ipa mit eigenem Zertifikat signieren und installieren. Die IPA ist unsigniert. Das Projekt verwendet nur Apple-Frameworks. Keine Secrets in GitHub hinterlegen. Bei Problemen nur die Fehlerstufe und den numerischen Status melden, niemals Kontodaten, Identifikatoren, Standorte oder Tokens.
