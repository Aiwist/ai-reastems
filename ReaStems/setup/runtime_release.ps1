# Official stable release selection, shared by setup and the installed updater.
function Resolve-YueRuntimeVariant($Hardware,[string]$Requested='auto') {
    if($Requested -notin @('auto','cuda13.3','cuda12.4','vulkan','cpu')) {throw 'Неизвестный вариант audio.cpp.'}
    $cuda13=$null -ne $Hardware.Capability -and $Hardware.Capability -ge 7.5 -and $null -ne $Hardware.Driver -and $Hardware.Driver -ge [version]'610.43'
    $cuda12=$null -ne $Hardware.Capability -and $Hardware.Capability -ge 7.5 -and $Hardware.Capability -le 8.9 -and $null -ne $Hardware.Driver -and $Hardware.Driver -ge [version]'551.61'
    if($Requested -eq 'auto') {
        if($cuda13){return 'cuda13.3'}
        if($cuda12){return 'cuda12.4'}
        if($Hardware.HasGpu){return 'vulkan'}
        return 'cpu'
    }
    if($Requested -eq 'cuda13.3' -and -not $cuda13) {throw 'Для CUDA 13.3 нужна совместимая NVIDIA и драйвер 610.43 или новее. Выберите Авто или Vulkan.'}
    if($Requested -eq 'cuda12.4' -and -not $cuda12) {throw 'CUDA 12.4 не подходит обнаруженной видеокарте или драйверу. Выберите Авто или Vulkan.'}
    return $Requested
}
function Get-YueRuntimeSelection([string]$Variant,[switch]$AutoFallback,[string]$Tag='') {
    if($Variant -notin @('cpu','vulkan','cuda12.4','cuda13.3')) {throw 'Недопустимый вариант сборки.'}
    $base='https://api.github.com/repos/0xShug0/audio.cpp/releases'
    $headers=@{'User-Agent'='Ai-YuE2-Setup';'Accept'='application/vnd.github+json'}
    [Net.ServicePointManager]::SecurityProtocol=[Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
    if($Tag) {
        if($Tag.Contains('..') -or $Tag -cnotmatch '^v?\d+\.\d+\.\d+(?:-[A-Za-z0-9][A-Za-z0-9._-]*)?\z'){throw 'Недопустимый тег релиза.'}
        $Tag='v'+($Tag -creplace '^v','')
        $urls=@($base+'/tags/'+[Uri]::EscapeDataString($Tag))
    } else {
        $urls=@("$base/latest","${base}?per_page=30")
    }
    # Keep the requested backend if a recent release still provides it.
    # An explicit tag is never substituted. No fallback on a failed download.
    $alternative=$null
    $problem=''
    foreach($url in $urls) {
        $response=Invoke-RestMethod -Uri $url -Headers $headers -TimeoutSec 30
        foreach($candidate in @(Get-AudioCppStableReleases @($response))) {
            if($Tag -and $candidate.tag_name -cne $Tag){continue}
            try {
                $package=Get-YueReleasePackage $candidate $Variant
                return [pscustomobject]@{Release=$candidate;Package=$package}
            } catch {if(-not $problem){$problem=$_.Exception.Message}}
            if($AutoFallback -and -not $Tag -and $Variant -like 'cuda*' -and -not $alternative) {
                try {
                    $fallback=Get-YueReleasePackage $candidate 'vulkan'
                    $alternative=[pscustomobject]@{Release=$candidate;Package=$fallback}
                } catch {continue}
            }
        }
    }
    if($alternative){return $alternative}
    throw ("Не найден проверенный стабильный выпуск audio.cpp для Windows x64 ($Variant). "+$problem)
}
function Invoke-YueCliProbe([string]$Executable,[string]$Arguments,[scriptblock]$Pulse,[int]$TimeoutSeconds=45) {
    $started=$false
    $process=New-Object Diagnostics.Process
    $process.StartInfo=New-Object Diagnostics.ProcessStartInfo
    $process.StartInfo.FileName=$Executable
    $process.StartInfo.Arguments=$Arguments
    $process.StartInfo.WorkingDirectory=Split-Path -Parent $Executable
    $process.StartInfo.UseShellExecute=$false;$process.StartInfo.CreateNoWindow=$true
    $process.StartInfo.RedirectStandardOutput=$true;$process.StartInfo.RedirectStandardError=$true
    $process.StartInfo.StandardOutputEncoding=[Text.UTF8Encoding]::new($false)
    $process.StartInfo.StandardErrorEncoding=[Text.UTF8Encoding]::new($false)
    try {
        [void]$process.Start()
        $started=$true
        $out=$process.StandardOutput.ReadToEndAsync();$err=$process.StandardError.ReadToEndAsync()
        $watch=[Diagnostics.Stopwatch]::StartNew()
        while(-not $process.WaitForExit(250)) {
            if($Pulse){[void](& $Pulse)}
            if($watch.Elapsed.TotalSeconds -gt $TimeoutSeconds){throw 'AY2_RUNTIME_PROBE_TIMEOUT: audio.cpp не ответила при проверке устройства.'}
        }
        return @{code=$process.ExitCode;text=$out.Result+"`n"+$err.Result;output=$out.Result;error=$err.Result}
    } finally {
        if($started -and -not $process.HasExited){try{$process.Kill();[void]$process.WaitForExit(5000)}catch{}}
        $process.Dispose()
    }
}
function Get-YueReleasePackage($Release,[string]$Variant) {
    if($Variant -notin @('cpu','vulkan','cuda12.4','cuda13.3')){throw 'Недопустимый вариант сборки.'}
    if(-not (Get-AudioCppStableReleases @($Release))){throw 'Нужен стабильный релиз audio.cpp.'}
    $tag=[string]$Release.tag_name
    $version=$tag -creplace '^v',''
    $binary="audio-v$version-bin-windows-x64-$Variant.zip"
    if($Variant -in @('cpu','vulkan')) {
        $portable="audio-v$version-bin-windows-x64-$Variant-portable.zip"
        if(@($Release.assets | Where-Object name -eq $portable).Count){$binary=$portable}
    }
    $names=@($binary)
    if($Variant -like 'cuda*'){$names+="audio-v$version-cudart-windows-x64-$Variant.zip"}
    $assets=@()
    foreach($name in $names) {
        $matches=@($Release.assets | Where-Object name -eq $name)
        if($matches.Count -ne 1){throw "В последнем релизе нет полного комплекта $Variant. Выберите другой вариант."}
        $a=$matches[0]
        $expectedUrl='https://github.com/0xShug0/audio.cpp/releases/download/'+$tag+'/'+$name
        if([string]$a.name -cne $name -or [string]$a.digest -cnotmatch '^sha256:[a-fA-F0-9]{64}\z' -or [long]$a.size -le 0 -or [string]$a.browser_download_url -cne $expectedUrl){throw "Нет проверяемой официальной контрольной суммы для $name."}
        $assets+= [pscustomobject]@{name=$name;label=$name;url=$expectedUrl;bytes=[long]$a.size;sha256=([string]$a.digest).Substring(7).ToLowerInvariant()}
    }
    [pscustomobject]@{id=$Variant;version=$version;directory="audio.cpp-$version-$Variant";assets=$assets}
}
