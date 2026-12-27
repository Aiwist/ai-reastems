. (Join-Path $PSScriptRoot 'audio_cpp_shared.ps1')
. (Join-Path $PSScriptRoot 'runtime_release.ps1')
. (Join-Path $PSScriptRoot 'gpu_probe.ps1')
. (Join-Path $PSScriptRoot 'file_safety.ps1')

$script:ReaStemsMinimumAudioCpp = [version]'0.9.9'

function Read-ReaStemsRuntimeName([string]$App, [string]$Pointer = 'current') {
    $path = Join-Path $App ("runtime\$Pointer.txt")
    Assert-AitOrdinaryPath $path
    if ([IO.File]::Exists($path)) { return [IO.File]::ReadAllText($path).Trim() }
}

function Get-ReaStemsRuntime([string]$Shared, [string]$Name) {
    if ($Name.Contains('..') -or $Name -cnotmatch '^audio\.cpp-(\d+\.\d+\.\d+(?:-[A-Za-z0-9][A-Za-z0-9._-]*)?)-(cuda13\.3|cuda12\.4|vulkan|cpu)\z') {
        return
    }
    $tag = $Matches[1]
    $variant = $Matches[2]
    $version = $null
    if (-not [version]::TryParse(($tag -split '-', 2)[0], [ref]$version) -or $version -lt $script:ReaStemsMinimumAudioCpp) { return }
    $path = Join-Path (Join-Path $Shared 'versions') $Name
    $cli = Join-Path $path 'audiocpp_cli.exe'
    Assert-AitOrdinaryPath $cli
    if (-not [IO.File]::Exists($cli)) { return }
    $backend = if ($variant -like 'cuda*') { 'cuda' } else { $variant }
    return [pscustomobject]@{name=$Name; tag=$tag; version=$version; variant=$variant; backend=$backend; root=$path; cli=$cli}
}

function Get-ReaStemsSharedRoot([string]$App, [string]$State) {
    $shared = Get-AudioCppSharedRoot $App -DefaultIfMissing
    # Windows 0.9.9+ supports this CLI and its companion DLLs under a Unicode path.
    Assert-AudioCppSeparateRoot $shared $App '' -AllowUnicodeRoot
    Assert-AudioCppSeparateRoot $shared $State '' -AllowUnicodeRoot
    return $shared
}

function Enter-ReaStemsRuntimeJob([string]$App) {
    $id = Get-AudioCppConsumerId $App
    $lock = [Threading.Mutex]::new($false, "Local\AiReaStemsRuntime-$id")
    try {
        try { $owned = $lock.WaitOne(0) } catch [Threading.AbandonedMutexException] { $owned = $true }
        if (-not $owned) { throw 'Движок уже используется в другом окне Ai ReaStems.' }
        return $lock
    } catch { $lock.Dispose(); throw }
}

function Test-ReaStemsRuntime($Runtime, $Catalog) {
    if (-not $Runtime) { return $false }
    $pulse = { Assert-AitNotCancelled }
    $version = Invoke-YueCliProbe $Runtime.cli '--version' $pulse
    if ($version.code -ne 0 -or $version.output -notmatch '(?im)^audio\.cpp\s+(\d+\.\d+\.\d+)') { return $false }
    if ([version]$Matches[1] -ne $Runtime.version) { return $false }
    $devices = Invoke-YueCliProbe $Runtime.cli '--list-devices' $pulse
    if ($devices.code -ne 0 -or $devices.text -notmatch ('(?im)^'+$Runtime.backend+':\d+\s')) { return $false }
    $loaders = Invoke-YueCliProbe $Runtime.cli '--list-loaders --json' $pulse
    if ($loaders.code -ne 0) { return $false }
    $available = ($loaders.output | ConvertFrom-Json).loaders.PSObject.Properties.Name
    foreach ($family in ($Catalog.models.PSObject.Properties.Value.family | Sort-Object -Unique)) {
        if ($family -cnotin $available) { return $false }
    }
    return $true
}

function Find-ReaStemsSharedRuntime([string]$Shared, [string[]]$Variants, $Catalog) {
    $root = Join-Path $Shared 'versions'
    Assert-AitOrdinaryPath $root
    if (-not [IO.Directory]::Exists($root)) { return }
    $candidates = foreach ($folder in Get-ChildItem -LiteralPath $root -Directory) {
        $runtime = Get-ReaStemsRuntime $Shared $folder.Name
        if ($runtime -and $runtime.variant -in $Variants) { $runtime }
    }
    $ordered = $candidates | Sort-Object @{Expression='version';Descending=$true},
        @{Expression={ [array]::IndexOf($Variants,$_.variant) }}
    foreach ($runtime in $ordered) {
        Assert-AitNotCancelled
        try {
            if (Test-ReaStemsRuntime $runtime $Catalog) { return $runtime }
        } catch {
            Assert-AitNotCancelled
            Write-Verbose ("Skipping audio.cpp {0}: {1}" -f $runtime.name,$_.Exception.Message)
        }
    }
}

