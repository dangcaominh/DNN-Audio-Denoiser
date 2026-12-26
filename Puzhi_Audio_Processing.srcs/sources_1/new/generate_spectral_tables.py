import math
from pathlib import Path


ROOT = Path(__file__).resolve().parent
FFT_SIZE = 512

with (ROOT / "fft512_twiddle.mem").open("w", encoding="ascii", newline="\n") as stream:
    for index in range(FFT_SIZE // 2):
        phase = 2.0 * math.pi * index / FFT_SIZE
        cosine = round(math.cos(phase) * 32767.0)
        negative_sine = round(-math.sin(phase) * 32767.0)
        packed = ((negative_sine & 0xFFFF) << 16) | (cosine & 0xFFFF)
        stream.write(f"{packed:08x}\n")

with (ROOT / "sqrt_hann_512.mem").open("w", encoding="ascii", newline="\n") as stream:
    for index in range(FFT_SIZE):
        hann = 0.5 - 0.5 * math.cos(2.0 * math.pi * index / FFT_SIZE)
        stream.write(f"{round(math.sqrt(hann) * 32767.0):04x}\n")
