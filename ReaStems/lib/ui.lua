-- Ai ReaStems · Aiwist. Main window and component settings.
local here=debug.getinfo(1,'S').source:sub(2):match('^(.*)[/\\]')
return function(reaper, backend, settings, name, version, save)
local FONT = {}
local module = backend.module
local settings_anchor_x, settings_anchor_y
local folder_drafts = {}
local installed_engines
local function ui_size(size)
  return math.max(1, math.floor(size * settings.scale + 0.5))
end

local TK_LIGHT = {
  bg = 0xE6EAF1FF, bg_elev = 0xF3F6FBFF, card = 0xFFFFFFFF,
  title_bg = 0xE6EAF1FF,
  card_hover = 0xF3F6FAFF, prompt_bg = 0xFFFFFFFF,
  border = 0x465F8C42, border_str = 0x465F8C5C,
  text = 0x0F1824FF, text_muted = 0x475467FF, text_faint = 0x5E6A7CFF,
  accent = 0x3F63A8FF, accent_ui = 0x89A4E4FF, accent_soft = 0xBDD1EEFF,
  accent_text = 0xFFFFFFFF, input_bg = 0xECEFF5FF,
  green = 0x217548FF, red = 0xC14747FF, amber = 0x8A5A12FF,
  footer_bg = 0x00000005,
}
local TK_DARK = {
  bg = 0x1D2428FF, bg_elev = 0x21292EFF, card = 0x273238FF,
  title_bg = 0x090A0BFF,
  card_hover = 0x35383BFF, prompt_bg = 0x24272AFF,
  border = 0xFFFFFF24, border_str = 0xFFFFFF2A,
  text = 0xE6E8EAFF, text_muted = 0xA0A4A8FF, text_faint = 0x7A7E82FF,
  accent = 0xF0B84FFF, accent_ui = 0x8C682DFF, accent_soft = 0x3B3020FF,
  accent_text = 0x102124FF, input_bg = 0x171D20FF,
  green = 0x66CC66FF, red = 0xD46F6FFF, amber = 0xF0B84FFF,
  footer_bg = 0x00000026,
}
local TK_CYAN = {
  bg = 0x1D2428FF, bg_elev = 0x21292EFF, card = 0x273238FF,
  title_bg = 0x090A0BFF,
  card_hover = 0x35383BFF, prompt_bg = 0x24272AFF,
  border = 0x7BA7AE28, border_str = 0x86BBC55A,
  text = 0xE6E8EAFF, text_muted = 0xA0A4A8FF, text_faint = 0x7A7E82FF,
  accent = 0x6ED6D4FF, accent_ui = 0x2B778CFF, accent_soft = 0x213B3EFF,
  accent_text = 0x102124FF, input_bg = 0x171D20FF,
  green = 0x66CC66FF, red = 0xD46F6FFF, amber = 0x6ED6D4FF,
  footer_bg = 0x00000026,
}
local TK_LILAC = setmetatable({
  bg=0x21232EFF, card=0x2A2C39FF, bg_elev=0x2B2C39FF, input_bg=0x1A1B24FF,
  border=0xB7ADED36, border_str=0xB7ADED60, accent=0xC0B4FFFF, accent_ui=0x6353A6FF,
  accent_soft=0x38344FFF, card_hover=0x3D3B4DFF,
}, {__index=TK_CYAN})
local TK = TK_CYAN

local function ui_text(ru, en)
  return settings.language == "ru" and ru or en
end

local function push_font(c, font, size)
  if not font then return false end
  reaper.ImGui_PushFont(c, font, ui_size(size))
  return true
end

local function pop_font(c, pushed)
  if pushed then reaper.ImGui_PopFont(c) end
end

local function calc_text(c, font, size, text)
  local pushed = push_font(c, font, size)
  local w, h = reaper.ImGui_CalcTextSize(c, text)
  pop_font(c, pushed)
  return w or 0, h or size
end

local function dl_text(dl, font, size, x, y, color, text)
  if font then
    reaper.ImGui_DrawList_AddTextEx(dl, font, ui_size(size), x, y, color, text)
  else
    reaper.ImGui_DrawList_AddText(dl, x, y, color, text)
  end
end

local function lerp_u32(a, b, t)
  local ar, ag, ab, aa = (a >> 24) & 0xFF, (a >> 16) & 0xFF, (a >> 8) & 0xFF, a & 0xFF
  local br, bg, bb, ba = (b >> 24) & 0xFF, (b >> 16) & 0xFF, (b >> 8) & 0xFF, b & 0xFF
  local it = 1 - t
  return ((math.floor(ar * it + br * t) & 0xFF) << 24)
       | ((math.floor(ag * it + bg * t) & 0xFF) << 16)
       | ((math.floor(ab * it + bb * t) & 0xFF) << 8)
       |  (math.floor(aa * it + ba * t) & 0xFF)
end

local function select_palette()
  TK = settings.theme == "light" and TK_LIGHT
    or settings.theme == "lilac" and TK_LILAC
    or settings.theme == "cyan" and TK_CYAN
    or TK_DARK
end

local function push_theme(c)
  select_palette()
  local colors = {
    { reaper.ImGui_Col_WindowBg(), TK.bg },
    { reaper.ImGui_Col_ChildBg(), TK.bg },
    { reaper.ImGui_Col_PopupBg(), TK.bg_elev },
    { reaper.ImGui_Col_TitleBg(), TK.title_bg },
    { reaper.ImGui_Col_TitleBgActive(), TK.title_bg },
    { reaper.ImGui_Col_TitleBgCollapsed(), TK.title_bg },
    { reaper.ImGui_Col_Text(), TK.text },
    { reaper.ImGui_Col_TextDisabled(), TK.text_faint },
    { reaper.ImGui_Col_Border(), TK.border },
    { reaper.ImGui_Col_Separator(), TK.border },
    { reaper.ImGui_Col_FrameBg(), TK.input_bg },
    { reaper.ImGui_Col_FrameBgHovered(), TK.prompt_bg },
    { reaper.ImGui_Col_FrameBgActive(), TK.prompt_bg },
    { reaper.ImGui_Col_Button(), TK.card },
    { reaper.ImGui_Col_ButtonHovered(), TK.card_hover },
    { reaper.ImGui_Col_ButtonActive(), lerp_u32(TK.card_hover, TK.accent_ui, 0.35) },
    { reaper.ImGui_Col_Header(), TK.card },
    { reaper.ImGui_Col_HeaderHovered(), TK.card_hover },
    { reaper.ImGui_Col_HeaderActive(), lerp_u32(TK.card_hover, TK.accent_ui, 0.30) },
    { reaper.ImGui_Col_PlotHistogram(), TK.accent },
    { reaper.ImGui_Col_PlotHistogramHovered(), TK.accent },
    { reaper.ImGui_Col_TableHeaderBg(), TK.card },
    { reaper.ImGui_Col_TableBorderStrong(), TK.border_str },
    { reaper.ImGui_Col_TableBorderLight(), TK.border },
    { reaper.ImGui_Col_TableRowBg(), 0x00000000 },
    { reaper.ImGui_Col_TableRowBgAlt(), TK.footer_bg },
    { reaper.ImGui_Col_CheckMark(), TK.accent },
    { reaper.ImGui_Col_ScrollbarBg(), 0x00000000 },
    { reaper.ImGui_Col_ScrollbarGrab(), TK.border_str },
    { reaper.ImGui_Col_ScrollbarGrabHovered(), TK.accent_ui },
    { reaper.ImGui_Col_ScrollbarGrabActive(), TK.accent },
  }
  for _, pair in ipairs(colors) do
    reaper.ImGui_PushStyleColor(c, pair[1], pair[2])
  end
  reaper.ImGui_PushStyleVar(c, reaper.ImGui_StyleVar_WindowBorderSize(), 0)
  reaper.ImGui_PushStyleVar(c, reaper.ImGui_StyleVar_WindowPadding(), ui_size(16), ui_size(13))
  reaper.ImGui_PushStyleVar(c, reaper.ImGui_StyleVar_FramePadding(), ui_size(9), ui_size(7))
  reaper.ImGui_PushStyleVar(c, reaper.ImGui_StyleVar_ItemSpacing(), ui_size(6), ui_size(6))
  reaper.ImGui_PushStyleVar(c, reaper.ImGui_StyleVar_FrameRounding(), 5)
  reaper.ImGui_PushStyleVar(c, reaper.ImGui_StyleVar_GrabRounding(), 5)
  reaper.ImGui_PushStyleVar(c, reaper.ImGui_StyleVar_ChildRounding(), 6)
  reaper.ImGui_PushStyleVar(c, reaper.ImGui_StyleVar_PopupRounding(), 7)
  reaper.ImGui_PushStyleVar(c, reaper.ImGui_StyleVar_ScrollbarSize(), 10)
  return #colors, 9
