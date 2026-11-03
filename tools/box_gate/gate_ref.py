# Referensi Python untuk lib/ml/rice_gate.dart (dipakai membuat test vector).
import math
def is_plant(r, g, b):
    mx = max(r, g, b); mn = min(r, g, b); d = mx - mn
    if mx < 46 or d == 0 or d / mx <= 0.25: return False
    if mx == r: h = 60 * (((g - b) / d) % 6)
    elif mx == g: h = 60 * ((b - r) / d + 2)
    else: h = 60 * ((r - g) / d + 4)
    return 28 <= h <= 170
def plant_grid(hwc, size, G=52):
    out = [0] * (G * G)
    for gy in range(G):
        y0, y1 = gy * size // G, (gy + 1) * size // G
        for gx in range(G):
            x0, x1 = gx * size // G, (gx + 1) * size // G
            sr = sg = sb = 0.0; n = 0
            for y in range(y0, max(y1, y0 + 1)):
                for x in range(x0, max(x1, x0 + 1)):
                    p = (y * size + x) * 3
                    sr += hwc[p]; sg += hwc[p + 1]; sb += hwc[p + 2]; n += 1
            out[gy * G + gx] = 1 if is_plant(sr / n, sg / n, sb / n) else 0
    return out
def ratio_around(grid, box, G=52, expand=1.5, min_frac=0.25):
    x1, y1, x2, y2 = box
    cx, cy = (x1 + x2) / 2, (y1 + y2) / 2
    w = max((x2 - x1) * expand, min_frac); h = max((y2 - y1) * expand, min_frac)
    ax1, ax2 = max(0.0, cx - w / 2), min(1.0, cx + w / 2)
    ay1, ay2 = max(0.0, cy - h / 2), min(1.0, cy + h / 2)
    i1 = min(int(math.floor(ax1 * G)), G - 1); i2 = min(G, max(i1 + 1, int(math.ceil(ax2 * G))))
    j1 = min(int(math.floor(ay1 * G)), G - 1); j2 = min(G, max(j1 + 1, int(math.ceil(ay2 * G))))
    s = sum(grid[j * G + i] for j in range(j1, j2) for i in range(i1, i2))
    return s / ((j2 - j1) * (i2 - i1))
