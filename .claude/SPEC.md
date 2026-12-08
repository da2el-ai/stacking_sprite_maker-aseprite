# stacking-sprite-maker 仕様

## やること

4方向の図（上面・正面・背面・側面）を描いた画像から、スプライトスタッキング用のスライスを作る。

- 各図の範囲で切り出したままの大きさ（余白を含む）で削り出す。絵の外接矩形で切り詰めない
- 削り出しと色付けの方法は、[sprite-stacking](https://github.com/danielwh2/sprite-stacking)（`scripts/views_to_slices.py` の `carve()`。Daniel White, MIT License）を移植したもの
  - 移植したのは削り出しと色付けだけ。色を減らす・縁取りを消す・陰影・`round`・`bevel` は入れない
- スクリプトは2つ（プロジェクトのルート）
  - `stacking_sprite_maker.py`: Python 3（Pillow・NumPy）
  - `stacking-sprite-maker.lua`: Aseprite v1.3.18.6（Lua API）
- 2つのスクリプトは、同じ入力から同じスライスを作る（ピクセル単位で一致させる）

## 大きさと座標

立体の大きさは `width`（幅）・`depth`（奥行き）・`height`（高さ）で決める。各図の大きさは次のとおり。

| 図 | 横 | 縦 | 向き |
|---|---|---|---|
| `top`（上面） | `width` | `depth` | 下が前（固定） |
| `front`（正面） | `width` | `height` | 前から見た図 |
| `back`（背面） | `width` | `height` | 後ろから見た図 |
| `side`（側面） | `depth` | `height` | 前の向きは `side_direction`（`left` / `right`） |

- 各図の位置は、左上の座標（px）で指定する
- 地面は各図（正面・背面・側面）の下端
- 図の範囲が画像（キャンバス）からはみ出していたらエラーにする
- 透明度が 0 より大きいピクセルを「ある」とみなし、削り出した後は不透明にする

## 出力

- スライスは `width × depth` px で、`height` 枚作る。上の空のスライスも含める
- スライスは常に「下が前」の向き

## 設定ファイル（`名前.stack.json`）

入力画像（Python）またはスプライト（Aseprite）と同じフォルダの「名前.stack.json」。Aseprite のスプライトシート書き出しが作る `名前.json` と重ならないように `.stack.json` にしている。

```json
{
  "width": 32,
  "depth": 32,
  "height": 32,
  "top": [32, 0],
  "front": [0, 32],
  "back": [32, 32],
  "side": [64, 32],
  "side_direction": "left"
}
```

- 項目はすべて省略できる。省略した項目は初期値を使う
- 初期値は上の例と同じ（`sample/enemy_tank.png` の並び）

## Python（`stacking_sprite_maker.py`）

```
python3 stacking_sprite_maker.py 入力.png [-o 出力.png]
  [--width N] [--depth N] [--height N]
  [--top X,Y] [--front X,Y] [--back X,Y] [--side X,Y]
  [--side-direction left|right]
```

- 値の優先順位: コマンドの指定 → `入力名.stack.json` → 初期値
- 出力はスライスを横1列に並べた PNG（左が地面）。省略時は `入力名_slices.png`
- 誤りがあれば、メッセージを出して終了コード 1 で終わる

## Aseprite（`stacking-sprite-maker.lua`）

### ダイアログ（項目名は英語）

| 項目 | 種類 | 値 |
|---|---|---|
| `slices` | 表示のみ | Aseprite のスライスを使うかどうか（スライスが1つ以上あるときだけ表示） |
| `width` / `depth` / `height` | 数値 | 立体の大きさ |
| `top` / `front` / `back` / `side` | 数値 × 2 | 各図の左上の X・Y |
| `side_direction` | ドロップダウン | `left` / `right` |
| `make_json` | チェック | `スプライト名.stack.json` を書き出すか |
| `mode` | ドロップダウン | `frame` / `layer` |

### 値の決め方

優先順位は次のとおり。

1. Aseprite のスライス `top` / `front` / `back` / `side`
   - 4つそろっているときだけ使う。位置と `width` / `depth` / `height` をスライスの範囲から取る
   - 使うときは、ダイアログの位置と大きさの欄を入力できない状態にする
   - 4つの大きさが合わないとき（上の表と違うとき）はエラーにする
   - 一部しかないときは使わず、ないスライスの名前をダイアログに表示する
2. `スプライト名.stack.json`（スプライトを保存しているときだけ）
3. 前回の値（`app.fs.userConfigPath` の `stacking-sprite-maker.ini`）。json があるときは使わない
4. 初期値

- `make_json` と `mode` は json に入らないので、いつも前回の値を使う（初回は オフ・`frame`）
- OK を押したときの値を前回の値として保存する

### 対象のレイヤー

- 対象はタイムラインで選んだレイヤー（範囲選択がなければ今のレイヤー）。今のフレームの絵を合成して使う
- 非表示のレイヤー・グループ、親のグループが非表示のレイヤーは、非表示のまま（描かずに）合成する
- グループは中身を合成する。グループと、その中のレイヤーを両方選んだときは、グループだけを使う
- レイヤーとセルの不透明度、ブレンドモードを反映する
- このスクリプトが作るレイヤー（`slices`・`slice_数字`）は対象にしない
- RGB のスプライトだけに対応する。インデックス・グレースケールのレイヤー画像は、合成のときに RGB に変換する
- タイルマップレイヤーはタイルを並べて描く。タイルの反転フラグは扱わない

### 出力（`mode`）

- `frame`: 新しいレイヤー `slices` を1枚作り、今のフレームから順にスライスを描く（地面が今のフレーム）
  - フレームが足りなければ、後ろに空のフレームを追加する
- `layer`: `slice_0`（地面）〜 `slice_(height-1)` のレイヤーを作り、今のフレームに描く。`slice_0` が一番下
- どちらも、選んだレイヤーのうち一番上のもののすぐ上（同じ親の中）に作る
- 同じ名前のレイヤーがすでにあれば、グループの中も含めて消してから作る（`layer` では `slice_数字` をすべて消す）
- スライスはキャンバスの左上 (0,0) に描く。何もないスライスはセルを作らない
- 変更は1回の Undo で取り消せるようにまとめる

### json の書き出し

- `make_json` がオンのとき、使った値を `スプライト名.stack.json` に書き出す（上書き）
- スプライトを保存していないときは書き出さず、そのことを知らせる

### コマンドラインからの実行

- UI がないとき（`aseprite -b`）はダイアログを出さず、決めた値でそのまま実行する。メッセージは標準出力に出す
- `--script-param mode=frame|layer`、`--script-param make_json=true|false` で指定できる
- 動作確認のためのもの

## 実装方針

- 元の画像は変更しない（Aseprite では新しいレイヤーとフレームを足すだけ）
- 削り出しの処理を変えるときは、Python と Lua の両方を直し、同じ入力で結果が一致することを確かめる
- 仕様を変えたときは、README.md（英語）と README_ja.md にも反映する
