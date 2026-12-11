#!/usr/bin/env bash
# Motor local do ditado: compila o whisper.cpp (placa de vídeo via Vulkan, com o processador como
# reserva), baixa o modelo e cria o serviço de usuário "ditado-local", que atende só em 127.0.0.1
# no mesmo formato da API de transcrição da OpenAI.
#   local.sh instalar | remover | status
set -euo pipefail

LIB="${XDG_DATA_HOME:-$HOME/.local/share}/ditado"
WHISPER_TAG="${DITADO_WHISPER_TAG:-v1.9.6}"
MODELO="${DITADO_LOCAL_MODELO:-large-v3-turbo-q5_0}"
PORTA="${DITADO_LOCAL_PORTA:-8771}"
SRC="${XDG_CACHE_HOME:-$HOME/.cache}/ditado/whisper.cpp"
UNIT_DIR="${XDG_CONFIG_HOME:-$HOME/.config}/systemd/user"
UNIT="$UNIT_DIR/ditado-local.service"
SERVER="$LIB/bin/whisper-server"
MODEL_FILE="$LIB/modelos/ggml-$MODELO.bin"

say() { printf '\033[1;34m==>\033[0m %s\n' "$*"; }
ok() { printf '\033[1;32m ✓\033[0m %s\n' "$*"; }
warn() { printf '\033[1;33m !\033[0m %s\n' "$*"; }
ask() {
  local a
  { [ -t 0 ] || [ -r /dev/tty ]; } || return 1
  read -rp "$1 [S/n] " a </dev/tty || return 1
  [[ -z "$a" || "$a" =~ ^[sSyY] ]]
}

deps() {
  local miss=() pm="" pkgs="" cmd=""
  for c in cmake git curl; do command -v "$c" >/dev/null || miss+=("$c"); done
  command -v c++ >/dev/null || miss+=(c++)
  command -v glslc >/dev/null || miss+=(glslc)
  [ -f /usr/include/vulkan/vulkan.h ] || miss+=(vulkan-dev)
  [ ${#miss[@]} -eq 0 ] && return 0
  for p in apt-get dnf pacman zypper; do command -v "$p" >/dev/null && { pm=$p; break; }; done
  case $pm in
    apt-get) pkgs="cmake g++ git curl glslc libvulkan-dev"; cmd="sudo apt-get install -y $pkgs" ;;
    dnf) pkgs="cmake gcc-c++ git curl glslc vulkan-loader-devel vulkan-headers"; cmd="sudo dnf install -y $pkgs" ;;
    pacman) pkgs="cmake gcc git curl shaderc vulkan-icd-loader vulkan-headers"; cmd="sudo pacman -S --needed --noconfirm $pkgs" ;;
    zypper) pkgs="cmake gcc-c++ git curl shaderc vulkan-devel"; cmd="sudo zypper install -y $pkgs" ;;
    *) warn "Faltam ferramentas de compilação (${miss[*]}). Instale cmake, um compilador C++, git, glslc e os headers do Vulkan."; return 1 ;;
  esac
  warn "Para compilar o motor local faltam: ${miss[*]}"
  if ask "Instalar agora com: $cmd ?"; then eval "$cmd" </dev/tty; else warn "Instale com: $cmd"; return 1; fi
}

build() {
  say "Baixando o whisper.cpp $WHISPER_TAG..."
  rm -rf "$SRC"; mkdir -p "$(dirname "$SRC")"
  git -c advice.detachedHead=false clone -q --depth 1 --branch "$WHISPER_TAG" https://github.com/ggml-org/whisper.cpp "$SRC"
  say "Compilando (com Vulkan para usar a placa de vídeo). Leva alguns minutos..."
  cmake -S "$SRC" -B "$SRC/build" -DCMAKE_BUILD_TYPE=Release -DGGML_VULKAN=ON \
    -DBUILD_SHARED_LIBS=OFF -DWHISPER_BUILD_TESTS=OFF -DWHISPER_BUILD_EXAMPLES=ON >/dev/null
  cmake --build "$SRC/build" -j"$(nproc)" --target whisper-server >/dev/null
  mkdir -p "$LIB/bin"
  install -m 755 "$SRC/build/bin/whisper-server" "$SERVER"
  rm -rf "$SRC"
  ok "Motor compilado: $SERVER"
}

model() {
  [ -s "$MODEL_FILE" ] && { ok "Modelo $MODELO já baixado"; return; }
  say "Baixando o modelo $MODELO (~550 MB)..."
  mkdir -p "$LIB/modelos"
  curl -fL --retry 3 -# -o "$MODEL_FILE.part" "https://huggingface.co/ggerganov/whisper.cpp/resolve/main/ggml-$MODELO.bin"
  mv "$MODEL_FILE.part" "$MODEL_FILE"
  ok "Modelo baixado"
}

service() {
  mkdir -p "$UNIT_DIR"
  cat >"$UNIT" <<EOF
[Unit]
Description=ditado: transcrição de voz local (whisper.cpp)

[Service]
ExecStart=$SERVER -m $MODEL_FILE --host 127.0.0.1 --port $PORTA --inference-path /v1/audio/transcriptions -l pt -t $(( $(nproc) > 8 ? 8 : $(nproc) ))
Restart=on-failure
Nice=5

[Install]
WantedBy=default.target
EOF
  systemctl --user daemon-reload
  systemctl --user enable --now ditado-local.service >/dev/null 2>&1
  say "Carregando o modelo..."
  for _ in $(seq 120); do
    curl -fs "http://127.0.0.1:$PORTA/health" >/dev/null 2>&1 && break
    sleep 0.5
  done
  if curl -fs "http://127.0.0.1:$PORTA/health" >/dev/null 2>&1; then
    ok "Serviço ditado-local rodando em 127.0.0.1:$PORTA"
    local gpu
    gpu=$(journalctl --user -u ditado-local -b --no-pager -o cat 2>/dev/null | grep -m1 -oE "ggml_vulkan: 0 = [^|(]*" | sed 's/ggml_vulkan: 0 = //')
    if [ -n "$gpu" ]; then ok "Usando a placa de vídeo: $gpu"; else warn "Nenhuma placa de vídeo Vulkan encontrada: vai usar o processador (mais lento)."; fi
  else
    warn "O serviço não respondeu. Veja: journalctl --user -u ditado-local"
    return 1
  fi
}

case "${1:-}" in
  instalar)
    deps
    [ -x "$SERVER" ] && [ "${DITADO_RECOMPILAR:-0}" != 1 ] && ok "Motor já compilado" || build
    model
    service ;;
  remover)
    systemctl --user disable --now ditado-local.service >/dev/null 2>&1 || true
    rm -f "$UNIT"; systemctl --user daemon-reload 2>/dev/null || true
    rm -rf "$LIB/bin" "$LIB/modelos" "$SRC"
    ok "Motor local removido" ;;
  status)
    systemctl --user --no-pager status ditado-local.service ;;
  *) echo "uso: $0 instalar|remover|status"; exit 2 ;;
esac
