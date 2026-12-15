-- Farm 1/2: carrega ANTES do zz_Design (o Design pinta os botoes que ja existem nessa hora).
-- Carrega, na ordem, os arquivos da pasta farm\ (so no modo Farm; no modo PVP nao carrega nada daqui).
-- Se um arquivo falhar, os outros continuam.
if ModoBot and ModoBot.pvp then setDefaultTab("Macros") return end   -- mesma aba dos arquivos seguintes (zz_ColorPicker, zz_Design) nos dois modos

local FILES = {
  "Combo Lab",
  "aLoot",
  "autoCavebot",
  "autoHagoromo",
  "autoSagas",
  "zz_AutoDungeon",
  "zz_BattlePass_Blocos",
  "zz_BattlePass_Task",
  "zz_CaveHagoromo",
  "zz_CaveZoltan",
  "zz_CfilaDiaria",
  "zz_CmultiCliente",
  "zz_CmultiControle",
  "Util_3Morte",
}
for _, name in ipairs(FILES) do
  local ok, err = pcall(dofile, "farm/" .. name .. ".lua")
  if not ok then warn("[Farm] erro em " .. name .. ": " .. tostring(err)) end
end
setDefaultTab("Macros")   -- aba padrao que os arquivos seguintes (zz_ColorPicker, zz_Design) ja herdavam antes
