#!/usr/bin/env python3
"""stacking_sprite_maker.py

4方向の図（上面・正面・背面・側面）から、スプライトスタッキング用のスライスを作る。
各図はキャンバス上の座標で指定し、余白も含めた大きさ（width × depth × height）で削り出す。

削り出しと色付けの方法は sprite-stacking（Daniel White, MIT License）の
views_to_slices.py の carve() を移植したもの。
https://github.com/danielwh2/sprite-stacking
"""

from __future__ import annotations

import argparse
import json
import sys
from pathlib import Path

import numpy as np
from PIL import Image

# 初期値（json もコマンドの指定もないときに使う）
DEFAULTS = {
  "width": 32,
  "depth": 32,
  "height": 32,
  "top": [32, 0],
  "front": [0, 32],
  "back": [32, 32],
  "side": [64, 32],
  "side_direction": "left",
}
VIEWS = ("top", "front", "back", "side")
SIDE_DIRECTIONS = ("left", "right")


class ParamError(Exception):
  """設定や入力画像の誤り"""


# ----------------------------------------
# 設定
# ----------------------------------------

def json_path_for(image_path: Path) -> Path:
  """入力画像と同じ名前の設定ファイル（名前.stack.json）"""
  return image_path.with_name(image_path.stem + ".stack.json")


def parse_point(text: str) -> list[int]:
  """"X,Y" を [X, Y] にする"""
  parts = text.split(",")
  if len(parts) != 2:
    raise argparse.ArgumentTypeError(f"X,Y の形で指定してください: {text}")
  try:
    return [int(parts[0]), int(parts[1])]
  except ValueError:
    raise argparse.ArgumentTypeError(f"X,Y は整数で指定してください: {text}") from None


def load_json(path: Path) -> dict:
  """設定ファイルを読む。知らないキーは無視する"""
  try:
    data = json.loads(path.read_text(encoding="utf-8"))
  except (OSError, json.JSONDecodeError) as e:
    raise ParamError(f"json を読めません: {path}（{e}）") from None
  if not isinstance(data, dict):
    raise ParamError(f"json の形が違います: {path}")
  return {k: v for k, v in data.items() if k in DEFAULTS}


def validate_params(params: dict) -> dict:
  """値の型と範囲を確かめ、整えた値を返す"""
  result = {}
  for key in ("width", "depth", "height"):
    value = params[key]
    if isinstance(value, bool) or not isinstance(value, int) or value < 1:
      raise ParamError(f"{key} は 1 以上の整数にしてください: {value!r}")
    result[key] = value
  for key in VIEWS:
    value = params[key]
    if (
      not isinstance(value, (list, tuple))
      or len(value) != 2
      or not all(isinstance(v, int) and not isinstance(v, bool) for v in value)
    ):
      raise ParamError(f"{key} は [X, Y] の形にしてください: {value!r}")
    result[key] = [value[0], value[1]]
  if params["side_direction"] not in SIDE_DIRECTIONS:
    raise ParamError(f"side_direction は left か right にしてください: {params['side_direction']!r}")
  result["side_direction"] = params["side_direction"]
  return result


def view_rects(params: dict) -> dict[str, tuple[int, int, int, int]]:
  """各図の範囲 (x, y, 幅, 高さ) を返す"""
  w, d, h = params["width"], params["depth"], params["height"]
  sizes = {"top": (w, d), "front": (w, h), "back": (w, h), "side": (d, h)}
  return {k: (params[k][0], params[k][1], *sizes[k]) for k in VIEWS}


# ----------------------------------------
# 削り出し
# ----------------------------------------

def edge_row(view: np.ndarray, row: int, length: int) -> np.ndarray | None:
  """図の row 行目の色を、絵のある範囲に収めて length 個並べる（行が空なら None）"""
  xs = np.nonzero(view[row, :, 3])[0]
  if len(xs) == 0:
    return None
  idx = np.clip(np.arange(length), int(xs[0]), int(xs[-1]))
  return view[row, idx, :3]


