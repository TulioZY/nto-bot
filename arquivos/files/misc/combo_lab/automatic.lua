-- Pure orchestrator; adapters exclusively own game IO. No initialization effects.
local A={VERSION='1.9.0'}
-- Log de diagnostico (storage/combo_lab_log.txt): so na maquina de desenvolvimento (Bot.dev); nunca altera o combo.
local function LOG(...)
    local args={...};local count=0;for k in pairs(args) do if type(k)=='number' and k>count then count=k end end
    if not Bot.dev then return end
    pcall(function()
        if not (g_resources and g_resources.writeFileContents) then return end
        local base=MAIN_DIRECTORY or ('/bot/'..modules.game_bot.contentsPanel.config:getCurrentOption().text..'/storage/')
        local path=base..'combo_lab_log.txt'
        local parts={};for i=1,count do parts[#parts+1]=tostring(args[i]) end
        local old='';if g_resources.fileExists(path) then old=g_resources.readFileContents(path) or '' end
        if #old>250000 then old=old:sub(-200000);old=old:gsub('^[^\n]*\n','') end
        g_resources.writeFileContents(path,old..os.date('%d/%m %H:%M:%S')..' '..table.concat(parts,' ')..'\n')
    end)
end
local FINAL_REPS=4   -- rodadas totais (1 da triagem + 3) dos finalistas; a pontuacao usa a MEDIANA (um pico de lag nao decide)
local function median(v)
    local s={};for i,x in ipairs(v) do s[i]=x end;table.sort(s)
    local n=#s;if n==0 then return 0 end
    if n%2==1 then return s[(n+1)/2] end
    return (s[n/2]+s[n/2+1])/2
end
-- Memoria do melhor combo (por personagem e modo): o proximo ensaio o testa de novo e so troca se o novo for claramente melhor.
local MEM_FILE='combo_lab_melhor_v1.json'
local function memLoad()
    local ok,v=pcall(function() local raw=ComboLabArchive.read(MEM_FILE);if raw then return json.decode(raw) end end)
    if ok and type(v)=='table' and type(v.entries)=='table' then return v end
    return {entries={}}
end
local function memSave(doc) pcall(function() ComboLabArchive.write(MEM_FILE,json.encode(doc)) end) end
ComboLabLog=LOG
local function ORD(order) local t={};for i,id in ipairs(order or {}) do t[i]=tostring(id) end return table.concat(t,' > ') end
local function num(x) return type(x)=='number' and x==x and x>=0 and x<math.huge end
local function str(x) return type(x)=='string' and #x>0 and #x<=4096 end
local function norm(x) return x:lower():gsub('^%s+',''):gsub('%s+$',''):gsub('%s+',' ') end
local function provenance(x) return type(x)=='table' and str(x.source) and str(x.reference) end
local function stats(v)
    local s={count=#v,sum=0,unit='ms'}
    for _,x in ipairs(v) do s.sum=s.sum+x;s.min=math.min(s.min or x,x);s.max=math.max(s.max or x,x) end
    if #v>0 then s.mean=s.sum/#v;s.variance=0;for _,x in ipairs(v) do s.variance=s.variance+(x-s.mean)^2 end;s.variance=s.variance/#v end
    return s
end
local flags={'contextUnchanged','targetAlive','targetVisible','sameFloor','lineOfSight','hpSafe','resourcesSafe','manualClear','fugaClear','exclusiveControl'}
function A.new(a,o)
    o=o or {}
    if type(a)~='table' or type(o)~='table' then return nil,'invalid_options' end
    for _,k in ipairs({'resolve','clock','target','safety','equipment','prepare','restore','cast','persist'}) do if type(a[k])~='function' then return nil,'missing_'..k end end
    for _,k in ipairs({'core','evidence','measurements','persistence','rotationTrials'}) do if type(a[k])~='table' then return nil,'missing_'..k end end
    local copy=a.persistence.copyData
    local cfg={confirmationMs=500,sampleWindowMs=2000,quietSettleMs=500,maxWindowMs=5000,warmupDrainMs=2000,marginMs=100,maxAttemptsPerSpell=10,maxEvents=10000,timeoutMs=3600000,resetTimeoutMs=30000,topN=3,searchBudget=4000,searchSliceMs=8,searchDeadlineMs=45000,maxCandidates=2000,tickMs=100}
    for k,v in pairs(cfg) do v=o[k] or v;if not num(v) or v<1 or v%1~=0 then return nil,'invalid_'..k end;cfg[k]=v end
    if cfg.sampleWindowMs<cfg.confirmationMs or cfg.maxWindowMs<cfg.sampleWindowMs or cfg.maxWindowMs>30000 or cfg.quietSettleMs>cfg.maxWindowMs or cfg.warmupDrainMs>30000 or cfg.maxEvents>10000 or cfg.topN>100 or cfg.maxAttemptsPerSpell>100 or cfg.timeoutMs>86400000 or cfg.resetTimeoutMs>30000 or cfg.maxCandidates>100000 or cfg.searchBudget>10000 or cfg.searchSliceMs>50 or cfg.searchDeadlineMs>300000 then return nil,'invalid_limits' end
    local windowMode=o.associationPolicy=='controlled_attempt_window_candidate'
    local continuous=windowMode and o.continuousCalibration~=false
    if continuous and (type(a.calibration)~='table' or type(a.calibration.new)~='function') then return nil,'missing_calibration' end
    local aliasFilter=o.aliasPolicy=='catalog_only_v1'
    if not windowMode and o.sampleWindowMs==nil then cfg.sampleWindowMs=1000 end
    local scope=copy(o.scope);local context=copy(o.context)
    if type(scope)~='table' or type(context)~='table' or not str(o.captureId) then return nil,'metadata_required' end
    local r={state='idle',armed=false};local out={schema='combo-lab-automatic-v1',validated=false,canExecute=false,scope=scope,context=context,captureId=o.captureId,attempts={},samples={},rotationRecords={},associationPolicy=windowMode and 'controlled_attempt_window_candidate' or 'timestamp_candidate',aliasPolicy=o.aliasPolicy,ignoredOwnAliases=0,diagnostics={},warnings={'ignored_external_spells_may_still_deal_damage','bounded_drain_cannot_exclude_all_late_tails','candidate_damage_not_causal','alias_correlation_not_network_identity','cooldown_intervals_are_observed_upper_bounds','candidate_damage_not_causal','no_legacy_baseline'}}
    local catalog,aliases,target,started,last,nextAt,pending,index,job,model,runner,candidate,repetition,busy,restoring,terminal,robust
    local calibration,cacheSavedSamples,cacheSavedPairs,cacheCommittedSpells
    local rotationPlan,plannedIndex,rotationStage
    local CONTINUITY_BUDGET_MS=700
    local function runContinuity(record)
        local run=record and record.runs and record.runs[1]
        if not run or not run.complete then return nil end
        local horizon=tonumber(run.observedMs)
        if not horizon or horizon<=0 then return nil end
        local prev,maxGap,excess,confirmed=0,0,0,0
        for _,cast in ipairs(run.casts or {}) do
            local t=cast.confirmedAtMs and (cast.confirmedAtMs-run.startedAtMs)
            if t and t>=prev and t<horizon and cast.outcome=='confirmed' then
                local gap=t-prev
                maxGap=math.max(maxGap,gap)
                excess=excess+math.max(0,gap-CONTINUITY_BUDGET_MS)
                prev=t;confirmed=confirmed+1
            end
        end
        local tail=horizon-prev
        maxGap=math.max(maxGap,tail)
        excess=excess+math.max(0,tail-CONTINUITY_BUDGET_MS)
        return {maxConfirmedGapMs=maxGap,longConfirmedGapMs=excess,confirmedCasts=confirmed,horizonMs=horizon}
    end
    local function balancedScore(damage,continuity)
        if not continuity or not num(damage) then return -math.huge end
        local excessMax=math.max(0,continuity.maxConfirmedGapMs-CONTINUITY_BUDGET_MS)
        return damage-(damage/continuity.horizonMs)*(0.55*continuity.longConfirmedGapMs+1.80*excessMax)
    end
    local function selectedCandidates(pool,quantity)
        local chosen,signatures={},{ }
        for _,cand in ipairs(pool or {}) do
            local signature=cand.openingSignature or table.concat(cand.order or {},'|')
            if not signatures[signature] then
                chosen[#chosen+1]=copy(cand);signatures[signature]=true
                if #chosen>=quantity then return chosen end
            end
        end
        for _,cand in ipairs(pool or {}) do
            local duplicate=false
            for _,seen in ipairs(chosen) do if seen.candidateIndex==cand.candidateIndex then duplicate=true;break end end
            if not duplicate then chosen[#chosen+1]=copy(cand) end
            if #chosen>=quantity then break end
        end
        return chosen
    end
    local function call(k,...) local ok,x,y=pcall(a[k],...);if not ok then return nil,'adapter_'..k end;return x,y end
    local progress
    local function save()
        r.state=terminal or r.state
        if progress then progress(true) end
        out.state=terminal or r.state;out.reason=r.reason;out.armed=false
        local receipt,why=call('persist',copy(out));out.persistence={ok=type(receipt)=='table' and receipt.verified==true,receipt=receipt,reason=why}
        r.state=terminal or r.state
    end
    local function restored(v)
        if type(v)=='table' and v.pending==true then restoring=true;r.state='restoring';return end
        restoring=false;out.restore={ok=v==true,reason=v~=true and 'restore_unverified' or nil};save()
    end
    local function finish(state,reason)
        if terminal then return nil,r.reason end
        LOG('fim do ensaio:',tostring(state),tostring(reason))
        r.armed=false;terminal=state;r.reason=reason;r.state=state
        if pending then pending.reason=reason;pending.outcome='incomplete';pending=nil end
        if job and not job.done then job:cancel() end
        if runner and runner:status().armed then runner:stop(reason);out.rotationRecords[#out.rotationRecords+1]=runner:result() end
        restored(call('restore',reason));return nil,reason
    end
    local function clock()
        local n=call('clock');if not num(n) or n%1~=0 or (last and n<last) then finish('blocked','clock');return end;last=n;return n
    end
    local function guards(equipmentRequired)
        local t=call('target');if (not str(t) and not num(t)) or (target~=nil and target~=t) then return nil,'target_changed_or_missing' end
        local s=call('safety',t,copy(scope));if type(s)~='table' then return nil,'safety_unknown' end
        for _,k in ipairs(flags) do if s[k]~=true then return nil,k end end
        if s.comparisonKey~=scope.comparisonKey or not num(s.targetDistance) then return nil,'context_changed' end
        if catalog then for _,c in ipairs(catalog) do if s.targetDistance>c.distance then return nil,'out_of_range' end end end
        if equipmentRequired then local e=call('equipment',t);if type(e)~='table' or e.ready~=true or e.contextKey~=scope.equipmentKey then return nil,'equipment_blocked_empty_hands_manually' end end
        return t,nil,s
    end
    local searchStarted
    local drainSince,lastDrainHit
    local resetSince
    local progressAt,progressState
    progress=function(force)
        local n=last or started or 0
        if not force and progressAt and n-progressAt<1000 and progressState==r.state then return end
        progressAt=n;progressState=r.state
        local valid,current=0,0
        for id,b in pairs(out.samples) do valid=valid+#b.valid;if catalog and catalog[index] and id==catalog[index].id then current=#b.valid end end
        local cs=calibration and calibration:status()
        if continuous and cs and (r.state=='sampling' or r.state=='pairs') then index=cs.index;current=cs.confirmed;valid=(cs.index-1)*5+cs.confirmed end
        local reason=r.reason or (r.state=='optimizing' and 'simulacao local; sem casts' or (resetSince and 'aguardando reset' or (pending and 'aguardando janela de dano' or 'aguardando proximo tick')))
        local rotationStatus=runner and runner:status()
        local rotationGoal=rotationStage=='final' and 3 or 1
        local testGoal=out.testPlan and out.testPlan.plannedTotal or 0
        if r.state=='rotations' and rotationStatus then reason=rotationStatus.state=='warmup' and 'aguardando reset' or (rotationStatus.pending and 'aguardando confirmacao' or 'executando ordem') end
        if continuous and cs and (r.state=='sampling' or r.state=='pairs') then
            reason=r.state=='sampling' and (cs.multiHitPhase=='isolated' and ('Multi-hit: observando dano prolongado, lancamentos isolados '..tostring(cs.multiShots or 0)..'/5') or (cs.multiHitPhase=='draining' and 'Multi-hit: aguardando fim dos efeitos anteriores (cooldown ja medido)' or ('confirmacoes '..cs.confirmed..'/5 | danos '..cs.hits..'/5'))) or ('exaust entre pares '..cs.pairIndex..'/'..cs.pairTotal)
        end
        local p={multiHitPhase=cs and cs.multiHitPhase or nil,multiShots=cs and cs.multiShots or nil,phase=r.state,elapsedMs=math.max(0,n-(started or n)),evaluated=job and job.evaluated or 0,candidateLimit=job and job.candidateLimit or cfg.maxCandidates,workUnits=job and job.workUnits or 0,validSamples=valid,sampleIndex=index,sampleValid=current,sampleGoal=5,candidate=candidate,candidateTotal=out.candidates and #out.candidates or 0,repetition=repetition,repetitionGoal=rotationGoal,testIndex=plannedIndex,testGoal=testGoal,testStage=rotationStage,reason=reason,rotationState=rotationStatus and rotationStatus.state,casts=rotationStatus and rotationStatus.casts,searchElapsedMs=searchStarted and n-searchStarted or nil,truncated=job and job.truncated or false}
        local labels={preparing='Preparando',sampling='Medindo',optimizing='Comparando ordens',pairs='Medindo exhaust',rotations='Testando ordens',complete='Resultado pronto',blocked='Bloqueado',stopped='Interrompido',restoring='Finalizando'}
        p.text=(labels[r.state] or r.state)..' | '..math.floor(p.elapsedMs/1000)..'s | '
        if r.state=='optimizing' then p.text=p.text..p.evaluated..'/'..p.candidateLimit..' candidatas'
        elseif r.state=='sampling' then p.text=p.text..'jutsu '..tostring(index)..'/'..tostring(catalog and #catalog or 0)..' | validas '..current..'/5'
        elseif r.state=='pairs' then p.text=p.text..'par '..tostring(cs and cs.pairIndex or 0)..'/'..tostring(cs and cs.pairTotal or 0)
        elseif r.state=='rotations' then p.text=p.text..(rotationStage=='final' and 'final' or 'selecao')..' '..tostring(plannedIndex)..'/'..tostring(testGoal)..' | candidata '..tostring(candidate)..'/'..tostring(out.candidates and #out.candidates or 0)..' | repeticao '..tostring(repetition)..'/'..tostring(rotationGoal)
        end
        if r.state=='optimizing' then p.text=p.text..' | sem casts'
        elseif r.state=='sampling' and continuous then
            if cs and cs.multiHitPhase=='isolated' then p.text=p.text..' | MULTI-HIT longo '..tostring(cs.multiShots or 0)..'/5 | hits acumulados '..tostring(cs.hits or 0)..' | termina com '..tostring((cs.multiQuietMs or 2500)/1000)..'s sem hit >= '..tostring(cs.multiMinHit or 7000)
            elseif cs and cs.multiHitPhase=='draining' then p.text=p.text..' | aguardando dano residual terminar antes de medir isolado'
            else p.text=p.text..' | confirmacoes '..current..'/5 | danos '..tostring(cs and cs.hits or 0) end
        elseif r.state=='sampling' then p.text=p.text..' | '..(resetSince and 'reset' or (pending and 'janela' or 'intervalo'))
        elseif r.state=='rotations' then p.text=p.text..' | '..(rotationStatus and rotationStatus.state=='warmup' and 'reset' or 'casts '..tostring(rotationStatus and rotationStatus.casts or 0))
        else p.text=p.text..' | '..reason end
        if continuous and (r.state=='sampling' or r.state=='pairs') and out.ignoredOwnAliases>0 then
            p.text=p.text..' | outros ignorados '..tostring(out.ignoredOwnAliases)
        end
        p.ignoredOwnAliases=out.ignoredOwnAliases
        if p.truncated then p.text=p.text..' | busca parcial' end
        out.progress=p;out.progressLog=out.progressLog or {};out.progressLog[#out.progressLog+1]=p.text
        if #out.progressLog>12 then table.remove(out.progressLog,1) end
        if type(a.checkpoint)=='function' then local ok,why=call('checkpoint',{schema='combo-lab-progress-v1',captureId=out.captureId,progress=copy(p),log=copy(out.progressLog),error=copy(out.lastError),search=copy(out.search)});out.checkpoint={ok=ok==true,reason=why} end
    end
    local function resetReady(n)
        local t,why,s=guards(true);if not t then finish('blocked',why);return false end
        if s.resetReady==true then resetSince=nil;return true end
        resetSince=resetSince or n
        if n-resetSince>=cfg.resetTimeoutMs then finish('blocked','reset_timeout') end
        return false
    end
    function r:testTarget() local t,why=guards(true);return t and {ok=true,target=t} or nil,why end
    function r:start(names,mode,consent)
        if self.state~='idle' then return nil,'single_use' end
        if consent~=true and o.explicitConsent~=true then return nil,'explicit_consent_required' end
        if mode~='Burst10' and mode~='DPS60' then return nil,'invalid_mode' end
        if type(names)~='table' or #names==0 or #names>256 then return nil,'invalid_names' end
        for _,n in ipairs(names) do if not str(n) then return nil,'invalid_names' end end
        local c,why=call('resolve',copy(names));c=copy(c)
        if type(c)~='table' or #c~=#names then return nil,why or 'catalog_unresolved' end
        aliases={};local ids={}
        for _,s in ipairs(c) do
            if type(s)~='table' or not str(s.id) or ids[s.id] or not str(s.spellCast) or not str(s.orangeSpell) or not num(s.distance) or (s.multiHit~=nil and type(s.multiHit)~='boolean') then return nil,'invalid_native_catalog' end;ids[s.id]=true
            local cd=s.cooldown;local h=s.timing
            if type(cd)~='table' or cd.kind~='configured' or cd.unit~='ms' or not num(cd.valueMs) or cd.valueMs<=0 or cd.valueMs>86400000 or not provenance(cd.provenance) then return nil,'insufficient_evidence_cooldown' end
            if type(h)~='table' or not num(h.lockMs) or not num(h.damageDelayMs) or not provenance(h.provenance) then return nil,'insufficient_evidence_timing' end
            local list={s.spellCast,s.orangeSpell};if s.aliases~=nil and type(s.aliases)~='table' then return nil,'invalid_alias' end
            for _,v in ipairs(s.aliases or {}) do list[#list+1]=v end
            for _,v in ipairs(list) do if not str(v) or norm(v)=='' then return nil,'invalid_alias' end;local k=norm(v);if aliases[k] and aliases[k]~=s.id then return nil,'ambiguous_alias' end;aliases[k]=s.id end
        end
        local b=a.measurements.new({evidence=a.evidence});local probe,err=b:build({schema='combo-lab-raw-v2',scope=scope,events={},startedClockMs=0},c,{captureId=o.captureId,context=context});if not probe then return nil,err end
        catalog=c;out.catalog=copy(c);out.mode=mode;out.config=copy(cfg)
        local t,err=guards(false);if not t then return nil,err end;target=t
        started=clock();if not started then return nil,'clock' end
        out.raw={schema='combo-lab-raw-v2',scope=copy(scope),startedClockMs=started,events={}}
        for _,s in ipairs(catalog) do out.samples[s.id]={valid={},attemptCount=0} end
        if continuous then
            local reused={};if type(a.cacheLoad)=='function' then local ok,value=pcall(a.cacheLoad,catalog,o.pairRepetitions or 2);if ok and type(value)=='table' then reused=value end end
            calibration,err=a.calibration.new(catalog,{attemptIntervalMs=o.attemptIntervalMs or 20,pairRepetitions=o.pairRepetitions or 2,cached=reused})
            if not calibration then return nil,err end
            out.cache={loadedSpells=calibration:status().reusedSpells or 0,loadedPairs=calibration:status().reusedPairs or 0,
                cacheReason=reused.cacheReason,changed=reused.changed,contextMatch=reused.contextMatch}
            cacheCommittedSpells=out.cache.loadedSpells
        end
        scope.experimentalConsent=true;self.armed=true;self.state='preparing';index=1
        return true
    end
    local function buildModel()
        local b=a.measurements.new({evidence=a.evidence,lookupCooldown=function(id) for _,s in ipairs(catalog) do if s.id==id then return copy(s.cooldown) end end end})
        local doc,why=b:build(out.raw,catalog,{captureId=o.captureId,context=context,associationPolicy=(windowMode and not continuous) and o.associationPolicy or nil,attempts=(windowMode and not continuous) and out.attempts or nil});if not doc then return finish('blocked',why) end;out.measurements=doc
        if continuous then
            doc.associationPolicy='continuous_orange_confirmation_opt_in_multihit_isolated_damage'
            doc.warnings[#doc.warnings+1]='normal_spells_use_five_single_hit_samples;only_opted_in_multihit_uses_isolated_damage_windows'
            for _,s in ipairs(catalog) do
                local m=out.calibration.spells[s.id]
                local item=doc.catalog[s.id]
                item.candidateDamage=copy(m.damage)
                item.reliability='five_cast_damage_window_sums_candidate_not_causal'
                item.cooldowns[#item.cooldowns+1]={kind='operational',valueMs=m.cooldownMs,unit='ms',verifiedInGame=false,serverCooldownCertified=false,attemptResolutionMs=out.calibration.config.attemptIntervalMs,provenance={source='five orange confirmations in bounded repeated attempts',reference=out.captureId..'/'..s.id}}
            end
        end
        model={spells={},options={tickMs=100,confirmationLatencyMs=0},assumptions={}}
        local latencies={}
        for _,s in ipairs(catalog) do
            local values,send,delay={},{},{}
            for _,v in ipairs(out.samples[s.id].valid) do values[#values+1]=v.damage
                if not continuous then send[#send+1]=v.confirmedAtMs-v.sentAtMs;delay[#delay+1]=v.damageAtMs-v.confirmedAtMs;latencies[#latencies+1]=v.confirmedAtMs-v.sentAtMs end
            end
            local measured={damage=stats(values),sendToConfirm=stats(send),confirmToDamage=stats(delay)};measured.damage.unit='damage';out.samples[s.id].statistics=measured
            local observed=continuous and out.calibration.spells[s.id]
            model.spells[#model.spells+1]={id=s.id,spellCast=s.spellCast,orangeSpell=s.orangeSpell,multiHit=s.multiHit==true,aliases=copy(s.aliases),distance=s.distance,damageMean=measured.damage.mean,cooldownMs=observed and observed.cooldownMs or s.cooldown.valueMs,lockMs=observed and 0 or s.timing.lockMs,damageDelayMs=continuous and s.timing.damageDelayMs or (windowMode and math.max(0,measured.confirmToDamage.mean) or s.timing.damageDelayMs),pairLocks=continuous and copy(out.calibration.pairLocks[s.id] or {}) or nil,multiHitObserved=observed and observed.multiHitObserved or false,hitCounts=observed and copy(observed.hitCounts) or nil,damageMethod=observed and observed.damageMethod or nil,effectDamageSchedule=observed and copy(observed.effectDamageSchedule) or nil,effectLastHitMs=observed and observed.effectLastHitMs or nil,effectObservationMs=observed and observed.effectObservationMs or nil}
            model.assumptions[#model.assumptions+1]={id=s.id,cooldown=observed and {kind='operational_orange_upper_bound',observations=copy(observed.cooldownIntervalsMs),estimateMs=observed.cooldownMs,attemptResolutionMs=out.calibration.config.attemptIntervalMs} or copy(s.cooldown),timing=copy(s.timing),damageSource=continuous and (s.multiHit and 'five_isolated_multihit_cast_damage_sums_candidate_only' or 'five_single_hit_damage_samples_candidate_only') or (windowMode and 'five_valid_controlled_attempt_window_candidates' or 'five_valid_same_timestamp_candidates'),delaySource=continuous and (s.multiHit and 'observed_long_tail_hit_schedule_not_causal' or 'configured_hypothesis_no_causal_delay') or (windowMode and 'observed_window_candidate_not_causal' or 'same_timestamp_candidate_not_causal'),lockSource=continuous and 'pairwise_orange_confirmations_operational_upper_bound' or 'explicit_hypothesis_no_exhaust_observation',measuredTiming=measured,delayDivergenceMs=measured.confirmToDamage.mean and measured.confirmToDamage.mean-s.timing.damageDelayMs or nil}
        end
        model.options.confirmationLatencyMs=stats(latencies).mean or (continuous and cfg.tickMs or 0);out.model=copy(model)
        local opts=copy(model.options)
        -- jutsus que o usuario marcou como OBRIGATORIOS: nenhuma ordem sem eles entra na busca
        do
            local want=type(o.requiredNames)=='table' and o.requiredNames or {}
            local ids,names={},{}
            for _,s in ipairs(model.spells) do
                if want[norm(tostring(s.spellCast))]==true then ids[#ids+1]=s.id;names[#names+1]=tostring(s.spellCast) end
            end
            opts.requiredIds=ids;out.required=names
        end
        opts.topK=math.max(400,cfg.topN*20) -- pool for genuinely different opening patterns
        local plan=type(a.core.searchPlan)=='function' and a.core.searchPlan(#model.spells)
        if plan then
            cfg.maxCandidates=math.min(100000,plan.candidateLimit)
            cfg.searchDeadlineMs=math.min(300000,plan.deadlineMs)
            out.searchPlan=copy(plan)
            if plan.longSearch then
                out.warnings[#out.warnings+1]='large_skill_list_search_can_take_longer;simulation_budget_is_not_a_real_cast_count'
            end
        end
        out.config=copy(cfg)
        opts.maxCandidates=cfg.maxCandidates
        opts.continuityGapMs=700
        opts.candidateLimit=cfg.maxCandidates
        do
            LOG('=== NOVO ENSAIO | modo '..tostring(out.mode)..' | '..#model.spells..' jutsus | cache: '..tostring(out.cache and out.cache.loadedSpells)..' jutsus, '..tostring(out.cache and out.cache.loadedPairs)..' pares'..((out.cache and out.cache.changed) and (' (motivo: '..tostring(out.cache.changed)..')') or ''))
            for _,s in ipairs(model.spells) do
                local sum,n=0,0;for _,ms in pairs(s.pairLocks or {}) do sum=sum+ms;n=n+1 end
                LOG('  jutsu',s.id,'| dano',math.floor(s.damageMean or 0),'| cooldown',s.cooldownMs,'| multi',tostring(s.multiHit),'| exhaust medio dos pares',n>0 and math.floor(sum/n) or '-','| alcance',s.distance)
            end
            LOG('  opcoes: tick',tostring(model.options.tickMs),'latencia',tostring(model.options.confirmationLatencyMs),'| limite de candidatos',tostring(cfg.maxCandidates),'| prazo',tostring(cfg.searchDeadlineMs))
        end
        searchStarted=last;job=a.core.optimize(model.spells,out.mode,opts);if job.errors then return finish('blocked','simulation_failed') end;r.state='optimizing'
    end
    -- Adaptive validation: every candidate once, then two EXTRA runs
    -- for each of the best two preliminary candidates (5 + 2*2 = 9).
    local function buildFinalPlan()
        local screening={}
        for i=1,#out.candidates do
            local values={}
            for _,record in ipairs(out.rotationRecords) do
                if record.automaticCandidate==i and record.automaticStage=='screening' and record.runs and record.runs[1] and record.runs[1].complete then
                    local cont=runContinuity(record)
                    values[#values+1]={damage=record.runs[1].candidateDamage,continuity=cont}
                end
            end
            if #values~=1 or not values[1].continuity then return nil,'screening_sample_missing:'..i end
            local v=values[1]
            screening[#screening+1]={candidate=i,damage=v.damage,score=balancedScore(v.damage,v.continuity),continuity=v.continuity}
        end
        table.sort(screening,function(x,y)
            if x.score~=y.score then return x.score>y.score end
            if x.damage~=y.damage then return x.damage>y.damage end
            return x.candidate<y.candidate
        end)
        local finalists={}
        -- A melhor ordem da simulacao (candidata 1) sempre disputa a final: com ela como referencia a regra de empate de 3% estabiliza o resultado.
        local chosen={}
        for i=1,math.min(2,#screening) do chosen[i]=screening[i].candidate end
        -- ...mas so se ela nao foi claramente pior na triagem (>3% abaixo do melhor): senao gastaria as rodadas finais com ela
        if #chosen>=2 and chosen[1]~=1 and chosen[2]~=1 then
            if out.candidates[1] and out.candidates[1].previousBest then chosen[2]=1   -- o melhor anterior sempre e retestado na final
            else
                for _,s in ipairs(screening) do
                    if s.candidate==1 and s.score>=screening[1].score*0.97 then chosen[2]=1 end
                end
            end
        end
        for i=1,#chosen do
            local ci=chosen[i]
            finalists[#finalists+1]=ci
            for rep=2,FINAL_REPS do rotationPlan[#rotationPlan+1]={candidate=ci,repetition=rep,stage='final'} end
        end
        for _,s in ipairs(screening) do LOG('triagem candidata',s.candidate,ORD(out.candidates[s.candidate].order),'| dano',math.floor(s.damage or 0),'| pontuacao',math.floor(s.score or 0),'| maior pausa ms',tostring(s.continuity and s.continuity.maxConfirmedGapMs),'| pausas longas ms',tostring(s.continuity and s.continuity.longConfirmedGapMs)) end
        out.testPlan.screeningRanking=copy(screening)
        out.testPlan.finalists=copy(finalists)
        rotationStage='final'
        return true
    end
    local function newRunner()
        local step=rotationPlan and rotationPlan[plannedIndex]
        if not step then return finish('blocked','trial_plan_missing') end
        candidate=step.candidate;repetition=step.repetition;rotationStage=step.stage
        local adapters={core=a.core,clock=a.clock,target=a.target,safety=a.safety,equipment=a.equipment,cast=function(...) if not r.armed then return false end;return a.cast(...) end,
            restore=function() return false end,persist=function() return nil end}
        local why;runner,why=a.rotationTrials.new(adapters,model.spells,{out.candidates[candidate]},{mode=out.mode,topN=1,repetitions=1,periodMs=cfg.tickMs,confirmationMs=continuous and 5000 or cfg.confirmationMs,retryIntervalMs=continuous and 50 or nil,warmupMs=cfg.sampleWindowMs+cfg.marginMs,maxEvents=cfg.maxEvents,maxCasts=10000,strictDamageAbove100=windowMode,aliasPolicy=o.aliasPolicy})
        if not runner then return finish('blocked',why) end
        local ok,err=runner:start(true,scope);if not ok then return finish('blocked',err) end;r.state='rotations'
    end
    local conclude
    local function choose()
        local ranked={}
        local finalist={};for _,i in ipairs(out.testPlan.finalists or {}) do finalist[i]=true end
        for i,c in ipairs(out.candidates) do
            local v,weighted,gaps,excesses,confirmed={},{},{},{},{}
            for _,record in ipairs(out.rotationRecords) do
                if record.automaticCandidate==i and record.runs and record.runs[1] and record.runs[1].complete then
                    local damage=record.runs[1].candidateDamage
                    local cont=runContinuity(record)
                    if not cont then return finish('blocked','missing_rotation_continuity:'..i) end
                    v[#v+1]=damage
                    weighted[#weighted+1]=balancedScore(damage,cont)
                    gaps[#gaps+1]=cont.maxConfirmedGapMs
                    excesses[#excesses+1]=cont.longConfirmedGapMs
                    confirmed[#confirmed+1]=cont.confirmedCasts
                end
            end
            local expected=finalist[i] and FINAL_REPS or 1
            if #v~=expected then return finish('blocked','adaptive_complete_runs_required:'..i) end
            local st=stats(v);st.unit='damage'
            ranked[#ranked+1]={candidate=i,order=copy(c.order),measured=st,
                balancedScore=median(weighted),
                continuity={maxGapMs=stats(gaps).max,meanMaxGapMs=stats(gaps).mean,longGapMs=stats(excesses).mean,
                    confirmedCasts=stats(confirmed).mean,thresholdMs=CONTINUITY_BUDGET_MS,source='confirmed_orange_during_real_rotation'},
                finalist=finalist[i]==true,horizonMs=out.mode=='Burst10' and 10000 or 60000}
        end
        table.sort(ranked,function(x,y)
            if x.finalist~=y.finalist then return x.finalist end
            if x.balancedScore~=y.balancedScore then return x.balancedScore>y.balancedScore end
            if x.measured.mean~=y.measured.mean then return x.measured.mean>y.measured.mean end
            return x.candidate<y.candidate
        end)
        -- Medidas no jogo tem ruido (lag, hits): finalistas a menos de 3% um do outro empatam, e vence o melhor na simulacao (menor indice).
        do
            local top=ranked[1]
            if top and top.finalist and top.balancedScore>0 then
                local pick=top
                for _,r in ipairs(ranked) do
                    if r.finalist and r.balancedScore>=top.balancedScore*0.97 and r.candidate<pick.candidate then pick=r end
                end
                if pick~=top then
                    for i,r in ipairs(ranked) do if r==pick then table.remove(ranked,i);break end end
                    table.insert(ranked,1,pick)
                end
            end
        end
        return conclude(ranked)
    end
    conclude=function(ranked)
        for i,rk in ipairs(ranked) do LOG('final',i,'candidata',rk.candidate,ORD(rk.order),rk.finalist and '(finalista)' or '','| pontuacao',math.floor(rk.balancedScore or 0),'| dano medio',math.floor(rk.measured and rk.measured.mean or 0),'| maior pausa ms',tostring(rk.continuity and rk.continuity.maxGapMs)) end
        out.ranking=ranked;out.winner=ranked[1]
        LOG('VENCEDOR:',ORD(ranked[1].order))
        out.continuity=out.continuity or {}
        out.continuity.winner=copy(out.winner.continuity)
        out.continuity.warning=(out.winner.continuity and out.winner.continuity.maxGapMs>CONTINUITY_BUDGET_MS) or false
        if out.continuity.warning then
            out.continuity.recommendation='A ordem vencedora teve pausas entre jutsus confirmados acima de 700ms. Considere adicionar mais jutsus; aviso nao impede aplicar.'
        end
        local sim;if type(a.core.simulate30s)=='function' then sim=a.core.simulate30s(model.spells,out.winner.order,model.options) else sim=a.core.simulate(model.spells,out.winner.order,30000,model.options) end
        if not sim or not sim.ok then return finish('blocked','simulation30_failed') end
        out.simulation30=sim;out.estimatedDamage30=sim.estimatedDamage30 or sim.totalDamage;out.estimatedDamage30Unit='damage / 30 s';out.measured={horizonMs=out.winner.horizonMs,unit='damage',statistics=copy(out.winner.measured)}
        out.uncertainty=(out.testPlan and out.testPlan.strategy=='simulation_only' and 'Resultado por simulacao com a regra do combo nativo (primeiro jutsu pronto); a nota usa exhaust/latencia maiores para ser robusta. Use o Teste automatico para validar no jogo. ' or 'adaptive screening and finalist ranking balance observed damage with confirmed-cast gaps; 700ms is a heuristic, not a guarantee. ')..(continuous and 'Five per-cast damage windows sum matching hit messages, but overlapping multi-hit tails or external damage cannot be causally assigned; orange intervals are operational upper bounds, not exact server cooldown/exhaust.' or 'Candidate attribution and configured timing are exploratory, not causal.')
        return finish('complete','completed')
    end
    -- Nota robusta: cada ordem e simulada com exhaust/latencia nominais e maiores (deterministico, sem sorteio).
    local SCEN={{w=0.5,scale=1.0,lat=0},{w=0.25,scale=1.15,lat=30},{w=0.25,scale=1.3,lat=60}}
    local function robustScore(res,count)
        local burst=out.mode=='Burst10'
        local damage=(burst and res.damage10 or res.damage60) or 0
        local horizon=burst and 10000 or 60000
        local longest=(burst and res.burst10MaxCastGapMs or res.maxCastGapMs) or horizon
        local excessive=(burst and res.burst10LongCastGapMs or res.longCastGapMs) or 0
        local penalty=(damage/horizon)*(0.55*excessive+1.80*math.max(0,longest-CONTINUITY_BUDGET_MS))
        local opening=burst and 0.04*(res.first3sDamage or 0) or 0
        return damage-penalty+opening-damage*0.0015*count,damage,longest
    end
    -- nota robusta de UMA ordem (3 cenarios de exhaust/latencia); devolve nil se a simulacao falhar
    local function evalRobust(order)
        local horizon=out.mode=='Burst10' and 15000 or 60000
        local total,damage0,gap0,worst,casts0=0,0,0,0,0
        for k,sc in ipairs(SCEN) do
            local opts=copy(model.options);opts.lockScale=sc.scale;opts.confirmationLatencyMs=(opts.confirmationLatencyMs or 0)+sc.lat
            local res=a.core.simulate(model.spells,order,horizon,opts)
            if not res or not res.ok then return nil end
            local s,d,g=robustScore(res,#order)
            total=total+sc.w*s;worst=math.max(worst,g)
            if k==1 then damage0=d;gap0=g;casts0=#res.casts end
        end
        return {order=copy(order),score=total,damage=damage0,gap=gap0,worstGap=worst,casts=casts0}
    end
    -- Analise dos jutsus que ficaram FORA do vencedor: para cada um, a melhor posicao possivel dentro do combo e quanto
    -- de dano/nota ele daria. Mostra por que foi deixado de fora e alimenta o Teste automatico (que mede no jogo).
    local marginal=nil
    local function startMarginal(ranked)
        local winner=ranked[1]
        local inWinner={};for _,id in ipairs(winner.order) do inWinner[id]=true end
        local list={}
        for _,s in ipairs(model.spells) do
            if not inWinner[s.id] then
                for pos=1,#winner.order+1 do
                    local order=copy(winner.order);table.insert(order,pos,s.id)
                    list[#list+1]={spell=s,order=order,pos=pos}
                end
            end
        end
        if #list==0 then out.excluded={};return conclude(ranked) end
        marginal={ranked=ranked,list=list,i=1,best={}}
    end
    local function stepMarginal()
        local item=marginal.list[marginal.i]
        if item then
            local ev=evalRobust(item.order)
            if not ev then marginal=nil;out.excluded={};return finish('blocked','simulation_failed') end
            local cur=marginal.best[item.spell.id]
            if not cur or ev.score>cur.score then ev.pos=item.pos;marginal.best[item.spell.id]=ev end
            marginal.i=marginal.i+1
            return
        end
        local ranked=marginal.ranked;local winner=ranked[1]
        local baseScore,baseDamage,baseGap=winner.balancedScore or 0,(winner.measured and winner.measured.mean) or 0,winner.predictedGapMs or 0
        local excluded,bestOverall={},nil
        for _,s in ipairs(model.spells) do
            local ev=marginal.best[s.id]
            if ev then
                local gain=baseDamage>0 and (ev.damage-baseDamage)/baseDamage*100 or 0
                local scoreDelta=baseScore~=0 and (ev.score-baseScore)/math.abs(baseScore)*100 or 0
                local reason
                if gain<0.5 then
                    reason='nao acrescenta dano na simulacao: o exhaust e a recarga dele tomam o lugar de outro jutsu'
                elseif ev.score<=baseScore then
                    if ev.gap>CONTINUITY_BUDGET_MS and ev.gap>baseGap then
                        reason=string.format('o dano sobe %.1f%%, mas a maior pausa entre jutsus passa de %d para %d ms e a nota cai',gain,math.floor(baseGap),math.floor(ev.gap))
                    else
                        reason=string.format('o dano sobe %.1f%%, mas a nota cai (custo por jutsu na lista)',gain)
                    end
                else
                    reason=string.format('o dano sobe %.1f%% e a nota tambem: esta ordem passa a ser a melhor',gain)
                end
                excluded[#excluded+1]={name=tostring(s.spellCast),id=s.id,gainPct=gain,scoreDeltaPct=scoreDelta,gapBeforeMs=baseGap,gapAfterMs=ev.gap,position=ev.pos,order=copy(ev.order),reason=reason}
                if ev.score>baseScore and (not bestOverall or ev.score>bestOverall.score) then bestOverall=ev end
            end
        end
        table.sort(excluded,function(x,y) if x.gainPct~=y.gainPct then return x.gainPct>y.gainPct end return x.name<y.name end)
        out.excluded=excluded
        for _,e in ipairs(excluded) do LOG('fora do combo:',e.name,'| ganho de dano %',string.format('%.1f',e.gainPct),'| melhor posicao',e.position,'|',e.reason) end
        -- uma ordem com o jutsu "de fora" que a busca nao tinha no pool e melhor que o vencedor: ela vira o vencedor
        if bestOverall then
            table.insert(ranked,1,{candidate=0,order=copy(bestOverall.order),measured={mean=bestOverall.damage,count=1,unit='damage',simulated=true},balancedScore=bestOverall.score,
                continuity={maxGapMs=bestOverall.gap,meanMaxGapMs=bestOverall.gap,longGapMs=0,confirmedCasts=bestOverall.casts,thresholdMs=CONTINUITY_BUDGET_MS,worstScenarioGapMs=bestOverall.worstGap,source='simulation_first_ready_policy'},
                finalist=true,horizonMs=out.mode=='Burst10' and 10000 or 60000,predictedGapMs=bestOverall.gap})
            for i,rk in ipairs(ranked) do rk.candidate=i end
            LOG('vencedor trocado: uma ordem com jutsu antes de fora tem nota maior',ORD(bestOverall.order))
        end
        marginal=nil
        return conclude(ranked)
    end
    local function stepRobust()
        local item=robust.list[robust.i]
        if item then
            local ev=evalRobust(item.order)
            if not ev then return finish('blocked','simulation_failed') end
            robust.items[#robust.items+1]=ev
            robust.i=robust.i+1
            return
        end
        local cast={};for _,s in ipairs(model.spells) do cast[s.id]=tostring(s.spellCast) end
        local function key(order) local k={};for i,id in ipairs(order) do k[i]=cast[id] or tostring(id) end return table.concat(k,'|') end
        table.sort(robust.items,function(x,y)
            if math.abs(x.score-y.score)>0.000001 then return x.score>y.score end
            if #x.order~=#y.order then return #x.order<#y.order end
            return key(x.order)<key(y.order)
        end)
        local ranked={}
        for i,it in ipairs(robust.items) do
            if i<=10 then
                ranked[i]={candidate=i,order=copy(it.order),measured={mean=it.damage,count=1,unit='damage',simulated=true},balancedScore=it.score,
                    continuity={maxGapMs=it.gap,meanMaxGapMs=it.gap,longGapMs=0,confirmedCasts=it.casts,thresholdMs=CONTINUITY_BUDGET_MS,worstScenarioGapMs=it.worstGap,source='simulation_first_ready_policy'},
                    finalist=(i==1),horizonMs=out.mode=='Burst10' and 10000 or 60000,predictedGapMs=it.gap}
            end
        end
        robust=nil
        if #ranked==0 then return finish('blocked','no_candidates') end
        for i,rk in ipairs(ranked) do if i<=5 then LOG('simulado',i,ORD(rk.order),'| nota robusta',math.floor(rk.balancedScore),'| dano',math.floor(rk.measured.mean),'| maior pausa prevista ms',rk.predictedGapMs) end end
        return startMarginal(ranked)
    end
    local function tick()
        if restoring then if type(a.restoreTick)~='function' then restored(false) else restored(call('restoreTick')) end;return end
        if not r.armed then return nil,'not_running' end
        local n=clock();if not n then return end
        if n-started>=cfg.timeoutMs then return finish('blocked','session_timeout') end
        if r.state=='preparing' then
            local t,why=guards(false);if not t then return finish('blocked',why) end
            local v;if out.prepareStarted then if type(a.prepareTick)~='function' then return finish('blocked','prepare_poll_missing') end;v=call('prepareTick') else out.prepareStarted=true;v=call('prepare',target,scope) end
            if type(v)=='table' and v.pending then return end
            if v~=true then return finish('blocked','equipment_blocked_empty_hands_manually') end
            local t,why=guards(true);if not t then return finish('blocked',why) end
            r.state='sampling';drainSince=n;lastDrainHit=n;nextAt=n+(windowMode and cfg.warmupDrainMs or cfg.marginMs);return
        end
        local t,why=guards(true);if not t then return finish('blocked',why) end;n=clock();if not n then return end
        if continuous and (r.state=='sampling' or r.state=='pairs') then
            if n<nextAt then return end
            local command,why=calibration:tick(n)
            local cs=calibration:status()
            if cs.phase=='blocked' then return finish('blocked',cs.error or why) end
            if type(command)=='table' then
                local ok=call('cast',command.spellCast,target,command.sequence)
                if ok~=true then return finish('blocked','cast_failed') end
            end
            -- Incremental cache: write only when a complete new jutsu has been
            -- measured, not on every 20-ms tick. This preserves earlier measurements
            -- when a later new skill, or its exhaust pairs, fails or is interrupted.
            local completed=cs.completedSpells or 0
            if completed>(cacheCommittedSpells or 0) and type(a.cacheCommit)=='function' then
                local ok,saved,why=pcall(a.cacheCommit,calibration:cacheSnapshot(),catalog,o.pairRepetitions or 2)
                out.cache=out.cache or {};out.cache.samplesSaved=ok and saved==true
                if out.cache.samplesSaved then
                    cacheCommittedSpells=completed
                    cacheSavedSamples=true
                else out.cache.warning=tostring(why or saved or 'cache_write_failed') end
            end
            if cs.phase=='pairs' then r.state='pairs' end
            if cs.phase=='complete' then
                if not cacheSavedPairs and type(a.cacheCommit)=='function' then
                    cacheSavedPairs=true
                    local ok,saved,why=pcall(a.cacheCommit,calibration:cacheSnapshot(),catalog,o.pairRepetitions or 2)
                    out.cache=out.cache or {};out.cache.pairsSaved=ok and saved==true
                    if not out.cache.pairsSaved then out.cache.warning=tostring(why or saved or 'cache_write_failed') end
                end
                out.calibration=calibration:result()
                for _,s in ipairs(catalog) do
                    local m=out.calibration.spells[s.id];local bucket=out.samples[s.id]
                    bucket.attemptCount=m.requests;bucket.confirmations=copy(m.confirmations);bucket.cooldown=copy(m.cooldown)
                    for i,h in ipairs(m.damageHits) do bucket.valid[#bucket.valid+1]={id=s.id,outcome='valid_candidate',damage=h.amount,damageAtMs=h.atMs,confirmedAtMs=m.confirmations[i],sentAtMs=m.confirmations[i],association={status='candidate',validated=false,policy=(s.multiHit and 'isolated_multihit_window_candidate' or 'single_hit_sample_candidate'),hitCount=h.hitCount or 1}} end
                end
                return buildModel()
            end
            return
        end
        if r.state=='sampling' then
            if pending then
                if not pending.confirmedAtMs and n>=pending.sentAtMs+cfg.confirmationMs then return finish('blocked','confirmation_timeout_no_blind_retry') end
                if windowMode then
                    local quietFrom=pending.lastHitAtMs or pending.confirmedAtMs or pending.sentAtMs
                    if n<pending.deadlineMs and (n<pending.sentAtMs+cfg.sampleWindowMs or n<quietFrom+cfg.quietSettleMs) then return end
                elseif n<pending.deadlineMs then return end
                local p=pending;pending=nil;local s=catalog[index];local bucket=out.samples[s.id]
                if windowMode then
                    p.closedAtMs=math.min(n,p.deadlineMs);p.windowComplete=p.closedAtMs>=(p.lastHitAtMs or p.sentAtMs)+cfg.quietSettleMs
                    if p.confirmedAtMs and #p.hits>0 and not p.invalid and p.windowComplete then
                        local sum=0;for _,h in ipairs(p.hits) do sum=sum+h.amount end
                        p.outcome='valid_candidate';p.damage=sum;p.damageAtMs=p.hits[1].atMs
                        p.association={spellId=p.id,damage=sum,hitCount=#p.hits,hits=copy(p.hits),status='candidate',validated=false,ambiguous=false,policy=o.associationPolicy}
                        bucket.valid[#bucket.valid+1]=copy(p)
                    else p.outcome='invalid';p.reason=p.invalid or (not p.windowComplete and 'damage_window_unsettled' or 'missing_window_damage') end
                    if not p.windowComplete then return finish('blocked','damage_window_unsettled') end
                else
                    -- Closed-window evidence, never last-jutsu proximity; arrival order is irrelevant.
                    local evidence=a.evidence.analyze({schema='combo-lab-raw-v2',scope=scope,startedClockMs=started,events=p.events},catalog,{targetText=scope.targetText,maxEvents=cfg.maxEvents})
                    p.evidence=evidence;local association
                    if evidence.ok then for _,v in ipairs(evidence.associations) do
                        if v.spellId==p.id and v.elapsedMs==p.confirmedAtMs-started and not v.ambiguous then
                            if association then p.invalid='multiple_associations' end;association=v
                        end
                    end end
                    if p.confirmedAtMs and association and not p.invalid then
                        p.outcome='valid_candidate';p.association=copy(association);p.damage=association.damage;p.damageAtMs=started+association.elapsedMs;bucket.valid[#bucket.valid+1]=copy(p)
                    else p.outcome='invalid';p.reason=p.invalid or 'missing_or_ambiguous_same_timestamp_damage' end
                end
                nextAt=math.max(p.closedAtMs or p.deadlineMs,p.confirmedAtMs+s.cooldown.valueMs)+cfg.marginMs
                if #bucket.valid==5 then index=index+1;if index>#catalog then return buildModel() end;if windowMode then drainSince=n;lastDrainHit=n;nextAt=math.max(nextAt,n+cfg.warmupDrainMs) end end
                return
            end
            if n<nextAt then return end
            if windowMode and drainSince then
                if n-lastDrainHit<cfg.quietSettleMs then if n-drainSince>=cfg.maxWindowMs then return finish('blocked','warmup_drain_timeout') end;return end
                drainSince=nil
            end
            if not resetReady(n) then return end
            local s=catalog[index];local bucket=out.samples[s.id]
            if bucket.attemptCount>=cfg.maxAttemptsPerSpell then return finish('blocked','sample_attempt_budget') end
            bucket.attemptCount=bucket.attemptCount+1
            local p={id=s.id,sequence=#out.attempts+1,sentAtMs=n,deadlineMs=n+(windowMode and cfg.maxWindowMs or cfg.sampleWindowMs),hits={},events={},outcome='pending'};out.attempts[#out.attempts+1]=p;pending=p
            local ok=call('cast',s.spellCast,target,p.sequence);p.dispatchAccepted=ok==true;if ok~=true then return finish('blocked','cast_failed') end
        elseif r.state=='optimizing' then
            if robust then return stepRobust() end
            if marginal then return stepMarginal() end
            local sliceClock=type(a.budgetClock)=='function' and 'budgetClock' or 'clock'
            local sliceStart=call(sliceClock)
            if not num(sliceStart) then return finish('blocked','budget_clock') end
            local used=0
            for _=1,math.ceil(cfg.searchBudget/50) do
                local batch=math.min(50,cfg.searchBudget-used);job:step(batch);used=used+batch
                if job.done or job.errors then break end
                local current=call(sliceClock);if not num(current) or current<sliceStart then return finish('blocked','budget_clock') end
                if current-sliceStart>=cfg.searchSliceMs then break end
            end
            if job.errors then out.lastError={phase=r.state,details=copy(job.errors)};return finish('blocked','simulation_failed') end
            if not job.done and n-searchStarted>=cfg.searchDeadlineMs then
                job:cancel();job.searchComplete=false;out.searchDeadlineReached=true
                out.search={complete=false,truncated=true,workUnits=job.workUnits,evaluated=job.evaluated,candidateLimit=job.candidateLimit,elapsedMs=n-searchStarted,reason='search_deadline_partial'}
                if #job.top<cfg.topN then return finish('blocked','search_deadline_insufficient_candidates') end
            end
            if job.done then out.search={complete=job.searchComplete,truncated=job.truncated,workUnits=job.workUnits,evaluated=job.evaluated,candidateLimit=job.candidateLimit,elapsedMs=n-searchStarted,reason=out.searchDeadlineReached and 'search_deadline_partial' or (job.truncated and 'candidate_limit' or 'complete')};out.candidates=selectedCandidates(job.top,cfg.topN)
                do
                    LOG('busca: avaliados',tostring(job.evaluated),'de',tostring(job.candidateLimit),'| completa',tostring(job.searchComplete),'| truncada',tostring(job.truncated),'| motivo',tostring(out.search and out.search.reason),'| tempo ms',tostring(out.search and out.search.elapsedMs),'| descartados',tostring(job.discardCount),'| podados (jutsu parado)',tostring(job.prunedCount or 0),'| recomecos',tostring(job.restarts or 0),'| repetidos ignorados',tostring(job.visitedHits or 0),'| parou por',tostring(job.stopReason or 'convergiu'))
                    for i,c in ipairs(job.top) do if i<=10 then LOG('  top',i,ORD(c.order),'| pontuacao',math.floor(c.continuityScore or 0),'| dano60',math.floor(c.damage60 or 0),'| dano10',math.floor(c.damage10 or 0),'| maior pausa ms',tostring(c.maxCastGapMs),'| pausa 10s',tostring(c.burst10MaxCastGapMs)) end end
            end
            local full=job.bestFullCoverage or job.bestCoverage
            out.continuity={thresholdMs=CONTINUITY_BUDGET_MS,simulatedBestGapMs=full and full.maxCastGapMs or nil,
                fullSetSearched=job.searchComplete==true and job.bestFullCoverage~=nil,
                searchComplete=job.searchComplete==true,
                warning=full and full.maxCastGapMs>CONTINUITY_BUDGET_MS or false}
            if out.continuity.warning then
                out.continuity.recommendation=job.searchComplete and
                    'Mesmo na melhor ordem simulada com todos os jutsus, ha intervalos acima de 700ms. Recomenda-se adicionar mais jutsus (aviso, nao bloqueio).' or
                    'As ordens simuladas ate agora apresentam intervalos acima de 700ms; uma busca parcial nao prova que sao inevitaveis. Considere adicionar jutsus.'
            end
            if #job.top==0 then return finish('blocked','no_candidates') end
            -- Sem teste no jogo: as melhores ordens da simulacao passam por uma nota robusta (exhaust/latencia maiores) e a melhor vence.
            robust={list={},i=1,items={}}
            do
                -- Pool diverso: ate 3 ordens de cada CONJUNTO de jutsus (os 40 melhores conjuntos). Antes o pool enchia com permutacoes do mesmo conjunto
                -- e conjuntos melhores no cenario robusto (ex.: com outro jutsu complementar) nem chegavam a ser avaliados.
                local castOf={};for _,s in ipairs(model.spells) do castOf[s.id]=tostring(s.spellCast) end
                local function setKey(order) local k={};for i,id in ipairs(order) do k[i]=castOf[id] or tostring(id) end table.sort(k);return table.concat(k,'|') end
                local perSet,sets,seen={}, {}, {}
                for _,c in ipairs(job.top) do
                    local sk=setKey(c.order)
                    local g=perSet[sk]
                    if not g then g={};perSet[sk]=g;sets[#sets+1]=sk end
                    local ok=ORD(c.order)
                    if #g<3 and not seen[ok] then g[#g+1]=c;seen[ok]=true end
                end
                for i,sk in ipairs(sets) do
                    if i<=40 then for _,c in ipairs(perSet[sk]) do robust.list[#robust.list+1]=c end end
                end
                LOG('pool robusto:',#robust.list,'ordens de',math.min(40,#sets),'conjuntos de jutsus (de',#sets,'conjuntos no top)')
            end
            out.testPlan={strategy='simulation_only',plannedTotal=0,completed=0,screeningCount=0,finalistCount=0}
            end
        elseif r.state=='rotations' then
            runner:tick();if not runner:status().armed then local record=runner:result();record.automaticCandidate=candidate;record.automaticRepetition=repetition;record.automaticStage=rotationStage;record.restore={ok=false,deferredToParent=true};record.persistence={ok=false,retainedInParent=true};out.rotationRecords[#out.rotationRecords+1]=record;runner=nil
                if record.state~='complete' or not record.runs[1] or not record.runs[1].complete then
                    out.lastError={phase='rotations',reason=record.reason,candidate=candidate,repetition=repetition,lastCast=copy(record.casts and record.casts[#record.casts])}
                    return finish('blocked','rotation_incomplete:'..tostring(record.reason or 'unknown'))
                end
                out.testPlan.completed=out.testPlan.completed+1
                plannedIndex=plannedIndex+1
                if plannedIndex>#rotationPlan then
                    if rotationStage=='screening' then
                        local ok,why=buildFinalPlan();if not ok then return finish('blocked',why) end
                    else return choose() end
                end
                newRunner()
            end
        end
    end
    function r:tick() if busy then return nil,'reentrant_tick' end;busy=true;local ok,x,y=pcall(tick);busy=false;if not ok then out.lastError={phase=self.state,detail=tostring(x)};finish('blocked','internal_tick_error') end;progress(false);if not ok then return nil,'internal_tick_error' end;return x,y end
    function r:event(e)
        if not self.armed then return nil,'not_running' end
        if self.state=='rotations' then return runner:event(e) end
        local received=clock();if not received then return end
        local t,why=guards(self.state~='preparing');if not t then return finish('blocked',why) end
        if not clock() then return end
        if type(e)~='table' or not str(e.text) or (e.kind~='text' and e.kind~='talk') then return nil,'ignored_event' end
        if #out.raw.events>=cfg.maxEvents then return finish('blocked','event_budget') end
        local raw={kind=e.kind,mode=e.mode,author=e.author,text=e.text,elapsedMs=received-started};out.raw.events[#out.raw.events+1]=raw
        local own=e.kind=='talk' and tostring(e.mode)=='44' and e.author==scope.character
        if aliasFilter and not continuous and e.kind=='talk' and tostring(e.mode)=='44' then
            local id=aliases[norm(e.text)]
            if not own then return false,'foreign_alias' end
            if not id then
                raw.ignoredReason='own_alias_outside_catalog';out.ignoredOwnAliases=out.ignoredOwnAliases+1
                out.diagnostics[#out.diagnostics+1]={reason=raw.ignoredReason,text=e.text,elapsedMs=raw.elapsedMs,eventIndex=#out.raw.events}
                return false,raw.ignoredReason
            end
            if pending and id~=pending.id then
                out.diagnostics[#out.diagnostics+1]={reason='concurrent_catalog_spell',spellId=id,expectedId=pending.id,text=e.text,elapsedMs=raw.elapsedMs}
                return finish('blocked','concurrent_catalog_spell')
            end
        end
        if continuous and (self.state=='sampling' or self.state=='pairs') then
            local damage=a.evidence.parseDamage(e)
            local success,reason=calibration:event(e,received,damage,scope.targetText,scope.character)
            local cs=calibration:status()
            if cs.phase=='blocked' then return finish('blocked',cs.error or reason) end
            if success==false and type(reason)=='string' and reason:match('^ignored_.*spell') then
                raw.ignoredReason=reason
                out.ignoredOwnAliases=out.ignoredOwnAliases+1
                if #out.diagnostics<128 then
                    local expected
                    if r.state=='sampling' and catalog[cs.index] then expected=catalog[cs.index].id end
                    out.diagnostics[#out.diagnostics+1]={reason=reason,phase=r.state,expectedId=expected,text=e.text,elapsedMs=raw.elapsedMs,eventIndex=#out.raw.events}
                end
            end
            return success,reason
        end
        if pending and received<pending.deadlineMs then pending.events[#pending.events+1]=copy(raw) end
        if own and windowMode then
            local id=aliases[norm(e.text)]
            -- External buffs/other macros are not cast confirmations. Preserve RAW
            -- evidence without treating unrelated orange speech as a failed rotation.
            if not id or (pending and id~=pending.id) then
                raw.ignoredReason=not id and 'ignored_external_own_spell' or 'ignored_other_catalog_spell'
                out.ignoredOwnAliases=out.ignoredOwnAliases+1
                if #out.diagnostics<128 then out.diagnostics[#out.diagnostics+1]={reason=raw.ignoredReason,phase=r.state,expectedId=pending and pending.id,spellId=id,text=e.text,elapsedMs=raw.elapsedMs,eventIndex=#out.raw.events} end
                return false,raw.ignoredReason
            end
            if not pending or received>=pending.deadlineMs then return finish('blocked','late_or_unsolicited_alias') end
            if pending.confirmedAtMs then
                out.diagnostics[#out.diagnostics+1]={reason='duplicate_own_alias',elapsedMs=raw.elapsedMs,sequence=pending.sequence};return false,'duplicate_own_alias'
            end
            pending.confirmedAtMs=received;pending.lateConfirmation=received>=pending.sentAtMs+cfg.confirmationMs;return true
        end
        if own then
            if not pending or received>=pending.deadlineMs or received>=pending.sentAtMs+cfg.confirmationMs then return finish('blocked','late_or_unsolicited_alias') end
            if aliases[norm(e.text)]~=pending.id or pending.confirmedAtMs then pending.invalid='ambiguous_or_concurrent_alias';return finish('blocked',pending.invalid) end
            pending.confirmedAtMs=received;return true
        end
        local damage=a.evidence.parseDamage(e)
        if windowMode and damage and damage.amount>100 and damage.target==scope.targetText and drainSince then lastDrainHit=received end
        if damage and (damage.amount>100 or (not windowMode and damage.amount==100)) and pending and received<pending.deadlineMs then
            if damage.target~=scope.targetText then pending.invalid='unexpected_damage_target' else pending.hits[#pending.hits+1]={amount=damage.amount,atMs=received,eventIndex=#out.raw.events};pending.lastHitAtMs=received end
        end
        return false,'raw_only'
    end
    function r:stop(reason) if self.state=='idle' then self.state='stopped';return true end;return finish('stopped',reason or 'user_stop') end
    function r:status() return {state=self.state,armed=self.armed,reason=self.reason,sampleIndex=index,pending=copy(pending),candidate=candidate,repetition=repetition,restore=copy(out.restore),persistence=copy(out.persistence),progress=copy(out.progress),progressLog=copy(out.progressLog),checkpoint=copy(out.checkpoint),lastError=copy(out.lastError),cache=copy(out.cache),continuity=copy(out.continuity)} end
    function r:result() if self.armed or restoring then return nil,'still_running' end;return copy(out) end
    return r
end
ComboLabAutomatic=A
return A
