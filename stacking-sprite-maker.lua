-- stacking-sprite-maker.lua
-- 選んだレイヤーに描かれた4方向の図（上面・正面・背面・側面）から、
-- スプライトスタッキング用のスライスを作り、フレームまたはレイヤーに描く
-- 対象: Aseprite v1.3.18.6
--
-- 削り出しと色付けの方法は sprite-stacking（Daniel White, MIT License）の
-- views_to_slices.py の carve() を移植したもの
-- https://github.com/danielwh2/sprite-stacking

local TITLE = "Stacking Sprite Maker"
local CONFIG_NAME = "stacking-sprite-maker.ini"
local VIEWS = { "top", "front", "back", "side" }
local SIDE_DIRECTIONS = { "left", "right" }
local MODES = { "frame", "layer" }
local FRAME_LAYER_NAME = "slices"
local DEFAULTS = {
  width = 32, depth = 32, height = 32,
  top = { 32, 0 }, front = { 0, 32 }, back = { 32, 32 }, side = { 64, 32 },
  side_direction = "left", make_json = false, mode = "frame",
}

-- ----------------------------------------
-- 共通
-- ----------------------------------------

-- メッセージを出す（UI がないときは標準出力）
local function notify(lines)
  if type(lines) == "string" then lines = { lines } end
  if app.isUIAvailable then
    app.alert { title = TITLE, text = lines }
  else
    print(table.concat(lines, "\n"))
  end
end

-- 値が選択肢に含まれているか
local function contains(list, value)
  for _, v in ipairs(list) do
    if v == value then return true end
  end
  return false
end

-- 設定値の表をコピーする（座標の表も複製する）
local function copyValues(src)
  local dst = {}
  for k, v in pairs(src) do
    if type(v) == "table" then
      dst[k] = { v[1], v[2] }
    else
      dst[k] = v
    end
  end
  return dst
end

-- 整数かどうか
local function isInteger(v)
  return type(v) == "number" and v == math.floor(v)
end

-- ----------------------------------------
-- 設定ファイル（前回の値）
-- ----------------------------------------

local function configPath()
  return app.fs.joinPath(app.fs.userConfigPath, CONFIG_NAME)
end

-- 1つの値を key に合わせて読み、正しければ values に入れる
local function applyConfigValue(values, key, value)
  if key == "width" or key == "depth" or key == "height" then
    local n = tonumber(value)
    if n and isInteger(n) and n >= 1 then values[key] = n end
  elseif contains(VIEWS, key) then
    local x, y = value:match("^%s*(%-?%d+)%s*,%s*(%-?%d+)%s*$")
    if x then values[key] = { tonumber(x), tonumber(y) } end
  elseif key == "side_direction" and contains(SIDE_DIRECTIONS, value) then
    values[key] = value
  elseif key == "mode" and contains(MODES, value) then
    values[key] = value
  elseif key == "make_json" then
    values[key] = (value == "true")
  end
end

-- 前回の値を読む。読めないときや値がおかしいときは初期値を使う
local function loadConfig(values)
  local f = io.open(configPath(), "r")
  if not f then return end
  for line in f:lines() do
    local key, value = line:match("^%s*([%w_]+)%s*=%s*(.-)%s*$")
    if key then applyConfigValue(values, key, value) end
  end
  f:close()
end

-- 今回の値を保存する。失敗してもスライスの作成には影響させない
local function saveConfig(values)
  local f = io.open(configPath(), "w")
  if not f then return end
  for _, key in ipairs({ "width", "depth", "height" }) do
    f:write(key .. "=" .. values[key] .. "\n")
  end
  for _, key in ipairs(VIEWS) do
    f:write(string.format("%s=%d,%d\n", key, values[key][1], values[key][2]))
  end
  f:write("side_direction=" .. values.side_direction .. "\n")
  f:write("make_json=" .. tostring(values.make_json) .. "\n")
  f:write("mode=" .. values.mode .. "\n")
  f:close()
end

