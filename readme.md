# 🧊 SpeziTrack

**Real-time ICE CLI Dashboard für Menschen mit Vertrauen in `curl`, `jq` – und einem tiefen Bedürfnis nach `Krombacher Spezi`.**

---

## 🚄 Was ist das?

`SpeziTrack` ist ein absurd praktisches Terminal-Tool, das:

- deinen aktuellen **ICE-Zugstatus** live in einer **eigenen TUI** anzeigt  
- den **nächsten Halt** + Ankunfts- & Abfahrtszeiten listet  
- den **Streckenfortschritt** als Balken zwischen den Halten zeigt 📊  
- den **Geschwindigkeitsverlauf** als Sparkline mitschreibt 📈  
- daraus automatisch **Raucherpausen** ableitet 🚬  
- prüft, ob es aktuell **Krombacher Spezi** im Bordbistro gibt 🥤  
- dich per **Desktop-Benachrichtigung** warnt, wenn Spezi verfügbar wird
  oder dein Zielbahnhof näher rückt 🔔

Die Ansicht ist **responsiv** (passt sich der Terminalbreite an, inkl. Resize
zur Laufzeit) und läuft flackerfrei im Alternate-Screen – wie `htop`/`vim`.

Weil was bringt dir 300 km/h, wenn du mit Cola Zero fährst?

---

## 📦 Anforderungen

- `bash`
- `curl`
- `jq` (>= 1.6)
- `python3` (für die zeichenbreiten-genaue Box-Ausrichtung)
- ein Internetzugang über das ICE-WLAN (`WIFIonICE`)
- optional: `osascript` (macOS) für Desktop-Benachrichtigungen

---

## 🛠 Installation

```bash
git clone https://github.com/JanBuegel/SpeziTrack.git
cd spezitrack
chmod +x ice-status.sh
```

---

## ▶️ Usage

Das Script bringt seine eigene Live-Ansicht mit – **kein `watch` nötig**.

### Standard (zeigt Kassel-Wilhelmshöhe):

```bash
./ice-status.sh
```

### Mit Wunschbahnhof (z.B. Fulda):

```bash
./ice-status.sh "Fulda"
```

Im laufenden Betrieb:

| Taste | Aktion                       |
|-------|------------------------------|
| `r`   | sofort neu laden             |
| `q`   | beenden                      |

Weitere Optionen über Umgebungsvariablen:

```bash
ICE_INTERVAL=10  ./ice-status.sh     # Aktualisierung alle 10 s (Standard: 30)
ICE_MAX_WIDTH=60 ./ice-status.sh     # Box-Breite deckeln (Standard: 78)
ICE_ONCE=1       ./ice-status.sh     # nur einmal ausgeben, kein Live-Modus
./ice-status.sh | cat                # in einer Pipe: automatisch Klartext, einmalig
```

### Konfigurationsdatei (optional)

Dauerhafte Voreinstellungen unter `~/.config/spezitrack/config` (wird als Shell-
Datei eingelesen; CLI-Argument und Umgebungsvariablen haben Vorrang):

```bash
STATION="Fulda"        # fester Zielbahnhof; ohne Angabe automatisch (siehe unten)
INTERVAL_CFG=15        # Standard-Aktualisierungsintervall in Sekunden
```

Ohne Argument und ohne `STATION` wählt SpeziTrack den Zielbahnhof selbst: den
ersten aus Kassel-Wilhelmshöhe und Hamburg Hbf, der noch vor dem Zug liegt. Ist
Kassel auf dem Weg nach Hamburg passiert, ist Hamburg Hbf das Ziel, in
Gegenrichtung umgekehrt.

> **Warum kein `watch`?** `watch` berechnet Emoji-/Zeichenbreiten selbst und
> positioniert den Cursor neu – zusammen mit `tmux` und Terminals wie `ghostty`
> verrutschen dadurch die Box-Rahmen. Die eingebaute Schleife zeichnet direkt in
> einen Alternate-Screen (wie `htop`/`vim`), flackerfrei und mit sauberem
> Aufräumen bei `Strg-C`.

---

## 📸 Beispielausgabe

```
┌──────────────────────────────────────────────────────────────┐
│ 🚆 ICE 585  –  2026-07-03                                     │
├──────────────────────────────────────────────────────────────┤
│ 📍 Letzter Halt      : Würzburg Hbf                           │
│ ⏭️  Nächster Halt     : Nürnberg Hbf                          │
│ ████████████████████████████████████░░░░░░░░░░░░░░░░░░░░ 65%   │
│ 🕓 Ankunft (soll/ist): 13:14 (+5)                             │
│ 🕒 Abfahrt (soll/ist): 13:16 (+5)                             │
│ 🚬 Aufenthalt        : 2 min                                  │
│ 🏁 Endstation        : München Hbf                            │
│ 💨 Geschwindigkeit   : 217 km/h                               │
│ 📈 Verlauf           : ▂▃▅▆▇█▇▆▅▃▂▄▆                          │
│ 🔴 Grund Verspätung  : Verspätung eines vorausfahrenden Zuges │
├──────────────────────────────────────────────────────────────┤
│ 🔗 Bahn Expert: https://bahn.expert/details/585/              │
├──────────────────────────────────────────────────────────────┤
│ 📌 Kassel-Wilhelmshöhe: Ankunft 13:36 (+2)                    │
│ 🥤 Krombacher Spezi ist VERFÜGBAR!                            │
└──────────────────────────────────────────────────────────────┘
  ⟳ 13:11:53 · nächste in 27s · [r] jetzt · [q] beenden
```

---

## 📜 Lizenz

MIT.  
Benutzung auf eigene Gefahr – besonders im Raucherbereich.
