# Hikari

Native macOS-App (SwiftUI, macOS 27) zum Durchsuchen und Anschauen der Inspirationssammlung in `~/Dropbox/Inspiration`, die der Claude-Code-Skill `/inspiration` anlegt.

## Funktionen

- Lädt jeden Unterordner `JJJJ-MM-TT_HH-MM-SS` (optional mit `_2` usw.) als Eintrag und liest dessen `metadata.json` tolerant: fehlende oder unerwartete Felder brechen nichts.
- Raster mit Vorschaubild (erstes Bild, Screenshot oder Video-Frame, Farbpalette, Plattform, Dauer) oder sortierbare Liste. Bei Videos und beim Screencast von Websites scrubbt die Mausposition beim Überfahren durch das Video; erst dann entsteht ein Player, sonst zeigt die Karte das zwischengespeicherte Standbild.
- Volltextsuche über Titel, Kurz- und Langbeschreibung, Tags, Autor, Brand, Post-Text, Thread-Teile, Notizen und Quell-URL; unabhängig von Groß- und Kleinschreibung, Akzenten und ß/ss.
- Suche rechts in der Symbolleiste. Filter: Art, Plattform und Brand in der Seitenleiste (Brands mit dem Favicon ihrer Website, das der Skill als `favicon.png` oder `favicon.svg` mit Rolle `favicon` speichert), Tags und Farben als Such-Tokens (Vorschläge beim Tippen, Tag-Popover mit Zählern, Farbmenü).
- Detailansicht: Bilder in voller Auflösung, Videos und Screencasts mit Bedienleiste unter dem Bild (Klick auf das Video startet und stoppt, horizontales Wischen spult, vertikales scrollt die Seite, Doppelklick öffnet Quick Look), Ganzseiten-Segmente nahtlos zu einer langen Seite zusammengesetzt, Viewport-Kacheln einzeln untereinander, Thread-Teile mit Text und Links.
- Bilder und Videos lassen sich aus Raster, Detailansicht und Dateiliste in andere Apps ziehen; exportiert wird die Originaldatei.
- Collections: eigene Sammlungen aus Verweisen auf Einträge, nichts wird kopiert. Gespeichert in `collections.json` im Bibliotheksordner (Name, Notizen, Liste der Eintragsordner), Änderungen von anderen Macs über Dropbox kommen live an; eine unlesbare Datei wird nie überschrieben. Anlegen über das „+“ neben „Collections“ in der Seitenleiste oder Ablage → Neue Collection (⇧⌘N, nimmt die Auswahl gleich mit). Einträge kommen per Ziehen auf die Collection (auch mehrere ausgewählte) oder per Rechtsklick → „Zu Collection hinzufügen“ hinein; in einer Collection entfernt „Aus … entfernen“ sie wieder. Umbenennen und Löschen per Rechtsklick auf die Collection; beim Löschen bleiben die Einträge in der Bibliothek. In einer Collection zeigt die Info-Seitenleiste oben ein Notizfeld zur Collection.
- Kontextmenüs auf Einträgen, Medien, Dateien, Tags, Farben und Links. „Kopieren“ (auch ⌘C) legt die Mediendateien und eine Markdown-Zusammenfassung mit Quelle, Beschreibung, Tags, Farben und absoluten Pfaden in die Zwischenablage: Finder und Chat-Apps bekommen die Dateien, Textfelder und Agents den Text. Bei Bildern gibt es zusätzlich „Bild kopieren“ für Apps, die nur Bitmaps annehmen.
- Inspektor: Beschreibung, Quelle und Autor mit Links, Farbpalette mit Anteilen (Klick kopiert den Hex-Wert), Tags (Klick filtert), Website-Infos mit Webfonts, Dateiliste, Notizen und Warnungen.
- Live-Aktualisierung per FSEvents: neue, geänderte und gelöschte Einträge erscheinen sofort. Ordner ohne `metadata.json` zeigt Hikari als „Wird gespeichert“, Dateien, die Dropbox noch nicht geliefert hat, als Platzhalter.
- Quick Look (Leertaste oder ⌘Y), Dark Mode, VoiceOver-Beschriftungen.
- Import in der rechten Seitenleiste (Umschalter „Info“ / „Import“, ⌘N oder Plus-Knopf): Ablage anklicken und ⌘V drücken, mehrere Links in der Zwischenablage werden einzeln importiert; Dateien und Links lassen sich auf die Ablage oder das Fenster ziehen, `open -a Hikari <link>` geht auch. Jeder Import läuft über `claude -p "/inspiration …"` mit deinem Claude-Abo, mit Fortschritt, Protokoll, Abbrechen und erneutem Versuch. Details in [docs/claude-importer.md](docs/claude-importer.md).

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
| ⌘C | Eintrag kopieren (Dateien und Text) |
| ⇧⌘C | Link kopieren |
| ⌘N | Importieren |
| ⇧⌘N | Neue Collection (mit der aktuellen Auswahl) |
| ⌥⌘N | Neues Fenster |
| ⌘R | Neu laden |