-- ----------------------------------------
-- 設定ファイル（スプライト名.stack.json）
-- ----------------------------------------

-- スプライトと同じフォルダの「スプライト名.stack.json」（保存していなければ nil）
local function jsonPath(sprite)
  if not app.fs.isFile(sprite.filename) then return nil end
  local dir = app.fs.filePath(sprite.filename)
  return app.fs.joinPath(dir, app.fs.fileTitle(sprite.filename) .. ".stack.json")
end

-- json.decode の結果がオブジェクトか配列か
local function isContainer(v)
  return type(v) == "table" or type(v) == "userdata"
end

-- json を読んで values に入れる。読めたら true、ファイルがなければ false
-- 値がおかしいときはエラーメッセージを返す
local function loadJson(values, path)
  if not path or not app.fs.isFile(path) then return false end
  local f = io.open(path, "r")
  if not f then return false end
  local text = f:read("a")
  f:close()

  -- json.decode はオブジェクトや配列を userdata で返す（table と同じように取り出せる）
  local ok, data = pcall(json.decode, text)
  if not ok or not isContainer(data) then
    return false, "json を読めません: " .. path
  end
  for _, key in ipairs({ "width", "depth", "height" }) do
    local v = data[key]
    if v ~= nil then
      if not isInteger(v) or v < 1 then
        return false, key .. " は 1 以上の整数にしてください（" .. path .. "）"
      end
      values[key] = math.floor(v)  -- json の数値は 32.0 のような小数で来るので整数にする
    end
  end
  for _, key in ipairs(VIEWS) do
    local v = data[key]
    if v ~= nil then
      if not isContainer(v) or #v ~= 2 or not isInteger(v[1]) or not isInteger(v[2]) then
        return false, key .. " は [X, Y] の形にしてください（" .. path .. "）"
      end
      values[key] = { math.floor(v[1]), math.floor(v[2]) }
    end
  end
  if data.side_direction ~= nil then
    if not contains(SIDE_DIRECTIONS, data.side_direction) then
      return false, "side_direction は left か right にしてください（" .. path .. "）"
    end
    values.side_direction = data.side_direction
  end
  return true
end

-- json を書き出す。キーの順番をそろえるため手で組み立てる
local function saveJson(values, path)
  local lines = {
    "{",
    string.format('  "width": %d,', values.width),
    string.format('  "depth": %d,', values.depth),
    string.format('  "height": %d,', values.height),
  }
  for _, key in ipairs(VIEWS) do
    table.insert(lines, string.format('  "%s": [%d, %d],', key, values[key][1], values[key][2]))
  end
  table.insert(lines, string.format('  "side_direction": "%s"', values.side_direction))
  table.insert(lines, "}")
  local f = io.open(path, "w")
  if not f then return false end
  f:write(table.concat(lines, "\n") .. "\n")
  f:close()
  return true
end

-- ----------------------------------------
-- Aseprite のスライス（top / front / back / side）
-- ----------------------------------------

-- 4つのスライスがそろっていれば、位置と大きさを返す
-- 戻り値: 値の表（そろっていなければ nil）, 見つからなかった名前の一覧, エラーメッセージ
local function readSlices(sprite)
  local found = {}
  for _, s in ipairs(sprite.slices) do
    if contains(VIEWS, s.name) and not found[s.name] then
      found[s.name] = s.bounds
    end
  end
  local missing = {}
  local count = 0
  for _, key in ipairs(VIEWS) do
    if found[key] then
      count = count + 1
    else
      table.insert(missing, key)
    end
  end
  if count == 0 or #missing > 0 then return nil, missing end

  local top, front, back, side = found.top, found.front, found.back, found.side
  local w, d, h = top.width, top.height, front.height
  local errors = {}
  if front.width ~= w then table.insert(errors, "front width differs from top width") end
  if back.width ~= w or back.height ~= h then table.insert(errors, "back size differs from front size") end
  if side.width ~= d then table.insert(errors, "side width differs from top height (depth)") end
  if side.height ~= h then table.insert(errors, "side height differs from front height") end
  if #errors > 0 then return nil, missing, errors end

  return {
    width = w, depth = d, height = h,
    top = { top.x, top.y }, front = { front.x, front.y },
    back = { back.x, back.y }, side = { side.x, side.y },
  }, missing
