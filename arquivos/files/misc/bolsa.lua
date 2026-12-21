-- Abre ao logar somente a bolsa equipada (slot das costas). Nao abre as bolsas de dentro dela.
setDefaultTab("User")
local host = extrasWindow and extrasWindow.content and extrasWindow.content.left   -- painel EXTRAS (se nao existir, fica na aba)

local accent = corText or "#F072DC"
local BACK_SLOT = 3

if storage.utilBag == nil then storage.utilBag = true end

-- no painel CONFIGS (aba Itens) a chave aparece sem titulo proprio
local separator = UI.Separator(host)
local title = UI.Label("~~ Utilidades ~~", host)
title:setColor(accent)

local button = setupUI([[
BotSwitch
  height: 20
  margin-top: 2
  text: ABRIR BOLSA AO LOGAR
  text-align: center
  font: verdana-11px-rounded
  image-source:
  background-color: #00000066
  $on:
    color: ]] .. accent .. [[

  $!on:
    color: #FFFFFF
]], host)

if ConfigsParts then
    pcall(function() separator:destroy() end)
    pcall(function() title:destroy() end)
    ConfigsParts.add("itens", 30, button)
end

local tries, nextTry = 0, now + 2000   -- espera o inventario e as janelas do login

-- usar uma bolsa ja aberta a fecharia, entao confere antes
local function isOpen(back)
    for _, container in pairs(g_game.getContainers()) do
        local item = container:getContainerItem()
        if item and item:getId() == back:getId() and not container:hasParent() then return true end
    end
    return false
end

button:setOn(storage.utilBag)
button.onClick = function()
    storage.utilBag = not storage.utilBag
    button:setOn(storage.utilBag)
    tries, nextTry = 0, now
end

macro(500, function()
    if not storage.utilBag or tries >= 3 or now < nextTry then return end
    local back = player:getInventoryItem(BACK_SLOT)
    if not back then return end
    if isOpen(back) then tries = 3 return end   -- pronto; se voce fechar depois, nao reabre
    tries, nextTry = tries + 1, now + 2000
    g_game.open(back)
end)
