# Shared hardware detection for the installer and audio.cpp updater (PowerShell 5.1).
function Invoke-YueNvidiaQuery([string]$Path, [string]$Fields) {
    $process = New-Object Diagnostics.Process
    $process.StartInfo = New-Object Diagnostics.ProcessStartInfo
    $process.StartInfo.FileName = $Path
    $process.StartInfo.Arguments = "--query-gpu=$Fields --format=csv,noheader,nounits"
    $process.StartInfo.UseShellExecute = $false
    $process.StartInfo.CreateNoWindow = $true
    $process.StartInfo.RedirectStandardOutput = $true
    $process.StartInfo.RedirectStandardError = $true
    try {
        [void]$process.Start()
        $output = $process.StandardOutput.ReadToEndAsync()
        $errors = $process.StandardError.ReadToEndAsync()
        if (-not $process.WaitForExit(5000)) { $process.Kill(); return @() }
        if ($process.ExitCode -ne 0) { return @() }
        return @($output.Result -split '[\r\n]+' | Where-Object { $_.Trim() })
    } catch { return @() }
    finally { $process.Dispose() }
}

function Get-YueCudaDevices {
    # Load only the system driver, not an untrusted DLL next to the installer.
    if (-not (Test-Path -LiteralPath (Join-Path $env:SystemRoot 'System32\nvcuda.dll'))) { return @() }
    try {
        if (-not ('Aiwist.CudaProbe' -as [type])) {
            Add-Type -TypeDefinition @'
using System;
using System.Text;
using System.Runtime.InteropServices;
namespace Aiwist {
 public static class CudaProbe {
  [DllImport("nvcuda.dll", CallingConvention=CallingConvention.Winapi)]
  [DefaultDllImportSearchPaths(DllImportSearchPath.System32)] public static extern int cuInit(uint flags);
  [DllImport("nvcuda.dll", CallingConvention=CallingConvention.Winapi)]
  [DefaultDllImportSearchPaths(DllImportSearchPath.System32)] public static extern int cuDeviceGetCount(out int count);
  [DllImport("nvcuda.dll", CallingConvention=CallingConvention.Winapi)]
  [DefaultDllImportSearchPaths(DllImportSearchPath.System32)] public static extern int cuDeviceGet(out int device, int ordinal);
  [DllImport("nvcuda.dll", CallingConvention=CallingConvention.Winapi, CharSet=CharSet.Ansi)]
  [DefaultDllImportSearchPaths(DllImportSearchPath.System32)] public static extern int cuDeviceGetName(StringBuilder name, int length, int device);
  [DllImport("nvcuda.dll", CallingConvention=CallingConvention.Winapi)]
  [DefaultDllImportSearchPaths(DllImportSearchPath.System32)] public static extern int cuDeviceComputeCapability(out int major, out int minor, int device);
 }
}
'@ -ErrorAction Stop
        }
        if ([Aiwist.CudaProbe]::cuInit(0) -ne 0) { return @() }
        $count = 0
        if ([Aiwist.CudaProbe]::cuDeviceGetCount([ref]$count) -ne 0) { return @() }
        for ($i=0; $i -lt $count; $i++) {
            $device=0; $major=0; $minor=0
            $name=New-Object Text.StringBuilder 256
            if ([Aiwist.CudaProbe]::cuDeviceGet([ref]$device,$i) -eq 0 -and
                [Aiwist.CudaProbe]::cuDeviceGetName($name,256,$device) -eq 0 -and
                [Aiwist.CudaProbe]::cuDeviceComputeCapability([ref]$major,[ref]$minor,$device) -eq 0) {
                [pscustomobject]@{ Name=$name.ToString(); Capability=($major + $minor / 10.0) }
            }
        }
    } catch { return @() }
}

