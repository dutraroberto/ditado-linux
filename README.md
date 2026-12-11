# ditado

**Fale, e o texto aparece onde o cursor estiver, em qualquer programa do Linux, inclusive no terminal.**
É o "Win+H" do Windows para Linux, com a transcrição da OpenAI.

1. Aperte **Super+H**: uma pílula com ondas aparece embaixo da tela enquanto você fala.
2. Aperte **Super+H** de novo: o áudio é transcrito (em ~1 s) e o texto é colado na janela em foco.

Funciona no navegador, em editores, em chats e em terminais. Também devolve o que você tinha copiado antes, então o seu Ctrl+V continua do jeito que estava.

## Instalação

```bash
curl -fsSL https://raw.githubusercontent.com/dutraroberto/ditado-linux/main/install.sh | bash
```

O instalador:

- instala as dependências que faltarem (Ubuntu/Debian, Fedora, Arch e openSUSE), perguntando antes;
- libera o teclado virtual (`/dev/uinput`) para o usuário logado, se precisar, com uma regra do udev;
- pede a sua chave da API da OpenAI, testa e guarda só neste computador (`~/.config/ditado/env`, permissão 600);
- cria o atalho **Super+H** no GNOME. Em outros ambientes, crie um atalho que rode `~/.local/bin/ditado`.

Você precisa de uma chave da API da OpenAI: crie em <https://platform.openai.com/api-keys>.
Ela pode ser **restrita**, com acesso só a *Model capabilities → Audio* (Write) e *List models* (Read).

Prefere ver o código antes? Clone e rode localmente:

```bash
git clone https://github.com/dutraroberto/ditado-linux.git
cd ditado-linux && ./install.sh
```

## Uso

| Comando | O que faz |
|---|---|
| **Super+H** | grava; aperte de novo para transcrever e colar |
| `ditado cancelar` | descarta a gravação em andamento |
| `ditado chave` | grava ou troca a chave da OpenAI |
| `ditado desinstalar` | remove tudo (pergunta antes de apagar a chave) |

Segurar o atalho não liga e desliga a gravação: só um aperto vale a cada 0,7 s.
A gravação para sozinha depois de 5 minutos.

## Configuração

Opcional, em `~/.config/ditado/env`:

```bash
OPENAI_API_KEY=sk-...            # gravada pelo instalador ou por "ditado chave"
DITADO_LANG=pt                   # idioma da fala (en, es, ...)
DITADO_MODEL=gpt-4o-mini-transcribe   # ou gpt-4o-transcribe, whisper-1
DITADO_MAX=300                   # limite da gravação, em segundos
DITADO_API_URL=https://api.openai.com/v1   # qualquer API compatível com a da OpenAI
```

Para usar outro atalho, instale com `DITADO_ATALHO='<Super><Alt>d' ./install.sh` ou troque em
Configurações → Teclado → Atalhos personalizados → Ditado.

## Custo e privacidade

- O áudio vai para a API da OpenAI só quando você aperta o atalho para parar, e é apagado do seu computador logo depois.
- Com `gpt-4o-mini-transcribe`, cada minuto falado custa cerca de US$ 0,003 (confira a [tabela de preços](https://openai.com/api/pricing/)).
- A chave fica em `~/.config/ditado/env`, legível só pelo seu usuário. Nada é enviado a outro lugar.

## Como funciona

- **Gravação:** `pw-record` (PipeWire), 16 kHz mono.
- **Transcrição:** `POST /v1/audio/transcriptions`.
- **Colar em qualquer janela:** o texto vai para a área de transferência normal **e** para a seleção primária, e um teclado virtual (`/dev/uinput`, sem daemon) aperta **Shift+Insert**. Navegadores e apps colam a área de transferência; terminais (VTE) colam a seleção primária. Assim funciona nos dois sem saber qual janela está em foco.
- **Área de transferência preservada:** o conteúdo anterior (texto, imagem ou arquivos copiados) é guardado e devolvido logo depois de colar.
- **Indicador:** janela GTK 3 via XWayland, que fica por cima sem roubar o foco, com as ondas do microfone em tempo real.

Testado no GNOME 46 com Wayland. Também funciona com X11 (precisa de `xclip`).

## Problemas comuns

- **O texto não é colado, mas fica copiado:** seu usuário não tem acesso a `/dev/uinput`. Rode o instalador de novo e aceite liberar o acesso; se não resolver, saia da sessão e entre de novo.
- **Nada acontece ao apertar o atalho:** veja o registro em `$XDG_RUNTIME_DIR/ditado/ditado.log`.
- **Super+H não funciona:** no GNOME ele minimiza a janela; o instalador oferece passar o atalho para o ditado.

## Licença

[MIT](LICENSE)

---

### English

**ditado** is a push-to-talk dictation tool for Linux: press **Super+H**, speak, press it again, and the text (transcribed by the OpenAI API) is pasted into whatever window has focus, terminals included. It shows a live waveform while recording and restores your clipboard afterwards. Install with the `curl … | bash` line above. The default language is Portuguese; set `DITADO_LANG=en` in `~/.config/ditado/env` for English.
