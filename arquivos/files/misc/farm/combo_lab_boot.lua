-- Combo Lab v1.4. Staging entrypoint. Libraries are loaded only when the COMBO LAB button is clicked.
-- No observer, cast, item movement or active-combo mutation at initialization.
local app,failed,loaded
-- arquivo unico do laboratorio: carregado ja na subida (o painel de Combo tambem le o ultimo resultado)
dofile('/files/misc/combo_lab/archive.lua')
local function initialize()
    local config=modules.game_bot.contentsPanel.config:getCurrentOption().text
    assert(type(config)=='string' and not config:find('[/\\]') and config~='..','Config invalida')
    local base='/bot/'..config..'/'
    if not loaded then
        for _,file in ipairs({'core','collector','session','equipment','executor','integration','persistence','evidence','measurements','trials','workflow','combo_bridge','rotation_trials','equipment_adapter','equipment_transaction','calibration_cache','calibration','automatic','runtime','ui'}) do dofile('/files/misc/combo_lab/'..file..'.lua') end
        loaded=true
    end
    local player=g_game.getLocalPlayer();assert(player,'Personagem indisponivel')
    local scope,err=ComboLabPersistence.scope(player:getName(),g_game.getWorldName(),config,g_game.getClientVersion());assert(scope,err)
    local dir=base..'storage/'
    local function sameScope()
        local p=g_game.getLocalPlayer()
        return g_game.getClientVersion()==scope.clientVersion and p and p:getName()==scope.character and g_game.getWorldName()==scope.world and modules.game_bot.contentsPanel.config:getCurrentOption().text==scope.config
    end
    local files={
        read=function(file) assert(sameScope(),'Escopo mudou');return ComboLabArchive.read(file) end,
        write=function(file,data) assert(sameScope(),'Escopo mudou');return ComboLabArchive.write(file,data) end,
        encode=function(d) return json.encode(d,2) end,decode=function(raw) return json.decode(raw) end
    }
    local persist=ComboLabPersistence.new(files,scope)
    -- Host has no demonstrated unregister contract. Register once, only after opt-in;
    -- after Stop/timeout callbacks are inert and retain no event payloads.
    local sink,registered=false,false
    local cooldownRegistered={}
    local cooldownAllowed=false
    local function subscribe(fn,options)
        assert(type(onTalk)=='function' and type(onTextMessage)=='function','Eventos indisponiveis')
        if not registered then
            registered=true
            onTalk(function(name,level,mode,text) if ComboLabRuntime then ComboLabRuntime:receive('talk',name,mode,text) end;if sink then sink('talk',name,mode,text) end end)
            onTextMessage(function(mode,text) if ComboLabRuntime then ComboLabRuntime:receive('text',nil,mode,text) end;if sink then sink('text',nil,mode,text) end end)
        end
        cooldownAllowed=options and options.cooldowns==true
        if cooldownAllowed then
            for _,event in ipairs({'onSpellCooldown','onGroupSpellCooldown'}) do
                local hook=event=='onSpellCooldown' and onSpellCooldown or onGroupSpellCooldown
                if type(hook)=='function' and not cooldownRegistered[event] then
                    local kind=event
                    hook(function(id,value) if sink and cooldownAllowed then sink(kind,nil,id,value) end end)
                    cooldownRegistered[event]=true
                end
            end
        end
        sink=fn
        return function() sink=nil;cooldownAllowed=false end
    end
    local function finite(n) return type(n)=='number' and n==n and n>=0 and n<math.huge end
    local function alias(v)
        if type(v)~='string' then return nil end
        local s=v:match('^%s*(.-)%s*$'):lower()
        if s~='' then return s end
    end
    -- Read-only configured duration (ms), never cooldownSpells/learned evidence.
    local function lookupCooldown(c)
        if type(c)=='string' then c={spellCast=c,orangeSpell=c} end
        if not sameScope() or type(c)~='table' or type(storageProfiles)~='table' or type(storageProfiles.comboSpells)~='table' then return nil end
        local cast,orange=alias(c.spellCast),alias(c.orangeSpell)
        local result
        for _,entry in pairs(storageProfiles.comboSpells) do
            if type(entry)=='table' and entry.enabled==true then
                local ec,eo=alias(entry.spellCast),alias(entry.orangeSpell)
                if (cast and (cast==ec or cast==eo)) or (orange and (orange==ec or orange==eo)) then
                    local cd=entry.cooldown
                    if not finite(cd) or cd<=0 or (result and result~=cd) then return nil end
                    result=cd
                end
            end
        end
        return result
    end
    -- No equipment roles, physical identity or mutation are inferred here.
    local function call(object,key,...)
        if object==nil then return nil,'absent' end
        local ok,method=pcall(function() return object[key] end)
        if not ok or type(method)~='function' then return nil,'absent' end
        local good,value=pcall(method,object,...)
        if not good then return nil,'error' end
        return value,value==nil and 'empty' or 'observed'
    end
    local function gameCall(key)
        local ok,value=pcall(function()
            if not g_game or type(g_game[key])~='function' then return nil end
            return g_game[key]()
        end)
        return ok and value or nil
    end
    local function scalar(v)
        if type(v)=='boolean' or (type(v)=='string' and #v<=256) or finite(v) then return v end
    end
    local function position(v)
        if type(v)~='table' then return nil end
        local out={}
        for _,k in ipairs({'x','y','z'}) do if finite(v[k]) then out[k]=v[k] end end
        return (out.x~=nil or out.y~=nil or out.z~=nil) and out or nil
    end
    local function item(value,status)
        local out={status=status or (value and 'observed' or 'empty')}
        if value then
            out.id=scalar(call(value,'getId'));out.count=scalar(call(value,'getCount'))
            out.position=position(call(value,'getPosition'))
        end
        return out
    end
    local function observeContext()
        assert(sameScope(),'Escopo mudou')
        local p=gameCall('getLocalPlayer')
        local out={schema='combo-lab-context-v1',now=finite(now) and now or nil,
            clientVersion=scalar(gameCall('getClientVersion')),constants={},inventory={},containers={},
            identity='observations_only_no_physical_identity'}
        for _,side in ipairs({'Right','Left','Back'}) do
            local primary,aliasValue
            if side=='Right' then primary=InventorySlotRight;aliasValue=SlotRight
            elseif side=='Left' then primary=InventorySlotLeft;aliasValue=SlotLeft
            else primary=InventorySlotBack;aliasValue=SlotBack end
            out.constants['InventorySlot'..side]={status=primary==nil and 'absent' or 'present',value=scalar(primary)}
            out.constants['Slot'..side]={status=aliasValue==nil and 'absent' or 'present',value=scalar(aliasValue)}
            local slot=finite(primary) and primary or (finite(aliasValue) and aliasValue or nil)
            local v,status
            if slot then v,status=call(p,'getInventoryItem',slot) else status='constant_absent' end
            out.inventory[side]=item(v,status);out.inventory[side].slot=slot
        end
        out.inventoryAll={};out.inventoryRange={first=InventorySlotFirst,last=InventorySlotLast}
        if finite(InventorySlotFirst) and finite(InventorySlotLast) and InventorySlotFirst<=1 and InventorySlotLast>=10 and InventorySlotLast<=32 then
            for slot=InventorySlotFirst,InventorySlotLast do local v,status=call(p,'getInventoryItem',slot);local row=item(v,status);row.slot=slot;out.inventoryAll[#out.inventoryAll+1]=row end
        else out.inventoryRange.status='unknown' end
        out.resources={mana=scalar(call(p,'getMana')),maxMana=scalar(call(p,'getMaxMana')),health=scalar(call(p,'getHealthPercent'))}
        local containers=gameCall('getContainers')
        out.containersStatus=type(containers)=='table' and 'observed' or 'absent'
        if type(containers)=='table' then
            for key,c in pairs(containers) do
                if #out.containers>=32 then out.containersTruncated=true;break end
                local ci,cs=call(c,'getContainerItem')
                local row={key=scalar(key),id=scalar(call(c,'getId')),containerItem=item(ci,cs),
                    itemsCount=scalar(call(c,'getItemsCount')),capacity=scalar(call(c,'getCapacity')),items={}}
                local children,status=call(c,'getItems');row.itemsStatus=status
                if type(children)=='table' then
                    for childKey,child in pairs(children) do
                        if #row.items>=256 then row.itemsTruncated=true;break end
                        local snapshot=item(child);snapshot.key=scalar(childKey);row.items[#row.items+1]=snapshot
                    end
                end
                out.containers[#out.containers+1]=row
            end
        end
        local target=gameCall('getAttackingCreature')
        out.target={status=target and 'observed' or 'absent'}
        if target then
            out.target.id=scalar(call(target,'getId'));out.target.name=scalar(call(target,'getName'))
            out.target.hp=scalar(call(target,'getHealthPercent'));out.target.position=position(call(target,'getPosition'))
        end
        local states,status=call(p,'getStates');out.buffs={status=status,states=scalar(states)}
        return out
    end
    local lastClock
    local adapter={observeContext=observeContext,evidence=ComboLabEvidence,scope=scope,persistence=persist,core=ComboLabCore,subscribe=subscribe,lookupCooldown=lookupCooldown,
        wallTime=function() return os.time() end,
        -- C_Loader findCD/onTalk measures now - spellTime[1] in milliseconds.
        -- os.time is only report metadata above; never a capture-clock fallback.
        clock=function()
            assert(sameScope(),'Escopo mudou')
            local t=now
            assert(finite(t),'Relogio now indisponivel: esperado numero finito em ms')
            if lastClock and t<lastClock then lastClock=t;assert(false,'Relogio now regrediu') end
            lastClock=t;return t
        end,
        target=function() local t=g_game.getAttackingCreature();if t then return {id=t:getId(),name=t:getName()} end end,
        showReport=function(raw)
            local w=setupUI([[
MainWindow
  text: Combo Lab - RAW nao validado (copiar manualmente)
  size: 650 450
  anchors.centerIn: parent
  TextEdit
    id: raw
    anchors.fill: parent
    margin: 25 10 35 10
    multiline: true
  Button
    id: close
    text: Fechar
    anchors.bottom: parent.bottom
    anchors.horizontalCenter: parent.horizontalCenter
    width: 100
]],g_ui.getRootWidget())
            w.raw:setText(raw);w.close.onClick=function() w:destroy() end;w.onEscape=w.close.onClick
        end}
    -- Capture the active state of each independent Buffs macro. A failure to
    -- locate/read either handle blocks the experiment rather than disabling
    -- arbitrary macros based on names.
    local function altState(handle)
        -- o Buffs Alt foi removido do bot (o painel de Buffs faz o "garantir pelo ML"): sem a macro, conta como desligada
        if handle==nil and ComboLabBuffsAltMacro==nil then return false end
        if not handle or type(handle.isOn)~='function' or
            type(handle.setOff)~='function' or type(handle.setOn)~='function' then
            return nil, 'buffs_alt_handle_missing'
        end
        local ok,value=pcall(handle.isOn,handle)
        if not ok or type(value)~='boolean' then return nil,'buffs_alt_state_unknown' end
        return value
    end
    adapter.pauseBuffs=function()
        local main=ComboLabBuffsMain
        local alt=ComboLabBuffsAltMacro
        if type(main)~='table' or type(main.suspend)~='function' or
            type(main.resume)~='function' then return nil,'buffs_main_handle_missing' end
        local altWasOn,why=altState(alt)
        if altWasOn==nil then return nil,why end
        local ok,mainSnapshot,mainWhy=pcall(main.suspend)
        if not ok or type(mainSnapshot)~='table' then return nil,mainWhy or 'buffs_main_pause_failed' end
        if altWasOn then
            local success=pcall(alt.setOff,alt)
            local active=altState(alt)
            if not success or active~=false then
                pcall(main.resume,mainSnapshot)
                return nil,'buffs_alt_pause_failed'
            end
        end
        return {main=main,mainSnapshot=mainSnapshot,alt=alt,altWasOn=altWasOn}
    end
    adapter.restoreBuffs=function(snapshot)
        if type(snapshot)~='table' then return false,'invalid_buffs_snapshot' end
        local okAlt=true
        if snapshot.altWasOn then
            local ok=pcall(snapshot.alt.setOn,snapshot.alt)
            local active=altState(snapshot.alt)
            okAlt=ok and active==true
        end
        local ok,restored=pcall(snapshot.main.resume,snapshot.mainSnapshot)
        return okAlt and ok and restored==true,
            (okAlt and ok and restored==true) and nil or 'buff_restore_failed'
    end
    -- Only registered C_Loader buff timers count. The alternative macro is
    -- paused too, but its PvP-oriented skill level heuristic is not a timer.
    adapter.buffStatus=function(snapshot)
        if type(snapshot)~='table' or type(snapshot.main)~='table' or
            type(snapshot.main.status)~='function' then return nil,'buff_status_unavailable' end
        local altOn,why=altState(snapshot.alt)
        if altOn==nil then return nil,why end
        if altOn then return nil,'buffs_alt_reenabled_during_wait' end
        local ok,result,reason=pcall(snapshot.main.status)
        if not ok then return nil,'buff_status_exception' end
        if type(result)~='table' or type(result.active)~='boolean' or
            type(result.remainingSeconds)~='number' then
            return nil,reason or 'buff_status_invalid'
        end
        return result
    end
    adapter.files=files;adapter.sameScope=sameScope
    -- Native API exported from C_Loader's lexical profile/UI scope.
    local function nativeConfig()
        assert(sameScope(),'Escopo mudou')
        local n=ComboLabNativeConfiguration
        assert(type(n)=='table' and n.path==dir..scope.world..'.json','Perfil nativo indisponivel')
        return n
    end
    adapter.configurationRead=function() return nativeConfig().read() end
    adapter.configurationAdapter=function(runtime)
        local function backupFile(id)
            assert(type(id)=='string' and id:match('^[%w%-]+$'),'Backup ID invalido')
            return 'combo_lab_backup_'..scope.character:gsub('[^%w]','_')..'_'..id..'.json'
        end
        return {
            readActive=function() return nativeConfig().read() end,
            writeActive=function(value) return nativeConfig().write(value) end,
            safeToEdit=function() return sameScope() and not runtime.active and not runtime.configurationUnknown and nativeConfig().safe() end,
            encodeJSON=files.encode,decodeJSON=files.decode,
            readBackup=function(id) return files.read(backupFile(id)) end,
            writeBackup=function(id,raw)
                local file=backupFile(id);if files.read(file)~=nil then return false end
                files.write(file,raw);return files.read(file)==raw
            end,
            refreshUI=function(value) return nativeConfig().refresh(value) end
        }
    end
    local runtime,reason=ComboLabRuntimeModule.new(adapter);assert(runtime,reason)
    adapter.runtime=runtime;ComboLabRuntime=runtime
    function runtime:receive(...)
        local ok,err=pcall(self.event,self,...)
        if not ok then self:stop('event_error');if app then app:notice(tostring(err)) end end
    end
    adapter.ensureEvents=function() local off=subscribe(function() end,{});off() end
    app=ComboLabUI.new(adapter);ComboLabApp=app
    app:mount(setupUI,g_ui.getRootWidget())
    -- Validated RAW history may be read; never auto-arm or cast on construction.
    if app.window.hide then app.window:hide() end
end

-- O botao nasce no primeiro tick (mesmo lugar de antes); o resto so no clique.
local hasButton=false
local function createButton()
    -- Native UI.Button has an established click handler and a real hitbox.
    -- The transparent setupUI Panel from v2.0 could render completely invisible.
    -- Keep an open-only button on the Main tab, not a toggle macro.
    assert(type(UI)=='table' and type(UI.Button)=='function','Combo Lab: UI.Button indisponivel')
    if type(setDefaultTab)=='function' then setDefaultTab('Main') end
    local open=UI.Button('COMBO LAB',function()
        if failed then return end
        if not app then   -- primeira abertura: carrega as bibliotecas e monta a janela
            local ok,err=pcall(initialize)
            if not ok then failed=true;if warn then warn('Combo Lab nao inicializado: '..tostring(err)) end;return end
        end
        if app and app.window then app.window:show();app.window:raise();app.window:focus() end
    end)
    assert(open,'Combo Lab: botao de abertura indisponivel')
    local accent=(type(corText)=='string' and corText) or '#F072DC'
    if type(open.setColor)=='function' then open:setColor(accent) end
    if type(open.setFont)=='function' then open:setFont('verdana-11px-rounded') end
    if type(open.setHeight)=='function' then open:setHeight(20) end
    -- Native UI.Button has the reliable hitbox missing in the v2.0 Panel,
    -- but its default texture paints the dark rectangle seen in-game.
    -- Clearing only the background/texture keeps the callback and pink label.
    -- Use guarded methods because OTClient 8.60 builds expose different setters.
    if type(open.setImageSource)=='function' then pcall(open.setImageSource,open,'') end
    if type(open.setImageColor)=='function' then pcall(open.setImageColor,open,{r=0,g=0,b=0,a=0}) end
    if type(open.setBackgroundColor)=='function' then
        pcall(open.setBackgroundColor,open,{r=0,g=0,b=0,a=0})
    end
    if type(open.setBorderWidth)=='function' then pcall(open.setBorderWidth,open,0) end
end

if type(macro)=='function' then
    macro(100,function()
        if failed then return end
        if not hasButton then
            hasButton=true
            local ok,err=pcall(createButton)
            if not ok then failed=true;if warn then warn('Combo Lab nao inicializado: '..tostring(err)) end;return end
        end
        if not app then return end
        local ok,err=pcall(function() app:tick() end)
        if not ok then app:stop();app:notice('Erro seguro: '..tostring(err));failed=true end
    end)
end

-- Only the explicit laboratory experiment runs at finer granularity.
-- UI rendering remains on the original 100 ms macro; no automatic arm on load.
if type(macro)=='function' then
    macro(20,function()
        if failed or not app or not ComboLabRuntime then return end
        local r=ComboLabRuntime
        local st=r.automatic and r.automatic:status()
        if st and (st.armed or st.state=='restoring') then
            local ok,err=pcall(function() r:tick() end)
            if not ok then r:stop('fast_tick_error');if app then app:notice('Erro no teste: '..tostring(err)) end end
        end
    end)
end
