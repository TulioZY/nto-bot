-- Staging only. No hooks, clocks, files, casts or automatic activation on load.
local B={VERSION=1}
local function copy(v) if type(v)~='table' then return v end local r={} for k,x in pairs(v) do r[k]=copy(x) end return r end
local function equal(a,b)
    if type(a)~=type(b) then return false end
    if type(a)~='table' then return a==b end
    for k,v in pairs(a) do if not equal(v,b[k]) then return false end end
    for k in pairs(b) do if a[k]==nil then return false end end
    return true
end
local function stable(v) local r=copy(v);for _,row in ipairs(r or {}) do row.cooldownSpells=nil;row.widgetPos=nil end;return r end
-- Only persistence schema version is non-identity; unknown fields fail closed.
function B.canonicalScope(s)
    if type(s)~='table' then return nil end
    local r={}
    for _,k in ipairs({'character','world','config'}) do
        if type(s[k])~='string' or s[k]=='' then return nil end;r[k]=s[k]
    end
    local v=s.clientVersion
    if type(v)~='number' or v~=v or v<=0 or v==math.huge or v%1~=0 then return nil end
    r.clientVersion=v
    for k in pairs(s) do if k~='version' and r[k]==nil then return nil end end
    return r
end
local function scopeEqual(a,b) local x,y=B.canonicalScope(a),B.canonicalScope(b);return x~=nil and y~=nil and equal(x,y) end
local function finite(n) return type(n)=='number' and n==n and n>=0 and n<math.huge end
local function dense(t)
    if type(t)~='table' then return false end
    local n=0;for k in pairs(t) do if type(k)~='number' or k%1~=0 or k<1 or k>#t then return false end n=n+1 end
    return n==#t
