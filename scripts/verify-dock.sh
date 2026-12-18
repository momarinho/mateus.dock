#!/usr/bin/env bash
set -euo pipefail

PLUGIN_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
RECORD=1
if [[ "${1:-}" == "--no-record" ]]; then
  RECORD=0
fi

TIMESTAMP="$(date +%Y%m%d-%H%M%S)"
OUT_DIR="${XDG_VIDEOS_DIR:-$HOME/Videos}"
mkdir -p "$OUT_DIR"
VIDEO_FILE="$OUT_DIR/mateus-dock-verify-$TIMESTAMP.mp4"
REC_PID=""
ORIG_BG="$(omarchy-dock background 2>/dev/null || echo "glassy")"

notify() {
  local msg="$1"
  echo "▶ $msg"
  if command -v omarchy-notification-send >/dev/null 2>&1; then
    omarchy-notification-send -g "󰘔" "$msg" >/dev/null 2>&1 || true
  elif command -v notify-send >/dev/null 2>&1; then
    notify-send "mateus.dock verify" "$msg" >/dev/null 2>&1 || true
  fi
}

cleanup() {
  if [[ -n "$REC_PID" ]] && kill -0 "$REC_PID" 2>/dev/null; then
    echo ""
    echo "Finalizando gravação..."
    kill -INT "$REC_PID" 2>/dev/null || true
    wait "$REC_PID" 2>/dev/null || true
    echo "Vídeo salvo em: $VIDEO_FILE"
  fi
  # Restaura o fundo original caso tenha saído no meio
  if [[ -n "$ORIG_BG" ]]; then
    local cur
    cur="$(omarchy-dock background 2>/dev/null || echo "")"
    if [[ "$cur" != "$ORIG_BG" ]]; then
      omarchy-dock background "$ORIG_BG" >/dev/null 2>&1 || true
      echo "Fundo da dock restaurado para: $ORIG_BG"
    fi
  fi
}
trap cleanup EXIT INT TERM

wait_step() {
  local title="$1"
  local instruction="$2"
  echo ""
  echo "────────────────────────────────────────────────────────"
  notify "$title"
  echo "  $instruction"
  read -r -p "  [Enter quando concluir / Ctrl+C para sair] " _
}

echo "=== Verificação do mateus.dock ==="
echo "Plugin: $PLUGIN_DIR"
echo "Fundo inicial: $ORIG_BG"

if (( RECORD )) && command -v gpu-screen-recorder >/dev/null 2>&1; then
  MONITOR="$(hyprctl monitors -j | jq -r 'first(.[] | select(.focused == true) | .name) // first(.[].name)')"
  echo "Iniciando gravação do monitor '$MONITOR' -> $VIDEO_FILE"
  gpu-screen-recorder -w "$MONITOR" -f 30 -cursor yes -o "$VIDEO_FILE" >/dev/null 2>&1 &
  REC_PID=$!
  sleep 1
  if ! kill -0 "$REC_PID" 2>/dev/null; then
    echo "Aviso: não foi possível iniciar gpu-screen-recorder; seguindo sem gravação."
    REC_PID=""
  fi
elif (( RECORD )); then
  echo "Aviso: gpu-screen-recorder não encontrado; seguindo sem gravação."
fi

echo ""
echo "[1/3] Testes unitários do DockModel.js"
node -e "
const m = require('$PLUGIN_DIR/DockModel.js');
const assert = (c, msg) => { if (!c) throw new Error(msg); };
assert(m.normalizeVisibility('dodge-active') === 'dodge-active', 'dodge-active');
assert(m.truncateLabel('Curto', 34) === 'Curto', 'truncate short');
assert(m.truncateLabel('Um titulo muito longo que certamente passa de trinta e quatro caracteres', 34).endsWith('…'), 'truncate long');
assert(m.cycleIndex(0, 3, 1) === 1, 'cycle +1');
assert(m.cycleIndex(0, 3, -1) === 2, 'cycle wrap -1');
assert(m.cycleIndex(2, 3, 1) === 0, 'cycle wrap +1');
assert(m.nextBackground('auto') === 'glassy', 'bg auto->glassy');
assert(m.nextBackground('glassy') === 'none', 'bg glassy->none');
assert(m.nextBackground('none') === 'auto', 'bg none->auto');
assert(m.tr('dodgeActive', 'pt-BR') === 'Desviar da janela ativa', 'i18n pt-BR');
assert(m.tr('dodgeActive', 'en') === 'Dodge active window', 'i18n en');
console.log('  OK: todos os testes passaram');
"

echo ""
echo "[2/3] Testando IPC e ciclo automático de fundo (glassy/none/auto)"
notify "Teste automático: alternando fundo da dock"
omarchy-shell omarchy.dock refresh
for step in 1 2 3; do
  omarchy-shell omarchy.dock cycleBackground
  sleep 1.2
  echo "  Ciclo $step -> $(omarchy-dock background)"
done
omarchy-dock background "$ORIG_BG" >/dev/null
sleep 0.5

echo ""
echo "[3/3] Layouts atuais por monitor"
hyprctl monitors -j | jq -r '.[] | "\(.name) \(.activeWorkspace.id)"' | while read -r mon ws; do
  echo "  $mon (ws $ws): $(omarchy-hyprland-workspace-layout-current "$ws")"
done

wait_step "1/7 Duplo clique no fundo da dock" \
  "Dê DUPLO CLIQUE esquerdo na área vazia da barra estendida da dock e confirme que o fundo alterna (glassy → none → auto → glassy)."

wait_step "2/7 Indicadores de múltiplas janelas" \
  "Observe os pontos abaixo de um app com 2+ janelas abertas (ex.: Chrome). Foque uma janela para ver o destaque em cor de accent."

wait_step "3/7 Scroll para alternar janelas" \
  "Passe o mouse sobre o ícone de um app com 2+ janelas e role a rodinha do mouse para alternar entre elas."

wait_step "4/7 Lista de janelas no botão direito" \
  "Clique com o botão direito em um app com 2+ janelas e teste clicar no título de uma janela para trazê-la à frente."

wait_step "5/7 Menu Layout por monitor" \
  "Use Super+L em uma tela, depois clique com o botão direito na dock de CADA tela → Layout e confirme que mostram o modo real de cada workspace."

wait_step "6/7 Modo Desviar da janela ativa" \
  "No menu da dock → Visibilidade → 'Dodge active window' / 'Desviar da janela ativa', arraste a janela focada sobre a dock e depois afaste."

wait_step "7/7 Prévia de janelas estilo KDE" \
  "Passe o mouse sobre um app aberto (ex.: Chrome) e aguarde ~0,3s. Confira miniatura, título, clique para focar, clique no × (ou botão do meio) para fechar, e o toggle 'Window previews' / 'Prévia de janelas' no menu da dock."

notify "Roteiro concluído! Salvando vídeo..."
echo ""
echo "=== Fim do roteiro de verificação ==="
