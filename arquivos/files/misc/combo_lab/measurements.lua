-- Pure Lua 5.1+, no game operations. All evidence/adapters are injected.
local M={VERSION='1.1.0'}
local DAMAGE_POLICY='individual-hit-min-100-v1'
local function policy(d) return d.damagePolicy or 'legacy-unfiltered-or-unspecified' end
local function num(v,max) return type(v)=='number' and v==v and v>=0 and v<math.huge and (not max or v<=max) end
local function str(v) return type(v)=='string' and #v>0 and #v<=4096 and not v:find('[%c]') end
local function arr(v,max)
    if type(v)~='table' then return nil end
    local n=0;for k in pairs(v) do n=n+1;if n>max or not num(k,max) or k<1 or k%1~=0 then return nil end end
    for i=1,n do if v[i]==nil then return nil end end;return n
end
-- Copy only JSON-shaped values; reject cycles, mixed/sparse keys, huge values.
local function copy(v,seen,b,depth)
    b.n=b.n+1;if b.n>150000 or depth>16 then return nil,false end
    local t=type(v)
    if t=='nil' or t=='boolean' then return v,true end
    if t=='number' then return v,num(math.abs(v)) end
    if t=='string' then b.bytes=b.bytes+#v;return v,#v<=4096 and b.bytes<=1048576 end
    if t~='table' or seen[v] or (type(getmetatable)=='function' and getmetatable(v)) then return nil,false end
    seen[v]=true;local o={};local kind,n,max=nil,0,0
    for k,x in pairs(v) do
        local kt=type(k);n=n+1
        if n>10000 or (kt~='string' and kt~='number') or (kind and kind~=kt) then return nil,false end
        kind=kt
        if kt=='number' then if not num(k,10000) or k<1 or k%1~=0 then return nil,false end;max=math.max(max,k)
        elseif not str(k) then return nil,false else b.bytes=b.bytes+#k;if b.bytes>1048576 then return nil,false end end
        local y,ok=copy(x,seen,b,depth+1);if not ok then return nil,false end;o[k]=y
    end
    seen[v]=nil;if kind=='number' and max~=n then return nil,false end;return o,true
end
local function clone(v) return copy(v,{}, {n=0,bytes=0},0) end
local function equal(a,b)
    if type(a)~=type(b) then return false end;if type(a)~='table' then return a==b end
    for k,v in pairs(a) do if not equal(v,b[k]) then return false end end
    for k in pairs(b) do if a[k]==nil then return false end end;return true
