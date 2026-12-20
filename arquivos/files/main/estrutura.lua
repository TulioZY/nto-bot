-- load all otui files, order doesn't matter
local configName = modules.game_bot.contentsPanel.config:getCurrentOption().text

local configFiles = g_resources.listDirectoryFiles("/bot/" .. configName .. "/files/main", true, false)
for i, file in ipairs(configFiles) do
    local ext = file:split(".")
    if ext[#ext]:lower() == "ui" or ext[#ext]:lower() == "otui" then
        g_ui.importStyle(file)
    end
end

local function loadScript(name)
    return dofile("/files/main/" .. name .. ".lua")
end

-- here you can set manually order of scripts
-- libraries should be loaded first
local luaFiles = {
    "main",
    "vlib",
    "new_cavebot_lib",
    "configs", -- do not change this and above
    "cavebot_loader",
    "playerlist",
    "barra_de_vida", -- barra de vida do jogador na tela (PlayerBarDesign, usada pelo design)
    "spyy_level"
}

for i, file in ipairs(luaFiles) do
    loadScript(file)
end

------------------------- TAMANHO DO BOT ----------------------------

modules.game_bot.botWindow:setWidth(300)--Largura
modules.game_bot.botWindow:setHeight(535)--Altura

------------------------- COR EDITE ----------------------------

local ll = modules.game_bot.contentsPanel.editConfig
macro(500, function()
    ll:setText("Edit")
    ll:setColor(corText)
    ll:setFont("verdana-11px-rounded")
end)

------------------------- COR NOME CUSTOM ----------------------------

local qw = modules.game_bot.contentsPanel.config
macro(500, function()
    qw:setColor(corText)
    qw:setFont("verdana-11px-rounded")
end)


------------------------- ESTRUTURA DO BOT --------------------------
function updateButtonsBot()
    modules.game_bot.botWindow:setImageSource()
    modules.game_bot.botWindow:setBackgroundColor("black")
    modules.game_bot.botWindow:setBorderWidth(1)
    modules.game_bot.botWindow:setBorderColor("black")
end
updateButtonsBot()

local count = 0
local function removeSeparators()
    for _, i in pairs(modules.game_bot.botWindow.contentsPanel:getChildren()) do
        if count >= 2 then break end
        if i:getStyleName() == "HorizontalSeparator" then
            i:destroy()
            count = count + 1
        end
    end
end
removeSeparators()

------------------------- TABS COLOR ------------------------

local botTabs = modules.game_bot.contentsPanel and modules.game_bot.contentsPanel.botTabs
if botTabs and botTabs.tabs then
    for _, tab in pairs(botTabs.tabs) do
        tab:setColor(corText)
        tab:setBorderColor("black")

        -- Sobrescreve eventos para impedir mudanças de cor
        function tab:onHoverChange(hovered)
            self:setColor(corText)
            self:setBorderColor("black")
        end

        function tab:onStyleApply()
            self:setColor(corText)
            self:setBorderColor("black")
        end
    end
end

------------------------- IMAGEM ----------------------------

-- imagem padrao: a primeira .png da pasta images, em ordem alfabetica (mesma ordem do painel Design)
local imagesDir = "/bot/" .. configName .. "/images"
local images = {}
for _, file in ipairs(g_resources.listDirectoryFiles(imagesDir, false, false) or {}) do
    local name = file:match("[^/]+$")
    if name and name:lower():match("%.png$") then table.insert(images, name) end
end
table.sort(images)
if images[1] then
    modules.game_bot.contentsPanel.botPanel:setImageSource(imagesDir .. "/" .. images[1])
    modules.game_bot.contentsPanel.botPanel:setImageColor("#FFFFFF")
end
