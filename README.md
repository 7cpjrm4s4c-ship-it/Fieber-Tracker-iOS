# Fieber Tracker iOS

Native iOS-App (SwiftUI) zur Fieberdaten-Erfassung für Kinder. Ursprünglich als native Umsetzung der Web-App aus dem Repository Fieber-Tracker erstellt; derzeit für die private Installation auf dem eigenen iPhone über Xcode vorgesehen. Ein App-Store-Vertrieb mit Abo-Modell ist als nachgelagerte Phase möglich (Abschnitt unten).

## Funktionen

- Verwaltung beliebig vieler Kinder: anlegen, umbenennen, Emoji wählen, löschen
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
- Alle Daten ausschließlich lokal auf dem Gerät; keine Server-Verbindung, keine Nutzerkonten

## Voraussetzungen

- Mac mit macOS 13 oder neuer
- Xcode 15 oder neuer
- Für die dauerhafte private Nutzung: Apple Developer Program (99 USD pro Jahr). Mit kostenloser Apple-ID ist die Signatur 7 Tage gültig und muss wöchentlich über Xcode erneuert werden.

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

## Privatinstallation auf dem eigenen iPhone

1. Repository klonen, xcodegen ausführen, Projekt in Xcode öffnen.
2. In Xcode unter Einstellungen, Accounts die eigene Apple-ID hinzufügen.
3. Unter Signing & Capabilities das persönliche Team auswählen und die Bundle-ID auf einen individuellen Wert setzen, etwa com.eigeneid.fiebertracker.
4. iPhone per Kabel verbinden und auf dem Gerät unter Einstellungen, Datenschutz und Sicherheit, Entwicklermodus aktivieren (iOS 16 und neuer).
5. In Xcode das iPhone als Zielgerät wählen und ausführen. Die App läuft danach auch ohne Mac, solange die Signatur gültig ist.

Signatur-Varianten: Mit kostenloser Apple-ID gilt die Signatur 7 Tage (wöchentliches Neu-Aufspielen über Xcode, HealthKit möglicherweise eingeschränkt). Mit Apple Developer Program gilt sie 12 Monate; diese Variante wird für die dauerhafte Nutzung empfohlen.

## App-Symbol

Unter FieberTracker/Assets.xcassets/AppIcon.appiconset ein 1024x1024-PNG hinterlegen (1024 pt, keine Transparenz) und im Asset-Katalog zuordnen.

## Nachgelagerte Phase: App-Store-Vertrieb mit Abo-Modell

Für einen späteren Vertrieb im App Store sind ergänzend umzusetzen: StoreKit-2-Service mit automatisiert erneuerndem Abo (monatlich und jährlich), iOS-16-kompatible Paywall mit Wiederherstellen-Kauf, Geschäftsregel kostenlos genau ein Kind, Abo beliebig viele Kinder, Entitlement-Prüfung ausschließlich über Transaction.currentEntitlements. Bestehende Kinder werden bei Ablauf eines Abos nicht gelöscht, sondern nur das Anlegen weiterer blockiert. Die Kinderverwaltung ist so strukturiert, dass diese Ergänzungen ohne Umbau möglich sind.

## Hinweis zur Medikamenten-Dosierung

Die hinterlegten Dosierungsangaben (60/75/125/250 mg Zäpfchen, 2,5/3,75/5/7,5 ml Saft) wurden aus der Web-App unverändert übernommen. Die App gibt keine Dosierungsempfehlung; die Auswahl obliegt der nutzenden Person.
