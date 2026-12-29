# Ai YuE2 2.0.0. Shared path and bounded HTTPS transfer primitives (Windows PS 5.1).
function Assert-AiYuE2OrdinaryPath([string]$Path) {
    if([string]::IsNullOrWhiteSpace($Path)) {throw 'AY2_PATH: empty path.'}
    $full=[IO.Path]::GetFullPath($Path)
    if($full.Substring([IO.Path]::GetPathRoot($full).Length).Contains(':')) {throw 'AY2_PATH: alternate data streams are not allowed.'}
    for($current=$full;$current;$current=Split-Path -Parent $current) {
        try {$attributes=[IO.File]::GetAttributes($current)}
        catch [IO.FileNotFoundException] {continue}
        catch [IO.DirectoryNotFoundException] {continue}
        if($attributes -band [IO.FileAttributes]::ReparsePoint) {throw "AY2_PATH: linked files or folders are not supported: $current"}
    }
}
function Resolve-AiYuE2ChildPath([string]$Root,[string]$Path) {
    $base=[IO.Path]::GetFullPath($Root).TrimEnd('\')
    $full=[IO.Path]::GetFullPath($Path)
    if(-not $full.StartsWith($base+'\',[StringComparison]::OrdinalIgnoreCase)) {throw 'AY2_PATH: file escapes its store.'}
    Assert-AiYuE2OrdinaryPath $full
    return $full
}
function Assert-AiYuE2HttpsUri([Uri]$Uri) {
    if(-not $Uri.IsAbsoluteUri -or $Uri.Scheme -cne 'https' -or $Uri.UserInfo) {throw 'AY2_DOWNLOAD: only HTTPS URLs without embedded credentials are allowed.'}
}
function Invoke-AiYuE2TransferPulse([scriptblock]$Pulse) {if($Pulse) {[void](& $Pulse)}}
function Open-AiYuE2DownloadResponse([Uri]$Uri,[long]$Offset,[scriptblock]$Pulse) {
    Assert-AiYuE2HttpsUri $Uri
    $request=[Net.HttpWebRequest]::Create($Uri)
    $request.AllowAutoRedirect=$false
    $request.Timeout=30000;$request.ReadWriteTimeout=180000
    $request.UserAgent='Ai-YuE2/2.0.0';$request.Headers['Accept-Encoding']='identity'
    if($Uri.Host -eq 'api.github.com') { $request.Accept='application/octet-stream' }
    if($Offset -gt 0) {$request.AddRange($Offset)}
    $pending=$null;$returned=$false
    try {
        $pending=$request.BeginGetResponse($null,$null)
        $timer=[Diagnostics.Stopwatch]::StartNew()
        while(-not $pending.AsyncWaitHandle.WaitOne(250)) {
            Invoke-AiYuE2TransferPulse $Pulse
            if($timer.ElapsedMilliseconds -gt 30000) {throw 'HTTPS response timed out.'}
        }
        Invoke-AiYuE2TransferPulse $Pulse
        $response=$request.EndGetResponse($pending)
        $returned=$true
        return @{Response=$response;Request=$request}
    } finally {
        if(-not $returned) {$request.Abort()}
        if($pending) {$pending.AsyncWaitHandle.Close()}
    }
}
function Receive-AiYuE2HttpsFile {
    param([string]$Url,[string]$Path,[long]$ExpectedBytes,[scriptblock]$Pulse,
        [ValidateRange(1,6)][int]$Attempts=5)
    if($ExpectedBytes -le 0 -or $ExpectedBytes -gt 1TB) {throw 'AY2_DOWNLOAD: invalid expected file size.'}
    $initial=[Uri]$Url;Assert-AiYuE2HttpsUri $initial
    Assert-AiYuE2OrdinaryPath $Path
    [void][IO.Directory]::CreateDirectory((Split-Path -Parent ([IO.Path]::GetFullPath($Path))))
    # Do not depend on curl versions: streaming limits apply even without Content-Length.
    [Net.ServicePointManager]::SecurityProtocol=[Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
    for($attempt=1;$attempt -le $Attempts;$attempt++) {
        $opened=$null;$input=$null;$output=$null
        try {
            Invoke-AiYuE2TransferPulse $Pulse
            Assert-AiYuE2OrdinaryPath $Path
            $have=if([IO.File]::Exists($Path)){[long](Get-Item -LiteralPath $Path).Length}else{0L}
            if($have -gt $ExpectedBytes) {throw 'AY2_DOWNLOAD: partial file exceeds expected size; preserve and inspect it.'}
            if($have -eq $ExpectedBytes) {return} # Caller still verifies SHA-256.
            $uri=$initial
            for($redirects=0;;$redirects++) {
                if($redirects -gt 10) {throw 'AY2_DOWNLOAD: too many redirects.'}
                Assert-AiYuE2HttpsUri $uri
                $opened=Open-AiYuE2DownloadResponse $uri $have $Pulse
                $response=$opened.Response;$status=[int]$response.StatusCode
                if($status -notin @(301,302,303,307,308)) {break}
                try {
                    $location=[string]$response.Headers['Location']
                    if(-not $location) {throw 'AY2_DOWNLOAD: redirect has no target.'}
                    $uri=[Uri]::new($uri,$location);Assert-AiYuE2HttpsUri $uri
                } finally {$response.Close();$opened.Request.Abort();$opened=$null}
            }
            $rangeRemaining=-1L
            if($status -eq 206) {
                $range=[string]$response.Headers['Content-Range']
                if($range -notmatch '^bytes (\d+)-(\d+)/(\d+)$') {throw 'AY2_DOWNLOAD: missing or invalid Content-Range.'}
                $start=[long]$Matches[1];$end=[long]$Matches[2];$total=[long]$Matches[3]
                if($start -ne $have -or $end -lt $start -or $end -ge $total -or $total -ne $ExpectedBytes) {throw 'AY2_DOWNLOAD: response range disagrees with expected file.'}
                if($response.ContentLength -ge 0 -and $response.ContentLength -ne $end-$start+1) {throw 'AY2_DOWNLOAD: response length disagrees with Content-Range.'}
                $rangeRemaining=$end-$start+1
            } elseif($status -eq 200) {$have=0L} # Server ignored Range: restart, never append a full response.
            else {throw "HTTPS download returned status $status."}
            if($response.ContentLength -gt $ExpectedBytes-$have) {throw 'AY2_DOWNLOAD: server response exceeds expected file size.'}
            $input=$response.GetResponseStream()
            Assert-AiYuE2OrdinaryPath $Path
            $output=[IO.File]::Open($Path,[IO.FileMode]::OpenOrCreate,[IO.FileAccess]::Write,[IO.FileShare]::Read)
            $output.SetLength($have);$output.Position=$have
            $buffer=New-Object byte[] (1MB)
            while($true) {
                Invoke-AiYuE2TransferPulse $Pulse
                $remaining=$ExpectedBytes-$have
                if($rangeRemaining -ge 0) {$remaining=[Math]::Min($remaining,$rangeRemaining)}
                $count=[int][Math]::Min([long]$buffer.Length,$remaining+1L)
                $read=$input.BeginRead($buffer,0,$count,$null,$null)
                try {
                    $timer=[Diagnostics.Stopwatch]::StartNew()
                    while(-not $read.AsyncWaitHandle.WaitOne(250)) {
                        Invoke-AiYuE2TransferPulse $Pulse
                        if($timer.ElapsedMilliseconds -gt 180000) {throw 'HTTPS transfer stalled.'}
                    }
                    $received=$input.EndRead($read)
                } catch {$opened.Request.Abort();throw}
                finally {$read.AsyncWaitHandle.Close()}
                if($received -eq 0) {break}
                if($received -gt $ExpectedBytes-$have) {throw 'AY2_DOWNLOAD: received data exceeds expected file size.'}
                if($rangeRemaining -ge 0 -and $received -gt $rangeRemaining) {throw 'AY2_DOWNLOAD: received data exceeds declared response range.'}
                $output.Write($buffer,0,$received);$have+=$received
                if($rangeRemaining -ge 0) {$rangeRemaining-=$received}
            }
            $output.Flush($true)
            if($have -ne $ExpectedBytes) {throw 'HTTPS transfer ended early; partial file retained for resume.'}
            return
        } catch {
            $permanent=$_.Exception.Message -match '^(AY2_PATH:|AY2_DOWNLOAD:|AIWIST_(?:JOB|SETUP)_CANCELLED$)'
            if($permanent -or $attempt -eq $Attempts -or (Test-ReaStemsForbidden $_.Exception)) {throw}
            # Dispose before waiting/retrying; no network stream survives cancellation.
        } finally {
            if($output) {$output.Dispose()}
            if($opened) {$opened.Request.Abort();$opened.Response.Close()}
            if($input) {$input.Dispose()}
        }
        for($pause=0;$pause -lt 30;$pause++) {Invoke-AiYuE2TransferPulse $Pulse;[Threading.Thread]::Sleep(100)}
    }
}