## Installieren

Voraussetzung: Xcode 27 und macOS 27.

```bash
Tools/install.sh
```

Das Skript baut die Release-Version, beendet eine laufende Hikari, legt eine ältere Kopie in `/Applications` in den Papierkorb und installiert die neue dort. Danach startet es sie (`--background` startet sie, ohne sie nach vorne zu holen). Einstellungen, Collections und Thumbnail-Cache bleiben erhalten. Nach Änderungen am Code einfach erneut ausführen. Ein anderer Zielordner geht mit `HIKARI_INSTALL_DIR=~/Applications Tools/install.sh`.

## Entwickeln

```bash
Tools/run.sh
```

Das Skript baut die Debug-Version mit `xcodebuild` nach `build/DerivedData` und startet sie neu. Die Debug-Version meldet sich dabei bei macOS an; `Tools/install.sh` nimmt diese Anmeldung wieder zurück, damit Links und `open -a Hikari` bei der installierten App landen. Tests:

```bash
xcodebuild -project Hikari.xcodeproj -scheme Hikari -derivedDataPath build/DerivedData test
```

Den Bibliotheksordner ändert man in den Einstellungen (⌘,). Das App-Symbol, eine leuchtende japanische Papierlaterne aus mattiertem Glas vor Chōchin-Rot (Hikari heißt Licht), ist ein Icon-Composer-Dokument in `Hikari/AppIcon.icon`; Glas, Lichtreflexe sowie Dunkel- und Tönungsvariante fügt macOS selbst hinzu. Neu erzeugen mit `swift Tools/make-icon.swift Hikari/AppIcon.icon`, ansehen und feinjustieren lässt es sich auch in Icon Composer (liegt in Xcode).

## Aufbau

- `Hikari/Model`: `InspirationMetadata` (tolerantes Decoding), `InspirationEntry`, `LibraryScanner` (liest Ordner abseits des Main Actors), `Library` (beobachtbarer Zustand plus FSEvents), `EntryQuery` (Suche, Filter, Sortierung), `BrowserModel` (Fensterzustand).
- `Hikari/Services`: `FolderWatcher` (FSEvents), `ImageRendering` (Thumbnails mit Platten-Cache in `~/Library/Caches/dev.hikari.Hikari`, Vollbild-Decoding).
- `Hikari/Views`: Seitenleiste, Raster, Tabelle, Detail, Inspektor, Einstellungen.

Die App läuft ohne Sandbox, damit sie den Dropbox-Ordner direkt lesen kann.

Was beim Bau aufgefallen ist (SwiftUI-Eigenheiten, Sackgassen, Testen): [docs/erkenntnisse.md](docs/erkenntnisse.md).

`Tools/run.sh --background` startet die App, ohne sie in den Vordergrund zu holen.


