import math

N = 4096
FRAC = 14

with open("cos_lut.mem", "w") as f:
    for i in range(N):
        v = round(math.cos(2 * math.pi * (i + 0.5) / N) * (1 << FRAC))
        f.write(f"{v & 0xFFFF:04X}\n")

print("Cos LUT generated!")