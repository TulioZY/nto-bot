-- Painel "Design do Bot" (aba User): cor dos textos (corText) e imagem de fundo.
-- A escolha fica em storage.botDesign = {color, image}; vazio = padrao do bot.
-- A cor e lida no C_Loader (por isso Aplicar recarrega o bot). A imagem e trocada aqui,
-- porque este arquivo carrega depois do _Loader-Estrutura.

local SWATCHES = { "#F072DC", "#FF4D4D", "#FF9933", "#FFD75E", "#4DDB6E", "#33CCFF", "#7280BF", "#FFFFFF" }
local KEEP = "(escolher)"
local BAR_DEFAULT = "#00FF00"   -- cor original da barra de vida
local BAR_SWATCHES = { "#00FF00", "#FF3333", "#FF9933", "#FFD75E", "#33CCFF", "#3366FF", "#B24DFF", "#F072DC" }
local IMAGES = configDir .. "/images"

local function trim(text)
    local result = tostring(text or ""):gsub("^%s+", ""):gsub("%s+$", "")
    return result
end

-- "ff00aa" ou "#ff00aa" -> "#FF00AA"; outro formato -> nil
local function parseColor(text)
    local hex = trim(text):match("^#?(%x%x%x%x%x%x)$")
    if not hex then return nil end
    return "#" .. hex:upper()
end

-- aceita nome do arquivo, caminho /bot/... ou caminho completo do Windows dentro da pasta do jogo
local function resolveImage(text)
    local path = trim(trim(text):gsub('"', "")):gsub("\\", "/")
    if path == "" then return "" end
    local inside = path:match("(/bot/.*)$") or path:match("(/data/.*)$") or path:match("(/downloads/.*)$")
    if inside then
        path = inside
    elseif path:find(":", 1, true) then
        return nil, "A imagem precisa estar dentro da pasta do bot."
    elseif not path:find("/", 1, true) then
        path = IMAGES .. "/" .. path
    elseif path:sub(1, 1) ~= "/" then
        path = configDir .. "/" .. path
    end
    if not path:lower():match("%.png$") then return nil, "Use uma imagem .png." end
    if not g_resources.fileExists(path) then return nil, "Arquivo nao encontrado: " .. path end
    return path
end

local design = storage.botDesign

-- escurece a imagem de fundo: 0 = original, 80 = quase preta
local function dimImage(percent)
    local value = math.floor(255 * (100 - (percent or 0)) / 100 + 0.5)
    modules.game_bot.contentsPanel.botPanel:setImageColor(string.format("#%02X%02X%02X", value, value, value))
end

if design and design.image then
    if g_resources.fileExists(design.image) then
        modules.game_bot.contentsPanel.botPanel:setImageSource(design.image)
        modules.game_bot.contentsPanel.botPanel:setImageColor("#FFFFFF")
    else
        warn("[Design] imagem nao encontrada, usando a padrao: " .. design.image)
    end
end

if design and design.dim and design.dim > 0 then dimImage(design.dim) end

local LIMITS = { width = { 190, 600 }, height = { 300, 1200 } }   -- menor e maior aceitos

-- tamanho escolhido (este arquivo carrega depois do _Loader-Estrutura, que define o padrao)
if design and design.width then modules.game_bot.botWindow:setWidth(design.width) end
if design and design.height then modules.game_bot.botWindow:setHeight(design.height) end

local function parseSize(text, name)
    local value = tonumber(trim(text))
    local low, high = LIMITS[name][1], LIMITS[name][2]
    if not value or value ~= math.floor(value) or value < low or value > high then return nil end
    return value
end

