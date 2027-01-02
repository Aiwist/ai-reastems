param([Parameter(Mandatory=$true)][string]$WorkDir,
    [Parameter(Mandatory=$true)][string]$StateRoot,[ValidateSet('Run','Check')][string]$Mode='Run')
$ErrorActionPreference='Stop'
# Use this PowerShell edition's bundled cmdlets for downloads and verification.
$env:PSModulePath=$PSHOME+'\Modules'
. (Join-Path $PSScriptRoot 'common.ps1')
. (Join-Path $PSScriptRoot 'native_process.ps1')
. (Join-Path $PSScriptRoot 'download_progress.ps1')
. (Join-Path $PSScriptRoot 'verified_download.ps1')
. (Join-Path $PSScriptRoot 'audio_cpp_runtime.ps1')
. (Join-Path $PSScriptRoot 'drumsep.ps1')
. (Join-Path $PSScriptRoot 'drum_runtime.ps1')
$app=Split-Path -Parent $PSScriptRoot
$root=[IO.Path]::GetFullPath($StateRoot).TrimEnd('\')
$work=[IO.Path]::GetFullPath($WorkDir).TrimEnd('\')
$id=[IO.Path]::GetFileName($work)
if($id -cnotmatch '^[a-fA-F0-9]{32}$' -or $work -ine (Join-Path $root ('stems_jobs\'+$id))){throw 'Invalid Ai ReaStems job path.'}
Assert-AitOrdinaryPath $work
$result=Join-Path $work 'result.json'
$ownerPath=Join-Path $work 'worker.json'
$env:AIT2_CANCEL=Join-Path $work 'cancel.request'
$env:AIT2_STATUS=Join-Path $work 'status.json'
$env:AIT2_JOB_ID=$id
$env:AIT2_JOB_DIR=$work
function Complete-AiReaStems($Value){
    $Value.job_id=$id
    if($config.action -in @('engine','drum_engine') -and $Mode -eq 'Run'){
        try {
            $logName=if($config.action -eq 'drum_engine'){'stems_cpp.log'}else{'audio_cpp.log'}
            $logPath=Join-Path $root $logName
            Assert-AitOrdinaryPath $logPath
            $line=('{0:u}  {1}  {2}  {3}' -f [datetime]::UtcNow,$config.operation,$config.variant,$Value.message)
            $history=if([IO.File]::Exists($logPath)){@(Get-Content -LiteralPath $logPath -Encoding UTF8 -Tail 99)}
            Write-AudioCppAtomic $logPath ((@($history)+$line) -join [Environment]::NewLine)
        }catch{Write-Verbose $_.Exception.Message}
    }
    Write-AitJson $result $Value
}
function Get-ModelEntry([string]$Model,$Catalog){
    if($Model -cnotin $Catalog.order){throw 'Неизвестная модель Ai ReaStems.'}
    return $Catalog.models.$Model
}
function Install-Model($Config,$Entry){
    $folder=[IO.Path]::GetFullPath([string]$Config.folder).TrimEnd('\')
    if($folder -eq [IO.Path]::GetPathRoot($folder).TrimEnd('\')){throw 'Выберите отдельную папку для моделей.'}
    Assert-AitOrdinaryPath $folder
    [void][IO.Directory]::CreateDirectory($folder)
    $target=Join-Path $folder $Entry.file
    $mutex=Lock-NativeModel $target
    try{
        $script:DownloadRepairFiles=@{}
        $script:DownloadRepairFiles[$target.ToLowerInvariant()]=$true
        $script:DownloadDeadline=[datetime]::UtcNow.AddMinutes(30)
        $script:DownloadDone=0L
        $script:DownloadTotal=[long]$Entry.bytes
        $reuse=$false
        if($Entry.engine -ceq 'stems.cpp'){
            if($Config.existing_weights){
                Assert-AitOrdinaryPath $Config.existing_weights
                $reuse=Test-ReaStemsFile $Config.existing_weights $Entry
                if($reuse){$script:DownloadTotal=0L}
            }
            Install-DrumRuntime
        }
        if(-not $reuse){Get-ReaStemsFile $Entry $target 'SHA256' $Entry.label}
        Complete-AiReaStems @{ok=$true;message=($Entry.label+' установлена и проверена.')}
    }finally{$mutex.ReleaseMutex();$mutex.Dispose()}
}
function Get-ExistingResult([string]$Id,$Entry,[string]$ManifestName='stems.json'){
    if($Id -cnotmatch '^[a-fA-F0-9]{32}$'){return}
    $folder=Join-Path $root ('stems_jobs\'+$Id+'\stems')
    Assert-AitOrdinaryPath $folder
    $manifest=Read-AitJson (Join-Path (Split-Path -Parent $folder) $ManifestName)
    if(-not $manifest -or $manifest.job_id -cne $Id){return}
    $files=@(foreach($stem in $Entry.stems){
        $file=Join-Path $folder ($stem+'.wav')
        Assert-AitOrdinaryPath $file
        $property=$manifest.sizes.PSObject.Properties[$stem]
        if(-not $property -or -not [IO.File]::Exists($file) -or $property.Value -ne (Get-Item -LiteralPath $file).Length){return}
        @{name=$stem;wav=$file}
    })
    return ,$files
}
function Get-StemsModelArgument([string]$Model,[string]$WorkDir){
    # Preserve the job-local path fallback for Windows GGUF readers.
    # A relative ASCII path can cross a Unicode ancestor without naming it.
    if($Model -cnotmatch '[^\x20-\x7e]'){return $Model}
    $ancestor=$WorkDir
    $up=''
    while($ancestor){
        $prefix=$ancestor.TrimEnd('\')+'\'
        if($Model.StartsWith($prefix,[StringComparison]::OrdinalIgnoreCase)){
            $relative=$up+$Model.Substring($prefix.Length)
            if($relative -cnotmatch '[^\x20-\x7e]'){return $relative}
            break
        }
        $ancestor=[IO.Path]::GetDirectoryName($ancestor)
        $up+='..\'
    }
}
function Copy-StemsModel([string]$Model,[string]$Destination){
    $source=[IO.File]::OpenRead($Model)
    try{
        $target=[IO.File]::Open($Destination,'CreateNew','Write','None')
        try{
            $buffer=[byte[]]::new(8MB)
            while(($length=$source.Read($buffer,0,$buffer.Length)) -gt 0){
                Assert-AitNotCancelled
                $target.Write($buffer,0,$length)
            }
        }finally{$target.Dispose()}
    }finally{$source.Dispose()}
}
function Get-JobModelArgument([string]$Model,[ref]$Temporary){
    $argument=Get-StemsModelArgument $Model $work
    if($argument){return $argument}
    $name='model-'+[guid]::NewGuid().ToString('N')+'.gguf'
    $path=Join-Path $work $name
    Assert-AitOrdinaryPath $path
    Write-AitEvent 'checking' 'Подготовка пути к модели для движка…'
    try{
        if((Get-Item -LiteralPath $Model).IsReadOnly){throw 'Read-only model'}
        $null=New-Item -ItemType HardLink -Path $path -Value $Model -ErrorAction Stop
    }catch{
        Assert-AitNotCancelled
        Copy-StemsModel $Model $path
    }
    $Temporary.Value=$path
    return $name
}
function Invoke-AudioCppSeparation($Config,$Entry,[string]$Model){
    $runtime=Get-ReaStemsRuntime (Get-ReaStemsSharedRoot $app $root) (Read-ReaStemsRuntimeName $app)
    if(-not $runtime){throw 'Установите или подключите audio.cpp в настройках Ai ReaStems.'}
    $backend=if($Config.device -ceq 'cpu'){'cpu'}else{$runtime.backend}
    if($Config.device -notin @('auto',$backend)){throw 'Сборка audio.cpp изменилась. Выберите способ вычислений заново.'}
    if($Config.directory -and $Config.directory -cne $runtime.name){throw 'Активная сборка изменилась во время подготовки аудио. Повторите разделение.'}
    if(-not (Test-ReaStemsRuntime $runtime $catalog)){throw 'Сборка audio.cpp не прошла проверку. Выберите рабочую версию в настройках.'}
    $deviceArgs=@()
    if($backend -ne 'cpu' -and $null -ne $Config.gpu){
        $gpu=@($runtime.devices | Where-Object { $_.index -eq $Config.gpu -and $_.pci -eq $Config.pci })
        if($gpu.Count -ne 1){throw 'Видеокарта недоступна. Обновите список устройств в настройках.'}
        $deviceArgs=@('--device',[string]$gpu[0].index)
    }
    $input=Join-Path $work 'input.wav'
    Assert-AitOrdinaryPath $input
    $inputHash=(Get-FileHash -LiteralPath $input).Hash
    $cliHash=(Get-FileHash -LiteralPath $runtime.cli -Algorithm SHA256).Hash
    $key='audio.cpp-sep-v1-'+$Entry.family+'-'+$inputHash+'-'+$Entry.sha256+'-'+$runtime.name+'-'+$cliHash+'-'+$backend+'-'+$Config.device+'-'+$Config.gpu+'-'+$Config.pci
    $cache=Join-Path $root 'stems_cache'
    Assert-AitOrdinaryPath $cache
    [void][IO.Directory]::CreateDirectory($cache)
    $digest=[Security.Cryptography.SHA256]::Create()
    try{$keyHash=([BitConverter]::ToString($digest.ComputeHash([Text.Encoding]::UTF8.GetBytes($key)))).Replace('-','')}finally{$digest.Dispose()}
    $index=Join-Path $cache ($keyHash+'.json')
    Assert-AitOrdinaryPath $index
    $files=$null
    $actualBackend=$backend
    try{
        $saved=Read-AitJson $index
        $files=Get-ExistingResult ([string]$saved.job_id) $Entry
        if($files -and $saved.backend -in @('cpu','cuda','vulkan')){$actualBackend=$saved.backend}
    }catch{Assert-AitNotCancelled}
    $cached=$null -ne $files
    if(-not $cached){
        $separated=Join-Path $work 'stems'
        [void][IO.Directory]::CreateDirectory($separated)
        $localModel=$null
        $log=Join-Path $work 'inference.log'
        try{
            $modelArgument=Get-JobModelArgument $model ([ref]$localModel)
            # The Lua exporter writes a standard 44-byte header and stereo float32 samples.
            # An external test input may have a different format. In that case skip the estimate.
            $separation=@{family=$Entry.family;frames=0L;rate=0}
            if($Config.input_frames -gt 0 -and (Get-Item -LiteralPath $input).Length -eq 44L+8L*$Config.input_frames){
                $separation.frames=[long]$Config.input_frames
                $separation.rate=44100
            }
            $engineArguments=@('--task','sep','--family',$Entry.family,'--model',$modelArgument,
                '--audio','input.wav','--out-dir','stems','--out-format','float32','--log')
            Write-AitEvent 'separating' ('Разделение через '+$Entry.label+'…')
            $code=Invoke-AiLiveProcess $runtime.cli ($engineArguments+@('--backend',$backend)+$deviceArgs) $log -Label ($Entry.label+' · '+$backend.ToUpperInvariant()) -TimeoutSeconds 3600 -OwnProcess -WorkingDirectory $work -Separation $separation
            if($code -ne 0 -and $Config.device -eq 'auto' -and $backend -ne 'cpu' -and
                (Read-AitLogTail $log) -match '(?i)ErrorOutOfDeviceMemory|CUDA error[^\r\n]*out of memory|GGML_STATUS_ALLOC_FAILED'){
                Assert-AitNotCancelled
                $failed=Join-Path $work 'stems-gpu-incomplete'
                Assert-AitOrdinaryPath $failed
                if([IO.Path]::GetDirectoryName((Resolve-Path -LiteralPath $separated).ProviderPath) -ine $work){
                    throw 'Недопустимый путь промежуточного результата.'
                }
                Move-Item -LiteralPath $separated -Destination $failed
                [void][IO.Directory]::CreateDirectory($separated)
                $actualBackend='cpu'
                $log=Join-Path $work 'inference_cpu.log'
                Write-AitEvent 'separating' 'Видеопамяти не хватило. Повторяем разделение на CPU…'
                $code=Invoke-AiLiveProcess $runtime.cli ($engineArguments+@('--backend','cpu')) $log -Label ($Entry.label+' · CPU · недостаточно видеопамяти') -TimeoutSeconds 3600 -OwnProcess -WorkingDirectory $work -Separation $separation
            }
        }finally{
            if($localModel){[IO.File]::Delete($localModel)}
        }
        if($code -ne 0 -and $actualBackend -ne 'cpu' -and (Read-AitLogTail $log) -match '(?i)ErrorOutOfDeviceMemory|out of memory|GGML_STATUS_ALLOC_FAILED'){
            throw 'Недостаточно видеопамяти. Выберите меньшую модель или переключитесь на CPU.'
        }
        if($code -ne 0){throw ('audio.cpp завершился с кодом '+$code+'. '+(Read-AitLogTail $log))}
        $sizes=@{}
        foreach($stem in $Entry.stems){
            $file=Join-Path $separated ($stem+'.wav')
            Assert-AitOrdinaryPath $file
            if(-not [IO.File]::Exists($file) -or (Get-Item -LiteralPath $file).Length -le 44){throw ('Нет выходного файла '+$stem+'.wav.')}
            $sizes[$stem]=(Get-Item -LiteralPath $file).Length
        }
        Write-AitJson (Join-Path $work 'stems.json') @{job_id=$id;sizes=$sizes}
        Write-AitJson $index @{job_id=$id;backend=$actualBackend}
        $files=Get-ExistingResult $id $Entry
        if(-not $files){throw 'Движок не создал полный набор стемов.'}
    }
    return @{stems=$files;cached=$cached;backend=$actualBackend;cpu_fallback=($actualBackend -ne $backend)}
}

function Invoke-Separation($Config,$Entry){
    if($Config.duration -le 0 -or $Config.duration -gt 1500 -or $Config.device -cnotin @('auto','cpu','cuda','vulkan')){throw 'Неверные параметры фрагмента.'}
    $model=[IO.Path]::GetFullPath([string]$Config.weights)
    Assert-AitOrdinaryPath $model
    Write-AitEvent 'checking' 'Проверка модели и движка…'
    if(-not (Test-ReaStemsFile $model $Entry)){
        Complete-AiReaStems @{ok=$false;repair_model=$Config.model;message=($Entry.label+' не прошла проверку SHA-256. Откройте настройки и нажмите «Скачать заново».')}
        return
    }
    $direct=$Entry.engine -ceq 'stems.cpp'
    $split=$Config.split_kit -eq $true
    if($split -and $Entry.category -cne 'mix'){throw 'Разделить барабаны вторым этапом можно только в полной композиции.'}
    if(($direct -or $split) -and -not (Test-DrumRuntime (Join-Path $root $catalog.drum_runtime.root))){
        $repair=if($direct){$Config.model}else{'mdx23c_drumsep'}
        Complete-AiReaStems @{ok=$false;repair_model=$repair;message=('Файлы stems.cpp не прошли проверку. Переустановите '+$catalog.models.$repair.label+' в настройках.')}
        return
    }
    if($split){
        $kitModel=[IO.Path]::GetFullPath([string]$Config.kit_weights)
        Assert-AitOrdinaryPath $kitModel
        if(-not (Test-ReaStemsFile $kitModel $catalog.models.mdx23c_drumsep)){
            Complete-AiReaStems @{ok=$false;repair_model='mdx23c_drumsep';message='MDX23C DrumSep не прошла проверку SHA-256. Скачайте модель заново.'}
            return
        }
    }
    if($direct){
        $output=Invoke-StemsSeparation $Config $Entry $model (Join-Path $work 'input.wav')
        $output.cpu_fallback=$false
    }else{
        $output=Invoke-AudioCppSeparation $Config $Entry $model
    }
    Assert-AitNotCancelled
    if($split){
        $drums=@($output.stems | Where-Object { $_.name -ceq 'drums' })
        if($drums.Count -ne 1){throw 'Нет отдельного барабанного стема для DrumSep.'}
        $kit=Invoke-StemsSeparation $Config $catalog.models.mdx23c_drumsep $kitModel $drums[0].wav
        $output.stems=@($output.stems | Where-Object { $_.name -cne 'drums' })+@($kit.stems)
        $output.kit_backend=$kit.backend
        $output.cached=$output.cached -and $kit.cached
    }
    $output.ok=$true
    Complete-AiReaStems $output
}
$lock=$null
$runtimeLock=$null
$setupLock=$null
try{
    if([IO.File]::Exists($result)){return}
    if($Mode -eq 'Check'){
        $owner=Read-AitJson $ownerPath
        $process=if($owner){Get-Process -Id ([int]$owner.pid) -ErrorAction SilentlyContinue}
        if($process -and $process.StartTime.ToUniversalTime().ToString('o') -ceq $owner.started){return}
        if(-not $owner -and ((Get-Date)-(Get-Item -LiteralPath (Join-Path $work 'config.json')).CreationTime).TotalSeconds -lt 25){return}
        Complete-AiReaStems @{ok=$false;message='Фоновый процесс Ai ReaStems завершился без результата.'}
        return
    }
    try{$lock=[IO.File]::Open((Join-Path $work 'worker.lock'),'OpenOrCreate','ReadWrite','None')}
    catch [IO.IOException]{return}
    if([IO.File]::Exists($result)){return}
    if([IO.File]::Exists($ownerPath)){throw 'Этот запуск Ai ReaStems уже выполнялся.'}
    $runtimeLock=Enter-ReaStemsRuntimeJob $app
    # Installer-managed copies have a persistent lock file. ReaPack can be read-only.
    $setupPath=Join-Path $app 'setup-install.lock'
    if([IO.File]::Exists($setupPath)){
        Assert-AitOrdinaryPath $setupPath
        try{$setupLock=[IO.File]::Open($setupPath,'Open','Read','Read')}
        catch [IO.IOException]{throw 'Идёт установка Ai ReaStems. Повторите после её завершения.'}
    }
    Write-AitJson $ownerPath @{pid=$PID;started=(Get-Process -Id $PID).StartTime.ToUniversalTime().ToString('o')}
    $config=Read-AitJson (Join-Path $work 'config.json')
    if($config.schema -ne 1 -or $config.id -cne $id){throw 'Неверное задание Ai ReaStems.'}
    Test-AitPayload $app
    $catalog=Read-AitJson (Join-Path $app 'models_catalog.json')
    if($config.action -ceq 'engine'){
        Complete-AiReaStems (Invoke-ReaStemsEngine $config $app $root $catalog)
        return
    }
    if($config.action -ceq 'drum_engine'){
        Complete-AiReaStems (Invoke-DrumEngine $config)
        return
    }
    $entry=Get-ModelEntry $config.model $catalog
    if($entry.engine -ceq 'stems.cpp' -or $config.split_kit -eq $true){
        $catalog.drum_runtime=(Read-DrumState).current
    }
    if($config.action -ceq 'install'){Install-Model $config $entry}
    elseif($config.action -ceq 'separate'){Invoke-Separation $config $entry}
    else{throw 'Неизвестное задание Ai ReaStems.'}
}catch{
    $problem=Protect-AitMessage $_.Exception.Message
    $cancelled=$problem -match 'AIT2-CANCELLED'
    Complete-AiReaStems @{ok=$false;cancelled=$cancelled;message=$(if($cancelled){'Операция отменена.'}else{$problem})}
}finally{
    if($runtimeLock){$runtimeLock.ReleaseMutex();$runtimeLock.Dispose()}
    if($setupLock){$setupLock.Dispose()}
    if($lock){$lock.Dispose()}
}