function Get-YueHardwareInfo {
    $cards=@(); $diagnostics=New-Object 'Collections.Generic.List[string]'
    try {
        $cards=@(Get-CimInstance Win32_VideoController -ErrorAction Stop |
            Where-Object { $_.Name -and $_.Name -notmatch 'Microsoft Basic|Remote Display|Virtual Display' })
    } catch { $diagnostics.Add('Windows не сообщил список видеоадаптеров.') }
    $names=@($cards | ForEach-Object { [string]$_.Name })
    # Registry is an inventory fallback only: stale registry cards must not enable CUDA.
    if (-not $names.Count) {
        try {
            $classRoot='HKLM:\SYSTEM\CurrentControlSet\Control\Class\{4d36e968-e325-11ce-bfc1-08002be10318}'
            $names=@(Get-ChildItem -LiteralPath $classRoot -ErrorAction Stop | ForEach-Object {
                $p=Get-ItemProperty -LiteralPath $_.PSPath -ErrorAction SilentlyContinue
                if ($p.DriverDesc -and $p.DriverDesc -notmatch 'Microsoft Basic|Remote|Virtual') { [string]$p.DriverDesc }
            } | Select-Object -Unique)
        } catch { $diagnostics.Add('Резервный список видеоадаптеров недоступен.') }
    }
    $nvidiaCards=New-Object 'Collections.Generic.List[object]'
    $command=Get-Command nvidia-smi.exe -ErrorAction SilentlyContinue
    $paths=@()
    if ($command -and $command.Source) { $paths += [string]$command.Source }
    $paths += Join-Path $env:SystemRoot 'System32\nvidia-smi.exe'
    if ($env:ProgramFiles) { $paths += Join-Path $env:ProgramFiles 'NVIDIA Corporation\NVSMI\nvidia-smi.exe' }
    foreach ($path in @($paths | Select-Object -Unique)) {
        if (-not (Test-Path -LiteralPath $path -PathType Leaf)) { continue }
        $rows=@(Invoke-YueNvidiaQuery $path 'name,driver_version,compute_cap')
        if (-not $rows.Count) {
            # Old drivers may reject compute_cap, but still return name and driver.
            $diagnostics.Add('nvidia-smi: полный запрос не выполнен; проверяем имя и драйвер отдельно.')
            $rows=@(Invoke-YueNvidiaQuery $path 'name,driver_version')
        }
        foreach ($row in $rows) {
            $parts=@($row -split ',' | ForEach-Object { $_.Trim() })
            if ($parts.Count -lt 2 -or $parts[0] -notmatch 'NVIDIA') { continue }
            $driver=$null; $cap=$null; $value=0.0
            try { $driver=[version]$parts[1] } catch {}
            if ($parts.Count -ge 3 -and [double]::TryParse($parts[2],
                [Globalization.NumberStyles]::Float,[Globalization.CultureInfo]::InvariantCulture,[ref]$value) -and $value -gt 0) { $cap=$value }
            $nvidiaCards.Add([pscustomobject]@{ Name=$parts[0]; Driver=$driver; Capability=$cap })
        }
        if ($nvidiaCards.Count) { break }
    }
    if (-not $nvidiaCards.Count -or @($nvidiaCards | Where-Object { $null -eq $_.Capability }).Count) {
        foreach ($cuda in @(Get-YueCudaDevices)) {
            $matched=@($nvidiaCards | Where-Object { $_.Name -eq $cuda.Name })
            if ($matched.Count) { foreach ($card in $matched) { $card.Capability=$cuda.Capability } }
            else { $nvidiaCards.Add([pscustomobject]@{ Name=$cuda.Name; Driver=$null; Capability=$cuda.Capability }) }
        }
    }
    foreach ($card in $nvidiaCards) {
        if ($null -eq $card.Driver) {
            # NVIDIA Windows driver 32.0.15.7688 corresponds to release 576.88.
            $windowsCard=@($cards | Where-Object { $_.Name -eq $card.Name } | Select-Object -First 1)
            if ($windowsCard.Count) {
                $v=$null
                try { $v=[version]$windowsCard[0].DriverVersion } catch {}
                if ($v -and $v.Build -ge 10 -and $v.Build -le 99 -and $v.Revision -ge 0) {
                    $card.Driver=[version]('{0}.{1}' -f (($v.Build % 10)*100 + [math]::Floor($v.Revision/100)),($v.Revision % 100))
                }
            }
        }
    }
    $selected=@($nvidiaCards | Sort-Object @{Expression={ $null -ne $_.Capability -and $null -ne $_.Driver };Descending=$true},
        @{Expression={ $_.Capability };Descending=$true} | Select-Object -First 1)
    $gpu=if ($selected.Count) { $selected[0] } else { $null }
    if ($gpu) { $names=@($names + @($nvidiaCards | ForEach-Object { $_.Name }) | Select-Object -Unique) }
    if (@($names | Where-Object { $_ -match 'NVIDIA' }).Count -and
        (-not $gpu -or $null -eq $gpu.Capability -or $null -eq $gpu.Driver)) {
        $diagnostics.Add('NVIDIA обнаружена, но её параметры CUDA не определены полностью. Автовыбор использует Vulkan.')
    }
    [pscustomobject]@{ Name=($names -join ', '); HasGpu=($names.Count -gt 0);
        Driver=if ($gpu) { $gpu.Driver } else { $null };
        DriverText=if ($gpu -and $gpu.Driver) { $gpu.Driver.ToString() } else { '' };
        Capability=if ($gpu) { $gpu.Capability } else { $null };
        Diagnostics=@($diagnostics); NvidiaCards=@($nvidiaCards.ToArray()) }
}
