#!/usr/bin/env python3
"""Train the irrigation Random Forest that runs on the ESP32.

What it learns
--------------
"Should irrigation start now?" for a plot whose pump is OFF, from:

    moisture      measured soil moisture now (% volumetric)
    slope_per_h   least-squares trend of the last 30 min of readings (%/h)
    temperature   air temperature (deg C)
    humidity      relative humidity (%)
    fc, wp, p     field capacity, wilting point and depletion fraction from
                  the app's Field setup (report Tables 6.2 and 6.3)
    dry_limit     FC - p * (FC - WP)   (report section 6.2)
    gap           moisture - dry_limit

Where the training data comes from
----------------------------------
There is no field data yet, so the data is SIMULATED: thousands of plots
(every soil, crop and growth stage in the report) dry out and get watered
minute by minute, with day/night temperature, humidity and sensor noise.
The label is the report's rule applied to the TRUE (noise-free) moisture
with a 30-minute look-ahead: 1 if the true moisture is at the dry limit now,
or will reach it within 30 min with the pump off.

So the forest learns the report's rule, made robust to sensor noise and able
to start a few minutes early on a fast-drying day. Its accuracy below is
measured on simulated plots it never saw. It is NOT a field result. In Stage II,
retrain it on logged field data (sensors/history) and report that instead.

Output
------
    ../src/core/rf_model.h      the forest as C arrays (no dynamic memory)
    metrics.json                held-out results, RF vs the plain rule
    ../test/data/rf_parity.csv  rows + sklearn outputs, for the C++ parity test

Run:  python3 train_rf.py            (deterministic, seed 42; about a minute)
"""
from __future__ import annotations

import json
import math
import os
from pathlib import Path

import numpy as np
from sklearn.ensemble import RandomForestClassifier
from sklearn.metrics import accuracy_score, f1_score, precision_score, recall_score

HERE = Path(__file__).resolve().parent
OUT_HEADER = HERE.parent / "src" / "core" / "rf_model.h"
OUT_METRICS = HERE / "metrics.json"
OUT_PARITY = HERE.parent / "test" / "data" / "rf_parity.csv"

SEED = 42
FEATURES = ["moisture", "slope_per_h", "temperature", "humidity", "fc", "wp", "p", "dry_limit", "gap"]

# Report Table 6.2 (FC/WP %) and Table 6.3 (p); sensitive stage: p x 0.75.
SOILS = {"sandy": (12.0, 5.0), "loam": (25.0, 12.0), "clay": (36.0, 22.0)}
CROPS = {"tomato": 0.40, "onion": 0.30, "maize": 0.55}

LOOKAHEAD_MIN = 30      # label horizon
SLOPE_WINDOW_MIN = 30   # must match SLOPE_WINDOW_S in src/core/trend.h
SLOPE_MIN_SPAN_MIN = 10 # must match SLOPE_MIN_SPAN_S
N_PLOTS = 600
DAYS = 3
SAMPLE_EVERY_MIN = 3    # keep one decision row every 3 simulated minutes


def r1(v: float) -> float:
    return round(v * 10) / 10


def lsq_slope_per_h(ts_min: list[float], vals: list[float]) -> float:
    """Same maths as trend.h: least-squares slope, %/h, 0 if span < 10 min."""
    n = len(ts_min)
    if n < 2 or ts_min[-1] - ts_min[0] < SLOPE_MIN_SPAN_MIN:
        return 0.0
    t0 = ts_min[-1]
    xs = [(t - t0) / 60.0 for t in ts_min]  # hours, relative (better precision)
    mx = sum(xs) / n
    my = sum(vals) / n
    sxx = sum((x - mx) ** 2 for x in xs)
    if sxx <= 0:
        return 0.0
    sxy = sum((x - mx) * (y - my) for x, y in zip(xs, vals))
    return sxy / sxx


