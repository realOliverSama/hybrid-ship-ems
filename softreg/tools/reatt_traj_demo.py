#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""reatt_traj_demo.py — REATT-T 多步分位数预测离线推理演示（软著申报支撑工具）。

用途：
    对预测数据集验证划分（iid/val）中指定航次的若干预测锚点，使用确认阶段
    REATT seed-0 模型（winner 架构 canonical delivery seed index = 0，
    见 results/predictor_v3/FINAL_WINNER_EVIDENCE_PACKAGE.json）执行真实
    离线推理，输出未来 30×10 s 的 q10/q50/q90 预测与真值对照图（PNG）、
    数据表（CSV）与溯源清单（manifest.json）。

    本脚本不改动任何既有数据与模型文件；输出仅写入 softreg/artifacts/。
    所有预测均为真实模型推理结果，输入仅使用决策时刻可得的历史观测与
    计划/预报信息（与 predictor_v3 冻结管线一致），不使用未来真值作输入。

用法：
    .venv_tf/bin/python softreg/tools/reatt_traj_demo.py \
        --voyage FLTA_S5_D04001_M1 [--anchors 3] [--outdir softreg/artifacts]
"""
import argparse
import hashlib
import json
import os
import sys

import numpy as np

PROJ_ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", ".."))
MODEL_E_ROOT = os.path.join(PROJ_ROOT, "model", "simulink_modelE_(Phase4_Physics)")
sys.path.insert(0, MODEL_E_ROOT)

from predictor_v3.data_access import DatasetView          # noqa: E402
from predictor_v3.features import (assemble,              # noqa: E402
                                   load_formal_norm)
from predictor_v3 import norm_ext as ne                    # noqa: E402

NPZ_PATH = os.path.join(MODEL_E_ROOT, "datasets_v3", "formal",
                        "windows_v3_formal.npz")
MODEL_PATH = os.path.join(MODEL_E_ROOT, "experiments", "predictor_v3",
                          "confirm", "reatt", "reatt_s0.keras")


def sha256_file(path: str) -> str:
    h = hashlib.sha256()
    with open(path, "rb") as fh:
        for chunk in iter(lambda: fh.read(1 << 20), b""):
            h.update(chunk)
    return h.hexdigest()


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--voyage", default="FLTA_S5_D04001_M1")
    ap.add_argument("--anchors", type=int, default=3,
                    help="从该航次验证窗口中均匀选取的锚点数")
    ap.add_argument("--outdir", default=os.path.join(PROJ_ROOT, "softreg",
                                                     "artifacts"))
    args = ap.parse_args()

    import tensorflow as tf
    import matplotlib
    # 先导入模型自定义层模块，注册 @keras.saving.register_keras_serializable
    from predictor_v3.models import common as _m_common      # noqa: F401
    from predictor_v3.models import reat_t as _m_reatt       # noqa: F401
    from predictor_v3 import quantile as _m_quantile         # noqa: F401
    matplotlib.use("Agg")
    import matplotlib.pyplot as plt
    # macOS 中文字体（按可用性依次回退），避免图题/轴标签出现乱码方块
    from matplotlib import font_manager
    _cjk_candidates = ["PingFang SC", "Hiragino Sans GB", "Songti SC",
                       "STHeiti", "Arial Unicode MS"]
    _avail = {f.name for f in font_manager.fontManager.ttflist}
    _picked = [f for f in _cjk_candidates if f in _avail]
    if _picked:
        plt.rcParams["font.family"] = ["sans-serif"]
        plt.rcParams["font.sans-serif"] = _picked + \
            plt.rcParams["font.sans-serif"]
    plt.rcParams["axes.unicode_minus"] = False

    os.makedirs(args.outdir, exist_ok=True)

    view = DatasetView(NPZ_PATH, kind="iid_split", split="val")
    ids = view.voyage_ids
    sel = np.flatnonzero(ids == args.voyage)
    if sel.size == 0:
        cand = sorted(set(str(x) for x in np.unique(ids)))
        print(f"[ERR] 航次 {args.voyage} 不在 val 视图。可用示例：{cand[:5]}")
        return 2

    # 锚点均匀取样（按窗口在航次内的次序）
    order = sel[np.argsort(view._npz["window_index_in_voyage"][sel])]
    pick = np.unique(np.linspace(0, order.size - 1,
                                 max(1, min(args.anchors, order.size))
                                 ).round().astype(int))
    # DatasetView.window() 接收“视图内相对索引”，绝对行号须经 _index 映射
    rows_abs = order[pick]
    rows = np.searchsorted(view._index, rows_abs)
    assert np.all(view._index[rows] == rows_abs), "相对索引映射失败"

    formal_norm = load_formal_norm()
    ext = ne.load_artifact()

    model = tf.keras.models.load_model(MODEL_PATH, compile=False)

    # 逐窗口推理（单窗口 batch=1，保持可追溯）
    fig, axes = plt.subplots(len(rows), 1,
                             figsize=(8.6, 3.0 * len(rows) + 1.2),
                             squeeze=False)
    csv_rows = ["anchor_t0_s,lead_k,t_lead_s,q10_kW,q50_kW,q90_kW,actual_kW"]
    mae50_all, e300_all = [], []
    for r_i, row in enumerate(rows):
        w = view.window(int(row))
        feats = assemble({c: w["hist_raw"][None, :, i]
                          for i, c in enumerate(view.h1_channels)},
                         {c: w["kf_raw"][None, :, i]
                          for i, c in enumerate(view.kf_channels)},
                         formal_norm, ext)
        inputs = {"hist_input": feats["hist"]}
        if "kf" in feats:
            inputs["kf_input"] = feats["kf"]
        pred = np.asarray(model.predict(inputs, verbose=0), dtype=np.float64)[0]
        # pred 布局 [30,3]，末维 [q10,q50,q90]（FR-589 输出契约，
        # predictor_v3/quantile.py MonotonicQuantileTransform）
        assert pred.shape == (30, 3), f"unexpected pred shape {pred.shape}"
        q10, q50, q90 = pred[:, 0], pred[:, 1], pred[:, 2]
        y = w["y_raw"].astype(np.float64)
        t0 = w["anchor_t0_s"]
        mae50_all.append(float(np.mean(np.abs(q50 - y))))
        e300_all.append(abs(w["e300_raw"] - float(q50.sum())))

        lead = (np.arange(30) + 1) * 10.0
        ax = axes[r_i][0]
        ax.fill_between(lead, q10, q90, alpha=0.25, color="#1f77b4",
                        label="q10–q90 预测区间")
        ax.plot(lead, q50, "-", color="#1f77b4", lw=1.8, label="q50 预测")
        ax.plot(lead, y, "--", color="#d62728", lw=1.6, label="实际负荷")
        ax.set_xlabel("未来区间（s）")
        ax.set_ylabel("母线总负荷（kW）")
        ax.set_title(f"锚点 t0={t0:.0f} s（窗口 #{w['window_index_in_voyage']}）"
                     f"  q50-MAE={mae50_all[-1]:.2f} kW", fontsize=10)
        ax.grid(True, alpha=0.3)
        ax.legend(fontsize=8, loc="upper right")
        for k in range(30):
            csv_rows.append(f"{t0:.0f},{k + 1},{lead[k]:.0f},"
                            f"{q10[k]:.4f},{q50[k]:.4f},{q90[k]:.4f},{y[k]:.4f}")

    fig.suptitle(f"REAT-T 多步负荷分位数预测示例 — 航次 {args.voyage}"
                 f"（iid/val 划分，30×10 s，模型推理输出 vs 实际）",
                 fontsize=12, y=0.995)
    fig.tight_layout(rect=(0, 0, 1, 0.955))

    out_png = os.path.join(args.outdir, f"reatt_pred_{args.voyage}.png")
    out_csv = os.path.join(args.outdir, f"reatt_pred_{args.voyage}.csv")
    out_man = os.path.join(args.outdir, f"reatt_pred_{args.voyage}.manifest.json")
    fig.savefig(out_png, dpi=150)
    with open(out_csv, "w", encoding="utf-8") as fh:
        fh.write("\n".join(csv_rows) + "\n")

    manifest = {
        "schema": "softreg_reatt_traj_demo_v1",
        "model_file": os.path.relpath(MODEL_PATH, PROJ_ROOT),
        "model_sha256": sha256_file(MODEL_PATH),
        "model_role": "确认阶段 REATT seed-0（winner 架构；canonical delivery "
                      "seed index=0，FINAL_WINNER_EVIDENCE_PACKAGE.json）",
        "norm_ext_artifact": os.path.relpath(ne.ARTIFACT_PATH, PROJ_ROOT),
        "norm_ext_sha256": sha256_file(ne.ARTIFACT_PATH),
        "windows_npz": os.path.relpath(NPZ_PATH, PROJ_ROOT),
        "split": "iid/val（冻结划分，预测模型未在其上训练）",
        "voyage_id": args.voyage,
        "anchors_t0_s": [float(view._npz["anchor_t0_s"][int(r)])
                         for r in rows_abs],
        "n_windows_total_val": int(view.n_windows),
        "q50_mae_kW_per_anchor": mae50_all,
        "e300_abs_err_kWh_per_anchor": e300_all,
        "horizon": "30 × 10 s",
        "quantiles": [0.1, 0.5, 0.9],
        "tf_version": tf.__version__,
        "note": "预测输入仅含决策时刻可得的历史观测与计划/预报信息；"
                "真值仅用于事后对照作图。",
        "outputs": {"png": os.path.basename(out_png),
                    "csv": os.path.basename(out_csv)},
    }
    body = json.dumps(manifest, ensure_ascii=False, sort_keys=True).encode()
    manifest["artifact_sha256"] = hashlib.sha256(body).hexdigest()
    with open(out_man, "w", encoding="utf-8") as fh:
        json.dump(manifest, fh, ensure_ascii=False, indent=2, sort_keys=True)
        fh.write("\n")

    print(f"[OK] PNG: {out_png}")
    print(f"[OK] CSV: {out_csv}")
    print(f"[OK] manifest: {out_man}")
    print(f"[OK] anchors={manifest['anchors_t0_s']} "
          f"q50-MAE(kW)={np.round(mae50_all, 3).tolist()}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
