# Optional stems.cpp runtime. It is independent of the shared audio.cpp registry.
function Test-DrumRuntime([string]$Directory,$Spec=$catalog.drum_runtime) {
    if(-not $Spec.files.Count){return $false}
    Assert-AitOrdinaryPath $Directory
    if(-not [IO.Directory]::Exists($Directory)){return $false}
    $list=$Spec.files
    if([IO.Directory]::GetFileSystemEntries($Directory).Length -ne $list.Count){return $false}
    foreach($part in $list){
        Assert-AitNotCancelled
        $path=Join-Path $Directory $part.file
        Assert-AitOrdinaryPath $path
        if(-not (Test-ReaStemsFile $path $part)){return $false}
    }
    return $true
}
# Windows may still hold the probed executable open briefly after --help.
# Keep the swap (including rollback) under the existing runtime lock.
function Move-StemsRuntimeFolder([string]$Source,[string]$Destination) {
    for($attempt=0; ; $attempt++){
        Assert-AitOrdinaryPath $Source
        Assert-AitOrdinaryPath $Destination
        try{
            [IO.Directory]::Move($Source,$Destination)
            return
        }catch{
            $code=$_.Exception.GetBaseException().HResult -band 0xffff
            if($code -notin 5,32,33 -or $attempt -ge 5 -or [IO.Directory]::Exists($Destination)){throw}
            Start-Sleep -Milliseconds (100 * ($attempt + 1))
        }
    }
}
function Install-DrumRuntime($Spec=$catalog.drum_runtime) {
    $dest=Join-Path $root $spec.root
    $mutex=Lock-NativeModel $dest
    try {
        if(Test-DrumRuntime $dest $Spec){return}
        $stage=$dest+'.install-'+$id
        $saved=$dest+'.damaged-'+$id
        $cacheDir=Join-Path $root 'downloads'
        foreach($dir in @($stage,$saved,$cacheDir)){Assert-AitOrdinaryPath $dir}
        if(Test-Path -LiteralPath $stage){throw 'Папка распаковки stems.cpp уже существует.'}
        [void][IO.Directory]::CreateDirectory($cacheDir)
        [void][IO.Directory]::CreateDirectory($stage)
        Add-Type -AssemblyName System.IO.Compression.FileSystem
        # A newer official release can contain different CPU DLLs. Derive a
        # manifest only from the two ZIPs verified against GitHub's SHA-256.
        $discover=-not $Spec.files.Count
        $unpacked=0L
        $members=@{}
        foreach($archive in $spec.archives){$script:DownloadTotal+=[long]$archive.bytes}
        foreach($archive in $spec.archives){
            $zipPath=Join-Path $cacheDir $archive.file
            $script:DownloadRepairFiles[$zipPath.ToLowerInvariant()]=$true
            Get-ReaStemsFile $archive $zipPath 'SHA256' 'stems.cpp'
            $script:DownloadDone+=[long]$archive.bytes
            $zip=[IO.Compression.ZipFile]::OpenRead($zipPath)
            try{
                foreach($member in $zip.Entries){
                    Assert-AitNotCancelled
                    $name=$member.FullName
                    if(-not (Test-DrumFileName $name)){continue}
                    if(-not $discover -and $name -cnotin $Spec.files.file){continue}
                    $unpacked+=$member.Length
                    if($members.ContainsKey($name) -or $members.Count -ge 128 -or $member.Length -le 0 -or
                       $member.Length -gt 256MB -or $unpacked -gt 512MB){throw 'Неверный файл в архиве stems.cpp.'}
                    $members[$name]=$true
                    $path=Join-Path $stage $name
                    [IO.Compression.ZipFileExtensions]::ExtractToFile($member,$path)
                    if($discover){
                        $hash=(Get-FileHash -LiteralPath $path -Algorithm SHA256).Hash.ToLowerInvariant()
                        $Spec.files+=@([pscustomobject]@{file=$name;bytes=$member.Length;sha256=$hash})
                    }
                }
            }finally{$zip.Dispose()}
        }
        Write-AitEvent 'checking' 'Проверка компонентов stems.cpp…'
        Assert-DrumSpec $Spec
        if(-not (Test-DrumRuntime $stage $Spec)){throw 'Компоненты stems.cpp не прошли проверку SHA-256.'}
        Confirm-DrumCli $stage $Spec
        Assert-AitNotCancelled
        $replace=[IO.Directory]::Exists($dest)
        if($replace){Move-StemsRuntimeFolder $dest $saved}
        try{Move-StemsRuntimeFolder $stage $dest}
        catch{if($replace){Move-StemsRuntimeFolder $saved $dest};throw}
    }finally{$mutex.ReleaseMutex();$mutex.Dispose()}
}