end

-- ----------------------------------------
-- レイヤーの扱い
-- ----------------------------------------

-- 注意: Aseprite の Layer は取り出すたびに別の Lua オブジェクトになるので、
-- 表のキーには使えない。同じレイヤーかどうかは == で比べる

-- このスクリプトが作るレイヤーか
local function isOutputLayer(layer)
  return layer.name == FRAME_LAYER_NAME or layer.name:match("^slice_%d+$") ~= nil
end

local function containsLayer(list, layer)
  for _, l in ipairs(list) do
    if l == layer then return true end
  end
  return false
end

-- タイムラインで選ばれているレイヤーを返す（範囲選択がなければ今のレイヤー）
local function getSelectedLayers()
  local selected = {}
  for _, layer in ipairs(app.range.layers) do
    table.insert(selected, layer)
  end
  if #selected == 0 and app.layer then
    table.insert(selected, app.layer)
  end
  return selected
end

-- 選ばれたレイヤーを下から順にたどり、合成するレイヤーと一番上のレイヤーを返す
-- - 非表示のレイヤー・グループと、親のグループが非表示のレイヤーは合成しない（見た目どおり）
-- - 親のグループも選ばれているレイヤーは飛ばす（二重に描かないため）
-- - このスクリプトが作ったレイヤー（slices / slice_N）は使わない
local function getTargetLayers(sprite, selected)
  local targets = {}
  local topmost = nil
  local function walk(layers, parentHidden)
    for _, layer in ipairs(layers) do
      if containsLayer(selected, layer) and not isOutputLayer(layer) then
        topmost = layer
        if not parentHidden and layer.isVisible then
          table.insert(targets, layer)
        end
      elseif layer.isGroup then
        walk(layer.layers, parentHidden or not layer.isVisible)
      end
    end
  end
  walk(sprite.layers, false)
  return targets, topmost
end

-- 名前が条件に合うレイヤーを、グループの中も含めてすべて集める
local function findLayers(layers, match, result)
  result = result or {}
  for _, layer in ipairs(layers) do
    if match(layer) then
      table.insert(result, layer)
    elseif layer.isGroup then
      findLayers(layer.layers, match, result)
    end
  end
  return result
end

-- ----------------------------------------
-- 合成
-- ----------------------------------------

-- セルの画像を RGB に変換する（RGB のときはそのまま返す）
local function toRgb(image, sprite, layer)
  if image.colorMode == ColorMode.RGB then return image end

  local pc = app.pixelColor
  local result = Image(image.width, image.height, ColorMode.RGB)
  if image.colorMode == ColorMode.GRAY then
    for it in image:pixels() do
      local v = it()
      local g = pc.grayaV(v)
      result:drawPixel(it.x, it.y, pc.rgba(g, g, g, pc.grayaA(v)))
    end
  elseif image.colorMode == ColorMode.INDEXED then
    local palette = sprite.palettes[1]
    local transparent = sprite.transparentColor
    for it in image:pixels() do
      local index = it()
      -- 背景レイヤー以外では、透明色のインデックスは透明にする
      if (index ~= transparent or layer.isBackground) and index < #palette then
        local c = palette:getColor(index)
        result:drawPixel(it.x, it.y, pc.rgba(c.red, c.green, c.blue, c.alpha))
      end
    end
  end
  return result
end

-- タイルマップのセルを、タイルを並べた画像にする（タイルの反転フラグは扱わない）
local function renderTilemap(cel, layer, sprite)
  local tileset = layer.tileset
  local tileSize = tileset.grid.tileSize
  local map = cel.image
  local result = Image(map.width * tileSize.width, map.height * tileSize.height, sprite.colorMode)
  for it in map:pixels() do
    local index = app.pixelColor.tileI(it())
    if index > 0 then
      local tile = tileset:getTile(index)
      if tile then
        result:drawImage(tile, Point(it.x * tileSize.width, it.y * tileSize.height))
      end
    end
  end
  return result
