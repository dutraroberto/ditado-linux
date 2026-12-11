#!/usr/bin/env bash
# Instalador do ditado: voz para texto em qualquer janela do Linux.
#   curl -fsSL https://raw.githubusercontent.com/dutraroberto/ditado-linux/main/install.sh | bash
# ou, de dentro do repositório clonado:  ./install.sh
set -euo pipefail

REPO="dutraroberto/ditado-linux"
BRANCH="${DITADO_BRANCH:-main}"
ATALHO="${DITADO_ATALHO:-<Super>h}"
BIN="$HOME/.local/bin"
LIB="${XDG_DATA_HOME:-$HOME/.local/share}/ditado"
CONF_DIR="${XDG_CONFIG_HOME:-$HOME/.config}/ditado"

bold() { printf '\033[1m%s\033[0m\n' "$*"; }
say() { printf '\033[1;34m==>\033[0m %s\n' "$*"; }
ok() { printf '\033[1;32m ✓\033[0m %s\n' "$*"; }
warn() { printf '\033[1;33m !\033[0m %s\n' "$*"; }
has_tty() { [ -t 0 ] || { [ -r /dev/tty ] && (exec </dev/tty) 2>/dev/null; }; }
ask() { # pergunta  -> sim por padrão; sem terminal, responde não
  local a
  has_tty || return 1
  read -rp "$1 [S/n] " a </dev/tty || return 1
  [[ -z "$a" || "$a" =~ ^[sSyY] ]]
}

bold "ditado: instalador"

# ---------------------------------------------------------------------------
# 1. Arquivos do programa (do clone local ou baixados do GitHub)
# ---------------------------------------------------------------------------
SRC=""
if [ -n "${BASH_SOURCE[0]:-}" ] && [ -f "$(dirname "${BASH_SOURCE[0]}")/lib/tecla.py" ]; then
  SRC=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
else
  TMP=$(mktemp -d)
  trap 'rm -rf "$TMP"' EXIT
  say "Baixando o ditado do GitHub..."
  curl -fsSL "https://github.com/$REPO/archive/refs/heads/$BRANCH.tar.gz" | tar -xz -C "$TMP" --strip-components=1
  SRC="$TMP"
fi

# ---------------------------------------------------------------------------
# 2. Dependências
# ---------------------------------------------------------------------------
say "Conferindo dependências..."
PM=""
for p in apt-get dnf pacman zypper; do command -v "$p" >/dev/null && { PM=$p; break; }; done

pkg() { # nome-lógico -> pacote(s) do gerenciador encontrado
  case "$PM:$1" in
    apt-get:pw-record) echo pipewire-bin ;;   dnf:pw-record) echo pipewire-utils ;;
    pacman:pw-record) echo pipewire ;;         zypper:pw-record) echo pipewire-tools ;;
    *:wl-copy) echo wl-clipboard ;;            *:xclip) echo xclip ;;
    *:curl) echo curl ;;                       *:jq) echo jq ;;
    apt-get:python3|dnf:python3|zypper:python3) echo python3 ;;  pacman:python3) echo python ;;
    apt-get:gtk) echo python3-gi python3-gi-cairo gir1.2-gtk-3.0 ;;
    dnf:gtk) echo python3-gobject python3-cairo gtk3 ;;
    pacman:gtk) echo python-gobject python-cairo gtk3 ;;
    zypper:gtk) echo python3-gobject python3-gobject-cairo typelib-1_0-Gtk-3_0 ;;
    apt-get:notify-send) echo libnotify-bin ;; zypper:notify-send) echo libnotify-tools ;;
    *:notify-send) echo libnotify ;;
  esac
}

missing=()
for c in pw-record curl jq python3 notify-send; do command -v "$c" >/dev/null || missing+=("$c"); done
if [ -n "${WAYLAND_DISPLAY:-}" ]; then command -v wl-copy >/dev/null || missing+=(wl-copy); fi
if [ -n "${DISPLAY:-}" ] && [ -z "${WAYLAND_DISPLAY:-}" ]; then command -v xclip >/dev/null || missing+=(xclip); fi
python3 - <<'EOF' 2>/dev/null || missing+=(gtk)
import gi
gi.require_version("Gtk", "3.0"); gi.require_version("Gdk", "3.0")
from gi.repository import Gtk  # noqa: F401
gi.require_foreign("cairo")
EOF

