#!/usr/bin/env python3
"""
CalorieK (Dralkh/CalorieK) -> Core ML (.mlpackage), with PyTorch <-> Core ML parity checks.

Reproducible pipeline (PRD phase 2):
  1. download the official checkpoint at a pinned revision
  2. rebuild SigLIP2-base vision tower + NutritionHead exactly as in the model card
  3. load the official weights (strict) and run the *reference* pipeline from the card
     (AutoImageProcessor + pooler_output + head) on reference images
  4. build a trace-friendly copy (attention pooling written with plain ops, eager attention)
     and check it matches the reference bit-for-bit (float32 tolerance)
  5. trace + convert to an ML Program with the SigLIP normalisation baked in (ImageType)
  6. on macOS: run Core ML on the same images and compare with PyTorch
  7. write parity reports + reference files used by tools/swift_parity_check.swift

Output order is preserved: [calories_kcal, mass_g, protein_g, carbohydrate_g, fat_g].
No output transformation is applied (the model outputs raw units after softplus).

Usage (macOS for steps 6-7, any OS for conversion):
  python -I ml/convert_caloriek.py --out ml/build --hf-samples 8
"""
from __future__ import annotations

import argparse
import hashlib
import io
import json
import math
import platform
import random
import sys
import time
import urllib.request
from pathlib import Path

import numpy as np
import torch
import torch.nn as nn
import torch.nn.functional as F
from PIL import Image

REPO_ID = "Dralkh/CalorieK"
REPO_REVISION = "9049a8f95e55334bcbecbc0de82d04cb21668a39"  # 2026-07-13, corrected-labels retrain
CHECKPOINT = "caloriek.pt"
BASE_MODEL = "google/siglip2-base-patch16-224"
IMAGE_SIZE = 224
OUTPUTS = ["calories_kcal", "mass_g", "protein_g", "carbohydrate_g", "fat_g"]
INTERVAL_90_KCAL = 118.95077547851565  # calibration.json
DATASET_ROWS_API = (
    "https://datasets-server.huggingface.co/rows?dataset=pinkieseb/nutrition_dataset"
    "&config=default&split=train&offset={offset}&length=1"
)
DATASET_SIZE = 266111


# --------------------------------------------------------------------------------------
# Model, exactly as in the model card (MIT, Dralkh/CalorieK)
# --------------------------------------------------------------------------------------
class NutritionHead(nn.Module):
    def __init__(self, input_dim: int = 768):
        super().__init__()
        self.net = nn.Sequential(
            nn.LayerNorm(input_dim), nn.Linear(input_dim, 768), nn.GELU(), nn.Dropout(.15),
            nn.Linear(768, 256), nn.GELU(), nn.Dropout(.10), nn.Linear(256, 5))

    def forward(self, x):
        return F.softplus(self.net(x))


# --------------------------------------------------------------------------------------
# Trace-friendly copy of SigLIP's attention pooling head (same weights, plain ops).
# nn.MultiheadAttention can trace into fused kernels depending on the torch version;
# writing it out keeps the converted graph to matmul/softmax that Core ML supports everywhere.
# --------------------------------------------------------------------------------------
class ExplicitAttentionPool(nn.Module):
    def __init__(self, siglip_head: nn.Module):
        super().__init__()
        mha = siglip_head.attention
        e = mha.embed_dim
        self.num_heads = mha.num_heads
        self.head_dim = e // mha.num_heads
        w, b = mha.in_proj_weight.detach(), mha.in_proj_bias.detach()
        self.q, self.k, self.v, self.o = (nn.Linear(e, e) for _ in range(4))
        for i, lin in enumerate((self.q, self.k, self.v)):
            lin.weight.data.copy_(w[i * e:(i + 1) * e])
            lin.bias.data.copy_(b[i * e:(i + 1) * e])
        self.o.weight.data.copy_(mha.out_proj.weight.detach())
        self.o.bias.data.copy_(mha.out_proj.bias.detach())
        self.probe = nn.Parameter(siglip_head.probe.detach().clone())
        self.layernorm = siglip_head.layernorm
        self.mlp = siglip_head.mlp

    def forward(self, x):  # x: [B, N, E] (post_layernorm hidden states)
        b, n, e = x.shape
        h, d = self.num_heads, self.head_dim
        q = self.q(self.probe.expand(b, -1, -1)).reshape(b, 1, h, d).transpose(1, 2)  # B,h,1,d
        k = self.k(x).reshape(b, n, h, d).transpose(1, 2)                              # B,h,N,d
        v = self.v(x).reshape(b, n, h, d).transpose(1, 2)
        attn = torch.softmax(torch.matmul(q, k.transpose(-1, -2)) * (1.0 / math.sqrt(d)), dim=-1)
        out = torch.matmul(attn, v).transpose(1, 2).reshape(b, 1, e)
        out = self.o(out)
        out = out + self.mlp(self.layernorm(out))
        return out[:, 0]


