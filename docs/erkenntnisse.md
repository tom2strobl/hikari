# Erkenntnisse aus der Entwicklung

Was beim Bau von Hikari aufgefallen ist: Verhalten von SwiftUI und AppKit unter macOS 27, Sackgassen, Entscheidungen und wie man die App testet. Stand: 30. November 2026, macOS 27.2.1, Xcode 27.2, Swift 6.3.

## Vorgaben für die Arbeit an Hikari

- Nativ vor eigenem Design. Wenn SwiftUI etwas an einer bestimmten Stelle oder in einer bestimmten Größe zeichnet, bleibt es so, auch wenn es kleine Schönheitsfehler hat (Suchfeld rechts in der Symbolleiste, schmales Textfeld im Alert). Eigene Nachbauten nur, wenn das System etwas gar nicht kann.
- Texte ohne Gedankenstriche (– oder —); stattdessen Komma, Punkt oder Doppelpunkt.
- Die App beim Testen nicht in den Vordergrund holen: `Tools/run.sh --background` bzw. `open -g`. Wenn ein Test die volle Bildschirmsteuerung braucht, ans Ende legen und vorher fragen.
- Die Zwischenablage des Nutzers nicht überschreiben. Testdaten in den Papierkorb (`/usr/bin/trash`), nie endgültig löschen. Vor Tests, die echte Daten ändern (z. B. `collections.json`), eine Sicherung im Scratchpad anlegen und danach zurückspielen.
- Commits nach Conventional Commits, Dateien einzeln stagen, nach jeder Änderung auf `origin/main` pushen.

## Projekt und Build

- Die Projektdatei ist handgeschrieben (objectVersion 77, `PBXFileSystemSynchronizedRootGroup`): neue Dateien unter `Hikari/` und `HikariTests/` werden automatisch gebaut, die pbxproj muss man dafür nicht anfassen.
- `SWIFT_DEFAULT_ACTOR_ISOLATION = MainActor`. Modelltypen sind `nonisolated`, Hintergrundarbeit läuft über `@concurrent nonisolated`. Statische Konstanten, die von Hintergrund-Code gelesen werden, brauchen `nonisolated static let` (z. B. `CollectionStore.fileName`), sonst meckert der Compiler über MainActor-Isolation.
- Eigener Info.plist-Teil in `Hikari-Info.plist` (`INFOPLIST_FILE`), wird mit dem generierten zusammengeführt. Dort steht der exportierte Typ `dev.hikari.entry-reference` für Drag and Drop.
- Keine Sandbox, damit der Dropbox-Ordner direkt lesbar ist. Signatur ad hoc (`CODE_SIGN_IDENTITY "-"`).
- Installiert wird mit `Tools/install.sh` nach `/Applications` (Release, ad hoc signiert). Ein selbst gebautes Programm trägt kein Quarantäne-Attribut, Gatekeeper lässt es ohne Rückfrage starten. Jeder Build unter `build/` registriert sich bei LaunchServices; das Skript meldet sie per `lsregister -u` ab, sonst öffnet `open -a Hikari` womöglich eine Debug-Version. Das Dock, zu dem auch der ⌘-Tab-Umschalter gehört, hält Icons in einem eigenen Cache, den weder ein Neustart der App noch `touch` leert; nur `killall Dock` hilft. Das Skript macht das, wenn sich `Assets.car` geändert hat. Außerdem bleiben alte Kopien im Papierkorb unter derselben Bundle-ID bei LaunchServices angemeldet, und das Dock nahm sein Icon von dort. Der Papierkorb lässt sich ohne Festplattenvollzugriff nicht auflisten; die Pfade stehen aber in `lsregister -dump`, und `lsregister -u` mit dem genauen Pfad funktioniert. Jede Installation bekommt dazu eine eigene Build-Nummer (`CURRENT_PROJECT_VERSION`), damit Caches, die nach Bundle und Version gehen, keine Builds verwechseln. Die App mit AppleScript (`quit`) beenden statt mit `pkill`, damit noch nicht gespeicherte Collection-Notizen geschrieben werden.
- Das App-Symbol ist ein Icon-Composer-Dokument (`Hikari/AppIcon.icon`: `icon.json` plus SVG-Ebenen in `Assets/`), keine `appiconset` mehr. Xcode kompiliert es über den Namen `AppIcon` (`ASSETCATALOG_COMPILER_APPICON_NAME`), daneben darf keine gleichnamige `appiconset` liegen. `Tools/make-icon.swift` schreibt das Dokument; die Schlüssel (`fill` mit `linear-gradient` und `orientation`, `groups` mit `layers`, `image-name`, `glass`, `shadow` mit `kind` `layer-color` oder `neutral`, `translucency`, `specular`) stammen aus den Zeichenketten von Icon Composer. Gruppen und Ebenen stehen von vorn nach hinten. Was gut aussieht: ein heller, kräftiger Verlauf als Hintergrund, ein großes, stark vereinfachtes Objekt aus hellen Glas-Ebenen (`glass` an, `translucency` an), keine schwarzen Teile und keine Konturen, dezente Linien im Hintergrund. Eine satt eingefärbte Laterne mit schwarzen Kappen und Schriftzeichen wirkte dagegen wie Clipart der 90er.
- Vorschau ohne Xcode-Oberfläche: `xcrun actool AppIcon.icon --compile <Resources> --platform macosx --minimum-deployment-target 27.0 --app-icon AppIcon --output-partial-info-plist …` in ein kleines Test-Bundle, dann `NSWorkspace.shared.icon(forFile:)` mit absolutem Pfad rendern. macOS cacht Icons pro Bundle; für jede Vorschau ein neues Bundle anlegen, sonst sieht man das alte Bild. `xcrun ictool` ist nur ein Hilfsprozess von actool, kein Werkzeug für die Kommandozeile. Die Datei muss so heißen wie der Wert von `--app-icon` (`AppIcon.icon`), sonst kompiliert actool stillschweigend nichts; Varianten deshalb in eigene Ordner legen.
- Tests mit Swift Testing: `xcodebuild -project Hikari.xcodeproj -scheme Hikari -derivedDataPath build/DerivedData test`.

