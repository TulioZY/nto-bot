ComboLabUI = {}
local U=ComboLabUI
local BLOCK='TREINO BLOQUEADO: dano causado/atribuicao nao demonstrados; identidade de equipamento e slots nao provados. Nenhum cast/item.'
local function trim(v) return type(v)=='string' and v:match('^%s*(.-)%s*$') or '' end
local function normalize(v) return trim(v):lower() end
local function finite(n) return type(n)=='number' and n==n and n>=0 and n<math.huge end
local function snapshot(v,depth)
  depth=depth or 0;if depth>8 then return nil end
  if type(v)=='string' or type(v)=='boolean' or (type(v)=='number' and finite(v)) then return v end
  if type(v)~='table' or (type(getmetatable)=='function' and getmetatable(v)) then return nil end
  local out={};local n=0;for k,x in pairs(v) do
    if type(k)=='string' or type(k)=='number' then n=n+1;if n>256 then break end;out[k]=snapshot(x,depth+1) end
  end;return out
end
function U.new(a)
  local s={data={scope=a.scope,mode='Burst10',candidates={},limits={}},raw={},observations={},active=false,message='Cadastre jutsus; capture suas falas manualmente.',selected=1,page='Jutsus'}
  function s:notice(t) self.message=t;if self.window then self.window.status:setText(t) end end
  function s:invalidate() self.analysis=nil;self.confirmation=nil;self.cyclicRank=nil;self.validated=nil;self.result=nil;self.selected=1;if self.job then self.job:cancel();self.job=nil end end
  function s:add(cast,orange,distance)
    cast=trim(cast);orange=trim(orange);if orange=='' then orange=cast end
    distance=tonumber(distance)
    if type(cast)~='string' or cast:match('^%s*$') or #cast>200 or type(orange)~='string' or orange:match('^%s*$') or #orange>200 or not finite(distance) or #self.data.candidates>=30 then self:notice('Campos invalidos; maximo 30 candidatos');return false end
    local id=1;local used={};for _,c in ipairs(self.data.candidates) do used[c.id]=true end;while used[tostring(id)] do id=id+1 end
    self.data.candidates[#self.data.candidates+1]={id=tostring(id),spellCast=cast,orangeSpell=orange,distance=distance};self:invalidate();self:render();return true
  end
  function s:remove(index) if self.data.candidates[index] then table.remove(self.data.candidates,index);self:invalidate();self:render() end end
  function s:setLimits(idle,gap)
    local limits={};for k,v in pairs({maxIdleMs=idle,maxGapMs=gap}) do if v~='' then local n=tonumber(v);if not finite(n) then self:notice('Limites devem ser ms >= 0; vazio = sem filtro');return false end;limits[k]=n end end
    self.data.limits=limits;self:invalidate();return true
  end
  function s:save() if not a.persistence then self:notice('Persistencia indisponivel');return false end;local ok,msg=a.persistence:save(self.data);self:notice(msg);return ok end
  function s:load() if not a.persistence then return false end;local d,msg=a.persistence:load();if d then self:stop();self.data=d;self:invalidate();self:render();self:notice('Preparacao carregada; desarmado');return true end;self:notice(msg);return false end
  function s:observeContext()
    if type(a.observeContext)~='function' then return nil end
    local ok,v=pcall(a.observeContext);if ok then return snapshot(v) end
  end
  function s:fixTarget()
    if self.active then self:notice('Pare a coleta antes de escolher outro alvo.');return false end
    local ok,t=pcall(a.target);if not ok or type(t)~='table' or trim(t.name)=='' then self:notice('Selecione um alvo no jogo primeiro. Coleta passiva funciona sem alvo.');return false end
    self.target=snapshot(t);self.analysis=nil;self:render();self:notice('Alvo escolhido: '..t.name..' (filtro textual, nao prova de dano)');return true
  end
  function s:checkTarget()
    if not self.captureTarget or self.targetChanged then return end
    local ok,t=pcall(a.target)
    if not ok or type(t)~='table' or t.id~=self.captureTarget.id or t.name~=self.captureTarget.name then
      self.targetChanged=true;self.target=nil
      self:notice('Alvo mudou ou foi perdido. Selecao invalidada; registro preservado.')
    end
  end
  function s:rawDocument()
    if self.loadedRaw then return self.loadedRaw end
    return {schema='combo-lab-raw-v2',scope=self.captureScope or snapshot(a.scope),validated=false,
      startedClockMs=self.started,capturedAtUnix=self.capturedAtUnix,durationSeconds=self.durationSeconds,
      eventLimit=self.limit,cooldownsOptIn=self.cooldowns,events=self.raw,
      diagnostics={start=self.contextStart,finish=self.contextEnd,targetStart=self.captureTarget,targetChanged=self.targetChanged or false}}
  end
  function s:analyzeRaw(raw,candidates,target)
    self.analysis=nil;self:invalidate()
    if not a.evidence or type(a.evidence.analyze)~='function' then self:notice('Analise indisponivel: modulo de evidencias nao carregado. Registro preservado.');self:render();return false end
    local ok,result=pcall(a.evidence.analyze,raw,candidates or self.data.candidates,{targetText=target and target.name or nil})
    if not ok or type(result)~='table' or not result.ok then self:notice('Nao foi possivel analisar: confira formato RAW, personagem e aliases cadastrados.');self:render();return false end
    self.analysis=result;self.analysisCandidates=snapshot(candidates or self.data.candidates)
    self:notice('Registro analisado. Associacoes por tempo nao comprovam dano do jutsu.');self:render();return true
  end
  function s:analyzeSaved()
    if self.active then self:notice('Pare e salve a coleta atual antes de abrir o registro salvo.');return false end
    if not a.persistence or type(a.persistence.loadRaw)~='function' then self:notice('Leitura de registro salvo indisponivel.');return false end
    local ok,raw=pcall(a.persistence.loadRaw,a.persistence)
    if not ok or type(raw)~='table' then self:notice('Nao foi possivel abrir o registro salvo. Salve uma coleta primeiro ou confira o arquivo RAW.');return false end
    local priorChanged=self.targetChanged
    self.targetChanged=type(raw.diagnostics)=='table' and raw.diagnostics.targetChanged==true or false
    local success=self:analyzeRaw(raw,self.data.candidates,self.target)
    if not success then self.targetChanged=priorChanged end
    if success then self.loadedRaw=raw;self.raw=raw.events;self.observations={};self.captureCandidates=nil;self:showPage('Resultados');self:render() end
    return success
  end
  function s:evidenceReport()
    local r=self.analysis;if not r then return 'Sem analise ainda. Colete manualmente ou analise um registro salvo.\nCooldown ainda nao medido. Dano/DPS: N/D (nao comprovados).' end
    local c=r.counts;local lines={'Dano observado associado por tempo - NAO COMPROVADO.',
      'Contaminacao / sinais misturados: '..c.unmatchedDamage..' danos sem associacao; '..c.unknownOwnSpells..' falas desconhecidas; '..c.duplicateEvents..' duplicatas; '..c.invalidEvents..' eventos invalidos.',
      'Avisos de ambiguidade/qualidade: '..math.max(0,#r.warnings-2)..' (associacao temporal nunca prova causalidade).',
      'Cooldown ainda nao medido. Intervalos manuais nao medem cooldown. DPS: N/D.'}
    if self.targetChanged then lines[#lines+1]='ATENCAO: alvo mudou/perdido durante a coleta; selecao invalidada.' end
    for _,candidate in ipairs(self.analysisCandidates or {}) do
      local v=r.spells[candidate.id];if v then
        local d=v.candidateDamage
        local intervals=r.intervals[candidate.id]
        local observed={}
        for _,ms in ipairs(intervals and intervals.observedMs or {}) do observed[#observed+1]=tostring(ms) end
        if #observed>0 then lines[#lines+1]='Intervalos observados (ms, nao CD): '..table.concat(observed,', ') end
        lines[#lines+1]=(candidate.spellCast or candidate.name or candidate.id)..': '..d.count..' usos com dano candidato associado por tempo.'
        lines[#lines+1]='Candidato NAO COMPROVADO: media '..(d.mean and string.format('%.2f',d.mean) or 'N/D')..' / min '..tostring(d.min or 'N/D')..' / max '..tostring(d.max or 'N/D')
      end
    end
    return table.concat(lines,'\n')
  end
  function s:start()
    if not a.runtime then self:notice(BLOCK);return false end
    self:stop(true);local ok,why=a.runtime:start(self.data.candidates)
    self.trialSource=ok==true;self:notice(ok and 'Ensaio individual iniciado; maos vazias, HP100%; correlacao NAO comprovada.' or tostring(why));return ok
  end
  function s:simulate()
    if not a.runtime then return false end
    local ok,why=a.runtime:simulate(self:rawDocument(),self.data.candidates,self.data.mode,self.data.limits,self.trialSource)
    self:notice(ok and 'HIPOTESES: CDconfig; lock/tick100ms; delay/latencia0. Exploratorio, NAO validado.' or tostring(why));return ok
  end
  function s:runRotation(topN,cyclic)
    if not a.runtime or self.active then self:notice('Pare a captura antes do ensaio');return false end
    if cyclic and self.cyclicRank~=self.selected then self.cyclicRank=self.selected;self:notice('Confirme Ciclico novamente: experimental, 60 segundos, maximo 600 casts. Sem selo de validacao.');return false end
    local consent=cyclic and self.cyclicRank==self.selected;self.cyclicRank=nil
    local label=self.window and self.window.damageTarget and self.window.damageTarget:getText() or nil
    local ok,why=a.runtime:startRotation(self.selected,topN,cyclic,true,consent,label)
    self:notice(ok and 'Ensaio experimental armado; warmup/CDconfig; Combo legado isolado OFF.' or tostring(why));self:render();return ok
  end
  function s:rotationReport()
    if not a.runtime then return '' end
    local status=a.runtime:rotationStatus();if not status then return '' end
    local record=a.runtime:rotationResult()
    local text='\nENSAIO: '..status.state..' | casts '..status.casts..' | '..tostring(status.reason or '')
    if record then
      text=text..'\nRestore OFF: '..tostring(record.restore and record.restore.ok)..' | salvo/readback: '..tostring(record.persistence and record.persistence.ok)..' | ID '..tostring(record.persistence and record.persistence.receipt and record.persistence.receipt.id or 'nao salvo')
      for _,run in ipairs(record.runs) do text=text..'\nRun '..run.index..': '..run.status..' | observado '..run.observedMs..'ms | dano candidato '..run.observedCandidateDamage end
      text=text..'\nComparacao apenas completos: '..tostring(record.comparison and record.comparison.comparable)..'; buffs/efeitos ocultos desconhecidos, sem causalidade.'
    end
    return text
  end
  function s:stop(silent)
    if a.runtime then a.runtime:stop('user_stop') end
    local wasActive=self.active
    if wasActive then self:checkTarget();self.contextEnd=self:observeContext() end
    self.active=false;self.applyProposal=nil;self.confirmation=nil;self.cyclicRank=nil
    if self.unsubscribe then pcall(self.unsubscribe);self.unsubscribe=nil end
    if self.job then self.job:cancel();self.job=nil end
    if not silent then self:notice('Captura parada. Nenhum cast automatico ou script alterado.') end;self:render()
    if wasActive then self:analyzeRaw(self:rawDocument(),self.captureCandidates,self.captureTarget) end
  end
  function s:capture(duration,limit,cooldowns)
    self:stop(true);duration=tonumber(duration);limit=tonumber(limit)
    if not finite(duration) or duration<1 or duration>120 or not finite(limit) or limit<1 or limit>500 or limit%1~=0 or type(a.subscribe)~='function' or type(a.clock)~='function' then self:notice('Captura indisponivel ou limites invalidos (1-120s; 1-500 eventos)');return false end
    local ok,t=pcall(a.clock);if not ok or not finite(t) then self:notice('Relogio do cliente indisponivel; recarregue o bot.');return false end
    self.trialSource=false;self.loadedRaw=nil;self.analysis=nil;self.captureScope=snapshot(a.scope);self.captureTarget=snapshot(self.target);self.targetChanged=false;self.contextStart=self:observeContext();self.contextEnd=nil
    self.raw={};self.observations={};self.captureCandidates={};for _,c in ipairs(self.data.candidates) do self.captureCandidates[#self.captureCandidates+1]={id=c.id,spellCast=c.spellCast,orangeSpell=c.orangeSpell} end;self.cooldowns=cooldowns==true;self.durationSeconds=duration;local wallOk,wall=pcall(a.wallTime or function() return 0 end);self.capturedAtUnix=wallOk and wall or 0;self.started=t;self.deadline=t+duration*1000;self.limit=limit;self.active=true
    local function receive(kind,author,mode,txt)
      if not self.active then return end
      local good,at=pcall(a.clock);if not good or not finite(at) or at<self.started or at>=self.deadline then self:stop();return end
      self:checkTarget()
      if kind=='talk' and author~=self.captureScope.character then return end
      local cooldown=kind=='onSpellCooldown' or kind=='onGroupSpellCooldown'
      if cooldown and not self.cooldowns then return end
      if not cooldown and kind~='talk' and kind~='text' then return end
      local e={kind=kind,author=author,elapsedMs=at-self.started}
      if cooldown then
        -- Local client event, no speaker identity; value units deliberately unknown.
        e.localEvent=true;e.id=type(mode)=='number' and mode or tostring(mode):sub(1,200)
        e.value=type(txt)=='number' and txt or tostring(txt):sub(1,200);e.units='unknown'
      else e.mode=tostring(mode):sub(1,100);e.text=tostring(txt):sub(1,2048) end
      self.raw[#self.raw+1]=e
      if kind=='talk' and tostring(mode)=='44' then
        for _,c in ipairs(self.captureCandidates) do
          if normalize(txt)==normalize(c.orangeSpell) then
            local o=self.observations[c.id] or {count=0,intervals={}}
            if o.lastMs then o.intervals[#o.intervals+1]=e.elapsedMs-o.lastMs end
            o.count=o.count+1;o.lastMs=e.elapsedMs;self.observations[c.id]=o
          end
        end
      end
      self:render()
      if #self.raw>=self.limit then self:stop() end
    end
    local success,off=pcall(a.subscribe,receive,{cooldowns=self.cooldowns})
    if not success then self:stop();self:notice('Falha registrando captura');return false end
    if type(off)=='function' then self.unsubscribe=off end
    self:notice('Captura PASSIVA: use jutsus manualmente; nenhum cast automatico.');self:render();return true
  end
  function s:observationReport()
    local lines={'Intervalos observados NAO sao cooldown exato (casts manuais).'}
    for _,c in ipairs(self.captureCandidates or self.data.candidates) do
      local o=self.observations[c.id];local values={}
      for _,ms in ipairs(o and o.intervals or {}) do values[#values+1]=tostring(ms)..' ms' end
      lines[#lines+1]=c.spellCast..' | confirmacoes: '..tostring(o and o.count or 0)..' | intervalos: '..(#values>0 and table.concat(values,', ') or 'N/D')
    end
    return table.concat(lines,'\n')
  end
  function s:configuredCooldown(c)
    if type(a.lookupCooldown)=='function' then
      local ok,ms=pcall(a.lookupCooldown,c)
      if ok and finite(ms) then return 'CD CONFIGURADO (Combo): '..tostring(ms)..' ms' end
    end
    return 'CD configurado: N/D'
  end
  function s:rawReport()
    local lines={'Combo Lab RAW - NAO VALIDADO; nao representa DPS/cooldown.', 'Modo: '..self.data.mode..'; eventos: '..#self.raw,self:observationReport()}
    for _,e in ipairs(self.raw) do lines[#lines+1]=string.format('%s ms | %s | %s | mode=%s | %q',e.elapsedMs,e.kind,e.author or '',tostring(e.mode or e.id),tostring(e.text or e.value)) end
    return table.concat(lines,'\n')
  end
  function s:saveRaw()
    if (not self.started and not self.loadedRaw) or not a.persistence then self:notice('Sem captura RAW');return false end
    self:stop()
    local raw=self:rawDocument()
    self:analyzeRaw(raw,self.loadedRaw and self.data.candidates or self.captureCandidates,self.loadedRaw and self.target or self.captureTarget)
    local called,ok,msg=pcall(a.persistence.saveRaw,a.persistence,raw)
    if not called then self:notice('Nao foi possivel salvar o registro. Dados mantidos nesta janela.');return false end
    self:notice(msg);return ok
  end
  function s:selectResult(index)
    index=tonumber(index)
    if not index or index%1~=0 or not self.result or not self.result.top or not self.result.top[index] then self:notice('Resultado indisponivel');return false end
    self.selected=index;self:render();return true
  end
  -- Explicit trusted-input boundary; not exposed as an import button or persisted.
  function s:evaluateValidated(spells,evidence)
    if type(evidence)~='table' or evidence.validated~=true or type(evidence.source)~='string' or evidence.source=='' or not a.core then self:notice('Sem medicoes validadas: metricas N/D');return false end
    local map,err=a.core.validate(spells);if not map then self:notice('Dados rejeitados pelo core');return false,err end
    if #spells~=#self.data.candidates then self:notice('Catalogo validado diverge da preparacao');return false end
    for _,c in ipairs(self.data.candidates) do local v=map[c.id];if not v or v.spellCast~=c.spellCast or v.orangeSpell~=c.orangeSpell or v.distance~=c.distance then self:notice('Candidato divergente');return false end end
    self:invalidate();self.validated=spells;self.evidence=evidence
    local plan=a.core.searchPlan and a.core.searchPlan(#spells)
    local options={maxCandidates=plan and plan.candidateLimit or 2000,maxSubsetSize=#spells,topK=5,maxIdleMs=self.data.limits.maxIdleMs,maxGapMs=self.data.limits.maxGapMs}
    self.job=a.core.optimize(spells,self.data.mode,options);self:notice('Simulacao incremental; nao e treino nem prova de ganho real');return true
  end
  function s:tick()
    -- Runtime tick may return boolean true when the buff wait ends and calibration starts.
    -- Only a result TABLE may contain .top; indexing a boolean aborts the UI driver.
    if a.runtime then local result=a.runtime:tick();if type(result)=='table' and result.top then self.result=result end;if result or a.runtime:rotationStatus() then self:render() end end
    if self.active then self:checkTarget();local ok,t=pcall(a.clock);if not ok or not finite(t) or t<self.started or t>=self.deadline then self:stop() end end
    if self.job then self.job:step(50);if self.job.done then self.result=self.job;self.job=nil;self:render() end end
  end
  function s:integration(action)
    if a.runtime then
      if action=='apply' then
        if self.active then self:notice('Pare a coleta antes de editar');return false end
        if not self.applyProposal or self.applyRank~=self.selected then
          local p,why=a.runtime:prepareConfiguration(self.selected)
          self.applyProposal=p;self.applyRank=self.selected
          self:notice(p and ('Confirmar novamente Aplicar: configuracao EXPERIMENTAL '..p.id..'; sem prova de ganho. Combo OFF; executor legado nao equivale a simulacao.') or tostring(why));return false
        end
        local p=self.applyProposal;self.applyProposal=nil
        local ok,why=a.runtime:applyConfiguration(p.id,true)
        self:notice(ok and ('Configuracao aplicada; backup '..p.id..'. Combo OFF. Restaurar desfaz; liberar legado exige confirmacao separada.'..(ok.uiRefreshed and '' or ' Refresh UI falhou; nao operar ate conferir.')) or tostring(why));return ok
      end
      if action=='restore' and a.runtime.lastConfigurationBackup then
        if self.confirmation~='configurationRestore' then self.confirmation='configurationRestore';self:notice('Clique Restaurar novamente para repor exatamente o combo do backup; Combo OFF.');return false end
        self.confirmation=nil;local ok,why=a.runtime:restoreConfiguration(true)
        self:notice(ok and 'Combo anterior restaurado; Combo OFF. Restaurar novamente permite liberar legado.' or tostring(why));return ok
      end
      if action=='restore' then
        if self.confirmation~='leave' then self.confirmation='leave';self:notice('Clique Restaurar novamente: parar ensaio, liberar legado com combo DESLIGADO. Reative manualmente.');return false end
        self.confirmation=nil;local ok,why=a.runtime:leave(true);self:notice(ok and 'Controle legado restaurado; combo DESLIGADO, reative manualmente.' or tostring(why));return ok
      end
      local _,why=a.runtime:applicationGate();self:notice(why);return false
    end
    self:notice('Runtime indisponivel');return false
  end
  local messages={
    equipment_blocked_empty_hands_manually='Remova manualmente os itens das duas maos e tente novamente.',
    damage_target_unknown_select_exact_text='Selecione um alvo, use um jutsu manualmente nele e tente novamente. Evite atacar outros alvos.',
    ambiguous_alias='Ha jutsus com nomes repetidos no Combo. Confira os nomes antes de continuar.',
    catalog_unresolved='Nao foi possivel resolver o nome do jutsu. Confira o comando e a fala laranja.',
    orange_mismatch_native='A fala laranja informada diverge do registro existente no Combo Panel. Corrija antes de medir.',
    invalid_orange_override='Fala laranja invalida. Utilize comando | fala laranja (opcional).',
    native_spell_incomplete='O cadastro existente esta incompleto. Corrija-o no Combo Panel.',
    duplicate_spell='O mesmo jutsu foi adicionado mais de uma vez. Confira os nomes.',
    insufficient_evidence_cooldown='Faltam informacoes de um jutsu no Combo atual.',
    native_range_missing='Faltam informacoes de um jutsu no Combo atual.',
    result_insufficient='Resultado insuficiente ou nao salvo. Nao e possivel aplicar.',
    native_hook_or_scope_missing='Recarregue o bot com a integracao Combo Lab instalada.',
    target_changed_or_missing='Selecione o mesmo alvo de treino e tente novamente.',
    confirmation_timeout_no_blind_retry='Um jutsu nao foi confirmado. Teste interrompido por seguranca.'
  }
  messages.target_not_trainer='Selecione um Trainer; outros alvos nao sao permitidos.'
  messages.sample_attempt_budget='Nao houve cinco amostras validas dentro do limite. Confira dano elegivel e falas no registro.'
  messages.missing_or_ambiguous_same_timestamp_damage='Sem dano elegivel unico no mesmo instante da fala do jutsu.'
  messages.hpSafe='Interrompido pelo limite de HP da versao anterior.'
  messages.late_or_unsolicited_alias='Fala de jutsu atrasada ou fora do teste. Desligue outros ataques e tente novamente.'
  messages.confirmed_without_eligible_damage='Jutsu confirmado sem dano elegivel. Confira o Trainer e o registro de dano.'
  function s:simpleError(reason)
    local key=tostring(reason or 'unknown_reason')
    return (messages[key] or 'Nao foi possivel continuar. Confira o alvo e o registro do teste.')..' Motivo: '..key
  end
  s.jutsuNames={}
  s.multiHitNames={} -- normalized-name -> explicit user opt-in; default OFF
  s.orangeOverrides={} -- explicit orange messages for spells not in native Combo
  -- Lista pessoal, independente do cache de medidas e do ultimo resultado.
  -- Somente Adicionar, X e mudar o modo alteram este arquivo fixo.
  local selectionFile='combo_lab_selected_jutsus_v1.json'
  local function sameSavedScope(saved)
    if type(saved)~='table' or type(a.scope)~='table' then return false end
    for _,k in ipairs({'character','world','config','clientVersion'}) do
      if saved[k]~=a.scope[k] then return false end
    end
    return true
  end
  function s:saveSelectedJutsus()
    if not a.files or type(a.files.write)~='function' then return false end
    local doc={schema='combo-lab-selected-jutsus-v1',scope=a.scope,
      names=self.jutsuNames,mode=self.data.mode,multiHitNames=self.multiHitNames,orangeOverrides=self.orangeOverrides}
    local ok,raw=pcall(a.files.encode,doc)
    if not ok or type(raw)~='string' then return false end
    local wrote,worked=pcall(a.files.write,selectionFile,raw)
    if not wrote or worked==false then return false end
    local checked,content=pcall(a.files.read,selectionFile)
    return checked and content==raw
  end
  function s:loadSelectedJutsus()
    if not a.files or type(a.files.read)~='function' then return false end
    local ok,raw=pcall(a.files.read,selectionFile)
    if not ok or type(raw)~='string' then
      -- Primeira instalacao: o Combo Lab antigo nao guardava a selecao.
      -- Recuperar o catalogo COMPLETO do ultimo resultado, inclusive os
      -- jutsus excluidos da ordem vencedora. Depois fixar o arquivo novo.
      local loaded,lastRaw=pcall(a.files.read,'combo_lab_latest_result_v1.json')
      if not loaded or type(lastRaw)~='string' or #lastRaw>262144 then return false end
      local parsed,last=pcall(a.files.decode,lastRaw)
      if not parsed or type(last)~='table' or last.state~='complete'
          or not sameSavedScope(last.scope) or type(last.model)~='table'
          or type(last.model.spells)~='table' then return false end
      local seen,ordered={},{}
      for _,spell in ipairs(last.model.spells) do
        local name=type(spell)=='table' and trim(spell.spellCast) or ''
        local key=normalize(name):gsub('%s+',' ')
        if name~='' and #name<=200 and not name:find('[\r\n]') and not seen[key] then
          ordered[#ordered+1]=name;seen[key]=true
          if #ordered>=30 then break end
        end
      end
      if #ordered==0 then return false end
      self.jutsuNames=ordered;self.multiHitNames={};self.orangeOverrides={}
      if last.mode=='Burst10' or last.mode=='DPS60' then self.data.mode=last.mode end
      return self:saveSelectedJutsus()
    end
    if #raw>16384 then return false end
    local decoded,doc=pcall(a.files.decode,raw)
    if not decoded or type(doc)~='table' or doc.schema~='combo-lab-selected-jutsus-v1'
        or not sameSavedScope(doc.scope) or type(doc.names)~='table' then return false end
    local seen,names={},{}
    for _,name in ipairs(doc.names) do
      if type(name)=='string' and #name<=200 and not name:find('[\r\n]') then
        local v=trim(name);local key=normalize(v):gsub('%s+',' ')
        if v~='' and not seen[key] then
          names[#names+1]=v;seen[key]=true
          if #names>=30 then break end
        end
      end
    end
    self.jutsuNames=names
    self.multiHitNames={};self.orangeOverrides={}
    if type(doc.orangeOverrides)=='table' then
      for _,name in ipairs(names) do
        local key=normalize(name):gsub('%s+',' ')
        local orange=doc.orangeOverrides[key]
        if type(orange)=='string' and trim(orange)~='' and #orange<=200
            and not orange:find('[\r\n|]') then
          self.orangeOverrides[key]=trim(orange)
        end
      end
    end
    if type(doc.multiHitNames)=='table' then
      for _,name in ipairs(names) do
        local key=normalize(name):gsub('%s+',' ')
        if doc.multiHitNames[key]==true then self.multiHitNames[key]=true end
      end
    end
    if doc.mode=='Burst10' or doc.mode=='DPS60' then self.data.mode=doc.mode end
    return true
  end
  s:loadSelectedJutsus()
  function s:isEditingLocked() return self.active or (a.runtime and (a.runtime.active or a.runtime:automaticStatus().state=='restoring')) end
  function s:addJutsu(name)
    if self:isEditingLocked() then return false end
    self.buffsManualConfirmed=false
    -- Optional syntax for a spell that is not in the native Combo Panel:
    -- "comando | mensagem laranja". Without |, both names are assumed equal.
    -- This is input-only: the persisted list still stores clean cast names.
    name=trim(name)
    local cast,orange=name:match('^(.-)%s*|%s*(.-)$')
    if cast then
      if orange:find('|',1,true) then self:notice('Use apenas um separador | entre comando e fala laranja.');return false end
      name=trim(cast);orange=trim(orange)
    end
    if name=='' or #name>200 or name:find('[\r\n|]') or #self.jutsuNames>=30 or
       (orange~=nil and (orange=='' or #orange>200 or orange:find('[\r\n|]'))) then
      self:notice('Digite um jutsu por vez; opcional: comando | fala laranja. Maximo 30 jutsus.');return false
    end
    local key=normalize(name):gsub('%s+',' ')
    for _,v in ipairs(self.jutsuNames) do if normalize(v):gsub('%s+',' ')==key then self:notice('Este jutsu ja esta na lista.');return false end end
    self.jutsuNames[#self.jutsuNames+1]=name
    if orange then self.orangeOverrides[key]=orange end
    self.jutsuText=nil;self.applyProposal=nil
    if not self:saveSelectedJutsus() then self:notice('Jutsu adicionado, mas nao foi possivel salvar a lista.') end
    if self.window then self.window.jutsuInput:setText('') end
    self:renderJutsus();self:render();return true
  end
  function s:removeJutsu(name)
    if self:isEditingLocked() then return false end
    for i,v in ipairs(self.jutsuNames) do if v==name then
      table.remove(self.jutsuNames,i);self.multiHitNames[normalize(name):gsub('%s+',' ')]=nil
      self.orangeOverrides[normalize(name):gsub('%s+',' ')]=nil
      self.jutsuText=nil;self.applyProposal=nil
      if not self:saveSelectedJutsus() then self:notice('Jutsu removido, mas falhou o salvamento da lista.') end
      self:renderJutsus();self:render();return true
    end end
    return false
  end
  function s:setMultiHit(name,checked)
    if self:isEditingLocked() then self:renderJutsus();return false end
    local key=normalize(name):gsub('%s+',' ')
    local found=false
    for _,entry in ipairs(self.jutsuNames) do
      if normalize(entry):gsub('%s+',' ')==key then found=true;break end
    end
    if not found then return false end
    self.multiHitNames[key]=checked==true or nil
    self.applyProposal=nil;self.displayResult=nil;self.lastAutomaticState=nil
    if not self:saveSelectedJutsus() then self:notice('Marcacao alterada, mas nao foi possivel salvar a lista.') end
    self:render();return true
  end
  function s:setMode(mode)
    if self:isEditingLocked() or (mode~='Burst10' and mode~='DPS60') then return false end
    self.data.mode=mode;self.applyProposal=nil;self.buffsManualConfirmed=false
    self:saveSelectedJutsus();self:render();return true
  end
  function s:renderJutsus()
    if not self.window then return end
    for _,child in pairs(self.window.jutsuList:getChildren()) do child:destroy() end;self.jutsuRows={}
    local tooltip='ATENCAO: marque APENAS se tiver certeza de que este jutsu e MULTI-HIT (1 fala laranja e varios danos). Marcar um jutsu comum pode distorcer drasticamente o dano calculado e o combo final.'
    for _,name in ipairs(self.jutsuNames) do
      local row=self.setup([[Panel
  height: 26
  Label
    id: name
    anchors.left: parent.left
    anchors.right: multiCheck.left
    anchors.verticalCenter: parent.verticalCenter
    text-align: left
    margin-right: 6
  CheckBox
    id: multiCheck
    anchors.right: multiLabel.left
    anchors.verticalCenter: parent.verticalCenter
    size: 15 15
    margin-right: 3
  Label
    id: multiLabel
    text: Multi
    anchors.right: remove.left
    anchors.verticalCenter: parent.verticalCenter
    margin-right: 5
    width: 35
    text-align: center
  Button
    id: remove
    anchors.right: parent.right
    anchors.verticalCenter: parent.verticalCenter
    size: 26 24
    text: x]],self.window.jutsuList)
      local flagged=self.multiHitNames[normalize(name):gsub('%s+',' ')]==true
      row.name:setText(name)
      local override=self.orangeOverrides[normalize(name):gsub('%s+',' ')]
      if override then row.name:setTooltip('Fala laranja configurada: '..override) end
      row.multiLabel:setColor(flagged and '#7fdfff' or '#bbbbbb')
      row.multiCheck:setTooltip(tooltip);row.multiLabel:setTooltip(tooltip)
      row.multiCheck:setChecked(flagged)
      row.multiCheck.onCheckChange=function(_,checked) self:setMultiHit(name,checked) end
      row.remove.onClick=function() self:removeJutsu(name) end
      self.jutsuRows[#self.jutsuRows+1]=row
    end
  end
  function s:resetCooldownCache()
    if self:isEditingLocked() then self:notice('Interrompa o ensaio antes de limpar o cache.');return false end
    if self.cacheResetPending~=true then
      self.cacheResetPending=true;self:notice('Confirme: clique Resetar cooldowns novamente para limpar as calibracoes salvas do Combo Lab.');return false
    end
    self.cacheResetPending=false
    if not a.runtime or type(a.runtime.resetCooldownCache)~='function' then self:notice('Cache indisponivel');return false end
    local ok,why=a.runtime:resetCooldownCache(true)
    self:notice(ok and 'Cache de cooldown/dano/exhaust limpo. Proximo teste medira os jutsus novamente.' or self:simpleError(why))
    self:render();return ok
  end
  function s:findBest()
    if not a.runtime then self:notice('Integracao indisponivel. Recarregue o bot.');return false end
    if a.runtime.active or a.runtime:automaticStatus().state=='restoring' then self:stop();self:notice('Interrompido. Nenhum novo ataque sera enviado.');return true end
    local names={};for _,name in ipairs(self.jutsuNames) do names[#names+1]=name end
    local input=(#names==0 and self.jutsuText) or ''
    for line in (input..'\n'):gmatch('(.-)\n') do line=trim(line);if line~='' then names[#names+1]=line end end
    if #names==0 then self:notice('Adicione pelo menos um jutsu a lista.');return false end
    if #names>12 then self:notice('Calibracao automatica: maximo 12 jutsus por ensaio para limitar pares e casts.');return false end
    self.buffsManualConfirmed=false
    self.applyProposal=nil;self.lastAutomaticState=nil;self.cacheResetPending=false
    local ok,why=a.runtime:startAutomatic(names,self.data.mode,true,self:rawDocument(),false,self.multiHitNames,self.orangeOverrides)
    self:notice(ok and 'Buffs e Buffs Alt pausados. Aguardando os buffs ativos do C_Loader expirarem antes de medir dano/cooldown.' or self:simpleError(why));self:render();return ok
  end
  function s:testTarget()
    local ok,why=a.runtime:testAutomaticTarget(true)
    self:notice(ok and 'Testando no alvo. Use Interromper para parar.' or self:simpleError(why));self:render();return ok
  end
  function s:applyBest()
    if not self.applyProposal then
      local p,why=a.runtime:prepareConfiguration(1);self.applyProposal=p
      self:notice(p and 'Confirme Aplicar ao Combo: salvar ordem e cooldowns no Combo normal. Ficara OFF inicialmente; voce podera liga-lo manualmente.' or self:simpleError(why));self:render();return false
    end
    local p=self.applyProposal;self.applyProposal=nil
    local ok,why=a.runtime:applyConfiguration(p.id,true)
    self:notice(ok and ok.uiRefreshed and 'Ordem aplicada ao Combo nativo. Agora voce pode liga-lo/desliga-lo normalmente.' or (ok and 'Aplicacao sem confirmacao visual. Mantenha o Combo desligado. Motivo: ui_refresh_failed' or self:simpleError(why)));self:render();return ok
  end
  -- Explicacao aproximada baseada somente nos valores medidos. Nao confunde
  -- heuristica de dano/CD com uma prova causal da exclusao da rotacao.
  local function exclusionText(result)
    if type(result)~='table' or type(result.winner)~='table' or
        type(result.winner.order)~='table' or type(result.model)~='table' or
        type(result.model.spells)~='table' then return '' end
    local used,lowDamage,highCooldown={}
    for _,id in ipairs(result.winner.order) do used[id]=true end
    for _,spell in ipairs(result.model.spells) do
      if used[spell.id] then
        local damage=tonumber(spell.damageMean)
        local cd=tonumber(spell.cooldownMs)
        if damage and (not lowDamage or damage<lowDamage) then lowDamage=damage end
        if cd and (not highCooldown or cd>highCooldown) then highCooldown=cd end
      end
    end
    local explanations={}
    for _,spell in ipairs(result.model.spells) do
      if not used[spell.id] then
        local damage=tonumber(spell.damageMean)
        local cd=tonumber(spell.cooldownMs)
        local reason
        if damage and lowDamage and damage<lowDamage then
          reason=string.format('dano %.0f (menor que os incluidos: >= %.0f)',damage,lowDamage)
        elseif cd and highCooldown and cd>highCooldown then
          reason=string.format('CD %.2fs (maior que os incluidos: ate %.2fs)',cd/1000,highCooldown/1000)
        else
          reason='nao melhorou o equilibrio dano/continuidade nas ordens avaliadas'
        end
        explanations[#explanations+1]=tostring(spell.spellCast)..': '..reason
      end
    end
    if #explanations==0 then return 'Selecao: todos os jutsus avaliados foram incluidos.' end
    local maxShown=2
    local lines={'Fora da ordem (indicativo, nao causa comprovada):'}
    for i=1,math.min(#explanations,maxShown) do lines[#lines+1]=explanations[i] end
    if #explanations>maxShown then lines[#lines+1]='E mais '..(#explanations-maxShown)..' nao incluidos.' end
    return table.concat(lines,'\n')
  end
  function s:render()
    if not self.window then return end
    local w=self.window;local running=a.runtime and (a.runtime.active or a.runtime:automaticStatus().state=='restoring')
    w.find:setText(running and 'Interromper' or 'Encontrar melhor combo')
    local locked=self:isEditingLocked()
    for id,mode in pairs({explosive='Burst10',continuous='DPS60'}) do
      w[id]:setOn(self.data.mode==mode);w[id]:setColor(self.data.mode==mode and '#00ff00' or '#ffffff');w[id]:setEnabled(not locked)
    end
    w.jutsuInput:setEnabled(not locked);w.addJutsu:setEnabled(not locked);w.resetCooldowns:setEnabled(not locked)
    for _,row in ipairs(self.jutsuRows or {}) do row.remove:setEnabled(not locked);row.multiCheck:setEnabled(not locked) end
    local owner=a.runtime and a.runtime.automatic
    local state=a.runtime and a.runtime:automaticStatus().state
    if owner~=self.displayOwner or state~='complete' then self.displayResult=nil;self.displayOwner=owner end
    local verified=a.runtime and a.runtime:automaticResult()
    local report=verified or (a.runtime and a.runtime:automaticReport())
    local result=self.displayResult or report
    -- Never offer to apply an old winner after editing the selected jutsus
    -- or switching DPS/Burst; the user must run the new catalogue first.
    local function matchesSelection(r)
      if type(r)~='table' or r.mode~=self.data.mode or type(r.model)~='table' or type(r.model.spells)~='table' then return false end
      if #r.model.spells~=#self.jutsuNames then return false end
      local known={}
      for _,v in ipairs(r.model.spells) do if type(v.spellCast)~='string' then return false end
        local key=normalize(v.spellCast):gsub('%s+',' ')
        if (v.multiHit==true)~=(self.multiHitNames[key]==true) then return false end
        if self.orangeOverrides[key] and normalize(v.orangeSpell)~=normalize(self.orangeOverrides[key]) then return false end
        known[key]=(known[key] or 0)+1
      end
      for _,v in ipairs(self.jutsuNames) do
        local key=normalize(v):gsub('%s+',' ')
        if not known[key] or known[key]<1 then return false end
        known[key]=known[key]-1
      end
      return true
    end
    if result and not matchesSelection(result) then result=nil;verified=nil;self.displayResult=nil end
    if result and owner then self.displayResult=result end
    local text=''
    if result then
      local names,map={},{}
      for _,c in ipairs(result.model.spells) do map[c.id]=c.spellCast end
      for _,id in ipairs(result.winner.order) do names[#names+1]=map[id] or tostring(id) end
      local measurement=result.measured and result.measured.statistics or {}
      local mean=tonumber(measurement.mean) or 0
      local horizon=tonumber(result.measured and result.measured.horizonMs) or 60000
      local count=tonumber(measurement.count) or 0
      local plan=result.testPlan or {}
      text=string.format('Melhor combo (%s) | %d/%d testes\nDano medio em %.0fs: %.0f | DPS: %.0f (%d repeticoes)',
        result.mode=='DPS60' and 'DPS60' or 'Burst10',tonumber(plan.completed) or 0,tonumber(plan.plannedTotal) or 0,
        horizon/1000,mean,mean/math.max(1,horizon/1000),count)
      text=text..'\nOrdem: '..table.concat(names,' > ')
      if type(result.estimatedDamage30)=='number' then text=text..string.format('\nEstimativa simulada em 30s: %.0f',result.estimatedDamage30) end
      if result.search and result.search.truncated then text=text..'\nBusca parcial; nao garante melhor ordem global.' end
      if not verified then text=text..'\nRELATORIO SOMENTE LEITURA: salvamento/restauracao nao verificados; aplicar e testar bloqueados.' end
    end
    w.result:setText(text)
    -- Estagios e feedbacks visiveis no espaco central. Nenhuma leitura
    -- especulativa de cooldown: os numeros vem do status do executor.
    local st=a.runtime and a.runtime:automaticStatus() or {state='idle'}
    local phase=st.state or 'idle'
    local p=st.progress or {}
    local stages={
      idle={'Pronto para testar','#a8c6db'},
      waiting_buffs={'Aguardando buffs expirarem','#ffca70'},
      preparing={'Preparando calibracao','#7bcaff'},
      sampling={'Capturando cooldowns e danos','#7bcaff'},
      pairs={'Medindo exhaust entre jutsus','#7bcaff'},
      optimizing={'Simulando ordens candidatas','#7bcaff'},
      rotations={'Comparando ordens no Trainer','#7bcaff'},
      restoring={'Restaurando macros e finalizando','#ffca70'},
      complete={'Resultado pronto','#84ed9d'},
      blocked={'Teste interrompido / erro','#ff8d8d'},
      stopped={'Teste interrompido','#ffca70'}
    }
    local label=stages[phase] or {'Combo Lab: '..tostring(phase),'#b4d8ed'}
    if result and phase=='idle' then label=stages.complete end
    if not result and phase=='complete' then
      label={'Lista ou modo alterados: inicie nova analise','#ffca70'}
      w.status:setText('Resultado anterior nao corresponde mais aos jutsus selecionados.')
    end
    local count=tonumber(p.sampleIndex)
    if phase=='sampling' and count then
      if p.multiHitPhase=='isolated' then
        label[1]='Observando dano MULTI-HIT prolongado | jutsu '..count..'/'..#self.jutsuNames
      elseif p.multiHitPhase=='draining' then
        label[1]='Aguardando fim dos hits anteriores | jutsu '..count..'/'..#self.jutsuNames
      else label[1]=label[1]..' | jutsu '..count..'/'..#self.jutsuNames end
    end
    if phase=='rotations' and p.testGoal and p.testGoal>0 then
      label[1]=label[1]..' | teste '..math.min(tonumber(p.testIndex) or 1,p.testGoal)..'/'..p.testGoal
    end
    w.stage:setText(label[1]);w.stage:setColor(label[2])
    w.status:setColor(phase=='blocked' and '#ff9999' or '#d0d8d9')
    w.result:setColor(result and '#b6efbd' or '#ffffff')
    local extra=''
    if result then
      extra=exclusionText(result)
      local multi={}
      for _,spell in ipairs(result.model.spells or {}) do
        if spell.multiHit==true and type(spell.hitCounts)=='table' then
          local sum=0;for _,count in ipairs(spell.hitCounts) do sum=sum+(tonumber(count) or 0) end
          multi[#multi+1]=string.format('%s (%.1f hits/uso; ultimo hit ate %.1fs; CD independente)',tostring(spell.spellCast),sum/math.max(1,#spell.hitCounts),(tonumber(spell.effectLastHitMs) or 0)/1000)
        end
      end
      if #multi>0 then
        local info='Multi-hit observado: '..table.concat(multi,', ')..'. Dano somado por uso; associacao temporal aproximada.'
        extra=info..(extra~='' and '\n'..extra or '')
      end
    elseif type(st.cache)=='table' then
      local reused=tonumber(st.cache.loadedSpells) or 0
      local pairs=tonumber(st.cache.loadedPairs) or 0
      local total=#self.jutsuNames
      if reused>0 then
        if total>0 and reused>=total and pairs>=total*(total-1) then
          extra='Storage: todos os '..total..' jutsus e pares ja calibrados. Pulando coleta de cooldown e exhaust.'
        else
          extra='Storage: '..reused..'/'..total..' jutsus e '..pairs..' pares reutilizados; medindo apenas o restante.'
        end
      elseif phase=='sampling' or phase=='pairs' then
        extra='Sem medidas compativeis no storage: calibrando para salvar e reutilizar no proximo ensaio.'
      end
    elseif phase=='idle' and #self.jutsuNames>0 then
      extra='Lista salva automaticamente. Para retirar um jutsu, clique no X ao lado.'
    end
    local coverage=result and result.continuity or (a.runtime and a.runtime.automatic and a.runtime.automatic.continuity)
    -- A warning is advisory. Only show a confident shortage from the tested
    -- winner or full measured/modelled coverage, never from a partial search.
    if result and coverage and coverage.winner then
      local obs=coverage.winner
      local gap=tonumber(obs.maxGapMs)
      if gap and gap>(tonumber(obs.thresholdMs) or 700) then
        local advisory=string.format('AVISO: pausa maxima observada %.2fs. Mais jutsus podem melhorar a continuidade; aplicar continua permitido.',gap/1000)
        extra=advisory..(extra~='' and '\n'..extra or '')
      else
        local good=gap and string.format('Continuidade: maior intervalo confirmado %.2fs. ',gap/1000) or ''
        extra=good..extra
      end
    elseif not result and type(st.continuity)=='table' and st.continuity.warning then
      local gap=tonumber(st.continuity.simulatedBestGapMs)
      if gap then
        local qualifier=st.continuity.searchComplete and 'Melhor intervalo estimado' or 'Intervalo nas ordens avaliadas (busca parcial)'
        extra=string.format('AVISO: %s: %.2fs. Considere adicionar mais jutsus; teste nao bloqueado. ',qualifier,gap/1000)..extra
      end
    end
    -- Cost warning for large jutsu lists; this is not an execution error.
    local n=#self.jutsuNames
    local plan=a.core and type(a.core.searchPlan)=='function' and a.core.searchPlan(n)
    if n>12 and not result then
      extra='LIMITE: a calibracao automatica aceita ate 12 jutsus por ensaio. Remova os excedentes antes de iniciar.'
    elseif plan and plan.longSearch and not result and
        (phase=='idle' or phase=='preparing' or phase=='optimizing' or phase=='complete') then
      local warning
      if plan.exhaustive then
        warning=string.format('AVISO: %d jutsus; ate %d ordens simuladas. Pode demorar; os 9 testes reais continuam separados.',n,plan.candidateLimit)
      else
        warning=string.format('AVISO: %d jutsus; ate %d ordens simuladas (busca parcial). Pode demorar.',n,plan.candidateLimit)
      end
      extra=warning
    end
    w.explanation:setText(extra);w.explanation:setColor((n>12 and not result) and '#ff8888' or ((plan and plan.longSearch and not result) and '#ffcb81' or (result and coverage and coverage.warning and '#ffcb81' or (result and '#ffcd83' or '#a6c9dc'))))
    -- The report is viewable even without a storage receipt, but gameplay or
    -- profile changes never become available from unverified results.
    local actionsAllowed=verified~=nil and not running
    w.test:setVisible(actionsAllowed);w.apply:setVisible(actionsAllowed)
    w.test:setEnabled(actionsAllowed);w.apply:setEnabled(actionsAllowed)
    w.apply:setText(self.applyProposal and 'Confirmar Aplicar ao Combo' or 'Aplicar ao Combo')
    w.apply:setColor('#55ee77')
    w.test:setColor('#87d8ff')
    w.resetCooldowns:setColor('#ff6969')
  end
  local legacyTick=s.tick
  function s:tick()
    legacyTick(self)
    if a.runtime then
      local st=a.runtime:automaticStatus()
      if st.state~=self.lastAutomaticState or st.reason~=self.lastAutomaticReason or (st.progress and st.progress.text~=self.lastAutomaticProgress) then
        self.lastAutomaticProgress=st.progress and st.progress.text
        self.lastAutomaticState=st.state;self.lastAutomaticReason=st.reason
        local labels={waiting_buffs='Aguardando buffs ativos expirarem.',preparing='Preparando teste.',sampling='Medindo cada jutsu: cinco amostras validas.',optimizing='Comparando ordens.',pairs='Medindo exhaust entre jutsus.',rotations='Testando as melhores ordens (ate 9 testes).',restoring='Finalizando com seguranca.',stopped='Interrompido.',complete='Resultado pronto.',blocked=self:simpleError(st.reason)}
        if st.state=='complete' then
          -- 'completed' is the successful terminal reason, never an error.
          local verified=a.runtime:automaticResult()
          local report=a.runtime:automaticReport()
          if report then
            local text=st.progress and st.progress.text or labels.complete
            if verified then text=text..' | relatorio salvo/verificado'
            else
              local proof=st.persistence or {};local restore=st.restore or {}
              text='Resultado calculado; veja o ranking abaixo. Aplicar/Testar bloqueados ate validar registro e restauracao. Salvo='..tostring(proof.ok)..' ('..tostring(proof.reason or 'sem recibo')..') | restore='..tostring(restore.ok)
            end
            self:notice(text)
          else self:notice('Teste concluido, mas o relatorio nao esta disponivel nesta sessao. Confira o resumo salvo.') end
        elseif st.reason and st.reason~='user_stop' then
          self:notice(self:simpleError(st.reason))
        elseif labels[st.state] then
          local text=st.progress and st.progress.text or labels[st.state]
          if st.state=='rotations' and type(st.progress)=='table' then
            local p=st.progress
            text=string.format('Tempo: %ds | %s | candidata %d/%d | repeticao %d/%d | casts %d%s',
              math.floor((tonumber(p.elapsedMs) or 0)/1000),
              p.testStage=='final' and 'finalistas' or 'selecao',
              tonumber(p.candidate) or 0,tonumber(p.candidateTotal) or 5,
              tonumber(p.repetition) or 0,tonumber(p.repetitionGoal) or 0,
              tonumber(p.casts) or 0,p.truncated and ' | busca parcial' or '')
          end
          if st.checkpoint and not st.checkpoint.ok then text=text..' | log nao salvo: '..tostring(st.checkpoint.reason) end
          self:notice(text)
        end
      end
    end
    self:render()
  end
  -- Read validated local history only; loading never arms, subscribes or casts.
  if a.persistence and type(a.persistence.loadRaw)=='function' then
    local ok,raw=pcall(a.persistence.loadRaw,a.persistence)
    if ok and type(raw)=='table' then s.loadedRaw=raw end
  end
  -- Historical diagnostic APIs remain methods only; no hidden technical widgets.
  function s:showPage() return false end
  function s:mount(setup,parent)
    local spec={'MainWindow','  id: comboLabWindow','  text: Combo Lab','  size: 640 715','  anchors.centerIn: parent'}
    local function widget(kind,id,text,y,height,width,x)
      spec[#spec+1]='  '..kind;spec[#spec+1]='    id: '..id;spec[#spec+1]='    anchors.left: parent.left';spec[#spec+1]='    anchors.top: parent.top';spec[#spec+1]='    margin-left: '..(x or 12);spec[#spec+1]='    margin-top: '..y;spec[#spec+1]='    size: '..(width or 592)..' '..height
      if text then spec[#spec+1]='    text: '..text end
      if kind=='Label' then spec[#spec+1]='    text-wrap: true';spec[#spec+1]='    text-align: topLeft' end
    end
    widget('Label','prompt','Jutsus',4,22)
    widget('TextEdit','jutsuInput','',28,28,460)
    widget('Button','addJutsu','Adicionar',28,28,122,482)
    widget('TextList','jutsuList',nil,64,110,572)
    spec[#spec+1]='    vertical-scrollbar: jutsuScroll'
    spec[#spec+1]='    layout: verticalBox'
    widget('VerticalScrollBar','jutsuScroll',nil,64,110,14,590)
    spec[#spec+1]='    step: 26'
    widget('Button','explosive','Explosivo',182,28,292)
    widget('Button','continuous','Dano Continuo',182,28,292,312)
    widget('Button','find','Encontrar melhor combo',218,32)
    widget('Label','stage','Pronto para testar',253,23)
    widget('Label','status','Adicione jutsus e selecione um Trainer.',278,31)
    widget('Label','explanation','',311,115)
    widget('Label','result','',436,117)
    -- Give the explanatory warning and final report separate, taller areas:
    -- long jutsu names must not overlap the results or the action buttons.
    -- Keep Fechar inside the MainWindow's clickable content area.
    widget('Button','resetCooldowns','Resetar cooldowns salvos',561,26,356)
    widget('Button','comboLabDismissControl','Fechar',561,26,224,380)
    widget('Button','test','Testar no Target',591,28)
    widget('Button','apply','Aplicar ao Combo',623,28)
    self.setup=setup;self.window=setup(table.concat(spec,'\n'),parent);local w=self.window
    w.find.onClick=function() self:findBest() end
    w.explosive.onClick=function() self:setMode('Burst10') end
    w.continuous.onClick=function() self:setMode('DPS60') end
    w.jutsuInput:setTooltip('Jutsu novo: digite o comando. Se a fala laranja for diferente, use: comando | fala laranja. O Combo Lab medira antes de incluir no Combo Panel.')
    w.addJutsu.onClick=function() self:addJutsu(w.jutsuInput:getText()) end
    w.jutsuInput.onTextChange=function() self.applyProposal=nil end
    w.resetCooldowns.onClick=function() self:resetCooldownCache() end
    w.test.onClick=function() self:testTarget() end;w.apply.onClick=function() self:applyBest() end
    -- Closing the panel must never stop the experiment. Use a unique child
    -- id: 'close' conflicts with UIWindow:close(), while 'closeButton' can
    -- identify the native MainWindow title-bar control instead of our button.
    local function dismissComboLabWindow()
      w:hide()
      return true
    end
    assert(w.comboLabDismissControl, 'Combo Lab: botao Fechar indisponivel')
    w.comboLabDismissControl.onClick=dismissComboLabWindow
    w.onEscape=dismissComboLabWindow
    w.onClose=dismissComboLabWindow
    self:renderJutsus()
    self:render();return w
  end
  return s
end
return U
