#!/bin/bash

# ── Konfiguration ──────────────────────────────────────────────────────────
TRIP_ENDPOINT="https://iceportal.de/api1/rs/trip"
# Format vor Dezember 2026, für Züge mit älterer Portal-Software.
LEGACY_TRIP_ENDPOINT="https://iceportal.de/api1/rs/tripInfo/trip"
STATUS_ENDPOINT="https://iceportal.de/api1/rs/status"
PRODUCTS_ENDPOINT="https://iceportal.de/bap/api/products"

DEFAULT_STATION="Kassel-Wilhelmshöhe"
# Without a chosen station, the first of these still ahead is the target, so Hamburg takes over
# once Kassel is passed and vice versa. With neither ahead, DEFAULT_STATION.
AUTO_STATIONS='["Kassel-Wilhelmshöhe", "Hamburg Hbf"]'

# Optionale Konfigurationsdatei: STATION="…", INTERVAL_CFG=…
CONFIG="${XDG_CONFIG_HOME:-$HOME/.config}/spezitrack/config"
[[ -f "$CONFIG" ]] && source "$CONFIG"

MANUAL_STATION="${1:-${STATION:-}}"
ZIEL_BAHNHOF="${MANUAL_STATION:-$DEFAULT_STATION}"
INTERVAL="${ICE_INTERVAL:-${INTERVAL_CFG:-30}}"

MAX_WIDTH="${ICE_MAX_WIDTH:-78}"        # obere Grenze der Box-Breite
MIN_COLS=40                             # darunter: Hinweis statt Layout

# Interaktiv nur, wenn stdout UND stdin ein Terminal sind und nicht per
# ICE_ONCE=1 unterbunden. Sonst: einmalige Ausgabe in Klartext (Pipe-tauglich).
if [[ -t 1 && -t 0 && "${ICE_ONCE:-0}" != "1" ]]; then
  INTERACTIVE=1
else
  INTERACTIVE=0
fi

# ── Farben / Escapes ───────────────────────────────────────────────────────
if [[ "$INTERACTIVE" == "1" ]]; then
  BOLD=$'\e[1m'; DIM=$'\e[2m'; RESET=$'\e[0m'
  RED=$'\e[31m'; GREEN=$'\e[32m'; YELLOW=$'\e[33m'; CYAN=$'\e[36m'
  CLR=$'\e[K'
else
  BOLD=; DIM=; RESET=; RED=; GREEN=; YELLOW=; CYAN=; CLR=
fi

# ── Layout-Zustand (wird bei Resize neu berechnet) ─────────────────────────
BW=60; INNER=56; TERM_COLS=80
TOP=""; MID=""; BOT=""

repeat() { local i s=""; for (( i=0; i<$2; i++ )); do s+="$1"; done; printf '%s' "$s"; }

compute_width() {
  local cols
  cols=$(tput cols 2>/dev/null)
  [[ "$cols" =~ ^[0-9]+$ ]] || cols=80
  TERM_COLS=$cols
  BW=$cols
  (( BW > MAX_WIDTH )) && BW=$MAX_WIDTH
  INNER=$(( BW - 4 ))
  (( INNER < 1 )) && INNER=1
}

build_lines() {
  local mid; mid=$(repeat "─" $(( BW - 2 )))
  TOP="┌${mid}┐"
  MID="├${mid}┤"
  BOT="└${mid}┘"
}

# ── Breiten-/Layout-Helfer ─────────────────────────────────────────────────