## SwiftUI unter macOS 27

### Fokus und Tastatur

- Ein Raster bekommt ohne aktivierte Tastaturnavigation in den Systemeinstellungen nur mit `.focusable(interactions: .edit)` Tastaturfokus.
- `onMoveCommand` kommt in einer ScrollView nicht an; Pfeiltasten laufen über `onKeyPress`.
- Das Raster hat sich beim Tippen den Fokus aus dem Suchfeld geholt. Abhilfe: `.searchFocused` an einen Zustand binden (`browser.isSearchFieldFocused`) und das Raster nur fokussieren, wenn die Suche nicht aktiv ist.

### Suche und Symbolleiste

- `.searchable(placement: .toolbar)` setzt das Feld rechts in die Symbolleiste. `DefaultToolbarItem(kind: .search, placement: .navigation)` hat es nicht nach links verschoben. Entscheidung: rechts lassen.
- `.searchable(suggestedTokens:)` zeigt unter macOS keine Liste. `.searchSuggestions` mit `.searchCompletion(token)` funktioniert.
- Eine Suche in der linken Seitenleiste wurde verworfen, weil die Seitenleiste meist eingeklappt ist.

### Inspector

- `.inspector` an der `NavigationStack` verschwindet beim Push in die Detailansicht. Er gehört an den `NavigationSplitView`.
- `InspectorCommands` beschriftet den Menüpunkt auf Deutsch als „Informationen Show“ (macOS 26 und 27). Deshalb gibt es einen eigenen Menüpunkt mit ⌥⌘I.
- Tabs im Inspector: `Picker` mit `.pickerStyle(.tabs)`, `.labelsHidden()` und `.controlSize(.extraLarge)` zeichnet eine Kapsel mit Liquid-Glass-Auswahl und wird von VoiceOver als Tab-Navigation angesagt. Die Segmente richten sich nach dem Text und ignorieren eine gewünschte Breite; „Informationen“ war zu eng, daher heißt der Tab „Info“. Ein eigener `PillTabPicker` mit gleich breiten Tabs sah gut aus, wurde aber zugunsten des nativen Pickers verworfen.
- Leere Zustände in beiden Tabs nutzen dieselbe kleine `SidebarEmptyState`, nicht die große `ContentUnavailableView`, sonst wirken sie unterschiedlich groß.