end

-- 1つのレイヤーを target に描く（非表示なら描かない）
local function renderLayer(layer, frame, target, sprite)
  if not layer.isVisible then return end

  if layer.isGroup then
    -- グループは中身を合成してから、グループの不透明度とブレンドモードで重ねる
    local buffer = Image(target.width, target.height, ColorMode.RGB)
    for _, child in ipairs(layer.layers) do
      renderLayer(child, frame, buffer, sprite)
    end
    target:drawImage(buffer, Point(0, 0), layer.opacity, layer.blendMode)
    return
  end

  if not layer.isImage then return end
  local cel = layer:cel(frame)
  if not cel then return end

  local image
  if layer.isTilemap then
    image = renderTilemap(cel, layer, sprite)
  else
    image = cel.image
  end
  image = toRgb(image, sprite, layer)

  -- 背景レイヤーは不透明度を持たないので、常に 255 として扱う
  local layerOpacity = layer.isBackground and 255 or layer.opacity
  local opacity = math.floor(cel.opacity * layerOpacity / 255 + 0.5)
  target:drawImage(image, cel.position, opacity, layer.blendMode)
end

-- 対象のレイヤーをキャンバスと同じ大きさの画像に合成する
local function composite(targets, frame, sprite)
  local image = Image(sprite.width, sprite.height, ColorMode.RGB)
  for _, layer in ipairs(targets) do
    renderLayer(layer, frame, image, sprite)
  end
  return image
end

-- ----------------------------------------
-- 削り出し
-- ----------------------------------------

-- 合成した画像から1つの図を切り出す。戻り値は図[y][x] = 色（透明なら nil）。添字は 0 から
-- flipX が true なら左右を反転する
local function readView(image, x0, y0, w, h, flipX)
  local pc = app.pixelColor
  local view = {}
  for y = 0, h - 1 do
    local row = {}
    for x = 0, w - 1 do
      local sx = flipX and (w - 1 - x) or x
      local v = image:getPixel(x0 + sx, y0 + y)
      if pc.rgbaA(v) > 0 then
        -- 削り出した後は不透明にする
        row[x] = pc.rgba(pc.rgbaR(v), pc.rgbaG(v), pc.rgbaB(v), 255)
      end
    end
    view[y] = row
  end
  return view
end

-- 図の row 行目の色を、絵のある範囲に収めて length 個並べる（行が空なら nil）
local function edgeRow(view, row, width, length)
  local first, last
  for x = 0, width - 1 do
    if view[row][x] then
      first = first or x
      last = x
    end
  end
  if not first then return nil end
  local result = {}
  for i = 0, length - 1 do
    result[i] = view[row][math.min(math.max(i, first), last)]
  end
  return result
end