function Set-ReaStemsRuntime([string]$Shared, [string]$App, $Runtime, $Current) {
    Assert-AitNotCancelled
    $previous = if ($Current -and $Current.name -ne $Runtime.name) { $Current.name }
    elseif ($Current) {
        $prior = Get-ReaStemsRuntime $Shared (Read-ReaStemsRuntimeName $App 'previous')
        if ($prior -and $prior.name -ne $Current.name) { $prior.name }
    }
    Set-AudioCppConsumer $Shared $App $Runtime.name $previous $Runtime.name 'Ai ReaStems'
}

function Get-ReaStemsRelease([string]$RequestedVariant, [string]$Tag, $Hardware) {
    $variant = Resolve-YueRuntimeVariant $Hardware $RequestedVariant
    $selection = Get-YueRuntimeSelection $variant -Tag $Tag -AutoFallback:($RequestedVariant -eq 'auto')
    if ([version](($selection.Package.version -split '-', 2)[0]) -lt $script:ReaStemsMinimumAudioCpp) {
        throw 'Для Ai ReaStems нужен audio.cpp 0.9.9 или новее.'
    }
    return $selection.Package
}

function Receive-ReaStemsRuntimeArchive($Asset, [string]$Archive, [long]$Done, [long]$Total, [datetime]$Deadline) {
    Assert-AitOrdinaryPath $Archive
    if (Test-ReaStemsFile $Archive $Asset) { return }
    $partial = $Archive+'.part'
    Assert-AitOrdinaryPath $partial
    $progress = @{at=[datetime]::MinValue}
    $pulse = {
        try { Assert-AitNotCancelled } catch { throw 'AIWIST_JOB_CANCELLED' }
        $now = [datetime]::UtcNow
        if ($now -gt $Deadline) { throw 'AY2_DOWNLOAD: Превышено время загрузки audio.cpp.' }
        if ($now -lt $progress.at.AddMilliseconds(500)) { return }
        $progress.at = $now
        $bytes = if ([IO.File]::Exists($partial)) { (Get-Item -LiteralPath $partial).Length } else { 0 }
        Write-AitEvent 'downloading' ('audio.cpp · '+$Asset.name) ($Done+$bytes) $Total
    }
    try { Receive-AiYuE2HttpsFile $Asset.url $partial $Asset.bytes $pulse }
    catch { Assert-AitNotCancelled; throw }
    if (-not (Test-ReaStemsFile $partial $Asset)) {
        Move-Item -LiteralPath $partial -Destination ($partial+'.corrupt-'+[guid]::NewGuid().ToString('N'))
        throw ('Контрольная сумма audio.cpp не совпала: '+$Asset.name)
    }
    Move-Item -LiteralPath $partial -Destination $Archive -Force
}

function Install-ReaStemsRuntime([string]$Shared, $Package, $Catalog) {
    $versions = Join-Path $Shared 'versions'
    $downloads = Join-Path $Shared 'downloads'
    $target = Join-Path $versions $Package.directory
    Assert-AitOrdinaryPath $target
    Assert-AitOrdinaryPath $downloads
    $existing = Get-ReaStemsRuntime $Shared $Package.directory
    if (Test-ReaStemsRuntime $existing $Catalog) { return $existing }
    if ((Test-Path -LiteralPath $target) -and $Package.directory -in @(Get-AudioCppProtectedVersions $Shared)) {
        throw 'Эта сборка закреплена за одним из скриптов. Выберите другую версию audio.cpp.'
    }
    [void][IO.Directory]::CreateDirectory($downloads)
    [void][IO.Directory]::CreateDirectory($versions)
    $deadline = [datetime]::UtcNow.AddMinutes(30)
    $done = 0L
    $total = ($Package.assets | Measure-Object bytes -Sum).Sum
    foreach ($asset in $Package.assets) {
        $archive = Join-Path $downloads $asset.name
        Receive-ReaStemsRuntimeArchive $asset $archive $done $total $deadline
        $done += $asset.bytes
    }
    $staging = Join-Path $versions ('.staging-reastems-'+[guid]::NewGuid().ToString('N'))
    [void][IO.Directory]::CreateDirectory($staging)
    $backend = if ($Package.id -like 'cuda*') { 'cuda' } else { $Package.id }
    $unpacked = [pscustomobject]@{
        cli=(Join-Path $staging 'audiocpp_cli.exe')
        version=[version](($Package.version -split '-', 2)[0])
        backend=$backend
    }
    try {
        Write-AitEvent 'unpacking' 'Распаковка и проверка audio.cpp…'
        foreach ($asset in $Package.assets) {
            Assert-AitNotCancelled
            Expand-Archive -LiteralPath (Join-Path $downloads $asset.name) -DestinationPath $staging -Force
        }
        if (-not [IO.File]::Exists($unpacked.cli) -or -not (Test-ReaStemsRuntime $unpacked $Catalog)) {
            throw 'Выпуск audio.cpp не прошёл проверку устройства или моделей разделения.'
        }
        Assert-AitNotCancelled
        Write-AudioCppAtomic (Join-Path $staging 'runtime_variant.txt') $Package.id
        if (Test-Path -LiteralPath $target) {
            Move-Item -LiteralPath $target -Destination ($target+'.broken-'+[guid]::NewGuid().ToString('N'))
        }
        Move-Item -LiteralPath $staging -Destination $target
    } finally {
        if ([IO.Directory]::Exists($staging)) {
            $resolved = (Resolve-Path -LiteralPath $staging).ProviderPath
            if ([IO.Path]::GetDirectoryName($resolved) -ieq $versions -and
                [IO.Path]::GetFileName($resolved) -match '^\.staging-reastems-[0-9a-f]{32}$') {
                Remove-Item -LiteralPath $resolved -Recurse -Force -ErrorAction SilentlyContinue
            }
        }
    }
    return Get-ReaStemsRuntime $Shared $Package.directory
}

