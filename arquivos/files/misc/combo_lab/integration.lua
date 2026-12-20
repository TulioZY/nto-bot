-- Pure staging adapter. No IO, clocks, casts or automatic activation.
local I = {}
local function copy(v)
    if type(v) ~= 'table' then return v end
    local r = {}; for k,x in pairs(v) do r[k]=copy(x) end; return r
end
local function equal(a,b)
    if type(a)~=type(b) then return false end
    if type(a)~='table' then return a==b end
    for k,v in pairs(a) do if not equal(v,b[k]) then return false end end
    for k in pairs(b) do if a[k]==nil then return false end end
    return true
end
local function call(fn,...)
    local ok,v=pcall(fn,...); if not ok then return nil,'callback_error' end
    return v
end
function I.new(core,adapter)
    for _,k in ipairs({'readActive','persistActive','saveBackup','readBackup','refreshUI'}) do
        assert(type(adapter[k])=='function','missing adapter '..k)
    end
    local proposals,used={},{}
    local api={}
    -- Candidate rows refer to sourceIndex; only cooldown/distance/order are projected.
    function api.prepare(candidate,nonce)
        if type(nonce)~='string' or nonce=='' or used[nonce] or proposals[nonce] then return nil,'nonce' end
        if type(candidate)~='table' or candidate.evidenceValidated~=true then return nil,'unvalidated_evidence' end
        if candidate.mode~='copy-only' and candidate.mode~='executor' then return nil,'mode' end
        if candidate.mode=='executor' and adapter.enginePolicy~='combo-lab-v1' then return nil,'incompatible_engine' end
        if call(adapter.readBackup,nonce)~=nil then return nil,'nonce' end
        local map=core.validate(candidate.spells); if not map then return nil,'invalid_measurements' end
        local base=call(adapter.readActive)
        if type(base)~='table' or type(base.comboSpells)~='table' then return nil,'read_failed' end
        if type(candidate.order)~='table' or #candidate.order==0 then return nil,'order' end
        local count=0
        for k in pairs(candidate.order) do
            if type(k)~='number' or k%1~=0 or k<1 or k>#candidate.order then return nil,'order' end
            count=count+1
        end
        if count~=#candidate.order then return nil,'order' end
        local rows,seen,indices={},{},{}
        for _,id in ipairs(candidate.order) do
            local s=map[id]; local index=s and s.sourceIndex
            if not s or seen[id] or type(index)~='number' or index%1~=0 or indices[index] or type(base.comboSpells[index])~='table' then return nil,'mapping' end
            local row=base.comboSpells[index]
            if row.spellCast~=s.spellCast or row.orangeSpell~=s.orangeSpell then return nil,'mapping' end
            seen[id]=true;indices[index]=true
            local out=copy(row);out.cooldown=s.cooldownMs;out.distance=s.distance
            rows[#rows+1]=out
        end
        local after=copy(base);after.comboSpells=rows
        proposals[nonce]={before=copy(base),after=after,mode=candidate.mode}
        return {nonce=nonce,before=copy(base.comboSpells),after=copy(rows),mode=candidate.mode,runtimeEnabled=false}
    end
    function api.confirm(nonce,explicit)
        local p=proposals[nonce]
        if explicit~=true then return nil,'explicit_confirmation_required' end
        if not p or used[nonce] then return nil,'nonce' end
        used[nonce]=true;proposals[nonce]=nil -- every explicit attempt consumes nonce
        local active=call(adapter.readActive)
        if not equal(active,p.before) then return nil,'stale' end
        local backup={version=1,nonce=nonce,before=p.before,after=p.after,mode=p.mode}
        if call(adapter.saveBackup,nonce,copy(backup))~=true then return nil,'backup_failed' end
        if not equal(call(adapter.readBackup,nonce),backup) then return nil,'backup_verification_failed' end
        -- Adapter must atomically compare expected document and persist replacement.
        if call(adapter.persistActive,copy(p.after),copy(p.before))~=true then return nil,'write_failed' end
        if not equal(call(adapter.readActive),p.after) then return nil,'write_verification_failed' end
        local refreshed=call(adapter.refreshUI,copy(p.after))==true
        return {ok=true,backupId=nonce,mode=p.mode,runtimeEnabled=false,uiRefreshed=refreshed}
    end
    function api.restore(backupId,explicit)
        if explicit~=true then return nil,'explicit_confirmation_required' end
        local b=call(adapter.readBackup,backupId)
        if type(b)~='table' or b.version~=1 or b.nonce~=backupId or type(b.before)~='table' or type(b.after)~='table' then return nil,'invalid_backup' end
        local active=call(adapter.readActive)
        if type(active)~='table' or not equal(active.comboSpells,b.after.comboSpells) then return nil,'restore_conflict' end
        -- Preserve unrelated edits made since apply, restoring only our owned field.
        local restored=copy(active);restored.comboSpells=copy(b.before.comboSpells)
        if call(adapter.persistActive,copy(restored),copy(active))~=true then return nil,'write_failed' end
        if not equal(call(adapter.readActive),restored) then return nil,'write_verification_failed' end
        return {ok=true,runtimeEnabled=false,uiRefreshed=call(adapter.refreshUI,copy(restored))==true}
    end
    return api
end
ComboLabIntegration=I
return I