-- 4つの図からスライスを削り出す
-- top  : [depth][width]  上面。下が前
-- side : [height][depth] 側面。右が前になるように向きをそろえたもの
-- front: [height][width] 正面
-- back : [height][width] 背面。左右を反転して上面の x にそろえたもの
-- 戻り値: vol[z][y][x] = 色（空なら nil）。z = 0 が地面
local function carve(top, side, front, back, W, L, H)
  local vol = {}
  local covered = {}
  for y = 0, L - 1 do covered[y] = {} end

  -- 上のスライスから順に色を決める
  for z = H - 1, 0, -1 do
    local r = H - 1 - z

    -- どの図からも隠れていない位置だけを残す（visual hull）
    local occ = {}
    local any = false
    for y = 0, L - 1 do
      occ[y] = {}
      local along = side[r][y] ~= nil
      for x = 0, W - 1 do
        local across = front[r][x] ~= nil or back[r][x] ~= nil
        if top[y][x] and along and across then
          occ[y][x] = true
          any = true
        end
      end
    end

    local above = {}
    for y = 0, L - 1 do
      above[y] = {}
      for x = 0, W - 1 do
        above[y][x] = covered[y][x] or false
        if occ[y][x] then covered[y][x] = true end
      end
    end

    local slice = {}
    for y = 0, L - 1 do slice[y] = {} end
    vol[z] = slice

    if any then
      -- 外側までの距離（左・右・奥・前）
      local dl, dr, du, dd = {}, {}, {}, {}
      for y = 0, L - 1 do
        dl[y], dr[y], du[y], dd[y] = {}, {}, {}, {}
        local last = -1
        for x = 0, W - 1 do
          if not occ[y][x] then last = x end
          dl[y][x] = x - last
        end
        local nextX = W
        for x = W - 1, 0, -1 do
          if not occ[y][x] then nextX = x end
          dr[y][x] = nextX - x
        end
      end
      for x = 0, W - 1 do
        local last = -1
        for y = 0, L - 1 do
          if not occ[y][x] then last = y end
          du[y][x] = y - last
        end
        local nextY = L
        for y = L - 1, 0, -1 do
          if not occ[y][x] then nextY = y end
          dd[y][x] = nextY - y
        end
      end

      local sideRow = edgeRow(side, r, L, L)
      local backRow = edgeRow(back, r, W, W)
      local frontRow = edgeRow(front, r, W, W)
      local upper = vol[z + 1]

      for y = 0, L - 1 do
        for x = 0, W - 1 do
          if occ[y][x] then
            -- 一番近い面（同じ距離なら 左・右・奥・前 の順）
            local face, depth = 0, dl[y][x]
            if dr[y][x] < depth then face, depth = 1, dr[y][x] end
            if du[y][x] < depth then face, depth = 2, du[y][x] end
            if dd[y][x] < depth then face, depth = 3, dd[y][x] end

            -- 2px 以内（斜めも含む）に上のスライスがあるか。図どうしの色の境目は 1〜2px ずれるため
            local nearAbove = false
            for yy = math.max(0, y - 2), math.min(L - 1, y + 2) do
              for xx = math.max(0, x - 2), math.min(W - 1, x + 2) do
                if above[yy][xx] then nearAbove = true break end
              end
              if nearAbove then break end
            end

            local isAbove = above[y][x]
            local steep = (not isAbove) and depth <= 2 and nearAbove
            local useTop = (not isAbove) and not steep
            local useAbove = isAbove and depth > 2 and upper ~= nil and upper[y][x] ~= nil

            local color
            if useAbove then
              color = upper[y][x]
            elseif useTop then
              color = top[y][x]
            else
              color = top[y][x]
              if face < 2 then
                if sideRow then color = sideRow[y] end
              elseif face == 2 then
                if backRow then color = backRow[x] end
              else
                if frontRow then color = frontRow[x] end
              end
            end
            slice[y][x] = color
          end
        end
      end
    end
  end
  return vol
end

-- 1枚のスライスを画像にする（何もなければ nil）
local function sliceImage(slice, W, L)
  local image = Image(W, L, ColorMode.RGB)
  local any = false
  for y = 0, L - 1 do
    for x = 0, W - 1 do
      local c = slice[y][x]
      if c then
        image:drawPixel(x, y, c)
        any = true
      end
    end
  end
  return any and image or nil
end

-- 各図の範囲を確かめる。問題があればメッセージの一覧を返す
local function checkRects(values, sprite)
  local errors = {}
  local w, d, h = values.width, values.depth, values.height
  local sizes = { top = { w, d }, front = { w, h }, back = { w, h }, side = { d, h } }
  for _, key in ipairs(VIEWS) do
    local x, y = values[key][1], values[key][2]
    local sw, sh = sizes[key][1], sizes[key][2]
    if x < 0 or y < 0 or x + sw > sprite.width or y + sh > sprite.height then
      table.insert(errors, string.format(
        "%s の範囲 (%d, %d, %dx%d) がキャンバス (%dx%d) からはみ出しています",
        key, x, y, sw, sh, sprite.width, sprite.height))
    end
  end
  return errors
