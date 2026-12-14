-- Carrega os paineis da pasta paineis\ (a ordem importa). Se um painel falhar, os outros continuam.
-- Para voltar ao modo antigo: history\20261205-organizar-kakashi\Desfazer-Organizacao.py
setDefaultTab("User")   -- aba que este arquivo herdava do zz_LimparBags (agora fixa, independente do modo)
local PANELS = { "zz_Buffs", "zz_Combo", "zz_Fugas", "zz_Keys", "zz_MainHover", "zz_PlayerList", "zz_SenseEfeito", "zz_TimeEnemy", "zz_TimeSpell" }
for _, name in ipairs(PANELS) do
  local ok, err = pcall(dofile, "paineis/" .. name .. ".lua")
  if not ok then warn("[Paineis] erro em " .. name .. ": " .. tostring(err)) end
end
