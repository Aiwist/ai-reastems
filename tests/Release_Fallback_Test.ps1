# Windows PowerShell 5.1. No network calls, real engine, user builds or projects.
$ErrorActionPreference='Stop'
$setup=Join-Path $PSScriptRoot '..\ReaStems\setup'
. (Join-Path $setup 'common.ps1')
. (Join-Path $setup 'verified_download.ps1')
. (Join-Path $setup 'audio_cpp_runtime.ps1')
function Write-AitEvent {}
function Get-YueHardwareInfo { @{Capability=8.6;Driver=[version]'621.40';HasGpu=$true} }
function Deny-Request([int]$Status) {
    $errorResponse = [Exception]::new('Access denied')
    $errorResponse | Add-Member NoteProperty Response ([pscustomobject]@{StatusCode=$Status})
    throw [Exception]::new('Wrapper', $errorResponse)
}
function Expect-Failure([scriptblock]$Action, [string]$Pattern) {
    try { & $Action | Out-Null } catch { if ($_.Exception.Message -notmatch $Pattern) { throw }; return }
    throw "Expected error matching $Pattern"
}
$script:requests=@()
$script:status=403
$script:stable=Get-ReaStemsPinnedRelease
$script:preview=[pscustomobject]@{tag_name='v0.9.10-Preview';prerelease=$false;draft=$false}
function Invoke-RestMethod($Uri,$Headers,$TimeoutSec) {
    $script:requests+=$Uri
    if($script:status){ Deny-Request $script:status }
    if ($Uri -like '*/latest') { return $script:preview }
    return @($script:preview, $script:stable)
}
$hw=Get-YueHardwareInfo
foreach ($variant in 'cpu','vulkan','cuda12.4','cuda13.3') {
    $script:requests=@()
    $pkg=Get-ReaStemsRelease $variant '' $hw
    $needed=if($variant -like 'cuda*'){2}else{1}
    if($script:requests.Count -ne 1 -or $pkg.assets.Count -ne $needed -or -not $pkg.fallback -or
       $pkg.version -ne '0.9.9' -or $pkg.id -ne $variant){ throw "Wrong fallback $variant" }
}
if ((Get-ReaStemsRelease auto '0.9.9' $hw).id -ne 'cuda13.3'){throw 'Auto variant lost'}
$list=@(Get-ReaStemsReleases 'cpu')
if ($list.Count -ne 1 -or -not $list[0].fallback -or $list[0].version -ne '0.9.9'){throw 'Wrong manual list'}
Expect-Failure {Get-ReaStemsRelease cpu '0.9.11' $hw} '403'
$script:requests=@()
Expect-Failure {Get-ReaStemsRelease cpu 'v0.9.10-preview' $hw} 'тег'
if($script:requests.Count){throw 'Preview was requested'}
foreach ($code in 404,429,500) {
    $script:status=$code
    Expect-Failure {Get-ReaStemsRelease cpu '' $hw} 'Wrapper'
}
if (Test-ReaStemsForbidden ([Exception]::new('403'))){throw 'Matched message instead of HTTP status'}
$script:requests=@()
$script:status=0
$pkg=Get-ReaStemsRelease cpu '' $hw
if ($pkg.fallback -or $script:requests.Count -ne 2 -or $pkg.version -ne '0.9.9'){throw 'Wrong primary release'}
$hotfix=@{tag_name='v0.9.9-mr3-acemusic'}
$versions=@(Get-AudioCppStableReleases @($script:preview,$hotfix,@{tag_name='v0.9.11';name='Preview 2'},
    @{tag_name='v0.9.12';prerelease=$true},@{tag_name='v0.9.13';draft=$true}))
if($versions.Count -ne 1 -or $versions[0].tag_name -ne $hotfix.tag_name){throw 'Wrong stable releases'}
$broken=Get-ReaStemsPinnedRelease
$broken.assets[0].digest='sha256:invalid'
Expect-Failure {Get-YueReleasePackage $broken 'cpu'} 'контрольной'
$script:stable.assets[0] | Add-Member NoteProperty id 123
$asset=(Get-YueReleasePackage $script:stable cpu).assets[0]
if ($asset.apiUrl -cne 'https://api.github.com/repos/0xShug0/audio.cpp/releases/assets/123'){throw 'Wrong API asset URL'}
$script:urls=@()
function Open-AiYuE2DownloadResponse($Uri,$Offset,$Pulse) {
    $script:urls+=$Uri.AbsoluteUri
    Deny-Request 403
}
$archive=Join-Path ([IO.Path]::GetTempPath()) ([guid]::NewGuid().ToString('N')+'.zip')
Expect-Failure {Receive-ReaStemsRuntimeArchive $asset $archive 0 $asset.bytes ([datetime]::UtcNow.AddMinutes(1))} 'Wrapper'
if($script:urls.Count -ne 2 -or $script:urls[0] -ne $asset.url -or $script:urls[1] -ne $asset.apiUrl) {throw 'Retry cycle or wrong order'}
'Release API, 403 fallback, manual variants, stable tags, SHA-256 and ZIP fallback OK'
