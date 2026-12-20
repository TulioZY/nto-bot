-- Janela para escolher cor clicando ou arrastando num quadrado. Uso:
--   ColorPicker.open("#FF0000", function(hex) ... end)
-- As imagens picker/palette.png e picker/gray.png seguem a mesma conta usada aqui:
-- horizontal = cor, vertical = claro (topo) a escuro (base); a faixa de baixo e preto a branco.

local WIDTH, HEIGHT, GRAY_HEIGHT = 360, 180, 18
local LIGHT_TOP, LIGHT_BOTTOM = 0.95, 0.08

ColorPicker = {}

local current, onPick = "#FFFFFF", nil

local function clamp(value)
    return math.max(0, math.min(1, value))
end

local function toHex(r, g, b)
    return string.format("#%02X%02X%02X", math.floor(r * 255 + 0.5), math.floor(g * 255 + 0.5), math.floor(b * 255 + 0.5))
end

-- fx, fy entre 0 e 1 dentro do quadrado
local function colorAt(fx, fy)
    local hue = clamp(fx) * 360
    local light = LIGHT_TOP + (LIGHT_BOTTOM - LIGHT_TOP) * clamp(fy)
    local chroma = 1 - math.abs(2 * light - 1)
    local function channel(n)
        local k = (n + hue / 30) % 12
        return light - chroma / 2 * math.max(-1, math.min(k - 3, 9 - k, 1))
    end
    return toHex(channel(0), channel(8), channel(4))
end

local window = setupUI([[
MainWindow
  !text: tr('ESCOLHER COR')
  font: sans-bold-16px
  size: 400 340

  UIWidget
    id: palette
    anchors.top: parent.top
    anchors.left: parent.left
    margin-top: 4
    size: 360 180
    draggable: true

    UIWidget
      id: marker
      anchors.top: parent.top
      anchors.left: parent.left
      size: 9 9
      border-width: 2
      border-color: #FFFFFF
      phantom: true

  UIWidget
    id: gray
    anchors.top: palette.bottom
    anchors.left: parent.left
    margin-top: 8
    size: 360 18
    draggable: true

  UIWidget
    id: sample
    anchors.top: gray.bottom
    anchors.left: parent.left
    margin-top: 10
    size: 90 28
    border-width: 1
    border-color: #000000

  Label
    id: code
    anchors.verticalCenter: sample.verticalCenter
    anchors.left: sample.right
    margin-left: 14
    text-auto-resize: true
    font: sans-bold-16px

  Button
    id: okButton
    text: OK
    anchors.left: parent.left
    anchors.bottom: parent.bottom
    margin-bottom: 4
    width: 100

  Button
    id: cancelButton
    text: Cancelar
    anchors.right: parent.right
    anchors.bottom: parent.bottom
    margin-right: 6
    margin-bottom: 4
    width: 100
]], g_ui.getRootWidget())
window:hide()
window.palette:setImageSource(configDir .. "/picker/palette.png")
window.gray:setImageSource(configDir .. "/picker/gray.png")

local function show(hex)
    current = hex
    window.sample:setBackgroundColor(hex)
    window.code:setText(hex)
end

local function pickPalette(mousePos)
    local x = math.max(0, math.min(WIDTH - 1, mousePos.x - window.palette:getX()))
    local y = math.max(0, math.min(HEIGHT - 1, mousePos.y - window.palette:getY()))
    window.palette.marker:setMarginLeft(x - 4)
    window.palette.marker:setMarginTop(y - 4)
    window.palette.marker:setVisible(true)
    show(colorAt(x / (WIDTH - 1), y / (HEIGHT - 1)))
end

local function pickGray(mousePos)
    local part = clamp((mousePos.x - window.gray:getX()) / (WIDTH - 1))
    window.palette.marker:setVisible(false)
    show(toHex(part, part, part))
end

for widget, pick in pairs({ [window.palette] = pickPalette, [window.gray] = pickGray }) do
    widget.onMousePress = function(_, mousePos) pick(mousePos) return true end
    widget.onDragEnter = function(_, mousePos) pick(mousePos) return true end
    widget.onDragMove = function(_, mousePos) pick(mousePos) return true end
    widget.onDragLeave = function() return true end
end

window.okButton.onClick = function()
    window:hide()
    if onPick then onPick(current) end
end
window.cancelButton.onClick = function() window:hide() end

function ColorPicker.open(initial, callback)
    onPick = callback
    local hex = tostring(initial or ""):match("^%s*#?(%x%x%x%x%x%x)%s*$")
    window.palette.marker:setVisible(false)
    show(hex and ("#" .. hex:upper()) or "#FFFFFF")
    window:show()
    window:raise()
    window:focus()
end
