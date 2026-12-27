# pip install sounddevice numpy scipy
import os
import tkinter as tk
from tkinter import ttk, filedialog, messagebox

import numpy as np
import sounddevice as sd
from scipy.signal import resample_poly

FS = 16000                       # PCM: 16 kHz, mono, int16 little-endian
BLOCK = 512                      # do dai file la boi so 512 mau
MAX_SEC = 120                    # axi_dma co buffer 4 MB (~131 s)


def devices(kind):
    """Danh sach thiet bi cua host API mac dinh (tranh bi lap)."""
    api = sd.default.hostapi
    key = "max_input_channels" if kind == "input" else "max_output_channels"
    return {f"{i}: {d['name']}": i for i, d in enumerate(sd.query_devices())
            if d["hostapi"] == api and d[key] > 0}


class App:
    def __init__(self, root):
        self.root, self.stream, self.chunks, self.rate = root, None, [], FS
        root.title("PCM Recorder - FPGA Denoise")
        f = ttk.Frame(root, padding=12)
        f.grid()

        self.mics, self.spks = devices("input"), devices("output")
        self.mic = self.combo(f, 0, "Microphone", self.mics, 0)
        self.spk = self.combo(f, 1, "Loa", self.spks, 1)

        self.btn_start = ttk.Button(f, text="● Start", command=self.start)
        self.btn_stop = ttk.Button(f, text="■ Stop", command=self.stop, state="disabled")
        self.btn_start.grid(row=2, column=1, sticky="ew", pady=6)
        self.btn_stop.grid(row=2, column=2, sticky="ew", pady=6)

        ttk.Button(f, text="▶ Nghe input.pcm",
                   command=lambda: self.play("input.pcm")).grid(row=3, column=1, sticky="ew")
        ttk.Button(f, text="▶ Nghe output.pcm",
                   command=lambda: self.play("output.pcm")).grid(row=3, column=2, sticky="ew")
        ttk.Button(f, text="Chọn file PCM...", command=self.open_file).grid(row=4, column=1, sticky="ew")
        ttk.Button(f, text="Dừng phát", command=sd.stop).grid(row=4, column=2, sticky="ew")

        self.status = tk.StringVar(value="Sẵn sàng")
        ttk.Label(f, textvariable=self.status, wraplength=420).grid(row=5, column=0, columnspan=3, pady=8)
        root.protocol("WM_DELETE_WINDOW", self.close)

    def combo(self, f, row, label, items, direction):
        ttk.Label(f, text=label).grid(row=row, column=0, sticky="w")
        box = ttk.Combobox(f, values=list(items), state="readonly", width=48)
        box.grid(row=row, column=1, columnspan=2, pady=2)
        default = sd.default.device[direction]
        names = [n for n, i in items.items() if i == default] or list(items)
        if names:
            box.set(names[0])
        return box

    def start(self):
        if self.mic.get() not in self.mics:
            return messagebox.showerror("Lỗi", "Chưa chọn microphone")
        dev = self.mics[self.mic.get()]
        sd.stop()
        self.chunks = []
        try:
            try:
                sd.check_input_settings(device=dev, channels=1, samplerate=FS, dtype="float32")
                self.rate = FS
            except Exception:
                self.rate = int(sd.query_devices(dev)["default_samplerate"])
            self.stream = sd.InputStream(
                device=dev, channels=1, samplerate=self.rate, dtype="float32",
                callback=lambda data, *_: self.chunks.append(data[:, 0].copy()))
            self.stream.start()
        except Exception as e:
            return messagebox.showerror("Không mở được mic", str(e))
        self.btn_start["state"], self.btn_stop["state"] = "disabled", "normal"
        self.tick()

    def tick(self):
        if not self.stream:
            return
        sec = sum(map(len, self.chunks)) / self.rate
        peak = np.abs(self.chunks[-1]).max() if self.chunks else 0
        self.status.set(f"Đang thu {sec:.1f} s | mức đỉnh {peak * 100:.0f}%")
        if sec >= MAX_SEC:
            self.stop()
        else:
            self.root.after(100, self.tick)

    def stop(self):
        if not self.stream:
            return
        self.stream.stop()
        self.stream.close()
        self.stream = None
        self.btn_start["state"], self.btn_stop["state"] = "normal", "disabled"
        if not self.chunks:
            return self.status.set("Không thu được gì")

        x = np.concatenate(self.chunks)
        if self.rate != FS:
            x = resample_poly(x, FS, self.rate)
        x = x[:MAX_SEC * FS]
        pcm = np.clip(np.round(x * 32767), -32768, 32767).astype("<i2")
        pcm = np.pad(pcm, (0, -len(pcm) % BLOCK))
        pcm.tofile("input.pcm")
        self.status.set(f"Đã lưu {os.path.abspath('input.pcm')}\n"
                        f"{len(pcm)} mẫu, {pcm.nbytes} byte, {len(pcm) / FS:.1f} s")

    def play(self, path):
        if self.stream:
            return
        if not os.path.exists(path):
            return messagebox.showwarning("Thiếu file", f"Không thấy {os.path.abspath(path)}")
        pcm = np.fromfile(path, dtype="<i2")
        if not len(pcm) or self.spk.get() not in self.spks:
            return messagebox.showwarning("Không phát được", "File rỗng hoặc chưa chọn loa")
        dev = self.spks[self.spk.get()]
        x = pcm.astype(np.float32) / 32768
        try:
            rate = FS
            try:
                sd.check_output_settings(device=dev, channels=1, samplerate=FS, dtype="float32")
            except Exception:
                rate = int(sd.query_devices(dev)["default_samplerate"])
                x = resample_poly(x, rate, FS).astype(np.float32)
            sd.play(x, rate, device=dev)
        except Exception as e:
            return messagebox.showerror("Không phát được", str(e))
        self.status.set(f"Đang phát {os.path.basename(path)} ({len(pcm) / FS:.1f} s)")

    def open_file(self):
        path = filedialog.askopenfilename(filetypes=[("PCM 16 kHz", "*.pcm"), ("All", "*.*")])
        if path:
            self.play(path)

    def close(self):
        if self.stream:
            self.stream.close()
        sd.stop()
        self.root.destroy()


if __name__ == "__main__":
    root = tk.Tk()
    App(root)
    root.mainloop()