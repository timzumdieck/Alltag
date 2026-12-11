# Alltag

Persönliche iPhone-App (SwiftUI, iOS 17+) für Training, Kalender, To-Dos und Essen (Rezepte mit Nährwerten).
Alle Daten bleiben lokal auf dem iPhone.

- Bei jedem Push auf `main` baut GitHub Actions eine unsignierte `Alltag.ipa`.
- Download: Release **„neueste“** (rechts auf der Repository-Seite) oder unter *Actions → Lauf → Artifacts*.
- Pushes auf andere Branches bauen eine Vorabversion **„test“** – „neueste“ bleibt davon unberührt.
- Vor dem Bauen laufen Logik-Tests (`Tests/LogicTests`) für Rezept-Import und Nährwerte.
- Installation und 7-Tage-Refresh über AltStore.

Projektstruktur:

```
project.yml                 XcodeGen-Konfiguration (erzeugt das Xcode-Projekt)
Config/Info.plist           App-Einstellungen
.github/workflows/build.yml Build auf macOS-Runner
Alltag/                     Swift-Quellcode und Assets
Tests/LogicTests/           Logik-Tests, laufen ohne Simulator
```

Rezepte werden als JSON im Format `alltag-rezept-1` importiert (Essen → + → Rezepte importieren).

Wichtig: Die Bundle-ID `de.privat.alltag` in `project.yml` nie ändern.
