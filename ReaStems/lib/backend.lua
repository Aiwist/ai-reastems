local here = debug.getinfo(1, 'S').source:sub(2):match('^(.*)[/\\]')
local J = dofile(here .. '/json.lua')
local Support = dofile(here .. '/support_zip.lua')
local Storage = dofile(here .. '/storage.lua')
local Audio = dofile(here .. '/stem_audio.lua')
local Identity = dofile(here .. '/drum_source.lua')
local Hidden = dofile(here .. '/hidden_runner.lua')
local Preview = dofile(here .. '/preview.lua')
local Runtime = dofile(here .. '/audio_cpp_runtime.lua')
local rate, chunk_size, tail = 44100, 4096, 11025
local function payload_header(frames)
  return 'RIFF' .. string.pack('<I4', 36 + frames * 8) .. 'WAVEfmt ' ..
    string.pack('<I4I2I2I4I4I2I2', 16, 3, 2, rate, rate * 8, 8, 32) ..
    'data' .. string.pack('<I4', frames * 8)
end

local function describe(r, item)
  local take = r.GetActiveTake(item)
  assert(take and not r.TakeIsMIDI(take), 'Нужен аудиоайтем с активным тейком.')
  local _, item_id = r.GetSetMediaItemInfo_String(item, 'GUID', '', false)
  local _, take_id = r.GetSetMediaItemTakeInfo_String(take, 'GUID', '', false)
  local track = r.GetMediaItem_Track(item)
  local _, name = r.GetTrackName(track, '')
  local readable, state = r.GetItemStateChunk(item, '', false)
  assert(readable and #state <= 4194304, 'Не удалось прочитать параметры аудио.')
  return { item_guid = item_id, take_guid = take_id, track_guid = r.GetTrackGUID(track),
    position = r.GetMediaItemInfo_Value(item, 'D_POSITION'), duration = r.GetMediaItemInfo_Value(item, 'D_LENGTH'),
    name = r.GetTakeName(take) or '', track_name = name or '', fingerprint = Identity.fingerprint(state) }
end

local function present(path, size)
  local file = path and io.open(path, 'rb')
  if not file then return false end
  local valid = file:read(4) == 'GGUF' and file:seek('end') == size
  file:close()
  return valid
end

return function(r, directory, section)
  local storage = Storage.new(r, section)
  local root = storage.root
  local manifest = J.load_json(directory .. '/manifest.json', {})
  local catalog = J.load_json(directory .. '/models_catalog.json')
  assert(catalog and catalog.schema == 1, 'Каталог моделей Ai ReaStems недоступен.')
  local self = {phase = 'idle', storage = storage, models = catalog, audio = Audio, fonts = directory .. '/fonts/'}
  local engine, engine_ready, last_engine_scan = nil, false, -math.huge

  local ready_files, last_scan = {}, -math.huge
  local kit = 'mdx23c_drumsep'
  function self:uses_stems(id)
    local model = catalog.models[id]
    return model ~= nil and model.engine == 'stems.cpp'
  end
  self.repair_models = {}
  self.drum_spec = catalog.drum_runtime
  local function drum_runtime_present()
    local state = J.load_json(root .. '/runtime/stems-current.json')
    local spec = catalog.drum_runtime
    self.drum_previous = nil
    if type(state) == 'table' and state.schema == 1 and type(state.current) == 'table' then
      spec = state.current
      if type(state.previous) == 'table' then self.drum_previous = state.previous.version end
    end
    if type(spec.version) ~= 'string' or not spec.version:match('^%d+%.%d+%.%d+$') or
       spec.root ~= 'runtime/stems-v' .. spec.version or type(spec.files) ~= 'table' or
       #spec.files < 4 or #spec.files > 128 then return false end
    self.drum_spec = spec
    for _, part in ipairs(spec.files) do
      if type(part) ~= 'table' or type(part.file) ~= 'string' or not part.file:match('^[%w_][%w_.%-]*$') then return false end
      local f = io.open(root .. '/' .. spec.root .. '/' .. part.file, 'rb')
      if not f then return false end
      local size = f:seek('end')
      f:close()
      if size ~= part.bytes then return false end
    end
    return true
  end
  local function refresh_models(force)
    local now = r.time_precise()
    if not force and now - last_scan < 2 then return end
    last_scan = now
    ready_files = {}
    self.kit_runtime_ready = drum_runtime_present()
    local prior = storage:other_model_folders()
    for _, id in ipairs(catalog.order) do
      local info = catalog.models[id]
      local path = storage.model_folder .. '/' .. info.file
      if not present(path, info.bytes) then
        path = nil
        for _, old in ipairs(prior) do
          local candidate = old .. '/' .. info.file
          if present(candidate, info.bytes) then path = candidate; break end
        end
        if not path then
          local shared = Runtime.store(directory, storage.local_data) .. '/models/' .. info.folder .. '/' .. info.file
          if present(shared, info.bytes) then path = shared end
        end
      end
      ready_files[id] = path
    end
  end
  function self:stem_registration(id)
    refresh_models(false)
    if self:uses_stems(id) and not self.kit_runtime_ready then return nil end
    if self.repair_models[id] == ready_files[id] then return nil end
    return ready_files[id]
  end
  function self:split_kit(id)
    if self.job and self.job.action == 'separate' then return self.job.split_kit == true end
    return catalog.models[id].category == 'mix' and self.kit_enabled[id] == true and self:stem_registration(kit) ~= nil
  end
  function self:stem_names(id, split)
    local names = catalog.models[id].stems
    if not split then return names end
    local output = {}
    for _, name in ipairs(names) do if name ~= 'drums' then output[#output+1] = name end end
    for _, name in ipairs(catalog.models[kit].stems) do output[#output+1] = name end
    return output
  end

  local ok, prefs = pcall(J.decode, r.GetExtState(section, 'separation'))
  prefs = ok and type(prefs) == 'table' and prefs or {}
  self.preview, self.history = Preview.new(r,Audio), {}
  self.review_enabled = prefs.review ~= false
  self.at_end = prefs.at_end == true
  self.kit_enabled = type(prefs.kit_enabled) == 'table' and prefs.kit_enabled or {}
  self.kit_device = prefs.kit_device == 'cpu' and 'cpu' or 'auto'
  self.split_model = prefs.model
  if not catalog.models[self.split_model] then
    self.split_model = catalog.order[1]
    for _, id in ipairs(catalog.order) do
      if self:stem_registration(id) then self.split_model = id; break end
    end
  end
  self.split_outputs = type(prefs.outputs) == 'table' and prefs.outputs or {}

  -- Keep the isolated noise/echo available for review without importing it by default.
  for _, id in ipairs(catalog.order) do
    local entry = catalog.models[id]
    if entry.category == 'cleanup' and type(self.split_outputs[id]) ~= 'table' then
      self.split_outputs[id] = {[entry.stems[2]] = false}
    end
  end

  function self:save_settings()
    prefs.kit_enabled, prefs.kit_device = self.kit_enabled, self.kit_device
    prefs.review, prefs.at_end = self.review_enabled, self.at_end
    prefs.model, prefs.outputs = self.split_model, self.split_outputs
    r.SetExtState(section, 'separation', J.encode(prefs), true)
  end
  function self:busy()
    return self.phase ~= 'idle'
  end
  local mode = Runtime.backend(directory) or (r.GetExtState(section, 'device') == 'cpu' and 'cpu' or 'auto')
  self.devices = {}
  function self:device() return mode end
  function self:gpu()
    if mode == 'cpu' then return end
    local saved = r.GetExtState(section, 'gpu_' .. (self:engine().variant or ''))
    for _, gpu in ipairs(self.devices) do
      if saved == gpu.pci .. '/' .. gpu.name then return gpu end
    end
  end
  function self:select_gpu(gpu)
    r.SetExtState(section, 'gpu_' .. self:engine().variant, gpu and (gpu.pci .. '/' .. gpu.name) or '', true)
  end
  function self:engine_log()
    return J.read(root .. '/audio_cpp.log')
  end
  function self:engine()
    local now = r.time_precise()
    if now - last_engine_scan >= 1 then
      engine, engine_ready = Runtime.get(r, directory, storage.local_data)
      last_engine_scan = now
    end
    return engine, engine_ready and self.checked_directory == engine.directory
  end
  function self:available_update()
    return self.engine_update
  end
  function self:installed_engines()
    return Runtime.installed(r, self:engine().shared)
  end
  function self:refresh_selection()
    local project = r.EnumProjects(-1, '')
    local items, signature = Audio.selected(r)
    local revision = r.GetProjectStateChangeCount(project)
    if self.project == project and self.selection_signature == signature and self.revision == revision then return end
    self.project, self.selection_signature, self.revision = project, signature, revision
    self.binding, self.selection_issue = nil, nil
    if #items == 0 then return end
    local valid, source, track = pcall(Audio.snapshot, r, J, items, describe)
    if valid then self.binding = {project_ptr = project, items = items, source = source, track = track}
    else self.selection_issue = tostring(source):gsub('^.-%.lua:%d+: ', '') end
  end
  local function guard()
    local binding = assert(self.binding, 'Выберите исходное аудио.')
    assert(binding.project_ptr == r.EnumProjects(-1, ''), 'Откройте исходный проект.')
    local revision = r.GetProjectStateChangeCount(binding.project_ptr)
    if revision ~= binding.checked_revision then
      local source = Audio.snapshot(r, J, binding.items, describe)
      assert(source.fingerprint == binding.source.fingerprint, 'Исходное аудио изменилось. Запустите разделение снова.')
      binding.checked_revision = revision
    end
    return binding
  end

  local function launch(mode)
    local job = self.job
    local ran, detail = pcall(Hidden.launch, r, directory, root, job.work, mode)
    if not ran then
      if not r.file_exists(job.work .. '/worker.json') then error(detail, 0) end
      self.warning = tostring(detail)
    end
  end
  local function new_job(config)
    assert(not self:busy() and not storage.restart_required, 'Дождитесь завершения операции или перезапустите Ai ReaStems.')
    storage:prepare()
    local id = r.genGuid():gsub('[^%x]', '')
    local work = root .. '/stems_jobs/' .. id
    r.RecursiveCreateDirectory(work, 0)
    self.last_action = config.action
    self.job = {id = id, work = work, action = config.action, operation = config.operation, model = config.model, started = r.time_precise()}
    self.error, self.warning, self.cancel_requested, self.progress = nil, nil, false, 0
    self.windows_done, self.windows_total, self.indeterminate = nil, nil, false
    config.schema, config.id = 1, id
    assert(J.save_json(work .. '/config.json', config), 'Не удалось подготовить задание Ai ReaStems.')
  end
  local function start_component(config)
    new_job(config)
    self.phase, self.message = 'running', 'Запуск…'
    r.SetExtState(section, 'component_job', self.job.id, true)
    launch('Run')
  end
  function self:install(id)
    assert(catalog.models[id], 'Неизвестная модель.')
    start_component({action = 'install', model = id, folder = storage.model_folder,
      existing_weights = self:uses_stems(id) and ready_files[id] or nil})
  end
  function self:request_drum_engine(operation)
    local latest = self.drum_update
    if operation == 'install' then
      assert(latest and latest.available, 'Сначала проверьте обновления stems.cpp.')
    end
    self.drum_update = nil
    start_component({action='drum_engine', model=kit, operation=operation, language=self.language,
      runtime_version=operation=='install' and latest.version or nil})
  end
  function self:drum_log()
    return J.read(root .. '/stems_cpp.log')
  end
  function self:request_engine(operation, update)
    self.engine_update, self.cleanup, self.releases = nil, nil, nil
    start_component({action = 'engine', operation = operation, directory = update and update.directory,
      runtime_version = update and update.version,
      confirmed = update and update.confirmed,
      variant = update and update.variant or mode})
  end

  local function release_input()
    for _, part in ipairs(self.parts or {}) do r.DestroyAudioAccessor(part.accessor) end
    self.parts = nil
    if self.file then self.file:close(); self.file = nil end
  end
  function self:separate(id, marked)
    self.selection_signature = nil
    self:refresh_selection()
    local binding = guard()
    local split = self:split_kit(id)
    local choices = {}
    for _, stem in ipairs(self:stem_names(id, split)) do if marked[stem] ~= false then choices[stem] = true end end
    assert(next(choices), 'Выберите хотя бы один стем.')
    refresh_models(true)
    local weights = assert(self:stem_registration(id), 'Сначала установите выбранную модель.')
    local kit_weights, engine_dir, gpu
    if split then kit_weights = assert(self:stem_registration(kit), 'Установите MDX23C DrumSep в настройках.') end
    local direct = self:uses_stems(id)
    if not direct then
      local runtime, ready = self:engine()
      assert(ready, 'Установите или подключите audio.cpp в настройках.')
      engine_dir, gpu = runtime.directory, self:gpu()
    end
    local frames = math.floor(binding.source.duration * rate + .5)
    assert(frames > 0, 'Выберите более длинный фрагмент.')
    new_job({action = 'separate', model = id, weights = weights, device = direct and self.kit_device or mode,
      split_kit = split, kit_weights = kit_weights, input_frames = frames + rate + tail,
      directory = engine_dir, gpu = gpu and gpu.index, pci = gpu and gpu.pci, duration = binding.source.duration})
    self.job.weights, self.job.split_kit, self.job.kit_weights = weights, split, kit_weights

    self.choices = choices
    self.frames = frames
    self.offset, self.parts = 0, {}
    for _, item in ipairs(binding.items) do
      local source = describe(r, item)
      local access = assert(r.CreateTakeAudioAccessor(r.GetActiveTake(item)), 'Не удалось прочитать исходное аудио.')
      local part = {accessor = access, position = source.position}
      self.parts[#self.parts + 1] = part
      part.origin = r.GetAudioAccessorStartTime(access)
      local available = math.max(0, r.GetAudioAccessorEndTime(access) - part.origin)
      part.duration = math.floor(math.min(source.duration, available) * rate) / rate
    end
    self.file = assert(io.open(self.job.work .. '/input.wav', 'wb'), 'Не удалось создать WAV.')
    assert(self.file:write(payload_header(self.frames + rate + tail), string.rep('\0', rate * 8)))
    self.phase, self.message = 'exporting', 'Подготовка аудио…'
  end

  local function export_chunk()
    local binding = guard()
    local count = math.min(chunk_size, self.frames - self.offset)
    local samples = {}
    for index = 1, count * 2 do samples[index] = 0 end
    local time = binding.source.position + self.offset / rate
    for _, part in ipairs(self.parts) do
      local first = math.max(0, math.ceil((part.position - time) * rate - 1e-7))
      local last = math.min(count, math.ceil((part.position + part.duration - time) * rate - 1e-7))
      if last > first then
        local size = last - first
        local buffer = r.new_array(size * 2)
        buffer.clear()
        local at = part.origin + time + first / rate - part.position
        local read = r.GetAudioAccessorSamples(part.accessor, rate, 2, at, size, buffer)
        assert(type(read) == 'number' and read >= 0, 'Не удалось прочитать исходное аудио.')
        local values = buffer.table()
        for index = 1, size * 2 do samples[first * 2 + index] = samples[first * 2 + index] + (values[index] or 0) end
      end
    end
    for first = 1, #samples, 512 do
      local last = math.min(#samples, first + 511)
      assert(self.file:write(string.pack('<' .. string.rep('f', last - first + 1), table.unpack(samples, first, last))))
    end
    self.offset = self.offset + count
    self.progress = .1 * self.offset / self.frames
    if self.offset == self.frames then
      assert(self.file:write(string.rep('\0', tail * 8)))
      local closed, detail = self.file:close()
      self.file = nil
      assert(closed, detail)
      release_input()
      self.phase = 'running'
      self.job.compute_started = r.time_precise()
      local engine_name = catalog.models[self.job.model].engine
      self.message = (self.language == 'en' and 'Starting ' or 'Запуск ') .. engine_name .. '…'
      launch('Run')
    end
  end

  local function clean_import()
    for _, path in ipairs(self.pending_wavs or {}) do
      os.remove(path)
      os.remove(path .. '.reapeaks')
    end
    self.pending_wavs = nil
  end

  -- Validate every path before it reaches the waveform reader, SWS or import.
  local function checked_result(result)
    local binding = guard()
    local names, by_name, files = self:stem_names(self.job.model, self.job.split_kit), {}, {}
    local prefix = root:gsub('\\', '/') .. '/stems_jobs/'
    assert(#result.stems == #names, 'Неожиданное количество стемов.')
    for _,stem in ipairs(result.stems) do
      local wav = stem.wav:gsub('\\','/')
      local id,part = wav:sub(#prefix+1):match('^(%x+)/stems/([a-z_]+)%.wav$')
      assert(wav:sub(1,#prefix):lower()==prefix:lower() and id and #id==32 and part==stem.name and
        not by_name[part], 'Не удалось проверить путь стема.')
      by_name[part]=wav
    end
    for _,name in ipairs(names) do
      local wav=assert(by_name[name],'Нет стема: '..name)
      local spec=Audio.wav(wav)
      assert(spec.frames>=spec.rate+math.floor(binding.source.duration*spec.rate+.5),'Стем короче исходного аудио.')
      files[#files+1]={name=name,wav=wav,spec=spec,peaks={}}
    end
    return {stems=files,seconds=binding.source.duration,backend=result.backend,kit_backend=result.kit_backend,cached=result.cached,
      model=self.job.model,split_kit=self.job.split_kit,project=binding.project_ptr,key=binding.source.fingerprint,time=os.date('%H:%M:%S'),
      original={wav=self.job.work..'/input.wav'}}
  end

  local function open_review(result)
    self.review,self.phase,self.progress=result,'review',1
    self.windows_done,self.windows_total,self.indeterminate=nil,nil,false
    self.message,self.warning,self.error=nil,nil,nil
  end
  function self:revisit(entry)
    assert(not self:busy() and not storage.restart_required)
    self:refresh_selection()
    local binding=guard()
    assert(binding.project_ptr==entry.project and binding.source.fingerprint==entry.key,
      'Выберите исходные аудиофрагменты этого разделения.')
    self.job={id=r.genGuid():gsub('[^%x]',''),action='separate',model=entry.model,split_kit=entry.split_kit,started=r.time_precise()}
    self.cancel_requested=false
    open_review(entry)
  end

  local function begin_import(result)
    local binding = guard()
    local top = Audio.media_folder(r, binding.project_ptr, self.job.id)
    r.RecursiveCreateDirectory(top, 0)
    self.pending_wavs = {}
    self.phase, self.progress = 'importing', .90
    self.windows_done, self.windows_total, self.indeterminate = nil, nil, false
    self.message = result.cached and 'Стемы взяты из кэша. Сохранение WAV…' or 'Сохранение WAV…'
    self.importer = coroutine.create(function()
      local files, expected = {}, 0
      for _ in pairs(self.choices) do expected = expected + 1 end
      local function checkpoint()
        coroutine.yield()
        assert(not self.cancel_requested, 'Операция отменена.')
      end
      for _, stem in ipairs(result.stems) do
        if self.choices[stem.name] then
          local stem_id, wav = stem.name, stem.wav
          self.message = string.format(self.language == 'en' and 'Saving WAV %d/%d · %s' or 'Сохранение WAV %d/%d · %s',
            #files + 1, expected, stem_id)
          local path = top .. '/' .. Audio.track_name(stem_id) .. '.wav'
          Audio.trim(wav, path, 1, binding.source.duration, checkpoint, function()
            self.pending_wavs[#self.pending_wavs + 1] = path
          end)
          self.progress = .90 + .09 * (#files + .5) / expected
          Audio.build_peaks(r, path, checkpoint)
          self.progress = .90 + .09 * (#files + 1) / expected
          files[#files + 1] = {name = stem_id, path = path}
        end
      end
      guard()
      assert(#files == expected and expected > 0, 'Движок не вернул все выбранные стемы.')
      local kit_stems = (result.model == kit or result.split_kit) and catalog.models[kit].stems
      local _, folder = Audio.insert_stems(r, binding.project_ptr, binding.track, binding.source, files, self.at_end, kit_stems)
      self.pending_wavs = nil
      local english = self.language == 'en'
      self.progress, self.message = 1, (english and 'Audio tracks created: ' or 'Создано аудиодорожек: ') .. #files ..
        (folder and (english and ' · drums folder' or ' · папка drums') or '') ..
        (result.cached and (english and ' · cached' or ' · кэш') or '') .. ' · ' .. (result.backend or ''):upper() ..
        (result.kit_backend and ' + ' .. result.kit_backend:upper() or '')
    end)
  end

  function self:insert_review(marked)
    local reviewed=assert(self.review)
    self.preview:stop()
    self.choices={}
    for _,stem in ipairs(reviewed.stems) do
      if marked[stem.name]~=false then self.choices[stem.name]=true end
    end
    assert(next(self.choices),'Выберите хотя бы один стем.')
    self.job.started=r.time_precise()
    self.review=nil
    begin_import(reviewed)
  end

  function self:fail(problem)
    self.preview:stop()
    self.review=nil
    if self.job and self.job.action ~= 'separate' then r.DeleteExtState(section, 'component_job', true) end
    if self.phase == 'running' and self.job then
      pcall(J.write, self.job.work .. '/cancel.request', 'cancel\n')
    end
    release_input()
    clean_import()
    self:record_error(problem)
    self.phase, self.importer, self.job = 'idle', nil, nil
    self.message = self.error:match('^[^\r\n]*'):gsub('^.-%.lua:%d+: ', '')
  end
  local function diagnostics(problem, job, phase)
    local engine = self:engine()
    local direct = job and (job.action == 'drum_engine' or self:uses_stems(job.model))
      or (not job and self:uses_stems(self.split_model))
    return {
      app = 'Ai ReaStems', version = manifest.version, reaper = r.GetAppVersion(), os = r.GetOS(),
      engine = direct and 'stems.cpp' or engine.version and ('audio.cpp ' .. engine.version),
      stems_cpp = (direct or (job and job.split_kit)) and self.drum_spec.version or nil,
      variant = direct and 'vulkan/cpu' or engine.variant, backend = direct and self.kit_device or mode, storage_mode = storage.mode, phase = phase,
      model = job and job.model or self.split_model, action = job and job.action,
      job_id = job and job.id, error = tostring(problem or ''),
    }
  end
  function self:record_error(problem, phase)
    self.error = tostring(problem)
    self.report_message = nil
    self.last_diagnostics = diagnostics(problem, self.job, phase or self.phase)
    pcall(Support.record, r, J, root, self.last_diagnostics, Support.prefixes(r, storage))
  end
  function self:save_error_report()
    local summary = self.last_diagnostics or diagnostics(self.error, self.job, self.phase)
    return Support.create(r, J, root, summary, Support.prefixes(r, storage), summary.job_id)
  end
  function self:cancel()
    if self.phase == 'review' then
      self.preview:stop()
      self.review,self.job,self.phase,self.message,self.warning=nil,nil,'idle',nil,nil
      self.selection_signature=nil
      self:refresh_selection()
      return
    elseif self.phase == 'running' then
      assert(J.write(self.job.work .. '/cancel.request', 'cancel\n'))
    elseif self.phase == 'exporting' then
      release_input()
      self.phase, self.job = 'idle', nil
      self.message = self.language == 'en' and 'Cancelled.' or 'Операция отменена.'
      return
    end
    self.cancel_requested = true
    self.message = 'Операция отменяется…'
  end
  function self:shutdown()
    self.preview:stop()
    if self.job and self.job.action == 'separate' then
      if self.phase == 'importing' and self.importer then
        self.cancel_requested = true
        coroutine.resume(self.importer)
      else
        self:cancel()
      end
    end
    release_input()
    clean_import()
  end

  local pending = r.GetExtState(section, 'component_job')
  if #pending == 32 and pending:match('^%x+$') then
    local work = root .. '/stems_jobs/' .. pending
    local cfg = J.load_json(work .. '/config.json', {})
    if cfg.id == pending and (cfg.action == 'engine' or cfg.action == 'install' or cfg.action == 'drum_engine') then
      self.last_action = cfg.action
      self.job = {id = pending, work = work, action = cfg.action, operation = cfg.operation, model = cfg.model, started = r.time_precise()}
      self.phase = 'running'
    else
      r.DeleteExtState(section, 'component_job', true)
    end
  end
  function self:tick()
    local worked, problem = xpcall(function()
      if self.phase == 'idle' then
        if self.attach_pending then self:attach_shared_engine() end
        self:refresh_selection()
        return
      end
      if self.phase == 'review' then
        guard()
        self.preview:tick(self.review)
        return
      end
      if self.phase == 'exporting' then export_chunk(); return end
      if self.phase == 'importing' then
        local deadline = r.time_precise() + .008
        repeat
          local resumed, issue = coroutine.resume(self.importer)
          assert(resumed, issue)
          if coroutine.status(self.importer) == 'dead' then
            self.phase, self.importer, self.job = 'idle', nil, nil
            break
          end
        until r.time_precise() >= deadline
        return
      end
      local job = self.job
      local result = storage:read(job.work .. '/result.json')
      if result and result.job_id == job.id then
        if job.action ~= 'separate' then r.DeleteExtState(section, 'component_job', true) end
        if not result.ok and not result.cancelled then
          if job.action == 'separate' and result.repair_model == job.model then
            self.repair_models[job.model] = job.weights
          elseif job.split_kit and result.repair_model == kit then
            self.repair_models[kit] = job.kit_weights
          end
          self:record_error(result.message)
          self.phase = 'idle'
          self.job = nil
          self.message = self.error:match('^[^\r\n]*')
          return
        end
        if result.ok and job.action == 'separate' and self.cancel_requested then
          self.phase, self.job, self.message = 'idle', nil, 'Операция отменена.'
          return
        end
        if result.ok and job.action == 'separate' then
          local completed=checked_result(result)
          table.insert(self.history,1,completed)
          if #self.history>6 then table.remove(self.history) end
          if self.review_enabled then open_review(completed) else begin_import(completed) end
        else
          self.phase, self.job = 'idle', nil
          self.progress, self.message = 1, result.message or 'Операция отменена.'
          if job.action == 'engine' then
            last_engine_scan = -math.huge
            self.engine_update = result.latest
            self.releases, self.cleanup = result.releases, result.cleanup
            if result.ok and result.directory then
              self.checked_directory, self.devices = result.directory, result.devices or {}
              mode = result.backend or 'auto'
              self.engine_revision = (self.engine_revision or 0) + 1
              if job.operation == 'attach' then self.message = nil end
            end
          elseif job.action == 'drum_engine' and result.ok then
            self.drum_update = result.latest
            if result.version then self.repair_models[kit] = nil end
          elseif job.action == 'install' and result.ok then
            if self:uses_stems(job.model) then self.drum_update = nil end
            self.repair_models[job.model] = nil
          end
          refresh_models(true)
        end
        return
      end
      local now = r.time_precise()
      if not job.polled or now - job.polled >= .25 then
        job.polled = now
        local status = storage:read(job.work .. '/status.json')
        if status and status.job_id == job.id and not self.cancel_requested then
          self.message = status.message
          if job.action == 'separate' then
            local done, total = tonumber(status.windows_done), tonumber(status.windows_total)
            local counted = done and total and total > 0 and done >= 0 and done <= total
            self.indeterminate = not counted
            self.windows_done = counted and done or nil
            self.windows_total = counted and total or nil
            if counted then
              local fraction = done / total
              if job.split_kit then fraction = ((status.family == kit and 1 or 0) + fraction) / 2 end
              self.progress = .10 + .80 * fraction
            end
          elseif status.total and status.total > 0 then
            self.progress = math.max(0, math.min(1, status.bytes / status.total))
          end
        end
      end
      if now - (job.compute_started or job.started) >= 30 and (not job.checked or now - job.checked >= 30) then
        job.checked = now
        launch('Check')
      end
    end, debug.traceback)
    if not worked then self:fail(problem) end
  end
  self:refresh_selection()
  function self:attach_shared_engine()
    self.attach_pending = self:busy()
    if self.attach_pending then return end
    local runtime = self:engine()
    if not runtime.directory and #self:installed_engines() == 0 then return end
    self:request_engine('attach')
  end
  return {module = self, models = catalog, audio = Audio, fonts = self.fonts}
end
