# Offline counter tests with the audio.cpp 0.9.9 --log format.
$ErrorActionPreference='Stop'
. (Join-Path $PSScriptRoot '..\ReaStems\setup\download_progress.ps1')
foreach ($pair in @(@(176400,1),@(176401,2),@(264600,2),@(264601,3),@(1173442,13))) {
    $counter=New-SeparationCounter 'deformer' $pair[0] 44100
    if ($counter.count -ne $pair[1]) { throw "Wrong DeFormer window count for $($pair[0]) frames" }
}
Update-SeparationCounter $counter '[TIMING ts=20261227-172918] deformer.stft_ms 33'
Update-SeparationCounter $counter '[TIMING ts=20261227-172921] deformer.graph_ms 2800.001'
Update-SeparationCounter $counter '[TIMING ts=20261227-172921] deformer.istft_ms 106.4789'
if ($counter.completed -ne 1) { throw 'Counted extra operations' }
foreach ($family in 'bs_roformer','mel_band_roformer') {
    $counter=New-SeparationCounter $family 0 0
    Update-SeparationCounter $counter "[TRACE ts=20261227-163132] $family.session.step 88200"
    Update-SeparationCounter $counter "[TRACE ts=20261227-163132] $family.session.frames 264600"
    if ($counter.count -ne 3) { throw 'RoFormer expected 3 windows' }
    foreach ($n in 1..3) {
        Update-SeparationCounter $counter "[TIMING ts=20261227-163132] $family.istft_ms 18.393"
        if ($counter.completed -ne $n) { throw 'Wrong RoFormer counter' }
    }
    Update-SeparationCounter $counter "[TIMING ts=20261227-163132] $family.istft_ms 18.393"
    if ($counter.count -ne 0) { throw 'Inconsistent counters must hide the percentage' }
}
$counter=New-SeparationCounter 'htdemucs' 100000 44100
Update-SeparationCounter $counter '[TIMING ts=20261227-163132] htdemucs.graph.total_ms 872'
if ($counter.count -or $counter.completed) { throw 'HTDemucs should stay indeterminate' }
$counter=New-SeparationCounter 'mdx23c_drumsep' 0 0
Update-SeparationCounter $counter '[stems] segment 1/23'
if ($counter.count -ne 23 -or $counter.completed -ne 0) { throw 'First segment not started' }
Update-SeparationCounter $counter '[stems] segment 16/23'
Update-SeparationCounter $counter '[stems] segment 24/23'
if ($counter.completed -ne 15) { throw 'DrumSep must count completed segments' }
$counter=New-SeparationCounter 'uvr_deecho_dereverb' 0 0
Update-SeparationCounter $counter '[stems] segment 2/5'
if ($counter.count -ne 5 -or $counter.completed -ne 1) {throw 'Expected stems.cpp segments for cleanup too'}
'DeFormer, RoFormer, HTDemucs, DrumSep and cleanup counters OK'
