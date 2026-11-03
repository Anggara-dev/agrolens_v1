# Referensi Python untuk refineDetections (lib/ml/detection.dart).
CANOPY = {'Healthy', 'Tungro'}
def area(b): return max(0.0, b[2]-b[0]) * max(0.0, b[3]-b[1])
def inter(a, b):
    ix = min(a[2], b[2]) - max(a[0], b[0]); iy = min(a[3], b[3]) - max(a[1], b[1])
    return ix*iy if ix > 0 and iy > 0 else 0.0
def iou(a, b):
    i = inter(a, b); u = area(a) + area(b) - i
    return i/u if u > 0 else 0.0
def is_scene(d, canopy_area=0.90): return d['label'] in CANOPY and area(d['box']) >= canopy_area
def refine(dets, nms_iou=0.5, contain=0.8, child_ratio=0.5):
    ds = sorted(dets, key=lambda d: -d['conf'])
    keep = []
    for d in ds:  # 1) NMS per kelas
        if any(k['label'] == d['label'] and iou(k['box'], d['box']) >= nms_iou for k in keep): continue
        keep.append(d)
    drop = set()
    for i, big in enumerate(keep):  # 2) kotak kelompok
        if is_scene(big): continue
        A = area(big['box'])
        kids = [j for j, s in enumerate(keep) if j != i and s['label'] == big['label'] and area(s['box']) <= child_ratio*A
                and area(s['box']) > 0 and inter(big['box'], s['box'])/area(s['box']) >= contain]
        if len(kids) >= 2: drop.add(i)
        elif len(kids) == 1:
            j = kids[0]
            drop.add(j if keep[j]['conf'] <= big['conf'] else i)
    return [d for i, d in enumerate(keep) if i not in drop]
