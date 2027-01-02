-- Ai ReaStems · Aiwist. Main window and component settings.
local here=debug.getinfo(1,'S').source:sub(2):match('^(.*)[/\\]')
return function(reaper, backend, settings, name, version, save)
local FONT = {}
local module = backend.module
local settings_page, model_tab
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
local TK_CYAN = {
  bg = 0x12141BFF, bg_elev = 0x1C1F29FF, card = 0x222632FF,
  title_bg = 0x0C0D12FF, card_hover = 0x303645FF, prompt_bg = 0x2B303FFF,
  border = 0xAAB8E026, border_str = 0xAAB8E047,
  text = 0xF2F4FAFF, text_muted = 0xA9B2C7FF, text_faint = 0x8992AAFF,
  accent = 0x73F0D1FF, accent_ui = 0x246C65FF, accent_soft = 0x1C393AFF,
  accent_text = 0x0D1B20FF, input_bg = 0x1E222DFF,
  green = 0x86E6A6FF, red = 0xFF848AFF, amber = 0xFFC578FF, footer_bg = 0x00000026,
}
local TK_DARK = setmetatable({
  bg=0x19181BFF, card=0x2A292CFF, bg_elev=0x252326FF, input_bg=0x242326FF,
  accent=0xFFBF69FF, accent_ui=0x895A28FF, accent_soft=0x433324FF, card_hover=0x393435FF,
}, {__index=TK_CYAN})
local TK_LILAC = setmetatable({
  bg=0x181720FF, card=0x292739FF, bg_elev=0x242330FF, input_bg=0x222031FF,
  border=0xB7ADED36, border_str=0xB7ADED60, accent=0xC6ADFFFF, accent_ui=0x6353A6FF,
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
  reaper.ImGui_PushStyleVar(c, reaper.ImGui_StyleVar_FramePadding(), ui_size(10), ui_size(8))
  reaper.ImGui_PushStyleVar(c, reaper.ImGui_StyleVar_ItemSpacing(), ui_size(6), ui_size(6))
  reaper.ImGui_PushStyleVar(c, reaper.ImGui_StyleVar_FrameRounding(), ui_size(7))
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

local kit_id = "mdx23c_drumsep"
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
  if not reaper.ImGui_CollapsingHeader(c, ui_text("audio.cpp · Аудио", "audio.cpp · Audio")) then return end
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
end

local drum_log
local function draw_drum_settings(c)
  if not reaper.ImGui_CollapsingHeader(c, ui_text("stems.cpp · Разделение и очистка", "stems.cpp · Separation and cleanup")) then return end
  local ready = module.kit_runtime_ready
  if ready then
    reaper.ImGui_TextColored(c, TK.green, "stems.cpp " .. module.drum_spec.version .. " · Vulkan / CPU")
    if reaper.ImGui_IsItemHovered(c) then
      reaper.ImGui_SetTooltip(c, module.storage.root .. "/" .. module.drum_spec.root)
    end
  else
    muted_text(c, ui_text("Движок устанавливается вместе с первой моделью stems.cpp.", "The first stems.cpp model installs the engine."), true)
  end
  local function button(op, ru, en)
    if reaper.ImGui_Button(c, ui_text(ru,en) .. "##drum_" .. op, -1, ui_size(29)) then
      drum_log = nil
      action(function() module:request_drum_engine(op) end)
    end
  end
  reaper.ImGui_BeginDisabled(c, module:busy() or module.storage.restart_required == true)
  button("check", "Проверить обновления", "Check for updates")
  local update = module.drum_update
  if update and update.available then
    local suffix = " " .. update.version .. string.format(" · %.1f MB", update.bytes / 1e6)
    button("install", (ready and "Обновить до" or "Установить") .. suffix,
      (ready and "Update to" or "Install") .. suffix)
  end
  if module.drum_previous then
    button("rollback", "Вернуть версию " .. module.drum_previous, "Restore version " .. module.drum_previous)
  end
  reaper.ImGui_EndDisabled(c)
  if reaper.ImGui_TreeNode(c, ui_text("Журнал stems.cpp", "stems.cpp log")) then
    if reaper.ImGui_Button(c, ui_text("Обновить журнал","Refresh log") .. "##drum_log", -1, ui_size(29)) or not drum_log then
      drum_log = module:drum_log() or "—"
    end
    reaper.ImGui_TextWrapped(c, drum_log)
    reaper.ImGui_TreePop(c)
  else drum_log = nil end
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
  local h=u(38)
  local _,_,dl,x,y=surface(c,"brand",w-2*h,h)
  local cy=y+h/2
  local compact=w<u(355)
  local logo=u(compact and 34 or 44)
  icon(r,dl,'brand',x,cy-logo/2,logo,TK.accent)
  local left=x+logo+u(12)
  local size=compact and 16 or 20
  label(dl,FONT.inter_bold,size,left,cy,TK.text,name)
  if not compact then
    local stamp='v'..version
    local tx=left+calc_text(c,FONT.inter_bold,size,name)+u(12)
    local sw=calc_text(c,FONT.mono_med,10,stamp)+u(14)
    box(dl,tx,cy-u(9),sw,u(19),TK.card,nil,u(5))
    label(dl,FONT.mono_med,10,tx+u(7),cy,TK.text_muted,stamp)
  end
  local function tool(id,symbol,tip,active)
    r.ImGui_SameLine(c,0,0)
    local hit,hover,list,tx,ty=surface(c,id,h,h)
    box(list,tx+u(2),ty+u(2),h-u(4),h-u(4),active and TK.accent_soft or hover and TK.card_hover or TK.input_bg,nil,u(9))
    if hover then
      r.ImGui_SetTooltip(c,tip)
    end
    icon(r,list,symbol,tx+u(10),ty+u(10),u(18),(hover or active) and TK.accent or TK.text_muted)
    return hit
  end
  if tool("recent","history",t("Последние разделения этого аудио","Recent separations of this audio")) then
    r.ImGui_OpenPopup(c,"recent_results")
  end
  local tip=settings_page and t("Закрыть настройки","Close settings") or t("Настройки","Settings")
  if tool("settings_gear","gear",tip.." · v"..version,settings_page) then
    if settings_page then settings_page=nil else settings_page="home" end
  end
  if r.ImGui_BeginPopup(c,"recent_results") then
    r.ImGui_TextColored(c,TK.accent,t("Результаты для выделенного аудио","Results for selected audio"))
    local n=0
    local b=module.binding
    for i,entry in ipairs(module.history) do
      if b and entry.key==b.source.fingerprint and entry.project==b.project_ptr then
        n=n+1
        local text=entry.time.."    "..model_label(entry.model).."    "..#entry.stems.."##again"..i
        r.ImGui_BeginDisabled(c,module:busy() or module.storage.restart_required==true)
        if r.ImGui_Selectable(c,text,false) then action(function() module:revisit(entry); settings_page=nil end) end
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

-- A channel keeps its colour across models, waveforms and the review screen.
local channels={
  denoised=0x73E2DAFF, no_echo=0x73E2DAFF, no_reverb=0x73E2DAFF, noreverb=0x73E2DAFF,
  noise=0xF5C675FF, echo=0xB49BFFFF, reverb=0x91C9FFFF,
  kick=0xFF947EFF, snare=0xF5C675FF, toms=0xCBDE89FF,
  hh=0x73E2DAFF, ride=0x91C9FFFF, crash=0xB49BFFFF,
  drums=0xFF947EFF, bass=0xB49BFFFF, vocals=0x73E2DAFF, piano=0xF5C675FF,
  ac_guitar=0x91C9FFFF, e_guitar=0xF69DCCFF, guitar=0x91C9FFFF, wind=0x87DFA3FF,
  pitched_perc=0xFFA667FF, keys=0x92ACFFFF, sitar=0xE2B1F9FF, sfx=0x65D1F8FF,
  strings=0xCBDE89FF, instrumental=0xAF9CFFFF, other=0xA8BBD3FF,
}
local function channel_color(key)
  local color=channels[key] or TK.accent
  return TK==TK_LIGHT and lerp_u32(color,0x0F193BFF,.47) or color
end

-- A diagram of one input branching into four outputs, only on the empty screen.
local function signal_art(dl,x,cy,w)
  local thin=u(1.75)
  local function snap(value)
    return math.floor(value-thin*.5+.5)+thin*.5
  end
  cy=snap(cy)
  local fork,tip,finish=snap(x+w*.29),snap(x+w*.74),snap(x+w-u(4))
  -- Stroke each curve and its straight end as one path. AddLine applies
  -- a half-pixel offset which would shift the straight part at the join.
  for i,key in ipairs({'bass','sfx','vocals','piano'}) do
    local color=channel_color(key)
    local target=snap(cy+u(16)*(i-2.5))
    r.ImGui_DrawList_PathLineTo(dl,fork,cy)
    r.ImGui_DrawList_PathBezierCubicCurveTo(dl,fork+w*.20,cy,tip-w*.20,target,tip,target,32)
    r.ImGui_DrawList_PathLineTo(dl,finish,target)
    r.ImGui_DrawList_PathStroke(dl,color,0,thin)
    r.ImGui_DrawList_AddCircleFilled(dl,finish,target,u(3),color,16)
  end
  r.ImGui_DrawList_PathLineTo(dl,snap(x),cy)
  r.ImGui_DrawList_PathLineTo(dl,fork,cy)
  r.ImGui_DrawList_PathStroke(dl,TK.accent,0,thin)
  for j,amplitude in ipairs({3,6,12,8,16,5,9,3}) do
    local px=snap(x+j*w*.03)
    r.ImGui_DrawList_PathLineTo(dl,px,cy-u(amplitude))
    r.ImGui_DrawList_PathLineTo(dl,px,cy+u(amplitude))
    r.ImGui_DrawList_PathStroke(dl,TK.accent,0,thin)
  end
  r.ImGui_DrawList_AddCircleFilled(dl,fork,cy,u(3),TK.text,16)
end

local function toggle(dl,right,cy,enabled,color)
  local height,width=u(15),u(28)
  local radius=height/2
  local off=lerp_u32(TK.card,TK.text_muted,.22)
  box(dl,right-width,cy-radius,width,height,enabled and color or off,nil,radius)
  local x=enabled and right-radius or right-width+radius
  r.ImGui_DrawList_AddCircleFilled(dl,x,cy,radius-u(2),enabled and TK.accent_text or TK.text_faint,18)
end

local function draw_source_card(c,compact)
  local binding=module.binding
  local source=binding and binding.source
  local w=r.ImGui_GetContentRegionAvail(c)
  local h=u(compact and 94 or 112)
  local hit,hover,dl,x,y=surface(c,"source",w,h)
  local canvas=lerp_u32(TK.bg,TK.input_bg,.63)
  box(dl,x,y,w,h,canvas,TK.border_str,u(10))
  local pad,cy=u(12),y+u(22)
  if not source then
    local left=x+u(17)
    local diagram=w>=u(355)
    local artWidth=math.min(w*.36,u(196))
    local room=w-u(34)-(diagram and (artWidth+u(14)) or 0)
    if diagram then signal_art(dl,x+w-u(17)-artWidth,y+h/2,artWidth) end
    label(dl,FONT.mono_med,10,left,y+h/2-u(25),TK.accent,t("ИСТОЧНИК","SOURCE"))
    label(dl,FONT.inter_semi,compact and 14 or 16,left,y+h/2-u(2),TK.text,
      fit(c,FONT.inter_semi,compact and 14 or 16,t("Выберите аудио в REAPER","Select audio in REAPER"),room))
    label(dl,FONT.inter_reg,12,left,y+h/2+u(21),TK.text_muted,
      fit(c,FONT.inter_reg,12,t("Один или несколько айтемов на дорожке","One or more items on one track"),room))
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
  for i=1,7 do
    local tick=left+i*width/8
    box(dl,tick,top,1,height,TK.border,nil,0)
    box(dl,tick,top,1,u(4),TK.text_faint,nil,0)
  end
  box(dl,left,top+height/2,width,1,TK.border,nil,0)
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
    local text=model_label(id)..(module.review.split_kit and " + DrumSep" or "").."    ·    "..(module.review.backend or ""):upper()
    if module.review.kit_backend then text=text.." + "..module.review.kit_backend:upper() end
    if module.review.cached then text=text..t("    ·    Из кэша","    ·    Cached") end
    mono_text(c,TK.text_muted,text)
    return id
  end
  local w=r.ImGui_GetContentRegionAvail(c)
  local gap=u(10)
  local first=compact and w or math.floor((w-gap)*.5)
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
      local group
      for _,choice in ipairs(installed) do
        local engine=backend.models.models[choice].engine
        if engine~=group then
          group=engine
          r.ImGui_TextColored(c,TK.accent,engine)
        end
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
    muted_text(c,t("Установите модель в разделе «Настройки → Модели».","Install a model in Settings → Models."),true)
  end
  if inline then r.ImGui_SameLine(c,first+gap,0)
  else muted_text(c,t("Устройство","Device"),false) end
  if module:uses_stems(id) then
    local auto=t("Авто · Vulkan / CPU","Auto · Vulkan / CPU")
    r.ImGui_SetNextItemWidth(c,-1)
    if r.ImGui_BeginCombo(c,"##kit_device",module.kit_device=="cpu" and "CPU" or auto) then
      for _,device in ipairs({"auto","cpu"}) do
        if r.ImGui_Selectable(c,device=="cpu" and "CPU" or auto,module.kit_device==device) then
          module.kit_device=device
          module:save_settings()
        end
      end
      r.ImGui_EndCombo(c)
    end
  else draw_device(c) end
  r.ImGui_EndDisabled(c)
  return id
end

local short={no_reverb={"Сухой сигнал","Dry"},noreverb={"Сухой сигнал","Dry"},reverb={"Реверб.","Reverb"},
  ac_guitar={"Акустика","Acoustic"},e_guitar={"Электро","Electric"},piano={"Пианино","Piano"},
  keys={"Клавиши","Keys"},pitched_perc={"Перкуссия","Percussion"},sfx={"Эффекты","Effects"}}
local function stem_name(stem,abbrev)
  return t(table.unpack((abbrev and short[stem]) or backend.audio.composition_names[stem]))
end
local function channel(c,stem,index,w,checked,compact)
  local h=u(compact and 31 or 38)
  local hit,hover,dl,x,y=surface(c,"stem_"..stem,w,h)
  local cy=y+h/2
  local tone=channel_color(stem)
  local ink=checked and tone or TK.text_faint
  local fill=hover and lerp_u32(TK.card,tone,.14) or checked and TK.input_bg or TK.bg
  box(dl,x,y,w,h,fill,not checked and TK.border or nil,u(6))
  label(dl,FONT.mono_med,11,x+u(12),cy,ink,string.format("%02d",index))
  box(dl,x+u(34),cy-u(7),1,u(14),TK.border_str,nil,0)
  local left=x+u(45)
  local avail=w-u(94)
  local full=stem_name(stem)
  local text=calc_text(c,FONT.inter_reg,13,full)<=avail and full or stem_name(stem,true)
  label(dl,FONT.inter_reg,13,left,cy,checked and TK.text or TK.text_muted,fit(c,FONT.inter_reg,13,text,avail))
  toggle(dl,x+w-u(11),cy,checked,tone)
  if hover and text~=full then r.ImGui_SetTooltip(c,full) end
  return hit
end

local function result_row(c,stem,index,w,checked)
  local h=u(39)
  local hit,hover,dl,x,y=surface(c,"result_"..stem.name,w,h)
  local cy=y+h/2
  local tone=channel_color(stem.name)
  local tint=checked and tone or TK.text_faint
  box(dl,x,y,w,h,hover and TK.card_hover or TK.input_bg,nil,u(6))
  local player=module.preview
  local active=player.playing==stem
  local allowed=player.can_play and (r.GetPlayState()&5)==0
  local right=x+w-u(11)
  toggle(dl,right,cy,checked,tone)
  local edge=right-u(42)
  local width=math.max(u(38),math.floor(w*.32))
  local wx=edge-width
  local px=wx-u(19)
  if player.can_play then play_icon(dl,px,cy,active,allowed) end
  local start=x+u(11)
  if w>u(335) then
    label(dl,FONT.mono_med,11,start,cy,tint,string.format("%02d",index))
    box(dl,start+u(23),cy-u(7),1,u(14),TK.border_str,nil,0)
    start=start+u(34)
  end
  local text=stem_name(stem.name)
  local room=(player.can_play and px-u(15) or wx-u(6))-start
  local caption=calc_text(c,FONT.inter_reg,13,text)<=room and text or stem_name(stem.name,true)
  label(dl,FONT.inter_reg,13,start,cy,checked and TK.text or TK.text_muted,fit(c,FONT.inter_reg,13,caption,room))
  if stem.complete then wave(dl,stem.peaks,wx,cy-u(12),width,u(24),player.position,tint)
  else box(dl,wx,cy,width,1,TK.border_str,nil,0) end
  if hover then
    local mx=r.ImGui_GetMousePos(c)
    if player.can_play and mx>=px-u(14) and mx<=edge then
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
  local split=module:split_kit(model)
  if not module.review and backend.models.models[model].category=="mix" then
    local available=module:stem_registration(kit_id)~=nil
    local disabled=module:busy() or module.storage.restart_required or not available
    local w,h=r.ImGui_GetContentRegionAvail(c),u(28)
    local caption=t("Разделить на элементы установки","Split into drum kit pieces")
    r.ImGui_BeginDisabled(c,disabled)
    local hit,hover,dl,x,y=surface(c,"split_kit",w,h)
    if hit and not disabled then
      split=not split
      module.kit_enabled[model]=split
      module:save_settings()
    end
    label(dl,FONT.inter_reg,13,x,y+h/2,hover and TK.text or TK.text_muted,fit(c,FONT.inter_reg,13,caption,w-u(36)))
    toggle(dl,x+w-u(11),y+h/2,split,available and TK.accent or TK.text_faint)
    r.ImGui_EndDisabled(c)
    if not available then
      muted_text(c,t("Установите MDX23C DrumSep в настройках.","Install MDX23C DrumSep in Settings."),true)
    elseif hover then
      r.ImGui_SetTooltip(c,t("DrumSep разделит стем барабанов на шесть элементов. Выберите нужные дорожки ниже.",
        "DrumSep replaces the drums stem with six kit pieces. Select the tracks to keep below."))
    end
  end
  local names=module:stem_names(model,split)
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
  local h=u(32)
  local link=n==total and t("Снять все","Clear all") or t("Выбрать все","Select all")
  local lw=calc_text(c,FONT.inter_semi,12,link)+u(10)
  local expand=settings.outputs_section_open~=false or module.review~=nil
  local clicked,_,dl,x,y=surface(c,"tracks",w-lw,h)
  local title=module.review and t("Результат","Results") or t("Стемы","Stems")
  if not module.review then
    icon(r,dl,expand and "down" or "next",x,y+u(9),u(15),TK.text_muted)
    if clicked then settings.outputs_section_open=not expand;save("outputs_section_open",expand and "0" or "1") end
  end
  local stats=n.." / "..total
  local start=x+(module.review and 0 or u(19))
  local sw=calc_text(c,FONT.mono_med,10,stats)+u(14)
  local caption=fit(c,FONT.inter_semi,14,title,x+w-lw-start-sw-u(12))
  local badge=start+calc_text(c,FONT.inter_semi,14,caption)+u(9)
  label(dl,FONT.inter_semi,14,start,y+h/2,TK.text,caption)
  box(dl,badge,y+h/2-u(10),sw,u(20),TK.accent_soft,nil,u(10))
  label(dl,FONT.mono_med,10,badge+u(7),y+h/2,TK.accent,stats)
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
      for i,stem in ipairs(module.review.stems) do
        if result_row(c,stem,i,w,marked[stem.name]~=false) then
          marked[stem.name]=marked[stem.name]==false
          persist()
        end
      end
    else
      local cols=compact and 1 or 2
      local gap=u(10)
      local tw=(w-gap*(cols-1))/cols
      for i,stem in ipairs(names) do
        if (i-1)%cols~=0 then r.ImGui_SameLine(c,0,gap) end
        if channel(c,stem,i,tw,marked[stem]~=false,compact) and not locked then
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
  r.ImGui_Dummy(c,1,u(1))
  r.ImGui_Separator(c)
  r.ImGui_BeginDisabled(c,module:busy() and not module.review)
  local width=r.ImGui_GetContentRegionAvail(c)
  local a,b=t("Под исходником","Below source"),t("В конце проекта","At project end")
  local w=math.min(width,math.max(calc_text(c,FONT.inter_reg,13,a),calc_text(c,FONT.inter_reg,13,b))+u(46))
  if width>w+u(100) then
    r.ImGui_AlignTextToFramePadding(c)
    r.ImGui_TextColored(c,TK.text_muted,t("Размещение","Placement"))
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
    local h=u(26)
    local hit,hover,dl,x,y=surface(c,"review_enabled",width,h)
    local caption=t("Просмотр перед вставкой","Review before inserting")
    local enabled=module.review_enabled
    label(dl,FONT.inter_reg,13,x,y+h/2,hover and TK.text or TK.text_muted,fit(c,FONT.inter_reg,13,caption,width-u(44)))
    toggle(dl,x+width-u(11),y+h/2,enabled,TK.accent)
    if hit then module.review_enabled=not enabled;module:save_settings() end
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

local function draw_progress(c,width)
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
end

local function draw_actions(c,model,marked,count)
  local direct=module:uses_stems(model)
  local engine,ready=module:engine()
  if direct then ready=module:stem_registration(model)~=nil end
  local reviewing=module.review~=nil
  local processing=module:busy() and not reviewing
  local blocked=module.storage.restart_required==true
  local width=r.ImGui_GetContentRegionAvail(c)
  if processing then
    draw_progress(c,width)
  else
    local bw=width
    if reviewing then
      if r.ImGui_Button(c,t("Назад","Back").."##back",u(75),u(43)) then module:cancel() end
      r.ImGui_SameLine(c,0,u(7))
      bw=width-u(82)
    end
    local setup=not direct and not ready and not reviewing
    local text=reviewing and t("Вставить в проект","Insert into project").."##insert" or
      setup and t("Подключить audio.cpp","Set up audio.cpp").."##engine" or
      t("Разделить на стемы","Separate stems").."##separate"
    local disabled=blocked or (direct and not ready and not reviewing) or (not setup and (not model or not module.binding or module.selection_issue~=nil or count==0))
    r.ImGui_BeginDisabled(c,disabled)
    r.ImGui_PushStyleColor(c,r.ImGui_Col_Button(),TK.accent)
    r.ImGui_PushStyleColor(c,r.ImGui_Col_ButtonHovered(),lerp_u32(TK.accent,TK.text,.15))
    r.ImGui_PushStyleColor(c,r.ImGui_Col_ButtonActive(),lerp_u32(TK.accent,TK.bg,.18))
    r.ImGui_PushStyleColor(c,r.ImGui_Col_Text(),TK.accent_text)
    local font=push_font(c,FONT.inter_bold,14)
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
  r.ImGui_Dummy(c,1,1)
  local x,y=r.ImGui_GetCursorScreenPos(c)
  local dl=r.ImGui_GetWindowDrawList(c)
  local cy=y+u(9)
  r.ImGui_DrawList_AddCircleFilled(dl,x+u(4),cy,u(3),ready and TK.accent or TK.text_faint)
  local runtime="audio.cpp "..(engine.version or "—")
  local device=module:device()=="cpu" and "CPU" or variant_label(engine.variant)
  if direct then
    runtime="stems.cpp "..module.drum_spec.version
    device=module.kit_device=="cpu" and "CPU" or "Vulkan / CPU"
    if module.review and module.review.backend=="vulkan" then device="Vulkan" end
  elseif model and module:split_kit(model) then
    runtime="audio.cpp + stems.cpp"
    device=module:device()=="cpu" and "CPU" or device.." + Auto"
  end
  if module.review and module.review.backend then
    local function device_name(value) return value=="vulkan" and "Vulkan" or value:upper() end
    device=device_name(module.review.backend)
    if module.review.kit_backend then device=device.." + "..device_name(module.review.kit_backend) end
  end
  runtime=fit(c,FONT.mono_reg,11,runtime,width-u(24)-calc_text(c,FONT.mono_reg,11,device))
  label(dl,FONT.mono_reg,11,x+u(14),cy,TK.text_muted,runtime)
  label(dl,FONT.mono_reg,11,x+width-calc_text(c,FONT.mono_reg,11,device),cy,TK.text_muted,device)
  r.ImGui_Dummy(c,1,u(18))
end

-- Keep the engine selector visible while the catalogue scrolls.
local function draw_model_tabs(c)
  if not model_tab then
    model_tab = module:uses_stems(module.split_model) and "stems.cpp" or "audio.cpp"
  end
  local gap = u(6)
  local width = math.floor((r.ImGui_GetContentRegionAvail(c) - gap) / 2)
  for i, engine in ipairs({"audio.cpp", "stems.cpp"}) do
    if i == 2 then r.ImGui_SameLine(c, 0, gap) end
    local active = model_tab == engine
    if active then r.ImGui_PushStyleColor(c, r.ImGui_Col_Button(), TK.accent_ui) end
    if r.ImGui_Button(c, engine .. "##models_" .. engine, width, u(29)) then model_tab = engine end
    if active then r.ImGui_PopStyleColor(c) end
  end
end

local function draw_settings_models(c)
  local w = r.ImGui_GetContentRegionAvail(c)
  local compact = w < u(510)
  local flags = r.ImGui_TableFlags_Borders() | r.ImGui_TableFlags_RowBg()
  if not r.ImGui_BeginTable(c, compact and "##models_small" or "##models", compact and 2 or 4, flags) then return end
  reaper.ImGui_TableSetupColumn(c, ui_text("Модель", "Model"), reaper.ImGui_TableColumnFlags_WidthStretch(), 1.65)
  if not compact then
    r.ImGui_TableSetupColumn(c, t("Размер", "Size"), r.ImGui_TableColumnFlags_WidthFixed(), u(72))
    r.ImGui_TableSetupColumn(c, t("Состояние", "Status"), r.ImGui_TableColumnFlags_WidthStretch(), 1.15)
  end
  r.ImGui_TableSetupColumn(c, "", r.ImGui_TableColumnFlags_WidthFixed(), math.min(w*.44,u(122)))
  reaper.ImGui_TableHeadersRow(c)
  local titles = {
    mix = ui_text("Композиция", "Full mix"), vocals = ui_text("Вокал", "Vocals"),
    drums = ui_text("Барабаны", "Drums"),
    cleanup = ui_text("Очистка аудио", "Audio cleanup"),
  }
  local category
  for _, id in ipairs(backend.models.order) do
    local model = backend.models.models[id]
    if model.engine == model_tab then
      if category ~= model.category then
        category = model.category
        reaper.ImGui_TableNextRow(c)
        reaper.ImGui_TableNextColumn(c)
        reaper.ImGui_TextColored(c, TK.accent, titles[category])
      end
      reaper.ImGui_TableNextRow(c)
      reaper.ImGui_TableNextColumn(c)
      reaper.ImGui_TextWrapped(c, model.label)
      if model.engine == "stems.cpp" and reaper.ImGui_IsItemHovered(c) then
        local license = model.license == "unknown" and t("Лицензия весов не указана.", "Model license unspecified.")
          or model.license == "other" and t("Условия использования указаны в описании весов.", "See the model card for terms.")
          or model.license:upper()
        r.ImGui_SetTooltip(c, "stems.cpp · Vulkan / CPU\n" .. license)
      elseif model.license == "cc-by-nc-4.0" and reaper.ImGui_IsItemHovered(c) then
        reaper.ImGui_SetTooltip(c, ui_text("CC BY-NC 4.0 · Некоммерческое использование", "CC BY-NC 4.0 · Non-commercial use"))
      end
      if not compact then r.ImGui_TableNextColumn(c) end
      muted_text(c, string.format("%.1f MB", model.bytes / 1000000), false)
      if not compact then r.ImGui_TableNextColumn(c) end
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
      if repair then
        label = compact and t("Повторить","Retry") or t("Скачать заново","Redownload")
      end
      if reaper.ImGui_Button(c, label .. "##model_" .. id, -1) then
        if installed then
          module.split_model = id
          module:save_settings()
        else
          action(function() module:install(id) end)
        end
      end
      reaper.ImGui_EndDisabled(c)
    end
  end
  reaper.ImGui_EndTable(c)
end

local function draw_folder_path(c, id, current, blocked, apply)
  local inline = r.ImGui_GetContentRegionAvail(c) >= u(380)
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
  if inline then r.ImGui_SameLine(c) end
  if reaper.ImGui_Button(c, ui_text("Открыть папку", "Open folder") .. "##folder_open_" .. id) then
    action(function() module.storage:open_folder(current) end)
  end
  if inline then r.ImGui_SameLine(c) end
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
end

local function draw_appearance(c)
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
      local w = (reaper.ImGui_GetContentRegionAvail(c) - ui_size(6) * (#options-1)) / #options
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
end

local boosty = "https://boosty.to/aiwist"
local function open_boosty()
  if r.CF_ShellExecute then
    r.CF_ShellExecute(boosty)
  else
    r.ExecProcess('explorer.exe "'..boosty..'"',-1)
  end
end

local function settings_row(c,id,symbol,title,detail,external)
  local w,h=r.ImGui_GetContentRegionAvail(c),u(56)
  local hit,hover,dl,x,y=surface(c,id,w,h)
  local cy=y+h/2
  local tint=hover and TK.accent or TK.text_muted
  box(dl,x,y,w,h,hover and TK.card_hover or TK.card,hover and TK.accent or TK.border,u(9))
  local size=external and u(29) or u(20)
  icon(r,dl,symbol,x+u(26)-size/2,cy-size/2,size,TK.accent)
  local left,space=x+u(50),w-u(86)
  label(dl,FONT.inter_semi,14,left,cy-u(9),TK.text,fit(c,FONT.inter_semi,14,title,space))
  local caption=fit(c,FONT.inter_reg,12,detail,space)
  label(dl,FONT.inter_reg,12,left,cy+u(10),external and TK.accent or TK.text_muted,caption)
  icon(r,dl,external and "external" or "next",x+w-u(27),cy-u(8),u(16),external and TK.accent or tint)
  if hover then
    r.ImGui_SetMouseCursor(c,r.ImGui_MouseCursor_Hand())
    if external or caption~=detail then r.ImGui_SetTooltip(c,external and boosty or detail) end
  end
  return hit
end

local function draw_diagnostics(c)
  draw_engine_settings(c)
  draw_drum_settings(c)
  r.ImGui_Dummy(c,1,u(4))
  draw_support(c,"settings")
end

local function draw_settings(c)
  local sections={
    {"models","models",t("Модели","Models"),t("Установка и выбор моделей","Install and select models"),draw_settings_models},
    {"engines","engines",t("Движки и диагностика","Engines and diagnostics"),"audio.cpp · stems.cpp",draw_diagnostics},
    {"storage","folder",t("Хранение","Storage"),t("Папки данных и моделей","Data and model folders"),draw_storage_settings},
    {"view","view",t("Интерфейс","Interface"),t("Язык, тема, масштаб","Language, theme, scale"),draw_appearance},
  }
  local page=settings_page
  local title,render=t("Настройки","Settings")
  for _,item in ipairs(sections) do
    if item[1]==page then title,render=item[3],item[5] end
  end
  local w=r.ImGui_GetContentRegionAvail(c)
  local hit,hover,dl,x,y=surface(c,"settings_back",w,u(29))
  local tint=hover and TK.accent or TK.text_muted
  icon(r,dl,"back",x+u(3),y+u(5),u(18),tint)
  label(dl,FONT.inter_semi,14,x+u(31),y+u(14),tint,fit(c,FONT.inter_semi,14,title,w-u(35)))
  if hover then
    r.ImGui_SetMouseCursor(c,r.ImGui_MouseCursor_Hand())
    r.ImGui_SetTooltip(c,t("Назад","Back"))
  end
  if hit then settings_page=render and "home" or nil; return end

  -- Keep navigation and job controls visible while a long page scrolls.
  local running=module.job and module:busy() and not module.review
  if page=="models" then draw_model_tabs(c) end
  local _,h=r.ImGui_GetContentRegionAvail(c)
  local body="##settings_"..page.."_body"..(page=="models" and model_tab or "")
  if r.ImGui_BeginChild(c,body,0,math.max(1,h-(running and u(62) or 0))) then
    if module.storage.restart_required then
      muted_text(c,t("Папка данных изменена. Откройте Ai ReaStems заново.","Reopen Ai ReaStems to use the new data folder."),true)
    elseif module.message and not running and (module.error or
        (page=="engines" and (module.last_action=="engine" or module.last_action=="drum_engine")) or
        (page=="models" and module.last_action=="install")) then
      muted_text(c,module.message,true)
    end
    if render then
      render(c)
    else
      for _,item in ipairs(sections) do
        if settings_row(c,"settings_"..item[1],item[2],item[3],item[4]) then settings_page=item[1] end
      end
      r.ImGui_Dummy(c,1,u(3))
      if settings_row(c,"about","brand",t("Автор · Aiwist","Author · Aiwist"),
          t("Поддержать на Boosty","Support on Boosty"),true) then action(open_boosty) end
    end
    r.ImGui_EndChild(c)
  end
  if running then draw_progress(c,w) end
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

local function draw_separation(c)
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
end

local function draw(c)
  local colors,vars=push_theme(c)
  local font=push_font(c,FONT.inter_reg,13)
  local viewport=r.ImGui_GetMainViewport(c)
  local vx,vy=r.ImGui_Viewport_GetWorkPos(viewport)
  local vw,vh=r.ImGui_Viewport_GetWorkSize(viewport)
  local first=r.ImGui_Cond_FirstUseEver()
  r.ImGui_SetNextWindowPos(c,vx+vw/2,vy+vh/2,first,.5,.5)
  r.ImGui_SetNextWindowSize(c,u(548),math.min(vh-40,u(786)),first)
  r.ImGui_SetNextWindowSizeConstraints(c,u(296),u(285),math.max(vw,u(296)),math.max(vh,u(285)))
  local visible,open=r.ImGui_Begin(c,name,true,r.ImGui_WindowFlags_NoNavInputs())
  if visible then
    draw_hero(c)
    r.ImGui_Dummy(c,1,u(1))
    if settings_page then draw_settings(c) else draw_separation(c) end
    r.ImGui_End(c)
  end
  pop_font(c,font)
  r.ImGui_PopStyleVar(c,vars)
  r.ImGui_PopStyleColor(c,colors)
  return open
end

return {draw=draw, attach_fonts=attach_fonts}
end