if [ ${#missing[@]} -gt 0 ]; then
  if [ -z "$PM" ]; then
    warn "Faltam: ${missing[*]}. Instale-os pelo gerenciador de pacotes da sua distribuição e rode o instalador de novo."
    exit 1
  fi
  pkgs=$(for m in "${missing[@]}"; do pkg "$m"; done | tr '\n' ' ')
  case $PM in
    apt-get) cmd="sudo apt-get install -y $pkgs" ;;
    dnf) cmd="sudo dnf install -y $pkgs" ;;
    pacman) cmd="sudo pacman -S --needed --noconfirm $pkgs" ;;
    zypper) cmd="sudo zypper install -y $pkgs" ;;
  esac
  warn "Faltam pacotes: $pkgs"
  if ask "Instalar agora com: $cmd ?"; then
    eval "$cmd" </dev/tty
  else
    warn "Instale com: $cmd"; exit 1
  fi
fi
ok "Dependências instaladas"

# ---------------------------------------------------------------------------
# 3. Teclado virtual (/dev/uinput) para colar o texto
# ---------------------------------------------------------------------------
RULE=/etc/udev/rules.d/70-ditado-uinput.rules
if [ ! -w /dev/uinput ]; then
  warn "Seu usuário ainda não pode usar /dev/uinput, que o ditado usa para apertar Shift+Insert."
  if ask "Liberar o acesso para quem está logado na tela (regra do udev, pede sudo)?"; then
    echo 'KERNEL=="uinput", SUBSYSTEM=="misc", TAG+="uaccess", OPTIONS+="static_node=uinput"' |
      sudo tee "$RULE" >/dev/null
    echo uinput | sudo tee /etc/modules-load.d/ditado-uinput.conf >/dev/null
    sudo modprobe uinput || true
    sudo udevadm control --reload-rules
    sudo udevadm trigger --name-match=uinput 2>/dev/null || sudo udevadm trigger
    sleep 1
  fi
  if [ -w /dev/uinput ]; then ok "Acesso ao teclado virtual liberado"
  else warn "Ainda sem acesso a /dev/uinput. Saia da sessão e entre de novo (ou reinicie). Até lá, o texto fica copiado para você colar com Ctrl+V."
  fi
else
  ok "Teclado virtual disponível"
fi

# ---------------------------------------------------------------------------
# 4. Copiar os arquivos
# ---------------------------------------------------------------------------
mkdir -p "$BIN" "$LIB" "$CONF_DIR"
chmod 700 "$CONF_DIR"
install -m 755 "$SRC/ditado" "$BIN/ditado"
install -m 644 "$SRC/lib/tecla.py" "$SRC/lib/onda.py" "$LIB/"
install -m 755 "$SRC/lib/local.sh" "$LIB/local.sh"
install -m 755 "$SRC/uninstall.sh" "$LIB/desinstalar.sh"
ok "Instalado em $BIN/ditado"
case ":$PATH:" in *":$BIN:"*) ;; *) warn "$BIN não está no seu PATH; o atalho funciona, mas no terminal use $BIN/ditado" ;; esac

# ---------------------------------------------------------------------------
# 5. Onde transcrever: OpenAI (nuvem) ou local (placa de vídeo / processador)
# ---------------------------------------------------------------------------
BACKEND="${DITADO_BACKEND:-$(sed -n 's/^DITADO_BACKEND=//p' "$CONF_DIR/env" 2>/dev/null | tail -1)}"
if [ -z "$BACKEND" ] && has_tty; then
  echo
  bold "Onde a sua voz vai ser transcrita?"
  echo "  1) OpenAI (nuvem): rápido em qualquer computador, ~US\$ 0,003 por minuto, precisa de chave"
  echo "  2) Local: no seu computador, pela placa de vídeo (Vulkan) ou pelo processador;"
  echo "     grátis e offline, baixa ~550 MB e compila o whisper.cpp (alguns minutos)"
  read -rp "Escolha [1/2] (1): " r </dev/tty || r=1
  [ "${r:-1}" = 2 ] && BACKEND=local || BACKEND=openai
