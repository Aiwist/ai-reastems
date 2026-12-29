-- Aiwist AW: aiwist-aw.svg, viewBox 0 0 100 100, both contours intact.
-- The utility symbols use a 24-unit canvas. Decode once per session.
local shapes={
  brand={0,'M 0 82 L 22 18 L 37 18 L 50 58 L 57 37 L 65 37 L 72 58 L 85 18 L 100 18 L 80 82 L 66 82 L 61 67 L 56 82 L 41 82 L 29 45 L 17 82 Z M 22 82 L 29 62 L 36 82 Z'},
  history={1.75,'M3 4 L3 10 L9 10 M3 10 C5 2 15 0 20 7 C25 15 16 26 7 20 L5 18 M12 7 L12 12 L16 14'},
  back={2,'M20 12 L4 12 M11 5 L4 12 L11 19'},
  external={2,'M5 19 L19 5 M6 5 L19 5 L19 18'},
  models={1.8,'M2 7 L12 2 L22 7 L12 12 Z M2 12 L12 17 L22 12 M2 17 L12 22 L22 17'},
  engines={1.8,'M5 5 L19 5 L19 19 L5 19 Z M9 9 L15 9 L15 15 L9 15 Z M9 2 L9 5 M15 2 L15 5 M9 19 L9 22 M15 19 L15 22 M2 9 L5 9 M2 15 L5 15 M19 9 L22 9 M19 15 L22 15'},
  folder={1.8,'M2 6 C2 5 3 4 4 4 L9 4 L12 7 L20 7 C21 7 22 8 22 9 L22 18 C22 19 21 20 20 20 L4 20 C3 20 2 19 2 18 Z M2 10 L22 10'},
  view={1.8,'M4 3 L20 3 C21 3 22 4 22 5 L22 15 C22 16 21 17 20 17 L4 17 C3 17 2 16 2 15 L2 5 C2 4 3 3 4 3 Z M12 17 L12 21 M8 21 L16 21 M8 3 L8 17'},
  next={2,'M9 5 L16 12 L9 19'},
  down={2,'M5 9 L12 16 L19 9'},
  gear={1.7,'M9.5 4 L10.4 1.8 L13.6 1.8 L14.5 4 L17 5.3 L19.5 5 L21.5 8.3 L20 10.5 L20 13.5 L21.5 15.7 L19.5 19 L17 18.7 L14.5 20 L13.6 22.2 L10.4 22.2 L9.5 20 L7 18.7 L4.5 19 L2.5 15.7 L4 13.5 L4 10.5 L2.5 8.3 L4.5 5 L7 5.3 Z M15.5 12 C15.5 16.7 8.5 16.7 8.5 12 C8.5 7.3 15.5 7.3 15.5 12 Z'},
}
for _,shape in pairs(shapes)do
  local commands={}
  for token in shape[2]:gsub('([MLCZ])',' %1 '):gmatch('%S+')do
    local n=tonumber(token)
    if n then
      local op=commands[#commands]
      op[#op+1]=n
    else commands[#commands+1]={token}end
  end
  shape[2]=commands
end

return function(r,dl,id,x,y,size,color)
  local shape=assert(shapes[id],id)
  local k=size/(id=='brand' and 100 or 24)
  local width=math.max(1,k*shape[1])
  local startX,startY,endX,endY
  local function flush(closed)
    if not startX then return end
    if id=='brand' then r.ImGui_DrawList_PathFillConcave(dl,color)
    else r.ImGui_DrawList_PathStroke(dl,color,closed and r.ImGui_DrawFlags_Closed() or 0,width)end
    if not closed then
      r.ImGui_DrawList_AddCircleFilled(dl,startX,startY,width*.5,color,8)
      r.ImGui_DrawList_AddCircleFilled(dl,endX,endY,width*.5,color,8)
    end
    startX=nil
  end
  for _,op in ipairs(shape[2])do
    local code=op[1]
    if code=='Z' then flush(true)
    else
      if code=='M' then flush(false)end
      endX,endY=x+op[#op-1]*k,y+op[#op]*k
      if code=='M' then startX,startY=endX,endY end
      if code=='C' then
        r.ImGui_DrawList_PathBezierCubicCurveTo(dl,x+k*op[2],y+k*op[3],x+k*op[4],y+k*op[5],endX,endY,8)
      else r.ImGui_DrawList_PathLineTo(dl,endX,endY)end
    end
  end
  flush(false)
end
