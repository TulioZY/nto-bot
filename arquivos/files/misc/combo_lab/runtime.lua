-- Native integration: no cast/write/movement on construction.
local R={}
local function call(o,k,...)
    if not o or type(o[k])~='function' then return nil end
    local ok,v=pcall(o[k],o,...);if ok then return v end
end
local function stable(v)
    if type(v)=='number' then return string.format('%.17g',v) end
    if type(v)=='string' then return string.format('%q',v) end
    if type(v)~='table' then return tostring(v) end
    local keys={};for k in pairs(v) do keys[#keys+1]=k end;table.sort(keys,function(x,y)return tostring(x)<tostring(y) end)
    local out={};for _,k in ipairs(keys) do out[#out+1]=stable(k)..'='..stable(v[k]) end;return '{'..table.concat(out,';')..'}'
end
-- Chave do perfil nativo sem o que muda sozinho durante o uso (recarga em andamento e posicao dos widgets).
local function profileKey(p)
    if type(p)~='table' then return stable(p) end
    local c={};for k,v in pairs(p) do c[k]=v end
    if type(p.comboSpells)=='table' then
        c.comboSpells={}
        for i,row in ipairs(p.comboSpells) do
            if type(row)=='table' then local r={};for k,v in pairs(row) do if k~='cooldownSpells' and k~='widgetPos' then r[k]=v end end;c.comboSpells[i]=r else c.comboSpells[i]=row end
        end
    end
    return stable(c)
end
-- Structural readback avoids building huge concatenated strings for RAW records.
local function equal(x,y)
    if type(x)~=type(y) then return false end
    if type(x)~='table' then return x==y end
    for k,v in pairs(x) do if not equal(v,y[k]) then return false end end
    for k in pairs(y) do if x[k]==nil then return false end end
    return true
end
local function norm(s) return type(s)=='string' and s:lower():match('^%s*(.-)%s*$'):gsub('%s+',' ') or '' end
function R.new(a)
    local r={selected=false,active=false,catalog={},serial=0}
    local cache,cacheError=ComboLabCalibrationCache.new(a.files,a.scope)
    if not cache then return nil,cacheError end
    r.calibrationCache=cache
    local function hex(x) return tostring(x):gsub('.',function(c)return string.format('%02x',string.byte(c))end) end
    local function artifact(prefix,key) return prefix..hex(a.scope.character)..'_'..hex(a.scope.world)..'_'..hex(a.scope.config)..'_'..tostring(a.scope.clientVersion)..'_'..key..'.json' end
    local function id(prefix) r.serial=r.serial+1;return prefix..tostring(a.wallTime())..'-'..tostring(r.serial) end
    local function guardPolicy() return {eligibility='exact creature name Trainer',targetAlive='retired; compatibility flag means Trainer identity only',hpSafe='not_applicable',resourcesSafe='not_applicable',targetVisible='not_applicable',sameFloor='not_applicable',lineOfSight='not_applicable',targetDistance='not_applicable; compatibility zero is not a measurement',reset='observable baseline mana/states only; unknown values limit comparison'} end
    local function context() return {key='runtime-v2',trainerGuards=guardPolicy(),observations=a.observeContext and a.observeContext() or nil,target='damage label from RAW or explicit selection, never creature-name inference',equipment='all slots recorded for rotations; hands empty required',buffs='unknown effects remain unknown',conditions='correlation uncertain; no proof'} end
    function r:equipment()
        local p=g_game.getLocalPlayer()
        if not p or type(p.getInventoryItem)~='function' then return {ready=false,reason='inventory API unknown'} end
        if (InventorySlotRight and InventorySlotRight~=5) or (InventorySlotLeft and InventorySlotLeft~=6) or (SlotRight and SlotRight~=5) or (SlotLeft and SlotLeft~=6) then return {ready=false,reason='slot mapping conflict'} end
        local ok,right,left=pcall(function() return p:getInventoryItem(5),p:getInventoryItem(6) end)
        return {ready=ok and right==nil and left==nil,reason='Remova manualmente itens das maos 5/6; nenhum movimento automatico'}
    end
    local function botsClear()
        for _,b in ipairs({TargetBot or false,CaveBot or false}) do if b and (type(b.isOn)~='function' or b.isOn()) then return false end end
        return true
    end
    -- Eligibility is independent from HP, type, geometry and resources.
    function r:trainerTarget(targetId)
        local t=g_game.getAttackingCreature();local current=call(t,'getId')
        if not t or current==nil or (targetId~=nil and current~=targetId) then self.safeDiagnostic={ok=false,reason='target_changed_or_missing',policy=guardPolicy()};return nil,'target_changed_or_missing' end
        if call(t,'getName')~='Trainer' then self.safeDiagnostic={ok=false,reason='target_not_trainer',policy=guardPolicy()};return nil,'target_not_trainer' end
        return current
    end
    function r:safe(targetId)
        local function fail(reason) self.safeDiagnostic={ok=false,reason=reason,policy=guardPolicy()};return false,reason end
        local t,why=self:trainerTarget(targetId);if not t then return fail(why) end
        if not a.sameScope() then return fail('contextUnchanged') end
        if not self.native or not botsClear() then return fail('manualClear') end
        local ok,allowed=pcall(self.native.allowed)
        if not ok or allowed~=true then return fail('manualClear') end
        if not self:equipment().ready then return fail('equipment_changed') end
        self.safeDiagnostic={ok=true,policy=guardPolicy()};return true
    end
    local function lookup(key)
        for _,c in ipairs(r.catalog) do if c.id==key then local ms=a.lookupCooldown(c);if ms then return {kind='configured',unit='ms',valueMs=ms,provenance={source='storageProfiles.comboSpells.cooldown (native ms)',reference=a.scope.config..'/'..c.spellCast}} end end end
    end
    local w,why=ComboLabWorkflow.new({persistence=ComboLabPersistence,measurements=ComboLabMeasurements,core=ComboLabCore,trials=ComboLabTrials,evidence={VERSION=ComboLabEvidence.VERSION,analyze=function(raw,catalog,options)
        -- Creature name Trainer is not damage label A trainer. Preserve ambiguity,
        -- do not filter using a guessed string or change the evidence implementation.
        return ComboLabEvidence.analyze(raw,catalog,{maxEvents=options and options.maxEvents})
    end},files=a.files,lookupCooldown=lookup,
    trialAdapters={clock=a.clock,target=function() local t=g_game.getAttackingCreature();return t and t:getId() end,
        equipment=function() return r:equipment() end,safety=function(t) return r:safe(t) end,
        cast=function(words,t) if not r.active or not r:safe(t) then return false end;say(words);return true end,
        restore=function() r.active=false;return true end}},a.scope)
    if not w then return nil,why end;r.workflow=w
    function r:cacheStatus() return cache:status() end
    function r:resetCooldownCache(explicit)
        if explicit~=true then return nil,'confirmation_required' end
        if self.active or (self.automatic and self.automatic:status().armed) or not a.sameScope() then return nil,'busy_or_scope_changed' end
        return cache:reset()
    end
    function r:restoreBuffs()
        if not self.buffSession then return true end
        local session=self.buffSession
        local ok,restored=pcall(a.restoreBuffs,session)
        if ok and restored==true then self.buffSession=nil;return true end
        -- Keep the original snapshot if restoration fails, so Stop may retry.
        return false
    end
    function r:stop(reason)
        self.active=false;self.labelDiscovery=false;self.configurationProposal=nil
        -- Cancel pending start before restoring macro states. No automatic trial
        -- has been armed, so waiting produces no casts or diagnostic RAW files.
        if self.validation and not self.validation.finished and self.validationFinish then pcall(self.validationFinish,self,'interrompido; mantido o melhor combo ja medido.') end
        self.buffWait=nil
        self.buffWaitFailure=reason or 'user_stop'
        if self.automatic then self.automatic:stop(reason or 'user_stop') end
        if self.rotation then self.rotation:stop(reason or 'user_stop') end
        self.active=false;self.selected=false;w:stopTrials(reason or 'user_stop');w:cancel()
        return self:restoreBuffs()
    end
    -- Antes de um novo ensaio: esquece um ensaio antigo ja encerrado (interrompido/bloqueado) para ele nao atrapalhar o novo.
    -- Nunca mexe em nada que esteja rodando de verdade.
    function r:clearStopped()
        if self.buffWait or self.active then return false end
        local st=self.automatic and self.automatic:status()
        if st and (st.armed or st.state=='restoring') then return false end
        self.buffWaitFailure=nil
        if st and (st.state=='stopped' or st.state=='blocked') then
            self.automatic=nil;self.automaticReportCache=nil;self.automaticReportOwner=nil
        end
        return true
    end
    -- Latch prevents stopped/error state falling through to the legacy attack macro.
    function r:nativeTick(native)
        if type(native)=='table' and type(native.allowed)=='function' and type(native.release)=='function' then self.native=native;self.hookSeen=true end
        -- O Combo Lab so toma posse do hook durante um trabalho REAL. `selected`
        -- era um latch que ficava true apos Aplicar, bloqueando o Combo para sempre.
        return self.active==true or self.editing==true or self.buffWait~=nil
    end
    function r:leave(explicit)
        if explicit~=true then return nil,'confirmation_required' end
        if self.configurationUnknown then return nil,'configuration_unknown_keep_stopped' end
        self:stop('explicit_handback')
        if not a.sameScope() or not self.native then return nil,'native_hook_missing' end
        local ok,released=pcall(self.native.release)
        if not ok or released~=true then return nil,'native_release_unverified' end
        self.selected=false;return true
    end
    function r:start(catalog)
        if self.configurationUnknown then return nil,'configuration_unknown_keep_stopped' end
        if self.active then return nil,'trial_active' end
        self.catalog=ComboLabPersistence.copyData(catalog);self.selected=true
        if not self.hookSeen then return nil,'Hook C_Loader staging ainda nao observado' end
        if not self:equipment().ready then return nil,self:equipment().reason end
        local target,reason=self:trainerTarget();if not target then return nil,reason end
        local safe,reason=self:safe(target);if not safe then return nil,reason end
        if a.ensureEvents then a.ensureEvents() end
        self.rotation=nil;local period=100;for _,c in ipairs(self.catalog) do local cd=a.lookupCooldown(c);if type(cd)~='number' or cd<=0 then return nil,'CDconfig ausente' end;period=math.max(period,cd+100) end
        self.active=true;local key=id('trial-')
        local ok,err=w:startTrials(true,self.catalog,{recordId=key,measurements={captureId=key,context=context()},timing={repetitions=3,periodMs=period,confirmationMs=100,settleMs=200}})
        if not ok then self.active=false end;return ok,err
    end
    -- Mensagem laranja automatica: durante o ensaio, qualquer fala laranja propria que nao seja do Big Speed Up e que
    -- nao seja de nenhum jutsu da lista e a do ultimo jutsu que o laboratorio mandou. Ela e traduzida para o laranja
    -- cadastrado (o resto do laboratorio continua igual) e fica guardada em ComboLabLearnedOrange para o combo aplicado.
    function r:translateOrange(kind,author,mode,text)
        if kind~='talk' or author~=a.scope.character or tostring(mode)~='44' or type(text)~='string' then return text end
        if not (self.active or (self.automatic and self.automatic:status().armed)) or type(self.catalog)~='table' then return text end
        local heard=norm(text)
        if heard=='' or (heard:gsub(' ','')):find('bigspeed',1,true) then return text end
        for _,c in ipairs(self.catalog) do
            if norm(c.orangeSpell)==heard or norm(c.spellCast)==heard then return text end
            for _,alias in ipairs(c.aliases or {}) do if norm(alias)==heard then return text end end
        end
        local last=Spells and Spells.lastCast
        if not last or now-last.at>3000 then return text end
        for _,c in ipairs(self.catalog) do
            if norm(c.spellCast)==last.words then
                ComboLabLearnedOrange=ComboLabLearnedOrange or {}
                ComboLabLearnedOrange[last.words]=heard
                return c.orangeSpell
            end
        end
        return text
    end
    function r:event(kind,author,mode,text)
        text=self:translateOrange(kind,author,mode,text)
        -- Persistent executor events are owned once by C_Loader, never duplicated here.
        self:observeDamageLabel(kind,author,mode,text)
        -- The waiting stage must NEVER feed other macro speech to the legacy trial
        -- path, which would otherwise misclassify BigSpeed Up as a concurrent cast.
        if self.buffWait then return end
        if self.automatic and self.automatic:status().armed then local ok,why=self.automatic:event({kind=kind,author=author,mode=mode,text=text});self.active=self.automatic:status().armed;return ok,why end
        if not self.active then return end
        if self.rotation then local ok,why=self.rotation:event({kind=kind,author=author,mode=mode,text=text});self.active=self.rotation:status().armed;return ok,why end
        if kind=='talk' and author==a.scope.character then
            local status=w:status();local pending=status.trial and status.trial.pending;local expected
            for _,c in ipairs(self.catalog) do if pending and c.id==pending.id then expected=c.orangeSpell end end
            if tostring(mode)~='44' or not expected or norm(text)~=norm(expected) then self:stop('concurrent_or_ambiguous_own_speech');return end
        end
        local status=w:status();local pending=status.trial and status.trial.pending
        if pending and a.clock()>=pending.deadlineMs then self:stop('late_event_unknown');return end
        w:event({kind=kind,author=author,mode=mode,text=text})
    end
    function r:tick()
        if self.validation then pcall(self.validationStep,self) end
        if self.buffWait then
            local waiting=self.buffWait
            local function fail(reason)
                self.buffWait=nil;self.active=false;self.buffWaitFailure=reason
                self:restoreBuffs()
                return nil,reason
            end
            if not a.sameScope() then return fail('buff_wait_scope_changed') end
            local target=self:trainerTarget(waiting.target)
            if not target then return fail('buff_wait_target_changed') end
            local equipment=self:rotationEquipment()
            if not equipment.ready then return fail('buff_wait_equipment_changed') end
            if type(a.buffStatus)~='function' then return fail('buff_status_unavailable') end
            local ok,status,why=pcall(a.buffStatus,self.buffSession)
            if not ok or type(status)~='table' then return fail(why or 'buff_status_unavailable') end
            local nowMs=a.clock()
            if status.active then
                waiting.clearSince=nil
                waiting.statusText=string.format('Aguardando buffs (%ds): %s. Nenhum jutsu enviado.',
                    math.ceil(status.remainingSeconds),
                    tostring(status.activeSpells and status.activeSpells[1] and status.activeSpells[1].name or 'C_Loader'))
                return
            end
            if not waiting.clearSince then waiting.clearSince=nowMs end
            local elapsed=math.max(0,nowMs-waiting.clearSince)
            if elapsed<1500 then
                waiting.statusText=string.format('Buffs expirados. Confirmando estabilidade: %d/1500 ms.',math.floor(elapsed))
                return
            end
            self.buffWait=nil;self.active=false
            local good,started,reason=pcall(self.startAutomatic,self,waiting.names,waiting.mode,true,waiting.raw,true,waiting.multiHitNames,waiting.orangeOverrides)
            if not good or not started then
                self.buffWaitFailure=(not good) and 'buff_wait_start_exception' or (reason or 'buff_wait_start_failed')
                self.active=false;self:restoreBuffs()
                return nil,self.buffWaitFailure
            end
            return true
        end
        if self.active and self.rotation and self.rotation:status().armed then self.rotation:tick();self.active=self.rotation:status().armed;return end
        if self.automatic then local st=self.automatic:status();if st.armed or st.state=='restoring' then self.automatic:tick();self.active=self.automatic:status().armed;return end end
        if self.active and self.rotation then self.rotation:tick();self.active=self.rotation:status().armed;return end
        if self.active then
            -- Do not retry after an unconfirmed dispatch: a late alias could match a new attempt.
            local before=w:status();local pending=before.trial and before.trial.pending
            if pending and a.clock()>=pending.deadlineMs then self:stop('confirmation_window_expired_unknown')
            else w:tickTrials() end
            local s=w:status();if not s.trial or not s.trial.armed then self.active=false end
        end
        if w:status().state=='optimizing' then return w:step(100) end
    end
    function r:simulate(raw,catalog,mode,limits,useTrial)
        if self.active then return nil,'Pare o ensaio antes de simular' end
        self.catalog=ComboLabPersistence.copyData(catalog)
        local doc,err
        if useTrial then doc=w:measurements() else doc,err=w:processRaw(raw,self.catalog,{captureId=id('manual-'),context=context()}) end
        if not doc then return nil,err or 'Sem medicoes' end
        local request={provenance={source='UI explicit exploratory hypotheses',reference='CDconfig-lock100-tick100-delay0-latency0'},tickMs=100,confirmationLatencyMs=0,spells={}}
        for _,c in ipairs(self.catalog) do request.spells[#request.spells+1]={id=c.id,spellCast=c.spellCast,orangeSpell=c.orangeSpell,damageSource='candidate',cooldownIndex=1,lockMs=100,damageDelayMs=0,distance=c.distance,provenance=request.provenance} end
        local model,why=w:scenario(request);self.model=model;self.sourceRaw=raw;if not model then return nil,why end
        local saved,reason=w:save(id('scenario-'));if not saved then return nil,reason end
        return w:optimize(mode,limits)
    end
    function r:rotationStatus() if not self.rotation then return end;local s=self.rotation:status();s.safeDiagnostic=self.safeDiagnostic;return s end
    function r:rotationResult() return self.rotation and self.rotation:result() end
    function r:targetLabel(raw,explicit)
        if type(explicit)=='string' and explicit:match('%S') then return explicit end
        local found
        for _,e in ipairs(raw and raw.events or {}) do
            if e.kind=='text' and tostring(e.mode)=='28' and type(e.text)=='string' then
                local label=e.text:match('^(.+) loses %d+ hitpoints? due to your attack%.$')
                if label then if found and found~=label then return nil,'damage_target_ambiguous_select_text' end;found=label end
            end
        end
        return found,found and nil or 'damage_target_unknown_select_exact_text'
    end
    function r:rotationEquipment()
        local p=g_game.getLocalPlayer();local first,last=InventorySlotFirst,InventorySlotLast
        if type(first)~='number' or type(last)~='number' or first<0 or first>1 or last<10 or last>32 then return {ready=false,reason='inventory_range_unknown'} end
        local snapshot={}
        for slot=first,last do
            if not p or type(p.getInventoryItem)~='function' then return {ready=false,reason='inventory_api_unknown'} end
            local ok,item=pcall(p.getInventoryItem,p,slot);if not ok then return {ready=false,reason='inventory_read_error'} end
            local row={slot=slot,empty=item==nil}
            if item then
                row.id=call(item,'getId');row.count=call(item,'getCount');row.position=call(item,'getPosition')
                if not row.id or not row.count or not row.position then return {ready=false,reason='item_descriptor_unknown'} end
                for _,k in ipairs({'getSubType','getName','getDescription','getTooltip','getTier','getClassification','getDuration','getCharges','getFluidType','getColor'}) do row[k]=call(item,k) end
            end
            snapshot[#snapshot+1]=row
        end
        local hands=self:equipment()
        return {ready=hands.ready,reason=hands.reason,snapshot=snapshot,contextKey=stable(snapshot)}
    end
    function r:rotationSafety(targetId,scope)
        local p=g_game.getLocalPlayer()
        local trainer,reason=self:trainerTarget(targetId)
        local mana,maxMana,states=call(p,'getMana'),call(p,'getMaxMana'),call(p,'getStates')
        local nativeOk=false
        if self.native and type(self.native.experimentAllowed)=='function' then local ok,v=pcall(self.native.experimentAllowed);nativeOk=ok and v==true end
        local initial=self.initialConditions or {}
        -- Baseline equality controls comparison, not full resources or eligibility.
        -- Missing observables limit comparison; they do not introduce an HP guard.
        local reset=(initial.mana==nil or (type(mana)=='number' and type(initial.mana)=='number' and mana>=initial.mana) or mana==initial.mana) and (initial.maxMana==nil or maxMana==initial.maxMana) and (initial.states==nil or states==initial.states)
        local g={contextUnchanged=a.sameScope(),targetAlive=trainer~=nil,
            targetVisible=true,sameFloor=true,lineOfSight=true,hpSafe=true,resourcesSafe=true,
            manualClear=nativeOk and botsClear(),fugaClear=nativeOk,
            exclusiveControl=self.selected and not self.editing,resetReady=reset,targetDistance=0,comparisonKey=scope.comparisonKey,
            trainerGuards=guardPolicy(),targetReason=reason}
        for _,k in ipairs({'contextUnchanged','targetAlive','manualClear','fugaClear','exclusiveControl'}) do
            if g[k]~=true then self.safeDiagnostic={ok=false,reason=reason or k,runnerReason=k,policy=guardPolicy()};return g end
        end
        self.safeDiagnostic={ok=true,policy=guardPolicy()};return g
    end
    function r:startRotation(rank,topN,cyclic,explicit,cyclicConsent,targetText)
        if explicit~=true or (cyclic and cyclicConsent~=true) then return nil,'explicit_consent_required' end
        if self.active or self.configurationUnknown then return nil,'busy_or_configuration_unknown' end
        if not self.hookSeen or not a.sameScope() then return nil,'native_hook_or_scope_missing' end
        if type(self.native.experimentAllowed)~='function' then return nil,'native_experiment_guard_missing_reload_staging_loader' end
        local target,targetReason=self:trainerTarget();if not target then return nil,targetReason end
        local result=w:results();local candidate,why=w:exportResult(rank or 1)
        if not result or not candidate then return nil,why or 'no_results' end
        local label,err=self:targetLabel(self.sourceRaw,targetText);if not label then return nil,err end
        local equipment=self:rotationEquipment();if not equipment.ready then return nil,equipment.reason end
        local p=g_game.getLocalPlayer();self.initialConditions={mana=call(p,'getMana'),maxMana=call(p,'getMaxMana'),states=call(p,'getStates'),buffs=call(p,'getStates')==nil and 'unknown; comparison limited to observable resources/equipment' or 'getStates only; hidden effects unknown'}
        local orders={};if topN==3 and not cyclic then for i=1,math.min(3,#result.top) do orders[#orders+1]=result.top[i] end else orders[1]={order=candidate.order} end
        self.catalog=candidate.spells;self.selected=true
        local offOk,off=pcall(self.native.release);if not offOk or off~=true then return nil,'combo_off_unverified' end
        local recordId=id('rotation-');local contextKey=stable({scope=a.scope,initial=self.initialConditions,equipment=equipment.snapshot,targetText=label})
        local runner,reason=ComboLabRotationTrials.new({core=ComboLabCore,clock=a.clock,
            target=function() return call(g_game.getAttackingCreature(),'getId') end,
            safety=function(t,s) return self:rotationSafety(t,s) end,equipment=function() return self:rotationEquipment() end,
            cast=function(words) if not self.active or not self:trainerTarget(target) then return false end;say(words);return true end,
            restore=function() self.active=false;local ok,v=pcall(self.native.release);return ok and v==true end,
            persist=function(record)
                record.recordId=recordId;record.runtimeScope=ComboLabPersistence.copyData(a.scope);record.initialConditions=self.initialConditions;record.equipmentSnapshot=equipment.snapshot
                record.safeDiagnostic=self.safeDiagnostic;record.trainerGuards=guardPolicy();record.contextStart=self.rotationContext;record.contextEnd=a.observeContext and a.observeContext() or nil
                local function hex(x)return tostring(x):gsub('.',function(c)return string.format('%02x',string.byte(c))end)end
                local file='combo_lab_rotation_v1_'..hex(a.scope.character)..'_'..hex(a.scope.world)..'_'..hex(a.scope.config)..'_'..tostring(a.scope.clientVersion)..'_'..recordId..'.json'
                if a.files.read(file)~=nil then return false end
                local encoded=a.files.encode(record);if type(encoded)~='string' then return false end
                if a.files.write(file,encoded)==false then return false end;local raw=a.files.read(file)
                if raw~=encoded or not equal(a.files.decode(raw),record) then return false end
                self.lastRotationRecordId=recordId;return {id=recordId,file=file,readback=true}
            end},candidate.spells,orders,{aliasPolicy='catalog_only_v1',mode=candidate.mode,topN=#orders,periodMs=100,confirmationMs=5000,retryIntervalMs=50,cyclic=cyclic==true,durationMs=cyclic and 60000 or nil,maxCasts=cyclic and 600 or 10000})
        if not runner then return nil,reason end
        self.rotation=runner;self.rotationContext=a.observeContext and a.observeContext() or nil
        if a.ensureEvents then a.ensureEvents() end
        self.active=true
        local ok,reason=runner:start(true,{experimentalConsent=true,cyclicConsent=cyclicConsent,character=a.scope.character,world=a.scope.world,config=a.scope.config,comparisonKey=contextKey,equipmentKey=equipment.contextKey,targetText=label})
        if not ok then self.active=false end;return ok,reason
    end
    -- Automatic UI boundary. Technical methods above remain available without widgets.
    -- The Lab catalog is independent of the native Combo Panel. A spell added
    -- in this UI may not exist in storageProfiles.comboSpells yet; its cooldown
    -- and damage are measured before it may be proposed for native insertion.
    function r:resolveAutomatic(names,orangeOverrides)
        local profile=a.configurationRead and a.configurationRead() or storageProfiles
        if type(profile)~='table' or type(profile.comboSpells)~='table' then return nil,'native_profile' end
        if type(names)~='table' or #names<1 or #names>12 then return nil,'invalid_names' end
        orangeOverrides=type(orangeOverrides)=='table' and orangeOverrides or {}
        local out,used,seenCast,seenAliases={},{},{},{}
        local fixes={}
        for index,name in ipairs(names) do
            local requested=norm(name)
            if requested=='' or #requested>200 or requested:find('[\r\n|]') then return nil,'invalid_spell_name' end
            local override=orangeOverrides[requested]
            if override~=nil and (type(override)~='string' or norm(override)=='' or #override>200 or override:find('[\r\n|]')) then return nil,'invalid_orange_override' end
            local found,source
            for i,row in ipairs(profile.comboSpells) do
                if type(row)=='table' and (requested==norm(row.spellCast) or requested==norm(row.orangeSpell)) then
                    if found then return nil,'ambiguous_alias' end
                    found=row;source=i
                end
            end
            local spell
            if found then
                if used[source] then return nil,'duplicate_spell' end
                used[source]=true
                if norm(found.spellCast)=='' or norm(found.orangeSpell)=='' then return nil,'native_spell_incomplete' end
                -- A fala laranja digitada no Combo Lab vale mais que a do Combo: ela sera corrigida la (fixNativeOranges).
                local orangeFix=(override and norm(override)~=norm(found.orangeSpell)) and norm(override) or nil
                if orangeFix then fixes[#fixes+1]={index=source,spellCast=found.spellCast,orange=orangeFix,old=found.orangeSpell} end
                local provisional=type(found.cooldown)~='number' or found.cooldown<=0
                if type(found.distance)~='number' or found.distance<0 then return nil,'native_range_missing' end
                spell={id='native-'..tostring(source),sourceIndex=source,spellCast=found.spellCast,orangeSpell=orangeFix or found.orangeSpell,aliases=ComboLabPersistence.copyData(found.aliases),distance=found.distance,
                    cooldown={kind='configured',unit='ms',valueMs=provisional and 1000 or found.cooldown,provenance={source=provisional and 'provisional_watchdog_only_not_measured' or 'storageProfiles.comboSpells.cooldown',reference=a.scope.config..'/'..found.spellCast}},
                    timing={lockMs=100,damageDelayMs=0,provenance={source='explicit exploratory model hypothesis, not measured',reference='oneclick-v1 lock100 delay0'}}}
            else
                -- 1000 ms is only a schema/watchdog hypothesis. Calibration measures
                -- the real cooldown from five orange confirmations; it is NOT a claimed CD.
                -- Alcance padrao: 7 sqm (o que a maioria dos personagens tem); o jogador pode editar depois.
                local orange=override and norm(override) or requested
                spell={id='new-'..tostring(index),spellCast=requested,orangeSpell=orange,distance=7,
                    cooldown={kind='configured',unit='ms',valueMs=1000,provenance={source='provisional_watchdog_only_not_measured',reference=a.scope.config..'/'..requested}},
                    timing={lockMs=100,damageDelayMs=0,provenance={source='explicit exploratory model hypothesis, not measured',reference='oneclick-v1 lock100 delay0'}}}
            end
            local cast=norm(spell.spellCast)
            if seenCast[cast] then return nil,'duplicate_spell' end
            seenCast[cast]=true
            -- Detect collisions before starting any casts, including aliases that can
            -- come from a native registration or from a new user-supplied orange name.
            local namesToCheck={spell.spellCast,spell.orangeSpell}
            for _,alias in ipairs(spell.aliases or {}) do namesToCheck[#namesToCheck+1]=alias end
            for _,alias in ipairs(namesToCheck) do
                local key=norm(alias)
                if key=='' then return nil,'invalid_alias' end
                if seenAliases[key] and seenAliases[key]~=spell.id then return nil,'ambiguous_alias' end
                seenAliases[key]=spell.id
            end
            out[#out+1]=spell
        end
        return out,nil,fixes
    end
    -- Corrige no Combo nativo a fala laranja de um jutsu, com a fala informada no Combo Lab. Guarda copia da configuracao anterior.
    function r:fixNativeOranges(fixes)
        if type(a.configurationAdapter)~='function' then return false,'native_config_api_missing' end
        local okAdapter,ad=pcall(a.configurationAdapter,self)
        if not okAdapter or type(ad)~='table' then return false,'native_config_api_missing' end
        local okSafe,safe=pcall(ad.safeToEdit)
        if not okSafe or safe~=true then return false,'native_config_busy' end
        local value=ad.readActive()
        if type(value)~='table' or type(value.comboSpells)~='table' then return false,'native_profile' end
        local before=ComboLabPersistence.copyData(value)
        for _,fix in ipairs(fixes) do
            local row=value.comboSpells[fix.index]
            if type(row)~='table' or norm(row.spellCast)~=norm(fix.spellCast) then return false,'native_row_changed' end
            for i,other in ipairs(value.comboSpells) do
                if i~=fix.index and type(other)=='table' and norm(other.orangeSpell)==fix.orange then return false,'orange_duplicate_native' end
            end
            row.orangeSpell=fix.orange
        end
        pcall(function()
            local backupId='orange-fix-'..tostring(a.clock())
            ad.writeBackup(backupId,ad.encodeJSON({id=backupId,note='orange_fix',before=before}))
        end)
        local okWrite,written=pcall(ad.writeActive,value)
        if not okWrite or written~=true then return false,'native_config_write_failed' end
        pcall(ad.refreshUI,value)
        local notes={}
        for _,fix in ipairs(fixes) do notes[#notes+1]=fix.spellCast..': '..tostring(fix.old)..' -> '..fix.orange end
        self.orangeFixNote='Fala laranja do Combo corrigida ('..table.concat(notes,'; ')..').'
        return true
    end
    function r:observeDamageLabel(kind,author,mode,text)
        if not self.labelDiscovery then return end
        local t=call(g_game.getAttackingCreature(),'getId')
        if t~=self.labelTarget then self.labelTarget=t;self.labelEvents={} end
        if kind=='text' and tostring(mode)=='28' and type(text)=='string' then
            self.labelEvents=self.labelEvents or {};if #self.labelEvents<100 then self.labelEvents[#self.labelEvents+1]={kind=kind,mode=mode,text=text} end
        end
    end
    -- A completed experiment may contain a useful report even if the storage
    -- acknowledgement failed. Displaying it is read-only; testing/applying remains
    -- gated by verified persistence AND successful restoration.
    function r:automaticReport()
        local owner=self.automatic
        if not owner or owner:status().state~='complete' then return nil,'result_incomplete' end
        -- The report can be several MB: copy it once, never every 100 ms UI tick.
        if self.automaticReportOwner~=owner then
            local result=owner:result()
            if type(result)~='table' or result.state~='complete' or type(result.winner)~='table' or type(result.winner.order)~='table' or type(result.model)~='table' or type(result.model.spells)~='table' or type(result.measured)~='table' then
                return nil,'result_incomplete'
            end
            self.automaticReportOwner=owner;self.automaticReportCache=result
        end
        return self.automaticReportCache
    end
    function r:automaticResult()
        if self.active then return nil,'result_insufficient' end
        local result=self:automaticReport()
        if not result or not result.persistence or result.persistence.ok~=true or not result.restore or result.restore.ok~=true then return nil,'result_insufficient' end
        return result
    end
    function r:automaticCandidate()
        local result,why=self:automaticResult();if not result then return nil,why end
        if not a.sameScope() or profileKey(a.configurationRead())~=self.automaticProfile then return nil,'native_profile_changed' end
        return {order=ComboLabPersistence.copyData(result.winner.order),spells=ComboLabPersistence.copyData(result.model.spells),mode=result.mode,exploratory=true,evidenceValidated=false,rotationScope=ComboLabPersistence.copyData(a.scope),
            assumptions=ComboLabPersistence.copyData(result.model.assumptions),
            provenance={source='persisted automatic exploratory experiment',reference=result.captureId,artifact=ComboLabPersistence.copyData(result.persistence.receipt),model=ComboLabPersistence.copyData(result.model.provenance)}}
    end
    function r:automaticStatus()
        if self.buffWait then
            return {state='waiting_buffs',armed=true,reason=nil,
                progress={text=self.buffWait.statusText or 'Verificando buffs ativos do C_Loader; nenhum jutsu enviado.'},
                safeDiagnostic=self.safeDiagnostic}
        end
        if self.buffWaitFailure and not self.automatic then
            return {state=self.buffWaitFailure=='user_stop' and 'stopped' or 'blocked',
                armed=false,reason=self.buffWaitFailure,safeDiagnostic=self.safeDiagnostic}
        end
        local s=self.automatic and self.automatic:status() or {state='idle',armed=false}
        s.safeDiagnostic=self.safeDiagnostic;return s
    end
    function r:startAutomatic(names,mode,explicit,raw,resumeAfterBuffs,multiHitNames,orangeOverrides)
        if explicit~=true then return nil,'explicit_consent_required' end
        if not resumeAfterBuffs then self.validation=nil end
        if not resumeAfterBuffs then
            if self.active or self.configurationUnknown then return nil,'busy_or_configuration_unknown' end
            if not self.hookSeen or not a.sameScope() then return nil,'native_hook_or_scope_missing' end
            if type(a.pauseBuffs)~='function' or type(a.restoreBuffs)~='function' or
                type(a.buffStatus)~='function' then return nil,'buffs_controls_unavailable' end
            local catalog,why,orangeFixes=self:resolveAutomatic(names,orangeOverrides);if not catalog then return nil,why end
            local target,reason=self:trainerTarget();if not target then return nil,reason end
            if not self:rotationEquipment().ready then return nil,'equipment_blocked_empty_hands_manually' end
            if not self.native or type(self.native.release)~='function' then return nil,'native_hook_missing' end
            local offOk,off=pcall(self.native.release)
            if not offOk or off~=true then return nil,'combo_off_unverified' end
            if orangeFixes and #orangeFixes>0 then
                local fixed,fixWhy=self:fixNativeOranges(orangeFixes)
                if not fixed then return nil,fixWhy or 'native_orange_fix_failed' end
            end
            local pauseOk,snapshot,pauseWhy=pcall(a.pauseBuffs)
            if not pauseOk or type(snapshot)~='table' then return nil,pauseWhy or 'buffs_pause_failed' end
            local checkOk,active,checkWhy=pcall(a.buffStatus,snapshot)
            if not checkOk or type(active)~='table' then
                pcall(a.restoreBuffs,snapshot)
                return nil,checkWhy or 'buff_status_unavailable'
            end
            self.buffSession=snapshot
            self.buffWaitFailure=nil
            self.automatic=nil;self.automaticReportOwner=nil;self.automaticReportCache=nil
            self.buffWait={names=ComboLabPersistence.copyData(names),mode=mode,
                raw=raw,target=target,clearSince=nil,multiHitNames=ComboLabPersistence.copyData(multiHitNames or {}),orangeOverrides=ComboLabPersistence.copyData(orangeOverrides or {})}
            self.selected=true;self.active=true;self.rotation=nil
            return true
        end
        -- The second entry is invoked only after the registered buff timers have
        -- expired and the quiet period elapsed. Capture cache/profile conditions NOW.
        if not self.buffSession then return nil,'buff_session_missing' end
        if self.active or self.configurationUnknown then return nil,'busy_or_configuration_unknown' end
        if not self.hookSeen or not a.sameScope() then return nil,'native_hook_or_scope_missing' end
        local catalog,why=self:resolveAutomatic(names,orangeOverrides);if not catalog then return nil,why end
        for _,spell in ipairs(catalog) do
            local key=norm(spell.spellCast):gsub('%s+',' ')
            spell.multiHit=type(multiHitNames)=='table' and multiHitNames[key]==true or false
        end
        -- The exact Trainer target is sufficient. The server's damage line is
        -- observed as 'A trainer loses ...' in this client; no preparatory hit needed.
        local target,targetReason=self:trainerTarget()
        if not target then return nil,targetReason end
        local label='A trainer'
        self.labelDiscovery=false
        if a.ensureEvents then a.ensureEvents() end
        local equipment=self:rotationEquipment();if not equipment.ready then return nil,'equipment_blocked_empty_hands_manually' end
        local p=g_game.getLocalPlayer();self.initialConditions={mana=call(p,'getMana'),maxMana=call(p,'getMaxMana'),states=call(p,'getStates')}
        self.initialConditions.buffs=self.initialConditions.states==nil and 'unknown; comparison limited to observable resources/equipment' or 'getStates only; hidden effects unknown'
        self.catalog=catalog;self.selected=true;self.rotation=nil
        local ok,off=pcall(self.native.release);if not ok or off~=true then return nil,'combo_off_unverified' end
        local recordId=id('automatic-');local tries=0
        while a.files.read(artifact('combo_lab_automatic_',recordId))~=nil do
            tries=tries+1;if tries>=100 then return nil,'record_exists' end;recordId=id('automatic-')
        end
        local scope=ComboLabPersistence.copyData(a.scope)
        scope.targetText=label;scope.equipmentKey=equipment.contextKey
        scope.comparisonKey=stable({scope=a.scope,equipment=equipment.snapshot,initial=self.initialConditions,target=target})
        -- The cache contains operational cooldown/damage/exhaust estimates. Reuse
        -- requires matching visible state/equipment; hidden buffs still require
        -- the player to disable Buffs manually until its macro handle is supplied.
        local cacheContext=stable({scope=a.scope,equipment=equipment.contextKey,states=self.initialConditions.states,targetText=label,policy='c_loader_active_buffs_expired_1500ms_v1'})
        local experimentContext=context();experimentContext.target=label;experimentContext.initialConditions=ComboLabPersistence.copyData(self.initialConditions)

        experimentContext.comparisonLimited=true;experimentContext.buffs=self.initialConditions.buffs
        local originalProfile=profileKey(a.configurationRead())
        self.automaticProfile=originalProfile
        local function unchanged() return profileKey(a.configurationRead())==originalProfile end
        local function restore()
            self.active=false;local ok,v=pcall(self.native.release);local e=self:rotationEquipment()
            local buffsRestored=self:restoreBuffs()
            return ok and v==true and e.ready and e.contextKey==equipment.contextKey and buffsRestored
        end
        local runner,err=ComboLabAutomatic.new({core=ComboLabCore,evidence=ComboLabEvidence,measurements=ComboLabMeasurements,persistence=ComboLabPersistence,rotationTrials=ComboLabRotationTrials,calibration=ComboLabCalibration,
            resolve=function() return ComboLabPersistence.copyData(catalog) end,clock=a.clock,
            cacheLoad=function(c,repetitions) return cache:load(c,cacheContext,repetitions) end,
            cacheCommit=function(snapshot,c,repetitions) return cache:save(snapshot,c,cacheContext,repetitions) end,
            -- The bot's global now may be cached within a macro tick. Use a live clock for CPU slices.
            budgetClock=function()
                if type(g_clock)=='table' and type(g_clock.millis)=='function' then return g_clock.millis() end
                if type(os)=='table' and type(os.clock)=='function' then return math.floor(os.clock()*1000) end
                return a.clock() -- Count cap remains binding when no live clock is exposed.
            end,target=function() return call(g_game.getAttackingCreature(),'getId') end,
            safety=function(t,s) local g=self:rotationSafety(t,s);g.contextUnchanged=g.contextUnchanged and unchanged();return g end,
            equipment=function() return self:rotationEquipment() end,
            prepare=function() local e=self:rotationEquipment();return e.ready and e.contextKey==equipment.contextKey end,restore=restore,
            cast=function(words,t)
                if not self.active or not unchanged() then return false end
                local g=self:rotationSafety(t,scope);for _,k in ipairs({'contextUnchanged','targetAlive','targetVisible','sameFloor','lineOfSight','hpSafe','resourcesSafe','manualClear','fugaClear','exclusiveControl'}) do if g[k]~=true then return false end end
                local e=self:rotationEquipment();if not e.ready or e.contextKey~=equipment.contextKey then return false end
                for _,c in ipairs(self.catalog) do if words==c.spellCast and g.targetDistance<=c.distance then say(words);return true end end;return false
            end,
            persist=function(record)
                record.safeDiagnostic=self.safeDiagnostic
                if record.state=='stopped' then
                    -- Explicit Stop is not a failed test; do not create a diagnostic file.
                    return nil,'manual_stop_no_log'
                end
                local fullError=record.state~='complete'
                -- Successful runs keep only a small, fixed-name result summary. The full
                -- RAW/rotation event log is written ONLY when an execution fails.
                local file=fullError and artifact('combo_lab_automatic_',recordId) or 'combo_lab_latest_result_v1.json'
                if fullError and a.files.read(file)~=nil then return nil,'record_exists' end
                local payload=record
                if not fullError then
                    payload={schema='combo-lab-result-summary-v1',captureId=record.captureId,
                        state=record.state,reason=record.reason,mode=record.mode,
                        scope=record.scope,winner=record.winner,ranking=record.ranking,
                        testPlan=record.testPlan,measured=record.measured,excluded=record.excluded,required=record.required,
                        estimatedDamage30=record.estimatedDamage30,
                        model={spells=record.model and record.model.spells},
                        uncertainty=record.uncertainty}
                end
                local encoded=a.files.encode(payload);if type(encoded)~='string' then return nil,'encode' end
                if a.files.write(file,encoded)==false then return nil,'write' end
                local readback=a.files.read(file)
                if type(readback)~='string' or readback~=encoded then return nil,'readback_bytes' end
                local ok,decoded=pcall(a.files.decode,readback)
                if not ok or type(decoded)~='table' or decoded.schema~=payload.schema or decoded.captureId~=record.captureId or decoded.state~=record.state then return nil,'readback_decode' end
                if record.winner and (type(decoded.winner)~='table' or decoded.winner.candidate~=record.winner.candidate or type(decoded.winner.order)~='table' or #decoded.winner.order~=#record.winner.order) then return nil,'readback_winner' end
                if record.testPlan and (type(decoded.testPlan)~='table' or decoded.testPlan.completed~=record.testPlan.completed) then return nil,'readback_testplan' end
                return {verified=true,id=recordId,file=file,summary=not fullError,diagnostic=fullError}
            end},{scope=scope,context=experimentContext,captureId=recordId,topN=5,requiredNames=ComboLabPersistence.copyData(self.requiredNames or {}),associationPolicy='controlled_attempt_window_candidate',continuousCalibration=true,attemptIntervalMs=20,pairRepetitions=2,aliasPolicy='catalog_only_v1',tickMs=20})
        if not runner then return nil,err end
        -- Buffs were paused and their timers verified by the pre-start stage.
        -- Never snapshot or suspend them twice; the original OFF states are retained.
        self.configurationProposal=nil;self.automatic=runner;self.active=true
        local started,reason=runner:start(names,mode,true)
        if not started then self.active=false;self.automatic=nil;self:restoreBuffs() end
        return started,reason
    end
    -- Teste automatico: a simulacao nao ordena bem os combos reais (principalmente jutsus extras), entao quem decide e o dano medido no jogo.
    -- Testa o melhor combo ja lembrado, os melhores conjuntos simulados e o vencedor + 1 jutsu extra. O dano real de cada ordem e lembrado
    -- (storage/combo_lab_real_v1.json): ordens ja testadas com os mesmos dados nao sao repetidas e o resultado nunca piora entre execucoes.
    function r:validationInfo() return self.validation and self.validation.text or nil end
    -- progresso do Teste automatico (para a barra): combos medidos / total previsto (inclui as rodadas de refino ainda por vir)
    function r:validationProgress()
        local v=self.validation;if not v then return nil end
        local total,pending=#(v.queue or {}),0
        for _,q in ipairs(v.queue or {}) do if not q.real then pending=pending+1 end end
        local done=total-pending
        local planned=0
        if not v.finished and v.add and (v.round or 0)<2 and (v.horizon or 10000)<=10000 then planned=6*(2-(v.round or 0)) end
        local frac=v.finished and 1 or math.min(0.99,done/math.max(1,total+planned))
        return {finished=v.finished==true,done=done,total=total,fraction=frac,round=v.round or 0}
    end
    function r:validationFinish(...) return self.validationFinishImpl(self,...) end
    local REAL_FILE='combo_lab_real_v1.json'
    local function copyData(v) return ComboLabPersistence.copyData(v) end
    local function realLoad()
        local ok,raw=pcall(a.files.read,REAL_FILE)
        if ok and type(raw)=='string' then
            local good,doc=pcall(a.files.decode,raw)
            if good and type(doc)=='table' and type(doc.entries)=='table' then return doc end
        end
        return {entries={}}
    end
    local function realSave(doc) pcall(function() local enc=a.files.encode(doc);if type(enc)=='string' then a.files.write(REAL_FILE,enc) end end) end
    local function realScore(damage,gap,horizon)
        local excess=math.max(0,gap-700)
        return damage-(damage/horizon)*(0.55*excess+1.80*excess)
    end
    local function startValidationRun(self,order)
        local v=self.validation
        local result=v.result
        local check,reason=self.automatic:testTarget();if not check then return nil,reason end
        local saved=self.automatic;self.automatic=nil
        local oldResults,oldExport=w.results,w.exportResult
        local entry={order=order}
        w.results=function() return {top={entry}} end
        w.exportResult=function() return {spells=result.model.spells,order=order,mode=result.mode} end
        self.sourceRaw=result.raw
        local ok,x,y=pcall(self.startRotation,self,1,1,false,true,false,result.scope.targetText)
        w.results,w.exportResult=oldResults,oldExport
        self.automatic=saved
        if not ok then self:stop('test_failed');return nil,'test_failed' end
        if x then v.running=true end
        return x,y
    end
    local function names(v,order) local t={};for i,id in ipairs(order) do t[i]=v.castOf[id] or tostring(id) end return t end
    local function finishValidation(self,text)
        local v=self.validation;if not v then return end
        v.finished=true;v.running=false;v.text=text
        local result=v.result
        -- ranking final: ordens com dano medido primeiro (melhor nota real), depois o restante da simulacao
        local measured={}
        for _,q in ipairs(v.queue) do if q.real and not q.real.skipped then measured[#measured+1]=q end end
        table.sort(measured,function(x,y) if x.real.score~=y.real.score then return x.real.score>y.real.score end return #x.order<#y.order end)
        if #measured>0 then
            local ranking={}
            for i,q in ipairs(measured) do
                ranking[#ranking+1]={candidate=i,order=copyData(q.order),measured={mean=q.real.damage,count=1,unit='damage',realTest=true},balancedScore=q.real.score,
                    continuity={maxGapMs=q.real.gap,meanMaxGapMs=q.real.gap,longGapMs=0,confirmedCasts=0,thresholdMs=700,source='real_test'},
                    finalist=(i==1),horizonMs=v.horizon,predictedGapMs=q.real.gap,realTested=true,remembered=q.known~=nil,tag=q.tag}
            end
            local have={};for _,rk in ipairs(ranking) do have[table.concat(rk.order,'|')]=true end
            for _,old in ipairs(result.ranking or {}) do if not have[table.concat(old.order,'|')] and #ranking<10 then ranking[#ranking+1]=old end end
            result.ranking=ranking;result.winner=ranking[1];result.estimatedDamage30=nil
            if type(result.measured)=='table' then result.measured.statistics=copyData(ranking[1].measured);result.measured.horizonMs=v.horizon end
            if type(result.continuity)=='table' then result.continuity.winner=copyData(ranking[1].continuity) end
        end
        result.validation={text=text,finished=true}
        if type(ComboLabLog)=='function' then pcall(ComboLabLog,'Teste automatico: '..text) end
    end
    r.validationFinishImpl=finishValidation
    local function nextIndex(v)
        for i=1,#v.queue do local q=v.queue[i];if not q.real then return i end end
    end
    local function beginNext(self)
        local v=self.validation
        local i=nextIndex(v)
        if not i and v.add and (v.round or 0)<2 and v.horizon<=10000 then
            -- Refino no jogo: variacoes do melhor combo medido (mover o ultimo jutsu para cima, trocar vizinhos). Ate 6 novas por rodada, 2 rodadas.
            v.round=(v.round or 0)+1
            local best;local bs=-math.huge
            for _,q in ipairs(v.queue) do if q.real and not q.real.skipped and q.real.score>bs then best=q;bs=q.real.score end end
            if best then
                local o,n=best.order,#best.order
                local cand={}
                local function copyOrder() local c={};for k,x in ipairs(o) do c[k]=x end return c end
                if n>=3 then for p=n-1,1,-1 do local c=copyOrder();local last=table.remove(c,n);table.insert(c,p,last);cand[#cand+1]=c end end
                for k=1,n-1 do local c=copyOrder();c[k],c[k+1]=c[k+1],c[k];cand[#cand+1]=c end
                local added=0
                for _,c in ipairs(cand) do if added<6 and v.add(c,'refino '..v.round,best.predGap) then local q=v.queue[#v.queue];if not q.real then added=added+1 end end end
                if type(ComboLabLog)=='function' then pcall(ComboLabLog,'Teste automatico: refino rodada '..v.round..' em cima de '..table.concat(names(v,best.order),' > ')..' | '..added..' novos para testar') end
                i=nextIndex(v)
            end
        end
        if not i then
            local best=v.queue[1];local bestScore=-math.huge
            for _,q in ipairs(v.queue) do if q.real and not q.real.skipped and q.real.score>bestScore then best=q;bestScore=q.real.score end end
            local list=table.concat(names(v,best.order),' > ')
            return finishValidation(self,string.format('concluido (%d combos; %d testados agora). Melhor no jogo: %.0f de dano, maior pausa %.2fs.',#v.queue,v.ran,best.real.damage,best.real.gap/1000))
        end
        v.cur=i
        local q=v.queue[i]
        v.text=string.format('Teste automatico: combo %d de %d (%s)...',i,#v.queue,q.tag or '')
        local ok,why=startValidationRun(self,q.order)
        if not ok then return finishValidation(self,'Teste automatico interrompido: '..tostring(why)..'. Os combos ja medidos foram considerados.') end
    end
    function r:validationStep()
        local v=self.validation;if not v or v.finished then return end
        if v.waiting then
            if a.clock()<(v.nextAt or 0) then return end
            v.waiting=nil;return beginNext(self)
        end
        if not v.running or self.active then return end
        v.running=false
        local rec=self.rotation and self.rotation:result()
        local run=rec and rec.runs and rec.runs[1]
        if not run or not run.complete then return finishValidation(self,'Teste automatico interrompido ('..tostring(rec and rec.reason or 'sem resultado')..'). Os combos ja medidos foram considerados.') end
        local q=v.queue[v.cur]
        local horizon=tonumber(run.observedMs) or v.horizon
        local prev,maxGap=0,0
        for _,cast in ipairs(run.casts or {}) do
            local tm=cast.confirmedAtMs and (cast.confirmedAtMs-run.startedAtMs)
            if tm and tm>=prev and tm<horizon and cast.outcome=='confirmed' then maxGap=math.max(maxGap,tm-prev);prev=tm end
        end
        maxGap=math.max(maxGap,horizon-prev)
        local damage=tonumber(run.candidateDamage) or 0
        v.ran=v.ran+1
        local score=realScore(damage,maxGap,v.horizon)
        local line=string.format('%s: dano %.0f, maior pausa %.2fs',table.concat(names(v,q.order),' > '),damage,maxGap/1000)
        -- pico de lag isolado (pausa muito acima do previsto): repete uma vez e fica com a melhor medida
        local limit=math.max((q.predGap or 700)*1.5,(q.predGap or 700)+300)
        if maxGap>limit and not q.retried then
            q.retried=true;q.first={damage=damage,gap=maxGap,score=score}
            if type(ComboLabLog)=='function' then pcall(ComboLabLog,'Teste automatico '..line..' -> pausa fora do normal, repetindo') end
            v.waiting=true;v.nextAt=a.clock()+500;v.text='Pausa fora do normal (lag?). Repetindo este combo...'
            return
        end
        if q.first and q.first.score>score then damage,maxGap,score=q.first.damage,q.first.gap,q.first.score end
        q.real={damage=damage,gap=maxGap,score=score}
        if type(ComboLabLog)=='function' then pcall(ComboLabLog,'Teste automatico '..line..' -> nota real '..math.floor(score)) end
        -- lembra o resultado real (mesmos dados de jutsus => mesmo resultado)
        local doc=realLoad();local kept={}
        for _,e in ipairs(doc.entries) do if not (e.character==a.scope.character and e.mode==v.result.mode and e.fp==q.fp) then kept[#kept+1]=e end end
        kept[#kept+1]={character=a.scope.character,mode=v.result.mode,fp=q.fp,names=names(v,q.order),damage=damage,gap=maxGap,score=score,at=os.date('%d/%m %H:%M')}
        while #kept>300 do table.remove(kept,1) end
        doc.entries=kept;realSave(doc)
        v.waiting=true;v.nextAt=a.clock()+500
    end
    function r:testAutomaticTarget(explicit)
        if explicit~=true then return nil,'explicit_consent_required' end
        local result,why=self:automaticResult();if not result then return nil,why end
        if self.active then return nil,'trial_active' end
        if type(result.ranking)~='table' or #result.ranking==0 then return nil,'result_insufficient' end
        local check,reason=self.automatic:testTarget();if not check then if type(ComboLabLog)=='function' then pcall(ComboLabLog,'Teste automatico nao iniciou: '..tostring(reason)) end;return nil,reason end
        local spells=result.model.spells
        local byId,castOf,idOf={}, {}, {}
        for _,s in ipairs(spells) do byId[s.id]=s;castOf[s.id]=tostring(s.spellCast);idOf[tostring(s.spellCast)]=s.id end
        local v={result=result,castOf=castOf,queue={},ran=0,horizon=result.mode=='DPS60' and 60000 or 10000}
        local function fpOf(order)
            local p={}
            for i,id in ipairs(order) do local s=byId[id];p[i]=castOf[id]..':'..math.floor((s.damageMean or 0)/5000+0.5)..':'..math.floor((s.cooldownMs or 0)/100+0.5) end
            return result.mode..'#'..table.concat(p,'|')
        end
        local doc=realLoad()
        local function known(order)
            local f=fpOf(order)
            for _,e in ipairs(doc.entries) do if e.character==a.scope.character and e.fp==f then return e end end
        end
        local seen={}
        -- jutsus OBRIGATORIOS do ensaio (marcados na lista): combo sem eles nao entra no teste
        local requiredIds={}
        for _,name in ipairs(result.required or {}) do if idOf[tostring(name)] then requiredIds[#requiredIds+1]=idOf[tostring(name)] end end
        local function hasRequired(order)
            local have={};for _,id in ipairs(order) do have[id]=true end
            for _,id in ipairs(requiredIds) do if not have[id] then return false end end
            return true
        end
        local function add(order,tag,predGap)
            if not hasRequired(order) then return false end
            local k=table.concat(order,'|');if seen[k] then return false end;seen[k]=true
            local q={order=copyData(order),tag=tag,predGap=predGap,fp=fpOf(order)}
            local e=known(order)
            if e then q.known=e;q.real={damage=e.damage,gap=e.gap,score=e.score} end
            v.queue[#v.queue+1]=q
            return true
        end
        v.add=add
        -- 1) melhor combo ja medido antes que ainda vale para estes dados
        do
            local best
            for _,e in ipairs(doc.entries) do
                if e.character==a.scope.character and type(e.names)=='table' and type(e.fp)=='string' and e.fp:sub(1,#result.mode+1)==result.mode..'#' then
                    local ids,ok={},true
                    for _,n in ipairs(e.names) do if idOf[n] then ids[#ids+1]=idOf[n] else ok=false end end
                    if ok and #ids>0 and fpOf(ids)==e.fp and (not best or e.score>best.score) then best={score=e.score,ids=ids} end
                end
            end
            if best then add(best.ids,'melhor ja medido',nil) end
        end
        -- 1b) os 2 melhores vencedores do historico do Lab (medidos em ensaios anteriores) que ainda usam so jutsus desta lista
        do
            local list={}
            local okr,raw=pcall(a.files.read,'combo_lab_historico_ui.json')
            if okr and type(raw)=='string' then
                local g,hd=pcall(a.files.decode,raw)
                if g and type(hd)=='table' and type(hd.entries)=='table' then
                    for _,e in ipairs(hd.entries) do
                        if e.character==a.scope.character and e.mode==result.mode and type(e.names)=='string' then
                            local ids,ok2={},true
                            for n in (e.names..' > '):gmatch('(.-) > ') do if idOf[n] then ids[#ids+1]=idOf[n] else ok2=false end end
                            if ok2 and #ids>0 then list[#list+1]={ids=ids,mean=tonumber(e.mean) or 0} end
                        end
                    end
                end
            end
            table.sort(list,function(x,y) return x.mean>y.mean end)
            for i=1,math.min(2,#list) do add(list[i].ids,'historico',nil) end
        end
        -- 2) melhores CONJUNTOS simulados (um por conjunto, ate 2)
        do
            local sets,count={},0
            for _,entry in ipairs(result.ranking) do
                local k={};for i,id in ipairs(entry.order) do k[i]=castOf[id] or tostring(id) end table.sort(k)
                local sk=table.concat(k,'|')
                if not sets[sk] and count<2 then sets[sk]=true;count=count+1;add(entry.order,'simulado',entry.predictedGapMs) end
            end
        end
        -- 3) vencedor simulado + 1 jutsu extra (ate 3): a simulacao subestima o ganho de extras (efeitos que o dano medido sozinho
        --    nao mostra), so o jogo mostra. Os extras vem da analise "fora do combo" do ensaio (ordenados pelo ganho simulado, ja na
        --    MELHOR posicao); a versao com o extra no fim tambem entra para o melhor deles. Sem a analise (resultado antigo): extras
        --    por dano/recarga, no fim, como antes.
        do
            local base=result.ranking[1].order
            local inOrder={};for _,id in ipairs(base) do inOrder[id]=true end
            local analysis=type(result.excluded)=='table' and result.excluded or {}
            if #analysis>0 then
                local added=0
                for _,e in ipairs(analysis) do
                    if added>=3 then break end
                    if type(e.order)=='table' and #e.order>0 then
                        local ok=true;for _,id in ipairs(e.order) do if not byId[id] then ok=false end end
                        if ok and add(copyData(e.order),'com extra (melhor posicao): '..tostring(e.name),result.ranking[1].predictedGapMs) then added=added+1 end
                    end
                end
                local first=analysis[1]
                if first and first.id and byId[first.id] and not inOrder[first.id] then
                    local o=copyData(base);o[#o+1]=first.id;add(o,'com extra no fim: '..tostring(first.name),result.ranking[1].predictedGapMs)
                end
            else
                local extras={};for _,s in ipairs(spells) do if not inOrder[s.id] then extras[#extras+1]=s end end
                table.sort(extras,function(x,y)
                    local dx=(x.damageMean or 0)/math.max(1,x.cooldownMs or 1);local dy=(y.damageMean or 0)/math.max(1,y.cooldownMs or 1)
                    if dx~=dy then return dx>dy end return tostring(x.spellCast)<tostring(y.spellCast) end)
                for i=1,math.min(3,#extras) do
                    local o=copyData(base);o[#o+1]=extras[i].id;add(o,'com extra: '..tostring(extras[i].spellCast),result.ranking[1].predictedGapMs)
                end
            end
        end
        -- limite de rodadas novas (cada uma dura ~15 s no Burst10)
        local maxRuns=result.mode=='DPS60' and 5 or 10
        local runs,remembered=0,0
        for _,q in ipairs(v.queue) do
            if q.real then remembered=remembered+1
            else runs=runs+1;if runs>maxRuns then q.real={damage=0,gap=99999,score=-1,skipped=true} end end
        end
        v.text=string.format('Teste automatico: %d combos (%d ja medidos antes, %d a testar agora)...',#v.queue,remembered,math.min(runs,maxRuns))
        self.validation=v
        if type(ComboLabLog)=='function' then pcall(ComboLabLog,'Teste automatico iniciado: '..#v.queue..' combos ('..remembered..' ja medidos, '..math.min(runs,maxRuns)..' a testar)');for qi,q in ipairs(v.queue) do pcall(ComboLabLog,'  fila',qi,q.tag or '',table.concat(names(v,q.order),' > '),q.real and ('| ja medido '..math.floor(q.real.damage)) or '') end end
        local i=nextIndex(v)
        if not i then finishValidation(self,'todos os combos ja tinham medida salva.');return true end
        v.cur=i
        local ok,x=startValidationRun(self,v.queue[i].order)
        if not ok then local why2=x;self.validation=nil;return nil,why2 end
        return ok
    end
    -- Configuration approval is not evidence; this path never arms the executor.
    local bridge
    local function configuration()
        if bridge then return bridge end
        if not a.configurationAdapter then return nil,'adapter_configuracao_indisponivel' end
        local why;bridge,why=ComboLabBridge.new(ComboLabCore,a.configurationAdapter(r),{scope=a.scope})
        return bridge,why
    end
    function r:applicationGate() return nil,'Executor automatico bloqueado: exige validacao real; aplicar configuracao experimental e separado.' end
    function r:prepareConfiguration(rank)
        if self.active or self.configurationUnknown then return nil,'Pare o ensaio; estado deve ser conhecido' end
        local b,why=configuration();if not b then return nil,why end
        local candidate,err;if self.automatic then candidate,err=self:automaticCandidate() else candidate,err=w:exportResult(rank) end;if not candidate then return nil,err end
        if not a.sameScope() or not self.native then return nil,'native_scope' end
        self.selected=true
        local ok,off=pcall(self.native.release);if not ok or off~=true then return nil,'combo_off_unverified' end
        local profile=a.configurationRead()
        if type(profile)~='table' or type(profile.comboSpells)~='table' then return nil,'native_profile' end
        local included={};for _,sid in ipairs(candidate.order) do included[sid]=true end
        for _,spell in ipairs(candidate.spells) do
            if included[spell.id] then
                local index
                for i,row in ipairs(profile.comboSpells) do
                    if row.spellCast==spell.spellCast or row.orangeSpell==spell.orangeSpell then
                        if index or row.spellCast~=spell.spellCast or row.orangeSpell~=spell.orangeSpell then return nil,'duplicate_or_inexact_mapping' end
                        index=i
                    end
                end
                if index then
                    spell.sourceIndex=index
                else
                    spell.sourceIndex=nil
                end
            end
        end
        candidate.rotationScope=ComboLabPersistence.copyData(a.scope)
        local proposal,reason=b.prepare(candidate,id('config-'));self.configurationProposal=proposal
        -- Preparacao nao e um teste em andamento; nao sequestrar o bot nativo.
        self.selected=false
        return proposal,reason
    end
    local function transaction(self,fn)
        self.selected=true;self.editing=true
        local ok,result,why=pcall(fn)
        self.editing=false
        if not ok then self.configurationUnknown=true;return nil,'configuration_unknown' end
        if bridge and bridge.status().uncertain then self.configurationUnknown=true end
        if result and result.uiRefreshed~=true then self.configurationUnknown=true end
        return result,why
    end
    function r:applyConfiguration(proposalId,explicit)
        local b,why=configuration();if not b then return nil,why end
        if self.active or self.configurationUnknown or not a.sameScope() then return nil,'unsafe' end
        if explicit~=true or not self.configurationProposal or self.configurationProposal.id~=proposalId then return nil,'confirmation_required' end
        local result,err=transaction(self,function() return b.apply(proposalId,true,{proposalId=proposalId,experimentalConfigurationApproved=true}) end)
        if result then self.lastConfigurationBackup=proposalId;self.configurationProposal=nil;if ComboLabAppliedCombo then ComboLabAppliedCombo.invalidate('applied') end end
        if not self.configurationUnknown then self.selected=false end
        return result,err
    end
    function r:restoreConfiguration(explicit)
        if explicit~=true then return nil,'confirmation_required' end
        if not self.lastConfigurationBackup then return nil,'backup_id_missing' end
        local b,why=configuration();if not b then return nil,why end
        if not self.native then return nil,'native_hook_missing' end
        self.selected=true
        local ok,off=pcall(self.native.release);if not ok or off~=true then return nil,'combo_off_unverified' end
        local result,err=transaction(self,function() return b.restore(self.lastConfigurationBackup,true) end)
        if result then self.lastConfigurationBackup=nil end
        if not self.configurationUnknown then self.selected=false end
        return result,err
    end
    return r
end
ComboLabRuntimeModule=R
return R
