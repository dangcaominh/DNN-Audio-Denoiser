import math

N = 65536
FRAC = 13

with open("radius_lut.mem", "w") as f:
    for i in range(N):
        u1 = (i + 0.5) / N

        radius = math.sqrt(-2.0 * math.log(u1))

        fixed = round(radius * (1 << FRAC))

        f.write(f"{fixed:04X}\n")

print("Radius LUT generated!")
