-- Combo Lab preparation only. Never reads/writes the combat world JSON.
ComboLabPersistence = {}
local P = ComboLabPersistence
local function str(v) return type(v)=='string' and #v>0 and #v<=200 end
local function num(v) return type(v)=='number' and v==v and v>=0 and v<math.huge end
local function hex(s) return (s:gsub('.',function(c) return string.format('%02x',string.byte(c)) end)) end
function P.scope(character,world,config,clientVersion)
    if not str(character) or not str(world) or not str(config) then return nil,'Identidade personagem/mundo/config ausente' end
    if not num(clientVersion) or clientVersion%1~=0 or clientVersion==0 then return nil,'Versao do cliente ausente' end
    return {character=character,world=world,config=config,clientVersion=clientVersion,version=2}
end
function P.validate(d,s)
    if type(d)~='table' or type(s)~='table' or type(d.scope)~='table' then return nil,'Documento invalido' end
    for _,k in ipairs({'character','world','config','clientVersion','version'}) do if d.scope[k]~=s[k] then return nil,'Escopo/versao divergente' end end
    if d.mode~='Burst10' and d.mode~='DPS60' then return nil,'Modo invalido' end
    if type(d.candidates)~='table' or #d.candidates>30 or type(d.limits)~='table' then return nil,'Catalogo/limites invalidos' end
    local out={scope=P.scope(s.character,s.world,s.config,s.clientVersion),mode=d.mode,candidates={},limits={}}
    local count=0
    for k in pairs(d.candidates) do count=count+1;if type(k)~='number' or k%1~=0 or k<1 or k>#d.candidates then return nil,'Lista invalida' end end
    if count~=#d.candidates then return nil,'Lista esparsa' end
    local ids={}
    for i,c in ipairs(d.candidates) do
        if type(c)~='table' or not str(c.id) or ids[c.id] or not str(c.spellCast) or not str(c.orangeSpell) or not num(c.distance) then return nil,'Candidato invalido' end
        ids[c.id]=true;out.candidates[i]={id=c.id,spellCast=c.spellCast,orangeSpell=c.orangeSpell,distance=c.distance}
    end
    for _,k in ipairs({'maxIdleMs','maxGapMs'}) do
        if d.limits[k]~=nil then if not num(d.limits[k]) then return nil,'Limite invalido' end;out.limits[k]=d.limits[k] end
    end
    return out