end

local function muted_text(c, text, wrap)
  local pushed = push_font(c, FONT.inter_reg, 11)
  reaper.ImGui_PushStyleColor(c, reaper.ImGui_Col_Text(), TK.text_muted)
  if wrap then reaper.ImGui_TextWrapped(c, text) else reaper.ImGui_Text(c, text) end
  reaper.ImGui_PopStyleColor(c)
  pop_font(c, pushed)
end

local function mono_text(c, color, text)
  local pushed = push_font(c, FONT.mono_reg, 10)
  reaper.ImGui_PushStyleColor(c, reaper.ImGui_Col_Text(), color)
  reaper.ImGui_Text(c, text)
  reaper.ImGui_PopStyleColor(c)
  pop_font(c, pushed)
end

local function model_label(model)
  return backend.models.models[model].label
end

local function action(fn)
  local ok, problem = xpcall(fn, debug.traceback)
  if not ok then module:fail(problem) end
end

local function draw_support(c, id)
  if reaper.ImGui_Button(c, ui_text("Сохранить отчёт об ошибке", "Save error report") .. "##report_" .. id) then
    local ok, result = pcall(module.save_error_report, module)
    module.report_message = ok and (ui_text("Отчёт сохранён", "Report saved") .. "\n" .. result) or tostring(result)
  end
  if module.report_message then muted_text(c, module.report_message, true) end
end

local draft, revision, release, build, log_text
local function variant_label(variant)
  if variant == "vulkan" then return "Vulkan" end
  if variant == "cpu" then return "CPU" end
  if variant and variant:match("^cuda") then return "CUDA " .. variant:sub(5) end
  return "—"
end

local function build_label(item)
  local size = item.bytes and string.format(" · %.1f MB", item.bytes / 1e6) or ""
  return item.version .. " · " .. variant_label(item.variant) .. size
end

local function draw_device(c)
  local engine, ready = module:engine()
  if not ready then
    muted_text(c, module:busy() and ui_text("Проверка…", "Checking…") or
      ui_text("Выберите сборку audio.cpp в настройках.", "Select an audio.cpp build in Settings."), true)
    return
  end
  local cpu = module:device() == "cpu" or engine.variant == "cpu"
  local selected = module:gpu()
  local device = selected or module.devices[1]
  local title = cpu and "CPU" or engine.variant == "vulkan" and "Vulkan" or "CUDA"
  if not cpu and device then title = title .. " · " .. device.name:gsub("^NVIDIA GeForce ", "") end
  if not selected and module:device() == "auto" then title = ui_text("Авто", "Auto") .. " (" .. title .. ")" end
  local pushed = push_font(c, FONT.inter_reg, 13)
  reaper.ImGui_SetNextItemWidth(c, -1)
  if reaper.ImGui_BeginCombo(c, "##gpu", title) then
    local function choose(mode, gpu)
      if module:device() == mode then action(function() module:select_gpu(gpu) end)
      else
        action(function()
          module:request_engine("backend", {variant=mode})
          module:select_gpu(gpu)
        end)
      end
    end
    local auto = ui_text("Авто", "Auto") .. " · " .. variant_label(engine.variant)
    if reaper.ImGui_Selectable(c, auto, module:device() == "auto") then choose("auto") end
    if engine.variant ~= "cpu" then
      for _, gpu in ipairs(module.devices) do
        local label = gpu.name .. " · " .. variant_label(engine.variant) .. "##gpu_" .. gpu.index
        if reaper.ImGui_Selectable(c, label, not cpu and gpu == selected) then
          choose(engine.variant == "vulkan" and "vulkan" or "cuda", gpu)
        end
      end
    end
    if reaper.ImGui_Selectable(c, ui_text("Только CPU", "CPU only"), module:device() == "cpu") then choose("cpu") end
    reaper.ImGui_EndCombo(c)
  end
  pop_font(c, pushed)
end

