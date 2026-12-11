#!/usr/bin/env python3
"""Indicador flutuante do ditado: ondas ao vivo do microfone enquanto grava.

Roda sob XWayland (GDK_BACKEND=x11) para poder ficar por cima de tudo sem pegar o foco
da janela onde o texto vai ser colado. Sinais: SIGUSR1 = "transcrevendo", SIGTERM = fecha.
"""
import math
import os
import signal
import struct
import subprocess
import threading
import time
from collections import deque

os.environ.setdefault("GDK_BACKEND", "x11")

import gi  # noqa: E402

gi.require_version("Gtk", "3.0")
gi.require_version("Gdk", "3.0")
from gi.repository import Gdk, GLib, Gtk  # noqa: E402

W, H = 320, 64
BARS = 30
RATE = 16000
CHUNK = RATE // 40  # 25 ms de áudio por leitura

RED = (0.96, 0.27, 0.31)
WAVE = (0.98, 0.98, 1.0)
MUTED = (0.66, 0.68, 0.74)


class Onda(Gtk.Window):
    def __init__(self) -> None:
        super().__init__(type=Gtk.WindowType.POPUP)
        self.set_app_paintable(True)
        visual = self.get_screen().get_rgba_visual()
        if visual is not None:
            self.set_visual(visual)
        self.set_accept_focus(False)
        self.set_focus_on_map(False)
        self.set_keep_above(True)
        self.set_type_hint(Gdk.WindowTypeHint.NOTIFICATION)
        self.set_skip_taskbar_hint(True)
        self.set_skip_pager_hint(True)
        self.set_default_size(W, H)
        self.set_size_request(W, H)

        display = Gdk.Display.get_default()
        mon = display.get_primary_monitor() or display.get_monitor(0)
        geo = mon.get_workarea()
        self.move(geo.x + (geo.width - W) // 2, geo.y + geo.height - H - 48)

        self.levels = deque([0.0] * BARS, maxlen=BARS)
        self.level = 0.0
        self.shown = [0.0] * BARS
        self.started = time.monotonic()
        self.transcribing = False
        self.alpha = 0.0

        self.connect("draw", self.on_draw)
        self.rec = subprocess.Popen(
            ["pw-record", "--rate", str(RATE), "--channels", "1", "--format", "s16", "-"],
            stdout=subprocess.PIPE, stderr=subprocess.DEVNULL)
        threading.Thread(target=self.read_audio, daemon=True).start()
        GLib.timeout_add(33, self.tick)

    # --- áudio -------------------------------------------------------------
    def read_audio(self) -> None:
        nbytes = CHUNK * 2
        while True:
            data = self.rec.stdout.read(nbytes)
            if not data or len(data) < 2:
                return
            n = len(data) // 2
            samples = struct.unpack(f"<{n}h", data[: n * 2])
            rms = math.sqrt(sum(s * s for s in samples) / n) / 32768.0
            db = 20 * math.log10(max(rms, 1e-6))
            self.level = min(max((db + 55) / 45, 0.0), 1.0)  # -55 dB..-10 dB -> 0..1

    def stop_audio(self) -> None:
        if self.rec.poll() is None:
            self.rec.terminate()

    # --- animação ----------------------------------------------------------
    def tick(self) -> bool:
        self.alpha = min(1.0, self.alpha + 0.12)
        if not self.transcribing:
            self.levels.append(self.level)
        for i, target in enumerate(self.levels):
            self.shown[i] += (target - self.shown[i]) * 0.45
        self.queue_draw()
        return True

    def set_transcribing(self) -> None:
        self.transcribing = True
        self.stop_audio()

    @staticmethod
    def rounded(cr, x, y, w, h, r) -> None:
        cr.new_sub_path()
        cr.arc(x + w - r, y + r, r, -math.pi / 2, 0)
        cr.arc(x + w - r, y + h - r, r, 0, math.pi / 2)
        cr.arc(x + r, y + h - r, r, math.pi / 2, math.pi)
        cr.arc(x + r, y + r, r, math.pi, 1.5 * math.pi)
        cr.close_path()

    def on_draw(self, _widget, cr) -> bool:
        a = self.alpha
        cr.set_operator(0)  # CLEAR
        cr.paint()
        cr.set_operator(2)  # OVER

        # pílula
        self.rounded(cr, 1, 1, W - 2, H - 2, (H - 2) / 2)
        cr.set_source_rgba(0.07, 0.08, 0.10, 0.92 * a)
        cr.fill_preserve()
        cr.set_source_rgba(1, 1, 1, 0.10 * a)
        cr.set_line_width(1)
        cr.stroke()

        now = time.monotonic()
        cx, cy = 30, H / 2
        if self.transcribing:
            # três pontos pulsando
            for i in range(3):
                p = (math.sin(now * 6 - i * 0.9) + 1) / 2
                cr.set_source_rgba(*WAVE, (0.35 + 0.65 * p) * a)
                cr.arc(cx - 8 + i * 8, cy, 2.6 + 1.2 * p, 0, 2 * math.pi)
                cr.fill()
        else:
            # ponto vermelho "gravando" com halo pulsando
            p = (math.sin(now * 4) + 1) / 2
            cr.set_source_rgba(*RED, 0.25 * p * a)
            cr.arc(cx, cy, 9 + 3 * p, 0, 2 * math.pi)
            cr.fill()
            cr.set_source_rgba(*RED, a)
            cr.arc(cx, cy, 6, 0, 2 * math.pi)
            cr.fill()

        # ondas
        x0, bw, gap = 50, 3, 2
        for i, lv in enumerate(self.shown):
            if self.transcribing:
                lv = 0.15 + 0.12 * (math.sin(now * 5 + i * 0.45) + 1) / 2
            h = 3 + lv * 30
            x = x0 + i * (bw + gap)
            fade = 0.35 + 0.65 * (i + 1) / BARS
            cr.set_source_rgba(*WAVE, fade * a)
            self.rounded(cr, x, cy - h / 2, bw, h, bw / 2)
            cr.fill()

        # tempo e dica (ou "Transcrevendo")
        right = W - 24
        if self.transcribing:
            cr.select_font_face("Inter", 0, 0)
            cr.set_font_size(11)
            label = "Transcrevendo"
            ext = cr.text_extents(label)
            cr.set_source_rgba(*MUTED, a)
            cr.move_to(right - ext.x_advance, cy + ext.height / 2 - 1)
            cr.show_text(label)
            return False
        cr.select_font_face("Inter", 0, 1)
        cr.set_font_size(13)
        secs = int(now - self.started)
        label = f"{secs // 60}:{secs % 60:02d}"
        ext = cr.text_extents(label)
        cr.set_source_rgba(*WAVE, a)
        cr.move_to(right - ext.x_advance, cy - 1)
        cr.show_text(label)
        cr.select_font_face("Inter", 0, 0)
        cr.set_font_size(10)
        hint = "Super+H cola"
        ext = cr.text_extents(hint)
        cr.set_source_rgba(*MUTED, a)
        cr.move_to(right - ext.x_advance, cy + 14)
        cr.show_text(hint)
        return False


def main() -> None:
    win = Onda()

    def quit_(*_):
        win.stop_audio()
        Gtk.main_quit()
        return GLib.SOURCE_REMOVE

    GLib.unix_signal_add(GLib.PRIORITY_DEFAULT, signal.SIGUSR1, lambda *_: (win.set_transcribing(), True)[1])
    GLib.unix_signal_add(GLib.PRIORITY_DEFAULT, signal.SIGTERM, quit_)
    GLib.unix_signal_add(GLib.PRIORITY_DEFAULT, signal.SIGINT, quit_)
    GLib.timeout_add_seconds(330, quit_)  # nunca fica órfão na tela
    win.show_all()
    Gtk.main()


if __name__ == "__main__":
    main()
