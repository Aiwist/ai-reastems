-- Run from project root with Lua 5.4. Pass an installed ReaStems path as arg[1] to test that copy.
local base=arg and arg[1] or "ReaStems"
local audio=dofile(base.."/lib/stem_audio.lua")
local catalog=dofile(base.."/lib/json.lua").load_json(base.."/models_catalog.json")
local kit=catalog.models.mdx23c_drumsep.stems

local function check(names,with_kit,at_end,fail)
  local bus={name="old",depth=1}
  local source={name="source",depth=0}
  local tail={name="last existing",depth=-1}
  local outside={name="outside",depth=0}
  local tracks={bus,source,tail,outside}
  local refresh,began,ended=0,0,0
  local r={}
  function r.PreventUIRefresh(n) refresh=refresh+n end
  function r.Undo_BeginBlock2() began=began+1 end
  function r.Undo_EndBlock2() ended=ended+1 end
  function r.GetMediaTrackInfo_Value(t,key) assert(t==source and key=="IP_TRACKNUMBER");return 2 end
  function r.CountTracks() return #tracks end
  function r.InsertTrackAtIndex(i) table.insert(tracks,i+1,{depth=0}) end
  function r.GetTrack(_,i) return tracks[i+1] end
  function r.GetSetMediaTrackInfo_String(t,key,name) assert(key=="P_NAME");t.name=name;return true end
  function r.SetMediaTrackInfo_Value(t,key,value)
    assert(key=="I_FOLDERDEPTH" and t~=tail and t~=source and t~=bus and t~=outside)
    if fail=="closing" and value==-1 then return false end
    t.depth=value
    return true
  end
  function r.DeleteTrack(t)
    for i,track in ipairs(tracks) do if track==t then table.remove(tracks,i);return end end
    error("Unknown track")
  end
  function r.AddMediaItemToTrack(t) t.item={};return t.item end
  function r.SetMediaItemInfo_Value(item,k,v) item[k]=v end
  function r.AddTakeToMediaItem(item) item.take={};return item.take end
  function r.PCM_Source_CreateFromFile(path) if path~=fail then return path end end
  function r.SetMediaItemTake_Source(take,path) take.wav=path;return true end
  function r.GetSetMediaItemTakeInfo_String(take,_,name) take.name=name end
  function r.UpdateItemInProject() end
  function r.TrackList_AdjustWindows() end
  function r.UpdateArrange() end
  local files,pieces={},0
  for _,name in ipairs(names) do
    files[#files+1]={name=name,path=name..".wav"}
    if with_kit then for _,k in ipairs(kit) do if name==k then pieces=pieces+1 end end end
  end
  local ok,created,parent=pcall(audio.insert_stems,r,{},source,{position=3,duration=15},files,at_end,with_kit and kit)
  assert(refresh==0 and began==1 and ended==1)
  assert(bus.depth==1 and tail.depth==-1 and source.depth==0 and outside.depth==0)
  assert(tracks[1]==bus and tracks[2]==source and tracks[at_end and 3 or #tracks-1]==tail)
  assert(tracks[at_end and 4 or #tracks]==outside)
  if fail then assert(not ok and #tracks==4);return end
  assert(ok,created)
  assert(#created==#files+(pieces>0 and 1 or 0) and #tracks==4+#created)
  assert((parent~=nil)==(pieces>0))
  local depth=0
  for i,t in ipairs(created) do
    assert(tracks[(at_end and 4 or 2)+i]==t)
    if t==parent then
      assert(t.name=="drums" and not t.item and t.depth==1)
    else
      local item=t.item
      assert(item and item.D_POSITION==3 and item.D_LENGTH==15)
      assert(item.take.name==t.name)
      local id=item.take.wav:match("^(.*)%.wav$")
      assert(t.name==(id=="hh" and "hi-hat" or id))
      local inside=false
      for _,k in ipairs(kit) do if id==k and with_kit then inside=true end end
      assert(depth==(inside and 1 or 0))
      assert(t.depth==((parent and i==#created) and -1 or 0))
    end
    depth=depth+t.depth
  end
  assert(depth==0)
end

for _,at_end in ipairs({true,false}) do
  for mask=0,63 do
    local names={"bass","vocals"}
    for i,k in ipairs(kit) do if mask & (1<<(i-1))~=0 then names[#names+1]=k end end
    names[#names+1]="strings"
    check(names,true,at_end)
    if mask>0 then check({table.unpack(names,3,#names-1)},true,at_end) end
  end
  check({"drums","bass","vocals","other"},false,at_end)
  check({"bass","kick","hh","snare"},true,at_end,"hh.wav")
  check({"kick","snare"},true,at_end,"closing")
end
print("Drum folders: both placements, all kit subsets, existing folders, plain mixes and rollback OK")
