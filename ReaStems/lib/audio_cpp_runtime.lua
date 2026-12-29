local M = {}
M.variants = {auto = true, ['cuda13.3'] = true, ['cuda12.4'] = true, vulkan = true, cpu = true}

local function read(path)
  local file = io.open(path, 'rb')
  if not file then return end
  local value = file:read(4096)
  file:close()
  value = value and value:gsub('^\239\187\191', ''):match('^%s*(.-)%s*$')
  if value and value ~= '' and not value:find('[%z\1-\31]') then return value end
end

local function parse(name)
  if type(name) ~= 'string' or not name:match('^audio%.cpp%-[A-Za-z0-9._-]+$')
      or name:find('..', 1, true) or name:lower():find('preview', 1, true) then return end
  local version, variant = name:match('^audio%.cpp%-(.+)%-([%w.]+)$')
  if not M.variants[variant] or variant == 'auto' then return end
  local major, minor, patch, suffix = (version or ''):match('^(%d+)%.(%d+)%.(%d+)(.*)$')
  if not suffix or (suffix ~= '' and not suffix:match('^%-[%w][%w._-]*$')) then return end
  major, minor, patch = tonumber(major), tonumber(minor), tonumber(patch)
  if not patch or (major == 0 and (minor < 9 or (minor == 9 and patch < 9))) then return end
  return version, variant
end

function M.installed(r, shared)
  local versions, folder = {}, shared .. '/versions'
  r.EnumerateSubdirectories(folder, -1)
  local index = 0
  while true do
    local name = r.EnumerateSubdirectories(folder, index)
    if not name then break end
    local version, variant = parse(name)
    if version and r.file_exists(folder .. '/' .. name .. '/audiocpp_cli.exe') then
      versions[#versions + 1] = {directory = name, version = version, variant = variant}
    end
    index = index + 1
  end
  table.sort(versions, function(a, b)
    local ax, ay, az = a.version:match('^(%d+)%.(%d+)%.(%d+)')
    local bx, by, bz = b.version:match('^(%d+)%.(%d+)%.(%d+)')
    if ax ~= bx then return tonumber(ax) > tonumber(bx) end
    if ay ~= by then return tonumber(ay) > tonumber(by) end
    if az ~= bz then return tonumber(az) > tonumber(bz) end
    return a.directory > b.directory
  end)
  return versions
end

function M.backend(directory)
  local mode = read(directory .. '/runtime/backend.txt')
  if mode == 'auto' or mode == 'cpu' or mode == 'cuda' or mode == 'vulkan' then return mode end
end

function M.store(directory, local_data)
  return (read(directory .. '/audio_cpp_root.txt') or read(local_data .. '/Aiwist/audio_cpp_root.txt')
    or local_data .. '/Audio.cpp'):gsub('[\\/]+$', '')
end

function M.get(r, directory, local_data)
  local name = read(directory .. '/runtime/current.txt')
  local version, variant = parse(name)
  local shared = M.store(directory, local_data)
  if not version then return {shared = shared}, false end
  local root = shared .. '/versions/' .. name
  local previous = read(directory .. '/runtime/previous.txt')
  return {
    shared = shared, root = root, version = version, variant = variant, directory = name,
    previous = previous ~= name and parse(previous) and
      r.file_exists(shared .. '/versions/' .. previous .. '/audiocpp_cli.exe'),
  }, r.file_exists(root .. '/audiocpp_cli.exe')
end

return M