fi
BACKEND="${BACKEND:-openai}"

if [ "$BACKEND" = local ]; then
  TTY_IN=/dev/null; has_tty && TTY_IN=/dev/tty
  if "$BIN/ditado" usar local <"$TTY_IN"; then ok "Transcrição local ativada"
  else warn "O motor local não foi instalado. Tente depois com: ditado usar local"; BACKEND=openai; fi
fi

# ---------------------------------------------------------------------------
# 6. Chave da OpenAI (fica só neste computador)
# ---------------------------------------------------------------------------
if [ "$BACKEND" = local ]; then
  ok "Modo local: não precisa de chave da OpenAI"
elif grep -q '^OPENAI_API_KEY=sk-' "$CONF_DIR/env" 2>/dev/null; then
  ok "Chave da OpenAI já configurada"
elif has_tty; then
  say "Agora a chave da API da OpenAI (crie uma em https://platform.openai.com/api-keys)."
  until "$BIN/ditado" chave </dev/tty; do ask "Tentar de novo?" || break; done
else
  warn "Sem terminal para pedir a chave. Depois rode: ditado chave"
fi

# ---------------------------------------------------------------------------
# 7. Atalho de teclado
# ---------------------------------------------------------------------------
MK=org.gnome.settings-daemon.plugins.media-keys
KPATH=/org/gnome/settings-daemon/plugins/media-keys/custom-keybindings/ditado/
if command -v gsettings >/dev/null && gsettings list-schemas 2>/dev/null | grep -qx "$MK" &&
   [[ "${XDG_CURRENT_DESKTOP:-}" =~ GNOME|Unity|ubuntu|zorin|pop|Budgie ]]; then
  current=$(gsettings get "$MK" custom-keybindings)
  if [[ "$current" != *"$KPATH"* ]]; then
    new=$(python3 -c 'import ast,sys; v=sys.argv[1].replace("@as ",""); l=ast.literal_eval(v); l.append(sys.argv[2]); print(str(l))' "$current" "$KPATH")
    gsettings set "$MK" custom-keybindings "$new"
  fi
  S="$MK.custom-keybinding:$KPATH"
  gsettings set "$S" name "Ditado (voz para texto)"
  gsettings set "$S" command "$BIN/ditado"
  gsettings set "$S" binding "$ATALHO"

  # Super+H minimiza a janela no GNOME; o atalho do ditado precisa dela livre.
  for key in minimize; do
    val=$(gsettings get org.gnome.desktop.wm.keybindings "$key")
    if [[ "$val" == *"'$ATALHO'"* ]]; then
      if ask "O atalho $ATALHO hoje minimiza a janela. Passar ele para o ditado?"; then
        [ -f "$CONF_DIR/$key.bak" ] || echo "$val" >"$CONF_DIR/$key.bak"
        gsettings set org.gnome.desktop.wm.keybindings "$key" "$(python3 -c 'import ast,sys; v=sys.argv[1].replace("@as ",""); print(str([k for k in ast.literal_eval(v) if k!=sys.argv[2]]))' "$val" "$ATALHO")"
      else
        warn "Mantive $ATALHO no minimizar. Troque o atalho do ditado em Configurações → Teclado → Atalhos personalizados."
      fi
    fi
  done
  ok "Atalho $ATALHO criado (Configurações → Teclado → Atalhos personalizados → Ditado)"
else
  warn "Não consegui criar o atalho automaticamente neste ambiente (${XDG_CURRENT_DESKTOP:-desconhecido})."
  warn "Crie um atalho de teclado nas configurações do sistema que rode: $BIN/ditado"
fi

echo
bold "Pronto! Aperte $ATALHO, fale, e aperte $ATALHO de novo para colar o texto."
echo "Comandos: ditado cancelar | ditado usar local | ditado usar openai | ditado chave | ditado desinstalar"