end
function B.new(core,a,options)
    options=options or {}
    for _,k in ipairs({'readActive','writeActive','encodeJSON','decodeJSON','writeBackup','readBackup','safeToEdit'}) do
        if type(a[k])~='function' then return nil,'adapter_'..k end
    end
    local function call(k,...) local ok,r=pcall(a[k],...);if ok then return r end return nil end
    local function liveScope()
        if a.scope then return call('scope') end
        if options.scope then return options.scope end
        if ComboLabNativeConfiguration and ComboLabNativeConfiguration.scope then
            local ok,s=pcall(ComboLabNativeConfiguration.scope);if ok then return s end
        end
    end
    local function scopeMatches(s) return scopeEqual(s,liveScope()) end
    local function read() local r=call('readActive');if type(r)=='table' and dense(r.comboSpells) then return copy(r) end end
    local api={};local proposal;local selected=false;local armed=false;local uncertain=false
    local map,order,applied;local state=core.newState();local last=0;local target;local used={};local seenEvents={}
    local timeout=options.timeoutMs or 1000
    if not finite(timeout) or timeout==0 then return nil,'timeout' end
    function api.stop(reason) armed=false;state.pending=nil;return nil,reason or 'stopped' end
    local function safe() return not armed and not state.pending and not uncertain and call('safeToEdit')==true end
    function api.prepare(candidate,id)
        if not safe() then return nil,'unsafe' end
        if type(id)~='string' or not id:match('^[%w%-]+$') or used[id] then return nil,'id' end
        if type(candidate)~='table' or not dense(candidate.spells) or not dense(candidate.order) or #candidate.order==0 then return nil,'candidate' end
        if candidate.rotationScope~=nil and not scopeMatches(candidate.rotationScope) then return nil,'scope' end
        local m=core.validate(candidate.spells);if not m then return nil,'spells' end
        local before=read();if not before then return nil,'read' end
        local after=copy(before);after.comboSpells={};after.comboLabRotation=nil
        local seen={};local sources={};local maxIndex=0;local learnedByCast={}
        for _,row in ipairs(before.comboSpells) do if finite(row.index) then maxIndex=math.max(maxIndex,row.index) end end
        for _,sid in ipairs(candidate.order) do
            local s=m[sid];if not s or seen[sid] then return nil,'order' end;seen[sid]=true
            local row
            if s.sourceIndex~=nil then
                if not finite(s.sourceIndex) or s.sourceIndex%1~=0 or sources[s.sourceIndex] then return nil,'source' end
                row=before.comboSpells[s.sourceIndex]
                if not row or row.spellCast~=s.spellCast or row.orangeSpell~=s.orangeSpell then return nil,'source' end
                local matches=0
                for _,old in ipairs(before.comboSpells) do if old.spellCast==s.spellCast or old.orangeSpell==s.orangeSpell then matches=matches+1 end end
                if matches~=1 then return nil,'duplicate_mapping' end
                sources[s.sourceIndex]=true;row=copy(row)
            else
                -- New candidates are allowed; never import arbitrary native runtime fields.
                for _,old in ipairs(before.comboSpells) do if old.spellCast==s.spellCast then return nil,'source_required' end end
                maxIndex=maxIndex+1
                row={index=maxIndex,spellCast=s.spellCast,orangeSpell=s.orangeSpell,onScreen=s.onScreen or s.spellCast,enabled=true,enableTimeSpell=true}
            end
            for _,old in ipairs(after.comboSpells) do if old.spellCast==row.spellCast then return nil,'duplicate_cast' end end
            -- laranja detectado automaticamente durante o ensaio (ComboLabLearnedOrange): vale no lugar do digitado
            local learned=ComboLabLearnedOrange and ComboLabLearnedOrange[(tostring(row.spellCast):lower():gsub('^%s+',''):gsub('%s+$',''):gsub('%s+',' '))]
            if learned and learned~='' then row.orangeSpell=learned;learnedByCast[s.spellCast]=learned end
            -- A aplicacao e SOMENTE uma configuracao para o Combo nativo.
            -- Indices precisam seguir a nova ordem, independentemente da origem.
            row.index=#after.comboSpells+1;row.enabled=true;row.cooldownSpells=nil
            row.cooldown=s.cooldownMs;row.distance=s.distance;after.comboSpells[#after.comboSpells+1]=row
        end
        -- Guardar os demais jutsus no perfil nativo como DESATIVADOS.
        -- Eles nao participam da rotacao, mas poderao ser selecionados em um
        -- novo Combo Lab sem cadastrar novamente seus dados no C_Loader.
        local kept={}
        for _,row in ipairs(after.comboSpells) do kept[row.spellCast]=true end
        for _,original in ipairs(before.comboSpells) do
            if type(original.spellCast)=='string' and not kept[original.spellCast] then
                local spare=copy(original)
                spare.index=#after.comboSpells+1
                spare.enabled=false
                spare.cooldownSpells=nil
                after.comboSpells[#after.comboSpells+1]=spare
                kept[spare.spellCast]=true
            end
        end
        -- Nao persistir comboLabRotation: o C_Loader nativo deve continuar
        -- controlando ON/OFF, casts e cooldowns. O backup guarda o perfil anterior.
        -- pairLocks sao diagnosticos do laboratorio e nao campos do Combo nativo.
        local proposalSpells=copy(candidate.spells)
        for _,sp in ipairs(proposalSpells) do if learnedByCast[sp.spellCast] then sp.orangeSpell=learnedByCast[sp.spellCast] end end
        proposal={id=id,before=before,after=after,spells=proposalSpells,order=copy(candidate.order),exploratory=candidate.rotationScope~=nil or candidate.evidenceValidated~=true}
        return copy(proposal)
    end
    local function backup(id,record)
        local readOK,existing=pcall(a.readBackup,id)
        if not readOK then return nil,'backup_read' end
        if existing~=nil then return nil,'backup_exists' end
        local json=call('encodeJSON',copy(record));if type(json)~='string' then return nil,'json_encode' end
        if not equal(call('decodeJSON',json),record) then return nil,'json_roundtrip' end
        if call('writeBackup',id,json)~=true then return nil,'backup_write' end
        local raw=call('readBackup',id)
        if type(raw)~='string' or not equal(call('decodeJSON',raw),record) then return nil,'backup_readback' end
        return true
    end
    local function replace(before,after,expectedScope)
        if not safe() then return nil,'unsafe' end
        if not equal(read(),before) then return nil,'stale' end
        if expectedScope and not scopeMatches(expectedScope) then return nil,'scope' end
        if call('writeActive',copy(after))~=true then uncertain=true;api.stop('write');return nil,'write_inconclusive' end
        if not equal(read(),after) then uncertain=true;api.stop('readback');return nil,'readback_inconclusive' end
        local refreshed=true;if a.refreshUI then refreshed=call('refreshUI',copy(after))==true end
        if not equal(read(),after) then uncertain=true;api.stop('refresh_readback');return nil,'refresh_readback_inconclusive' end
        return {ok=true,uiRefreshed=refreshed}
    end
    function api.apply(id,explicit,approval)
        if explicit~=true then return nil,'confirmation' end
        if not proposal or proposal.id~=id or used[id] then return nil,'proposal' end
        if proposal.exploratory and (type(approval)~='table' or approval.experimentalConfigurationApproved~=true or approval.proposalId~=id) then return nil,'experimental_configuration_approval' end
        if not safe() then return nil,'unsafe' end
        local p=proposal;proposal=nil;used[id]=true
        if not equal(read(),p.before) then return nil,'stale' end
        if p.after.comboLabRotation and not scopeMatches(p.after.comboLabRotation.scope) then return nil,'scope' end
        local ok,why=backup(id,{version=p.after.comboLabRotation and 2 or 1,id=id,scope=copy(p.after.comboLabRotation and p.after.comboLabRotation.scope),before=p.before,after=p.after})
        if not ok then return nil,why end
        local result,err=replace(p.before,p.after,p.after.comboLabRotation and p.after.comboLabRotation.scope)
        if result then map=copy(core.validate(p.spells));order=copy(p.order);applied=copy(p.after.comboSpells);result.backupId=id end
        return result,err
    end
    function api.restore(id,explicit)
        if explicit~=true then return nil,'confirmation' end
        if not safe() then return nil,'unsafe' end
        local current=read();id=id or (current and current.comboLabRotation and current.comboLabRotation.backupId)
        if type(id)~='string' or not id:match('^[%w%-]+$') then return nil,'id' end
        local raw=call('readBackup',id);if type(raw)~='string' then return nil,'backup_missing' end
        local r=call('decodeJSON',raw)
        if type(r)~='table' or (r.version~=1 and r.version~=2) or r.id~=id or type(r.before)~='table' or type(r.after)~='table' or not dense(r.before.comboSpells) or not dense(r.after.comboSpells) then return nil,'backup_invalid' end
        local before=read();if not before or not equal(stable(before.comboSpells),stable(r.after.comboSpells)) then return nil,'combo_changed' end
        if r.version==2 then
            if not scopeEqual(r.scope,r.after.comboLabRotation and r.after.comboLabRotation.scope) or not equal(before.comboLabRotation,r.after.comboLabRotation) then return nil,'metadata_changed' end
            if not scopeMatches(r.scope) then return nil,'scope' end
        elseif before.comboLabRotation~=nil then return nil,'metadata_changed' end
        local after=copy(before);after.comboSpells=copy(r.before.comboSpells)
        if r.version==2 then after.comboLabRotation=copy(r.before.comboLabRotation);for _,row in ipairs(after.comboSpells) do row.cooldownSpells=nil end end
        local result,why=replace(before,after,r.version==2 and r.scope or nil);if result then map=nil;order=nil;applied=nil end
        return result,why
    end
    function api.arm(meta,explicit)
        if explicit~=true then return nil,'confirmation' end
        if armed then return nil,'already_armed' end
        if read() and read().comboLabRotation then return nil,'persistent_native_authority' end
        if uncertain or not map then return nil,'not_applied' end
        if type(meta)~='table' or meta.controlledResultApproved~=true or meta.aliasWindowValidated~=true or meta.exclusiveCastSource~=true or meta.safeCooldownBaseline~=true or meta.targetId==nil then return nil,'metadata' end
        local current=read();if not current or not equal(current.comboSpells,applied) then return nil,'combo_changed' end
        selected=true;armed=true;target=meta.targetId;return true
    end
    local function guard(now,g)
        if not armed then return nil,'not_armed' end
        if not finite(now) or now<last then return api.stop('clock') end;last=now
        if type(g)~='table' then return api.stop('guards') end
        for _,k in ipairs({'comboEnabled','fugaClear','stopComboClear','manualClear','emblemAllowed','targetAlive','targetVisible','sameFloor','lineOfSight','resourcesSafe','contextUnchanged','metadataValid'}) do
            if g[k]~=true then return api.stop(k) end
        end
        if target~=g.targetId or not finite(g.targetDistance) or type(g.eligible)~='table' then return api.stop('target_or_eligible') end
        if state.pending and now>=state.pending.deadline then return api.stop('timeout') end
        return true
    end
    function api.tick(now,g)
        local ok,why=guard(now,g);if not ok then return nil,why end
        if state.pending then return nil,'pending' end
        local current=read();if not current or not equal(current.comboSpells,applied) then return api.stop('combo_changed') end
        local eligible={}
        for i,id in ipairs(order) do
            local row=current.comboSpells[i]
            eligible[id]=g.eligible[id]==true and row.enabled==true and (row.cooldownSpells==nil or (finite(row.cooldownSpells) and row.cooldownSpells<=now))
        end
        local id,_,index=core.nextSpell(map,order,state,now,{targetDistance=g.targetDistance,eligible=eligible})
        if not id then return nil,'not_ready' end
        state.pending={id=id,index=index,sentAt=now,deadline=now+timeout}
        return {id=id,spellCast=map[id].spellCast,targetId=target} -- one command, host rechecks then sends once
    end
    function api.confirm(event,now,g)
        local ok,why=guard(now,g);if not ok then return nil,why end
        local current=read();if not current or not equal(current.comboSpells,applied) then return api.stop('combo_changed') end
        local p=state.pending
        if type(event)~='table' or not p or event.localPlayer~=true or event.accepted~=true or event.targetId~=target or event.exclusiveSource~=true or type(event.eventId)~='string' or event.eventId=='' or seenEvents[event.eventId] or not finite(event.observedAt) or event.observedAt<p.sentAt or event.observedAt>now or event.alias~=map[p.id].orangeSpell then return nil,'uncorrelated' end
        seenEvents[event.eventId]=true
        core.confirm(map,order,state,p.id,now,p.index);return true
    end
    function api.reject() return api.stop('send_rejected') end
    function api.leave(explicit)
        if explicit~=true or armed or call('safeToEdit')~=true then return nil,'unsafe' end
        selected=false;return true
    end
    function api.status() return {selected=selected,armed=armed,uncertain=uncertain,state=copy(state)} end
    return api
end
ComboLabBridge=B
return B