end
local function stats(v)
    local r={count=#v,sum=0};for _,x in ipairs(v) do r.sum=r.sum+x;r.min=math.min(r.min or x,x);r.max=math.max(r.max or x,x) end
    if #v>0 then r.mean=r.sum/#v;local s=0;for _,x in ipairs(v) do s=s+(x-r.mean)^2 end;r.populationVariance=s/#v end;return r
end
local function scope(s)
    return type(s)=='table' and str(s.character) and str(s.world) and str(s.config) and num(s.clientVersion) and s.clientVersion>0 and num(s.version)
end
local function context(c)
    if type(c)~='table' then return false end
    for _,k in ipairs({'key','target','equipment','buffs','conditions'}) do if not str(c[k]) then return false end end;return true
end
local function norm(s) return s:lower():gsub('^%s+',''):gsub('%s+$',''):gsub('%s+',' ') end
local function provenance(p) return type(p)=='table' and str(p.source) and str(p.reference) end
function M.new(deps)
    if type(deps)~='table' or type(deps.evidence)~='table' or type(deps.evidence.analyze)~='function' then return nil,'evidence_dependency_required' end
    local api={}
    function api:build(raw,candidates,options)
        options=options or {};local input,ok=clone({raw=raw,candidates=candidates,options=options})
        if not ok then return nil,'unsafe_or_oversized_input' end
        raw,candidates,options=input.raw,input.candidates,input.options
        if type(raw)~='table' or type(options)~='table' or not scope(raw.scope) or not context(options.context) or not str(options.captureId) then return nil,'scope_context_capture_required' end
        local windowMode=options.associationPolicy=='controlled_attempt_window_candidate'
        local good,e=pcall(windowMode and deps.evidence.analyzeAttempts or deps.evidence.analyze,raw,candidates,{targetText=options.context.target,maxEvents=options.maxEvents,attempts=options.attempts})
        if not good or type(e)~='table' or not e.ok then return nil,'evidence_rejected' end
        local doc={schema='combo-lab-measurements-v1',version=1,scope=raw.scope,context=options.context,captureId=options.captureId,
            source={schema=raw.schema,capturedAtUnix=raw.capturedAtUnix,startedClockMs=raw.startedClockMs,evidenceVersion=deps.evidence.VERSION},
            damagePolicy=e.damagePolicy,associationPolicy=e.associationPolicy,minDamageExclusive=e.minDamageExclusive,minDamage=e.minDamage,ignoredSmallHits=e.ignoredSmallHits,ignoredSmallDamage=e.ignoredSmallDamage,
            validated=false,canExecute=false,catalog={},warnings=e.warnings,unmatchedDamage=e.unmatchedDamage,unknownOwnSpells=e.unknownOwnSpells,counts=e.counts}
        local aliases={}
        for _,c in ipairs(candidates) do
            local s=e.spells[c.id]
            doc.catalog[c.id]={id=c.id,spellCast=c.spellCast,orangeSpell=c.orangeSpell,distance=c.distance,
                candidateDamage=s.candidateDamage,provenDamage=stats({}),associations=s.associations,confirmations={},intervals=s.intervals,
                cooldowns={},controlledEvidence={},reliability=windowMode and 'controlled_attempt_window_candidate' or 'timestamp_candidate_not_causal'}
            local names={};for _,k in ipairs({'name','spellCast','orangeSpell'}) do if c[k] then names[#names+1]=c[k] end end
            for _,v in ipairs(c.aliases or {}) do names[#names+1]=v end
            for _,v in ipairs(names) do local n=norm(v);if aliases[n]==nil then aliases[n]=c.id elseif aliases[n]~=c.id then aliases[n]=false end end
        end
        -- Keep every recognized confirmation, including ambiguous duplicate timestamps.
        local byTime={}
        for i,v in ipairs(raw.events) do
            if type(v)=='table' and v.kind=='talk' and (v.mode==44 or v.mode=='44') and v.author==raw.scope.character and str(v.text) and num(v.elapsedMs,raw.durationSeconds and raw.durationSeconds*1000 or 86400000) and v.elapsedMs%1==0 then
                local g=byTime[v.elapsedMs] or {};byTime[v.elapsedMs]=g;g[#g+1]={id=aliases[norm(v.text)],eventIndex=i,elapsedMs=v.elapsedMs}
            end
        end
        local refs={}
        for _,g in pairs(byTime) do for _,v in ipairs(g) do if v.id then
            v.ambiguous=#g~=1;doc.catalog[v.id].confirmations[#doc.catalog[v.id].confirmations+1]=v;refs[v.eventIndex]=v
        end end end
        for _,s in pairs(doc.catalog) do table.sort(s.confirmations,function(a,b) if a.elapsedMs==b.elapsedMs then return a.eventIndex<b.eventIndex end;return a.elapsedMs<b.elapsedMs end) end
        -- Controlled proof is an explicit attestation, never inferred from repetitions.
        local protocols=options.controlledProtocols or {};if not arr(protocols,256) then return nil,'invalid_controlled_protocols' end
        local used,proven={},{}
        for _,p in ipairs(protocols) do
            if type(p)~='table' or not str(p.id) or not provenance(p.provenance) or p.captureId~=doc.captureId or not equal(p.context,doc.context) or not equal(p.scope,doc.scope)
                or p.kind~='isolated_damage' or p.isolationVerified~=true or p.targetVerified~=true or p.windowComplete~=true or p.attributionVerified~=true or not arr(p.confirmationEventIndices,10000) or #p.confirmationEventIndices==0 then return nil,'invalid_controlled_protocol' end
            for _,idx in ipairs(p.confirmationEventIndices) do
                local r=refs[idx];local s=r and doc.catalog[r.id];local found
                if not r or r.ambiguous or used[idx] then return nil,'ambiguous_or_reused_proof' end
                for _,a in ipairs(s.associations) do if a.confirmationEventIndex==idx and not a.ambiguous then found=a end end
                if not found then return nil,'proof_without_unambiguous_association' end
                used[idx]=true;proven[r.id]=proven[r.id] or {};proven[r.id][#proven[r.id]+1]=found.damage
                s.controlledEvidence[#s.controlledEvidence+1]={protocolId=p.id,confirmationEventIndex=idx,damage=found.damage,provenance=p.provenance,protocol=p}
            end
        end
        for id,s in pairs(doc.catalog) do
            s.provenDamage=stats(proven[id] or {})
            if deps.lookupCooldown then
                local sc=clone(doc.scope);local cx=clone(doc.context)
                local success,c=pcall(deps.lookupCooldown,id,sc,cx)
                if success and type(c)=='table' and c.kind=='configured' and c.unit=='ms' and num(c.valueMs,86400000) and c.valueMs>0 and provenance(c.provenance) then
                    s.cooldowns[#s.cooldowns+1]={kind='configured',valueMs=c.valueMs,unit='ms',provenance=c.provenance,verifiedInGame=false}
                else doc.warnings[#doc.warnings+1]='configured_cooldown_unavailable:'..id end
            end
        end
        local trials=options.periodicTrials or {};if not arr(trials,256) then return nil,'invalid_periodic_trials' end
        for _,p in ipairs(trials) do
            local a=type(p)=='table' and refs[p.firstConfirmationEventIndex];local b=type(p)=='table' and refs[p.secondConfirmationEventIndex]
            if not a or not b or a.id~=b.id or a.ambiguous or b.ambiguous or b.elapsedMs<=a.elapsedMs or not provenance(p.provenance)
                or p.captureId~=doc.captureId or not equal(p.scope,doc.scope) or not equal(p.context,doc.context) or p.kind~='periodic_attempts'
                or p.continuous~=true or p.otherConstraintsExcluded~=true or not num(p.periodMs,86400000) or p.periodMs<=0 or not num(p.jitterMs,p.periodMs) or not arr(p.attempts,10000) or #p.attempts<2 then return nil,'invalid_periodic_trial' end
            local last=a.elapsedMs;local lastRejected;local final
            for i,t in ipairs(p.attempts) do
                if type(t)~='table' or not num(t.elapsedMs,86400000) or t.elapsedMs<=last or t.elapsedMs-last>p.periodMs+p.jitterMs or t.elapsedMs-last<p.periodMs-p.jitterMs or not str(t.reference) then return nil,'undocumented_periodic_attempts' end
                if i==#p.attempts then
                    if t.outcome~='confirmed' or t.confirmationEventIndex~=b.eventIndex or t.elapsedMs>b.elapsedMs then return nil,'missing_final_confirmation' end;final=t.elapsedMs
                else
                    if t.outcome~='rejected' or t.explicitCause~='individual_cooldown' then return nil,'unresolved_attempt_not_cooldown' end;lastRejected=t.elapsedMs
                end;last=t.elapsedMs
            end
            doc.catalog[a.id].cooldowns[#doc.catalog[a.id].cooldowns+1]={kind='operational',unit='ms',valueMs=b.elapsedMs-a.elapsedMs,
                upperMs=b.elapsedMs-a.elapsedMs,lowerExclusiveMs=lastRejected-a.elapsedMs,attemptResolutionMs=p.periodMs+p.jitterMs,
                confirmationLatencyMs=b.elapsedMs-final,serverCooldownCertified=false,provenance=p.provenance,protocol=p}
        end
        local out,safe=clone(doc);if not safe then return nil,'document_limit_exceeded' end;return out
    end
    return api
end
local function document(d)
    if type(d)~='table' or d.schema~='combo-lab-measurements-v1' or d.version~=1 or d.validated~=false or d.canExecute~=false or not scope(d.scope) or not context(d.context) or not str(d.captureId) or type(d.catalog)~='table' then return false end
    local n=0
    for id,s in pairs(d.catalog) do
        n=n+1;if n>256 or not str(id) or type(s)~='table' or s.id~=id or type(s.candidateDamage)~='table' or type(s.provenDamage)~='table' or not arr(s.cooldowns,257) then return false end
        for _,stat in ipairs({s.candidateDamage,s.provenDamage}) do if not num(stat.count,10000) or stat.count%1~=0 or not num(stat.sum) or (stat.count>0 and not num(stat.mean)) then return false end end
        for _,c in ipairs(s.cooldowns) do if type(c)~='table' or (c.kind~='configured' and c.kind~='operational') or not num(c.valueMs,86400000) or c.valueMs<=0 or not provenance(c.provenance) then return false end end
    end;return true
end
-- Export is a detached JSON-ready document, not encoded JSON or a file write.
function M.export(doc,expectedScope,expectedContext)
    local d,ok=clone(doc);if not ok or not document(d) or not equal(d.scope,expectedScope) or not equal(d.context,expectedContext) then return nil,'invalid_document_or_scope' end
    d.damagePolicy=policy(d);return d
end
function M.compare(a,b)
    local x,ok=clone(a);local y,good=clone(b)
    if not ok or not good or not document(x) or not document(y) then return nil,'invalid_documents' end
    local samePolicy=policy(x)==policy(y)
    local compatible=samePolicy and equal(x.scope,y.scope) and equal(x.context,y.context)
    local out={compatible=compatible,merged=false,reason=not samePolicy and 'incompatible_damage_policy' or compatible and 'same_declared_conditions' or 'different_scope_or_conditions',leftDamagePolicy=policy(x),rightDamagePolicy=policy(y),spells={}}
    for id,s in pairs(x.catalog) do local t=y.catalog[id];if t then out.spells[id]={leftCandidate=s.candidateDamage,rightCandidate=t.candidateDamage,leftProven=s.provenDamage,rightProven=t.provenDamage} end end;return out
end
-- Explicit exploratory assumptions; no universal validation gate and no silent zero.
function M.exploratoryModel(doc,request)
    local d,ok=clone(doc);local r,safe=clone(request)
    if not ok or not safe or not document(d) or type(r)~='table' or not provenance(r.provenance) or not arr(r.spells,256) or #r.spells==0 or not num(r.tickMs,86400000) or not num(r.confirmationLatencyMs,86400000) then return nil,'explicit_model_assumptions_required' end
    if policy(d)~=DAMAGE_POLICY then return nil,'incompatible_damage_policy' end
    local out={damagePolicy=policy(d),schema='combo-lab-exploratory-model-v1',exploratory=true,validated=false,canExecute=false,scope=d.scope,context=d.context,captureId=d.captureId,
        spells={},options={tickMs=r.tickMs,confirmationLatencyMs=r.confirmationLatencyMs},provenance=r.provenance,assumptions={},warnings={'not_universal_proof','success_assumed','unmodeled_group_pair_resource_constraints'}}
    local seen={}
    for _,h in ipairs(r.spells) do
        local s=type(h)=='table' and d.catalog[h.id]
        if not s or seen[h.id] or not provenance(h.provenance) or not num(h.lockMs,86400000) or not num(h.damageDelayMs,86400000) or not num(h.distance) or not str(h.spellCast) or not str(h.orangeSpell) then return nil,'invalid_spell_hypotheses' end
        seen[h.id]=true;local damage=h.damageSource=='candidate' and s.candidateDamage or h.damageSource=='proven' and s.provenDamage
        local cd=s.cooldowns[h.cooldownIndex or 0]
        if not damage or damage.count==0 or not cd or not num(cd.valueMs) or (cd.valueMs==0 and h.lockMs==0) then return nil,'missing_selected_measurement' end
        out.spells[#out.spells+1]={id=h.id,spellCast=h.spellCast,orangeSpell=h.orangeSpell,distance=h.distance,damageMean=damage.mean,cooldownMs=cd.valueMs,lockMs=h.lockMs,damageDelayMs=h.damageDelayMs}
        out.assumptions[#out.assumptions+1]={id=h.id,damageSource=h.damageSource,damageCount=damage.count,cooldown=cd,hypotheses=h}
    end
    return out
end
ComboLabMeasurements=M
return M