local layout = [[
UIWindow
  size: 440 570
  background-color: #000000B0
  focusable: true
  draggable: true
  anchors.centerIn: parent
  padding-top: 38
  padding-left: 18
  padding-right: 18
  padding-bottom: 12

  Label
    id: designHeader
    anchors.top: parent.top
    anchors.left: parent.left
    anchors.right: parent.right
    margin-top: -28
    margin-left: -18
    margin-right: -18
    text-align: center
    font: verdana-11px-rounded
    text: ~~ DESIGN DO BOT ~~
    color: #FFFFFF

  Button
    id: designCloseX
    text: X
    anchors.top: parent.top
    anchors.right: parent.right
    margin-top: -32
    margin-right: -14
    size: 16 16
    color: #FF5555
    font: verdana-11px-rounded

  Label
    id: colorLabel
    anchors.top: parent.top
    anchors.left: parent.left
    text: Cor dos textos (#RRGGBB):
    text-auto-resize: true
    margin-top: 6

  TextEdit
    id: colorEdit
    anchors.top: colorLabel.bottom
    anchors.left: parent.left
    margin-top: 10
    width: 100

  Button
    id: pickColor
    text: Escolher cor
    anchors.verticalCenter: colorEdit.verticalCenter
    anchors.right: parent.right
    width: 105

  Label
    id: preview
    anchors.verticalCenter: colorEdit.verticalCenter
    anchors.left: colorEdit.right
    anchors.right: pickColor.left
    margin-left: 12
    text: Exemplo de texto
    font: sans-bold-16px
    height: 26
    text-align: center
]]
for i, color in ipairs(SWATCHES) do
    layout = layout .. "\n  UIWidget\n    id: swatch" .. i
        .. "\n    anchors.top: colorEdit.bottom\n    anchors.left: parent.left\n    margin-top: 8\n    margin-left: " .. ((i - 1) * 30)
        .. "\n    size: 22 22\n    border-width: 1\n    border-color: #000000\n    background-color: " .. color .. "\n"
end
layout = layout .. [[

  Label
    id: barLabel
    anchors.top: swatch1.bottom
    anchors.left: parent.left
    text: Cor da barra de vida (#RRGGBB):
    text-auto-resize: true
    margin-top: 12

  TextEdit
    id: barEdit
    anchors.top: barLabel.bottom
    anchors.left: parent.left
    margin-top: 6
    width: 100

  UIWidget
    id: barPreview
    anchors.verticalCenter: barEdit.verticalCenter
    anchors.left: barEdit.right
    margin-left: 12
    size: 160 16
    border-width: 1
    border-color: #000000

  Button
    id: pickBar
    text: Escolher cor
    anchors.verticalCenter: barEdit.verticalCenter
    anchors.right: parent.right
    width: 105
]]
for i, color in ipairs(BAR_SWATCHES) do
    layout = layout .. "\n  UIWidget\n    id: barSwatch" .. i
        .. "\n    anchors.top: barEdit.bottom\n    anchors.left: parent.left\n    margin-top: 8\n    margin-left: " .. ((i - 1) * 30)
        .. "\n    size: 22 22\n    border-width: 1\n    border-color: #000000\n    background-color: " .. color .. "\n"
end
layout = layout .. [[

  HorizontalSeparator
    id: line
    anchors.top: barSwatch1.bottom
    anchors.left: parent.left
    anchors.right: parent.right
    margin-top: 10

  Label
    id: listLabel
    anchors.top: line.bottom
    anchors.left: parent.left
    text: Imagens da pasta images:
    text-auto-resize: true
    margin-top: 10

  ComboBox
    id: imageList
    anchors.top: listLabel.bottom
    anchors.left: parent.left
    margin-top: 6
    width: 230

  Button
    id: prevImage
    text: <
    anchors.verticalCenter: imageList.verticalCenter
    anchors.left: imageList.right
    margin-left: 8
    width: 34

  Button
    id: nextImage
    text: >
    anchors.verticalCenter: imageList.verticalCenter
    anchors.left: prevImage.right
    margin-left: 4
    width: 34

  Label
    id: pathLabel
    anchors.top: imageList.bottom
    anchors.left: parent.left
    text: Caminho da imagem (.png) - vazio usa a primeira da lista:
    text-auto-resize: true
    margin-top: 10

  TextEdit
    id: imageEdit
    anchors.top: pathLabel.bottom
    anchors.left: parent.left
    anchors.right: parent.right
    margin-top: 6

  Label
    id: widthLabel
    anchors.top: imageEdit.bottom
    anchors.left: parent.left
    text: Largura do bot:
    text-auto-resize: true
    margin-top: 15

  TextEdit
    id: widthEdit
    anchors.verticalCenter: widthLabel.verticalCenter
    anchors.left: widthLabel.right
    margin-left: 8
    width: 60

  Label
    id: heightLabel
    anchors.verticalCenter: widthLabel.verticalCenter
    anchors.left: widthEdit.right
    margin-left: 24
    text: Altura do bot:
    text-auto-resize: true

  TextEdit
    id: heightEdit
    anchors.verticalCenter: widthLabel.verticalCenter
    anchors.left: heightLabel.right
    margin-left: 8
    width: 60

  Label
    id: status
    anchors.top: widthEdit.bottom
    anchors.left: parent.left
    anchors.right: parent.right
    margin-top: 8
    height: 28
    text-wrap: true
    color: #FF6B6B

  Button
    id: senseButton
    text: EFEITO SENSE
    anchors.horizontalCenter: parent.horizontalCenter
    anchors.bottom: applyButton.top
    margin-bottom: 8
    width: 190
    image-color: #3A3A3A
    color: #FF6666

  Button
    id: applyButton
    text: Aplicar
    anchors.left: parent.left
    anchors.bottom: parent.bottom
    margin-bottom: 4
    width: 90

  Button
    id: defaultButton
    text: Padrao
    anchors.left: applyButton.right
    anchors.bottom: applyButton.bottom
    margin-left: 8
    width: 90

  Button
    id: moreButton
    text: Mais ajustes
    anchors.left: defaultButton.right
    anchors.bottom: applyButton.bottom
    margin-left: 8
    width: 110

  Button
    id: closeButton
    text: Fechar
    anchors.right: parent.right
    anchors.bottom: applyButton.bottom
    margin-right: 6
    width: 70
]]

local window = setupUI(layout, g_ui.getRootWidget())
window:hide()
if BotPanelSkin and BotPanelSkin.grip then BotPanelSkin.grip(window, true) end
if BotPanelSkin then BotPanelSkin.register(window, 69) end

local function showColor(text)
    local color = parseColor(text)
    if color then window.preview:setColor(color) end
end

window.colorEdit.onTextChange = function(widget, text) showColor(text) end

for i, color in ipairs(SWATCHES) do
    window["swatch" .. i].onClick = function()
        window.colorEdit:setText(color)
        showColor(color)
    end
end

local function showBarColor(text)
    local color = parseColor(text)
    if color then window.barPreview:setBackgroundColor(color) end
end

window.barEdit.onTextChange = function(widget, text) showBarColor(text) end

-- janela de cores (zz_ColorPicker): preenche o campo
for button, field in pairs({ pickColor = "colorEdit", pickBar = "barEdit" }) do
    window[button].onClick = function()
        if not ColorPicker then window.status:setText("Seletor de cor indisponivel.") return end
        ColorPicker.open(window[field]:getText(), function(hex)
            window[field]:setText(hex)
            window:raise()
        end)
    end
end

for i, color in ipairs(BAR_SWATCHES) do
    window["barSwatch" .. i].onClick = function()
        window.barEdit:setText(color)
        showBarColor(color)
    end
end

local function imageNames()
    local names = {}
    local ok, files = pcall(g_resources.listDirectoryFiles, IMAGES, false, false)
    if ok and files then
        for _, file in ipairs(files) do
            local name = tostring(file):match("[^/]+$")
            if name and name:lower():match("%.png$") then names[#names + 1] = name end
        end
    end
    table.sort(names)
    return names
end

local filling = false

local function fill()
    filling = true
    local saved = storage.botDesign or {}
    window.colorEdit:setText(corText)
    showColor(corText)
    window.barEdit:setText(saved.barColor or BAR_DEFAULT)
    showBarColor(saved.barColor or BAR_DEFAULT)
    window.imageList:clearOptions()
    window.imageList:addOption(KEEP)
    for _, name in ipairs(imageNames()) do window.imageList:addOption(name) end
    window.imageEdit:setText(saved.image or "")
    local botWindow = modules.game_bot.botWindow
    window.widthEdit:setText(tostring(saved.width or botWindow:getWidth()))
    window.heightEdit:setText(tostring(saved.height or botWindow:getHeight()))
    window.status:setText("")
    filling = false
end

-- altera um campo salvo sem mexer nos outros
local function keep(field, value)
    storage.botDesign = storage.botDesign or {}
    storage.botDesign[field] = value
end

-- mostra e salva a imagem na hora, sem recarregar o bot
local function useImage(name)
    local path = IMAGES .. "/" .. name
    modules.game_bot.contentsPanel.botPanel:setImageSource(path)
    dimImage(storage.botDesign and storage.botDesign.dim)
    keep("image", path)
    window.imageEdit:setText(path)
    window.status:setText("")
end

local function stepImage(step)
    local names = imageNames()
    if #names == 0 then
        window.status:setText("Nenhuma imagem .png na pasta images.")
        return
    end
    local current = storage.botDesign and storage.botDesign.image or (IMAGES .. "/" .. names[1])
    local index = 1
    for i, name in ipairs(names) do
        if IMAGES .. "/" .. name == current then index = i end
    end
    useImage(names[(index - 1 + step) % #names + 1])
end

window.prevImage.onClick = function() stepImage(-1) end
window.nextImage.onClick = function() stepImage(1) end

window.imageList.onOptionChange = function(widget, text)
    if filling or text == KEEP then return end
    useImage(text)
end

window.applyButton.onClick = function()
    local color = parseColor(window.colorEdit:getText())
    if not color then
        window.status:setText("Cor invalida. Use #RRGGBB, por exemplo #FF3333.")
        return
    end
    local barColor = parseColor(window.barEdit:getText())
    if not barColor then
        window.status:setText("Cor da barra invalida. Use #RRGGBB, por exemplo #FF3333.")
        return
    end
    local image, problem = resolveImage(window.imageEdit:getText())
    if not image then
        window.status:setText(problem)
        return
    end
    local size = {}
    for _, field in ipairs({ { "width", "Largura" }, { "height", "Altura" } }) do
        local name, title = field[1], field[2]
        size[name] = parseSize(window[name .. "Edit"]:getText(), name)
        if not size[name] then
            window.status:setText(title .. " invalida. Use um numero de " .. LIMITS[name][1] .. " a " .. LIMITS[name][2] .. ".")
            return
        end
    end
    keep("color", color)
    keep("image", image ~= "" and image or nil)
    keep("width", size.width)
    keep("height", size.height)
    keep("barColor", barColor)
    reload()
end

window.defaultButton.onClick = function()
    storage.botDesign = nil
    reload()
end

window.closeButton.onClick = function() window:hide() end
window.designCloseX.onClick = function() window:hide() end
-- X de fechar: sobe o botao e, se o clique nao chegar nele (fica acima da area util da janela), fecha pelo clique na janela
local function bindCloseX(win, x)
    pcall(function() x:raise() end)
    local prev = win.onMouseRelease
    win.onMouseRelease = function(self, pos, button)
        local ok, hit = pcall(function()
            local r = x:getRect()
            return x:isVisible() and r and pos.x >= r.x and pos.x < r.x + r.width and pos.y >= r.y and pos.y < r.y + r.height
        end)
        if ok and hit and (button == nil or button == 1 or button == MouseLeftButton) then win:hide() return true end
        if prev then return prev(self, pos, button) end
    end
end

bindCloseX(window, window.designCloseX)

-- botao no lugar reservado pelo C_Loader (logo abaixo de Hotkeys): fundo escuro e texto RGB lento
local CYCLE = 12000   -- ms para dar a volta completa nas cores

local open = setupUI([[
Button
  anchors.fill: parent
  margin-top: 3
  margin-bottom: 3
  text: DESIGN DO BOT
  font: verdana-11px-rounded
  image-color: #3A3A3A
  color: #FF6666
]], designSlot)

open.onClick = function()
    fill()
    window:show()
    window:raise()
    window:focus()
end

-- matiz 0..1 -> cor clara (nunca escura, para ler sobre o fundo)
local function rainbow(hue)
    local function channel(offset)
        local k = (offset + hue * 6) % 6
        local part = math.max(0, math.min(k, 4 - k, 1))
        return math.floor(255 - 155 * part + 0.5)
    end
    return string.format("#%02X%02X%02X", channel(5), channel(3), channel(1))
end

window.senseButton.onClick = function()
    if SenseFx then SenseFx.open() else window.status:setText("Efeito Sense indisponivel.") end
end
if ConfigsParts then
    ConfigsParts.launcher("visual", 20, "EFEITO SENSE", function() if SenseFx then SenseFx.open() end end, "Abre o painel de efeito do Sense (tambem no DESIGN DO BOT).")
end

local designCopy = nil   -- copia do botao na aba Macros (criada mais abaixo): acompanha as cores
macro(100, function()
    local color = rainbow((now % CYCLE) / CYCLE)
    open:setColor(color)
    window.senseButton:setColor(color)
    if designCopy then designCopy:setColor(color) end
end)

-- sombra suave nas letras dos textos que separam as macros (~~ Clones ~~ etc.).
-- O cliente nao tem sombra nem desfoque de texto: o proprio texto vira sombra, copias pretas
-- fracas em posicoes vizinhas simulam o desfoque e a copia colorida fica por cima.
local SHADOW = "#000000A0"   -- sombra principal (dois ultimos digitos = opacidade)
local SOFT = "#00000050"     -- cada copia do desfoque
local BLUR = { {1, 0}, {0, 1}, {1, 1}, {-1, 1}, {1, -1} }   -- posicoes em px; {} desliga o desfoque
local HIDE_SEPARATORS = true   -- teste: some com os textos "~~ X ~~" e com as linhas pretas entre macros (false = volta como era)
local SPACE = 6                -- espaco (px) entre grupos de macros no lugar deles
local found, visited = 0, 0

-- copia do texto sobre o separador, deslocada dx/dy px (margem de 2 px move o centro em 1)
local function copyText(label, id, text, color, dx, dy)
    local layout = "Label\n  id: " .. id .. "\n  anchors.fill: parent\n  text-align: center\n  phantom: true\n"
        .. "  margin-left: " .. math.max(0, dx * 2) .. "\n  margin-right: " .. math.max(0, -dx * 2) .. "\n"
        .. "  margin-top: " .. math.max(0, dy * 2) .. "\n  margin-bottom: " .. math.max(0, -dy * 2) .. "\n"
    local copy = setupUI(layout, label)
    local gotFont, font = pcall(function() return label:getFont() end)
    if gotFont and font then copy:setFont(font) end
    copy:setText(text)
    copy:setColor(color)
end

local function addShadow(label, text)
    if label:getChildById("designText") then return end
    local ok, color = pcall(function() return label:getColor() end)
    for i, offset in ipairs(BLUR) do
        copyText(label, "designBlur" .. i, text, SOFT, offset[1], offset[2])
    end
    copyText(label, "designText", text, ok and color or corText, -1, -1)   -- por ultimo: fica por cima
    label:setColor(SHADOW)
    found = found + 1
end

-- rotulos que ficam (o nome da macro nao aparece em outro lugar): Nuibari e so uma hotkey "."
local KEEP_LABELS = { ["~~ nuibari ~~"] = true }

local function isSeparatorText(widget)
    local ok, text = pcall(function() return widget:getText() end)
    if not (ok and type(text) == "string") then return false end
    local clean = trim(text):lower()
    if KEEP_LABELS[clean] then return false end
    return clean:match("^~~.*~~$") ~= nil or clean == "utility:"
end

local function isSpacer(widget)
    if widget.designSpacer then return true end   -- ja convertido (a passada roda mais de uma vez)
    local okStyle, style = pcall(function() return widget:getStyleName() end)
    if okStyle and type(style) == "string" and style:find("Separator", 1, true) then return true end   -- BotSeparator (UI.Separator/addSeparator) e HorizontalSeparator
    local okClass, class = pcall(function() return widget:getClassName() end)
    return okClass and class == "UILabel" and isSeparatorText(widget)
end

local function toSpacer(widget)
    widget.designSpacer = true
    -- cada ajuste separado: se um falhar neste widget, os outros ainda valem
    pcall(function() widget:setText("") end)
    pcall(function() widget:setImageSource("") end)
    pcall(function() widget:setBackgroundColor("#00000000") end)
    pcall(function() widget:setBorderWidth(0) end)
    pcall(function() widget:setOpacity(0) end)   -- a linha some mas o espaco continua
    pcall(function() widget:setHeight(SPACE) end)
end

-- Troca rotulos "~~ X ~~" e linhas pretas por um pequeno espaco entre grupos de macros.
-- No inicio da lista e logo depois de outro espaco o separador some (sem espaco duplo);
-- macros seguidas, sem separador entre elas, continuam coladas.
local function arrangeSpacers(children)
    local previousIsSpacer = true   -- o inicio da lista conta como espaco
    for _, child in ipairs(children) do
        -- visibilidade do proprio widget: isVisible() pode devolver falso so porque a janela/aba esta fechada
        local okVisible, visible = pcall(function() return child:isExplicitlyVisible() end)
        if not okVisible then
            okVisible, visible = true, not child.designHidden
        end
        if visible then
            if isSpacer(child) then
                if previousIsSpacer then
                    child.designHidden = true
                    child:hide()
                else
                    toSpacer(child)
                end
                previousIsSpacer = true
            else
                previousIsSpacer = false
            end
        end
    end
end

local function shade(widget, depth)
    if not widget or depth > 8 or tostring(widget:getId()):match("^design") then return end
    local children = widget:getChildren() or {}
    local list = {}
    for _, child in ipairs(children) do list[#list + 1] = child end   -- antes de criar a copia
    if HIDE_SEPARATORS then arrangeSpacers(list) end
    local ok, text = pcall(function() return widget:getText() end)
    if ok and type(text) == "string" then
        local clean = trim(text):lower()
        if clean:match("^~~.*~~$") or clean == "utility:" then
            visited = visited + 1
            local okClass, class = pcall(function() return widget:getClassName() end)
            if not (HIDE_SEPARATORS and okClass and class == "UILabel" and not KEEP_LABELS[clean]) then   -- rotulos viram espaco; botoes e chaves com texto parecido continuam
                addShadow(widget, text)
            end
        end
    end
    for _, child in ipairs(list) do shade(child, depth + 1) end
end

local contents = modules.game_bot.contentsPanel
shade(contents.botPanel, 0)                    -- aba aberta
for _, tab in pairs(contents.botTabs and contents.botTabs.tabs or {}) do
    shade(tab.tabPanel, 0)                       -- demais abas
end
-- janela Extra Macros (criada no Macros.lua): mesmo tratamento das abas
-- so o conteudo (content): o titulo e a linha de baixo da janela ficam como estao
local extras = extrasWindow and extrasWindow.content
if extras then shade(extras, 0) end
if visited == 0 then warn("[Design] nenhum texto separador encontrado para sombrear.") end

-- Segunda passada so dos espacos: macros de farm e outras carregam DEPOIS do design e trazem as proprias linhas.
-- O loader chama no fim da carga e de novo logo depois.
local function spacePass(widget, depth)
    if not widget or depth > 8 or tostring(widget:getId()):match("^design") then return end
    local list = {}
    for _, child in ipairs(widget:getChildren() or {}) do list[#list + 1] = child end
    arrangeSpacers(list)
    for _, child in ipairs(list) do spacePass(child, depth + 1) end
end

-- Painel EXTRA MACROS: ajusta a altura da janela ao conteudo (sem sobra embaixo). Mede a sobra fixa
-- (titulo + botao Fechar) na primeira vez que a janela abre, com o tamanho original.
local EXTRAS_MIN, EXTRAS_MAX = 120, 800
local autoHeight = nil
local extrasOverhead = nil
local function fitExtras()
    local window = extrasWindow
    local left = window and window.content and window.content.left
    if not left then return end
    local ok, leftHeight, windowHeight, contentHeight = pcall(function()
        return left:getHeight(), window:getHeight(), window.content:getHeight()
    end)
    if not ok or type(leftHeight) ~= "number" or leftHeight < 20 then return end
    if not extrasOverhead then
        extrasOverhead = windowHeight - contentHeight + 5
        if extrasOverhead < 60 or extrasOverhead > 160 then extrasOverhead = 100 end
    end
    if type(storage.extrasHeight) == "number" then return end   -- altura escolhida pelo usuario (arraste a borda de baixo)
    autoHeight = math.max(EXTRAS_MIN, math.min(385, leftHeight + extrasOverhead + 30))
    pcall(function() window:setHeight(autoHeight) end)
end

-- Altura ajustavel como no painel de Time Spell: ResizeBorder nativo na borda de baixo + barrinha branca como dica.
-- A altura escolhida fica em storage.extrasHeight; sem escolha, a janela se ajusta ao conteudo ao abrir.
local function addExtrasGrip(window)
    setupUI([[
UIWidget
  id: designGrip
  anchors.bottom: parent.bottom
  anchors.horizontalCenter: parent.horizontalCenter
  margin-bottom: 2
  size: 60 3
  background-color: #FFFFFF88
  phantom: true
]], window)
    setupUI([[
ResizeBorder
  id: designResizeBorder
  anchors.bottom: parent.bottom
  anchors.left: parent.left
  anchors.right: parent.right
  height: 8
  minimum: 120
  maximum: 800
]], window)
    pcall(function()   -- a borda vai para tras: botoes perto da base (Fechar...) ficam por cima e recebem o clique
        local border = window:getChildById("designResizeBorder")
        if border then window:moveChildToIndex(border, 1) end
    end)
    -- sem ancora de centro (como o painel de Time Spell): a borda de baixo muda a altura sem a janela se mexer
    local height = math.max(EXTRAS_MIN, math.min(EXTRAS_MAX, tonumber(storage.extrasHeight) or 385))
    window:breakAnchors()
    window:setHeight(height)
    local ok, rootWidth, rootHeight = pcall(function()
        local root = g_ui.getRootWidget()
        return root:getWidth(), root:getHeight()
    end)
    if ok and type(rootWidth) == "number" and type(rootHeight) == "number" then
        window:setPosition({ x = math.max(0, math.floor((rootWidth - 300) / 2)), y = math.max(0, math.floor((rootHeight - height) / 2)) })
    else
        window:setPosition({ x = 200, y = 100 })
    end
end

if HIDE_SEPARATORS and extrasWindow then
    pcall(addExtrasGrip, extrasWindow)
    local previous = extrasWindow.onVisibilityChange
    extrasWindow.onVisibilityChange = function(self, visible)
        if previous then previous(self, visible) end
        if visible then
            schedule(120, fitExtras)
        else   -- fechou: se a altura nao e a automatica, o usuario escolheu uma
            local height = self:getHeight()
            if autoHeight and height ~= autoHeight and type(height) == "number" then storage.extrasHeight = height end
        end
    end
end

function DesignRelayout()
    if not HIDE_SEPARATORS then return end
    spacePass(contents.botPanel, 0)
    for _, tab in pairs(contents.botTabs and contents.botTabs.tabs or {}) do spacePass(tab.tabPanel, 0) end
    if extrasWindow and extrasWindow.content then spacePass(extrasWindow.content, 0) end
end

-- fonte e cores do bot em todos os textos das abas. Rotulos e botoes em corText; chaves em
-- corText (ligada) ou branco (desligada); valores, listas e o On/Off de perfil ficam como estao.
local TITLES = { ["Items to loot"] = true, ["Containers for loot"] = true, ["CaveBot Config"] = true }
local painted = {}

-- keep: dentro do editor de waypoints as cores originais ficam (identificam cada acao)
local function paintAll(widget, depth, keep)
    if not widget or depth > 10 then return end
    local id = tostring(widget:getId())
    if id:match("^design") then return end
    local style = tostring(widget:getStyleName())
    if style:find("TextList", 1, true) then return end   -- listas tem cores proprias
    keep = keep or style == "CaveBotEditorPanel"
    local list = {}
    for _, child in ipairs(widget:getChildren() or {}) do list[#list + 1] = child end
    local ok, text = pcall(function() return widget:getText() end)
    text = ok and type(text) == "string" and text or ""
    local input = style:find("TextEdit", 1, true) ~= nil
    local shaded = widget:getChildById("designText") ~= nil

    if (text ~= "" or input) and text ~= "DESIGN DO BOT" and not shaded then
        widget:setFont("verdana-11px-rounded")
        if input then
            painted[#painted + 1] = { widget = widget, white = true }   -- caixas de digitar
        elseif id == "right" or id == "switch" or style:find("ScrollBar", 1, true)
            or style:find("Item", 1, true) then
        -- valor mostrado ou On/Off do perfil: cor original
        elseif keep and not style:find("Switch", 1, true) then
        -- cor original
        elseif TITLES[text] then
            widget:setColor(corText)
            addShadow(widget, text)
        elseif style:find("Switch", 1, true) then
            painted[#painted + 1] = { widget = widget, switch = true }
        else
            painted[#painted + 1] = { widget = widget }
        end
    end
    for _, child in ipairs(list) do paintAll(child, depth + 1, keep) end
end

local function applyColors()
    for _, item in ipairs(painted) do
        local color = corText
        if item.white or (item.switch and not item.widget:isOn()) then color = "#FFFFFF" end
        item.widget:setColor(color)
    end
end

for _, tab in pairs(contents.botTabs and contents.botTabs.tabs or {}) do
    paintAll(tab.tabPanel, 0)
end
if extras then paintAll(extras, 0) end
applyColors()
macro(200, applyColors)   -- o cliente repoe a cor ao passar o mouse ou ligar/desligar

-- botoes das abas (menos Main) com fundo preto a 40%, sem a imagem verde/vermelha: o estado
-- aparece na cor do texto. Caixas de digitar, listas, seletores e barras nao mudam.
local function buttonColor(percent)
    return string.format("#000000%02X", math.floor((percent or 40) * 255 / 100 + 0.5))
end
local BUTTON_BG = buttonColor(storage.botDesign and storage.botDesign.btnAlpha)
local dark = {}
-- ficam com o fundo original: botoes de % na aba HP; Add, Edit, Remove, On/Off e Alarms em Cave/Target
local KEEP_IDS = { switch = true, add = true, edit = true, remove = true, alerts = true }

local function keepsOriginal(widget, tabName)
    local ok, text = pcall(function() return widget:getText() end)
    text = ok and tostring(text) or ""
    if tabName == "hp" then return text:find("%", 1, true) ~= nil end
    if tabName == "cave" or tabName == "target" then
        return KEEP_IDS[tostring(widget:getId())] == true or text == "Alarms"
    end
    return false
end

local function darken(widget, depth, tabName)
    if not widget or depth > 10 then return end
    local style = tostring(widget:getStyleName())
    for _, skip in ipairs({ "ScrollBar", "TextEdit", "ComboBox", "TextList" }) do
        if style:find(skip, 1, true) then return end
    end
    if (style:find("Button", 1, true) or style:find("Switch", 1, true)) and not keepsOriginal(widget, tabName) then
        pcall(function() widget:setImageSource("") end)
        dark[#dark + 1] = widget
    end
    for _, child in ipairs(widget:getChildren() or {}) do darken(child, depth + 1, tabName) end
end

local function applyDark()
    for _, widget in ipairs(dark) do widget:setBackgroundColor(BUTTON_BG) end
end

for _, tab in pairs(contents.botTabs and contents.botTabs.tabs or {}) do
    local tabName = trim(tab:getText()):lower()
    if tabName ~= "main" then darken(tab.tabPanel, 0, tabName) end
end
if extras then darken(extras, 0, "extras") end
applyDark()
macro(500, applyDark)

-- botoes criados depois do design (ex.: IMPORTAR CONFIG) pedem o mesmo fundo dos outros botoes das abas
function DesignDarken(widget)
    darken(widget, 0, "extras")
    applyDark()
end

-- copia do botao DESIGN DO BOT na aba Macros: fixo na borda de baixo, mesmo esquema do IMPORTAR CONFIG
-- (dentro do painel da propria aba, nunca no botPanel: ver configs.lua)
do
    local macrosPanel
    for _, tab in pairs(contents.botTabs and contents.botTabs.tabs or {}) do
        if trim(tab:getText()):lower() == "macros" then macrosPanel = tab.tabPanel end
    end
    local macrosContent = macrosPanel and macrosPanel:getChildById("content")
    if macrosPanel and macrosContent then
        local copy = setupUI([[
BotButton
  id: designCopyButton
  anchors.bottom: parent.bottom
  anchors.left: parent.left
  anchors.right: parent.right
  margin-left: 3
  margin-right: 11
  margin-bottom: 3
  height: 20
  text: DESIGN DO BOT
  font: verdana-11px-rounded
  color: ]] .. corText .. [[

]], macrosPanel)
        copy.onClick = open.onClick
        designCopy = copy
        DesignDarken(copy)
        macrosContent:setMarginBottom(5 + 28)   -- a lista da aba reserva o espaco do botao embaixo
    end
end

-- abas (Main, Cave, ...) dividem a largura do bot: so a caixa de cada aba cresce, a fonte nao muda.
-- Em bot estreito demais elas ficam no tamanho normal.
local TAB_FONT = ""   -- fonte das abas; "" volta a original (reinicie o bot)
local natural = nil

local function setTabFont(tabs)
    if TAB_FONT == "" then return end
    for _, tab in ipairs(tabs) do tab:setFont(TAB_FONT) end
end

local function applyWidths(tabs, widths)
    for i, tab in ipairs(tabs) do
        if tab:getWidth() ~= widths[i] then
            pcall(function() tab:setTextHorizontalAutoResize(false) end)
            tab:setWidth(widths[i])
        end
    end
end

local function fitTabs()
    local bar = contents.botTabs
    local tabs = bar and bar.tabs
    if not tabs or #tabs == 0 then return end
    if not natural or #natural ~= #tabs then
        natural = {}
        for i, tab in ipairs(tabs) do natural[i] = tab:getWidth() end
    end
    local total = 0
    for _, width in ipairs(natural) do total = total + width end
    -- largura util menos as margens e o espaco de 1 px entre as abas
    local extra = math.max(0, contents:getWidth() - 4 - (#tabs - 1) - total)
    local each, rest = math.floor(extra / #tabs), extra % #tabs
    local widths = {}
    for i = 1, #tabs do widths[i] = natural[i] + each + (i <= rest and 1 or 0) end
    applyWidths(tabs, widths)
    -- memoriza para a proxima carga ja nascer no tamanho certo
    storage.designTabs = { font = TAB_FONT, bot = modules.game_bot.botWindow:getWidth(), widths = widths }
end

-- na propria carga (antes de desenhar): usa o que foi memorizado para esta largura do bot
local function startTabs()
    local tabs = contents.botTabs and contents.botTabs.tabs
    if not tabs or #tabs == 0 then return end
    setTabFont(tabs)   -- antes de medir o tamanho natural
    natural = {}
    for i, tab in ipairs(tabs) do natural[i] = tab:getWidth() end
    local saved = storage.designTabs
    if saved and saved.font == TAB_FONT and saved.bot == modules.game_bot.botWindow:getWidth() and #saved.widths == #tabs then
        applyWidths(tabs, saved.widths)
    else
        fitTabs()
    end
end

startTabs()
macro(500, function()
    local tabs = contents.botTabs and contents.botTabs.tabs
    if tabs then setTabFont(tabs) end   -- o cliente pode repor a fonte ao trocar de aba
    fitTabs()                           -- so muda algo se o usuario mudar a largura
end)

-- segunda janela: escurecimento, opacidade dos botoes, barra de vida e temas
local THEME_FIELDS = { "color", "image", "width", "height", "barColor", "dim", "btnAlpha", "barScale", "panelOpacity" }

local more = setupUI([[
UIWindow
  size: 420 580
  background-color: #000000B0
  focusable: true
  draggable: true
  anchors.centerIn: parent
  padding-top: 38
  padding-left: 18
  padding-right: 18
  padding-bottom: 12

  Label
    id: designMoreHeader
    anchors.top: parent.top
    anchors.left: parent.left
    anchors.right: parent.right
    margin-top: -28
    margin-left: -18
    margin-right: -18
    text-align: center
    font: verdana-11px-rounded
    text: ~~ MAIS AJUSTES ~~
    color: #FFFFFF

  Button
    id: designMoreX
    text: X
    anchors.top: parent.top
    anchors.right: parent.right
    margin-top: -32
    margin-right: -14
    size: 16 16
    color: #FF5555
    font: verdana-11px-rounded

  Label
    id: dimLabel
    anchors.top: parent.top
    anchors.left: parent.left
    text-auto-resize: true
    margin-top: 6

  HorizontalScrollBar
    id: dimScroll
    anchors.top: dimLabel.bottom
    anchors.left: parent.left
    anchors.right: parent.right
    margin-top: 6
    minimum: 0
    maximum: 80
    step: 5

  Label
    id: alphaLabel
    anchors.top: dimScroll.bottom
    anchors.left: parent.left
    text-auto-resize: true
    margin-top: 12

  HorizontalScrollBar
    id: alphaScroll
    anchors.top: alphaLabel.bottom
    anchors.left: parent.left
    anchors.right: parent.right
    margin-top: 6
    minimum: 0
    maximum: 100
    step: 5

  Label
    id: scaleLabel
    anchors.top: alphaScroll.bottom
    anchors.left: parent.left
    text-auto-resize: true
    margin-top: 12

  HorizontalScrollBar
    id: scaleScroll
    anchors.top: scaleLabel.bottom
    anchors.left: parent.left
    anchors.right: parent.right
    margin-top: 6
    minimum: 60
    maximum: 150
    step: 5

  Label
    id: panelLabel
    anchors.top: scaleScroll.bottom
    anchors.left: parent.left
    text-auto-resize: true
    margin-top: 12

  HorizontalScrollBar
    id: panelScroll
    anchors.top: panelLabel.bottom
    anchors.left: parent.left
    anchors.right: parent.right
    margin-top: 6
    minimum: 10
    maximum: 100
    step: 5

  Button
    id: hideBar
    anchors.top: panelScroll.bottom
    anchors.left: parent.left
    margin-top: 10
    width: 200

  HorizontalSeparator
    id: line
    anchors.top: hideBar.bottom
    anchors.left: parent.left
    anchors.right: parent.right
    margin-top: 12

  Label
    id: nameLabel
    anchors.top: line.bottom
    anchors.left: parent.left
    text: Salvar o visual atual como tema:
    text-auto-resize: true
    margin-top: 10

  TextEdit
    id: themeName
    anchors.top: nameLabel.bottom
    anchors.left: parent.left
    margin-top: 6
    width: 220

  Button
    id: saveTheme
    text: Salvar
    anchors.verticalCenter: themeName.verticalCenter
    anchors.left: themeName.right
    margin-left: 8
    width: 90

  ComboBox
    id: themeList
    anchors.top: themeName.bottom
    anchors.left: parent.left
    margin-top: 10
    width: 160

  Button
    id: useTheme
    text: Usar
    anchors.verticalCenter: themeList.verticalCenter
    anchors.left: themeList.right
    margin-left: 8
    width: 70

  Button
    id: deleteTheme
    text: Excluir
    anchors.verticalCenter: themeList.verticalCenter
    anchors.left: useTheme.right
    margin-left: 6
    width: 76

  Label
    id: status
    anchors.top: themeList.bottom
    anchors.left: parent.left
    anchors.right: parent.right
    margin-top: 8
    height: 28
    text-wrap: true

  Button
    id: closeButton
    text: Fechar
    anchors.right: parent.right
    anchors.bottom: parent.bottom
    margin-right: 6
    margin-bottom: 4
    width: 70
]], g_ui.getRootWidget())
more:hide()
if BotPanelSkin and BotPanelSkin.grip then BotPanelSkin.grip(more, true) end
if BotPanelSkin then BotPanelSkin.register(more, 69) end

local loading, selected = false, nil

local function showHidden()
    more.hideBar:setText(storage.playerBarHidden and "Barra de vida: escondida" or "Barra de vida: visivel")
end

local function themeNames()
    local names = {}
    for name in pairs(storage.designThemes or {}) do names[#names + 1] = name end
    table.sort(names)
    return names
end

local function fillThemes(choose)
    more.themeList:clearOptions()
    selected = nil
    for _, name in ipairs(themeNames()) do
        more.themeList:addOption(name)
        selected = selected or name
    end
    if choose then
        selected = choose
        more.themeList:setCurrentOption(choose)
    end
end

more.themeList.onOptionChange = function(widget, text) selected = text end

local function dimChanged(value)
    more.dimLabel:setText("Escurecer a imagem de fundo: " .. value .. "%")
    if loading then return end
    keep("dim", value)
    dimImage(value)
end

local function alphaChanged(value)
    more.alphaLabel:setText("Opacidade do fundo dos botoes: " .. value .. "%")
    if loading then return end
    keep("btnAlpha", value)
    BUTTON_BG = buttonColor(value)
    applyDark()
end

-- opacidade do fundo de TODOS os paineis do bot (BotPanelSkin.lua)
local function panelChanged(value)
    more.panelLabel:setText("Opacidade do fundo dos paineis: " .. value .. "%")
    if loading then return end
    keep("panelOpacity", value)
    if BotPanelSkin then BotPanelSkin.apply(value) end
end

local function scaleChanged(value)
    more.scaleLabel:setText("Tamanho da barra de vida: " .. value .. "%")
    if loading then return end
    keep("barScale", value)
    if PlayerBarDesign then PlayerBarDesign.apply(value) end
end

more.dimScroll.onValueChange = function(widget, value) dimChanged(value) end
more.alphaScroll.onValueChange = function(widget, value) alphaChanged(value) end
more.scaleScroll.onValueChange = function(widget, value) scaleChanged(value) end
more.panelScroll.onValueChange = function(widget, value) panelChanged(value) end

more.hideBar.onClick = function()
    if not PlayerBarDesign then
        more.status:setText("Barra de vida indisponivel.")
        return
    end
    PlayerBarDesign.setHidden(not storage.playerBarHidden)
    showHidden()
end

more.saveTheme.onClick = function()
    local name = trim(more.themeName:getText())
    if name == "" then
        more.status:setText("Escreva um nome para o tema.")
        return
    end
    local saved, theme = storage.botDesign or {}, {}
    for _, field in ipairs(THEME_FIELDS) do theme[field] = saved[field] end
    theme.color = corText
    theme.width = saved.width or modules.game_bot.botWindow:getWidth()
    theme.height = saved.height or modules.game_bot.botWindow:getHeight()
    theme.barHidden = storage.playerBarHidden == true
    storage.designThemes = storage.designThemes or {}
    storage.designThemes[name] = theme
    fillThemes(name)
    more.status:setText("Tema salvo: " .. name)
end

more.useTheme.onClick = function()
    local theme = selected and storage.designThemes and storage.designThemes[selected]
    if not theme then
        more.status:setText("Nenhum tema salvo.")
        return
    end
    local copy = {}
    for _, field in ipairs(THEME_FIELDS) do copy[field] = theme[field] end
    storage.botDesign = copy
    storage.playerBarHidden = theme.barHidden == true
    reload()
end

more.deleteTheme.onClick = function()
    if not selected or not storage.designThemes or not storage.designThemes[selected] then
        more.status:setText("Nenhum tema salvo.")
        return
    end
    local name = selected
    storage.designThemes[name] = nil
    fillThemes()
    more.status:setText("Tema excluido: " .. name)
end

more.closeButton.onClick = function() more:hide() end
more.designMoreX.onClick = function() more:hide() end
bindCloseX(more, more.designMoreX)


window.moreButton.onClick = function()
    local saved = storage.botDesign or {}
    loading = true
    more.dimScroll:setValue(saved.dim or 0)
    more.alphaScroll:setValue(saved.btnAlpha or 40)
    more.scaleScroll:setValue(saved.barScale or 100)
    more.panelScroll:setValue(saved.panelOpacity or 70)
    panelChanged(saved.panelOpacity or 70)
    dimChanged(saved.dim or 0)
    alphaChanged(saved.btnAlpha or 40)
    scaleChanged(saved.barScale or 100)
    loading = false
    showHidden()
    fillThemes()
    more.status:setText("")
    more:show()
    more:raise()
    more:focus()
end

-- painel "Enemy Spells" na tela: titulo com contorno preto fino e, segurando Ctrl, arrastar pelo titulo.
local function setupEnemyPanel()
    local panel = timeEnemy and timeEnemy.widget
    if not panel then return end
    local title = panel:getText()
    local gotColor, color = pcall(function() return panel:getColor() end)
    panel:setText("")

    -- copia do titulo deslocada dx/dy px (o contorno sao copias pretas ao redor)
    local function copy(id, textColor, dx, dy)
        local label = setupUI("Label\n  id: " .. id .. "\n  anchors.top: parent.top\n"
            .. "  anchors.horizontalCenter: parent.horizontalCenter\n  size: 150 20\n  text-align: center\n"
            .. "  font: sans-bold-16px\n  phantom: true\n  margin-top: " .. (1 + dy) .. "\n"
            .. "  margin-left: " .. math.max(0, dx) .. "\n  margin-right: " .. math.max(0, -dx) .. "\n", panel)
        label:setText(title)
        label:setColor(textColor)
        return label
    end
    for i, offset in ipairs({ { -1, -1 }, { 0, -1 }, { 1, -1 }, { -1, 0 }, { 1, 0 }, { -1, 1 }, { 0, 1 }, { 1, 1 } }) do
        copy("designOutline" .. i, "#000000", offset[1], offset[2])
    end
    local handle = copy("designEnemyTitle", gotColor and color or "#FFFFFF", 0, 0)   -- por ultimo: em cima

    local saved = storage.enemyPanelPos
    if saved then
        panel:breakAnchors()
        panel:setPosition(saved)
    end

    handle.onDragEnter = function(widget, mousePos)
        if not g_keyboard.isCtrlPressed() then return false end
        panel:breakAnchors()
        widget.movingReference = { x = mousePos.x - panel:getX(), y = mousePos.y - panel:getY() }
        return true
    end
    handle.onDragMove = function(widget, mousePos)
        local area = panel:getParent():getRect()
        local x = math.min(math.max(area.x, mousePos.x - widget.movingReference.x), area.x + area.width - panel:getWidth())
        local y = math.min(math.max(area.y, mousePos.y - widget.movingReference.y), area.y + area.height - panel:getHeight())
        panel:move(x, y)
        storage.enemyPanelPos = { x = x, y = y }
        return true
    end

    -- sem Ctrl o titulo ignora o mouse e os cliques passam para o jogo
    local editing = nil
    macro(50, function()
        local ctrl = g_keyboard.isCtrlPressed()
        if ctrl == editing then return end
        editing = ctrl
        handle:setPhantom(not ctrl)
        handle:setDraggable(ctrl)
        handle:setBackgroundColor(ctrl and "#00000066" or "alpha")
        if ctrl then panel:raise() end
    end)
end
setupEnemyPanel()

-- texto "Inimigos | Porcentagem | Vida": segurando Ctrl, arrastar (mesmo modo da barra de vida).
local function setupInfoText()
    local text = informationWidget and informationWidget.showText
    if not text then return end
    -- a faixa do topo da tela e coberta pela barra do cliente, que nao deixa pegar o texto
    local TOP = 60
    local saved = storage.widgetPos and storage.widgetPos.showText
    if saved and saved.x and saved.y then
        text:breakAnchors()
        text:setPosition({ x = saved.x, y = math.max(saved.y, TOP) })
    else
        text:breakAnchors()
        text:setPosition({ x = 500, y = TOP })
    end

    local function remember(widget)
        storage.widgetPos = storage.widgetPos or {}
        storage.widgetPos.showText = { x = widget:getX(), y = widget:getY() }
    end
    text.onDragEnter = function(widget, mousePos)
        if not g_keyboard.isCtrlPressed() then return false end
        widget:breakAnchors()
        widget.movingReference = { x = mousePos.x - widget:getX(), y = mousePos.y - widget:getY() }
        return true
    end
    text.onDragMove = function(widget, mousePos)
        local area = widget:getParent():getRect()
        local x = math.min(math.max(area.x, mousePos.x - widget.movingReference.x), area.x + area.width - widget:getWidth())
        local y = math.min(math.max(area.y + TOP, mousePos.y - widget.movingReference.y), area.y + area.height - widget:getHeight())
        widget:move(x, y)
        remember(widget)
        return true
    end
    text.onDragLeave = function() return true end

    -- sem Ctrl o texto ignora o mouse e os cliques passam para o jogo
    local editing = nil
    macro(50, function()
        local ctrl = g_keyboard.isCtrlPressed()
        if ctrl == editing then return end
        editing = ctrl
        text:setPhantom(not ctrl)
        text:setDraggable(ctrl)
        text:setBackgroundColor(ctrl and "#00000066" or "#00000000")
        if ctrl then text:raise() end
    end)
end
setupInfoText()
