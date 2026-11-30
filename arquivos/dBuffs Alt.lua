setDefaultTab("Macros")
local buffsalt = UI.Label()
buffsalt:setColor(corText)
buffsalt:setText("~~ Buffs Alternativos ~~")

UI.Separator()

storage.buffzConfig = storage.buffzConfig or "kekkei genkai, Buff"

addTextEdit("kekkei genkai, Buff", storage.buffzConfig, function(widget, text)
  storage.buffzConfig = text;
end);

ComboLabBuffsAltMacro = macro(2000, 'Buffs Alt', function()
  local buffzConfig = storage.buffzConfig:split(',');
  if isInPz() or (stopCombo and stopCombo >= now) then return; end
  if player:getSkillLevel(3) <= 25 and hppercent() > 60 then
      say(buffzConfig[1])
  end
  if player:getSkillLevel(3) <= 60 and hppercent() > 60 then
      say(buffzConfig[2])
  end
end);