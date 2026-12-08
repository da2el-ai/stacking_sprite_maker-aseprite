# Stacking Sprite Maker

<img src="./image/screen.png" alt="">

English | [日本語](README_ja.md)

Scripts that turn four orthographic views (top, front, back, side) into slices for sprite stacking. There is a Python version and an Aseprite version.

## Features

- Slices keep the **full size including empty space** instead of being trimmed to the drawing's bounding box. The rotation centre stays put when you switch frames for transformations or animations.
- Width, depth and height are set separately, so tall, thin shapes such as a yacht work too.
- The Python and Aseprite versions produce identical slices from the same input.

## Drawing the views

| View | Size (W × H) | Orientation |
|---|---|---|
| Top | width × depth | front points down |
| Front | width × height | seen from the front |
| Back | width × height | seen from behind |
| Side | depth × height | front points left (or right) |

- The four views can be anywhere on one image. Each one is located by its top-left coordinate.
- The ground is the bottom edge of the front, back and side views.
- Keep positions consistent between views. For example, the left/right position of the top view must match the front view.

The output is `height` slices of `width × depth` px. Slices face front-down, and the ground slice is on the left (or at the bottom).

## Settings file (`<image-name>.stack.json`)

If `<image-name>.stack.json` sits next to the image, its values are used.

For the Aseprite version, setting positions with Aseprite slices is easier and recommended.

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

| Key | Meaning |
|---|---|
| `width` / `depth` / `height` | Width, depth and height in px. The height is the number of slices |
| `top` / `front` / `back` / `side` | Top-left coordinate `[X, Y]` of each view |
| `side_direction` | Which way the front faces in the side view: `left` / `right` |

Keys you leave out take the values shown above.

## Python version

Requires Python 3 with Pillow and NumPy.

```bash
pip install pillow numpy
python3 stacking_sprite_maker.py <input>.png [-o <output>.png] [options]
```

| Option | Meaning |
|---|---|
| `-o`, `--output` | Output PNG. Defaults to `<input-name>_slices.png` |
| `--width` / `--depth` / `--height` | Width, depth and height |
| `--top` / `--front` / `--back` / `--side` | Top-left coordinate of each view (`X,Y`) |
| `--side-direction` | `left` / `right` |

Values come from the options first, then `<image-name>.stack.json`, then the defaults. The output is a PNG with the slices in one row, ground on the left.

## Aseprite version

Tested with Aseprite v1.3.18.6.

### Install

1. Download `stacking-sprite-maker.lua`.
2. In Aseprite, choose `File > Scripts > Open Scripts Folder`.
3. Put `stacking-sprite-maker.lua` in that folder.
4. Choose `File > Scripts > Rescan Scripts Folder`.

### Usage

1. In the timeline, select the layers that hold the four views. Several layers are merged.
2. Choose `File > Scripts > stacking-sprite-maker`.
3. Adjust the settings and press OK.

Note: setting positions with Aseprite slices (see below) is recommended.

| Field | Meaning |
|---|---|
| `width` / `depth` / `height` | Width, depth and height |
| `top` / `front` / `back` / `side` | Top-left X and Y of each view |
| `side_direction` | Which way the front faces in the side view: `left` / `right` |
| `make_json` | Writes the values used to `<sprite-name>.stack.json` (only when the sprite has been saved) |
| `mode` | Output: `frame` / `layer` |

| `mode` | Output |
|---|---|
| `frame` | Creates a `slices` layer and draws the slices from the current frame onward. Adds frames if needed |
| `layer` | Creates `slice_0` (ground) and up, and draws them on the current frame |

- The new layers are placed just above the topmost selected layer. Slices are drawn at the top-left of the canvas.
- Running it again deletes the `slices` or `slice_<N>` layers it made before and recreates them.
- One Undo reverts the whole change.

### Using Aseprite slices for positions

- If the sprite has slices named `top`, `front`, `back` and `side`, their bounds supply the positions and the width, depth and height.
- The position and size fields in the dialog are then disabled.
- If any of the four is missing, the slices are not used.

### Where values come from

In this order:

1. Aseprite slices
2. `<sprite-name>.stack.json`
3. The last values used (when there is no json)
4. Defaults

### Details

- Hidden layers and groups stay hidden when merging (what you see is what is used).
- Layer and cel opacity and blend modes are applied.
- Only RGB sprites are supported.
- Flipped tiles in tilemap layers are not supported.

## Notes

- The first run may ask for file access permission. It is for the settings file that stores the last values (`stacking-sprite-maker.ini` in Aseprite's user config folder) and for reading and writing the json.
- The shape is the intersection of the four views (visual hull), so hollows that no view can see get filled.
- 1 px thin parts tend to flicker in and out as the stack turns. Draw them at least 2 px wide.

## Credits

The carving and colouring method is ported from `views_to_slices.py` in [sprite-stacking](https://github.com/danielwh2/sprite-stacking) by Daniel White (MIT License). Many thanks to Daniel White.

## License

[MIT License](LICENSE)
