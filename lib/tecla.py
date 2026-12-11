#!/usr/bin/env python3
"""Envia um atalho de teclado (ex.: shift+insert) por um teclado virtual /dev/uinput.

Funciona em qualquer janela no Wayland do GNOME, sem ydotool nem daemon: exige só
permissão de escrita em /dev/uinput (grupo input). Uso: tecla.py shift+insert
"""
import fcntl
import os
import struct
import sys
import time

UI_SET_EVBIT = 0x40045564
UI_SET_KEYBIT = 0x40045565
UI_DEV_CREATE = 0x5501
UI_DEV_DESTROY = 0x5502
EV_SYN, EV_KEY, SYN_REPORT = 0, 1, 0

KEYS = {"shift": 42, "ctrl": 29, "alt": 56, "insert": 110, "v": 47, "enter": 28}


def main() -> int:
    if len(sys.argv) != 2:
        print(__doc__, file=sys.stderr)
        return 2
    try:
        combo = [KEYS[k] for k in sys.argv[1].lower().split("+")]
    except KeyError as exc:
        print(f"tecla desconhecida: {exc}", file=sys.stderr)
        return 2

    fd = os.open("/dev/uinput", os.O_WRONLY | os.O_NONBLOCK)
    try:
        fcntl.ioctl(fd, UI_SET_EVBIT, EV_KEY)
        for code in set(KEYS.values()):
            fcntl.ioctl(fd, UI_SET_KEYBIT, code)
        # struct uinput_user_dev: name[80], input_id (4 x u16), ff_effects_max, abs arrays
        os.write(fd, struct.pack("80sHHHHi", b"ditado-teclado-virtual", 0x06, 0x1D1C, 0x0001, 1, 0)
                 + b"\0" * (4 * 64 * 4))
        fcntl.ioctl(fd, UI_DEV_CREATE)
        time.sleep(0.25)  # o compositor precisa de um instante para adotar o novo teclado

        def emit(etype: int, code: int, value: int) -> None:
            now = time.time()
            os.write(fd, struct.pack("llHHi", int(now), int(now % 1 * 1e6), etype, code, value))

        for code in combo:
            emit(EV_KEY, code, 1)
            emit(EV_SYN, SYN_REPORT, 0)
            time.sleep(0.012)
        for code in reversed(combo):
            emit(EV_KEY, code, 0)
            emit(EV_SYN, SYN_REPORT, 0)
            time.sleep(0.012)
        time.sleep(0.05)
        fcntl.ioctl(fd, UI_DEV_DESTROY)
    finally:
        os.close(fd)
    return 0


if __name__ == "__main__":
    sys.exit(main())
