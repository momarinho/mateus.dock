#!/usr/bin/env bash
set -euo pipefail

PLUGIN_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SHELL_JSON="${XDG_CONFIG_HOME:-$HOME/.config}/omarchy/shell.json"
NO_PAUSE=0
if [[ "${1:-}" == "--no-pause" ]]; then
  NO_PAUSE=1
fi

TIMESTAMP="$(date +%Y%m%d-%H%M%S)"
OUT_DIR="${XDG_VIDEOS_DIR:-$HOME/Videos}"
FRAMES_DIR="$OUT_DIR/mateus-dock-autotest-$TIMESTAMP-frames"
VIDEO_FILE="$OUT_DIR/mateus-dock-autotest-$TIMESTAMP.mp4"
mkdir -p "$OUT_DIR" "$FRAMES_DIR"

REC_PID=""
ORIG_DOCK_JSON=""
ORIG_BAR_POS="top"
MONITOR=""
MON_GEOM=""

notify() {
  local msg="$1"
  echo "▶ $msg"
  if command -v omarchy-notification-send >/dev/null 2>&1; then
    omarchy-notification-send -g "󰘔" "$msg" >/dev/null 2>&1 || true
  fi
}

set_dock_json() {
  local key="$1"
  local json_val="$2"
  local tmp
  tmp="$(mktemp "${SHELL_JSON}.tmp.XXXXXX")"
  jq --arg k "$key" --argjson v "$json_val" '.dock = ((.dock // {}) + {($k): $v})' "$SHELL_JSON" > "$tmp"
  mv "$tmp" "$SHELL_JSON"
}

restore_dock_json() {
  if [[ -n "$ORIG_DOCK_JSON" ]]; then
    local tmp
    tmp="$(mktemp "${SHELL_JSON}.tmp.XXXXXX")"
    jq --argjson d "$ORIG_DOCK_JSON" '.dock = $d' "$SHELL_JSON" > "$tmp"
    mv "$tmp" "$SHELL_JSON"
  fi
}

capture_frame() {
  local name="$1"
  if command -v grim >/dev/null 2>&1 && [[ -n "$MON_GEOM" ]]; then
    grim -g "$MON_GEOM" "$FRAMES_DIR/$name.png" >/dev/null 2>&1 || true
  fi
}

cleanup() {
  restore_dock_json
  omarchy-shell -q omarchy.dock refresh || true
  if [[ -n "$REC_PID" ]] && kill -0 "$REC_PID" 2>/dev/null; then
    echo ""
    echo "Finalizando gravação..."
    kill -INT "$REC_PID" 2>/dev/null || true
    wait "$REC_PID" 2>/dev/null || true
  fi
  echo ""
  echo "=== Concluído ==="
  echo "Configuração original da dock restaurada."
  [[ -f "$VIDEO_FILE" ]] && echo "Vídeo:  $VIDEO_FILE"
  echo "Frames: $FRAMES_DIR"
}
trap cleanup EXIT INT TERM

if [[ ! -f "$SHELL_JSON" ]]; then
  echo "Erro: $SHELL_JSON não encontrado." >&2
  exit 1
fi

ORIG_DOCK_JSON="$(jq -c '.dock // {}' "$SHELL_JSON")"
ORIG_BAR_POS="$(jq -r '.bar.position // "top"' "$SHELL_JSON")"
MONITOR="$(hyprctl monitors -j | jq -r 'first(.[] | select(.focused == true) | .name) // first(.[].name)')"
MON_GEOM="$(hyprctl monitors -j | jq -r --arg m "$MONITOR" 'first(.[] | select(.name == $m) | "\(.x),\(.y) \((.width / .scale) | floor)x\((.height / .scale) | floor)")')"

echo "=== Auto-teste mateus.dock ==="
echo "Monitor: $MONITOR ($MON_GEOM)"
echo "Bar pos: $ORIG_BAR_POS"
echo "Frames:  $FRAMES_DIR"
echo "Vídeo:   $VIDEO_FILE"

if command -v gpu-screen-recorder >/dev/null 2>&1; then
  gpu-screen-recorder -w "$MONITOR" -f 30 -cursor yes -o "$VIDEO_FILE" >/dev/null 2>&1 &
  REC_PID=$!
  sleep 1
  if ! kill -0 "$REC_PID" 2>/dev/null; then
    echo "Aviso: falha ao iniciar gpu-screen-recorder; seguindo apenas com frames PNG."
    REC_PID=""
  fi