class _SkipHead(nn.Module):
    """Replaces the vision model's own pooling head in the traced copy (we pool explicitly)."""

    def forward(self, hidden_state, *args, **kwargs):
        return hidden_state[:, 0]


class CalorieKForCoreML(nn.Module):
    """pixel_values in [-1, 1], [1,3,224,224] -> nutrition [1,5]"""

    def __init__(self, vision, pool, head):
        super().__init__()
        self.vision, self.pool, self.head = vision, pool, head

    def forward(self, pixel_values):
        hidden = self.vision(pixel_values=pixel_values).last_hidden_state
        return self.head(self.pool(hidden))


# --------------------------------------------------------------------------------------
def sha256(path: Path) -> str:
    h = hashlib.sha256()
    with open(path, "rb") as f:
        for chunk in iter(lambda: f.read(1 << 20), b""):
            h.update(chunk)
    return h.hexdigest()


def load_checkpoint(path: Path, trust_pickle: bool) -> dict:
    try:
        return torch.load(path, map_location="cpu", weights_only=True)
    except Exception as e:  # noqa: BLE001
        if not trust_pickle:
            sys.exit(
                f"[stop] {path.name} cannot be loaded with weights_only=True ({type(e).__name__}: {e}).\n"
                "       The official card loads it with weights_only=False (full pickle).\n"
                "       Re-run with --trust-pickle once you accept executing that pickle from "
                f"{REPO_ID}@{REPO_REVISION[:8]}."
            )
        print("[warn] loading full pickle (--trust-pickle)")
        return torch.load(path, map_location="cpu", weights_only=False)


def build_models(ckpt: dict):
    from transformers import SiglipVisionModel

    vision = SiglipVisionModel.from_pretrained(BASE_MODEL, attn_implementation="eager")
    head = NutritionHead()
    # The official checkpoint stores the *inner* transformer's state dict (keys "embeddings.*",
    # "encoder.*", "post_layernorm.*", "head.*"), i.e. SiglipVisionModel.vision_model, without the
    # "vision_model." prefix. Load it where it belongs, strictly (every key must match).
    vision_state = ckpt["vision_state"]
    prefixed = all(k.startswith("vision_model.") for k in vision_state)
    target = vision if prefixed else vision.vision_model
    target.load_state_dict(vision_state, strict=True)
    head.load_state_dict(ckpt["head_state"], strict=True)
    print(f"[ok] vision_state: {len(vision_state)} tensors into "
          f"{'SiglipVisionModel' if prefixed else 'SiglipVisionModel.vision_model'}; "
          f"head_state: {len(ckpt['head_state'])} tensors")
    vision.eval()
    head.eval()
    return vision, head


def fetch_hf_samples(n: int, dest: Path, seed: int) -> list[Path]:
    """A few public Nutrition5k frames (for parity only; labels in that dataset are noisy)."""
    rng = random.Random(seed)
    out = []
    for i in range(n):
        offset = rng.randrange(DATASET_SIZE)
        p = dest / f"n5k_{offset:06d}.png"
        if not p.exists():
            with urllib.request.urlopen(DATASET_ROWS_API.format(offset=offset), timeout=60) as r:
                row = json.load(r)["rows"][0]["row"]
            with urllib.request.urlopen(row["image"]["src"], timeout=60) as r:
                Image.open(io.BytesIO(r.read())).convert("RGB").save(p)
            time.sleep(0.5)  # be polite
        out.append(p)
    return out