### Seitenleiste

- `.sectionActions` setzt den Knopf ganz an den äußeren Rand und zeigt ihn nur beim Überfahren; verschieben lässt er sich nicht. Der „+“-Knopf bei „Collections“ ist deshalb ein eigener Header mit 16 pt Abstand rechts, so steht er genau über den Zählern der Zeilen.
- `Section(isExpanded:)` für die einklappbaren Brands, Zustand in `@AppStorage`.

### Dialoge

- Ein `.alert` mit `TextField` zeichnet das Feld schmaler als die Knöpfe. Das ist das Systemverhalten; ein Sheet als Ersatz wurde wieder entfernt.

### Tabelle

- `Table(of:selection:sortOrder:)` mit `rows: { TableRow(entry).draggable(...) }` und `contextMenu(forSelectionType:primaryAction:)` deckt Auswahl, Doppelklick und Kontextmenü ab.

## Medien

- `ShareLink` blieb in einem Lade-Spinner hängen. Ein `NSSharingServicePicker`, der am Knopf verankert wird, funktioniert.
- Der Videoplayer ist eine eigene `AVPlayerLayer`-Fläche mit SwiftUI-Bedienelementen unter dem Bild, nicht `AVPlayerView`.
- SwiftUI reicht Scroll-Ereignisse aus einem `NSViewRepresentable` nicht an die umgebende ScrollView weiter. Die Videofläche gibt vertikales Scrollen in `scrollWheel(with:)` selbst an `enclosingScrollView` weiter und nutzt nur horizontales zum Spulen.
- Hover-Scrubbing im Raster: Ein Player entsteht nur für die Karte unter der Maus, sonst zeigt sie das zwischengespeicherte Standbild. So bleibt das Raster flüssig.
- Video-Thumbnails waren oft leer: Bei langen GOPs springt `AVAssetImageGenerator` ohne Toleranz zum ersten Keyframe, oft ein schwarzes Intro. Jetzt kleine Toleranz (0,25 s davor, 0,5 s danach) und ein späterer Zeitpunkt (15 % der Länge, höchstens 2,5 s). Nach solchen Änderungen `thumbnailVersion` erhöhen, damit der Platten-Cache neu rendert.
- Ganzseiten-Screenshots kommen in Segmenten und werden ohne Abstand als eine lange Seite gezeigt; Viewport-Kacheln bleiben einzeln.
- Favicons (Rolle `favicon`) bleiben aus Vorschau, Detailansicht, Quick Look und Kopieren heraus; als Vorschaubild zählen nur `contentFiles`.

## Drag and Drop

- Beim Herausziehen von Dateien hängt der Empfänger die Endung selbst an. Wer sie im vorgeschlagenen Namen mitgibt, bekommt „01.mp4.mp4“.
- Einträge werden als `EntryDragItem` gezogen: `CodableRepresentation` mit dem eigenen Typ `dev.hikari.entry-reference` für Collections, dazu `ProxyRepresentation` mit der Datei-URL, damit Finder und andere Apps die Datei bekommen.
- Mehrfach-Drag aus dem Raster: `.draggable(containerItemID:)` an der Karte, `.dragContainer(for:itemID:)` und `.dragContainerSelection(_:)` am Raster. Das alte `.onDrag` ist entfernt.
- Ziel: `.dropDestination(for: EntryDragItem.self) { items, session in … }` an jeder Collection-Zeile.

### Offener macOS-Fehler: Vorschauen beim Mehrfach-Drag verrutschen

Beobachtet mit zwei Karten, oben gegriffen:

- Über dem Raster liegen die Vorschauen als schöner Stapel am Zeiger.
- Sobald sie das Raster verlassen, schrumpfen sie zur linken unteren Ecke hin und landen deutlich unter dem Zeiger. Das passiert über der Seitenleiste, dem Inspector und sogar über dem Finder. Mit einer einzelnen Karte passiert es nicht. Je weiter oben man greift, desto stärker der Versatz.
- Über einer Collection-Zeile mit `.dropPreviewsFormation(.none)` ordnet AppKit sie wieder richtig unter dem Zeiger an.