fi

# 1. Unit tests
notify "1/6 Testes unitários (DockModel.js)"
node -e "
const m = require('$PLUGIN_DIR/DockModel.js');
const assert = (c, msg) => { if (!c) throw new Error(msg); };
assert(m.normalizeVisibility('dodge') === 'dodge', 'dodge');
assert(m.normalizeVisibility('dodge-active') === 'dodge-active', 'dodge-active');
assert(m.normalizeAlign('start') === 'start', 'align start');
assert(m.normalizeAlign('end') === 'end', 'align end');
assert(m.normalizeIconSize('large') === 'large', 'icon large');
assert(m.iconPixels('small') === 28 && m.iconPixels('medium') === 36 && m.iconPixels('large') === 44, 'icon px');
assert(m.truncateLabel('Short', 34) === 'Short', 'truncate short');
assert(m.truncateLabel('A very long browser tab title exceeding thirty four characters', 34).endsWith('…'), 'truncate long');
assert(m.cycleIndex(0, 3, 1) === 1 && m.cycleIndex(0, 3, -1) === 2, 'cycleIndex');
assert(m.nextBackground('auto') === 'glassy' && m.nextBackground('glassy') === 'none' && m.nextBackground('none') === 'auto', 'nextBackground');
assert(m.tr('windowPreviews', 'pt-BR') === 'Prévia de janelas', 'i18n pt-BR');
assert(m.tr('windowPreviews', 'en') === 'Window previews', 'i18n en');
console.log('  OK: todos os testes unitários passaram');
"
sleep 0.5
capture_frame "01-initial"

# 2. Background cycle via IPC
notify "2/6 Ciclo de fundo (glassy / none / auto)"
for step in 1 2 3; do
  omarchy-shell omarchy.dock cycleBackground
  sleep 1.0
  bg="$(jq -r '.dock.background // "auto"' "$SHELL_JSON")"
  echo "  Ciclo $step -> $bg"
  capture_frame "02-bg-$step-$bg"
done

# 3. Extend on/off + Icon sizes
notify "3/6 Extend on/off e tamanhos (small / medium / large)"
set_dock_json "position" '"bottom"'
set_dock_json "visibility" '"always"'
set_dock_json "background" '"glassy"'
for ext in true false; do
  set_dock_json "extend" "$ext"
  sleep 0.9
  capture_frame "03-extend-$ext"
done
set_dock_json "extend" "true"
for sz in small medium large; do
  set_dock_json "iconSize" "\"$sz\""
  sleep 0.9
  echo "  iconSize -> $sz"
  capture_frame "03-size-$sz"
done
set_dock_json "iconSize" '"small"'

# 4. Alignment (start / center / end)
notify "4/6 Alinhamento (start / center / end)"
for al in start center end; do
  set_dock_json "align" "\"$al\""
  sleep 0.9
  echo "  align -> $al"
  capture_frame "04-align-$al"
done
set_dock_json "align" '"center"'

# 5. Positions (skip bar edge)
notify "5/6 Posições (bottom / left / right / top)"
for pos in bottom left right top; do
  if [[ "$pos" == "$ORIG_BAR_POS" ]]; then
    echo "  Pulando '$pos' (borda da barra)"
    continue
  fi
  set_dock_json "position" "\"$pos\""
  sleep 1.0
  echo "  position -> $pos"
  capture_frame "05-pos-$pos"
done
restore_dock_json
sleep 0.8

# 6. Refresh & per-monitor layout report
notify "6/6 Layout por monitor + refresh IPC"
omarchy-shell omarchy.dock refresh
hyprctl monitors -j | jq -r '.[] | "\(.name) \(.activeWorkspace.id)"' | while read -r mon ws; do
  echo "  $mon (ws $ws): $(omarchy-hyprland-workspace-layout-current "$ws")"
done
capture_frame "06-restored"

if (( ! NO_PAUSE )); then
  notify "Opcional (8s): passe o mouse no Chrome para gravar o preview KDE e botão direito"
  echo ""
  echo "Aguardando 8s para você gravar manualmente (se quiser): hover no Chrome (preview KDE), scroll e botão direito..."
  sleep 4
  capture_frame "07-manual-hover-1"
  sleep 4
  capture_frame "08-manual-hover-2"
fi

notify "Auto-teste finalizado!"
