# Hikari

Native macOS-App (SwiftUI, macOS 26) zum Durchsuchen und Anschauen der Inspirationssammlung in `~/Dropbox/Inspiration`, die der Claude-Code-Skill `/inspiration` anlegt.

## Funktionen

- Lädt jeden Unterordner `JJJJ-MM-TT_HH-MM-SS` (optional mit `_2` usw.) als Eintrag und liest dessen `metadata.json` tolerant: fehlende oder unerwartete Felder brechen nichts.
- Raster mit Vorschaubild (erstes Bild, Screenshot oder Video-Frame, Farbpalette, Plattform, Dauer) oder sortierbare Liste.
- Volltextsuche über Titel, Kurz- und Langbeschreibung, Tags, Autor, Marke, Post-Text, Thread-Teile, Notizen und Quell-URL; unabhängig von Groß- und Kleinschreibung, Akzenten und ß/ss.
- Filter: Art und Plattform und Marke in der Seitenleiste, Tags und Farben als Such-Tokens (Vorschläge beim Tippen, Tag-Popover mit Zählern, Farbmenü).
- Detailansicht: Bilder in voller Auflösung, Videos und Screencasts im Systemplayer (Vollbild, Bild-in-Bild), lange Screenshots und Viewport-Kacheln untereinander scrollbar, Thread-Teile mit Text und Links.
- Inspektor: Beschreibung, Quelle und Autor mit Links, Farbpalette mit Anteilen (Klick kopiert den Hex-Wert), Tags (Klick filtert), Website-Infos mit Webfonts, Dateiliste, Notizen und Warnungen.
- Live-Aktualisierung per FSEvents: neue, geänderte und gelöschte Einträge erscheinen sofort. Ordner ohne `metadata.json` zeigt Hikari als „Wird gespeichert“, Dateien, die Dropbox noch nicht geliefert hat, als Platzhalter.
- Quick Look (Leertaste oder ⌘Y), Dark Mode, VoiceOver-Beschriftungen.

## Tastatur

| Kürzel | Aktion |
| --- | --- |
| Pfeiltasten, ⇧ Pfeiltasten | Auswahl im Raster bewegen oder erweitern |
| Return, Doppelklick, ⌘O | Eintrag öffnen |
| Escape, ⌘[ | Zurück zur Übersicht |
| ⌥⌘← / ⌥⌘→ | Vorheriger oder nächster Eintrag |
| Leertaste, ⌘Y | Quick Look |
| ⌘F | Suchen |
| ⌥⌘⌫ | Filter zurücksetzen |
| ⌘1 / ⌘2 | Raster oder Liste |
| ⌘+ / ⌘- | Vorschaubilder größer oder kleiner |
| ⌥⌘I | Informationen ein- oder ausblenden |
| ⇧⌘O | Quelle im Browser öffnen |
| ⇧⌘R | Im Finder zeigen |
| ⌘C, ⇧⌘C | Link kopieren |
| ⌘R | Neu laden |

## Bauen und starten

Voraussetzung: Xcode 26.

```bash
Tools/run.sh
```

Das Skript baut die Debug-Version mit `xcodebuild` nach `build/DerivedData` und startet sie neu. Tests:

```bash
xcodebuild -project Hikari.xcodeproj -scheme Hikari -derivedDataPath build/DerivedData test
```

Den Bibliotheksordner ändert man in den Einstellungen (⌘,). Das App-Symbol erzeugt `swift Tools/make-icon.swift Hikari/Assets.xcassets/AppIcon.appiconset`.

## Aufbau

- `Hikari/Model`: `InspirationMetadata` (tolerantes Decoding), `InspirationEntry`, `LibraryScanner` (liest Ordner abseits des Main Actors), `Library` (beobachtbarer Zustand plus FSEvents), `EntryQuery` (Suche, Filter, Sortierung), `BrowserModel` (Fensterzustand).
- `Hikari/Services`: `FolderWatcher` (FSEvents), `ImageRendering` (Thumbnails mit Platten-Cache in `~/Library/Caches/dev.hikari.Hikari`, Vollbild-Decoding).
- `Hikari/Views`: Seitenleiste, Raster, Tabelle, Detail, Inspektor, Einstellungen.

Die App läuft ohne Sandbox, damit sie den Dropbox-Ordner direkt lesen kann.