function Invoke-ReaStemsEngine($Config, [string]$App, [string]$State, $Catalog) {
    $operation = [string]$Config.operation
    $requested = [string]$Config.variant
    if ($operation -cnotin @('attach','check','install','use','rollback') -or $requested -cnotin @('auto','cuda13.3','cuda12.4','vulkan','cpu')) {
        throw 'Неверная команда обновления audio.cpp.'
    }
    $shared = Get-ReaStemsSharedRoot $App $State
    $store = Enter-AudioCppStore $shared
    try {
        $current = Get-ReaStemsRuntime $shared (Read-ReaStemsRuntimeName $App)
        if ($operation -eq 'attach' -and $current) {
            if (-not (Test-ReaStemsRuntime $current $Catalog)) { throw 'Закреплённая сборка недоступна. Выберите другую сборку audio.cpp в настройках.' }
            Set-ReaStemsRuntime $shared $App $current $current
            return @{ok=$true;message="Подключена общая сборка audio.cpp $($current.tag) ($($current.variant))."}
        }
        if ($operation -in @('use','rollback')) {
            $name = if ($operation -eq 'rollback') { Read-ReaStemsRuntimeName $App 'previous' } else { [string]$Config.directory }
            $selected = Get-ReaStemsRuntime $shared $name
            if (-not (Test-ReaStemsRuntime $selected $Catalog)) { throw 'Выбранная сборка audio.cpp недоступна или несовместима с разделением.' }
            Set-ReaStemsRuntime $shared $App $selected $current
            return @{ok=$true;message="Подключена общая сборка audio.cpp $($selected.tag) ($($selected.variant))."}
        }
        if ($operation -eq 'attach' -and (-not [IO.Directory]::Exists((Join-Path $shared 'versions')))) {
            return @{ok=$true;message='Установите audio.cpp в настройках.'}
        }
        $hardware = Get-YueHardwareInfo
        $variant = Resolve-YueRuntimeVariant $hardware $requested
        $variants = if ($requested -eq 'auto') { @($variant, 'vulkan', 'cpu') | Select-Object -Unique } else { @($variant) }
        if ($operation -eq 'attach' -or ($operation -eq 'install' -and -not $Config.runtime_version)) {
            Write-AitEvent 'checking' 'Поиск совместимой сборки в общем хранилище audio.cpp…'
            $localRuntime = Find-ReaStemsSharedRuntime $shared @($variants) $Catalog
            if ($localRuntime) {
                Set-ReaStemsRuntime $shared $App $localRuntime $current
                return @{ok=$true;message="Подключена общая сборка audio.cpp $($localRuntime.tag) ($($localRuntime.variant))."}
            }
            if ($operation -eq 'attach') { return @{ok=$true;message='Установите audio.cpp в настройках.'} }
        }
        Write-AitEvent 'checking' 'Проверка официальных выпусков audio.cpp…'
        Assert-AitNotCancelled
        $package = Get-ReaStemsRelease $requested ([string]$Config.runtime_version) $hardware
        Assert-AitNotCancelled
        if ($current -and ($current.name -eq $package.directory -or
            (-not $Config.runtime_version -and $current.variant -eq $package.id -and
                $current.version -gt [version](($package.version -split '-', 2)[0])))) {
            return @{ok=$true;message="Установлена актуальная сборка audio.cpp $($current.tag) ($($current.variant))."}
        }
        if ($operation -eq 'check') {
            return @{ok=$true;latest=@{version=$package.version;variant=$package.id};message="Доступна audio.cpp $($package.version) ($($package.id))."}
        }
        $installed = Install-ReaStemsRuntime $shared $package $Catalog
        Set-ReaStemsRuntime $shared $App $installed $current
        return @{ok=$true;message="Подключена общая сборка audio.cpp $($installed.tag) ($($installed.variant))."}
    } finally {
        $store.ReleaseMutex()
        $store.Dispose()
    }
}