def simulate_plot(rng: np.random.Generator, plot_id: int):
    soil = rng.choice(list(SOILS))
    crop = rng.choice(list(CROPS))
    fc, wp = SOILS[soil]
    sensitive = rng.random() < 0.4
    p = round(CROPS[crop] * (0.75 if sensitive else 1.0), 3)
    dry = r1(fc - p * (fc - wp))

    t_mean = rng.uniform(22, 34)
    t_amp = rng.uniform(3, 8)
    phase = rng.uniform(0, 2 * math.pi)
    k = rng.uniform(0.004, 0.025)          # %/min drying at 25 C, 60 % RH
    inflow = rng.uniform(0.25, 0.8)        # %/min while the pump runs
    noise = rng.uniform(0.1, 0.6)          # sensor noise (std, %)
    early_start_bias = rng.uniform(0, 1.5) # the simulated farmer/rule reacts late

    total = DAYS * 24 * 60
    minutes = np.arange(total + LOOKAHEAD_MIN + 1)
    temp = t_mean + t_amp * np.sin(2 * math.pi * minutes / 1440 + phase) + rng.normal(0, 0.3, minutes.size)
    hum = np.clip(62 - 1.6 * (temp - 25) + rng.normal(0, 2, minutes.size), 15, 98)
    evap = np.maximum(0.0, k * (1 + (temp - 25) / 20) * (1 + (60 - hum) / 200))

    true_m = rng.uniform(dry - 1, fc)
    pump = False
    hist_t: list[float] = []
    hist_v: list[float] = []
    rows, labels = [], []
    for t in range(total):
        true_m = min(fc + 6, max(2.0, true_m - evap[t] + (inflow if pump else 0.0)))
        meas = r1(true_m + rng.normal(0, noise))
        hist_t.append(t)
        hist_v.append(meas)
        while hist_t and hist_t[0] < t - SLOPE_WINDOW_MIN:
            hist_t.pop(0)
            hist_v.pop(0)

        if not pump and t % SAMPLE_EVERY_MIN == 0:
            future = true_m - float(np.sum(evap[t + 1 : t + 1 + LOOKAHEAD_MIN]))
            label = 1 if (true_m <= dry or future <= dry) else 0
            slope = lsq_slope_per_h(hist_t, hist_v)
            # gap in float32, exactly as the firmware computes (float m - float dry)
            gap = float(np.float32(meas) - np.float32(dry))
            rows.append([meas, slope, r1(temp[t]), float(round(hum[t])), fc, wp, p, dry, gap])
            labels.append(label)

        # The plot's own control (to get realistic wet/dry cycles):
        if pump and true_m >= fc:
            pump = False
        elif not pump and (true_m <= dry - early_start_bias or rng.random() < 0.0005):
            pump = True
    return np.array(rows, dtype=np.float64), np.array(labels, dtype=np.int32)


def build_dataset():
    rng = np.random.default_rng(SEED)
    xs, ys, groups = [], [], []
    for i in range(N_PLOTS):
        x, y = simulate_plot(rng, i)
        xs.append(x)
        ys.append(y)
        groups.append(np.full(len(y), i))
    return np.vstack(xs), np.concatenate(ys), np.concatenate(groups)


def metrics(y, pred):
    return {
        "accuracy": round(float(accuracy_score(y, pred)) * 100, 2),
        "precision": round(float(precision_score(y, pred, zero_division=0)) * 100, 2),
        "recall": round(float(recall_score(y, pred, zero_division=0)) * 100, 2),
        "f1": round(float(f1_score(y, pred, zero_division=0)) * 100, 2),
    }


def floor_f32(v: float) -> np.float32:
    """Largest float32 <= v, so that (float x <= thr32) == (x <= v) for every float x.
    sklearn compares float32 features with float64 thresholds."""
    f = np.float32(v)
    if float(f) > v:
        f = np.nextafter(f, np.float32(-np.inf))
    return f


def export_header(rf: RandomForestClassifier, path: Path):
    nodes = []  # (feature, threshold, left, right, value)
    roots = []
    for est in rf.estimators_:
        tr = est.tree_
        base = len(nodes)
        roots.append(base)
        for i in range(tr.node_count):
            left, right = tr.children_left[i], tr.children_right[i]
            if left == -1:
                counts = tr.value[i][0]
                prob1 = float(counts[1] / counts.sum()) if counts.sum() > 0 else 0.0
                nodes.append((-1, 0.0, 0, 0, prob1))
            else:
                nodes.append((int(tr.feature[i]), float(floor_f32(tr.threshold[i])), base + left, base + right, 0.0))
    if len(nodes) > 65535:
        raise SystemExit("forest too large for uint16 node indices")

    def f32(v):
        s = f"{np.float32(v):.9g}"
        if not any(c in s for c in ".en"):  # "0" -> "0.0": C needs a point before the f suffix
            s += ".0"
        return s + "f"

    lines = [
        "// GENERATED by firmware/rf/train_rf.py. Do not edit by hand; re-run the script.",
        "// Random Forest for 'start irrigation now?' trained on SIMULATED plots (see train_rf.py).",
        "#pragma once",
        "#include <stdint.h>",
        "",
        f"#define RF_N_TREES {len(roots)}",
        f"#define RF_N_FEATURES {len(FEATURES)}",
        f"#define RF_N_NODES {len(nodes)}",
        "// Feature order: " + ", ".join(FEATURES),
        "",
        "struct RfNode {",
        "  int8_t feature;   // -1 = leaf",
        "  float threshold;  // go left when x[feature] <= threshold",
        "  uint16_t left, right;",
        "  float prob;       // leaf: share of training rows labelled 'irrigate'",
        "};",
        "",
        "static const uint16_t RF_ROOTS[RF_N_TREES] = {" + ", ".join(map(str, roots)) + "};",
        "",
        "static const RfNode RF_NODES[RF_N_NODES] = {",
    ]
    for f, thr, l, r, v in nodes:
        lines.append(f"  {{{f}, {f32(thr)}, {l}, {r}, {f32(v)}}},")
    lines.append("};")
    path.write_text("\n".join(lines) + "\n")
    return len(nodes)


