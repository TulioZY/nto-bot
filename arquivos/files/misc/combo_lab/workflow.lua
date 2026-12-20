-- Pure staging controller. Adapters, not this module, own IO/timers/game calls.
local W={VERSION='1.0.0'}
function W.new(d,scope)
    if type(d)~='table' then return nil,'dependencies_required' end
    local P,M,C,T=d.persistence,d.measurements,d.core,d.trials
    if not P or not M or not C or not T then return nil,'dependencies_required' end
    local history,why=P.history(d.files,scope,M);if not history then return nil,why end
    local build,e=M.new({evidence=d.evidence,lookupCooldown=d.lookupCooldown});if not build then return nil,e end
    local copy,equal=P.copyData,P.equalData
    local s=copy(scope)
    local w={state='idle'}
    local record,model,job,runner,trialOptions,trialCatalog,trialSaved
    local function busy() return (runner and runner.armed) or (job and not job.done) end
    function w:processRaw(raw,catalog,options)
        if busy() then return nil,'busy' end
        local input,err=copy({raw=raw,catalog=catalog,options=options});if not input then return nil,err end
        if type(input.raw)~='table' or not equal(input.raw.scope,s) then return nil,'scope_mismatch' end
        local doc,reason=build:build(input.raw,input.catalog,input.options);if not doc then return nil,reason end
        record={schema='combo-lab-workflow-record-v1',version=1,scope=copy(s),context=copy(doc.context),captureId=doc.captureId,
            measurements=doc,raw=input.raw,catalog=input.catalog,buildOptions=input.options,validated=false,canExecute=false}
        model=nil;job=nil;self.state='measured';return copy(doc)
    end
    function w:save(id)
        if not record then return nil,'no_measurements' end
        local out=copy(record);out.id=id
        local receipt,err=history:save(out);if not receipt then self.saveError=err;return nil,err end
        self.saveError=nil;self.lastSaved=receipt;return copy(receipt)
    end
    -- Replay historical declarations to verify observations, then build current configuration.
    -- Protocols require host re-attestation on reload, not booleans from JSON.
    function w:load(id,context)
        if busy() then return nil,'busy' end
        local stored,err=history:load(id,context);if not stored then return nil,err end
        if not stored.raw or not stored.catalog or not stored.buildOptions then return nil,'rebuild_source_missing' end
        local opts=copy(stored.buildOptions)
        if (opts.controlledProtocols and #opts.controlledProtocols>0) or (opts.periodicTrials and #opts.periodicTrials>0) then
            if type(d.authorizeProtocols)~='function' then return nil,'protocol_reattestation_required' end
            local ok,approved=pcall(d.authorizeProtocols,copy(stored));if not ok or approved~=true then return nil,'protocol_reattestation_required' end
        end
        local historicalLookup
        -- Legacy records omit whether lookup was supplied: infer it from its normalized output.
        for id,m in pairs(stored.measurements.catalog) do
            for _,cd in ipairs(m.cooldowns) do if cd.kind=='configured' then historicalLookup=true end end
            for _,warning in ipairs(stored.measurements.warnings) do
                if warning=='configured_cooldown_unavailable:'..id then historicalLookup=true end
            end
        end
        local historicBuilder=M.new({evidence=d.evidence,lookupCooldown=historicalLookup and function(id)
            for _,cd in ipairs(stored.measurements.catalog[id].cooldowns) do
                if cd.kind=='configured' then return copy(cd) end
            end
        end or nil})
        local historical,reason=historicBuilder:build(stored.raw,stored.catalog,opts);if not historical then return nil,reason end
        local oldPolicy=stored.measurements.damagePolicy or 'legacy-unfiltered-or-unspecified'
        local policyChanged=oldPolicy~=historical.damagePolicy
        -- Known filter migration rebuilds RAW; historical declarations are not authenticated.
        if policyChanged and not (oldPolicy=='legacy-unfiltered-or-unspecified' and historical.damagePolicy=='individual-hit-min-100-v1') then return nil,'unsupported_damage_policy_migration' end
        if not policyChanged and not equal(historical,stored.measurements) then return nil,'measurements_changed_or_tampered' end
        local rebuilt,reason=build:build(stored.raw,stored.catalog,opts);if not rebuilt then return nil,reason end
        record=stored
        if policyChanged then
            record.policyHistory=record.policyHistory or {}
            -- Original immutable artifact is authoritative history. Retain compact summaries here
            -- rather than duplicate all associations/RAW and exceed persistence copy limits.
            local previous=copy(stored.measurements)
            for _,m in pairs(previous.catalog) do m.associations=nil;m.confirmations=nil end
            previous.unmatchedDamage=nil;previous.ignoredSmallHits=nil
            record.policyHistory[#record.policyHistory+1]={recordId=id,fromPolicy=oldPolicy,toPolicy=rebuilt.damagePolicy,
                measurements=previous,originalArtifactPreserved=true,trust='historical_declaration_not_authenticated',reason='reanalyzed_original_raw_no_legacy_averages'}
        end
        record.configurationHistory=record.configurationHistory or {}
        if not equal(rebuilt,historical) then
            local configuration={}
            for spellId,m in pairs(historical.catalog) do
                configuration[spellId]={}
                for _,cd in ipairs(m.cooldowns) do
                    if cd.kind=='configured' then configuration[spellId][#configuration[spellId]+1]=copy(cd) end
                end
            end
            record.configurationHistory[#record.configurationHistory+1]={recordId=id,configuredCooldowns=configuration,
                trust='historical_declaration_not_authenticated'}
        end
        record.measurements=rebuilt;record.results=nil;record.scenario=nil;record.mode=nil;record.searchOptions=nil
        model=nil;job=nil;self.state='measured';return copy(rebuilt)
    end
    function w:scenario(request)
        if busy() then return nil,'busy' end
        if not record then return nil,'no_measurements' end
        local m,err=M.exploratoryModel(record.measurements,request);if not m then return nil,err end
        model=m;job=nil;record.scenario=copy(request);record.results=nil;self.state='scenario';return copy(m)
    end
    function w:optimize(mode,options)
        if busy() then return nil,'busy' end
        if not model then return nil,'explicit_scenario_required' end
        local o,err=copy(options or {});if not o then return nil,err end
        -- Timing belongs to the explicit scenario; search may not silently override it.
        for k,v in pairs(model.options) do if o[k]~=nil and o[k]~=v then return nil,'scenario_timing_conflict' end;o[k]=v end
        job=C.optimize(model.spells,mode,o)
        if job.errors then return nil,copy(job.errors) end
        record.mode=mode;record.searchOptions=o;record.results=nil;self.state='optimizing';return true
    end
    local function results()
        local out={mode=record.mode,exploratory=true,validated=false,canExecute=false,assumptions=copy(model.assumptions),warnings=copy(model.warnings),
            top={},discards=copy(job.discards),discardCount=job.discardCount,searchComplete=job.searchComplete,truncated=job.truncated,cancelled=job.cancelled,
            searchMethod=job.searchMethod,workUnits=job.workUnits,baseline={available=false,reason='legacy_executor_equivalence_not_established'}}
        local names={};for _,x in ipairs(model.spells) do names[x.id]=x.orangeSpell end
        for _,r in ipairs(job.top or {}) do
            local item=copy(r);item.names={};item.exclusions={};local included={}
            for _,id in ipairs(r.order) do included[id]=true;item.names[#item.names+1]=names[id] end
            for _,x in ipairs(model.spells) do if not included[x.id] then item.exclusions[#item.exclusions+1]={id=x.id,name=names[x.id],reason='not_in_ranked_subset',detail='Subset ranked under this scenario; not proof of individual harm'} end end
            item.justification=record.mode=='Burst10' and 'damage10_then_damage60_and_postOpeningDps; configured tolerance/gap tie-breaks' or 'damage60_then_postOpeningDps_and_damage10; configured tolerance/gap tie-breaks'
            out.top[#out.top+1]=item
        end
        return out
    end
    function w:step(budget)
        if not job then return nil,'no_search' end
        if not job.done then job:step(budget or 100) end
        if job.errors then self.state='error';return nil,copy(job.errors) end
        if job.done then record.results=results();self.state=job.cancelled and 'cancelled' or 'results';return copy(record.results) end
        return {done=false,workUnits=job.workUnits}
    end
    function w:cancel()
        if job and not job.done then job:cancel();return self:step() end
        return nil,'no_active_search'
    end
    function w:exportResult(rank)
        if not record or not record.results or not model then return nil,'no_results' end
        local selected=record.results.top[rank or 1];if not selected then return nil,'invalid_rank' end
        return {spells=copy(model.spells),order=copy(selected.order),evidenceValidated=false,exploratory=true,canExecute=false,
            mode=record.mode,scope=copy(s),context=copy(record.context),captureId=record.captureId,metrics=copy(selected),assumptions=copy(model.assumptions)}
    end
    local function finishTrial()
        if not runner or runner.armed or trialSaved then return end
        trialSaved=true
        if not runner.raw then w.state='trial_failed';return end
        local doc,err=w:processRaw(runner.raw,trialCatalog,trialOptions.measurements)
        if not doc then w.state='trial_failed';w.saveError=err;return end
        record.trial={status=runner:status(),attempts=copy(runner.attempts),rounds=copy(runner.rounds),
            warning='operational_confirmation_intervals_not_individual_cooldowns'}
        local receipt,why=w:save(trialOptions.recordId)
        w.state=receipt and 'trial_saved' or 'trial_unsaved';w.saveError=why
    end
    function w:startTrials(explicit,catalog,options)
        if busy() then return nil,'busy' end
        if explicit~=true then return nil,'explicit_start_required' end
        local input,err=copy({catalog=catalog,options=options});if not input then return nil,err end
        if type(input.options)~='table' or type(input.options.recordId)~='string' or type(input.options.measurements)~='table' then return nil,'trial_save_metadata_required' end
        -- Validate measurement/save metadata before allowing the first real cast.
        if #input.options.recordId==0 or #input.options.recordId>40 then return nil,'invalid_trial_record_id' end
        local probe,reason=build:build({schema='combo-lab-raw-v2',scope=s,events={},startedClockMs=0},input.catalog,input.options.measurements)
        if not probe then return nil,reason end
        local a={};for k,v in pairs(d.trialAdapters or {}) do a[k]=v end;a.evidence=d.evidence
        local r,why=T.new(a,input.catalog,input.options.timing);if not r then return nil,why end
        trialOptions=input.options;trialCatalog=input.catalog;trialSaved=false;runner=r;job=nil
        self.state='trial';local ok,reason=runner:start(true,s);if not ok then finishTrial();return nil,reason end
        return true
    end
    function w:tickTrials() if not runner then return nil,'no_trial' end;local a,b=runner:tick();finishTrial();return a,b end
    function w:event(event) if not runner then return nil,'no_trial' end;local a,b=runner:event(event);finishTrial();return a,b end
    function w:stopTrials(reason) if not runner then return nil,'no_trial' end;runner:stop(reason);finishTrial();return runner:status() end
    function w:status()
        return {state=self.state,trial=runner and runner:status(),search=job and {done=job.done,workUnits=job.workUnits},
            saveError=self.saveError,lastSaved=copy(self.lastSaved),captureId=record and record.captureId,canExecute=false}
    end
    function w:measurements() return record and copy(record.measurements) end
    function w:results() return record and copy(record.results) end
    return w
end
ComboLabWorkflow=W
return W