def carve(top: np.ndarray, side: np.ndarray, front: np.ndarray, back: np.ndarray) -> np.ndarray:
  """4つの図からスライスを削り出す

  top  : [depth, width, 4]  上面。下（行の最後）が前
  side : [height, depth, 4] 側面。右（列の最後）が前になるように向きをそろえたもの
  front: [height, width, 4] 正面
  back : [height, width, 4] 背面。左右を反転して上面の x にそろえたもの
  戻り値: [height, depth, width, 4]。z = 0 が地面
  """
  L, W = top.shape[:2]
  H = side.shape[0]

  # どの図からも隠れていない位置だけを残す（visual hull）
  top_mask = top[..., 3] > 0
  occ = np.zeros((H, L, W), dtype=bool)
  for z in range(H):
    r = H - 1 - z
    along = side[r, :, 3] > 0
    across = (front[r, :, 3] > 0) | (back[r, :, 3] > 0)
    occ[z] = top_mask & along[:, None] & across[None, :]

  vol = np.zeros((H, L, W, 4), dtype=np.uint8)
  covered = np.zeros((L, W), dtype=bool)
  ix = np.arange(W)[None, :].repeat(L, 0)
  iy = np.arange(L)[:, None].repeat(W, 1)
  top_rgb = top[..., :3]

  # 上のスライスから順に色を決める
  for z in range(H - 1, -1, -1):
    r = H - 1 - z
    above = covered.copy()
    o = occ[z]
    covered |= o
    if not o.any():
      continue

    # 外側までの距離（左・右・奥・前）。一番近い面の図の色を使う
    d = np.stack([
      ix - np.maximum.accumulate(np.where(~o, ix, -1), axis=1),
      np.minimum.accumulate(np.where(~o, ix, W)[:, ::-1], axis=1)[:, ::-1] - ix,
      iy - np.maximum.accumulate(np.where(~o, iy, -1), axis=0),
      np.minimum.accumulate(np.where(~o, iy, L)[::-1], axis=0)[::-1] - iy,
    ])
    face, depth = d.argmin(0), d.min(0)

    # 2px 以内（斜めも含む）に上のスライスがあるか。図どうしの色の境目は 1〜2px ずれるため
    pad_a = np.pad(above, 2)
    near_above = np.zeros_like(above)
    for dy in range(5):
      for dx in range(5):
        near_above |= pad_a[dy:dy + L, dx:dx + W]

    is_steep_step = (~above) & (depth <= 2) & near_above
    use_top = (~above) & (~is_steep_step)
    if z + 1 < H:
      use_above = above & (depth > 2) & (vol[z + 1, :, :, 3] > 0)
    else:
      use_above = np.zeros((L, W), dtype=bool)

    side_row = edge_row(side, r, L)
    back_row = edge_row(back, r, W)
    front_row = edge_row(front, r, W)

    edge_rgb = top_rgb.copy()
    if side_row is not None:
      m = face < 2
      edge_rgb[m] = np.broadcast_to(side_row[:, None, :], (L, W, 3))[m]
    if back_row is not None:
      m = face == 2
      edge_rgb[m] = np.broadcast_to(back_row[None, :, :], (L, W, 3))[m]
    if front_row is not None:
      m = face > 2
      edge_rgb[m] = np.broadcast_to(front_row[None, :, :], (L, W, 3))[m]

    slice_rgb = np.where(use_top[..., None], top_rgb, edge_rgb)
    if z + 1 < H:
      slice_rgb = np.where(use_above[..., None], vol[z + 1, :, :, :3], slice_rgb)

    vol[z, o, :3] = slice_rgb[o]
    vol[z, o, 3] = 255
  return vol


def make_slices(sheet: np.ndarray, params: dict) -> np.ndarray:
  """画像（[高さ, 幅, 4]）からスライスを作り、横1列に並べた画像を返す"""
  ih, iw = sheet.shape[:2]
  views = {}
  for key, (x, y, w, h) in view_rects(params).items():
    if x < 0 or y < 0 or x + w > iw or y + h > ih:
      raise ParamError(
        f"{key} の範囲 ({x}, {y}, {w}x{h}) が画像 ({iw}x{ih}) からはみ出しています"
      )
    views[key] = sheet[y:y + h, x:x + w]

  # 側面は「右が前」に、背面は左右を反転して上面の x にそろえる
  side = views["side"][:, ::-1] if params["side_direction"] == "left" else views["side"]
  back = views["back"][:, ::-1]
  vol = carve(views["top"], side, views["front"], back)

  # 地面のスライスを左にして横に並べる
  H, L, W = vol.shape[:3]
  return vol.transpose(1, 0, 2, 3).reshape(L, H * W, 4)


# ----------------------------------------
# メイン
# ----------------------------------------

def build_parser() -> argparse.ArgumentParser:
  p = argparse.ArgumentParser(
    description="4方向の図から、余白を含めたスプライトスタッキング用のスライスを作る",
  )
  p.add_argument("input", type=Path, help="4方向の図を含む PNG")
  p.add_argument("-o", "--output", type=Path, help="出力する PNG（省略時は 入力名_slices.png）")
  p.add_argument("--width", type=int, help="幅（px）")
  p.add_argument("--depth", type=int, help="奥行き（px）")
  p.add_argument("--height", type=int, help="高さ（px）。スライスの枚数になる")
  for key, label in (("top", "上面"), ("front", "正面"), ("back", "背面"), ("side", "側面")):
    p.add_argument(f"--{key}", type=parse_point, metavar="X,Y", help=f"{label}の左上の座標")
  p.add_argument("--side-direction", choices=SIDE_DIRECTIONS, help="側面の図で前がある向き")
  return p


def main() -> int:
  args = build_parser().parse_args()
  try:
    if not args.input.is_file():
      raise ParamError(f"入力ファイルがありません: {args.input}")

    # 初期値 → json → コマンドの指定 の順に上書きする
    params = dict(DEFAULTS)
    jpath = json_path_for(args.input)
    if jpath.is_file():
      params.update(load_json(jpath))
      print(f"json: {jpath}")
    for key in ("width", "depth", "height", *VIEWS, "side_direction"):
      value = getattr(args, key)
      if value is not None:
        params[key] = value
    params = validate_params(params)

    sheet = np.array(Image.open(args.input).convert("RGBA"))
    strip = make_slices(sheet, params)
  except ParamError as e:
    print(f"エラー: {e}", file=sys.stderr)
    return 1

  output = args.output or args.input.with_name(args.input.stem + "_slices.png")
  Image.fromarray(strip).save(output)
  w, d, h = params["width"], params["depth"], params["height"]
  print(f"{h} 枚 × {w}x{d} px -> {output}")
  return 0


if __name__ == "__main__":
  sys.exit(main())