def _gradient(w: int, h: int) -> np.ndarray:
    gx, gy = np.meshgrid(np.linspace(0, 255, w), np.linspace(0, 255, h))
    return np.stack([gx, gy, np.full((h, w), 128.0)], -1).astype(np.uint8)


def synthetic_images(dest: Path) -> list[Path]:
    """Deterministic edge cases: non-square, flat colour, noise. Parity only."""
    rng = np.random.default_rng(17)
    specs = {
        "synthetic_noise_640x480": rng.integers(0, 256, (480, 640, 3), dtype=np.uint8),
        "synthetic_gradient_300x900": _gradient(300, 900),
        "synthetic_flat_224": np.full((224, 224, 3), (200, 120, 40), dtype=np.uint8),
    }
    paths = []
    for name, arr in specs.items():
        p = dest / f"{name}.png"
        Image.fromarray(arr).save(p)
        paths.append(p)
    return paths


def collect_images(args, work: Path) -> list[Path]:
    images_dir = work / "images"
    images_dir.mkdir(parents=True, exist_ok=True)
    paths = synthetic_images(images_dir)
    if args.hf_samples > 0:
        try:
            paths += fetch_hf_samples(args.hf_samples, images_dir, args.seed)
        except Exception as e:  # noqa: BLE001
            print(f"[warn] could not fetch dataset samples: {e}")
    if args.images:
        for src in sorted(Path(args.images).iterdir()):
            if src.suffix.lower() in {".jpg", ".jpeg", ".png", ".webp"}:
                p = images_dir / f"user_{src.stem}.png"
                Image.open(src).convert("RGB").save(p)  # decoded once, stored lossless
                paths.append(p)
    return paths


def pil_resize_224(img: Image.Image) -> Image.Image:
    # Same as SiglipImageProcessor: size 224x224, resample=2 (BILINEAR), no crop.
    return img.resize((IMAGE_SIZE, IMAGE_SIZE), resample=Image.BILINEAR)


def to_pixel_values(img224: Image.Image) -> torch.Tensor:
    a = np.asarray(img224, dtype=np.float32) / 255.0
    a = (a - 0.5) / 0.5
    return torch.from_numpy(a).permute(2, 0, 1).unsqueeze(0)


def fmt(v):
    return [float(x) for x in v]


def short(v):
    return [round(float(x), 1) for x in v] if v is not None else "-"


