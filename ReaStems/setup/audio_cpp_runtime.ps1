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
    if ($Name -match 'preview' -or $Name.Contains('..') -or $Name -cnotmatch '^audio\.cpp-(\d+\.\d+\.\d+(?:-[A-Za-z0-9][A-Za-z0-9._-]*)?)-(cuda13\.3|cuda12\.4|vulkan|cpu)\z') {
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
    $folder = Split-Path -Parent $Runtime.cli
    $patterns = @('ggml.dll','ggml-base.dll','ggml-cpu*.dll')
    if ($Runtime.backend -eq 'cuda') {
        $patterns += 'ggml-cuda.dll','cudart64_*.dll','cublas64_*.dll','cublasLt64_*.dll','cufft64_*.dll'
    } elseif ($Runtime.backend -eq 'vulkan') { $patterns += 'ggml-vulkan.dll' }
    foreach ($pattern in $patterns) {
        if (-not (Get-ChildItem -LiteralPath $folder -Filter $pattern -File)) { return $false }
    }
    $help = Invoke-YueCliProbe $Runtime.cli '--help' $pulse
    if ($help.code -ne 0) { return $false }
    foreach ($option in @('--task','--family','--backend','--device ','--out-dir','--out-format','--audio')) {
        if (-not $help.text.Contains($option)) { return $false }
    }
    $version = Invoke-YueCliProbe $Runtime.cli '--version' $pulse
    if ($version.code -ne 0 -or $version.output -notmatch '(?im)^audio\.cpp\s+(\d+\.\d+\.\d+)') { return $false }
    if ([version]$Matches[1] -ne $Runtime.version) { return $false }
    $devices = Invoke-YueCliProbe $Runtime.cli '--list-devices --json' $pulse
    if ($devices.code -ne 0) { return $false }
    $allDevices = @(($devices.output | ConvertFrom-Json).devices)
    if ('cpu' -notin $allDevices.backend) { return $false }
    $items = @($allDevices | Where-Object backend -eq $Runtime.backend)
    if (-not $items.Count) { return $false }
    $Runtime | Add-Member NoteProperty devices @($items | ForEach-Object {
        @{index=[int]$_.index; name=$_.description.Trim(); pci=[string]$_.pci_bus_id; bytes=[long]$_.memory.total_bytes}
    }) -Force
    $loaders = Invoke-YueCliProbe $Runtime.cli '--list-loaders --json' $pulse
    if ($loaders.code -ne 0) { return $false }
    $available = ($loaders.output | ConvertFrom-Json).loaders.PSObject.Properties.Name
    foreach ($family in ($Catalog.models.PSObject.Properties.Value | Where-Object { $_.engine -ne 'stems.cpp' } | ForEach-Object { $_.family } | Sort-Object -Unique)) {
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
    $default = (Read-AitJson (Join-Path $Shared 'current.json')).directory
    $ordered = $candidates | Sort-Object @{Expression={ $_.name -eq $default }; Descending=$true},
        @{Expression={ [array]::IndexOf($Variants,$_.variant) }}, @{Expression='version';Descending=$true}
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
    $progress = @{at=[datetime]::MinValue;total=$Total;offset=$Done}
    $pulse = {
        try { Assert-AitNotCancelled } catch { throw 'AIWIST_JOB_CANCELLED' }
        $now = [datetime]::UtcNow
        if ($now -gt $Deadline) { throw 'AY2_DOWNLOAD: Превышено время загрузки audio.cpp.' }
        if ($now -lt $progress.at.AddMilliseconds(500)) { return }
        $progress.at = $now
        $bytes = if ([IO.File]::Exists($partial)) { (Get-Item -LiteralPath $partial).Length } else { 0 }
        Write-AitEvent 'downloading' ('audio.cpp · '+$Asset.name) ($progress.offset+$bytes) $progress.total
    }
    try { Receive-AiYuE2HttpsFile $Asset.url $partial $Asset.bytes $pulse }
    catch {
        Assert-AitNotCancelled
        if (-not $Asset.apiUrl -or -not (Test-ReaStemsForbidden $_.Exception)) { throw }
        # The same GitHub asset, with the same expected length, hash and partial file.
        Write-AitEvent 'downloading' ('HTTP 403 · GitHub API · '+$Asset.name) $Done $Total
        Receive-AiYuE2HttpsFile $Asset.apiUrl $partial $Asset.bytes $pulse
    }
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
    $published = Get-ReaStemsRuntime $Shared $Package.directory
    if (-not (Test-ReaStemsRuntime $published $Catalog)) { throw 'Проверка установленного audio.cpp не пройдена.' }
    return $published
}

function Get-ReaStemsVariants($Hardware, [string]$Backend) {
    if ($Backend -in @('auto','cuda')) {
        foreach ($candidate in @('cuda13.3','cuda12.4')) {
            try { Resolve-YueRuntimeVariant $Hardware $candidate } catch { continue }
        }
        if ($Backend -eq 'auto') { 'vulkan'; 'cpu' }
    } else { Resolve-YueRuntimeVariant $Hardware $Backend }
}

function Get-ReaStemsReleases([string]$Variant) {
    $headers = @{'User-Agent'='Ai-ReaStems';Accept='application/vnd.github+json'}
    $response = Get-ReaStemsReleaseData 'https://api.github.com/repos/0xShug0/audio.cpp/releases?per_page=30' $headers
    foreach ($item in @(Get-AudioCppStableReleases $response.items $script:ReaStemsMinimumAudioCpp)) {
        Assert-AitNotCancelled
        try { $p = Get-YueReleasePackage $item $Variant } catch { continue }
        @{version=$p.version; variant=$p.id; fallback=$response.fallback; bytes=[long]($p.assets | Measure-Object bytes -Sum).Sum}
    }
}

function Invoke-ReaStemsCleanup($Shared,$App,$Config,$Catalog) {
    $versions = Join-Path $Shared 'versions'
    Assert-AitOrdinaryPath $versions
    if (-not [IO.File]::Exists((Join-Path $Shared 'consumers.json'))) { throw 'Не найден реестр установленных скриптов.' }
    $keep = @(Get-AudioCppProtectedVersions $Shared) + @((Read-ReaStemsRuntimeName $App),(Read-ReaStemsRuntimeName $App 'previous'))
    $fallback = $false
    $candidates = @(foreach ($dir in Get-ChildItem -LiteralPath $versions -Directory | Sort-Object LastWriteTimeUtc -Descending) {
        if ($dir.Name -in $keep -or ($dir.Attributes -band [IO.FileAttributes]::ReparsePoint)) { continue }
        $rt = Get-ReaStemsRuntime $Shared $dir.Name
        if (-not $rt -or -not [IO.File]::Exists((Join-Path $dir.FullName 'runtime_variant.txt'))) { continue }
        if (-not $fallback -and (Test-ReaStemsRuntime $rt $Catalog)) { $fallback=$true; continue }
        $files = @(Get-ChildItem -LiteralPath $dir.FullName -Recurse -Force)
        if ($files | Where-Object { $_.Attributes -band [IO.FileAttributes]::ReparsePoint }) { continue }
        @{directory=$dir.Name; bytes=[long](($files | Where-Object { -not $_.PSIsContainer } | Measure-Object Length -Sum).Sum)}
    })
    if ($Config.operation -eq 'cleanup-preview') {
        return @{ok=$true; cleanup=$candidates;message="Незакреплённых сборок для очистки — $($candidates.Count)."}
    }
    # Rebuild the protected inventory inside the same store lock; no incoming paths are used.
    $chosen = @($Config.confirmed)
    if (-not $chosen.Count -or $chosen.Count -ne $candidates.Count -or
        @($candidates | Where-Object { $_.directory -cnotin $chosen }).Count) {
        throw 'Список сборок изменился. Проверьте его заново.'
    }
    Add-Type -AssemblyName Microsoft.VisualBasic
    foreach ($entry in $candidates) {
        Assert-AitNotCancelled
        $resolved = (Resolve-Path -LiteralPath (Join-Path $versions $entry.directory)).ProviderPath
        if ([IO.Path]::GetDirectoryName($resolved) -ine $versions -or
            [IO.Path]::GetFileName($resolved) -cne $entry.directory) { throw 'Неверный путь сборки.' }
        [Microsoft.VisualBasic.FileIO.FileSystem]::DeleteDirectory($resolved,'OnlyErrorDialogs','SendToRecycleBin','ThrowException')
    }
    return @{ok=$true;message='Неиспользуемые сборки отправлены в корзину.'}
}

function Connect-ReaStemsBuild($Shared,$App,$Build,$Current,[string]$Backend) {
    if ($Backend -notin @('auto','cpu',$Build.backend)) { $Backend='auto' }
    $id = Get-AudioCppConsumerId $App
    $registered = @(Read-AudioCppConsumers $Shared | Where-Object { $_.id -eq $id -and $_.active -eq $Build.name })
    if ($Current.name -ne $Build.name -or -not $registered.Count) {
        Set-ReaStemsRuntime $Shared $App $Build $Current
    }
    if ((Read-ReaStemsRuntimeName $App 'backend') -ne $Backend) {
        Write-AudioCppAtomic (Join-Path $App 'runtime\backend.txt') $Backend
    }
    return @{ok=$true;directory=$Build.name;devices=@($Build.devices);backend=$Backend;
        message="audio.cpp $($Build.tag) · $($Build.variant) · $Backend"}
}

function Invoke-ReaStemsEngine($Config, [string]$App, [string]$State, $Catalog) {
    $operation = [string]$Config.operation
    $requested = [string]$Config.variant
    if ($operation -cnotin @('attach','backend','check','install','list','use','rollback','cleanup-preview','cleanup') -or
        $requested -cnotin @('auto','cuda','cuda13.3','cuda12.4','vulkan','cpu')) { throw 'Неверная команда audio.cpp.' }
    $shared = Get-ReaStemsSharedRoot $App $State
    $store = Enter-AudioCppStore $shared
    try {
        $current = Get-ReaStemsRuntime $shared (Read-ReaStemsRuntimeName $App)
        if ($operation -like 'cleanup*') { return Invoke-ReaStemsCleanup $shared $App $Config $Catalog }
        if ($operation -in @('use','rollback')) {
            $name = if ($operation -eq 'rollback') { Read-ReaStemsRuntimeName $App 'previous' } else { [string]$Config.directory }
            $selected = Get-ReaStemsRuntime $shared $name
            if (-not (Test-ReaStemsRuntime $selected $Catalog)) { throw 'Сборка не прошла проверку устройства, библиотек или моделей разделения.' }
            return Connect-ReaStemsBuild $shared $App $selected $current 'auto'
        }
        $backend = if ($requested -like 'cuda*') { 'cuda' } else { $requested }
        if ($operation -in @('attach','backend') -and $current -and
            ($backend -in @('auto','cpu',$current.backend)) -and (Test-ReaStemsRuntime $current $Catalog)) {
            return Connect-ReaStemsBuild $shared $App $current $current $backend
        }
        $hardware = Get-YueHardwareInfo
        $variants = @(Get-ReaStemsVariants $hardware $requested)
        if (-not $variants.Count) { throw 'CUDA недоступна. Проверьте видеокарту NVIDIA и версию драйвера.' }
        if ($operation -in @('attach','backend')) {
            Write-AitEvent 'checking' 'Проверка общих сборок audio.cpp…'
            $localRuntime = Find-ReaStemsSharedRuntime $shared $variants $Catalog
            if ($localRuntime) { return Connect-ReaStemsBuild $shared $App $localRuntime $current $backend }
            if ($operation -eq 'attach' -and -not $current) { return @{ok=$true;message='Установите audio.cpp в настройках.'} }
            throw 'Нет рабочей сборки для выбранного режима. Установите audio.cpp или выберите другую сборку.'
        }
        Write-AitEvent 'checking' 'Проверка официальных выпусков audio.cpp…'
        Assert-AitNotCancelled
        $variant = if ($requested -eq 'cuda') { $variants[0] } else { Resolve-YueRuntimeVariant $hardware $requested }
        if ($operation -eq 'list') {
            $releases = @(Get-ReaStemsReleases $variant)
            $message = if ($releases.Count -and $releases[0].fallback) {
                "GitHub API (HTTP 403). Показан резервный выпуск audio.cpp $($releases[0].version) ($variant)."
            } else { "Стабильных выпусков для $variant — $($releases.Count)." }
            return @{ok=$true;releases=$releases;message=$message}
        }
        $query = if ($requested -eq 'auto') { 'auto' } else { $variant }
        $package = Get-ReaStemsRelease $query ([string]$Config.runtime_version) $hardware
        Assert-AitNotCancelled
        $notice = if ($package.fallback) { 'GitHub API (HTTP 403). Использован резервный список. ' } else { '' }
        if ($package.fallback -and -not $Config.runtime_version -and $current -and
            $current.version -gt [version]$package.version -and (Test-ReaStemsRuntime $current $Catalog)) {
            return @{ok=$true;message=$notice+"Сохранена более новая сборка audio.cpp $($current.tag). Обновления проверить не удалось."}
        }
        if ($current -and ($current.name -eq $package.directory -or
            (-not $Config.runtime_version -and $current.variant -eq $package.id -and
                $current.version -gt [version](($package.version -split '-', 2)[0]))) -and (Test-ReaStemsRuntime $current $Catalog)) {
            if ($operation -eq 'install') {
                $result = Connect-ReaStemsBuild $shared $App $current $current $backend
                $result.message = $notice + $result.message
                return $result
            }
            if ($package.fallback) {
                return @{ok=$true;message=$notice+"Установлена audio.cpp $($current.tag) ($($current.variant)). Обновления проверить не удалось."}
            }
            return @{ok=$true;message="Установлена актуальная сборка audio.cpp $($current.tag) ($($current.variant))."}
        }
        if ($operation -eq 'check') {
            $size = [long]($package.assets | Measure-Object bytes -Sum).Sum
            return @{ok=$true;latest=@{version=$package.version;variant=$package.id;bytes=$size};message=$notice+"Доступна audio.cpp $($package.version) ($($package.id))."}
        }
        $installed = Install-ReaStemsRuntime $shared $package $Catalog
        $result = Connect-ReaStemsBuild $shared $App $installed $current $backend
        $result.message = $notice + $result.message
        return $result
    } finally {
        $store.ReleaseMutex()
        $store.Dispose()
    }
}