# fit "<inhalt>" <breite>: schneidet ANSI-bewusst auf <breite> sichtbare
# Zellen zu (mit … bei Überlänge) und füllt sonst mit Leerzeichen auf.
fit() {
  printf '%s' "$1" | python3 -c '
import sys, unicodedata, re
width = int(sys.argv[1])
s = sys.stdin.read()
ansi = re.compile(r"\x1b\[[0-9;?]*[A-Za-z]")
def cw(c):
    cp = ord(c)
    if cp == 0xFE0F or unicodedata.category(c).startswith("M"): return 0
    if 0x2500 <= cp <= 0x25FF: return 1                 # Box-/Block-/Formelemente
    if unicodedata.east_asian_width(c) in ("W", "F"): return 2
    if 0x2300 <= cp <= 0x2BFF or 0x1F000 <= cp <= 0x1FFFF: return 2
    return 1
toks = []; i = 0; n = len(s)
while i < n:
    m = ansi.match(s, i)
    if m: toks.append(("e", m.group(0))); i = m.end()
    else: toks.append(("c", s[i])); i += 1
total = sum(cw(v) for k, v in toks if k == "c")
out = []; vis = 0
if total <= width:
    out = [v for _, v in toks]; vis = total
else:
    open_color = False
    for k, v in toks:
        if k == "e":
            out.append(v)
            if v.endswith("m"): open_color = v not in ("\x1b[0m", "\x1b[m")
            continue
        w = cw(v)
        if vis + w > width - 1: break
        out.append(v); vis += w
    out.append("…"); vis += 1
    if open_color: out.append("\x1b[0m")
res = "".join(out)
if vis < width: res += " " * (width - vis)
sys.stdout.write(res)
' "$2"
}

# Eine Inhaltszeile in die Box rahmen.
box() { printf '│ %s │%s' "$(fit "$1" "$INNER")" "$CLR"; }

# Balken der Breite <w> mit Füllstand <pct> (0..100).
bar() {
  local pct="$1" w="$2" filled
  filled=$(( pct * w / 100 ))
  (( filled < 0 )) && filled=0
  (( filled > w )) && filled=$w
  printf '%s%s' "$(repeat "█" "$filled")" "$(repeat "░" $(( w - filled )))"
}

# Sparkline aus Ganzzahlen.
spark() {
  local ticks=(▁ ▂ ▃ ▄ ▅ ▆ ▇ █) out="" v max=1 idx
  for v in "$@"; do (( v > max )) && max=$v; done
  for v in "$@"; do idx=$(( v * 7 / max )); out+="${ticks[idx]}"; done
  printf '%s' "$out"
}

# ── sonstige Helfer ────────────────────────────────────────────────────────

fmt_time() {
  local ms="$1"
  [[ "$ms" =~ ^[0-9]+$ ]] || { printf '%s' "--:--"; return; }
  # GNU date (Linux) takes -d @epoch, BSD date (macOS) takes -r epoch.
  date -d "@$((ms / 1000))" +"%H:%M" 2>/dev/null || date -r $((ms / 1000)) +"%H:%M"
}

# Converts the current trip format (/api1/rs/trip: flat stops, one event per stop, ISO times,
# position as an index) into the legacy shape the rest of the script reads. Legacy input passes through.
TRIP_TO_LEGACY='
def ms: if type == "string" then (sub("\\.[0-9]+"; "") | fromdateiso8601 * 1000) else null end;
def delay($planned; $actual):
  if $planned and $actual then ((($actual - $planned) / 60000) | round)
    | if . > 0 then "+\(.)" else "\(.)" end
  else "" end;
