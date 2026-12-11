#!/usr/bin/env bash
# Remove o ditado. Também roda com: ditado desinstalar
set -uo pipefail

BIN="$HOME/.local/bin"
LIB="${XDG_DATA_HOME:-$HOME/.local/share}/ditado"
CONF_DIR="${XDG_CONFIG_HOME:-$HOME/.config}/ditado"
MK=org.gnome.settings-daemon.plugins.media-keys
KPATH=/org/gnome/settings-daemon/plugins/media-keys/custom-keybindings/ditado/
RULE=/etc/udev/rules.d/70-ditado-uinput.rules

ask() { local a; read -rp "$1 [s/N] " a </dev/tty 2>/dev/null || return 1; [[ "$a" =~ ^[sSyY] ]]; }

"$BIN/ditado" cancelar >/dev/null 2>&1 || true

if command -v gsettings >/dev/null && gsettings list-schemas 2>/dev/null | grep -qx "$MK"; then
  current=$(gsettings get "$MK" custom-keybindings)
  if [[ "$current" == *"$KPATH"* ]]; then
    new=$(python3 -c 'import ast,sys; v=sys.argv[1].replace("@as ",""); print(str([p for p in ast.literal_eval(v) if p!=sys.argv[2]]))' "$current" "$KPATH")
    gsettings set "$MK" custom-keybindings "$new"
    gsettings reset-recursively "$MK.custom-keybinding:$KPATH" 2>/dev/null || true
    echo "Atalho removido."
  fi
  if [ -f "$CONF_DIR/minimize.bak" ]; then
    gsettings set org.gnome.desktop.wm.keybindings minimize "$(cat "$CONF_DIR/minimize.bak")"
    rm -f "$CONF_DIR/minimize.bak"
    echo "Atalho de minimizar devolvido."
  fi
fi

if [ -f "$LIB/local.sh" ]; then bash "$LIB/local.sh" remover || true; fi
rm -f "$BIN/ditado"
rm -rf "$LIB"
echo "Programa removido."

if [ -d "$CONF_DIR" ] && ask "Apagar também a configuração, incluindo a chave da OpenAI ($CONF_DIR)?"; then
  rm -rf "$CONF_DIR"; echo "Configuração apagada."
fi
if [ -f "$RULE" ] && ask "Remover a regra do udev que libera /dev/uinput (pede sudo)?"; then
  sudo rm -f "$RULE" /etc/modules-load.d/ditado-uinput.conf && sudo udevadm control --reload-rules
  echo "Regra removida."
fi
echo "O ditado foi desinstalado."
