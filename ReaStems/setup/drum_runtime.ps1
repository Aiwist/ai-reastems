# Manual, per-data-folder updates. Model files and the audio.cpp store are independent.
$script:DrumRepository='betweentwomidnights/stems.cpp'

function Assert-DrumVersion([string]$Version) {
    if($Version -cnotmatch '^(0|[1-9][0-9]{0,5})\.(0|[1-9][0-9]{0,5})\.(0|[1-9][0-9]{0,5})\z'){
        throw 'Некорректная версия stems.cpp.'
    }
}
function Get-DrumArchive([string]$Version,[string]$Part,[long]$Bytes,[string]$Hash) {
    if($Hash -cnotmatch '^[0-9a-f]{64}\z' -or $Bytes -le 0 -or $Bytes -gt 256MB){
        throw 'Не удалось проверить размер или SHA-256 архива stems.cpp.'
    }
    $file="stems-v$Version-windows-x64-$Part.zip"
    return [pscustomobject]@{file=$file;bytes=$Bytes;sha256=$Hash
        url="https://github.com/$script:DrumRepository/releases/download/v$Version/$file"}
}
function Get-DrumRelease($Release) {
    $tag=[string]$Release.tag_name
    if($Release.draft -ne $false -or $Release.prerelease -ne $false -or $tag -cnotmatch '^v'){
        throw 'Для stems.cpp нужен стабильный выпуск.'
    }
    $version=$tag.Substring(1)
    Assert-DrumVersion $version
    $archives=@(foreach($part in 'core','vulkan'){
        $name="stems-v$version-windows-x64-$part.zip"
        $match=@($Release.assets | Where-Object { $_.name -ceq $name })
        if($match.Count -ne 1 -or $match[0].state -cne 'uploaded' -or $match[0].digest -cnotmatch '^sha256:([a-f0-9]{64})\z'){
            throw "В официальном выпуске stems.cpp $version отсутствует проверенный пакет $part для Windows x64."
        }
        $asset=Get-DrumArchive $version $part $match[0].size $Matches[1]
        if($match[0].browser_download_url -cne $asset.url){throw 'Неверный адрес архива stems.cpp.'}
        $asset
    })
    return [pscustomobject]@{version=$version;root="runtime/stems-v$version";file='stems-split.exe';archives=$archives;files=@()}
}
function Request-DrumRelease {
    Write-AitEvent 'checking' 'Проверка обновлений stems.cpp…'
    [Net.ServicePointManager]::SecurityProtocol=[Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
    $url="https://api.github.com/repos/$script:DrumRepository/releases/latest"
    try{
        $release=Invoke-RestMethod -Uri $url -UserAgent 'Ai-ReaStems' -Headers @{Accept='application/vnd.github+json'} -TimeoutSec 25 -MaximumRedirection 0
    }catch{throw ('Не удалось проверить обновления stems.cpp через GitHub. '+$_.Exception.Message)}
    Assert-AitNotCancelled
    return Get-DrumRelease $release
}
function Test-DrumFileName([string]$Name){
    return $Name -cmatch '^(?:stems-split\.exe|[A-Za-z0-9_][A-Za-z0-9_.-]*\.(?:dll|md|txt)|BUILD-INFO\.json|LICENSE)\z'
}
function Assert-DrumSpec($Spec){
    $version=[string]$Spec.version
    Assert-DrumVersion $version
    if($Spec.root -cne "runtime/stems-v$version" -or $Spec.file -cne 'stems-split.exe' -or
       $Spec.archives.Count -ne 2 -or $Spec.files.Count -lt 4 -or $Spec.files.Count -gt 128){
        throw 'Неверные данные установленной версии stems.cpp.'
    }
    for($i=0;$i -lt 2;$i++){
        $archive=$Spec.archives[$i]
        $part=@('core','vulkan')[$i]
        $trusted=Get-DrumArchive $version $part $archive.bytes $archive.sha256
        if($archive.file -cne $trusted.file -or $archive.url -cne $trusted.url){throw 'Неизвестный архив stems.cpp.'}
    }
    $names=@{}
    foreach($part in $Spec.files){
        if(-not (Test-DrumFileName $part.file) -or $names.ContainsKey($part.file) -or
           $part.sha256 -cnotmatch '^[a-f0-9]{64}\z' -or [long]$part.bytes -le 0 -or [long]$part.bytes -gt 256MB){
            throw 'Некорректный список компонентов stems.cpp.'
        }
        $names[$part.file]=$true
    }
    foreach($required in 'stems-split.exe','stems.dll','stems-ggml-vulkan.dll','BUILD-INFO.json'){
        if(-not $names.ContainsKey($required)){throw "В сборке stems.cpp отсутствует $required."}
    }
    if(-not ($names.Keys -like 'stems-ggml-cpu*.dll')){throw 'Нет CPU-библиотек stems.cpp.'}
}
function Read-DrumState {
    $path=Join-Path $root 'runtime\stems-current.json'
    Assert-AitOrdinaryPath $path
    $state=Read-AitJson $path
    if(-not $state){return [pscustomobject]@{current=$catalog.drum_runtime;previous=$null}}
    if($state.schema -ne 1){throw 'Неизвестный формат настроек stems.cpp.'}
    Assert-DrumSpec $state.current
    if($state.previous){Assert-DrumSpec $state.previous}
    return $state
}
function Confirm-DrumCli([string]$Folder,$Spec){
    $build=Read-AitJson (Join-Path $Folder 'BUILD-INFO.json')
    if($build.service -cne 'stems' -or $build.platform -cne 'windows-x64' -or $build.version -cne ('v'+$Spec.version)){
        throw 'В архиве stems.cpp другая платформа или версия.'
    }
    $exe=Join-Path $Folder $Spec.file
    $pulse={Assert-AitNotCancelled}
    $ver=Invoke-YueCliProbe $exe '--version' $pulse 15
    if($ver.code -ne 0 -or $ver.text.Trim() -cne $Spec.version){throw 'Не удалось подтвердить версию stems-split.exe.'}
    $help=Invoke-YueCliProbe $exe '--help' $pulse 15
    foreach($flag in '--model','--input','--out','--float32','--device','--stems'){
        if($help.text -cnotmatch ([regex]::Escape($flag)+'\b')){throw "В stems.cpp отсутствует параметр $flag."}
    }
}

function Invoke-DrumEngine($Config){
    if($Config.operation -cnotin @('check','install','rollback')){throw 'Неизвестная команда stems.cpp.'}
    $en=$Config.language -ceq 'en'
    $state=Read-DrumState
    $active=$state.current
    $activeDir=Join-Path $root $active.root
    $ready=Test-DrumRuntime $activeDir $active
    $currentMessage=if($en){"stems.cpp $($active.version) is up to date."}else{"Установлена актуальная версия stems.cpp $($active.version)."}
    if($Config.operation -eq 'rollback'){
        $next=$state.previous
        if(-not $next){throw 'Нет предыдущей сборки stems.cpp.'}
        $dir=Join-Path $root $next.root
        Write-AitEvent 'checking' 'Проверка предыдущей версии stems.cpp…'
        if(-not (Test-DrumRuntime $dir $next)){throw 'Предыдущая сборка stems.cpp не прошла проверку SHA-256.'}
        Confirm-DrumCli $dir $next
    }else{
        $next=Request-DrumRelease
        $bytes=($next.archives | Measure-Object bytes -Sum).Sum
        $available=([version]$next.version -gt [version]$active.version) -or (-not $ready -and [version]$next.version -eq [version]$active.version)
        if($Config.operation -eq 'check'){
            $latest=@{version=$next.version;bytes=$bytes;available=$available}
            if($available){
                $message=if($en){"stems.cpp $($next.version) available · Vulkan / CPU."}else{"Доступна stems.cpp $($next.version) · Vulkan / CPU."}
            }elseif($ready){$message=$currentMessage}
            else{throw 'Нет подходящего выпуска stems.cpp. Установите одну из моделей stems.cpp в настройках.'}
            return @{ok=$true;latest=$latest;message=$message}
        }
        if($Config.runtime_version -cne $next.version){throw 'Выпуск stems.cpp изменился. Повторите проверку обновлений.'}
        if(-not $available){
            if(-not $ready){throw 'Эта версия stems.cpp не подходит для восстановления.'}
            return @{ok=$true;message=$currentMessage}
        }
        # Reuse a known file list only for an identical, verified pair of archives.
        foreach($known in @($active,$state.previous,$catalog.drum_runtime)){
            if($known -and $known.version -ceq $next.version){
                if(($known.archives.sha256 -join ',') -cne ($next.archives.sha256 -join ',')){
                    throw 'Контрольные суммы выпуска stems.cpp изменились. Сборка не переключена.'
                }
                $next=$known
                break
            }
        }
        $script:DownloadRepairFiles=@{}
        $script:DownloadDone=0L
        $script:DownloadTotal=0L
        $script:DownloadDeadline=[datetime]::UtcNow.AddMinutes(30)
        Install-DrumRuntime $next
        $dir=Join-Path $root $next.root
        if(-not (Test-DrumRuntime $dir $next)){throw 'Установленная сборка stems.cpp не прошла проверку.'}
        Confirm-DrumCli $dir $next
    }
    Assert-AitNotCancelled
    $previous=if($ready -and $active.version -cne $next.version){$active}elseif($state.previous.version -cne $next.version){$state.previous}
    Write-AitJson (Join-Path $root 'runtime\stems-current.json') @{schema=1;current=$next;previous=$previous}
    $message=if($en){"stems.cpp $($next.version) is active · Vulkan / CPU."}else{"Подключена stems.cpp $($next.version) · Vulkan / CPU."}
    return @{ok=$true;version=$next.version;message=$message}
}