local function draw_engine_settings(c)
  if not reaper.ImGui_CollapsingHeader(c, ui_text("Движок разделения аудио · audio.cpp", "Stem separation engine · audio.cpp")) then return end
  local engine, ready = module:engine()
  if not draft or revision ~= module.engine_revision then
    revision, draft, build, release, installed_engines = module.engine_revision, module:device(), nil, nil, nil
  end
  if ready then
    reaper.ImGui_TextColored(c, TK.green, "audio.cpp " .. build_label(engine))
    local gpu = module:gpu() or module.devices[1]
    if module:device() == "cpu" then muted_text(c, "CPU", false)
    elseif gpu then muted_text(c, gpu.name .. string.format(" · %.1f GB", gpu.bytes / 1e9), true) end
  else
    muted_text(c, ui_text("Нет проверенной сборки audio.cpp", "No verified audio.cpp build"), true)
  end
  if reaper.ImGui_IsItemHovered(c) then reaper.ImGui_SetTooltip(c, engine.root or engine.shared) end
  local options = {
    {"auto",ui_text("Авто · активная сборка", "Auto · active build")},
    {"cuda","CUDA · NVIDIA"}, {"vulkan","Vulkan · AMD / Intel / NVIDIA"},
    {"cpu",ui_text("CPU · процессор","CPU · processor")},
  }
  local function request(operation, options)
    action(function() module:request_engine(operation, options or {variant=draft}) end)
  end
  local function button(ru, en)
    return reaper.ImGui_Button(c, ui_text(ru, en), -1, ui_size(29))
  end
  reaper.ImGui_BeginDisabled(c, module:busy() or module.storage.restart_required == true)
  muted_text(c, ui_text("Вычисления", "Compute backend"), false)
  local preview = options[1][2]
  for _, opt in ipairs(options) do if opt[1] == draft then preview = opt[2] end end
  reaper.ImGui_SetNextItemWidth(c, -1)
  if reaper.ImGui_BeginCombo(c, "##audio_backend", preview) then
    for _, opt in ipairs(options) do
      if reaper.ImGui_Selectable(c, opt[2], draft == opt[1]) then
        draft, release, module.engine_update, module.releases = opt[1], nil, nil, nil
      end
    end
    reaper.ImGui_EndCombo(c)
  end
  if button("Применить выбор","Apply selection") then request("backend") end
  if button("Проверить обновления","Check for updates") then request("check") end
  local update = module:available_update()
  local caption = update and ui_text("Установить ","Install ") .. build_label(update) or
    ui_text("Установить / обновить audio.cpp", "Install / update audio.cpp")
  if button(caption,caption) then request("install", {variant=draft,version=update and update.version}) end
  if module.message and (not module.job or module.job.action=="engine") then
    reaper.ImGui_TextColored(c, module.error and TK.red or TK.text_muted, ui_text("Состояние", "Status"))
    muted_text(c, module.message, true)
  end
  if reaper.ImGui_TreeNode(c, ui_text("Версии audio.cpp", "audio.cpp versions")) then
    if button("Получить список выпусков","Fetch stable releases") then release = nil; request("list") end
    if module.releases and #module.releases > 0 then
      release = release or module.releases[1]
      reaper.ImGui_SetNextItemWidth(c, -1)
      if reaper.ImGui_BeginCombo(c, "##release", build_label(release)) then
        for _, item in ipairs(module.releases) do
          if reaper.ImGui_Selectable(c, build_label(item), item == release) then release=item end
        end
        reaper.ImGui_EndCombo(c)
      end
      if button("Установить выбранный выпуск","Install selected release") then request("install",{variant=draft,version=release.version}) end
    end
    muted_text(c,ui_text("Установленные сборки", "Installed builds"),false)
    installed_engines = installed_engines or module:installed_engines()
    reaper.ImGui_SetNextItemWidth(c, -1)
    if reaper.ImGui_BeginCombo(c,"##installed",build and build_label(build) or (ready and build_label(engine) or "—")) then
      for _, item in ipairs(installed_engines) do
        local active = item.directory == engine.directory
        if reaper.ImGui_Selectable(c, build_label(item) .. (active and " · ✓" or ""), item==build or (not build and active)) then build=item end
      end
      reaper.ImGui_EndCombo(c)
    end
    reaper.ImGui_BeginDisabled(c,not build)
    if button("Использовать выбранную сборку","Use selected build") then request("use",build) end
    reaper.ImGui_EndDisabled(c)
    if button("Обновить список сборок","Refresh installed builds") then installed_engines,build=nil,nil end
    if engine.previous and button("Вернуть предыдущую сборку","Restore previous build") then request("rollback") end
    if button("Проверить старые сборки","Preview cleanup") then request("cleanup-preview") end
    if module.cleanup and #module.cleanup > 0 then
      local names={}
      for _, item in ipairs(module.cleanup) do
        names[#names+1]=item.directory
        muted_text(c, item.directory .. string.format(" · %.1f MB",item.bytes/1e6),true)
      end
      if button("Переместить перечисленные сборки в корзину","Recycle listed builds") then request("cleanup",{confirmed=names}) end
      if button("Отмена","Cancel") then module.cleanup=nil end
    end
    reaper.ImGui_TreePop(c)
  else
    installed_engines,build=nil,nil
  end
  reaper.ImGui_EndDisabled(c)
  if reaper.ImGui_TreeNode(c, ui_text("Журнал audio.cpp","audio.cpp log")) then
    if button("Обновить журнал","Refresh log") or not log_text then log_text = module:engine_log() or "—" end
    reaper.ImGui_TextWrapped(c, log_text)
    reaper.ImGui_TreePop(c)
  else log_text=nil end
  return true
end

local icon = dofile(here .. '/ui_vectors.lua')
local r, t, u = reaper, ui_text, ui_size
local function fit(c,font,size,text,width)
  if width < u(10) then return "" end
  if calc_text(c,font,size,text)<=width then return text end
  local lo,hi = 0,utf8.len(text) or 0
  while lo<hi do
    local mid=(lo+hi+1)//2
    local prefix=text:sub(1,utf8.offset(text,mid+1)-1)
    if calc_text(c,font,size,prefix.."…")<=width then lo=mid else hi=mid-1 end
  end
  return text:sub(1,utf8.offset(text,lo+1)-1).."…"
end
local function label(dl,font,size,x,cy,color,str)
  dl_text(dl,font,size,math.floor(x+.5),math.floor(cy-u(size)/2+.5),color,str)
end
local function box(dl,x,y,w,h,fill,border,round)
  if fill then r.ImGui_DrawList_AddRectFilled(dl,x,y,x+w,y+h,fill,round or u(6)) end
  if border then r.ImGui_DrawList_AddRect(dl,x,y,x+w,y+h,border,round or u(6)) end
end
local function surface(c,id,w,h)
  local x,y=r.ImGui_GetCursorScreenPos(c)
  local hit=r.ImGui_InvisibleButton(c,"##"..id,math.max(1,w),h)
  return hit,r.ImGui_IsItemHovered(c),r.ImGui_GetWindowDrawList(c),x,y
end
local function fmt(seconds)
  local ticks=math.max(0,math.floor(seconds*100+.5))
  return string.format("%02d:%02d.%02d",ticks//6000,ticks//100%60,ticks%100)
end

local function draw_hero(c)
  local w=r.ImGui_GetContentRegionAvail(c)
  local h=u(32)
  local _,_,dl,x,y=surface(c,"brand",w-2*h,h)
  icon(r,dl,'brand',x,y+u(3),u(25),TK.accent)
  label(dl,FONT.inter_bold,18,x+u(34),y+h/2,TK.text,name)
  if w>u(345) then
    label(dl,FONT.mono_reg,10,x+u(34)+calc_text(c,FONT.inter_bold,18,name)+u(10),y+h/2+u(1),TK.text_muted,"v"..version)
  end
  local function tool(id,symbol,tip)
    r.ImGui_SameLine(c,0,0)
    local hit,hover,list,tx,ty=surface(c,id,h,h)
    if hover then
      box(list,tx,ty,h,h,TK.card_hover)
      r.ImGui_SetTooltip(c,tip)
    end
    icon(r,list,symbol,tx+u(6),ty+u(6),u(20),hover and TK.accent or TK.text_muted)
    return hit
  end
  if tool("recent","history",t("Последние разделения этого аудио","Recent separations of this audio")) then
    r.ImGui_OpenPopup(c,"recent_results")
  end
  if tool("settings_gear","gear",t("Настройки","Settings").." · v"..version) then r.ImGui_OpenPopup(c,"settings_popup") end
  settings_anchor_x,settings_anchor_y=x+w,y+h
  if r.ImGui_BeginPopup(c,"recent_results") then
    r.ImGui_TextColored(c,TK.accent,t("Результаты для выделенного аудио","Results for selected audio"))
    local n=0
    local b=module.binding
    for i,entry in ipairs(module.history) do
      if b and entry.key==b.source.fingerprint and entry.project==b.project_ptr then
        n=n+1
        local text=entry.time.."    "..model_label(entry.model).."    "..#entry.stems.."##again"..i
        r.ImGui_BeginDisabled(c,module:busy() or module.storage.restart_required==true)
        if r.ImGui_Selectable(c,text,false) then action(function() module:revisit(entry) end) end
        r.ImGui_EndDisabled(c)
      end
    end
    if n==0 then muted_text(c,t("В этом сеансе нет результатов.","No results in this session."),false) end
    r.ImGui_EndPopup(c)
  end
end

local function wave(dl,peaks,x,y,w,h,fraction,color)
  if w<2 then return end
  local count=#peaks
  local peakMax=.04
  for _,v in ipairs(peaks) do peakMax=math.max(peakMax,v) end
  local cy=y+h/2
  if fraction and (fraction<0 or fraction>1) then fraction=nil end
  local cols=math.min(count,math.floor(w/1.65))
  for i=1,cols do
    local peak=0
    for j=(i-1)*count//cols+1,i*count//cols do peak=math.max(peak,peaks[j]) end
    local at=(i-.5)/cols
    local half=math.max(.5,h*.47*peak/peakMax)
    local tint=fraction and at<fraction and TK.text or color
    r.ImGui_DrawList_AddLine(dl,x+w*at,cy-half,x+w*at,cy+half,tint,math.max(1,w/cols-.85))
  end
  if fraction and fraction>=0 and fraction<=1 then
    local pos=x+w*fraction
    box(dl,pos,y,1.3,h,TK.text,nil,0)
    r.ImGui_DrawList_AddTriangleFilled(dl,pos-u(4),y,pos+u(4),y,pos,y+u(5),TK.text)
  end
end
local function play_icon(dl,cx,cy,playing,enabled)
  local tint=enabled and TK.accent or TK.text_faint
  r.ImGui_DrawList_AddCircleFilled(dl,cx,cy,u(11),lerp_u32(TK.card,tint,.16))
  if playing then
    box(dl,cx-u(4),cy-u(5),u(3),u(10),tint,nil,1)
    box(dl,cx+u(1),cy-u(5),u(3),u(10),tint,nil,1)
  else
    r.ImGui_DrawList_AddTriangleFilled(dl,cx-u(3),cy-u(5),cx-u(3),cy+u(5),cx+u(5),cy,tint)
  end
end
local function audition(stem,fraction)
  local ok,err=pcall(module.preview.toggle,module.preview,stem,module.review.seconds,fraction)
  if not ok then
    module.preview:stop()
    module.warning=t("Ошибка прослушивания. ","Preview failed. ")..tostring(err)
  end
end

local function draw_source_card(c,compact)
  local binding=module.binding
  local source=binding and binding.source
  local w=r.ImGui_GetContentRegionAvail(c)
  local h=u(source and (compact and 88 or 111) or 77)
  local hit,hover,dl,x,y=surface(c,"source",w,h)
  box(dl,x,y,w,h,TK.input_bg,TK.border_str,u(8))
  local pad,cy=u(12),y+u(22)
  if not source then
    icon(r,dl,'wave',x+pad,y+h/2-u(14),u(28),TK.accent)
    label(dl,FONT.inter_semi,13,x+u(52),y+h/2-u(9),TK.text,t("Выберите аудио в REAPER","Select audio in REAPER"))
    label(dl,FONT.inter_reg,11,x+u(52),y+h/2+u(11),TK.text_muted,
      fit(c,FONT.inter_reg,11,t("Один или несколько айтемов на дорожке","One or more items on one track"),w-u(58)))
    if module.selection_issue then r.ImGui_TextWrapped(c,module.selection_issue) end
    return
  end
  local transport=r.GetPlayState()
  local reviewing=module.review and module.preview.can_play
  local playing=(transport&1)~=0
  local player=module.preview
  local active=(reviewing and player.playing==module.review.original) or (not reviewing and playing)
  local canPlay=(transport&4)==0 and (not reviewing or not playing)
  local pos=playing and r.GetPlayPosition() or r.GetCursorPosition()
  local fraction=(pos-source.position)/source.duration
  if reviewing then fraction=player.position end
  play_icon(dl,x+u(23),cy,active,canPlay)
  local details=fmt(source.duration)
  if not compact then details=details..string.format("   ·   %g BPM",math.floor(r.TimeMap_GetDividedBpmAtTime(0,source.position)*100+.5)/100) end
  local right=x+w-pad-calc_text(c,FONT.mono_reg,11,details)
  local name=source.name~="" and source.name or t("Аудио","Audio")
  if #binding.items>1 then name="×"..#binding.items.."   "..name end
  label(dl,FONT.inter_semi,13,x+u(43),cy,TK.text,fit(c,FONT.inter_semi,13,name,right-x-u(51)))
  label(dl,FONT.mono_reg,11,right,cy,TK.text_muted,details)
  local left,top=x+pad,y+u(41)
  local width,height=w-pad*2,h-u(51)
  for i=1,7 do box(dl,left+i*width/8,top,1,height,TK.border,nil,0) end
  local peaks=player:source(binding)
  if peaks then wave(dl,peaks,left,top,width,height,fraction,TK.accent) end
  if hover then
    local mx,my=r.ImGui_GetMousePos(c)
    local play=mx<x+u(40) and my<top
    local seek=my>=top and my<=top+height
    local relative=math.max(0,math.min(1,(mx-left)/width))
    if play or seek then
      local tip=reviewing and t("Исходное аудио","Original audio") or t("Транспорт REAPER","REAPER transport")
      if not canPlay then tip=t("Сначала остановите транспорт","Stop the transport first") end
      r.ImGui_SetTooltip(c,tip..(seek and "  ·  "..fmt(relative*source.duration) or ""))
      if hit and canPlay then
        if reviewing then audition(module.review.original,seek and relative or nil)
        elseif seek then r.SetEditCurPos(source.position+relative*source.duration,false,true)
        elseif playing then r.OnPauseButton()
        else
          if fraction<0 or fraction>=1 then r.SetEditCurPos(source.position,false,false) end
          r.OnPlayButton()
        end
      end
    else r.ImGui_SetTooltip(c,name.."\n"..source.track_name.."   ·   "..fmt(source.position)) end
  end
end

local function draw_model(c,compact)
  local installed={}
  local selected
  for _,id in ipairs(backend.models.order) do
    if module:stem_registration(id) then
      installed[#installed+1]=id
      if id==module.split_model then selected=id end
    end
  end
  local processing=module.job and module.job.action=="separate"
  if not processing then module.split_model=selected or installed[1] end
  local id=processing and module.job.model or module.split_model
  if module.review then
    local text=model_label(id).."    ·    "..(module.review.backend or ""):upper()
    if module.review.cached then text=text..t("    ·    Из кэша","    ·    Cached") end
    mono_text(c,TK.text_muted,text)
    return id
  end
  local w=r.ImGui_GetContentRegionAvail(c)
  local gap=u(10)
  local first=compact and w or math.floor((w-gap)*.46)
  r.ImGui_BeginDisabled(c,module:busy() or module.storage.restart_required==true)
  local inline=not compact and id
  if id then
    muted_text(c,t("Модель разделения","Separation model"),false)
    if inline then
      r.ImGui_SameLine(c,first+gap,0)
      muted_text(c,t("Устройство","Device"),false)
    end
    r.ImGui_SetNextItemWidth(c,first)
    if r.ImGui_BeginCombo(c,"##model",model_label(id)) then
      for _,choice in ipairs(installed) do
        if r.ImGui_Selectable(c,model_label(choice),id==choice) then
          id=choice
          module.split_model=id
          module:save_settings()
        end
        if id==choice then r.ImGui_SetItemDefaultFocus(c) end
      end
      r.ImGui_EndCombo(c)
    end
  else
    muted_text(c,t("Установите модель в настройках.","Install a model in Settings."),true)
  end
  if inline then r.ImGui_SameLine(c,first+gap,0)
  else muted_text(c,t("Устройство","Device"),false) end
  draw_device(c)
  r.ImGui_EndDisabled(c)
  return id
end

local symbols={vocals="Voice",drums="Drums",bass="Bass",guitar="Guitars",piano="Keys",
  other="wave",instrumental="stems",ac_guitar="Guitars",e_guitar="electric",keys="Synths",
  wind="Brass",strings="Strings",pitched_perc="perc",sitar="sitar",sfx="fx"}
local short={ac_guitar={"Акустика","Acoustic"},e_guitar={"Электро","Electric"},piano={"Пианино","Piano"},
  keys={"Клавиши","Keys"},pitched_perc={"Перкуссия","Percussion"},sfx={"Эффекты","Effects"}}
local function stem_name(stem,abbrev)
  return t(table.unpack((abbrev and short[stem]) or backend.audio.composition_names[stem]))
end
local function tile(c,stem,w,checked,compact)
  local h=u(compact and 33 or 67)
  local hit,hover,dl,x,y=surface(c,"stem_"..stem,w,h)
  local fill=checked and TK.accent_soft or TK.card
  if hover then fill=lerp_u32(fill,TK.accent,.13) end
  box(dl,x,y,w,h,fill,checked and TK.accent or TK.border_str)
  local color=checked and TK.accent or TK.text_muted
  local text=stem_name(stem,true)
  local font=checked and FONT.inter_semi or FONT.inter_reg
  local size=12
  local caption=fit(c,font,size,text,w-u(compact and 48 or 7))
  local cx,cy=x+w/2,y+h/2
  local left=compact and x+u(8) or cx-u(11)
  icon(r,dl,symbols[stem],left,compact and cy-u(8) or y+u(10),u(compact and 16 or 22),color)
  if checked then icon(r,dl,"check",x+w-u(17),compact and cy-u(5) or y+u(5),u(11),color) end
  label(dl,font,size,compact and x+u(30) or cx-calc_text(c,font,size,caption)/2,
    compact and cy or y+u(47),checked and TK.text or TK.text_muted,caption)
  if hover then r.ImGui_SetTooltip(c,stem_name(stem)) end
  return hit
end

local function result_row(c,stem,w,checked)
  local h=u(39)
  local hit,hover,dl,x,y=surface(c,"result_"..stem.name,w,h)
  local cy=y+h/2
  local tint=checked and TK.accent or TK.text_muted
  box(dl,x,y,w,h,hover and TK.card_hover or checked and TK.card or TK.input_bg,TK.border_str)
  local tx=x+u(10)
  box(dl,tx,cy-u(8),u(16),u(16),checked and TK.accent or nil,checked and TK.accent or TK.text_faint,u(4))
  if checked then icon(r,dl,"check",tx+u(1),cy-u(7),u(14),TK.accent_text) end
  local player=module.preview
  local active=player.playing==stem
  local allowed=player.can_play and (r.GetPlayState()&5)==0
  local edge=x+w-u(10)
  local width=math.max(u(36),math.floor(w*.33))
  local wx=edge-width
  local px=wx-u(17)
  if player.can_play then play_icon(dl,px,cy,active,allowed) end
  if w>u(335) then icon(r,dl,symbols[stem.name],x+u(36),cy-u(9),u(18),tint) end
  local start=x+u(w>u(335) and 63 or 36)
  local text=stem_name(stem.name)
  label(dl,FONT.inter_reg,13,start,cy,checked and TK.text or TK.text_muted,
    fit(c,FONT.inter_reg,13,text,(player.can_play and px-u(15) or wx-u(6))-start))
  if stem.complete then wave(dl,stem.peaks,wx,cy-u(12),width,u(24),player.position,tint)
  else box(dl,wx,cy,width,1,TK.border_str,nil,0) end
  if hover then
    local mx=r.ImGui_GetMousePos(c)
    if player.can_play and mx>=px-u(14) then
      local seek=mx>=wx and math.min(.999,(mx-wx)/width) or nil
      r.ImGui_SetTooltip(c,allowed and (text.."  ·  "..(seek and fmt(seek*module.review.seconds) or
        (active and t("Остановить","Stop") or t("Прослушать","Listen")))) or t("Остановите транспорт REAPER","Stop the REAPER transport"))
      if hit and allowed then audition(stem,seek) end
      return false
    end
    r.ImGui_SetTooltip(c,text)
  end
  return hit
end

local function draw_outputs(c,model,marked,compact)
  local names=module:stem_names(model)
  local total=#names
  local function count()
    local n=0
    for _,stem in ipairs(names) do if marked[stem]~=false then n=n+1 end end
    return n
  end
  local n=count()
  local function persist()
    module.split_outputs[model]=marked
    module:save_settings()
    n=count()
  end
  local locked=module:busy() and not module.review
  local w=r.ImGui_GetContentRegionAvail(c)
  local h=u(28)
  local link=n==total and t("Снять все","Clear all") or t("Выбрать все","Select all")
  local lw=calc_text(c,FONT.inter_semi,12,link)+u(10)
  local expand=settings.outputs_section_open~=false or module.review~=nil
  local clicked,_,dl,x,y=surface(c,"tracks",w-lw,h)
  local title=compact and t("Стемы","Stems") or module.review and t("Стемы для вставки","Stems to insert") or t("Дорожки для вставки","Tracks to import")
  if not module.review then
    icon(r,dl,expand and "down" or "next",x,y+u(6),u(15),TK.text_muted)
    if clicked then settings.outputs_section_open=not expand;save("outputs_section_open",expand and "0" or "1") end
  end
  local stats=n.." / "..total
  local right=x+w-lw-u(9)-calc_text(c,FONT.mono_reg,11,stats)
  label(dl,FONT.inter_semi,13,x+(module.review and 0 or u(19)),y+h/2,TK.text,fit(c,FONT.inter_semi,13,title,right-x-u(21)))
  label(dl,FONT.mono_reg,11,right,y+h/2,TK.text_muted,stats)
  r.ImGui_SameLine(c,0,0)
  r.ImGui_BeginDisabled(c,locked)
  local hit,hover=surface(c,"select_all",lw,h)
  label(dl,FONT.inter_semi,12,x+w-lw+u(5),y+h/2,hover and TK.text or TK.accent,link)
  if hit and not locked then
    for _,stem in ipairs(names) do marked[stem]=n~=total end
    persist()
  end
  if expand then
    if module.review then
      if not module.preview.can_play then muted_text(c,t("Для прослушивания стемов нужно расширение SWS.","Install SWS to audition stems."),true) end
      for _,stem in ipairs(module.review.stems) do
        if result_row(c,stem,w,marked[stem.name]~=false) then
          marked[stem.name]=marked[stem.name]==false
          persist()
        end
      end
    else
      local cols=math.min(total,compact and (w<u(235) and 1 or 2) or 4)
      if total==6 and not compact then cols=3 end
      local gap=u(6)
      local tw=(w-gap*(cols-1))/cols
      for i,stem in ipairs(names) do
        if (i-1)%cols~=0 then r.ImGui_SameLine(c,0,gap) end
        if tile(c,stem,tw,marked[stem]~=false,compact) and not locked then
          marked[stem]=marked[stem]==false
          persist()
        end
      end
    end
  end
  r.ImGui_EndDisabled(c)
  return n
end

local function draw_placement(c)
  r.ImGui_Separator(c)
  r.ImGui_BeginDisabled(c,module:busy() and not module.review)
  local width=r.ImGui_GetContentRegionAvail(c)
  local a,b=t("Под исходником","Below source"),t("В конце проекта","At project end")
  local w=math.min(width,math.max(calc_text(c,FONT.inter_reg,13,a),calc_text(c,FONT.inter_reg,13,b))+u(46))
  if width>w+u(100) then
    r.ImGui_AlignTextToFramePadding(c)
    muted_text(c,t("Размещение","Placement"),false)
    r.ImGui_SameLine(c,0,math.max(1,width-w-r.ImGui_GetItemRectSize(c)-1))
  else w=width end
  r.ImGui_SetNextItemWidth(c,w)
  if r.ImGui_BeginCombo(c,"##placement",module.at_end and b or a) then
    for i,caption in ipairs({a,b}) do
      if r.ImGui_Selectable(c,caption,module.at_end==(i==2)) then
        module.at_end=i==2
        module:save_settings()
      end
    end
    r.ImGui_EndCombo(c)
  end
  if not module.review then
    local changed,enabled=r.ImGui_Checkbox(c,t("Просмотр перед вставкой","Review before inserting"),module.review_enabled)
    if changed then module.review_enabled=enabled;module:save_settings() end
  end
  r.ImGui_EndDisabled(c)
end

local function draw_messages(c)
  if module.storage.restart_required then muted_text(c,t("Папка данных изменена. Откройте Ai ReaStems заново.", "Reopen Ai ReaStems to use the new data folder."),true) end
  if module.message and not module:busy() then muted_text(c,module.message,true) end
  if module.warning then muted_text(c,module.warning,true) end
  if module.error then
    if r.ImGui_CollapsingHeader(c,t("Подробности ошибки","Error details")) then r.ImGui_TextWrapped(c,module.error) end
    draw_support(c,"main")
  end
end

local function draw_actions(c,model,marked,count)
  local engine,ready=module:engine()
  local reviewing=module.review~=nil
  local processing=module:busy() and not reviewing
  local blocked=module.storage.restart_required==true
  local width=r.ImGui_GetContentRegionAvail(c)
  if processing then
    local progress=math.max(0,math.min(1,module.progress or 0))
    local caption=string.format("%d%%",math.floor(progress*100+.5))
    if module.job and module.job.action=="separate" then
      local elapsed=math.max(0,math.floor(r.time_precise()-module.job.started))
      if module.indeterminate then
        progress=-1-(r.time_precise()%1)
        caption=t("Обработка","Processing")
      elseif module.windows_total then
        caption=caption..string.format(t("  ·  Блоки %d/%d","  ·  Blocks %d/%d"),module.windows_done,module.windows_total)
      end
      caption=caption..string.format("  ·  %02d:%02d",elapsed//60,elapsed%60)
    end
    r.ImGui_ProgressBar(c,progress,-1,u(23),caption)
    r.ImGui_BeginDisabled(c,module.cancel_requested==true)
    if r.ImGui_Button(c,t("Стоп","Stop"),u(64),u(25)) then action(function() module:cancel() end) end
    r.ImGui_EndDisabled(c)
    if module.message then
      r.ImGui_SameLine(c)
      r.ImGui_AlignTextToFramePadding(c)
      muted_text(c,fit(c,FONT.inter_reg,11,module.message,width-u(76)),false)
      if r.ImGui_IsItemHovered(c) then r.ImGui_SetTooltip(c,module.message) end
    end
  else
    local bw=width
    if reviewing then
      if r.ImGui_Button(c,t("Назад","Back").."##back",u(75),u(43)) then module:cancel() end
      r.ImGui_SameLine(c,0,u(7))
      bw=width-u(82)
    end
    local setup=not ready and not reviewing
    local text=reviewing and t("Вставить в проект","Insert into project").."##insert" or
      setup and t("Подключить audio.cpp","Set up audio.cpp").."##engine" or
      t("Разделить на стемы","Separate stems").."##separate"
    local disabled=blocked or (not setup and (not model or not module.binding or module.selection_issue~=nil or count==0))
    r.ImGui_BeginDisabled(c,disabled)
    r.ImGui_PushStyleColor(c,r.ImGui_Col_Button(),TK.accent)
    r.ImGui_PushStyleColor(c,r.ImGui_Col_ButtonHovered(),lerp_u32(TK.accent,TK.text,.15))
    r.ImGui_PushStyleColor(c,r.ImGui_Col_ButtonActive(),lerp_u32(TK.accent,TK.bg,.18))
    r.ImGui_PushStyleColor(c,r.ImGui_Col_Text(),TK.accent_text)
    local font=push_font(c,FONT.inter_semi,14)
    local go=r.ImGui_Button(c,text,bw,u(43))
    pop_font(c,font)
    r.ImGui_PopStyleColor(c,4)
    r.ImGui_EndDisabled(c)
    if go and not disabled then
      action(function()
        if reviewing then module:insert_review(marked)
        elseif setup then module:request_engine("install")
        else module:separate(model,marked) end
      end)
    end
  end
  r.ImGui_Separator(c)
  local x,y=r.ImGui_GetCursorScreenPos(c)
  local dl=r.ImGui_GetWindowDrawList(c)
  local cy=y+u(9)
  r.ImGui_DrawList_AddCircleFilled(dl,x+u(4),cy,u(3),ready and TK.accent or TK.text_faint)
  local runtime="audio.cpp "..(engine.version or "—")
  local device=module:device()=="cpu" and "CPU" or variant_label(engine.variant)
  if module.review and module.review.backend=="cpu" then device="CPU" end
  label(dl,FONT.mono_reg,11,x+u(14),cy,TK.text_muted,runtime)
  label(dl,FONT.mono_reg,11,x+width-calc_text(c,FONT.mono_reg,11,device),cy,TK.text_muted,device)
  r.ImGui_Dummy(c,1,u(18))
end

local function draw_settings_models(c)
  mono_text(c, TK.text_faint, ui_text("МОДЕЛИ", "MODELS"))
  local flags = reaper.ImGui_TableFlags_Borders() | reaper.ImGui_TableFlags_RowBg() |
    reaper.ImGui_TableFlags_ScrollY()
  if not reaper.ImGui_BeginTable(c, "##models", 4, flags, 0, ui_size(288)) then return end
  reaper.ImGui_TableSetupColumn(c, ui_text("Модель", "Model"), reaper.ImGui_TableColumnFlags_WidthStretch(), 1.65)
  reaper.ImGui_TableSetupColumn(c, ui_text("Размер", "Size"), reaper.ImGui_TableColumnFlags_WidthFixed(), ui_size(72))
  reaper.ImGui_TableSetupColumn(c, ui_text("Состояние", "Status"), reaper.ImGui_TableColumnFlags_WidthStretch())
  reaper.ImGui_TableSetupColumn(c, "", reaper.ImGui_TableColumnFlags_WidthFixed(), ui_size(100))
  reaper.ImGui_TableSetupScrollFreeze(c, 0, 1)
  reaper.ImGui_TableHeadersRow(c)
  local titles = {
    mix = ui_text("Композиция", "Full mix"), vocals = ui_text("Вокал", "Vocals"),
  }
  local category
  for _, id in ipairs(backend.models.order) do
    local model = backend.models.models[id]
    if category ~= model.category then
      category = model.category
      reaper.ImGui_TableNextRow(c)
      reaper.ImGui_TableNextColumn(c)
      reaper.ImGui_TextColored(c, TK.accent, titles[category])
    end
    reaper.ImGui_TableNextRow(c)
    reaper.ImGui_TableNextColumn(c)
    reaper.ImGui_TextWrapped(c, model.label)
    if model.license == "cc-by-nc-4.0" and reaper.ImGui_IsItemHovered(c) then
      reaper.ImGui_SetTooltip(c, ui_text("CC BY-NC 4.0 · Некоммерческое использование", "CC BY-NC 4.0 · Non-commercial use"))
    end
    reaper.ImGui_TableNextColumn(c)
    reaper.ImGui_Text(c, string.format("%.1f MB", model.bytes / 1000000))
    reaper.ImGui_TableNextColumn(c)
    local installed = module:stem_registration(id)
    local active = id == module.split_model
    local repair = not installed and module.repair_models[id]
    if module.job and module.job.model == id and module.job.action == "install" then
      reaper.ImGui_TextColored(c, TK.accent, ui_text("Установка…", "Installing…"))
    elseif repair then
      reaper.ImGui_TextColored(c, TK.red, ui_text("Повреждена", "Damaged"))
    elseif installed then
      reaper.ImGui_TextColored(c, TK.green, active and ui_text("Активна", "Active") or ui_text("Установлена", "Installed"))
      if reaper.ImGui_IsItemHovered(c) then reaper.ImGui_SetTooltip(c, installed) end
    else
      reaper.ImGui_TextColored(c, TK.text_muted, ui_text("Не установлена", "Not installed"))
    end
    reaper.ImGui_TableNextColumn(c)
    reaper.ImGui_BeginDisabled(c, module:busy() or module.storage.restart_required or (installed and active) == true)
    local label = installed and ui_text("Выбрать", "Select") or ui_text("Установить", "Install")
    if repair then label = ui_text("Скачать заново", "Redownload") end
    if reaper.ImGui_Button(c, label .. "##model_" .. id) then
      if installed then
        module.split_model = id
        module:save_settings()
      else
        action(function() module:install(id) end)
      end
    end
    reaper.ImGui_EndDisabled(c)
  end
  reaper.ImGui_EndTable(c)
end

local function draw_folder_path(c, id, current, blocked, apply)
  local path = folder_drafts[id] or current
  reaper.ImGui_SetNextItemWidth(c, -1)
  local flags = blocked and reaper.ImGui_InputTextFlags_ReadOnly() or 0
  local changed, entered = reaper.ImGui_InputText(c, "##folder_path_" .. id, path, flags)
  if changed then
    path = entered
    folder_drafts[id] = path
  end

  if reaper.ImGui_Button(c, ui_text("Копировать путь", "Copy path") .. "##folder_copy_" .. id) then
    reaper.ImGui_SetClipboardText(c, path)
  end
  reaper.ImGui_SameLine(c)
  if reaper.ImGui_Button(c, ui_text("Открыть папку", "Open folder") .. "##folder_open_" .. id) then
    action(function() module.storage:open_folder(current) end)
  end
  reaper.ImGui_SameLine(c)
  reaper.ImGui_BeginDisabled(c, blocked or path == current or not path:find("%S"))
  if reaper.ImGui_Button(c, ui_text("Применить", "Apply") .. "##folder_apply_" .. id) then
    action(function()
      apply(path)
      folder_drafts[id] = nil
    end)
  end
  reaper.ImGui_EndDisabled(c)
end

local function draw_storage_settings(c)
  local storage = module.storage
  local blocked = module:busy() or storage.restart_required == true
  if reaper.ImGui_CollapsingHeader(c, ui_text("Папка данных скрипта", "Script data folder")) then
    muted_text(c, ui_text("Временные WAV, кэш и журналы заданий.", "Temporary WAVs, cache and job logs."), true)
    draw_folder_path(c, "data", storage.root, blocked, function(path) storage:set_data("custom", path) end)
    reaper.ImGui_BeginDisabled(c, blocked)
    if storage.mode ~= "portable" and reaper.ImGui_Button(c, ui_text("Хранить рядом с этим REAPER", "Store with this REAPER"), -1) then
      action(function() storage:set_data("portable"); folder_drafts.data = nil end)
    end
    if storage.mode ~= "system" and reaper.ImGui_Button(c, ui_text("Использовать папку пользователя Windows", "Use Windows user folder"), -1) then
      action(function() storage:set_data("system"); folder_drafts.data = nil end)
    end
    reaper.ImGui_EndDisabled(c)
  end
  if reaper.ImGui_CollapsingHeader(c, ui_text("Папка для загрузки моделей", "Model download folder")) then
    draw_folder_path(c, "models", storage.model_folder, blocked, function(path) storage:set_models(path) end)
    reaper.ImGui_BeginDisabled(c, blocked)
    if storage.model_folder ~= storage.default_models and
        reaper.ImGui_Button(c, ui_text("Папка по умолчанию", "Default folder"), -1) then
      action(function() storage:set_models(); folder_drafts.models = nil end)
    end
    reaper.ImGui_EndDisabled(c)
  end
  if storage.restart_required then
    muted_text(c, ui_text("Папка данных изменена. Откройте Ai ReaStems заново.", "Reopen Ai ReaStems to use the new data folder."), true)
  end
end

-- The main viewport describes REAPER, not necessarily the monitor containing
-- a floating docker. Query the work area at the centre of the settings button.
local function settings_work_area(c)
  if r.my_getViewport and r.ImGui_PointConvertNative then
    local x,y=r.ImGui_PointConvertNative(c,settings_anchor_x-u(16),settings_anchor_y-u(16),true)
    x,y=math.floor(x),math.floor(y)
    local l,top,right,bottom=r.my_getViewport(0,0,0,0,x,y,x+1,y+1,true)
    if l and right>l+2 and bottom>top+2 then
      -- The outside corner may already belong to a monitor with a different DPI.
      local x1,y1=r.ImGui_PointConvertNative(c,l+1,top+1,false)
      local x2,y2=r.ImGui_PointConvertNative(c,right-1,bottom-1,false)
      return math.ceil(math.min(x1,x2)),math.ceil(math.min(y1,y2)),
             math.floor(math.max(x1,x2)),math.floor(math.max(y1,y2))
    end
  end
  local viewport=r.ImGui_GetMainViewport(c)
  local x,y=r.ImGui_Viewport_GetWorkPos(viewport)
  local w,h=r.ImGui_Viewport_GetWorkSize(viewport)
  return x,y,x+w,y+h
end

local function draw_settings(c)
  if not r.ImGui_IsPopupOpen(c,"settings_popup") then return end
  local left,top,right,bottom=settings_work_area(c)
  local pad=math.min(u(10),math.floor(math.min(right-left,bottom-top)/8))
  left,top,right,bottom=left+pad,top+pad,right-pad,bottom-pad
  local width=math.min(u(590),right-left)
  -- A fixed origin avoids chasing the cursor when expandable sections change height.
  local x=math.max(left,math.min(settings_anchor_x-width,right-width))
  local y=math.max(top,math.min(settings_anchor_y+u(6),bottom-u(740)))
  local height=bottom-y
  r.ImGui_SetNextWindowPos(c,x,y,r.ImGui_Cond_Always())
  r.ImGui_SetNextWindowSize(c,width,0,r.ImGui_Cond_Always())
  r.ImGui_SetNextWindowSizeConstraints(c,width,math.min(u(200),height),width,height)
  reaper.ImGui_PushStyleColor(c, reaper.ImGui_Col_PopupBg(), TK.bg_elev)
  reaper.ImGui_PushStyleColor(c, reaper.ImGui_Col_Border(), TK.border_str)
  reaper.ImGui_PushStyleVar(c, reaper.ImGui_StyleVar_WindowPadding(), 14, 12)
  reaper.ImGui_PushStyleVar(c, reaper.ImGui_StyleVar_WindowRounding(), 7)
  reaper.ImGui_PushStyleVar(c, reaper.ImGui_StyleVar_WindowBorderSize(), 1)
  if reaper.ImGui_BeginPopup(c, "settings_popup", r.ImGui_WindowFlags_NoMove()) then
    local pushed = push_font(c, FONT.inter_semi, 14)
    reaper.ImGui_TextColored(c, TK.text, ui_text("Настройки", "Settings"))
    pop_font(c, pushed)
    muted_text(c, ui_text("Модели, компоненты и внешний вид", "Models, components and appearance"), false)
    reaper.ImGui_Dummy(c, 1, 5)
    draw_settings_models(c)
    local engine_open = draw_engine_settings(c)
    draw_storage_settings(c)
    if module.message and not (engine_open and (not module.job or module.job.action=="engine")) then muted_text(c, module.message, true) end
    draw_support(c, "settings")
    if module:busy() and module.job and module.job.action ~= "separate" then
      reaper.ImGui_ProgressBar(c, module.progress or 0, -1, 0)
      reaper.ImGui_BeginDisabled(c, module.cancel_requested)
      if reaper.ImGui_Button(c, ui_text("Остановить", "Stop") .. "##settings_stop") then
        action(function() module:cancel() end)
      end
      reaper.ImGui_EndDisabled(c)
    end
    reaper.ImGui_Separator(c)
    local langs = {{"ru", "RU"}, {"en", "EN"}}
    local themes = {{"cyan", ui_text("Циан", "Cyan")}, {"dark", ui_text("Янтарь", "Amber")}, {"lilac", ui_text("Сирень", "Lilac")}, {"light", ui_text("Светлая", "Light")}}
    local scales = {{.75, "75%"}, {1, "100%"}, {1.25, "125%"}, {1.5, "150%"}}
    local selections = {
      {"language", "language", ui_text("Язык", "Language"), langs},
      {"theme", "theme", ui_text("Тема", "Theme"), themes},
      {"scale", "ui_scale", ui_text("Масштаб", "Scale"), scales},
    }
    for _, selection in ipairs(selections) do
      local key, saved, label, options = table.unpack(selection)
      muted_text(c, label, false)
      if key ~= "theme" then
        local w = (reaper.ImGui_GetContentRegionAvail(c) - 7 * (#options-1)) / #options
        for i, opt in ipairs(options) do
          if i > 1 then reaper.ImGui_SameLine(c) end
          local active = settings[key] == opt[1]
          if active then reaper.ImGui_PushStyleColor(c, reaper.ImGui_Col_Button(), TK.accent_ui) end
          if reaper.ImGui_Button(c, opt[2] .. "##" .. key .. i, w, ui_size(27)) then
            settings[key] = opt[1]
            save(saved, opt[1])
          end
          if active then reaper.ImGui_PopStyleColor(c) end
        end
      else
      reaper.ImGui_SetNextItemWidth(c, -1)
      local title = options[1][2]
      for _, option in ipairs(options) do if option[1] == settings[key] then title = option[2] end end
      if reaper.ImGui_BeginCombo(c, "##" .. key, title) then
        for _, option in ipairs(options) do
          if reaper.ImGui_Selectable(c, option[2], settings[key] == option[1]) then
            settings[key] = option[1]
            save(saved, option[1])
          end
        end
        reaper.ImGui_EndCombo(c)
      end
      end
    end
    reaper.ImGui_EndPopup(c)
  end
  reaper.ImGui_PopStyleVar(c, 3)
  reaper.ImGui_PopStyleColor(c, 2)
end

local function attach_fonts(ctx)
  local files = {
    inter_reg = "Inter_18pt-Regular.ttf", inter_light = "Inter_18pt-Light.ttf",
    inter_semi = "Inter_18pt-SemiBold.ttf", inter_bold = "Inter_18pt-Bold.ttf",
    mono_reg = "JetBrainsMono-Regular.ttf", mono_med = "JetBrainsMono-Medium.ttf", lucide = "lucide.ttf",
  }
  for key, file in pairs(files) do
    FONT[key] = nil
    local path = backend.fonts .. file
    if reaper.file_exists(path) then
      local ok, font = pcall(reaper.ImGui_CreateFontFromFile, path, 0, 0)
      if ok and font and pcall(reaper.ImGui_Attach, ctx, font) then FONT[key] = font end
    end
  end
end

local function draw(c)
  local colors,vars=push_theme(c)
  local font=push_font(c,FONT.inter_reg,13)
  local viewport=r.ImGui_GetMainViewport(c)
  local vx,vy=r.ImGui_Viewport_GetWorkPos(viewport)
  local vw,vh=r.ImGui_Viewport_GetWorkSize(viewport)
  local first=r.ImGui_Cond_FirstUseEver()
  r.ImGui_SetNextWindowPos(c,vx+vw/2,vy+vh/2,first,.5,.5)
  r.ImGui_SetNextWindowSize(c,u(504),math.min(vh-40,u(724)),first)
  r.ImGui_SetNextWindowSizeConstraints(c,u(296),u(285),math.max(vw,u(296)),math.max(vh,u(285)))
  local visible,open=r.ImGui_Begin(c,name,true,r.ImGui_WindowFlags_NoNavInputs())
  if visible then
    draw_hero(c)
    r.ImGui_Separator(c)
    local w,h=r.ImGui_GetContentRegionAvail(c)
    local model,marked,count=nil,{},0
    local bottom=module:busy() and not module.review and u(99) or u(87)
    local page=module.review and "##stem_results" or "##stem_picker"
    r.ImGui_PushStyleVar(c,r.ImGui_StyleVar_WindowPadding(),0,0)
    -- Keep the action beside its controls in tall docks, and above the fold in short ones.
    r.ImGui_SetNextWindowSizeConstraints(c,w,1,w,math.max(1,h-bottom))
    local flags=r.ImGui_ChildFlags_AutoResizeY() | r.ImGui_ChildFlags_AlwaysAutoResize()
    local body=r.ImGui_BeginChild(c,page,w,0,flags)
    r.ImGui_PopStyleVar(c)
    if body then
      local compact=r.ImGui_GetContentRegionAvail(c)<u(411)
      draw_source_card(c,compact)
      r.ImGui_Dummy(c,1,u(1))
      model=draw_model(c,compact)
      if model then
        marked=type(module.split_outputs[model])=="table" and module.split_outputs[model] or {}
        count=draw_outputs(c,model,marked,compact)
        draw_placement(c)
      end
      draw_messages(c)
      r.ImGui_Dummy(c,1,u(3))
      r.ImGui_EndChild(c)
    end
    draw_actions(c,model,marked,count)
    draw_settings(c)
    r.ImGui_End(c)
  end
  pop_font(c,font)
  r.ImGui_PopStyleVar(c,vars)
  r.ImGui_PopStyleColor(c,colors)
  return open
end

return {draw=draw, attach_fonts=attach_fonts}
end