function Invoke-StemsSeparation($Config,$Entry,[string]$Weights,[string]$Wave){
    Assert-AitNotCancelled
    Assert-AitOrdinaryPath $Wave
    # DrumSep may follow either engine. Keep its manifest independent of the first pass.
    $isKit=$Entry.family -ceq 'mdx23c_drumsep'
    $kind=if($isKit){'kit'}else{'stems'}
    $manifest=$kind+'.json'
    $spec=$catalog.drum_runtime
    $exe=Join-Path (Join-Path $root $spec.root) $spec.file
    $device=if($Config.device -ceq 'cpu'){'cpu'}else{'auto'}
    $cache=Join-Path $root 'stems_cache'
    Assert-AitOrdinaryPath $cache
    [void][IO.Directory]::CreateDirectory($cache)
    $hash=(Get-FileHash -LiteralPath $Wave -Algorithm SHA256).Hash
    $index=Join-Path $cache ($kind+'-'+$spec.version+'-'+$device+'-'+$hash+'-'+$Entry.sha256.Substring(0,16)+'.json')
    Assert-AitOrdinaryPath $index
    $files=$null
    try{
        $previous=Read-AitJson $index
        $files=Get-ExistingResult ([string]$previous.job_id) $Entry $manifest
    }catch{Assert-AitNotCancelled}
    if($files){return @{stems=$files;cached=$true;backend=$previous.backend}}
    $wavArg=Get-StemsModelArgument $Wave $work
    if(-not $wavArg){throw 'Не удалось подготовить путь к исходному WAV.'}
    $outDir=Join-Path $work 'stems'
    Assert-AitOrdinaryPath $outDir
    [void][IO.Directory]::CreateDirectory($outDir)
    $log=Join-Path $work $(if($isKit){'drumsep.log'}else{'inference.log'})
    $localModel=$null
    try{
        $modelArg=Get-JobModelArgument $Weights ([ref]$localModel)
        $arguments=@('--model',$modelArg,'--input',$wavArg,'--out','stems','--float32','--stems',($Entry.stems -join ','))
        if($device -eq 'cpu'){$arguments+=@('--device','cpu')}
        Write-AitEvent 'separating' ($Entry.label+' · stems.cpp…')
        $code=Invoke-AiLiveProcess $exe $arguments $log -Label ($Entry.label+' · stems.cpp') -TimeoutSeconds 3600 -OwnProcess -WorkingDirectory $work -Separation @{family=$Entry.family;frames=0L;rate=0}
        Assert-AitNotCancelled
        if($code -ne 0){throw ($Entry.label+': stems.cpp завершился с кодом '+$code+'. '+(Read-AitLogTail $log))}
    }finally{if($localModel){[IO.File]::Delete($localModel)}}
    $backendLine=Get-Content -LiteralPath $log -Encoding UTF8 -TotalCount 48 | Where-Object { $_ -match '^\[stems\] backend:' } | Select-Object -First 1
    if($backendLine -match 'backend: (Vulkan|CPU)'){$device=$Matches[1].ToLowerInvariant()}
    $sizes=@{}
    foreach($name in $Entry.stems){
        $path=Join-Path $outDir ($name+'.wav')
        Assert-AitOrdinaryPath $path
        if(-not [IO.File]::Exists($path) -or (Get-Item -LiteralPath $path).Length -le 44){throw ($Entry.label+': нет '+$name+'.wav.')}
        $sizes[$name]=(Get-Item -LiteralPath $path).Length
    }
    Write-AitJson (Join-Path $work $manifest) @{job_id=$id;sizes=$sizes}
    $files=Get-ExistingResult $id $Entry $manifest
    if(-not $files){throw ($Entry.label+': неполный набор стемов.')}
    Write-AitJson $index @{job_id=$id;backend=$device}
    return @{stems=$files;cached=$false;backend=$device}
}
