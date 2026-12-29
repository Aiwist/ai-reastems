# Shared audio.cpp storage protocol v1. Callers hold the store mutex while mutating.
function Get-AudioCppConsumerId([string]$ComponentRoot) {
    $hash = [Security.Cryptography.SHA256]::Create()
    try {
        $key = [IO.Path]::GetFullPath($ComponentRoot).TrimEnd('\').ToLowerInvariant()
        return 'app-' + ([BitConverter]::ToString($hash.ComputeHash([Text.Encoding]::UTF8.GetBytes($key)))).Replace('-','').ToLowerInvariant().Substring(0,24)
    } finally { $hash.Dispose() }
}

function Get-AudioCppSharedRoot([string]$ComponentRoot, [switch]$DefaultIfMissing) {
    $pointer = Join-Path $ComponentRoot 'audio_cpp_root.txt'
    if (Test-Path -LiteralPath $pointer -PathType Leaf) {
        $value = [IO.File]::ReadAllText($pointer).Trim().Trim([char]0xFEFF).Trim()
        if (-not $value) { throw "Empty audio.cpp pointer: $pointer" }
        return [IO.Path]::GetFullPath($value).TrimEnd('\')
    }
    if ($DefaultIfMissing) {
        $discovery = Join-Path $env:LOCALAPPDATA 'Aiwist\audio_cpp_root.txt'
        if (Test-Path -LiteralPath $discovery -PathType Leaf) {
            $value = [IO.File]::ReadAllText($discovery).Trim().Trim([char]0xFEFF).Trim()
            if ($value) { return [IO.Path]::GetFullPath($value).TrimEnd('\') }
        }
        return (Join-Path $env:LOCALAPPDATA 'Audio.cpp')
    }
    return $null
}

function Write-AudioCppAtomic([string]$Path, [string]$Text) {
    [void][IO.Directory]::CreateDirectory((Split-Path -Parent $Path))
    $temp = "$Path.tmp-$PID"
    [IO.File]::WriteAllText($temp, $Text, [Text.UTF8Encoding]::new($false))
    Move-Item -LiteralPath $temp -Destination $Path -Force
}

function Enter-AudioCppStore([string]$Root) {
    $hash = [Security.Cryptography.SHA256]::Create()
    try {
        $key = [IO.Path]::GetFullPath($Root).TrimEnd('\').ToLowerInvariant()
        $name = ([BitConverter]::ToString($hash.ComputeHash([Text.Encoding]::UTF8.GetBytes($key)))).Replace('-','')
    } finally { $hash.Dispose() }
    $lock = [Threading.Mutex]::new($false, "Local\AiwistAudioCpp-$name")
    $owned = $false
    try { $owned = $lock.WaitOne(0) } catch [Threading.AbandonedMutexException] { $owned = $true }
    if (-not $owned) { $lock.Dispose(); throw 'Another audio.cpp installation/update is running.' }
    return $lock
}

function Read-AudioCppConsumers([string]$Root) {
    $path = Join-Path $Root 'consumers.json'
    if (-not (Test-Path -LiteralPath $path)) { return @() }
    $data = [IO.File]::ReadAllText($path) | ConvertFrom-Json
    if ($data.schema -ne 1 -or $null -eq $data.consumers) { throw "Invalid audio.cpp registry: $path" }
    foreach ($consumer in @($data.consumers)) {
        if (-not $consumer.id -or -not $consumer.active) { throw "Invalid audio.cpp consumer in: $path" }
        foreach ($name in @($consumer.active, $consumer.previous, $consumer.loaded)) {
            if ($name -and ($name -notmatch '^audio\.cpp-[A-Za-z0-9._-]+$' -or $name.Contains('..'))) {
                throw "Invalid pinned audio.cpp directory in: $path"
            }
        }
    }
    return @($data.consumers)
}

function Get-AudioCppStableReleases([object[]]$Releases, [version]$MinimumVersion = '0.8.0') {
    # Compare numeric versions, then publication time within the same version.
    # Keep the full tag for hotfix asset names; System.Version cannot parse it.
    $candidates = foreach ($release in $Releases) {
        $tag = [string]$release.tag_name
        if ($release.draft -or $release.prerelease -or $tag.Contains('..') -or
            $tag -match 'preview' -or [string]$release.name -match 'preview' -or
            $tag -cnotmatch '^v?(\d+\.\d+\.\d+)(?:-[A-Za-z0-9][A-Za-z0-9._-]*)?\z') { continue }
        $numeric = $null
        if (-not [version]::TryParse($Matches[1], [ref]$numeric)) { continue }
        if ($numeric -lt $MinimumVersion) { continue }
        $published = [DateTimeOffset]::MinValue
        [void][DateTimeOffset]::TryParse([string]$release.published_at, [ref]$published)
        [pscustomobject]@{ Release=$release; Numeric=$numeric; Published=$published; Id=[long]$release.id }
    }
    $candidates | Sort-Object @{Expression='Numeric'; Descending=$true},
        @{Expression='Published'; Descending=$true}, @{Expression='Id'; Descending=$true} |
        ForEach-Object { $_.Release }
}

function Get-AudioCppProtectedVersions([string]$Root) {
    foreach ($consumer in @(Read-AudioCppConsumers $Root)) {
        foreach ($name in @($consumer.active, $consumer.previous, $consumer.loaded)) {
            if ($name) { [string]$name }
        }
    }
    $default = Join-Path $Root 'current.json'
    if (Test-Path -LiteralPath $default) {
        $value = [IO.File]::ReadAllText($default) | ConvertFrom-Json
        if (-not $value.directory) { throw "Invalid audio.cpp default: $default" }
        [string]$value.directory
    }
}

function Set-AudioCppConsumer([string]$Root, [string]$ComponentRoot, [string]$Directory,
    [string]$Previous, [string]$Loaded, [string]$Name = 'Ai YuE2') {
    if ($Directory -notmatch '^audio\.cpp-[A-Za-z0-9._-]+$' -or $Directory.Contains('..')) { throw 'Unsafe audio.cpp version name.' }
    $id = Get-AudioCppConsumerId $ComponentRoot
    $consumers = @(Read-AudioCppConsumers $Root)
    $old = @($consumers | Where-Object { $_.id -eq $id }) | Select-Object -First 1
    if (-not $Previous -and $old) { $Previous = [string]$old.previous }
    if (-not $Loaded -and $old) { $Loaded = [string]$old.loaded }
    $entry = [ordered]@{ id=$id; name=$Name; component_root=$ComponentRoot;
        active=$Directory; previous=$Previous; loaded=$Loaded; updated_at=[DateTime]::UtcNow.ToString('o') }
    $remaining = @($consumers | Where-Object { $_.id -ne $id })
    $registry = @{ schema=1; consumers=@($remaining) + @($entry) } | ConvertTo-Json -Depth 6
    Write-AudioCppAtomic (Join-Path $Root 'consumers.json') $registry
    # Registry first: both versions remain protected if a subsequent write fails.
    Write-AudioCppAtomic (Join-Path $ComponentRoot 'runtime\current.txt') $Directory
    if ($Previous) { Write-AudioCppAtomic (Join-Path $ComponentRoot 'runtime\previous.txt') $Previous }
    Write-AudioCppAtomic (Join-Path $ComponentRoot 'audio_cpp_root.txt') $Root
    $default = Join-Path $Root 'current.json'
    if (-not (Test-Path -LiteralPath $default)) {
        Write-AudioCppAtomic $default (@{schema=1; directory=$Directory} | ConvertTo-Json)
    }
}

function Remove-AudioCppConsumer([string]$Root, [string]$ComponentRoot) {
    $id = Get-AudioCppConsumerId $ComponentRoot
    $remaining = @(Read-AudioCppConsumers $Root | Where-Object { $_.id -ne $id })
    Write-AudioCppAtomic (Join-Path $Root 'consumers.json') (@{schema=1; consumers=$remaining} | ConvertTo-Json -Depth 6)
}

function Assert-AudioCppSeparateRoot([string]$Root, [string]$ComponentRoot, [string]$ReaperRoot, [switch]$AllowUnicodeRoot) {
    $full = [IO.Path]::GetFullPath($Root).TrimEnd('\')
    if ($full -eq [IO.Path]::GetPathRoot($full).TrimEnd('\')) { throw 'Choose a dedicated audio.cpp folder, not a drive root.' }
    if (-not $AllowUnicodeRoot -and $full -match '[\u0400-\u052F]') { throw 'Выберите папку audio.cpp без кириллицы.' }
    foreach ($other in @($ComponentRoot, $ReaperRoot)) {
        if (-not $other) { continue }
        $otherFull = [IO.Path]::GetFullPath($other).TrimEnd('\')
        if ($full.Equals($otherFull, [StringComparison]::OrdinalIgnoreCase) -or
            $full.StartsWith($otherFull+'\', [StringComparison]::OrdinalIgnoreCase) -or
            $otherFull.StartsWith($full+'\', [StringComparison]::OrdinalIgnoreCase)) {
            throw 'audio.cpp must be separate from the model folder and REAPER resource folder.'
        }
    }
    $ancestor = $full
    while ($ancestor) {
        if ((Test-Path -LiteralPath $ancestor) -and
            ((Get-Item -LiteralPath $ancestor -Force).Attributes -band [IO.FileAttributes]::ReparsePoint)) {
            throw "Linked audio.cpp folders are not supported: $ancestor"
        }
        $ancestor = Split-Path -Parent $ancestor
    }
}
