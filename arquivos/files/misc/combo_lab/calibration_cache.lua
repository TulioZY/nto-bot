-- Combo Lab calibration cache v1. Scope/context-bound and opt-in; never edits combat storage.
-- All file IO is delegated to the existing /bot/<config>/storage/ adapter.
local M={VERSION='2.1.0'}
local NORMAL_METHOD='single_hit_last_five_v1'
local MULTI_METHOD='isolated_multihit_long_tail_v2'
local function wanted(s) return s.multiHit==true and MULTI_METHOD or NORMAL_METHOD end
local FILE='combo_lab_calibration_cache_v1.json'
-- v2.1 used the entire getStates() bitmask as part of the cache key.
-- OTClient may change this bitmask without a damage/cooldown change (e.g.
-- unrelated condition icons), forcing all skills to be recalibrated whenever
-- a seventh skill was added. Ignore ONLY the top-level numeric states field;
-- world, character, config, equipment, target and buff-free policy remain strict.
-- Both old and new context keys stay readable; this is NOT a general bypass.
local function normalizeContext(ctx)
    if type(ctx)~='string' then return nil end
    -- Exact serialization produced by runtime.stable({...,states=number,...}).
    -- Match one top-level number, never alter the quoted equipment string.
    local before,n=ctx:gsub(';%"states%"=%-?%d+','')
    if n>1 then return nil end
    return before
end
local function sameContext(saved,requested)
    if saved==requested then return true,'exact' end
    if type(saved)~='string' or type(requested)~='string' then return false,'context_changed' end
    local old,new=normalizeContext(saved),normalizeContext(requested)
    if old and new and old==new then return true,'state_mask_only' end
    return false,'context_changed'