Ausprobiert, ohne brauchbares Ergebnis:

- `.dragPreviewsFormation(.stack / .pile / .list / .none / .default)` am Raster: kein sichtbarer Unterschied.
- `.dropPreviewsFormation(.stack)` an den Zeilen oder `.default` an der Liste: Versatz bleibt auch über der Zeile.
- `draggingDestinationFeedbackStyle` der Sidebar-`NSOutlineView` (ist `.sourceList`) auf `.none`: kein Unterschied.
- Eine unsichtbare Ablagefläche übers ganze Fenster (`dropDestination` + `dropConfiguration { .forbidden }` + `dropPreviewsFormation(.none)`): Vorschauen bleiben überall im Fenster am Zeiger, aber das Stapeln über dem Raster geht verloren. Wieder zurückgenommen (Commit `5a0ad04`).
- Dieselbe Fläche nur an der Seitenleiste (direkt an der `List` oder in einem Container): greift nicht, die Liste nimmt den Drag selbst an.
- Fensterweite Fläche plus eigene Fläche mit `.stack` am Raster: halbes Stapeln, Versatz über der Seitenleiste wieder da.

Für einen eigenen Vorschau-Inhalt gibt es bei Drag-Containern keine API, nur die Formation. Stand: Verhalten wie in `4eca946`, Versatz während des Ziehens, korrekt über der Ziel-Zeile.

## Performance

Gemessen mit einer synthetischen Bibliothek aus 2.000 Einträgen (Kopien echter `metadata.json`), Release-Build:

- `String.contains` vergleicht Graphem für Graphem und brauchte für die Suche 181 ms pro Tastendruck. Suchtext und Suchwörter sind gleich gefaltet, deshalb liefert eine Byte-Suche (`memmem` auf UTF-8) dieselben Treffer in 7,7 ms.
- Das Dekodieren der `metadata.json` (tolerantes Decoding) kostet zwei Drittel des Kaltstarts. Ordner parallel lesen (`DispatchQueue.concurrentPerform`, Ergebnisse in einem `Mutex`) senkt den Scan von 2,2 s auf 0,9 s.
- `.contextMenu { … }` baut seinen Inhalt sofort beim Rendern der Karte, nicht erst beim Öffnen. Was das Menü berechnet (etwa die ausgewählten Einträge), gehört deshalb in den `body` einer eigenen kleinen View, sonst kostet jede Auswahländerung O(sichtbare Karten × Einträge).
- Hover-Zustand, der sich bei jeder Mausbewegung ändert, gehört in eine eigene kleine View; liegt er in der Karte, wird bei jeder Bewegung die ganze Karte neu ausgewertet.
- Bilder aus dem Speicher-Cache im `init` der View als Anfangszustand setzen, nicht erst im `.task`; sonst zeigt jede Karte beim Zurückscrollen einen Frame lang den Platzhalter.
- Für solche Messungen: Testziel mit `-configuration Release ENABLE_TESTABILITY=YES ENABLE_HARDENED_RUNTIME=NO`, sonst lädt das Test-Bundle nicht. `print` aus Tests landet nicht in der xcodebuild-Ausgabe; Messwerte in eine Datei schreiben.

## Zwischenablage

- „Kopieren“ legt pro Datei ein `NSPasteboardItem` mit `.fileURL` an, das erste zusätzlich mit einer Markdown-Zusammenfassung als Text. Finder und Chat-Apps bekommen Dateien, Textfelder und Agents den Text.
- Für ⌘C über `onCopyCommand` dieselben Inhalte als `NSItemProvider`.
- „Bild kopieren“ legt zusätzlich das dekodierte `NSImage` ab, für Apps, die nur Bitmaps annehmen.
- Datumsangaben in der Zusammenfassung mit lokalem Offset (`Date.ISO8601FormatStyle(timeZone: .current)`).

## Dateien, Dropbox und Live-Updates

