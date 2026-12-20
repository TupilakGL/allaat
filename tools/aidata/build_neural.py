"""Converts the v30 package's small Transformer (neural_v28) for the keyboard.

    python3 -I tools/aidata/build_neural.py      (from the repo root)

Input:  data/ai-prediction/Kalaallisut-Prediction-Data-v30.0/neural_v28/
        transformer_weights.npz (FP32) + model_config.json — AI-generated
        training data, unreviewed, no licence chosen (see its README).
        The TorchScript .pt files are never opened (pickles can run code);
        .npy arrays are read by hand, without numpy or pickle.
Output: ios/Keyboard/kal-neural.bin   magic "KALNN1\\0\\0", u32 header
          (vocab, dim, layers, heads, ff, ctx, merges), vocab strings and
          merge pairs (u8 length + UTF-8), then float32 LE weights in
          config order.
        KalaallisutEngine/Tests/KalaallisutEngineTests/neural_vector.bin
          (the package's reference input ids + logits, to check the Swift
          forward pass).
"""
import ast, json, struct, sys, zipfile
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
SRC = ROOT / "data/ai-prediction/Kalaallisut-Prediction-Data-v30.0/neural_v28"

def npy(raw):
    assert raw[:6] == b"\x93NUMPY", "not .npy"
    major = raw[6]
    hl, off = (struct.unpack("<H", raw[8:10])[0], 10) if major == 1 else (struct.unpack("<I", raw[8:12])[0], 12)
    hdr = ast.literal_eval(raw[off:off + hl].decode("latin1"))
    assert not hdr["fortran_order"], "fortran order"
    data = raw[off + hl:]
    return hdr["descr"], tuple(hdr["shape"]), data

def load(path):
    out = {}
    with zipfile.ZipFile(path) as z:
        for n in z.namelist():
            out[n[:-4]] = npy(z.read(n))
    return out

cfg = json.loads((SRC / "model_config.json").read_text(encoding="utf-8"))
W = load(SRC / "transformer_weights.npz")
blob = bytearray(b"KALNN1\0\0")
vocab, merges = cfg["vocabulary"], cfg["merges"]
blob += struct.pack("<7I", len(vocab), cfg["model_dim"], cfg["layers"], cfg["heads"], cfg["ff_dim"],
                    cfg["max_context_tokens"], len(merges))
for v in vocab:
    b = v.encode(); blob += bytes([len(b)]) + b
for a, c in merges:
    for s in (a, c):
        b = s.encode(); blob += bytes([len(b)]) + b
while len(blob) % 4: blob += b"\0"
total = 0
for name, shape in cfg["weights"].items():
    descr, sh, data = W[name]
    assert descr == "<f4" and list(sh) == shape, (name, descr, sh, shape)
    blob += data; total += len(data) // 4
(ROOT / "ios/Keyboard/kal-neural.bin").write_bytes(blob)

T = load(SRC / "transformer_test_vector.npz")
d1, s1, ids = T["input_ids"]; d2, s2, logits = T["logits"]
assert d1 == "<i8" and d2 == "<f4", (d1, d2)
n = s1[-1]
vec = struct.pack("<2I", n, s2[-1]) + struct.pack(f"<{n}I", *struct.unpack(f"<{n}q", ids)) + logits
(ROOT / "KalaallisutEngine/Tests/KalaallisutEngineTests/neural_vector.bin").write_bytes(vec)
print(f"{total} weights, {len(blob)/1024:.0f} KB; test vector {s1} -> {s2}", file=sys.stderr)
