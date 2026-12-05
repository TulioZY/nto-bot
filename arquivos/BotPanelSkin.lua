-- Fundo dos paineis do bot (Fugas, Combo, Keys, Buffs, Time Spell, Sense, Registro de morte, Combo Lab, Player List...).
-- Carrega primeiro (nome com B). Cada painel chama BotPanelSkin.register(janela, opacidade_padrao_em_%).
-- A opacidade unica fica em storage.botDesign.panelOpacity (DESIGN DO BOT > Mais ajustes); sem valor, cada painel
-- usa o seu padrao. Funciona sozinho: se este arquivo faltar, os paineis seguem com o fundo de sempre.
BotPanelSkin = BotPanelSkin or {}

local registered = {}

local function chosen()
  local ok, value = pcall(function() return storage.botDesign and tonumber(storage.botDesign.panelOpacity) end)
  if ok and value then return math.max(0, math.min(100, value)) end
  return nil
end

-- cor de fundo (preto) para uma opacidade em %
function BotPanelSkin.color(percent)
  return string.format("#000000%02X", math.floor(255 * math.max(0, math.min(100, percent)) / 100 + 0.5))
end

function BotPanelSkin.register(window, defaultPercent)
  if not window then return end
  window.botPanel = true
  registered[#registered + 1] = { window = window, default = defaultPercent or 70 }
  pcall(function() window:setBackgroundColor(BotPanelSkin.color(chosen() or defaultPercent or 70)) end)
end

-- percent = nil volta ao padrao de cada painel
function BotPanelSkin.apply(percent)
  for _, item in ipairs(registered) do
    pcall(function() item.window:setBackgroundColor(BotPanelSkin.color(percent or item.default)) end)
  end
end

function BotPanelSkin.current() return chosen() end
