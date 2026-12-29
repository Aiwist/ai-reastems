# Optional MDX23C runtime. It is independent of the shared audio.cpp registry.
function Test-DrumRuntime([string]$Directory) {
    Assert-AitOrdinaryPath $Directory
    if(-not [IO.Directory]::Exists($Directory)){return $false}
    $list=$catalog.drum_runtime.files
    if([IO.Directory]::GetFileSystemEntries($Directory).Length -ne $list.Count){return $false}
    foreach($part in $list){
        Assert-AitNotCancelled
        $path=Join-Path $Directory $part.file
        Assert-AitOrdinaryPath $path
        if(-not (Test-ReaStemsFile $path $part)){return $false}
    }
    return $true
}
function Install-DrumRuntime {
    $spec=$catalog.drum_runtime
    $dest=Join-Path $root $spec.root
    $mutex=Lock-NativeModel $dest
    try {
        if(Test-DrumRuntime $dest){return}
        $stage=$dest+'.install-'+$id
        $saved=$dest+'.damaged-'+$id
        $cacheDir=Join-Path $root 'downloads'
        foreach($dir in @($stage,$saved,$cacheDir)){Assert-AitOrdinaryPath $dir}
        if(Test-Path -LiteralPath $stage){throw 'Папка распаковки stems.cpp уже существует.'}
        [void][IO.Directory]::CreateDirectory($cacheDir)
        [void][IO.Directory]::CreateDirectory($stage)
        Add-Type -AssemblyName System.IO.Compression.FileSystem
        foreach($archive in $spec.archives){$script:DownloadTotal+=[long]$archive.bytes}
        foreach($archive in $spec.archives){
            $zipPath=Join-Path $cacheDir $archive.file
            $script:DownloadRepairFiles[$zipPath.ToLowerInvariant()]=$true
            Get-ReaStemsFile $archive $zipPath 'SHA256' 'stems.cpp'
            $script:DownloadDone+=[long]$archive.bytes
            $zip=[IO.Compression.ZipFile]::OpenRead($zipPath)
            try{
                foreach($part in $spec.files){
                    Assert-AitNotCancelled
                    $member=$zip.GetEntry($part.file)
                    if(-not $member){continue}
                    if($member.Length -ne $part.bytes -or $part.file -cnotmatch '^[a-zA-Z0-9_][a-zA-Z0-9_.-]*$'){throw 'Неверный файл в архиве stems.cpp.'}
                    [IO.Compression.ZipFileExtensions]::ExtractToFile($member,(Join-Path $stage $part.file))
                }
            }finally{$zip.Dispose()}
        }
        Write-AitEvent 'checking' 'Проверка компонентов stems.cpp…'
        if(-not (Test-DrumRuntime $stage)){throw 'Компоненты stems.cpp не прошли проверку SHA-256.'}
        Assert-AitNotCancelled
        $replace=[IO.Directory]::Exists($dest)
        if($replace){[IO.Directory]::Move($dest,$saved)}
        try{[IO.Directory]::Move($stage,$dest)}
        catch{if($replace){[IO.Directory]::Move($saved,$dest)};throw}
    }finally{$mutex.ReleaseMutex();$mutex.Dispose()}
}

function Invoke-DrumSeparation($Config,[string]$Weights,[string]$Wave){
    Assert-AitNotCancelled
    Assert-AitOrdinaryPath $Wave
    $kit=$catalog.models.mdx23c_drumsep
    $spec=$catalog.drum_runtime
    $exe=Join-Path (Join-Path $root $spec.root) $spec.file
    $device=if($Config.device -ceq 'cpu'){'cpu'}else{'auto'}
    $cache=Join-Path $root 'stems_cache'
    Assert-AitOrdinaryPath $cache
    [void][IO.Directory]::CreateDirectory($cache)
    $hash=(Get-FileHash -LiteralPath $Wave -Algorithm SHA256).Hash
    $index=Join-Path $cache ('kit-'+$spec.version+'-'+$device+'-'+$hash+'-'+$kit.sha256.Substring(0,16)+'.json')
    Assert-AitOrdinaryPath $index
    $files=$null
    try{
        $previous=Read-AitJson $index
        $files=Get-ExistingResult ([string]$previous.job_id) $kit 'kit.json'
    }catch{Assert-AitNotCancelled}
    if($files){return @{stems=$files;cached=$true;backend=$previous.backend}}
    $wavArg=Get-StemsModelArgument $Wave $work
    if(-not $wavArg){throw 'Не удалось подготовить путь к барабанному стему.'}
    $outDir=Join-Path $work 'stems'
    Assert-AitOrdinaryPath $outDir
    [void][IO.Directory]::CreateDirectory($outDir)
    $log=Join-Path $work 'drumsep.log'
    $localModel=$null
    try{
        $modelArg=Get-JobModelArgument $Weights ([ref]$localModel)
        $arguments=@('--model',$modelArg,'--input',$wavArg,'--out','stems','--float32','--stems',($kit.stems -join ','))
        if($device -eq 'cpu'){$arguments+=@('--device','cpu')}
        Write-AitEvent 'separating' 'DrumSep · разделение барабанов на шесть элементов…'
        $code=Invoke-AiLiveProcess $exe $arguments $log -Label 'DrumSep · stems.cpp' -TimeoutSeconds 3600 -OwnProcess -WorkingDirectory $work -Separation @{family=$kit.family;frames=0L;rate=0}
        Assert-AitNotCancelled
        if($code -ne 0){throw ('DrumSep: stems.cpp завершился с кодом '+$code+'. '+(Read-AitLogTail $log))}
    }finally{if($localModel){[IO.File]::Delete($localModel)}}
    $backendLine=Get-Content -LiteralPath $log -Encoding UTF8 -TotalCount 48 | Where-Object { $_ -match '^\[stems\] backend:' } | Select-Object -First 1
    if($backendLine -match 'backend: (Vulkan|CPU)'){$device=$Matches[1].ToLowerInvariant()}
    $sizes=@{}
    foreach($name in $kit.stems){
        $path=Join-Path $outDir ($name+'.wav')
        Assert-AitOrdinaryPath $path
        if(-not [IO.File]::Exists($path) -or (Get-Item -LiteralPath $path).Length -le 44){throw ('DrumSep: нет '+$name+'.wav.')}
        $sizes[$name]=(Get-Item -LiteralPath $path).Length
    }
    Write-AitJson (Join-Path $work 'kit.json') @{job_id=$id;sizes=$sizes}
    $files=Get-ExistingResult $id $kit 'kit.json'
    if(-not $files){throw 'DrumSep не создал полный набор стемов.'}
    Write-AitJson $index @{job_id=$id;backend=$device}
    return @{stems=$files;cached=$false;backend=$device}
}
