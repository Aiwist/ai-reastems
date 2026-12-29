-- Run from project root with Lua 5.4. No REAPER state or real tracks are used.
-- Optional first argument: path to a completed local DeFormer-S job directory.
local base="ReaStems"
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
  ImGui_DrawList_AddBezierCubic=function()calls.lines=(calls.lines or 0)+1 end,
  ImGui_Button=function(_,id)
    calls[id]=true
    return click and id:sub(-#click)==click
  end,
  ImGui_ProgressBar=function(_,p,_,_,caption)calls.progress={p,caption} end,
  ImGui_IsPopupOpen=function()return false end,ImGui_BeginPopup=function()return false end,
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
m.devices={{index=0,name="Example",pci="01"}}
local settings={theme="cyan",language="ru",scale=1}
local ui=dofile(base..'/lib/ui.lua')(r,backend,settings,"Ai ReaStems","0.8.0",function()end)
local function draw(hit)
  click,calls=hit,{}
  assert(ui.draw(1))
  assert(calls.aw==2,'The AW mark must keep both SVG contours')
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
assert(m.split_model=='mdx23c_drumsep')
assert(not calls['##split_kit'] and calls['##stem_hh'])
assert(backend.audio.track_name('hh')=='hi-hat')
local engine=m.engine
function m:engine()return {},false end
draw()
assert(calls['Разделить на стемы##separate'] or calls['Separate stems##separate'])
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
draw()
assert(calls.lines==4)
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
-- Test the actual ImGui placement commands, including a detached dock on a
-- high-DPI monitor above or left of the primary screen.
local function test_settings()
  local opened,anchorX,anchorY,dpi,bounds
  local initial=r.ImGui_GetCursorScreenPos
  local result
  r.ImGui_IsPopupOpen=function(_,id)return opened and id=='settings_popup' end
  r.ImGui_GetCursorScreenPos=function() return anchorX-w,anchorY-math.floor(38*settings.scale+.5) end
  r.ImGui_PointConvertNative=function(_,x,y,to_native)
    local f=to_native and dpi or 1/dpi
    return x*f,y*f
  end
  r.my_getViewport=function(_,_,_,_,x,y,right,bottom,work)
    assert(work and x>=bounds[1] and right<=bounds[3] and y>=bounds[2] and bottom<=bounds[4])
    return table.unpack(bounds)
  end
  r.ImGui_SetNextWindowPos=function(_,x,y,cond)
    result={x=x,y=y,cond=cond}
  end
  r.ImGui_SetNextWindowSize=function(_,width,height)result.w=width;result.h=height end
  r.ImGui_SetNextWindowSizeConstraints=function(_,minw,minh,maxw,maxh)
    result.maxw=maxw;result.maxh=maxh;result.minw=minw;result.minh=minh
  end
  r.ImGui_Cond_Always=function()return 1 end
  local cases=0
  opened=true
  for _,rect in ipairs({{0,0,2560,1390},{-1920,40,0,1080},{240,-900,1520,0},{0,0,680,550}}) do
    bounds=rect
    for _,factor in ipairs({1,1.25,1.5}) do
      dpi=factor
      for _,scale in ipairs({.75,1,1.25,1.5}) do
        settings.scale=scale
        for _,fx in ipairs({.15,.62,.98}) do
          for _,fy in ipairs({.1,.95}) do
            anchorX=math.floor((rect[1]+(rect[3]-rect[1])*fx)/dpi)
            anchorY=math.floor((rect[2]+(rect[4]-rect[2])*fy)/dpi)
            draw()
            assert(result.cond==1 and result.w>0 and result.minw==result.w and result.w==result.maxw)
            assert(result.h==0 and result.maxh>=result.minh and result.minh>0)
            assert(result.x*dpi>=rect[1] and (result.x+result.w)*dpi<=rect[3])
            assert(result.y*dpi>=rect[2] and (result.y+result.maxh)*dpi<=rect[4])
            cases=cases+1
          end
        end
      end
    end
  end
  opened=false
  r.ImGui_GetCursorScreenPos=initial
  print(cases,'settings popup placements OK')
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
  local popup,opened=r.ImGui_BeginPopup,r.ImGui_IsPopupOpen
  r.ImGui_IsPopupOpen=function(_,id)return id=='settings_popup' end
  r.my_getViewport=function()return -100,-100,1600,900 end
  r.ImGui_BeginPopup=function()return true end
  r.ImGui_CollapsingHeader=function(_,name)return name:match('stems%.cpp$')~=nil end
  r.ImGui_TreeNode=function()return false end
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
  r.ImGui_BeginPopup,r.ImGui_IsPopupOpen=popup,opened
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