if (.stops | type) == "array" then
  .stops as $s
  | (if (.actualNextStop | type) == "number" and .actualNextStop < ($s | length) then .actualNextStop else null end) as $n
  | { trip: {
      vzn: (.vzn // ((.displayValue // "") | sub("^[A-Za-z]+ "; ""))),
      tripDate: (($s[0].scheduledTime // "")[0:10]),
      stopInfo: {
        finalStationName: $s[-1].stationName,
        actualNext: (if $n == null then null else $s[$n].stationEvaNumber end),
        actualLast: (if $n == null or $n == 0 then null else $s[$n - 1].stationEvaNumber end)
      },
      stops: [ $s[]
        | (.scheduledTime | ms) as $p
        | ((.actualTime | ms) // $p) as $a
        | { station: { name: .stationName, evaNr: .stationEvaNumber },
            timetable: (if .eventType == "DEPARTURE"
              then { scheduledDepartureTime: $p, actualDepartureTime: $a, departureDelay: delay($p; $a) }
              else { scheduledArrivalTime: $p, actualArrivalTime: $a, arrivalDelay: delay($p; $a) } end),
            delayReasons: ((if .cancelled then [{ text: "Halt entfällt" }] else [] end)
              + [ .notifications[]? | { text } ]) } ]
    } }
else . end'

fmt_delay() {
  local d="$1" n
  [[ -z "$d" ]] && return
  n=${d//[!0-9-]/}
  if [[ "$n" =~ ^-?[0-9]+$ ]] && (( n > 0 )); then
    printf ' %s(+%s)%s' "$RED" "$n" "$RESET"
  elif [[ "$n" =~ ^-?[0-9]+$ ]] && (( n < 0 )); then
    printf ' %s(%s)%s' "$GREEN" "$n" "$RESET"
  fi
}

notify() {
  [[ "$INTERACTIVE" == "1" ]] || return
  command -v osascript >/dev/null 2>&1 || return
  osascript -e "display notification \"$2\" with title \"$1\"" >/dev/null 2>&1
}

# ── Datenbeschaffung ───────────────────────────────────────────────────────
SPEED_HIST=()
PREV_SPEZI=""
FAV_NOTIFIED=0

fetch_data() {
  local trip status products nextStop fav_stop nextEva lastEva arrEpoch depEpoch now mins
  trip=$(curl -s --max-time 5 "$TRIP_ENDPOINT")
  # The new endpoint answers 404 as JSON on trains with older portal software.
  if [[ "$(jq -r '.stops | type' <<<"$trip" 2>/dev/null)" != "array" ]]; then
    trip=$(curl -s --max-time 5 "$LEGACY_TRIP_ENDPOINT")
  fi
  trip=$(jq -c "$TRIP_TO_LEGACY" <<<"$trip" 2>/dev/null)
  train=$(jq -r '.trip.vzn // empty' <<<"$trip" 2>/dev/null)

  if [[ -z "$train" ]]; then
    CONNECTED=0
    return
  fi
  CONNECTED=1

  status=$(curl -s --max-time 5 "$STATUS_ENDPOINT")
  products=$(curl -s --max-time 5 "$PRODUCTS_ENDPOINT")

  date=$(jq -r '.trip.tripDate' <<<"$trip")
  final=$(jq -r '.trip.stopInfo.finalStationName' <<<"$trip")
  nextEva=$(jq -r '.trip.stopInfo.actualNext' <<<"$trip")
  lastEva=$(jq -r '.trip.stopInfo.actualLast' <<<"$trip")
  speed=$(jq '.speed // 0' <<<"$status" | awk '{printf("%.0f", $1)}')

  nextStop=$(jq -r --arg eva "$nextEva" '.trip.stops[] | select(.station.evaNr == $eva)' <<<"$trip")
  nextName=$(jq -r '.station.name' <<<"$nextStop")
  arrEpoch=$(jq -r '.timetable.actualArrivalTime' <<<"$nextStop")
  depEpoch=$(jq -r '.timetable.actualDepartureTime' <<<"$nextStop")
  arrDelay=$(jq -r '.timetable.arrivalDelay // ""' <<<"$nextStop")
  depDelay=$(jq -r '.timetable.departureDelay // ""' <<<"$nextStop")
  delayReason=$(jq -r '.delayReasons[0].text // ""' <<<"$nextStop")
  ARR_EPOCH="$arrEpoch"

  arrTime=$(fmt_time "$arrEpoch")
  depTime=$(fmt_time "$depEpoch")
  lastStopName=$(jq -r --arg eva "$lastEva" '.trip.stops[] | select(.station.evaNr == $eva) | .station.name' <<<"$trip")
  # The current format has no departure time for intermediate stops: the arrival is close enough for the bar.
  LAST_DEP_EPOCH=$(jq -r --arg eva "$lastEva" '.trip.stops[] | select(.station.evaNr == $eva) | .timetable.actualDepartureTime // .timetable.actualArrivalTime // empty' <<<"$trip")

  if [[ "$arrEpoch" =~ ^[0-9]+$ && "$depEpoch" =~ ^[0-9]+$ ]]; then
    standMin=$(( (depEpoch - arrEpoch) / 60000 ))
  else
    standMin="?"
  fi

  if [[ -z "$MANUAL_STATION" ]]; then
    # First of AUTO_STATIONS at or after the next stop, ignoring the origin.
    ZIEL_BAHNHOF=$(jq -r --arg eva "$nextEva" --argjson auto "$AUTO_STATIONS" '
      .trip.stops as $s
      | ([$s[].station.evaNr] | index($eva)) as $n
      | if $n == null then empty
        else [ $s[([$n, 1] | max):][] | .station.name | select(. as $x | any($auto[]; . == $x)) ] | first // empty
        end' <<<"$trip" 2>/dev/null)
    [[ -n "$ZIEL_BAHNHOF" ]] || ZIEL_BAHNHOF="$DEFAULT_STATION"
  fi
  fav_stop=$(jq -r --arg name "$ZIEL_BAHNHOF" '.trip.stops[] | select(.station.name == $name)' <<<"$trip")
  if [[ -n "$fav_stop" ]]; then
    FAV_ARR_MS=$(jq -r '.timetable.actualArrivalTime // empty' <<<"$fav_stop")
    fav_time=$(fmt_time "$FAV_ARR_MS")
    fav_delay=$(jq -r '.timetable.arrivalDelay // ""' <<<"$fav_stop")
  else
    FAV_ARR_MS=""; fav_time=""; fav_delay=""
  fi

  # Current catalogue: status.available; older one: available at the top level.
  spezi_status=$(jq -r '.[] | select(.ecmId == 13294226) | if (.status | type) == "object" then .status.available else .available end' <<<"$products" 2>/dev/null)
  bahn_expert_url="https://bahn.expert/details/${train// /%20}/"

  # Geschwindigkeitsverlauf (begrenzt).
  [[ "$speed" =~ ^[0-9]+$ ]] && SPEED_HIST+=( "$speed" )
  (( ${#SPEED_HIST[@]} > 240 )) && SPEED_HIST=( "${SPEED_HIST[@]: -240}" )

  # Benachrichtigungen (nur interaktiv, flankengesteuert).
  if [[ "$spezi_status" == "true" && "$PREV_SPEZI" != "true" ]]; then
    notify "SpeziTrack 🥤" "Krombacher Spezi ist jetzt verfügbar!"
  fi
  PREV_SPEZI="$spezi_status"
  if [[ "$FAV_ARR_MS" =~ ^[0-9]+$ ]]; then
    now=$(( $(date +%s) * 1000 ))
    mins=$(( (FAV_ARR_MS - now) / 60000 ))
    if (( mins >= 0 && mins <= 5 )) && [[ "$FAV_NOTIFIED" != "1" ]]; then
      notify "SpeziTrack 🚆" "In ${mins} min: ${ZIEL_BAHNHOF}"
      FAV_NOTIFIED=1
    fi
    (( mins > 5 )) && FAV_NOTIFIED=0
  fi
}

# ── Ausgabe aufbauen (in $BODY) ────────────────────────────────────────────
build_body() {
  local out="" now pct barw n keep start recent

  if (( TERM_COLS < MIN_COLS )); then
    BODY="$CLR"$'\n'"  ${YELLOW}⚠ Terminal zu schmal${RESET} (min. ${MIN_COLS} Spalten).$CLR"$'\n'
    return
  fi

  if [[ "$CONNECTED" != "1" ]]; then
    out+="$CLR"$'\n'
    out+="$TOP$CLR"$'\n'
    out+="$(box "${YELLOW}🚫 Nicht mit WIFIonICE verbunden${RESET}")"$'\n'
    out+="$(box "${DIM}Warte auf Verbindung …${RESET}")"$'\n'
    out+="$BOT$CLR"$'\n'
    BODY="$out"
    return
  fi

  out+="$CLR"$'\n'
  out+="$TOP$CLR"$'\n'
  out+="$(box "${CYAN}${BOLD}🚆 ICE $train${RESET}  –  $date")"$'\n'
  out+="$MID$CLR"$'\n'
  out+="$(box "📍 Letzter Halt      : $lastStopName")"$'\n'
  out+="$(box "⏭️  Nächster Halt     : ${BOLD}$nextName${RESET}")"$'\n'

  # Streckenfortschritt zwischen letztem und nächstem Halt.
  if [[ "$LAST_DEP_EPOCH" =~ ^[0-9]+$ && "$ARR_EPOCH" =~ ^[0-9]+$ ]] && (( ARR_EPOCH > LAST_DEP_EPOCH )); then
    now=$(( $(date +%s) * 1000 ))
    pct=$(( (now - LAST_DEP_EPOCH) * 100 / (ARR_EPOCH - LAST_DEP_EPOCH) ))
    (( pct < 0 )) && pct=0; (( pct > 100 )) && pct=100
    barw=$(( INNER - 6 )); (( barw < 1 )) && barw=1
    out+="$(box "$(bar "$pct" "$barw") ${pct}%")"$'\n'
  fi

  out+="$(box "🕓 Ankunft (soll/ist): $arrTime$(fmt_delay "$arrDelay")")"$'\n'
  # The current portal format only gives the arrival at intermediate stops.
  if [[ "$depEpoch" =~ ^[0-9]+$ ]]; then
    out+="$(box "🕒 Abfahrt (soll/ist): $depTime$(fmt_delay "$depDelay")")"$'\n'
  fi
  [[ "$standMin" != "?" ]] && out+="$(box "🚬 Aufenthalt        : ${standMin} min")"$'\n'
  out+="$(box "🏁 Endstation        : $final")"$'\n'
  out+="$(box "💨 Geschwindigkeit   : ${CYAN}$speed km/h${RESET}")"$'\n'

  # Geschwindigkeits-Sparkline (nur wenn Historie vorhanden).
  n=${#SPEED_HIST[@]}
  if (( n > 1 )); then
    keep=$(( INNER - 24 )); (( keep < 1 )) && keep=1
    start=0; (( n > keep )) && start=$(( n - keep ))
    recent=( "${SPEED_HIST[@]:start}" )
    out+="$(box "📈 Verlauf           : ${CYAN}$(spark "${recent[@]}")${RESET}")"$'\n'
  fi

  [[ -n "$delayReason" ]] && out+="$(box "🔴 Grund Verspätung  : ${RED}$delayReason${RESET}")"$'\n'
  out+="$MID$CLR"$'\n'
  out+="$(box "🔗 Bahn Expert: $bahn_expert_url")"$'\n'
  out+="$MID$CLR"$'\n'
  if [[ -n "$fav_time" ]]; then
    out+="$(box "📌 $ZIEL_BAHNHOF: Ankunft $fav_time$(fmt_delay "$fav_delay")")"$'\n'
  fi
  if [[ "$spezi_status" == "true" ]]; then
    out+="$(box "${GREEN}🥤 Krombacher Spezi ist VERFÜGBAR!${RESET}")"$'\n'
  else
    out+="$(box "${RED}❌ Krombacher Spezi leider nicht verfügbar.${RESET}")"$'\n'
  fi
  out+="$BOT$CLR"$'\n'

  BODY="$out"
}

footer() {
  printf '%s  ⟳ %s · nächste in %2ds · [r] jetzt · [q] beenden%s' \
    "$DIM" "$LAST_UPDATE" "$1" "$RESET"
}

render() {
  printf '\e[H%s%s\n\e[J' "$BODY" "$(fit "$(footer "$1")" "$TERM_COLS")"
}

# ── Hauptprogramm ──────────────────────────────────────────────────────────
compute_width
build_lines

if [[ "$INTERACTIVE" != "1" ]]; then
  fetch_data
  build_body
  printf '%s\n' "$BODY"
  exit 0
fi

printf '\e[?1049h\e[?25l'
trap 'exit 130' INT
trap 'exit 143' TERM
trap 'printf "\e[?25h\e[?1049l"' EXIT
trap 'RESIZED=1' WINCH
RESIZED=0

while :; do
  fetch_data
  compute_width; build_lines; build_body
  LAST_UPDATE=$(date +%H:%M:%S)
  remaining=$INTERVAL
  while (( remaining > 0 )); do
    if [[ "$RESIZED" == "1" ]]; then
      RESIZED=0; compute_width; build_lines; build_body
    fi
    render "$remaining"
    if IFS= read -rsn1 -t 1 key; then
      case "$key" in
        q|Q) exit 0 ;;
        r|R) break ;;
      esac
    fi
    (( remaining-- ))
  done
done
