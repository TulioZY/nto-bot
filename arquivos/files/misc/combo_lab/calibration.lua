-- Combo Lab: experimental, opt-in, event-driven calibration. No game IO or timers.
-- Orange confirmations bound observed intervals; damage lines are candidate evidence only.
local M={VERSION='2.1.0'}
local function finite(n) return type(n)=='number' and n==n and n>=0 and n<math.huge end
local function norm(s) return s:lower():gsub('^%s+',''):gsub('%s+$',''):gsub('%s+',' ') end
local function mean(v) local n=0;for _,x in ipairs(v) do n=n+x end;return #v>0 and n/#v or nil end
local function stats(v)
    local r={count=#v,mean=mean(v)}
    for _,x in ipairs(v) do r.min=math.min(r.min or x,x);r.max=math.max(r.max or x,x) end
    return r
end
-- Server logs can deliver damage before the orange confirmation at the same ms.
-- Keep this narrow: this does not certify which cast produced the damage.
local PRE_CONFIRM_DAMAGE_MS=80
local MAX_PRE_CONFIRM_HITS=40
local MAX_SAMPLE_HITS=300
local NORMAL_METHOD='single_hit_last_five_v1'
local MULTI_METHOD='isolated_multihit_long_tail_v2'
-- COOLDOWN is time until another cast is confirmed, NOT effect duration.
-- Multi-hit ONLY: first get five orange confirmations for cooldown, then
-- wait for residual effects to drain, then take five isolated damage samples.
-- 18s covers observed 10-15s effects even when some inter-hit gaps are long.
-- Silence is secondary evidence, never the sole end condition.
-- Unknown tails >35s fail closed instead of recording a truncated sample.
-- Multi-hit (2026-12): so contam hits >= MULTI_MIN_HIT (menores = burn/bleed/poison, ignorados). A observacao termina
-- quando passam MULTI_QUIET_MS sem hit >= MULTI_MIN_HIT, sem tempo minimo fixo. O limite maximo abaixo continua como protecao.
local MULTI_MIN_HIT=7000
local MULTI_QUIET_MS=2500
local MULTI_MIN_OBSERVATION_MS=0
-- confirmacao laranja que nao chega (sem chakra, exhaust, lag): tenta de novo antes de desistir
local CONFIRM_RETRIES=2
local CONFIRM_RETRY_PAUSE_MS=3000
local MULTI_MAX_OBSERVATION_MS=35000
local MULTI_MAX_FIRST_HIT_MS=20000
local MULTI_PROFILE_BIN_MS=1000
local function copy(v)
    if type(v)~='table' then return v end
    local r={};for k,x in pairs(v) do r[k]=copy(x) end;return r
end
function M.new(catalog,options)
    options=options or {}
    if type(catalog)~='table' or #catalog<1 or #catalog>12 then return nil,'calibration_catalog_limit_12' end
    local cfg={attemptIntervalMs=20,desiredConfirmations=5,quietMs=1000,minimumDrainMs=2000,damageTailMs=5000,attemptTimeoutMs=15000,pairRepetitions=2,maxCastRequests=12000}
    for k,default in pairs(cfg) do local v=options[k];if v==nil then v=default end
        if not finite(v) or v%1~=0 or v<1 then return nil,'invalid_'..k end;cfg[k]=v end
    if cfg.attemptIntervalMs<10 or cfg.attemptIntervalMs>1000 or cfg.desiredConfirmations~=5 or cfg.pairRepetitions>5 or cfg.attemptTimeoutMs>300000 or cfg.damageTailMs>30000 or cfg.maxCastRequests>50000 then return nil,'calibration_limits' end
    local spells,aliases,ids={},{},{}
    for i,s in ipairs(catalog) do
        if type(s)~='table' or type(s.id)~='string' or type(s.spellCast)~='string' or type(s.orangeSpell)~='string' or ids[s.id] or s.id=='' then return nil,'invalid_spell' end
        ids[s.id]=true;spells[i]=copy(s)
        local names={s.spellCast,s.orangeSpell};for _,v in ipairs(s.aliases or {}) do names[#names+1]=v end
        for _,v in ipairs(names) do if type(v)~='string' or norm(v)=='' or (aliases[norm(v)] and aliases[norm(v)]~=s.id) then return nil,'ambiguous_alias' end;aliases[norm(v)]=s.id end
    end
    for _,spell in ipairs(spells) do spell.multiHit=spell.multiHit==true end
    local cached=type(options.cached)=='table' and options.cached or {}
    local resultCache=type(cached.spells)=='table' and cached.spells or {}
    local pairCache=type(cached.pairs)=='table' and cached.pairs or {}
    local results,pairObservations,pairLocks={}, {}, {}
    local reusedSpells,reusedPairs=0,0
    for _,s in ipairs(spells) do
        local result=resultCache[s.id]
        if type(result)=='table' and result.spellCast==s.spellCast and type(result.damage)=='table' and type(result.damageHits)=='table' and #result.damageHits==5 and type(result.confirmations)=='table' and #result.confirmations==5 and type(result.cooldownIntervalsMs)=='table' and #result.cooldownIntervalsMs==4 and result.damageMethod==(s.multiHit and MULTI_METHOD or NORMAL_METHOD) and (result.multiHit==true)==s.multiHit and finite(result.cooldownMs) and result.cooldownMs>=10 then
            results[s.id]=copy(result);results[s.id].cached=true;reusedSpells=reusedSpells+1
        end
    end
    local pairs={}
    for i=1,#spells do for j=1,#spells do if i~=j then
        local from,to=spells[i].id,spells[j].id
        local key=from..'>'..to;local values=pairCache[key]
        if results[from] and results[to] and type(values)=='table' and #values==cfg.pairRepetitions then
            local accepted=true;for _,ms in ipairs(values) do if not finite(ms) or ms>cfg.attemptTimeoutMs then accepted=false end end
            if accepted then
                pairObservations[key]=copy(values)
                local max=0;for _,ms in ipairs(values) do max=math.max(max,ms) end
                pairLocks[from]=pairLocks[from] or {};pairLocks[from][to]=max;reusedPairs=reusedPairs+1
            end
        end
        if not pairObservations[key] then for rep=1,cfg.pairRepetitions do pairs[#pairs+1]={from=from,to=to,repetition=rep} end end
    end end end
    local c={phase='sampling',index=1,pairIndex=1,error=nil,casts=0,results=results,pairObservations=pairObservations,pairLocks=pairLocks,lastConfirmed={},ignoredOwnSpells=0,ignoredOwnByReason={},reusedSpells=reusedSpells,reusedPairs=reusedPairs,warnings={'orange_intervals_are_operational_upper_bounds_not_certified_cooldowns','five_cast_window_damage_sums_are_candidates_not_proven_attribution'}}
    local current={startedAt=nil,confirmed={},hits={},preConfirmHits={},attempts=0,firstSentAt=nil,lastSentAt=nil,lastHitAt=nil,lastConfirmationAt=nil,settleStartedAt=nil,mode='cooldown',shots={},shot=nil}
    local pairState=nil
    local nextAttemptAt=0
    local nextRequestId=0
    local function fail(reason) c.error=reason;c.phase='blocked';return nil,reason end
    -- Other own orange spells belong to independent macros; they never confirm a Lab cast.
    -- Do not stop the test or alter the measured timestamps for the expected spell.
    local function ignoreOwn(reason)
        c.ignoredOwnSpells=c.ignoredOwnSpells+1
        c.ignoredOwnByReason[reason]=(c.ignoredOwnByReason[reason] or 0)+1
        if c.ignoredOwnSpells==1 then
            c.warnings[#c.warnings+1]='concurrent_own_spells_ignored_but_may_affect_exhaust_and_damage'
        end
        return false,reason
    end
    local function skipCached()
        while c.index<=#spells and c.results[spells[c.index].id] do c.index=c.index+1 end
        if c.index>#spells then c.phase=#pairs>0 and 'pairs' or 'complete' end
    end
    skipCached()
    local function currentSpell() return spells[c.index] end
    local function byId(id) for _,s in ipairs(spells) do if s.id==id then return s end end end
    local function interval(id)
        local r=c.results[id]
        if r then return r.cooldownMs end
        local s=byId(id);return s.cooldown and s.cooldown.valueMs or 1000
    end
    local function finishSample(now)
        local spell=currentSpell()
        local intervals={}
        for i=2,#current.confirmed do intervals[#intervals+1]=current.confirmed[i]-current.confirmed[i-1] end
        if #intervals~=4 then return fail('insufficient_cooldown_confirmations:'..spell.id) end
        local observed=stats(intervals)
        local estimated=math.max(cfg.attemptIntervalMs,observed.min)
        local perCast,counts,totals={}, {}, {}
        if spell.multiHit then
            if #current.shots~=5 then return fail('insufficient_isolated_multihit_casts:'..spell.id) end
            for i,shot in ipairs(current.shots) do
                local total=0
                for _,hit in ipairs(shot.hits) do total=total+hit.amount end
                if total<=100 or #shot.hits<1 then return fail('multihit_without_eligible_damage:'..spell.id..':'..i) end
                perCast[i]={amount=total,atMs=shot.hits[1].atMs,hitCount=#shot.hits,hits=copy(shot.hits),confirmedAtMs=shot.confirmedAt,
                    basicHits=shot.basicHits or 0,quietMs=shot.quietMs or 0}
                counts[i]=#shot.hits;totals[i]=total
            end
            c.warnings[#c.warnings+1]='multihit_long_tail_isolated_observation_not_causal:'..spell.id
        else
            -- Keep the earlier reliable behavior for ALL ordinary spells:
            -- one high-damage message per sample, last five, NOT multi-hit grouping.
            if #current.hits<5 then return fail('insufficient_damage_last_five:'..spell.id) end
            for i=#current.hits-4,#current.hits do
                local hit=copy(current.hits[i]);perCast[#perCast+1]={amount=hit.amount,atMs=hit.atMs,hitCount=1,hits={hit}}
                counts[#counts+1]=1;totals[#totals+1]=hit.amount
            end
        end
        local effectDamageSchedule,effectLastHitMs,effectWindowMs
        if spell.multiHit then
            -- 1-second mean damage bins relative to the independent orange confirmation.
            -- Sum across five isolated casts. Allows Burst10 to credit only damage that
            -- actually falls within ten seconds, not all 15s of damage at cast time.
            local bins={}
            effectLastHitMs=0;effectWindowMs=0
            for _,shot in ipairs(current.shots) do
                effectWindowMs=math.max(effectWindowMs,shot.closedAtMs-shot.confirmedAt)
                for _,hit in ipairs(shot.hits) do
                    local offset=math.max(0,hit.atMs-shot.confirmedAt)
                    effectLastHitMs=math.max(effectLastHitMs,offset)
                    local bin=math.floor(offset/MULTI_PROFILE_BIN_MS)
                    bins[bin]=(bins[bin] or 0)+hit.amount/5
                end
            end
            effectDamageSchedule={}
            for bin=0,math.floor(MULTI_MAX_OBSERVATION_MS/MULTI_PROFILE_BIN_MS) do
                if bins[bin] and bins[bin]>0 then
                    effectDamageSchedule[#effectDamageSchedule+1]={offsetMs=bin*MULTI_PROFILE_BIN_MS,damage=bins[bin]}
                end
            end
        end
        c.results[spell.id]={id=spell.id,spellCast=spell.spellCast,orangeSpell=spell.orangeSpell,multiHit=spell.multiHit,
            confirmations=copy(current.confirmed),cooldownIntervalsMs=intervals,cooldown=observed,
            cooldownMs=estimated,cooldownKind='observed_operational_upper_bound',
            damageMethod=spell.multiHit and MULTI_METHOD or NORMAL_METHOD,damageHits=perCast,damage=stats(totals),
            effectDamageSchedule=effectDamageSchedule,effectLastHitMs=effectLastHitMs,
            effectObservationMs=effectWindowMs, -- measured observation is distinct from cooldownMs
            multiHitObserved=spell.multiHit,hitCounts=counts,allHits=spell.multiHit and (function() local n=0;for _,x in ipairs(counts) do n=n+x end;return n end)() or #current.hits,
            requests=current.attempts,closedAtMs=now}
        if not spell.multiHit and #current.hits~=5 then c.warnings[#c.warnings+1]='hit_count_differs_from_confirmations:'..spell.id end
        c.index=c.index+1
        current={startedAt=nil,confirmed={},hits={},preConfirmHits={},attempts=0,firstSentAt=nil,lastSentAt=nil,lastHitAt=nil,lastConfirmationAt=nil,settleStartedAt=nil,mode='cooldown',shots={},shot=nil}
        nextAttemptAt=now+cfg.quietMs
        skipCached()
        return true
    end
    local function closeIsolatedShot(now)
        local shot=current.shot
        if not shot or not shot.confirmedAt or #shot.hits==0 then return fail('multihit_empty_shot:'..currentSpell().id) end
        shot.quietMs=now-(shot.lastHitAt or shot.confirmedAt)
        shot.closedAtMs=now
        current.shots[#current.shots+1]=shot
        current.shot=nil
        -- Both personal cooldown and the observation drain must be over before
        -- the next cast; this avoids overlaps as much as the client permits.
        local intervals={};for i=2,#current.confirmed do intervals[#intervals+1]=current.confirmed[i]-current.confirmed[i-1] end
        local measured=mean(intervals) or 1000
        nextAttemptAt=math.max(now+cfg.quietMs,shot.confirmedAt+measured+cfg.quietMs)
        if #current.shots>=5 then return finishSample(now) end
        return true
    end
    local function nextPair(now)
        local p=pairs[c.pairIndex]
        if not p then c.phase='complete';return end
        if not pairState then pairState={phase='wait',startedAt=now,attempts=0} end
        if pairState.phase=='wait' then
            local a=(c.lastConfirmed[p.from] or 0)+interval(p.from)
            local b=(c.lastConfirmed[p.to] or 0)+interval(p.to)
            if now>=math.max(a,b,nextAttemptAt) then pairState={phase='first',startedAt=now,attempts=0,lastSentAt=nil};nextAttemptAt=now end
        end
    end
    function c:tick(now)
        if not finite(now) or now%1~=0 then return fail('invalid_clock') end
        self.lastTickAt=now
        if self.phase=='complete' or self.phase=='blocked' then return nil end
        if self.casts>=cfg.maxCastRequests then return fail('calibration_cast_budget') end
        if self.phase=='sampling' then
            local s=currentSpell();if not s then return fail('missing_sample_spell') end
            if not current.startedAt then current.startedAt=now;nextAttemptAt=now end
            if s.multiHit and current.mode=='isolated' then
                local shot=current.shot
                if shot and shot.confirmedAt then
                    local elapsed=now-shot.confirmedAt
                    local silent=now-(shot.lastHitAt or shot.confirmedAt)
                    if #shot.hits>0 and elapsed>=MULTI_MIN_OBSERVATION_MS and silent>=MULTI_QUIET_MS then return closeIsolatedShot(now) end
                    if elapsed>=MULTI_MAX_OBSERVATION_MS then
                        -- Do not cache a tail which may still be damaging: it can be longer
                        -- than its individual cooldown, and we cannot distinguish sources.
                        return fail('multihit_tail_unresolved_after_35s:'..s.id)
                    end
                    if #shot.hits==0 and elapsed>=MULTI_MAX_FIRST_HIT_MS then return fail('multihit_first_hit_timeout:'..s.id) end
                    return nil
                end
                if shot and not shot.confirmedAt and now-shot.firstSentAt>=cfg.attemptTimeoutMs then return fail('multihit_confirmation_timeout:'..s.id) end
                if now<nextAttemptAt then return nil end
                if not shot then
                    current.shot={firstSentAt=now,lastSentAt=nil,confirmedAt=nil,hits={},preHits={},basicHits=0,lastHitAt=nil}
                    shot=current.shot
                end
                self.casts=self.casts+1;nextRequestId=nextRequestId+1;current.attempts=current.attempts+1
                shot.lastSentAt=now;nextAttemptAt=now+cfg.attemptIntervalMs
                return {id=s.id,spellCast=s.spellCast,sequence=nextRequestId,phase='isolated_multi_damage',atMs=now}
            end
            if #current.confirmed>=cfg.desiredConfirmations then
                local last=current.lastConfirmationAt
                if s.multiHit then
                    -- First five orange timestamps measure cooldown only. The separate
                    -- five damage samples start after late tails have drained.
                    -- Residual damage from the FIVE cooldown casts may still be active
                    -- after the cooldown itself ended. Do NOT start isolated samples early.
                    local elapsed=now-last
                    local silent=now-math.max(last,current.lastHitAt or last)
                    -- o cooldown pessoal tambem precisa ter passado: o primeiro tiro isolado confirma logo ao ser enviado
                    local cdIntervals={};for i=2,#current.confirmed do cdIntervals[#cdIntervals+1]=current.confirmed[i]-current.confirmed[i-1] end
                    local personalCd=mean(cdIntervals) or 0
                    if elapsed>=MULTI_MIN_OBSERVATION_MS and elapsed>=personalCd and silent>=MULTI_QUIET_MS then
                        current.mode='isolated';nextAttemptAt=now+cfg.quietMs
                        return nil
                    end
                    if elapsed>=MULTI_MAX_OBSERVATION_MS and silent<MULTI_QUIET_MS then
                        return fail('multihit_prior_effect_tail_unresolved:'..s.id)
                    end
                    return nil
                end
                if now-last>=cfg.minimumDrainMs and #current.hits>=5 and now-(current.lastHitAt or last)>=cfg.quietMs then return finishSample(now) end
                if now-last>=cfg.damageTailMs then return finishSample(now) end
                return nil
            end
            do
                local base=math.max(current.lastConfirmationAt or current.startedAt,current.retryAt or 0)
                if now-base>math.max(cfg.attemptTimeoutMs,2*((s.cooldown and s.cooldown.valueMs) or 0)+1000) then
                    if (current.timeoutRetries or 0)<CONFIRM_RETRIES then
                        current.timeoutRetries=(current.timeoutRetries or 0)+1
                        current.retryAt=now;nextAttemptAt=now+CONFIRM_RETRY_PAUSE_MS
                        c.warnings[#c.warnings+1]='cooldown_confirmation_retry:'..s.id..':'..current.timeoutRetries
                        return nil
                    end
                    return fail('cooldown_confirmation_timeout:'..s.id..(c.lastProblem and (' ['..c.lastProblem..']') or ''))
                end
            end
            if now<nextAttemptAt then return nil end
            self.casts=self.casts+1;nextRequestId=nextRequestId+1;current.attempts=current.attempts+1
            current.firstSentAt=current.firstSentAt or now;current.lastSentAt=now;nextAttemptAt=now+cfg.attemptIntervalMs
            return {id=s.id,spellCast=s.spellCast,sequence=nextRequestId,phase='sampling',atMs=now}
        end
        if self.phase=='pairs' then
            nextPair(now);if self.phase~='pairs' then return end
            local p=pairs[self.pairIndex]
            if pairState.phase=='wait' then return nil end
            if now-(pairState.confirmedFirstAt or pairState.startedAt)>cfg.attemptTimeoutMs then return fail('pair_confirmation_timeout:'..p.from..'>'..p.to) end
            if now<nextAttemptAt then return nil end
            local id=pairState.phase=='first' and p.from or p.to;local s=byId(id)
            self.casts=self.casts+1;nextRequestId=nextRequestId+1;pairState.attempts=pairState.attempts+1;pairState.lastSentAt=now;nextAttemptAt=now+cfg.attemptIntervalMs
            return {id=id,spellCast=s.spellCast,sequence=nextRequestId,phase='pairs',pair=copy(p),atMs=now}
        end
    end
    function c:event(e,now,damage,target,character)
        if self.phase=='complete' or self.phase=='blocked' then return false end
        if not finite(now) then return fail('invalid_clock') end
        if e.kind=='text' and type(e.text)=='string' then
            local low=e.text:lower()
            if low:find('exhaust',1,true) or low:find('enough chakra',1,true) or low:find('not enough',1,true) or low:find('cannot',1,true) then
                c.lastProblem=e.text:sub(1,60)
            end
        end
        if e.kind=='text' and damage and damage.target==target then
            if self.phase=='sampling' and current.mode=='isolated' then
                local shot=current.shot
                if shot and now>=shot.firstSentAt then
                    if damage.amount>=MULTI_MIN_HIT then
                        if shot.confirmedAt then
                            if #shot.hits>=MAX_SAMPLE_HITS then return fail('multihit_damage_event_limit:'..currentSpell().id) end
                            shot.hits[#shot.hits+1]={amount=damage.amount,atMs=now};shot.lastHitAt=now
                        else
                            local b=shot.preHits
                            b[#b+1]={amount=damage.amount,atMs=now}
                            while #b>MAX_PRE_CONFIRM_HITS or (#b>0 and now-b[1].atMs>PRE_CONFIRM_DAMAGE_MS) do table.remove(b,1) end
                        end
                    elseif damage.amount<=100 then
                        -- Basic hits are diagnostic only, never a definitive end-of-jutsu marker.
                        shot.basicHits=(shot.basicHits or 0)+1
                    else
                        shot.lowHits=(shot.lowHits or 0)+1   -- 101..6999: burn/bleed/poison etc., fora da contagem
                    end
                end
                return true
            end
            do   -- multi-hit na fase de cooldown/drenagem: hits pequenos tambem nao contam
                local spell=currentSpell()
                if self.phase=='sampling' and spell and spell.multiHit and damage.amount<MULTI_MIN_HIT then return true end
            end
            if damage.amount<=100 then return false end
            if self.phase=='sampling' and current.firstSentAt and now>=current.firstSentAt then
                if #current.hits+#current.preConfirmHits>=MAX_SAMPLE_HITS then return fail('damage_event_limit:'..currentSpell().id) end
                local hit={amount=damage.amount,atMs=now}
                if #current.confirmed>0 then
                    current.hits[#current.hits+1]=hit
                    current.lastHitAt=now
                else
                    -- Only a bounded unconfirmed buffer, not a damage attribution. At first orange
                    -- confirmation, accept only hits in the immediately preceding 80 ms.
                    local b=current.preConfirmHits
                    b[#b+1]=hit
                    while #b>MAX_PRE_CONFIRM_HITS or (#b>0 and now-b[1].atMs>PRE_CONFIRM_DAMAGE_MS) do table.remove(b,1) end
                end
            end
            return true
        end
        if e.kind~='talk' or tostring(e.mode)~='44' or e.author~=character or type(e.text)~='string' then return false end
        local id=aliases[norm(e.text)]
        if self.phase=='sampling' then
            local s=currentSpell()
            if id~=s.id then return ignoreOwn(id and 'ignored_other_catalog_spell' or 'ignored_external_own_spell') end
            if s.multiHit and current.mode=='isolated' then
                local shot=current.shot
                if not shot or not shot.lastSentAt then return fail('unsolicited_multihit_confirmation:'..s.id) end
                if shot.confirmedAt then return fail('extra_multihit_confirmation:'..s.id) end
                shot.confirmedAt=now;self.lastConfirmed[id]=now
                for _,hit in ipairs(shot.preHits) do
                    if hit.atMs>=shot.firstSentAt and now-hit.atMs<=PRE_CONFIRM_DAMAGE_MS then
                        shot.hits[#shot.hits+1]=hit;shot.lastHitAt=hit.atMs
                    end
                end
                shot.preHits={}
                return true
            end
            if not current.startedAt or not current.lastSentAt or now<current.firstSentAt then return fail('unsolicited_confirmation') end
            if #current.confirmed>=cfg.desiredConfirmations then return fail('extra_confirmation_after_five:'..s.id) end
            current.confirmed[#current.confirmed+1]=now;current.lastConfirmationAt=now;self.lastConfirmed[id]=now
            if #current.confirmed==1 then
                local accepted=0
                for _,hit in ipairs(current.preConfirmHits) do
                    if hit.atMs>=current.firstSentAt and hit.atMs<=now and now-hit.atMs<=PRE_CONFIRM_DAMAGE_MS then
                        current.hits[#current.hits+1]=hit;current.lastHitAt=hit.atMs;accepted=accepted+1
                    end
                end
                if accepted>0 then
                    c.warnings[#c.warnings+1]='pre_orange_damage_candidate_within_80ms:'..s.id
                end
                current.preConfirmHits={}
            end
            nextAttemptAt=now+cfg.attemptIntervalMs
            return true
        end
        if self.phase=='pairs' then
            local p=pairs[self.pairIndex]
            local expected=pairState and (pairState.phase=='first' and p.from or pairState.phase=='second' and p.to)
            if not expected then return ignoreOwn('ignored_own_spell_between_pairs') end
            if id~=expected then return ignoreOwn(id and 'ignored_other_catalog_spell' or 'ignored_external_own_spell') end
            if not pairState.lastSentAt then return fail('unsolicited_pair_confirmation') end
            if pairState.phase=='first' then
                pairState.confirmedFirstAt=now;self.lastConfirmed[id]=now;pairState.phase='second';pairState.attempts=0;nextAttemptAt=now
                return true
            end
            local elapsed=now-pairState.confirmedFirstAt
            if elapsed<0 then return fail('pair_clock_regression') end
            self.lastConfirmed[id]=now
            local key=p.from..'>'..p.to
            local observations=self.pairObservations[key] or {};self.pairObservations[key]=observations;observations[#observations+1]=elapsed
            self.pairLocks[p.from]=self.pairLocks[p.from] or {}
            self.pairLocks[p.from][p.to]=math.max(self.pairLocks[p.from][p.to] or 0,elapsed)
            self.pairIndex=self.pairIndex+1;pairState=nil
            nextAttemptAt=now+cfg.minimumDrainMs
            if self.pairIndex>#pairs then self.phase='complete' end
            return true
        end
        return false
    end
    function c:status()
        local s=currentSpell()
        local multiPhase=nil
        if self.phase=='sampling' and s and s.multiHit then
            if current.mode=='isolated' then multiPhase='isolated'
            elseif #current.confirmed>=cfg.desiredConfirmations then multiPhase='draining'
            else multiPhase='cooldown' end
        end
        local completedSpells=0
        for _,spell in ipairs(spells) do if self.results[spell.id] then completedSpells=completedSpells+1 end end
        local shot=current.shot
        return {completedSpells=completedSpells,phase=self.phase,index=self.index,total=#spells,confirmed=#current.confirmed,hits=(current.mode=='isolated' and (shot and #shot.hits or 0) or #current.hits),multiHitPhase=multiPhase,multiShots=#current.shots,
            effectObservationElapsedMs=shot and shot.confirmedAt and math.max(0,(self.lastTickAt or shot.confirmedAt)-shot.confirmedAt) or 0,
            multiMinimumObservationMs=MULTI_MIN_OBSERVATION_MS,multiQuietMs=MULTI_QUIET_MS,multiMinHit=MULTI_MIN_HIT,pairIndex=self.pairIndex,pairTotal=#pairs,casts=self.casts,error=self.error,ignoredOwnSpells=self.ignoredOwnSpells,reusedSpells=self.reusedSpells,reusedPairs=self.reusedPairs}
    end
    function c:cacheSnapshot()
        -- Only completed 5-confirmation samples and complete directional pairs are exported.
        return {spells=copy(self.results),pairs=copy(self.pairObservations),reusedSpells=self.reusedSpells,reusedPairs=self.reusedPairs}
    end
    function c:result() if self.phase~='complete' then return nil,'calibration_incomplete' end
        return {schema='combo-lab-continuous-calibration-v1',config=copy(cfg),spells=copy(self.results),pairs=copy(self.pairObservations),pairLocks=copy(self.pairLocks),warnings=copy(self.warnings),requests=self.casts,ignoredOwnSpells=self.ignoredOwnSpells,ignoredOwnByReason=copy(self.ignoredOwnByReason),validated=false,operational=true}
    end
    return c
end
ComboLabCalibration=M
return M