# --------------------------------------------------------------------------------------
def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--out", default="ml/build")
    ap.add_argument("--revision", default=REPO_REVISION)
    ap.add_argument("--images", help="folder of your own meal photos to include in parity tests")
    ap.add_argument("--hf-samples", type=int, default=8)
    ap.add_argument("--seed", type=int, default=17)
    ap.add_argument("--precision", choices=["fp16", "fp32", "both"], default="both")
    ap.add_argument("--trust-pickle", action="store_true")
    ap.add_argument("--max-fp32-abs-kcal", type=float, default=1.0)
    ap.add_argument("--max-fp16-abs-kcal", type=float, default=10.0)
    args = ap.parse_args()

    from huggingface_hub import hf_hub_download
    from transformers import AutoImageProcessor

    out = Path(args.out)
    parity_dir = out / "parity"
    (parity_dir / "resized").mkdir(parents=True, exist_ok=True)
    torch.manual_seed(args.seed)

    # 1-3. official weights + reference pipeline ---------------------------------------
    ckpt_path = Path(hf_hub_download(REPO_ID, CHECKPOINT, revision=args.revision))
    ckpt_sha = sha256(ckpt_path)
    print(f"[ok] checkpoint {ckpt_path.name} sha256={ckpt_sha}")
    ckpt = load_checkpoint(ckpt_path, args.trust_pickle)
    print(f"[ok] checkpoint keys: {sorted(ckpt.keys())}")
    vision, head = build_models(ckpt)
    n_params = sum(p.numel() for p in vision.parameters()) + sum(p.numel() for p in head.parameters())
    print(f"[ok] weights loaded strictly, {n_params / 1e6:.1f}M parameters")

    processor = AutoImageProcessor.from_pretrained(BASE_MODEL)
    images = collect_images(args, parity_dir)
    print(f"[ok] {len(images)} reference images")

    reference = []
    with torch.inference_mode():
        for p in images:
            img = Image.open(p).convert("RGB")
            pv_card = processor(images=img, return_tensors="pt").pixel_values
            o = vision(pixel_values=pv_card)
            feats = o.pooler_output if o.pooler_output is not None else o.last_hidden_state[:, 0]
            ref = head(feats.float())[0]

            img224 = pil_resize_224(img)
            img224.save(parity_dir / "resized" / p.name)
            pv_ours = to_pixel_values(img224)
            pre_diff = float((pv_ours - pv_card).abs().max())
            reference.append({"name": p.name, "torch": fmt(ref), "preprocess_max_abs_diff": pre_diff})
    worst_pre = max(r["preprocess_max_abs_diff"] for r in reference)
    print(f"[ok] our preprocessing vs SiglipImageProcessor: max |diff| = {worst_pre:.2e}")
    if worst_pre > 1e-5:
        sys.exit("[fail] preprocessing does not match the official processor")

    # 4. trace-friendly copy, checked against the reference -----------------------------
    conv_vision = vision  # same object, own head swapped after the reference pass
    pool = ExplicitAttentionPool(vision.vision_model.head)
    conv_vision.vision_model.head = _SkipHead()
    model = CalorieKForCoreML(conv_vision, pool, head).eval()
    with torch.inference_mode():
        worst = 0.0
        for r in reference:
            img224 = Image.open(parity_dir / "resized" / r["name"]).convert("RGB")
            y = model(to_pixel_values(img224))[0]
            worst = max(worst, float((y - torch.tensor(r["torch"])).abs().max()))
    print(f"[ok] export graph vs card pipeline: max |diff| = {worst:.2e}")
    if worst > 1e-3:
        sys.exit("[fail] trace-friendly graph diverges from the reference pipeline")

    # 5. convert --------------------------------------------------------------------------
    import coremltools as ct

    example = to_pixel_values(pil_resize_224(Image.open(images[0]).convert("RGB")))
    traced = torch.jit.trace(model, example, strict=False)
    precisions = ["fp32", "fp16"] if args.precision == "both" else [args.precision]
    packages = {}
    for prec in precisions:
        t0 = time.time()
        ml = ct.convert(
            traced,
            convert_to="mlprogram",
            minimum_deployment_target=ct.target.iOS17,
            compute_precision=ct.precision.FLOAT16 if prec == "fp16" else ct.precision.FLOAT32,
            inputs=[ct.ImageType(name="image", shape=(1, 3, IMAGE_SIZE, IMAGE_SIZE),
                                 scale=1.0 / 127.5, bias=[-1.0, -1.0, -1.0],
                                 color_layout=ct.colorlayout.RGB)],
            outputs=[ct.TensorType(name="nutrition")],
        )
        ml.author = "Dralkh (CalorieK, MIT) — converted with coremltools"
        ml.license = "MIT"
        ml.short_description = ("CalorieK: SigLIP2-base + regression head. Output nutrition[1,5] = "
                                "[calories_kcal, mass_g, protein_g, carbohydrate_g, fat_g], raw units, estimate.")
        ml.version = f"{args.revision[:8]}-{prec}"
        ml.user_defined_metadata.update({
            "outputs_order": ",".join(OUTPUTS),
            "interval_90_radius_kcal": f"{INTERVAL_90_KCAL:.2f}",
            "source_repo": REPO_ID,
            "source_revision": args.revision,
            "checkpoint_sha256": ckpt_sha,
            "preprocessing": "RGB, resize 224x224 PIL bilinear antialiased (no crop), x/127.5-1 (in model)",
            "precision": prec,
        })
        path = out / f"CalorieK_{prec}.mlpackage"
        ml.save(str(path))
        packages[prec] = path
        print(f"[ok] saved {path} ({time.time() - t0:.0f}s)")

    # 6. Core ML predictions (macOS only) -------------------------------------------------
    report = {
        "repo": REPO_ID, "revision": args.revision, "checkpoint_sha256": ckpt_sha,
        "outputs_order": OUTPUTS, "torch": torch.__version__, "coremltools": ct.__version__,
        "host": platform.platform(), "preprocess_max_abs_diff": worst_pre, "images": reference,
        "summary": {},
    }
    failed = False
    if platform.system() != "Darwin":
        print("[skip] Core ML prediction needs macOS; parity not measured on this host")
    else:
        units = {"cpu": ct.ComputeUnit.CPU_ONLY, "all": ct.ComputeUnit.ALL}
        for prec, path in packages.items():
            for uname, cu in units.items():
                key = f"coreml_{prec}_{uname}"
                m = ct.models.MLModel(str(path), compute_units=cu)
                diffs = []
                for r in reference:
                    img224 = Image.open(parity_dir / "resized" / r["name"]).convert("RGB")
                    y = np.asarray(m.predict({"image": img224})["nutrition"]).reshape(-1)
                    r[key] = fmt(y)
                    diffs.append(np.abs(y - np.asarray(r["torch"])))
                d = np.stack(diffs)
                report["summary"][key] = {
                    "max_abs_diff_per_output": dict(zip(OUTPUTS, [round(x, 4) for x in fmt(d.max(0))])),
                    "mean_abs_diff_per_output": dict(zip(OUTPUTS, [round(x, 4) for x in fmt(d.mean(0))])),
                }
                kcal = float(d[:, 0].max())
                limit = args.max_fp32_abs_kcal if prec == "fp32" else args.max_fp16_abs_kcal
                ok = kcal <= limit
                failed |= not ok
                print(f"[{'ok' if ok else 'FAIL'}] {key}: max |Δkcal| = {kcal:.3f} (limit {limit})")

    # 7. reports ----------------------------------------------------------------------------
    (parity_dir / "reference.json").write_text(json.dumps(report, indent=2))
    lines = [f"# CalorieK parity report\n",
             f"- source: `{REPO_ID}@{args.revision}` · checkpoint sha256 `{ckpt_sha}`",
             f"- torch {torch.__version__} · coremltools {ct.__version__} · {platform.platform()}",
             f"- preprocessing vs official SiglipImageProcessor: max |diff| {worst_pre:.2e}\n",
             "| image | PyTorch [kcal, g, P, C, F] | " + " | ".join(report["summary"].keys()) + " |",
             "| --- | --- | " + " | ".join("---" for _ in report["summary"]) + " |"]
    for r in reference:
        cols = [str(short(r.get(k))) for k in report["summary"]]
        lines.append(f"| {r['name']} | {short(r['torch'])} | " + " | ".join(cols) + " |")
    lines.append("\n## Max |diff| vs PyTorch\n")
    for k, s in report["summary"].items():
        lines.append(f"- **{k}**: {s['max_abs_diff_per_output']}")
    (parity_dir / "PARITY.md").write_text("\n".join(lines) + "\n")
    print(f"[ok] reports in {parity_dir}")
    sys.exit(1 if failed else 0)


def _gh_error(title: str, message: str) -> None:
    """Surface the failure as a GitHub Actions annotation (visible without opening the log)."""
    msg = message[-4000:].replace("%", "%25").replace("\r", "").replace("\n", "%0A")
    print(f"::error title={title}::{msg}", flush=True)


if __name__ == "__main__":
    import traceback

    try:
        main()
    except SystemExit as e:
        if isinstance(e.code, str):
            _gh_error("convert_caloriek stopped", e.code)
        elif e.code not in (0, None):
            _gh_error("convert_caloriek failed", f"exit code {e.code} (parity limits exceeded? see PARITY.md)")
        raise
    except BaseException:
        _gh_error("convert_caloriek crashed", traceback.format_exc())
        raise