- `URL.resolvingSymlinksInPath()` kürzt `/private/tmp` zu `/tmp`, FSEvents meldet aber `/private/...`. Pfade deshalb mit `realpath` vergleichen (`Library.canonicalPath`).
- Ordner ohne `metadata.json` sind „Wird gespeichert“; Dateien, die Dropbox noch nicht geliefert hat, erscheinen als Platzhalter und werden ersetzt, sobald sie da sind.
- `metadata.json` wird tolerant dekodiert: fehlende oder falsch typisierte Felder brechen nichts.
- `collections.json` liegt im Bibliotheksordner, damit Collections über Dropbox auf allen Macs gleich sind. Eine Datei, die sich nicht lesen lässt (z. B. halb synchronisiert), wird nie überschrieben; Änderungen werden dann nicht gespeichert und die Seitenleiste zeigt einen Hinweis. Notizen werden nach 600 ms gespeichert, beim Beenden sofort (`flush()`).

## Import über die Claude CLI

Details in [claude-importer.md](claude-importer.md). Die wichtigsten Stolpersteine:

- `FileHandle.bytes` hat den Ereignisstrom vorzeitig beendet; ein fertiger Import galt als fehlgeschlagen. Jetzt liest ein `readabilityHandler` mit einem Zeilenpuffer, der an `\n` trennt. Fehlt das Abschlussereignis, aber `metadata.json` existiert, gilt der Import als erfolgreich.
- Jeder Lauf schreibt ein Rohprotokoll nach `~/Library/Application Support/Hikari/Import/logs/<sitzung>.jsonl`. Ohne das war der Fehler oben nicht zu finden.
- `ANTHROPIC_API_KEY` und verwandte Variablen entfernen, sonst läuft der Import über die API statt über das Abo. Den PATH einer Login-Shell übernehmen, eine GUI-App hat sonst kein `uv`, `ffmpeg` usw.
- Beim Abbrechen den ganzen Prozessbaum beenden (Claude, uv, Chromium, ffmpeg), nicht nur `claude`.
- Die Freigabeliste braucht `rm` auch mit Pfaden in Anführungszeichen, der Skill schreibt sie so.
- Texteingaben ohne automatische Ersetzung von Strichen und Anführungszeichen, sonst zerbrechen Pfade.
- Abläufe der Anmeldung (unter 7 Tagen) werden als Problem in der Seitenleiste gezeigt, Version und Anmeldung stehen in den Einstellungen.

## Skill `/inspiration`

- `~/.claude/skills/inspiration/scripts/inspo.py` speichert bei Websites das Favicon als `favicon.png` oder `favicon.svg` mit Rolle `favicon`. Für die sechs älteren Website-Einträge wurde es nachträglich ergänzt. Hikari zeigt pro Brand das neueste Favicon auf einer kleinen hellen Kachel, sonst ein Buchstaben-Symbol aus SF Symbols.

## Testen mit Computer Use

- Hintergrund-Werkzeuge (`app_*`) funktionieren für Screenshots und Klicks, ohne die App nach vorne zu holen. Ein Klick auf eine Karte löst dabei ein Accessibility-`AXPress` aus und öffnet den Eintrag, statt ihn nur auszuwählen. Klicks auf den Titeltext gehen als echte Mausereignisse durch.
- Echte Drags starten im Hintergrund nicht. Dafür braucht es die volle Bildschirmsteuerung, die der Nutzer jedes Mal freigibt.
- Mit voller Steuerung: `left_mouse_down`, mehrere kleine `mouse_move`-Schritte und `zoom` mitten im Drag zeigen die Vorschauen. Vor dem Loslassen über eine Stelle ohne Ablageziel fahren, damit nichts in echte Collections fällt. Escape bei gedrückter Maustaste lässt das Werkzeug nicht zu.
- Cmd-Klick über den Modifier-Parameter kam nicht an. Mehrfachauswahl klappt zuverlässig mit Klick und dann ⇧ und Pfeiltaste.
- Ein Swizzle von `NSView.beginDraggingSession(with:event:source:)` fängt SwiftUI-Drags nicht ab; SwiftUI startet sie auf anderem Weg.
- Für Varianten ohne Neubau: Werte vorübergehend aus `UserDefaults` lesen, mit `defaults write dev.hikari.Hikari …` umschalten und die App mit `open -g` neu starten. Danach den Debug-Code wieder entfernen.
- Das Farbmenü in der Symbolleiste ließ sich nicht anklicken, weil die Menüleisten-App Alcove darüber liegt. Klicks am oberen Bildschirmrand meiden.