def tree_prob_f32(rf, X):
    """Probability as the C code computes it: float32 sum of leaf probs / n."""
    out = np.zeros(len(X), dtype=np.float32)
    for est in rf.estimators_:
        tr = est.tree_
        leaves = est.apply(X.astype(np.float32))
        counts = tr.value[leaves][:, 0, :]
        out += (counts[:, 1] / counts.sum(axis=1)).astype(np.float32)
    return out / np.float32(len(rf.estimators_))


def main():
    X, y, groups = build_dataset()
    plots = np.unique(groups)
    rng = np.random.default_rng(SEED)
    test_plots = set(rng.choice(plots, size=len(plots) // 5, replace=False).tolist())
    is_test = np.isin(groups, list(test_plots))
    Xtr, ytr, Xte, yte = X[~is_test], y[~is_test], X[is_test], y[is_test]

    rf = RandomForestClassifier(
        n_estimators=15, max_depth=6, min_samples_leaf=25,
        random_state=SEED, n_jobs=-1,
    )
    rf.fit(Xtr, ytr)
    pred = rf.predict(Xte)

    m_idx, dry_idx = FEATURES.index("moisture"), FEATURES.index("dry_limit")
    rule = (Xte[:, m_idx] <= Xte[:, dry_idx]).astype(int)

    # Cases that matter most: true moisture already 1 point or more below the
    # dry limit (crop under stress). Approximate with measured < dry - 1.
    stressed = Xte[:, m_idx] <= Xte[:, dry_idx] - 1
    n_nodes = export_header(rf, OUT_HEADER)

    res = {
        "note": "Simulated plots only (see train_rf.py). Not a field result.",
        "rows_train": int(len(ytr)), "rows_test": int(len(yte)),
        "plots_train": int(len(plots) - len(test_plots)), "plots_test": int(len(test_plots)),
        "share_irrigate_test": round(float(yte.mean()) * 100, 2),
        "random_forest": metrics(yte, pred),
        "plain_rule_on_measured_moisture": metrics(yte, rule),
        "rf_says_wait_when_measured_1pt_below_dry": int(np.sum(stressed & (pred == 0))),
        "rows_measured_1pt_below_dry": int(np.sum(stressed)),
        "trees": len(rf.estimators_), "max_depth": 6, "nodes": n_nodes,
        "flash_bytes_approx": n_nodes * 16,
        "feature_importance": {f: round(float(v), 4) for f, v in zip(FEATURES, rf.feature_importances_)},
        "params": {"n_plots": N_PLOTS, "days": DAYS, "lookahead_min": LOOKAHEAD_MIN,
                   "slope_window_min": SLOPE_WINDOW_MIN, "seed": SEED},
    }
    OUT_METRICS.write_text(json.dumps(res, indent=2) + "\n")

    # Parity rows for the C++ test: features as float32, sklearn class and prob.
    pick = np.random.default_rng(1).choice(len(Xte), size=min(3000, len(Xte)), replace=False)
    Xp = Xte[pick].astype(np.float32)
    sk_class = rf.predict(Xp.astype(np.float64))
    prob = tree_prob_f32(rf, Xp)
    OUT_PARITY.parent.mkdir(parents=True, exist_ok=True)
    with OUT_PARITY.open("w") as f:
        f.write(",".join(FEATURES) + ",sk_class,prob\n")
        for row, c, pr in zip(Xp, sk_class, prob):
            f.write(",".join(f"{v:.9g}" for v in row) + f",{int(c)},{pr:.9g}\n")

    print(json.dumps(res, indent=2))


if __name__ == "__main__":
    os.environ.setdefault("PYTHONHASHSEED", "0")
    main()
