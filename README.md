# Fieber Tracker iOS

Native iOS-App (SwiftUI) zur Fieberdaten-Erfassung für Kinder. Diese App ist die native Umsetzung der Web-App aus dem Repository Fieber-Tracker und für die Veröffentlichung im Apple App Store vorgesehen.

## Funktionen

- Verwaltung von drei Kindern (Leni, Rosa, Ben) mit Umschaltung im Kopf der App
- Temperaturerfassung mit automatischer Klassifizierung: kein Fieber (unter 37,5 °C), erhöhte Temperatur (37,5 bis unter 38,5 °C), Fieber (ab 38,5 °C)
- Fiebermittel: Zäpfchen und Saft mit Menge und Wirkstoff (Paracetamol, Ibuprofen)
- Einstellbare Wirkzeit für Zäpfchen (6, 7 oder 8 Stunden); Saft fest 8 Stunden
- Wirkzeit-Banner mit Live-Countdown und Fortschrittsbalken
- Lokale Benachrichtigung, wenn die Wirkzeit abläuft
- Verlauf mit Zeitraumfilter (gesamt, 24 Stunden, 48 Stunden, 7 Tage, 30 Tage)
- Statistik: Anzahl Messungen, Höchstwert, Durchschnitt
- Temperaturdiagramm (Swift Charts) mit Fieber-Referenzlinie bei 38,5 °C
- Einträge bearbeiten und löschen, Verlauf eines Kindes leeren
- PDF-Export des Verlaufs über die iOS-Teilen-Funktion
- Optionaler Export der Temperaturen nach HealthKit (nur Schreiben, kein Lesen)

## Voraussetzungen

- Mac mit macOS 13 oder neuer
- Xcode 15 oder neuer
- Apple Developer Program Konto für App-Store-Tests und Einreichung (99 USD pro Jahr)

## Projekt öffnen

### Weg A: mit XcodeGen (empfohlen)

    brew install xcodegen
    cd Fieber-Tracker-iOS
    xcodegen
    open FieberTracker.xcodeproj

XcodeGen erzeugt die Projektdatei FieberTracker.xcodeproj aus der Datei project.yml. Anschließend in Xcode unter "Signing & Capabilities" ein Entwicklungsteam auswählen und auf einem Gerät oder Simulator ausführen.

### Weg B: ohne XcodeGen

1. In Xcode: File, New, Project, iOS, App. Produktnamen FieberTracker festlegen, Interface SwiftUI, Sprache Swift, Minimum-Deployment iOS 16.0.
2. Die automatisch erzeugten Dateien ContentView.swift und FieberTrackerApp.swift im Projektnavigator durch die Dateien aus dem Ordner FieberTracker dieses Repositorys ersetzen (Drag-and-Drop, Option "Copy items if needed").
3. In den Target-Einstellungen unter Info die Berechtigungstexte aus project.yml übernehmen (HealthKit-Beschreibungen).

## Wichtige Hinweise für die App-Store-Einreichung

1. App-Symbol: Unter FieberTracker/Assets.xcassets/AppIcon.appiconset ein 1024x1024-PNG hinterlegen (1024 pt, keine Transparenz) und im Asset-Katalog zuordnen.
2. Berechtigungen: Die App fragt nach Benachrichtigungs- und HealthKit-Berechtigung. Die zugehörigen Beschreibungstexte (Usage Descriptions) sind in project.yml bzw. Info.plist hinterlegt und müssen bei Änderungen angepasst werden.
3. Datenschutz: Alle Daten werden ausschließlich lokal auf dem Gerät gespeichert. Für die Einreichung sind in App Store Connect die Datenschutzangaben ("App Privacy") entsprechend als "keine Datenbindung an Ihre Person" anzugeben.
4. HealthKit: Da die App HealthKit nutzt, verlangt Apple eine öffentlich erreichbare Datenschutzerklärung und die Kennzeichnung der Gesundheitsschreibberechtigung in App Store Connect.
5. Altersfreigabe: Die App sammelt keinerlei Daten und richtet sich an Eltern; die Altersfreigabe 4+ ist plausibel.
6. Verschlüsselung: Die App verwendet keine Verschlüsselung jenseits der Standard-Verschlüsselung von iOS. In project.yml ist ITSAppUsesNonExemptEncryption auf false gesetzt.
7. TestFlight: Vor der Veröffentlichung mindestens eine TestFlight-Phase mit Geräten der Familie durchführen, insbesondere Benachrichtigungen im Hintergrund und den HealthKit-Export prüfen.

## Hinweis zur Medikamenten-Dosierung

Die hinterlegten Dosierungsangaben (60/75/125/250 mg Zäpfchen, 2,5/3,75/5/7,5 ml Saft) wurden aus der Web-App unverändert übernommen. Die App gibt keine Dosierungsempfehlung; die Auswahl obliegt der Elternperson. Für den App-Store-Text sollte klargestellt werden, dass die App kein Medizinprodukt ist und keine Dosierungsempfehlungen gibt.
