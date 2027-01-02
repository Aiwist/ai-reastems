-- Run from project root with Lua 5.4. No REAPER state or real tracks are used.
-- Optional first argument: path to a completed local DeFormer-S job directory.
local base="ReaStems"
local runtime=dofile(base..'/lib/audio_cpp_runtime.lua')
local builds={'audio.cpp-0.9.10-Preview-cpu','audio.cpp-0.9.9-vulkan','audio.cpp-0.9.8-cpu'}
local stable=runtime.installed({
  EnumerateSubdirectories=function(_,index) return builds[index+1] end,
  file_exists=function() return true end,
},'test')
assert(#stable==1 and stable[1].directory==builds[2], 'preview or obsolete build in menu')
local json=dofile(base.."/lib/json.lua")
local w,click,rev,inserted,mark,stopped=480,nil,1,nil,nil,0
local calls,project={},{}
local real=arg and arg[1]
local ext={}
local duration=25
if real then
  local spec=dofile(base..'/lib/stem_audio.lua').wav(real..'/input.wav')
  duration=spec.frames/spec.rate-1.25
  ext.storage_mode='custom'
  ext.storage_path=assert(real:gsub('\\','/'):match('^(.*)/stems_jobs/%x+$'))
end
local r=setmetatable({
  GetResourcePath=function() return os.getenv('APPDATA')..'/REAPER' end,
  GetExtState=function(_,k)return ext[k] or '' end,SetExtState=function(_,k,v) ext[k]=v end,
  file_exists=function()return false end,genGuid=function() return string.rep("a",32) end,
  time_precise=os.clock,GetProjectStateChangeCount=function()return rev end,
  CountSelectedMediaItems=function() return 1 end,GetSelectedMediaItem=function()return 1 end,
  EnumProjects=function()return project end,GetActiveTake=function()return 2 end,
  GetMediaItem_Track=function() return 3 end,TakeIsMIDI=function()return false end,
  GetTrackName=function()return true,'Track' end,GetTrackGUID=function()return 't' end,
  GetSetMediaItemInfo_String=function()return true,'i' end,
  GetSetMediaItemTakeInfo_String=function()return true,'a' end,
  GetItemStateChunk=function() return true,mark or 'data' end,
  GetMediaItemInfo_Value=function(_,k) return k=='D_POSITION' and 1 or duration end,
  GetTakeName=function()return 'Audio – пример.wav' end,ValidatePtr2=function()return true end,
  GetMediaItemTake_Source=function() return 4 end,GetMediaSourceNumChannels=function()return 2 end,
  new_array=function()return setmetatable({},{__index=function()return .2 end}) end,
  GetMediaItemTake_Peaks=function(_,_,_,_,n)return n end,
  GetCursorPosition=function()return 8 end,GetPlayState=function()return 0 end,
  TimeMap_GetDividedBpmAtTime=function()return 120 end,
  CF_CreatePreview=function()return 5 end,CF_Preview_Play=function()return true end,
  CF_Preview_Stop=function()stopped=stopped+1 end,
  CF_Preview_SetValue=function(_,_,at)assert(at>1);return true end,
  CF_Preview_GetValue=function()return true,2 end,
  PCM_Source_CreateFromFile=function()return 4 end,PCM_Source_Destroy=function()end,
  ImGui_GetContentRegionAvail=function()return w,540 end,
  ImGui_Viewport_GetWorkPos=function()return 0,0 end,ImGui_Viewport_GetWorkSize=function()return 1400,900 end,
  ImGui_Begin=function()return true,true end,ImGui_BeginChild=function()return true end,
  ImGui_GetCursorScreenPos=function()return 0,0 end,ImGui_GetItemRectSize=function()return 80,20 end,
  ImGui_CalcTextSize=function(_,text)return utf8.len(text)*7,14 end,
  ImGui_InvisibleButton=function(_,id,width,h)
    assert(width>0 and h>0)
    calls[id]=h
    calls[id..'_width']=width
    return click==id
  end,
  ImGui_DrawList_PathFillConcave=function()calls.aw=(calls.aw or 0)+1 end,
  ImGui_DrawList_PathBezierCubicCurveTo=function(_,_,_,_,y2,x3,y3,n)
    if n==32 then
      assert(y2==y3)
      calls.curve={x3,y3}
    end
  end,
  ImGui_DrawList_PathLineTo=function(_,x,y)
    if calls.curve then
      assert(x>calls.curve[1] and y==calls.curve[2],"Stem branch must end with a level segment")
      calls.lines=(calls.lines or 0)+1
      calls.curve=nil
    end
  end,
  ImGui_DrawList_PathStroke=function()assert(not calls.curve,"Disjoint curve and line") end,
  ImGui_Button=function(_,id)
    calls[id]=true
    return click and id:sub(-#click)==click
  end,
  ImGui_ProgressBar=function(_,p,_,_,caption)calls.progress={p,caption} end,
  ImGui_OpenPopup=function()error("Settings should stay inside the main window")end,
  ImGui_BeginPopup=function(_,id)assert(id=="recent_results");return false end,
  ImGui_TreeNode=function()return false end,
  ImGui_CollapsingHeader=function()return true end,
  ImGui_InputText=function(_,id,path)calls[id]=path;return false,path end,
  ImGui_BeginTable=function(_,id,cols)calls[id]=cols;return true end,
  ImGui_BeginCombo=function()return false end,ImGui_Checkbox=function()return false end,
  ImGui_IsItemHovered=function()return false end,
}, {__index=function(_,k)
  if k:match('^ImGui_') then return function()return 0 end end
  error('Unexpected API: '..k)
end})
local backend=dofile(base..'/lib/backend.lua')(r,base,'test')
local m=backend.module
m.record_error=function(self,e) self.error=e end
m.fail=function(_,e)error(e,0)end
function m:stem_registration()return 'installed' end
function m:engine()return {variant="cuda13.3",version="0.9.9"},true end
m.devices={{index=0,name="Example",pci="01",bytes=8e9}}
local settings={theme="cyan",language="ru",scale=1}
local ui=dofile(base..'/lib/ui.lua')(r,backend,settings,"Ai ReaStems","0.10.0",function()end)
local function draw(hit)
  click,calls=hit,{}
  assert(ui.draw(1))
  assert(calls.aw==(calls["##about"] and 4 or 2),'The AW mark must keep both SVG contours')
end
local n=0
for _,id in ipairs(backend.models.order) do
  m.split_model=id
  for _,theme in ipairs({'cyan','dark','light','lilac'}) do
    settings.theme=theme
    for _,scale in ipairs({.75,1,1.25,1.5}) do
      settings.scale=scale
      for _,lang in ipairs({'ru','en'}) do
        settings.language=lang
        for _,width in ipairs({262,475}) do
          w=width*scale
          draw()
          for _,k in ipairs(m:stem_names(id))do
            local rowHeight=assert(calls['##stem_'..k])/scale
            assert(math.abs(rowHeight-(width<411 and 31 or 38))<1)
            local rowWidth=calls['##stem_'..k..'_width']
            assert(math.abs(rowWidth-(width<411 and w or (w-10*scale)/2))<1)
          end
          n=n+1
        end
      end
    end
  end
end
print(n,'responsive picker layouts OK')
assert(#backend.models.order==17)
local inventory,files,cleanups,labels={}, {}, 0, {}
for _,key in ipairs(backend.models.order) do
  local info=backend.models.models[key]
  assert(not files[info.sha256] and not labels[info.label], 'Duplicate weights or label: '..key)
  files[info.sha256], labels[info.label] = true, true
  inventory[info.engine]=(inventory[info.engine] or 0)+1
  if info.category=='cleanup' then
    cleanups=cleanups+1
    assert(m:uses_stems(key) and #info.stems==2)
    assert(m.split_outputs[key][info.stems[1]]~=false and m.split_outputs[key][info.stems[2]]==false)
  end
end
assert(cleanups==6 and inventory['audio.cpp']==7 and inventory['stems.cpp']==10)
assert(not backend.models.models.stems_htdemucs and not backend.models.models.stems_htdemucs_6s and not backend.models.models.mel_band_roformer_kim)
m.split_model='mdx23c_drumsep'
draw()
assert(not calls['##split_kit'] and calls['##stem_hh'])
assert(backend.audio.track_name('hh')=='hi-hat')
local engine=m.engine
function m:engine()return {},false end
draw()
assert(calls['Разделить на стемы##separate'] or calls['Separate stems##separate'])
m.split_model='uvr_denoise_lite'
draw()
assert(calls['##stem_denoised'] and calls['##stem_noise'] and not calls['##split_kit'])
assert(calls['Разделить на стемы##separate'] or calls['Separate stems##separate'])
draw('##stem_noise')
assert(m.split_outputs.uvr_denoise_lite.noise)
m.split_model='htdemucs_ft'
draw('##split_kit')
assert(m:split_kit('htdemucs_ft') and calls['##stem_kick'] and not calls['##stem_drums'])
draw('##split_kit')
m.engine=engine
m.split_model='htdemucs'
draw('##split_kit')
assert(m:split_kit('htdemucs') and #m:stem_names('htdemucs',true)==9)
assert(not calls['##stem_drums'] and calls['##stem_toms'] and calls['##stem_vocals'])
draw('##stem_hh')
assert(m.split_outputs.htdemucs.hh==false)
draw('##split_kit')
assert(not m:split_kit('htdemucs') and calls['##stem_drums'] and not calls['##stem_hh'])
local registered=m.stem_registration
function m:stem_registration(model) if model~='mdx23c_drumsep' then return 'installed' end end
draw('##split_kit')
assert(not m:split_kit('htdemucs') and calls['##stem_drums'])
m.stem_registration=registered
m.split_model='deformer_s'
print('Standalone and mix DrumSep controls OK')
local binding=m.binding
m.binding=nil
local previous_scale=settings.scale
for _,scale in ipairs({.75,1,1.25,1.5}) do
  settings.scale=scale
  draw()
  assert(calls.lines==4)
end
settings.scale=previous_scale
m.binding=binding
draw('##tracks')
draw()
assert(not calls['##stem_vocals'])
draw('##tracks')
draw()
assert(calls['##stem_vocals'])
draw('##review_enabled')
assert(not m.review_enabled)
draw('##review_enabled')
assert(m.review_enabled)
-- Exercise embedded settings without opening a browser, installing or saving.
local function test_settings()
  local opened={}
  r.CF_ShellExecute=function(url)opened[#opened+1]=url end
  r.ExecProcess=function(cmd,timeout)
    assert(timeout==-1 and cmd=='explorer.exe "https://boosty.to/aiwist"')
    opened[#opened+1]='fallback'
  end
  local initial=m.split_model
  for _,lang in ipairs({'en','ru'}) do
    for _,scale in ipairs({.75,1,1.25,1.5}) do
      for _,width in ipairs({270,620}) do
        settings.language,settings.scale,w=lang,scale,width*scale
        draw("##settings_gear")
        for _,id in ipairs({"models","engines","storage","view"}) do
          assert(calls["##settings_"..id] and calls["##about"] and not calls["##stem_vocals"])
          draw("##settings_"..id)
          draw()
          assert(calls["##settings_back"] and not calls["##about"])
          if id=="models" then
            assert(width<510 and calls["##models_small"]==2 or width>=510 and calls["##models"]==4)
            for _,tab in ipairs({"stems.cpp","audio.cpp"}) do
              draw("##models_"..tab)
              local count=0
              for label in pairs(calls) do
                local key=label:match("##model_(.+)$")
                if key then
                  assert(backend.models.models[key].engine==tab, "Model in wrong tab: "..key)
                  count=count+1
                end
              end
              assert(count==inventory[tab] and m.split_model==initial)
            end
          elseif id=="engines" then
            assert(calls["Проверить обновления##drum_check"] or calls["Check for updates##drum_check"])
            assert(calls["Сохранить отчёт об ошибке##report_settings"] or calls["Save error report##report_settings"])
          elseif id=="storage" then assert(calls["##folder_path_data"] and calls["##folder_path_models"])
          else assert(calls["RU##language1"] and calls["150%##scale4"]) end
          draw("##settings_back")
          draw()
        end
        draw("##settings_back")
        draw()
        assert(calls["##stem_vocals"] and m.split_model==initial)
      end
    end
  end
  assert(#opened==0)
  draw("##settings_gear")
  draw("##about")
  r.CF_ShellExecute=false
  draw("##about")
  assert(#opened==2 and opened[1]=="https://boosty.to/aiwist" and opened[2]=="fallback")
  m.phase,m.job,m.progress="running",{action="install"},.4
  draw("##settings_models")
  draw()
  assert(calls.progress[1]==.4 and (calls["Стоп"] or calls["Stop"]))
  m.phase,m.job,m.progress="idle",nil,0
  draw("##settings_gear")
  assert(calls["##stem_vocals"])
  print("Embedded settings, 4 sections, progress, back, Boosty via SWS and Explorer OK")
end
test_settings()
-- Exercise the new settings panel without writing state or contacting GitHub.
local function test_drum_updates()
  local pending,commands=nil,{}
  local initial=m.request_drum_engine
  function m:request_drum_engine(op)
    commands[#commands+1]=op
    if op=='install' then pending=self.drum_update.version end
  end
  draw("##settings_gear")
  draw("##settings_engines")
  local function offered(key)
    for id in pairs(calls) do if id:find('##drum_'..key,1,true) then return true end end
  end
  for _,lang in ipairs({'en','ru'}) do
    settings.language=lang
    m.drum_previous,m.drum_update=nil,nil
    local before=#commands
    draw()
    assert(#commands==before and offered('check') and not offered('install') and not offered('rollback'))
    draw('##drum_check')
    assert(commands[before+1]=='check')
    m.drum_update={version='0.1.10',available=false,bytes=17010459}
    draw()
    assert(not offered('install'))
    m.drum_update={version='1.0.0',available=true,bytes=17010459}
    draw('##drum_install')
    assert(commands[before+2]=='install' and pending=='1.0.0')
    m.drum_update,m.drum_previous=nil,'0.1.10'
    draw('##drum_rollback')
    assert(commands[before+3]=='rollback')
  end
  m.request_drum_engine=initial
  m.drum_previous=nil
  draw("##settings_gear")
  print('Manual DrumSep check, availability, install and rollback buttons OK')
end
test_drum_updates()
m.split_model='deformer_s'
draw('##select_all')
local flags=m.split_outputs.deformer_s
for _,v in ipairs(m:stem_names('deformer_s'))do assert(flags[v]==false)end
draw('##stem_bass')
assert(flags.bass and not flags.drums)
local id=real and real:match('(%x+)$') or string.rep('F',32)
local result
if real then
  result=assert(json.load_json(real..'/result.json'))
else
  result={job_id=id,ok=true,stems={},backend='cuda'}
  for _,k in ipairs(m:stem_names('deformer_s'))do
    result.stems[#result.stems+1]={name=k,wav=m.storage.root..'/stems_jobs/'..id..'/stems/'..k..'.wav'}
  end
  m.audio.wav=function()return {frames=3000000,rate=44100} end
end
m.storage.read=function()return result end
local function run()
  m.job={id=id,model='deformer_s',action='separate',work=real or 'unused',started=0}
  m.phase='running'
  m.windows_done,m.windows_total,m.progress=7,13,.53
  draw()
  assert(calls.progress[2]:find("7/13"))
  m:tick()
end
run()
assert(m.review and #m.review.stems==12 and not inserted)
for i=1,500 do m:tick();if m.review.stems[12].complete then break end end
for _,stem in ipairs(m.review.stems)do
  assert(stem.complete)
  if real then assert(#stem.peaks==128) end
end
draw('##result_drums')
assert(flags.drums and flags.bass and not flags.piano)
m.preview:toggle(m.review.stems[1],m.review.seconds,.3)
m:tick()
assert(m.preview.position>0)
draw('##back')
assert(not m:busy() and not m.review and not inserted and stopped==1)
m:revisit(m.history[1])
m.audio.media_folder=function()return 'unused' end
r.RecursiveCreateDirectory=function()end
m.audio.trim=function(_,_,_,_,yield)yield()end
m.audio.build_peaks=function()end
local imported_kit
m.audio.insert_stems=function(_,_,_,_,files,last,kit)
  inserted,imported_kit=files,kit
  assert(last==m.at_end)
end
m.at_end=true
draw('##insert')
assert(m.phase=='importing')
m:tick()
assert(not imported_kit and #inserted==2 and inserted[1].name=='drums' and inserted[2].name=='bass')
assert(not m:busy() and not m.review)
m.review_enabled=false
m.choices={bass=true}
run()
assert(m.phase=='importing')
m:tick()
assert(#inserted==1 and inserted[1].name=='bass')
if not real then
  -- A recalled kit must retain its six outputs even when the new mix preference is off.
  m.review_enabled=true
  m.job={id=id,model='htdemucs',action='separate',work='unused',started=0,split_kit=true}
  m.phase='running'
  result.stems={}
  result.kit_backend='vulkan'
  for _,k in ipairs(m:stem_names('htdemucs',true))do
    result.stems[#result.stems+1]={name=k,wav=m.storage.root..'/stems_jobs/'..id..'/stems/'..k..'.wav'}
  end
  m:tick()
  assert(m.review.split_kit and #m.review.stems==9)
  draw('##back')
  assert(not m:split_kit('htdemucs'))
  m:revisit(m.history[1])
  draw()
  assert(calls['##result_kick'] and not calls['##result_drums'] and not calls['##split_kit'])
  draw('##select_all')
  draw('##select_all')
  draw('##result_hh')
  draw('##insert')
  m:tick()
  assert(imported_kit==m:stem_names('mdx23c_drumsep'))
  assert(#inserted==1 and inserted[1].name=='hh' and inserted[1].path:match('hi%-hat.wav$'))
end
m:revisit(m.history[1])
rev,mark=2,'changed'
assert(not pcall(m.insert_review,m,flags))
assert(#inserted==1)
print("Review, solo, back, history, selective import, direct import and changed source guard OK")
