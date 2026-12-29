# Windows PowerShell 5.1. Isolated registry and no network, downloads or real user builds.
$ErrorActionPreference='Stop'
$setup=Join-Path $PSScriptRoot '..\ReaStems\setup'
. (Join-Path $setup 'common.ps1')
. (Join-Path $setup 'audio_cpp_runtime.ps1')
$root=Join-Path ([IO.Path]::GetTempPath()) ('ReaStems-Engine-'+[guid]::NewGuid().ToString('N'))
$app=Join-Path $root 'app'
$shared=Join-Path $root 'shared'
$state=Join-Path $root 'state'
function Get-YueHardwareInfo { @{Capability=8.6;Driver=[version]'621.40';HasGpu=$true} }
function Test-ReaStemsRuntime($Runtime,$Catalog) {
    if(-not $Runtime -or $Runtime.name -eq 'audio.cpp-0.9.9-broken-vulkan'){return $false}
    $Runtime | Add-Member NoteProperty devices @(@{index=0;name='Test GPU';pci='0';bytes=1000}) -Force
    return $true
}
function Invoke-Job([string]$op,[string]$backend,[string]$name='') {
    Invoke-ReaStemsEngine @{operation=$op;variant=$backend;directory=$name} $app $state @{}
}
function Add-Build([string]$name){
    $folder=Join-Path $shared "versions\$name"
    Write-AudioCppAtomic (Join-Path $folder 'audiocpp_cli.exe') 'test'
    Write-AudioCppAtomic (Join-Path $folder 'runtime_variant.txt') 'test'
}
try {
    Write-AudioCppAtomic (Join-Path $app 'audio_cpp_root.txt') $shared
    $cuda='audio.cpp-0.9.9-cuda12.4'
    $vk='audio.cpp-0.9.9-vulkan'
    Add-Build $cuda
    Add-Build $vk
    Add-Build 'audio.cpp-0.9.8-cuda13.3'
    Add-Build 'audio.cpp-0.9.10-preview-cuda13.3'
    if (Get-ReaStemsRuntime $shared 'audio.cpp-0.9.10-preview-cuda13.3') {throw 'Accepted local preview'}
    $other=Join-Path $root 'YuE2'
    Set-AudioCppConsumer $shared $other $vk '' $vk
    if((Invoke-Job attach auto).directory -ne $vk){throw 'Shared default not reused'}
    if((Invoke-Job backend cuda).directory -ne $cuda){throw 'Compatible CUDA 12.4 not found'}
    if((Invoke-Job backend cpu).directory -ne $cuda){throw 'CPU should reuse the current build'}
    if((Read-ReaStemsRuntimeName $app 'backend') -ne 'cpu'){throw 'CPU preference not persisted'}
    if((Invoke-Job rollback auto).directory -ne $vk){throw 'Rollback failed'}
    if((Invoke-Job use auto $cuda).directory -ne $cuda){throw 'Explicit selection failed'}
    Add-Build 'audio.cpp-0.9.9-broken-vulkan'
    $refused=$false
    try { Invoke-Job use auto 'audio.cpp-0.9.9-broken-vulkan' } catch { $refused=$true }
    if(-not $refused -or (Read-ReaStemsRuntimeName $app) -ne $cuda){throw 'Invalid build changed pointer'}
    if((Read-ReaStemsRuntimeName $other) -ne $vk){throw 'Changed another consumer'}
    $preview=Invoke-Job cleanup-preview auto
    if($preview.cleanup.directory -contains $cuda -or $preview.cleanup.directory -contains $vk){throw 'Protected build listed'}
    if(Get-ReaStemsRuntime $shared 'audio.cpp-0.9.8-cuda13.3'){throw 'Accepted obsolete release'}
    function Invoke-RestMethod {
        $failure=[Exception]::new('Forbidden')
        $failure | Add-Member NoteProperty Response ([pscustomobject]@{StatusCode=403})
        throw $failure
    }
    $list=Invoke-Job list cpu
    if ($list.releases.Count -ne 1 -or $list.message -notmatch '403') {throw 'No 403 list notice'}
    $check=Invoke-Job check cuda12.4
    if ($check.latest -or $check.message -notmatch '403' -or $check.message -match 'актуальн'){throw 'False latest status'}
    $check=Invoke-Job check cpu
    if ($check.latest.version -ne '0.9.9' -or $check.message -notmatch '403'){throw 'Fallback unavailable'}
    $newer='audio.cpp-0.9.11-cuda12.4'
    Add-Build $newer
    [void](Invoke-Job use auto $newer)
    $install=Invoke-Job install auto
    if ($install.message -notmatch '403' -or (Read-ReaStemsRuntimeName $app) -ne $newer) {throw 'Unrequested downgrade'}
    'Engine selection, sharing, CPU, rollback, failed probe, cleanup, 403 notices and downgrade guard OK'
} finally {
    $abs=[IO.Path]::GetFullPath($root)
    if([IO.Path]::GetDirectoryName($abs) -eq [IO.Path]::GetTempPath().TrimEnd('\') -and [IO.Path]::GetFileName($abs) -match '^ReaStems-Engine-[0-9a-f]{32}$'){
        Remove-Item -LiteralPath $abs -Recurse -Force
    }
}
