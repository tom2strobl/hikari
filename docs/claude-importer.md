# Import über Claude Code mit dem `/inspiration`-Skill

Stand: 27.11.2026, Claude Code 2.1.331 unter `~/.local/bin/claude`. Umgesetzt im Import-Tab der rechten Seitenleiste (⌘N), siehe Abschnitt „Umsetzung“ am Ende; der Rest dieses Dokuments ist die Recherche davor.

## Ergebnis

Machbar. Hikari kann die installierte Claude-Code-CLI im Print-Modus als Kindprozess starten, pro URL oder Datei einen Lauf `claude -p "/inspiration <eingabe>"`. Die CLI nutzt dabei ihren eigenen Login aus dem Schlüsselbund, also das Claude-Abo, kein API-Key. Den Fortschritt liefert sie als JSON-Ereignisstrom, den Hikari live anzeigen kann. Da Hikari ohne Sandbox läuft, darf es Prozesse starten.

## Belege aus der Dokumentation

- **Skills im Print-Modus:** „User-invoked skills and custom commands work. Include /skill-name in the prompt string“ ([headless](https://code.claude.com/docs/en/headless.md)). Persönliche Skills aus `~/.claude/skills` gelten projektübergreifend ([skills](https://code.claude.com/docs/en/skills.md)). Pro Aufruf lädt nur der erste Skill der Zeile, der Rest sind seine Argumente; also ein Lauf pro Eintrag.
- **Kein `--bare`:** Der Modus überspringt Skills und liest den Abo-Login nicht.
- **Anmeldung:** Reihenfolge laut [authentication](https://code.claude.com/docs/en/authentication.md#authentication-precedence): Cloud-Provider-Variablen, `ANTHROPIC_AUTH_TOKEN`, `ANTHROPIC_API_KEY`, `apiKeyHelper`, `CLAUDE_CODE_OAUTH_TOKEN`, dann der Abo-Login. Im Print-Modus gewinnt ein gesetzter API-Key immer. Hikari muss diese Variablen daher aus der Umgebung des Kindprozesses entfernen. `claude auth status --text` zeigt, ob der Login gültig ist. Das Feld `apiKeySource` im ersten Ereignis bestätigt, welche Anmeldung tatsächlich genutzt wird.
- **Richtlinie:** Laut [Legal and compliance](https://code.claude.com/docs/en/legal-and-compliance.md) sollen Produkte für andere, auch mit dem Agent SDK, API-Keys nutzen; Anthropic verhindert aber nicht, dass sich ein Nutzer mit seinem eigenen Abo in der unveränderten CLI anmeldet. Hikari passt dazu, solange es ein persönliches Werkzeug bleibt, die CLI unverändert aufruft und das Token nie selbst ausliest oder speichert. Keine Rechtsberatung.

## Aufruf

```bash
env -u ANTHROPIC_API_KEY -u ANTHROPIC_AUTH_TOKEN -u CLAUDE_CODE_OAUTH_TOKEN \
  ~/.local/bin/claude -p "/inspiration https://example.com" \
  --output-format stream-json --verbose --include-partial-messages \
  --permission-mode dontAsk --permission-prompts none \
  --allowedTools "Bash(uv run *)" "Bash(yt-dlp *)" "Bash(uvx *)" Read Write Edit \
  --add-dir ~/Dropbox/Inspiration \
  --max-turns 40 --session-id <uuid>
```

- `--verbose` und `--include-partial-messages` sind für den Strom nötig.
- `--permission-mode dontAsk` mit Allowlist lehnt alles Ungelistete ab, statt zu hängen. `--permission-prompts none` gibt es ab Version 2.1.259. Die Allowlist muss alles abdecken, was der Skill per Bash aufruft (`uv run`, `uvx gallery-dl`, `yt-dlp`, `ffmpeg`); `--dangerously-skip-permissions` wäre bequemer, erlaubt aber beliebige Befehle.
- `--session-id` beim ersten Lauf, `--resume <uuid>` für Rückfragen („nochmal mit `--viewport-tiles`“).
- Browser-Werkzeuge (eingebauter Browser, Claude in Chrome) stehen im Print-Modus nicht automatisch bereit. Der Skill braucht sie nur für Fallbacks (LinkedIn in voller Auflösung, Login-Wände); diese Fälle meldet der Lauf dann als Warnung, und man erledigt sie wie bisher in einer interaktiven Sitzung.

## Ereignisse für die Oberfläche

Mit `--output-format stream-json` kommt pro Zeile ein JSON-Objekt:

| Typ | Nutzen in Hikari |
| --- | --- |
| `system` / `init` | Sitzung, Modell, geladene Skills, `apiKeySource` prüfen |
| `system` / `api_retry` | Hinweis „Limit erreicht, neuer Versuch in …“ |
| `stream_event` mit `text_delta` | laufender Text von Claude |
| `assistant` mit `tool_use` | Schrittanzeige, etwa „Screencast wird aufgenommen“ |
| `user` mit `tool_result` | Ergebnis eines Schritts |
| `result` | Erfolg oder Fehler (`error_max_turns`, `error_during_execution` …), Dauer, Nutzung, abgelehnte Werkzeuge |

Der neue Ordner taucht dank FSEvents ohnehin sofort als „Wird gespeichert“ auf und wird zum Eintrag, sobald `metadata.json` geschrieben ist. Hikari kann den Job darüber mit dem Eintrag verknüpfen (der Skill nennt den Ordner im Ergebnistext).

## Vorschlag für die Umsetzung

1. **Import-Fenster** (⌘N): Textfeld für eine oder mehrere URLs, Ablagefläche für Dateien, dazu Drag & Drop von Links und Dateien direkt auf das Hauptfenster.
2. **Warteschlange** als eigenes `@Observable`-Modell: ein Job pro Eingabe, nacheinander oder höchstens zwei gleichzeitig, damit die Abo-Limits nicht unnötig belastet werden. Bei `api_retry` mit Rate-Limit pausieren.
3. **Prozess:** `Foundation.Process` mit `/Users/…/.local/bin/claude` (Pfad über `which claude` aus einer Login-Shell ermitteln und in den Einstellungen speichern), bereinigte Umgebung, Arbeitsordner im Cache-Verzeichnis, stdout zeilenweise per `AsyncBytes.lines` lesen und dekodieren.
4. **Anzeige:** Liste der Jobs mit Status, aktuellem Schritt, ausklappbarem Protokoll, Abbrechen (Prozess beenden), „Eintrag öffnen“ nach Erfolg und „Rückfrage stellen“ über `--resume`.
5. **Vorab-Check:** `claude auth status --text` beim Öffnen des Import-Fensters; ist der Login abgelaufen, Hinweis mit Befehl zum Neuanmelden.

## Offene Punkte, vor dem Bau einmal ausprobieren

- Ob der aus einer GUI-App gestartete Prozess den Login aus dem Schlüsselbund ohne Rückfrage liest.
- Die genaue Allowlist-Syntax für alle Bash-Aufrufe des Skills (`Bash(uv run *)` ist dokumentiert, die Doppelpunkt-Form nicht mehr).
- Konkrete Abo-Limits bei mehreren Website-Erfassungen hintereinander (eine Website braucht 2 bis 6 Minuten und viele Bildansichten).
- Alternative Agent SDK: nur für Python und TypeScript, bräuchte einen zusätzlichen Prozess und wird in der Richtlinie ausdrücklich genannt. Der CLI-Aufruf ist der einfachere und unkritischere Weg.

## Umsetzung

- `Hikari/Import/ClaudeCLI.swift`: findet das Programm, baut Argumente und Umgebung (entfernt `ANTHROPIC_API_KEY` und Verwandte, übernimmt den PATH einer Login-Shell), prüft `claude auth status --text`, beendet beim Abbrechen den ganzen Prozessbaum (Claude, uv, Chromium, ffmpeg).
- `Hikari/Import/ImportRunner.swift`: startet `claude -p "/inspiration <eingabe>" --output-format stream-json --verbose --session-id <uuid> --permission-prompts none …` im Arbeitsordner `~/Library/Application Support/Hikari/Import`, Zwischenstände unter `scratch/<sitzung>`, nach Erfolg gelöscht.
- `Hikari/Import/ImportEvent.swift`: übersetzt den Ereignisstrom in Schritte (`task_summary`, Werkzeugaufrufe, Skript-Befehle wie `website` oder `meta`), erkennt den Eintragsordner aus der Ausgabe von `inspo.py new` und aus der Zeile `HIKARI_ENTRY:` im Bericht.
- `Hikari/Import/ImportQueue.swift`: Warteschlange mit Abbrechen, erneutem Versuch, Papierkorb für unvollständige Ordner, Dock-Badge, Abbruch aller Läufe beim Beenden.
- Oberfläche: Import-Tab in der rechten Seitenleiste mit fokussierbarer Ablage (⌘V, mehrere Links werden einzeln importiert, Dateien ablegen), Plus-Knopf, ⌘N, Ziehen aufs Fenster und `open -a Hikari <link>`. Dort erscheinen nur Probleme (Programm oder Skill fehlt, nicht angemeldet, Anmeldung läuft in unter 7 Tagen ab). Version und Anmeldung stehen in Einstellungen → Import, zusammen mit Programmpfad, Modell, Berechtigungen und Anzahl gleichzeitiger Importe.
- Rohprotokoll jedes Laufs unter `~/Library/Application Support/Hikari/Import/logs/<sitzung>.jsonl`, gelöscht beim Entfernen des Imports aus der Liste.
- Fehlt das Abschlussereignis, der Eintragsordner hat aber eine `metadata.json`, gilt der Import als erfolgreich (mit Hinweis im Protokoll).
- Berechtigungen: Standard ist `dontAsk` mit einer Freigabeliste (Skript, uv, uvx, yt-dlp, ffmpeg, Dateien lesen und schreiben, Löschen nur im Bibliotheks- und Arbeitsordner). Abgelehnte Aufrufe stehen im Protokoll; dann Auto-Modus oder „Alles erlauben“ wählen.
- Ein unterbrochener Lauf lässt sich im Terminal mit `claude --resume <sitzung>` fortsetzen (Kontextmenü „Befehl zum Fortsetzen kopieren“).
