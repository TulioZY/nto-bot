-- Farm 2/2: carrega DEPOIS do zz_Design e do zz_Paineis (como estes arquivos ja carregavam).
-- Carrega, na ordem, os arquivos da pasta farm\ (so no modo Farm; no modo PVP nao carrega nada daqui).
-- Se um arquivo falhar, os outros continuam.
-- botao RESET SENSE (Sense.lua): criado por ultimo, depois de tudo, para ficar no fim da aba Main (nos dois modos)
if ModoBot and ModoBot.pvp then
  if SenseResetUI then pcall(SenseResetUI.create) end
  return
end

local FILES = {
  "zz_HuntResumo",
  "zz_LimparBags",
  "zz_RotaFarm",
  "zz_RotaGravada",
}
-- arquivo que o personagem nao tem (ex.: zz_RotaGravada so existe em alguns) e pulado sem aviso
local okName, configName = pcall(function() return modules.game_bot.contentsPanel.config:getCurrentOption().text end)
local function exists(name)
  if not okName then return true end
  local ok, found = pcall(g_resources.fileExists, "/bot/" .. configName .. "/farm/" .. name .. ".lua")
  return not (ok and found == false)
end
for _, name in ipairs(FILES) do
  if exists(name) then
    local ok, err = pcall(dofile, "farm/" .. name .. ".lua")
    if not ok then warn("[Farm] erro em " .. name .. ": " .. tostring(err)) end
  end
end
if SenseResetUI then pcall(SenseResetUI.create) end
