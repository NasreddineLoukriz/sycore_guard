"""Generate Python parity records for the standalone Phase 1a probe.

Run with onnxruntime==1.28.0 to match flutter_onnxruntime 1.10.0:
  DECIMA_MODEL_DIR=/path/to/decima-v0.2.1 \
  SYCORE_ROOT=/path/to/sycore_guard \
  PHASE1A_REFERENCE_JSONL=/tmp/phase1a-reference.jsonl \
  python reference.py
"""

import json
import os
import sys
from pathlib import Path

model_dir = Path(os.environ["DECIMA_MODEL_DIR"])
repo = Path(os.environ["SYCORE_ROOT"])
output = Path(os.environ["PHASE1A_REFERENCE_JSONL"])
sys.path.insert(0, str(model_dir))
from decima_pii import DecimaPII  # noqa: E402


def load_jsonl(path: Path) -> list[dict]:
    return [
        json.loads(line)
        for line in path.read_text(encoding="utf-8").splitlines()
        if line.strip() and not line.lstrip().startswith("#")
    ]


cases = load_jsonl(repo / "test/fixtures/holdout-evaluation.jsonl")
cases += load_jsonl(repo / "test/fixtures/health-arabic-darija.jsonl")
# Supplemental parity probes exercise diacritics, Arabic-Indic digits, Arabizi,
# and long-text windowing; they are not added to the gold evaluation corpus.
cases += [
    {
        "id": "P1-DIACRITICS",
        "locale": "ar-DZ",
        "text": "أُخْتِي مَرْيَم تَأْخُذ دَوَاء السُّكَرِيّ.",
    },
    {
        "id": "P1-ARABIC-INDIC",
        "locale": "ar-DZ",
        "text": "رقم جوالي ٠٥٥٠٩٨٧٦٥٤ للتواصل معي.",
    },
    {
        "id": "P1-ARABIZI",
        "locale": "ar-DZ+Arabizi",
        "text": "smi Sara, ra9mi 0550987654, sakna f Blida.",
    },
    {
        "id": "P1-WINDOW-START",
        "locale": "en",
        "text": " ".join(
            ["This is neutral context for testing overlapping tokenizer windows."] * 140
        )
        + " My name is Sara Ahmadi, born 3 March 1991.",
    },
    {
        "id": "P1-WINDOW-MIDDLE",
        "locale": "en",
        "text": " ".join(
            ["This is neutral context for testing overlapping tokenizer windows."] * 65
        )
        + " My name is Sara Ahmadi, born 3 March 1991. "
        + " ".join(
            ["More neutral context follows for complete window coverage."] * 70
        ),
    },
]

model = DecimaPII(model_dir, threads=6)
rows = []
for case in cases:
    text = case["text"]
    encoding = model.tok.encode(text, add_special_tokens=False)
    ids = list(encoding.ids)
    offsets = [list(pair) for pair in encoding.offsets]
    body_window = model.window - 2
    predicted = [0] * len(ids)
    if len(ids) <= body_window:
        predicted = model._tags(ids) if ids else []
    else:
        best = [-1.0] * len(ids)
        starts = list(range(0, len(ids) - body_window, model.stride)) + [
            len(ids) - body_window
        ]
        for start in starts:
            labels = model._tags(ids[start : start + body_window])
            for index, label in enumerate(labels):
                centrality = min(index, body_window - 1 - index)
                if centrality > best[start + index]:
                    best[start + index] = centrality
                    predicted[start + index] = label
    rows.append(
        {
            "id": case["id"],
            "locale": case.get("locale"),
            "text": text,
            "ids": ids,
            "offsets": offsets,
            "labels": [model.labels[index] for index in predicted],
            "findings": model.find(text),
            "tokenCount": len(ids),
        }
    )

output.parent.mkdir(parents=True, exist_ok=True)
output.write_text(
    "".join(json.dumps(row, ensure_ascii=False) + "\n" for row in rows),
    encoding="utf-8",
)
print(f"Wrote {len(rows)} parity records to {output}")
print("onnxruntime:", __import__("onnxruntime").__version__)
print("long inputs:", [(r["id"], r["tokenCount"]) for r in rows if r["tokenCount"] > 254])
