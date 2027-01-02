# Windows PowerShell 5.1. Real components, isolated state. Internet only with -Online.
param([string]$App=(Join-Path $PSScriptRoot '..\ReaStems'), [switch]$Online,
      [string]$TestRoot=(Join-Path ([IO.Path]::GetTempPath()) ('ReaStems-test-'+[guid]::NewGuid().ToString('N'))))
$ErrorActionPreference='Stop'
$ProgressPreference='SilentlyContinue'
$setup=Join-Path $App 'setup'
foreach($lib in 'common','native_process','download_progress','verified_download','audio_cpp_runtime','drumsep','drum_runtime'){
    . (Join-Path $setup ($lib+'.ps1'))
}
$catalog=Read-AitJson (Join-Path $App 'models_catalog.json')
$known=$catalog.drum_runtime
Assert-DrumSpec $known
function Expect-Error([scriptblock]$Block){
    try{& $Block | Out-Null}catch{return}
    throw 'Unsafe or incompatible update was accepted'
}
function Mock-Release {
    $assets=@(foreach($a in $known.archives){
        [pscustomobject]@{name=$a.file;browser_download_url=$a.url;size=$a.bytes;state='uploaded';digest=('sha256:'+$a.sha256)}
    })
    return [pscustomobject]@{draft=$false;prerelease=$false;tag_name=('v'+$known.version);assets=$assets}
}
$release=Mock-Release
$pkg=Get-DrumRelease $release
if($pkg.archives.Count -ne 2 -or $pkg.version -ne $known.version){throw 'Wrong stable package'}
foreach($change in @(
    {$release.prerelease=$true},
    {$release.draft=$true},
    {$release.tag_name='v0.1.10-rc1'},
    {$release.tag_name='v1.2.3/../'},
    {$release.assets=$release.assets[0]},
    {$release.assets[0].digest=''},
    {$release.assets[1].browser_download_url='https://invalid.example/file'},
    {$release.assets[1].size=0}
)){
    $release=Mock-Release
    & $change
    Expect-Error { Get-DrumRelease $release }
}
foreach($bad in '../stems.dll','folder/bad.dll','unrelated.exe','xy.dll:foo','C:\bin\stems.dll'){
    if(Test-DrumFileName $bad){throw 'Unexpected file name'}
}
'Release metadata and archive name checks OK'
# Hold a file across the first rename. Release it exactly on retry.
& {
    $fixture=[IO.Directory]::CreateDirectory((Join-Path ([IO.Path]::GetTempPath()) ('ReaStems-move-'+[guid]::NewGuid().ToString('N'))))
    $source=Join-Path $fixture.FullName 'staging'
    $dest=Join-Path $fixture.FullName 'active'
    $file=[IO.File]::Create((Join-Path ([IO.Directory]::CreateDirectory($source)).FullName 'probe.txt'))
    try{
        function Start-Sleep([int]$Milliseconds) { $file.Dispose() }
        Move-StemsRuntimeFolder $source $dest
        if(-not [IO.File]::Exists((Join-Path $dest 'probe.txt'))){throw 'Runtime rename failed'}
        [void][IO.Directory]::CreateDirectory($source)
        Expect-Error { Move-StemsRuntimeFolder $source $dest }
        if(-not [IO.File]::Exists((Join-Path $dest 'probe.txt'))){throw 'Overwrote active directory'}
    }finally{
        $file.Dispose()
        $fixture.Delete($true)
    }
}
'Runtime folder lock and destination conflict OK'
if(-not $Online){return}

$root=[IO.Path]::GetFullPath($TestRoot)
if([IO.Path]::GetFileName($root) -notlike 'ReaStems-test-*' -or (Test-Path -LiteralPath (Join-Path $root 'runtime\stems-current.json'))){
    throw 'Select a fresh isolated ReaStems-test-* directory.'
}
$id=[guid]::NewGuid().ToString('N')
$work=Join-Path $root "stems_jobs\$id"
[void][IO.Directory]::CreateDirectory($work)
$env:AIT2_JOB_ID=$id
$env:AIT2_JOB_DIR=$work
$env:AIT2_CANCEL=Join-Path $work 'cancel.request'
$env:AIT2_STATUS=Join-Path $work 'status.json'
$script:DownloadRepairFiles=@{}
$script:DownloadDeadline=[datetime]::UtcNow.AddMinutes(10)
$script:DownloadDone=0L
$script:DownloadTotal=0L
[Net.ServicePointManager]::SecurityProtocol=[Net.SecurityProtocolType]::Tls12
# 0.1.9 is a prerelease. It is an isolated old installation fixture, never a
# candidate for the production updater. Pin the two historical artifacts.
$old=[pscustomobject]@{version='0.1.9';root='runtime/stems-v0.1.9';file='stems-split.exe';files=@()
    archives=@(
        Get-DrumArchive '0.1.9' 'core' 4532625 '8ff6cd5c6ef53b08a367eef4f6388f40ea13b1b51124d299e89da91013f747f4'
        Get-DrumArchive '0.1.9' 'vulkan' 12477415 '1812d821c3eb525fbc3b364912098459564201b27b5c175692320a51b19e6713'
    )}
Install-DrumRuntime $old
Write-AitJson (Join-Path $root 'runtime\stems-current.json') @{schema=1;current=$old;previous=$null}
# Simulate a script released before the latest ZIPs existed.
$catalog.drum_runtime=$old
$current=Join-Path $root 'runtime\stems-current.json'
$prior=(Get-FileHash -LiteralPath $current).Hash
$check=Invoke-DrumEngine @{operation='check'}
if(-not $check.latest.available -or (Get-FileHash -LiteralPath $current).Hash -ne $prior){throw 'Check changed active build'}
$ver=$check.latest.version
"Found $ver without switching"
Expect-Error { Invoke-DrumEngine @{operation='install';runtime_version='0.1.8'} }
if((Get-FileHash -LiteralPath $current).Hash -ne $prior){throw 'Unexpected version installed'}
$update=Invoke-DrumEngine @{operation='install';runtime_version=$ver}
$selected=Read-DrumState
if($selected.current.version -ne $ver -or $selected.previous.version -ne $old.version){throw 'Wrong active build'}
"Activated $ver in $root"
function Request-DrumRelease { throw 'Unexpected network request during rollback' }
$restored=Invoke-DrumEngine @{operation='rollback'}
if((Read-DrumState).current.version -ne $old.version){throw 'Could not roll back'}
$again=Invoke-DrumEngine @{operation='rollback'}
if((Read-DrumState).current.version -ne $ver){throw 'Could not restore the newer build'}
'Offline rollback and reactivation OK'