end
-- Preserve extras and RAW exactly; reject unsafe structures rather than strip them.
local function plain(v,depth,seen,budget)
    budget.n=budget.n+1;if budget.n>100000 or depth>12 then return false end
    local t=type(v)
    if t=='nil' or t=='boolean' then return true end
    if t=='number' then return v==v and v>-math.huge and v<math.huge end
    if t=='string' then return #v<=65536 end
    if t~='table' or seen[v] then return false end
    seen[v]=true;local count=0
    for k,x in pairs(v) do
        count=count+1
        if count>8192 or not ((type(k)=='string' and #k<=200) or (num(k) and k%1==0 and k>=1)) or not plain(x,depth+1,seen,budget) then return false end
    end
    seen[v]=nil;return true
end
function P.validateRaw(r,scope)
    if type(r)~='table' or r.schema~='combo-lab-raw-v2' or type(r.scope)~='table' then return nil,'RAW invalido' end
    if not plain(r,0,{},{n=0}) then return nil,'RAW extras inseguros/grandes' end
    for _,k in ipairs({'character','world','config','clientVersion','version'}) do if r.scope[k]~=scope[k] then return nil,'Escopo RAW divergente' end end
    if not num(r.startedClockMs) or not num(r.capturedAtUnix) or not num(r.durationSeconds) or r.durationSeconds<1 or r.durationSeconds>120 or not num(r.eventLimit) or r.eventLimit<1 or r.eventLimit>500 or r.eventLimit%1~=0 or type(r.events)~='table' or #r.events>r.eventLimit then return nil,'Limites RAW invalidos' end
    local n=0
    for k,v in pairs(r.events) do n=n+1;if type(k)~='number' or k%1~=0 or k<1 or k>#r.events or type(v)~='table' then return nil,'Eventos RAW invalidos' end end
    if n~=#r.events then return nil,'Eventos RAW esparsos' end
    return r
end
function P.new(adapter,scope)
    local self={adapter=adapter,scope=scope}
    if not scope then return nil,'Escopo indisponivel' end
    self.filename='combo_lab_v2_'..hex(scope.character)..'_'..hex(scope.world)..'_'..hex(scope.config)..'_'..scope.clientVersion..'.json'
    self.rawFilename=self.filename:gsub('combo_lab_v2_', 'combo_lab_raw_v2_')
    local function decodeRaw(raw)
        if type(raw)~='string' or #raw>2097152 then return nil,'RAW grande/invalido' end
        local ok,doc=pcall(adapter.decode,raw)
        if not ok then return nil,'JSON RAW invalido; arquivo preservado' end
        return P.validateRaw(doc,scope)
    end
    function self:loadRaw()
        local ok,raw=pcall(adapter.read,self.rawFilename)
        if not ok then return nil,'Falha lendo RAW' end
        if raw==nil then return nil,'Sem RAW salvo' end
        return decodeRaw(raw)
    end
    local function verifiedWrite(file,raw)
        local ok,result=pcall(adapter.write,file,raw)
        if not ok or result==false then return false,'Falha gravando RAW' end
        local readOk,back=pcall(adapter.read,file)
        if not readOk or back~=raw then return false,'Releitura RAW divergente' end
        return true
    end
    local function archive(doc,raw)
        local key=string.format('%.17g',doc.capturedAtUnix)..'_'..string.format('%.17g',doc.startedClockMs)
        local file=self.rawFilename:gsub('%.json$','_capture_'..key..'.json')
        local ok,existing=pcall(adapter.read,file)
        if not ok then return false,'Falha lendo historico RAW' end
        if existing~=nil then
            if existing~=raw then return false,'Colisao historico RAW; nada sobrescrito' end
            return true,file
        end
        local wrote,err=verifiedWrite(file,raw)
        if not wrote then return false,err end
        return true,file
    end
    function self:saveRaw(report)
        local doc,err=P.validateRaw(report,self.scope);if not doc then return false,err end
        local ok,raw=pcall(adapter.encode,doc)
        if not ok or type(raw)~='string' or #raw>2097152 then return false,'RAW grande/invalido' end
        local readOk,previous=pcall(adapter.read,self.rawFilename)
        if not readOk then return false,'Falha lendo RAW anterior' end
        if previous~=nil then
            local old,why=decodeRaw(previous);if not old then return false,why end
            local saved,why=archive(old,previous);if not saved then return false,why end
        end
        local saved,file=archive(doc,raw);if not saved then return false,file end
        local wrote,why=verifiedWrite(self.rawFilename,raw);if not wrote then return false,why end
        self.lastRawHistoryFilename=file
        return true,'RAW e historico proprios salvos e relidos; nao validado'
    end
    function self:load()
        local ok,raw=pcall(self.adapter.read,self.filename)
        if not ok then return nil,'Falha de leitura' end
        if raw==nil then return nil,'Sem preparacao salva' end
        if type(raw)~='string' or #raw>262144 then return nil,'Arquivo invalido/grande' end
        local success,data=pcall(self.adapter.decode,raw)
        if not success then return nil,'JSON invalido; arquivo preservado' end
        return P.validate(data,self.scope)
    end
    function self:save(data)
        local clean,err=P.validate(data,self.scope);if not clean then return false,err end
        local ok,raw=pcall(self.adapter.encode,clean)
        if not ok or type(raw)~='string' or #raw>262144 then return false,'Falha serializando' end
        local wrote,result=pcall(self.adapter.write,self.filename,raw)
        if not wrote or result==false then return false,'Falha gravando' end
        local readOk,back=pcall(self.adapter.read,self.filename)
        if not readOk or back~=raw then return false,'Releitura divergente' end
        return true,'Preparacao salva e relida (sem garantia atomica)'
    end
    return self
end
-- Bounded copies for JSON-like workflow records (no host objects).
function P.copyData(value)
    local seen,n,bytes={},0,0
    local function visit(v,depth)
        n=n+1;if n>200000 or depth>24 then return nil,false end
        local t=type(v)
        if t=='nil' or t=='boolean' then return v,true end
        if t=='number' then return v,v==v and v>-math.huge and v<math.huge end
        if t=='string' then bytes=bytes+#v;return v,#v<=65536 and bytes<=2097152 end
        if t~='table' or seen[v] then return nil,false end
        seen[v]=true;local out,count={},0
        for k,x in pairs(v) do
            count=count+1
            if count>100000 or not ((type(k)=='string' and #k<=4096) or (num(k) and k%1==0 and k>=1)) then return nil,false end
            if type(k)=='string' then bytes=bytes+#k end
            local c,ok=visit(x,depth+1);if not ok then return nil,false end;out[k]=c
        end
        seen[v]=nil;return out,true
    end
    local c,ok=visit(value,0);if not ok then return nil,'unsafe_or_oversized_data' end;return c
end
function P.equalData(a,b)
    if type(a)~=type(b) then return false end
    if type(a)~='table' then return a==b end
    for k,v in pairs(a) do if not P.equalData(v,b[k]) then return false end end
    for k in pairs(b) do if a[k]==nil then return false end end
    return true
end
function P.history(adapter,scope,measurements)
    local s=P.copyData(scope)
    if not s or not P.scope(s.character,s.world,s.config,s.clientVersion) or not num(s.version) or s.version%1~=0 then return nil,'invalid_scope' end
    for _,k in ipairs({'read','write','encode','decode'}) do if type(adapter)~='table' or type(adapter[k])~='function' then return nil,'missing_adapter_'..k end end
    if type(measurements)~='table' or type(measurements.export)~='function' then return nil,'measurements_required' end
    local prefix='combo_lab_measurements_v1_'..hex(s.character)..'_'..hex(s.world)..'_'..hex(s.config)..'_'..string.format('%.0f',s.clientVersion)..'_'..string.format('%.0f',s.version)..'_'
    local h={}
    local function filename(id) if not str(id) then return nil end;local f=prefix..hex(id)..'.json';if #f>240 then return nil end;return f end
    local function validate(record)
        local d,why=P.copyData(record);if not d then return nil,why end
        if type(d)~='table' or d.schema~='combo-lab-workflow-record-v1' or d.version~=1 or not str(d.id) or not P.equalData(d.scope,s) or d.validated~=false or d.canExecute~=false then return nil,'invalid_history_record' end
        local m,e=measurements.export(d.measurements,s,d.context);if not m then return nil,e end
        if d.captureId~=m.captureId then return nil,'capture_mismatch' end
        d.measurements=m;return d
    end
    function h:load(id,context)
        local file=filename(id);if not file then return nil,'invalid_record_id' end
        local ok,raw=pcall(adapter.read,file);if not ok then return nil,'history_read_failed' end
        if raw==nil then return nil,'history_not_found' end
        if type(raw)~='string' or #raw>4194304 then return nil,'history_bytes_limit' end
        local good,d=pcall(adapter.decode,raw);if not good then return nil,'history_decode_failed' end
        local clean,why=validate(d);if not clean then return nil,why end
        if clean.id~=id or not P.equalData(clean.context,context) then return nil,'history_context_or_id_mismatch' end
        return clean
    end
    function h:save(record)
        local d,why=validate(record);if not d then return nil,why end
        local file=filename(d.id);if not file then return nil,'filename_limit' end
        local ok,raw=pcall(adapter.encode,d)
        if not ok or type(raw)~='string' or #raw>4194304 then return nil,'history_encode_or_bytes_limit' end
        local decoded,back=pcall(adapter.decode,raw)
        if decoded then back=P.copyData(back) end
        if not decoded or not P.equalData(d,back) then return nil,'history_codec_loss' end
        local readOk,old=pcall(adapter.read,file);if not readOk then return nil,'history_read_failed' end
        if old~=nil and old~=raw then return nil,'history_collision' end
        if old==nil then local wrote,result=pcall(adapter.write,file,raw);if not wrote or result~=true then return nil,'history_write_unverified' end end
        local verify,bytes=pcall(adapter.read,file);if not verify or bytes~=raw then return nil,'history_readback_mismatch' end
        return {id=d.id,filename=file,verified=true,atomic=false}
    end
    return h
end
return P