end

-- 合成した画像から4つの図を切り出して削り出す
local function makeSlices(image, values)
  local W, L, H = values.width, values.depth, values.height
  local top = readView(image, values.top[1], values.top[2], W, L, false)
  local front = readView(image, values.front[1], values.front[2], W, H, false)
  -- 背面は左右を反転して上面の x にそろえる
  local back = readView(image, values.back[1], values.back[2], W, H, true)
  -- 側面は「右が前」にそろえる
  local side = readView(image, values.side[1], values.side[2], L, H, values.side_direction == "left")
  return carve(top, side, front, back, W, L, H)
end

-- ----------------------------------------
-- 出力
-- ----------------------------------------

-- 新しいレイヤーを anchor のすぐ上に作る
local function newLayerAbove(sprite, anchor, name)
  local layer = sprite:newLayer()
  layer.name = name
  layer.parent = anchor.parent
  layer.stackIndex = anchor.stackIndex + 1
  return layer
end

-- frame モード: 新しいレイヤー1枚に、今のフレームから順にスライスを描く
local function outputFrames(sprite, anchor, vol, values, startFrame)
  for _, layer in ipairs(findLayers(sprite.layers, function(l) return l.name == FRAME_LAYER_NAME end)) do
    sprite:deleteLayer(layer)
  end
  local H = values.height
  while #sprite.frames < startFrame + H - 1 do
    sprite:newEmptyFrame(#sprite.frames + 1)
  end
  local layer = newLayerAbove(sprite, anchor, FRAME_LAYER_NAME)
  for z = 0, H - 1 do
    local image = sliceImage(vol[z], values.width, values.depth)
    if image then
      sprite:newCel(layer, sprite.frames[startFrame + z], image, Point(0, 0))
    end
  end
end

-- layer モード: slice_0（地面）から順にレイヤーを作り、今のフレームに描く
local function outputLayers(sprite, anchor, vol, values, frame)
  for _, layer in ipairs(findLayers(sprite.layers, function(l) return l.name:match("^slice_%d+$") ~= nil end)) do
    sprite:deleteLayer(layer)
  end
  local below = anchor
  for z = 0, values.height - 1 do
    local layer = newLayerAbove(sprite, below, "slice_" .. z)
    local image = sliceImage(vol[z], values.width, values.depth)
    if image then
      sprite:newCel(layer, frame, image, Point(0, 0))
    end
    below = layer
  end
end

-- ----------------------------------------
-- ダイアログ
-- ----------------------------------------

-- ダイアログを出し、OK なら入力した値を返す（キャンセルなら nil）
local function showDialog(values, fromSlices, sliceNote)
  local dlg = Dialog { title = TITLE }
  local fixed = fromSlices ~= nil
  if sliceNote then
    dlg:label { id = "note", label = "slices", text = sliceNote }
  end
  dlg:number { id = "width", label = "width", text = tostring(values.width), decimals = 0, enabled = not fixed }
  dlg:number { id = "depth", label = "depth", text = tostring(values.depth), decimals = 0, enabled = not fixed }
  dlg:number { id = "height", label = "height", text = tostring(values.height), decimals = 0, enabled = not fixed }
  for _, key in ipairs(VIEWS) do
    dlg:number { id = key .. "_x", label = key, text = tostring(values[key][1]), decimals = 0, enabled = not fixed }
    dlg:number { id = key .. "_y", text = tostring(values[key][2]), decimals = 0, enabled = not fixed }
  end
  dlg:combobox { id = "side_direction", label = "side_direction", option = values.side_direction, options = SIDE_DIRECTIONS }
  dlg:check { id = "make_json", label = "make_json", selected = values.make_json }
  dlg:combobox { id = "mode", label = "mode", option = values.mode, options = MODES }
  dlg:button { id = "ok", text = "OK", focus = true }
  dlg:button { id = "cancel", text = "Cancel" }
  dlg:show()

  local data = dlg.data
  if not data.ok then return nil end

  local result = copyValues(values)
  if not fixed then
    result.width = math.floor(data.width)
    result.depth = math.floor(data.depth)
    result.height = math.floor(data.height)
    for _, key in ipairs(VIEWS) do
      result[key] = { math.floor(data[key .. "_x"]), math.floor(data[key .. "_y"]) }
    end
  end
  result.side_direction = data.side_direction
  result.make_json = data.make_json
  result.mode = data.mode
  return result
end

-- UI がないとき（コマンドラインの -b）は --script-param で mode と make_json を受け取る
local function batchValues(values)
  local result = copyValues(values)
  local mode = app.params["mode"]
  if mode and contains(MODES, mode) then result.mode = mode end
  local makeJson = app.params["make_json"]
  if makeJson then result.make_json = (makeJson == "true") end
  return result
end

-- ----------------------------------------
-- メイン
-- ----------------------------------------

local function main()
  local sprite = app.sprite
  if not sprite then
    notify("スプライトを開いてください")
    return
  end
  if sprite.colorMode ~= ColorMode.RGB then
    notify("RGB のスプライトだけに対応しています")
    return
  end

  local targets, anchor = getTargetLayers(sprite, getSelectedLayers())
  if not anchor then
    notify("レイヤーが選ばれていません（slices / slice_N のレイヤーは使えません）")
    return
  end

  -- 値を決める: 初期値 → 前回の値 または json → Aseprite のスライス
  local values = copyValues(DEFAULTS)
  loadConfig(values)
  -- json があれば、前回の値ではなく json の値を使う（json にない項目は初期値）
  -- make_json と mode は json に入らないので、前回の値を使う
  local path = jsonPath(sprite)
  local fromJson = copyValues(DEFAULTS)
  fromJson.make_json, fromJson.mode = values.make_json, values.mode
  local loaded, jsonError = loadJson(fromJson, path)
  if jsonError then
    notify(jsonError)
    return
  end
  if loaded then values = fromJson end

  local fromSlices, missing, sliceErrors = readSlices(sprite)
  if sliceErrors then
    table.insert(sliceErrors, 1, "Sizes of slices top / front / back / side do not match")
    notify(sliceErrors)
    return
  end
  local sliceNote = nil
  if fromSlices then
    for k, v in pairs(fromSlices) do values[k] = v end
    sliceNote = "Using positions and sizes from slices"
  elseif #missing < #VIEWS then
    sliceNote = "Not used (missing: " .. table.concat(missing, ", ") .. ")"
  end

  -- ダイアログで値を決める
  if app.isUIAvailable then
    values = showDialog(values, fromSlices, sliceNote)
    if not values then return end
  else
    values = batchValues(values)
  end
  saveConfig(values)

  for _, key in ipairs({ "width", "depth", "height" }) do
    if values[key] < 1 then
      notify(key .. " は 1 以上にしてください")
      return
    end
  end
  local rectErrors = checkRects(values, sprite)
  if #rectErrors > 0 then
    notify(rectErrors)
    return
  end

  -- 合成して削り出す
  local frame = app.frame or sprite.frames[1]
  local image = composite(targets, frame, sprite)
  local vol = makeSlices(image, values)

  app.transaction(TITLE, function()
    if values.mode == "frame" then
      outputFrames(sprite, anchor, vol, values, frame.frameNumber)
    else
      outputLayers(sprite, anchor, vol, values, frame)
    end
  end)
  app.refresh()

  -- json を書き出す
  local messages = {
    string.format("%d 枚 × %dx%d px のスライスを作りました（%s）", values.height, values.width, values.depth, values.mode),
  }
  if values.make_json then
    if not path then
      table.insert(messages, "スプライトを保存していないので、json は書き出していません")
    elseif saveJson(values, path) then
      table.insert(messages, "json: " .. path)
    else
      table.insert(messages, "json を書き出せませんでした: " .. path)
    end
  end
  notify(messages)
end

main()