end
-- Diz o que mudou entre o contexto salvo e o atual (para o usuario entender por que o cache nao foi aproveitado).
local function contextDiff(saved,requested)
    if type(saved)~='string' or saved=='' then return 'cache vazio' end
    local checks={{'equipamento','"equipment"="(.-)";"policy"'},{'alvo','"targetText"="(.-)"'},{'politica','"policy"="(.-)"'},{'personagem/mundo/config','"scope"=(%b{})'}}
    local changed={}
    for _,c in ipairs(checks) do
        if (saved:match(c[2]) or '')~=(requested:match(c[2]) or '') then changed[#changed+1]=c[1] end
    end
    if #changed==0 then return 'contexto diferente' end
    return table.concat(changed,', ')
end
local function norm(s)
    if type(s)~='string' then return '' end
    return s:lower():gsub('^%s+',''):gsub('%s+$',''):gsub('%s+',' ')
end
local function num(n) return type(n)=='number' and n==n and n>=0 and n<math.huge end
local function copy(v,depth)
    depth=depth or 0;if depth>12 then return nil end
    if type(v)~='table' then return v end
    local t={};for k,x in pairs(v) do t[k]=copy(x,depth+1) end;return t
end
local function key(s)
    if type(s)~='table' then return nil end
    local cast,orange=norm(s.spellCast),norm(s.orangeSpell)
    if cast=='' or orange=='' then return nil end
    return cast..' | '..orange
end
local function validSpell(s,r)
    if type(r)~='table' or key(r)~=key(s) or not num(r.cooldownMs) or r.cooldownMs<10 or r.cooldownMs>86400000 then return false end
    if r.damageMethod~=wanted(s) then
        -- Preserve the old v1.9 cache only where each normal spell had EXACTLY one
        -- eligible hit in each of the five groups (identical numerical meaning).
        if s.multiHit==true or r.damageMethod~='grouped_by_orange_window_v2' or r.allHits~=5 then return false end
    end
    if s.multiHit==true then
        if not num(r.effectLastHitMs) or not num(r.effectObservationMs) or r.effectObservationMs<r.effectLastHitMs or type(r.effectDamageSchedule)~='table' or #r.effectDamageSchedule<1 or #r.effectDamageSchedule>36 then return false end
        local total,last=0,-1
        for _,part in ipairs(r.effectDamageSchedule) do
            if type(part)~='table' or not num(part.offsetMs) or not num(part.damage) or part.damage<=0 or part.offsetMs<=last or part.offsetMs>35000 then return false end
            last=part.offsetMs;total=total+part.damage
        end
        if not num(r.damage.mean) or math.abs(total-r.damage.mean)>math.max(0.01,r.damage.mean*0.000001) then return false end
    end
    if type(r.confirmations)~='table' or #r.confirmations~=5 or type(r.cooldownIntervalsMs)~='table' or #r.cooldownIntervalsMs~=4 then return false end
    if type(r.damageHits)~='table' or #r.damageHits~=5 or type(r.damage)~='table' or not num(r.damage.mean) or r.damage.mean<=100 then return false end
    for _,x in ipairs(r.confirmations) do if not num(x) then return false end end
    for _,x in ipairs(r.cooldownIntervalsMs) do if not num(x) or x<10 then return false end end
    for _,h in ipairs(r.damageHits) do
        if type(h)~='table' or not num(h.amount) or h.amount<=100 or not num(h.atMs) or
            not num(h.hitCount) or h.hitCount<1 or type(h.hits)~='table' or #h.hits~=h.hitCount then return false end
        if r.damageMethod~=wanted(s) and h.hitCount~=1 then return false end
    end
    return true
end
local function validPair(values,repetitions)
    if type(values)~='table' or #values~=repetitions then return false end
    for _,ms in ipairs(values) do if not num(ms) or ms>300000 then return false end end
    return true
end
function M.new(files,scope)
    if type(files)~='table' or type(files.read)~='function' or type(files.write)~='function' or type(files.encode)~='function' or type(files.decode)~='function' then return nil,'cache_adapter_missing' end
    if type(scope)~='table' then return nil,'cache_scope_missing' end
    local identity={}
    for _,k in ipairs({'character','world','config','clientVersion'}) do
        if scope[k]==nil then return nil,'cache_scope_missing_'..k end
        identity[k]=scope[k]
    end
    local function fresh(fingerprint)
        return {schema='combo-lab-calibration-cache-v1',scope=copy(identity),contextKey=fingerprint or '',spells={},pairs={},pairRepetitions=2}
    end
    local function scoped(doc)
        if type(doc)~='table' or doc.schema~='combo-lab-calibration-cache-v1' or type(doc.scope)~='table' then return false end
        for k,v in pairs(identity) do if doc.scope[k]~=v then return false end end
        return type(doc.spells)=='table' and type(doc.pairs)=='table'
    end
    local function read()
        local ok,raw=pcall(files.read,FILE)
        if not ok or type(raw)~='string' or #raw>1024*1024 then return nil end
        local decoded,v=pcall(files.decode,raw)
        if not decoded or not scoped(v) then return nil end
        return v
    end
    local function write(doc)
        local ok,encoded=pcall(files.encode,doc)
        if not ok or type(encoded)~='string' or #encoded>1024*1024 then return nil,'cache_encode' end
        local good,worked=pcall(files.write,FILE,encoded)
        if not good or worked==false then return nil,'cache_write' end
        local verified,raw=pcall(files.read,FILE)
        if not verified or raw~=encoded then return nil,'cache_readback' end
        return true
    end
    local api={file=FILE}
    function api:load(catalog,fingerprint,repetitions)
        local out={spells={},pairs={},hits=0,pairsReused=0}
        if type(fingerprint)~='string' or fingerprint=='' or type(catalog)~='table' then return out end
        local doc=read()
        if not doc then out.cacheReason='no_existing_cache';out.changed='nenhum cache salvo';return out end
        if doc.pairRepetitions~=repetitions then out.cacheReason='pair_repetitions_changed';out.changed='repeticoes de par';return out end
        local compatible,reason=sameContext(doc.contextKey,fingerprint)
        if not compatible then out.cacheReason='context_changed_equipment_target_or_policy';out.changed=contextDiff(doc.contextKey,fingerprint);return out end
        out.contextMatch=reason
        local lookup={}
        for _,s in ipairs(catalog) do
            local k=key(s)
            if k and type(doc.spells[k])=='table' and validSpell(s,doc.spells[k]) then
                local result=copy(doc.spells[k]);result.id=s.id;result.spellCast=s.spellCast
                result.damageMethod=wanted(s);result.multiHit=s.multiHit==true;result.cached=true
                out.spells[s.id]=result;out.hits=out.hits+1;lookup[s.id]=k
            end
        end
        for _,a in ipairs(catalog) do for _,b in ipairs(catalog) do if a.id~=b.id and lookup[a.id] and lookup[b.id] then
            local saved=doc.pairs[lookup[a.id]..' >> '..lookup[b.id]]
            if validPair(saved,repetitions) then out.pairs[a.id..'>'..b.id]=copy(saved);out.pairsReused=out.pairsReused+1 end
        end end end
        if out.hits==0 then out.changed='jutsus ainda nao medidos ou medidas salvas invalidas' end
        return out
    end
    function api:save(snapshot,catalog,fingerprint,repetitions)
        if type(snapshot)~='table' or type(snapshot.spells)~='table' or type(catalog)~='table' or type(fingerprint)~='string' or fingerprint=='' then return nil,'cache_invalid_snapshot' end
        local doc=read()
        local compatible=doc and sameContext(doc.contextKey,fingerprint)
        if not compatible or doc.pairRepetitions~=repetitions then
            doc=fresh(fingerprint);doc.pairRepetitions=repetitions
        else
            -- Preserve existing entries for the old six skills when a seventh skill
            -- is added. Also migrate the old state-only fingerprint for the next run.
            doc.contextKey=fingerprint
        end
        for _,s in ipairs(catalog) do
            local result=snapshot.spells[s.id]
            if validSpell(s,result) then
                local stored=copy(result);stored.id=nil;stored.cached=nil;stored.damageMethod=wanted(s);stored.multiHit=s.multiHit==true
                doc.spells[key(s)]=stored
            end
        end
        for _,a in ipairs(catalog) do for _,b in ipairs(catalog) do if a.id~=b.id then
            local values=snapshot.pairs and snapshot.pairs[a.id..'>'..b.id]
            if validPair(values,repetitions) then doc.pairs[key(a)..' >> '..key(b)]=copy(values) end
        end end end
        return write(doc)
    end
    function api:reset() return write(fresh('')) end
    function api:status()
        local doc=read();local count=0
        if doc then for _ in pairs(doc.spells) do count=count+1 end end
        return {file=FILE,entries=count,available=doc~=nil,contextKey=doc and doc.contextKey or nil}
    end
    return api
end
ComboLabCalibrationCache=M
return M
