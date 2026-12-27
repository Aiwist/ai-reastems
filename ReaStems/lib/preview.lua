-- Project peaks are read from active takes. Audition uses only our SWS preview.
local P = {}
P.__index = P
function P.new(r, audio)
  return setmetatable({r=r, audio=audio, can_play=not not (r.CF_CreatePreview and
    r.CF_Preview_Play and r.CF_Preview_Stop and r.CF_Preview_SetValue and r.CF_Preview_GetValue)}, P)
end

function P:source(binding)
  if not binding then return end
  local s, r = binding.source, self.r
  if self.key == s.fingerprint and self.project == binding.project_ptr then return self.source_peaks end
  if binding.project_ptr ~= r.EnumProjects(-1,'') then return end
  local peaks, bins = {}, 224
  for i=1,bins do peaks[i]=0 end
  local rate = bins / s.duration
  for _, item in ipairs(binding.items) do
    if not r.ValidatePtr2(binding.project_ptr,item,'MediaItem*') then return end
    local take = r.GetActiveTake(item)
    local pcm = take and r.GetMediaItemTake_Source(take)
    local channels = pcm and math.min(2,r.GetMediaSourceNumChannels(pcm)) or 0
    if channels > 0 then
      local pos = r.GetMediaItemInfo_Value(item,'D_POSITION')
      local count = math.min(bins, math.max(1,math.floor(r.GetMediaItemInfo_Value(item,'D_LENGTH')*rate+.5)))
      local offset = math.floor((pos-s.position)*rate+.5)
      local data = r.new_array(2*channels*count)
      local got = r.GetMediaItemTake_Peaks(take,rate,pos,channels,count,0,data) & 0xfffff
      for i=1,math.min(got,count,bins-offset) do
        for ch=1,channels do
          local j = (i-1)*channels+ch
          peaks[offset+i]=math.min(1,math.max(peaks[offset+i] or 0,math.abs(data[j]),math.abs(data[j+count*channels])))
        end
      end
    end
  end
  self.key, self.project, self.source_peaks = s.fingerprint, binding.project_ptr, peaks
  return peaks
end

-- Sample a short section of each column, skipping the exporter's padding.
-- Keep at most one handle open per frame, even when review is dismissed.
function P:scan(review)
  local r,deadline = self.r,self.r.time_precise()+.003
  for _,stem in ipairs(review.stems) do
    if not stem.complete then
      local spec = stem.spec
      local count = math.floor(review.seconds*spec.rate+.5)
      local f = io.open(stem.wav,'rb')
      if not f then stem.complete=true;return end
      local ok = pcall(function()
        local bins = 128
        local size = math.max(1,math.min(1024,count//bins))
        local fmt = spec.bits == 32 and '<f' or '<i2'
        local scale = spec.bits == 32 and 1 or 1/32768
        for i=#stem.peaks+1,bins do
          local start = math.min(count-size,math.floor((i-.5)*count/bins-size*.5))
          assert(f:seek('set',spec.offset+(spec.rate+start)*spec.alignment))
          local raw=assert(f:read(size*spec.alignment))
          local peak=0
          for j=1,#raw,spec.bits//8 do
            local sample=string.unpack(fmt,raw,j)
            peak=math.max(peak,math.abs(sample)*scale)
          end
          stem.peaks[i]=math.min(1,peak)
          if i==bins then stem.complete=true end
          if r.time_precise()>=deadline then return end
        end
      end)
      f:close()
      if not ok then stem.complete=true end
      if r.time_precise()>=deadline then return end
    end
  end
end

function P:stop()
  if self.player then pcall(self.r.CF_Preview_Stop,self.player) end
  self.player,self.playing,self.position=nil,nil,nil
end

function P:toggle(stem,seconds,fraction)
  local r=self.r
  if self.playing==stem and not fraction then self:stop();return end
  self:stop()
  if not self.can_play or (r.GetPlayState() & 5)~=0 then return end
  local pcm=assert(r.PCM_Source_CreateFromFile(stem.wav),'Не удалось открыть WAV для прослушивания.')
  local ok,player=pcall(r.CF_CreatePreview,pcm)
  r.PCM_Source_Destroy(pcm)
  assert(ok and player,'SWS: не удалось открыть стем.')
  self.player,self.playing=player,stem
  local at=math.max(0,math.min(.999,fraction or 0))*seconds
  if not r.CF_Preview_SetValue(player,'D_POSITION',1+at) or not r.CF_Preview_Play(player) then
    self:stop()
    error('SWS: не удалось начать прослушивание.')
  end
  self.position=at/seconds
end

function P:tick(review)
  if self.player then
    local called,valid,pos=pcall(self.r.CF_Preview_GetValue,self.player,'D_POSITION')
    if not review or not called or not valid or not pos or pos>=1+review.seconds or (self.r.GetPlayState() & 5)~=0 then
      self:stop()
    else self.position=math.max(0,(pos-1)/review.seconds) end
  end
  if review then self:scan(review) end
end
return P
