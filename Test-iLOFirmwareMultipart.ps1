#Requires -Version 7.0
<#
.SYNOPSIS
    Analysiert einen HPE HttpPushUri-Multipart-Request ausschliesslich lokal.
.DESCRIPTION
    Kein Netzwerk, keine Credentials, keine Redfish-Session, kein POST.
    Verwendet einen synthetischen Session-Key und die exportierte Firmwaredatei.
    Erstellt fuer eine Section einen echten .NET-Multipart-Body im Speicher,
    prueft die Part-Reihenfolge, Header, Boundary und Nutzdaten-Hash.
    Optional wird der Body als lokale Binaerdatei gespeichert (enthaelt
    Firmwaredaten und ausschliesslich den synthetischen Testtoken).
.PARAMETER ExportResult
    Verifiziertes Ergebnis von Export-iLOFirmwareImage.
.PARAMETER UploadStrategy
    RAW_BIN_SINGLE (Standard) sendet die komplette Datei als Section 0.
    SIGNED_COMPONENT_CHUNKED nutzt 32-MiB-Abschnitte (nur lokale Simulation).
.PARAMETER SectionNumber
    Nullbasierter Index, Standard 0.
.PARAMETER OutputDirectory
    Optionaler Ordner fuer lokale Diagnoseartefakte.
.PARAMETER SaveBody
    Speichert den synthetischen Multipart-Body lokal.
.PARAMETER ETagFieldName
    ETag (Standard) oder UploadCurrentEtag fuer einen Vergleich ohne Netzwerk.
.EXAMPLE
    $d = .\Test-iLOFirmwareMultipart.ps1 -ExportResult $ExportResult -SectionNumber 0
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory)] [ValidateNotNull()] [psobject]$ExportResult,
    [Parameter()] [ValidateRange(0, 100000)] [int]$SectionNumber = 0,
    [Parameter()] [ValidateSet('RAW_BIN_SINGLE','SIGNED_COMPONENT_CHUNKED')] [string]$UploadStrategy = 'RAW_BIN_SINGLE',
    [Parameter()] [ValidateSet('ETag','UploadCurrentEtag')] [string]$ETagFieldName = 'ETag',
    [Parameter()] [string]$OutputDirectory = '.\logs',
    [Parameter()] [switch]$SaveBody,
    [Parameter()] [switch]$CompareCurl
)
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$required = @('ExportVerified','ImageHashVerified','ImageSizeVerified','ExportPath',
    'FirmwareImageFile','ExpectedImageSHA256','ExportedImageSHA256','ExportedImageSizeBytes')
foreach ($key in $required) {
    if ($ExportResult.PSObject.Properties.Name -notcontains $key) {
        throw "ExportResult: Eigenschaft '$key' fehlt."
    }
}
if (-not [bool]$ExportResult.ExportVerified -or
    -not [bool]$ExportResult.ImageHashVerified -or
    -not [bool]$ExportResult.ImageSizeVerified) {
    throw 'ExportResult ist nicht vollstaendig verifiziert.'
}
$path = [string]$ExportResult.ExportPath
if (-not [System.IO.File]::Exists($path)) { throw "Firmwaredatei fehlt: $path" }
$path = (Resolve-Path -LiteralPath $path).Path
$name = [string]$ExportResult.FirmwareImageFile
if ([string]::IsNullOrWhiteSpace($name) -or
    -not [System.IO.Path]::GetFileName($path).Equals($name,[System.StringComparison]::OrdinalIgnoreCase)) {
    throw 'Dateiname entspricht nicht ExportResult.'
}
$info = [System.IO.FileInfo]::new($path)
if ($info.Length -ne [long]$ExportResult.ExportedImageSizeBytes) {
    throw 'Dateigroesse entspricht nicht ExportResult.'
}
$expected = ([string]$ExportResult.ExpectedImageSHA256).Trim().ToUpperInvariant()
$exported = ([string]$ExportResult.ExportedImageSHA256).Trim().ToUpperInvariant()
$actual = (Get-FileHash -LiteralPath $path -Algorithm SHA256).Hash.ToUpperInvariant()
if ($expected -notmatch '^[A-F0-9]{64}$' -or $expected -ne $exported -or $actual -ne $expected) {
    throw 'Firmware-Image-SHA256 stimmt nicht mit ExportResult ueberein.'
}

[long]$maxSize = 32MB
[int]$count = if ($UploadStrategy -eq 'RAW_BIN_SINGLE') { 1 } else { [int][Math]::Ceiling($info.Length / [double]$maxSize) }
if ($SectionNumber -ge $count) { throw "Section $SectionNumber ungueltig (0 bis $($count-1))." }
[long]$offset = [long]$SectionNumber * $maxSize
[int]$size = if ($UploadStrategy -eq 'RAW_BIN_SINGLE') { [int]$info.Length } else { [int][Math]::Min($maxSize, $info.Length - $offset) }
$sectionName = if ($UploadStrategy -eq 'SIGNED_COMPONENT_CHUNKED' -and $count -gt 1) { "$name.part$($SectionNumber + 1)" } else { $name }
$token = 'SYNTHETIC_LOCAL_TEST_TOKEN_NOT_VALID'
$boundary = '------------------------' + [guid]::NewGuid().ToString('N')
$parameters = [ordered]@{ UpdateRepository = $true; UpdateTarget = $false }
$parameters[$ETagFieldName] = 'LOCAL_TEST_CORRELATION'
$parameters['Section'] = $SectionNumber
if ($UploadStrategy -eq 'RAW_BIN_SINGLE') {
    $parameters['UpdateRecoverySet'] = $false
    $parameters['TPMOverride'] = $false
} elseif ($count -gt 1) {
    $parameters['ComponentFilename'] = $name
}
$json = ConvertTo-Json -InputObject $parameters -Compress -Depth 4

$stream = $null
$multipart = $null
$sessionContent = $null
$paramsContent = $null
$fileContent = $null
$memory = $null
try {
    $stream = [System.IO.File]::Open($path,[System.IO.FileMode]::Open,
        [System.IO.FileAccess]::Read,[System.IO.FileShare]::Read)
    $stream.Position = $offset
    $memory = [System.IO.MemoryStream]::new($size)
    $buffer = [byte[]]::new(1MB)
    $remaining = $size
    while ($remaining -gt 0) {
        $n = $stream.Read($buffer,0,[int][Math]::Min($buffer.Length,$remaining))
        if ($n -le 0) { throw 'Unerwartetes Dateiende.' }
        $memory.Write($buffer,0,$n)
        $remaining -= $n
    }
    $bytes = $memory.ToArray()
    $sha = [System.Security.Cryptography.SHA256]::HashData($bytes)
    $sectionHash = [System.Convert]::ToHexString($sha)
    $memory.Position = 0

    $multipart = [System.Net.Http.MultipartFormDataContent]::new($boundary)
    $bp = $multipart.Headers.ContentType.Parameters | Where-Object Name -eq 'boundary' | Select-Object -First 1
    if ($null -eq $bp) { throw 'Boundary-Parameter fehlt.' }
    $bp.Value = $boundary
    $sessionContent = [System.Net.Http.StringContent]::new($token,[System.Text.Encoding]::UTF8)
    $sessionContent.Headers.ContentType = $null
    $multipart.Add($sessionContent,'sessionKey')
    $paramsContent = [System.Net.Http.StringContent]::new($json,[System.Text.Encoding]::UTF8)
    $paramsContent.Headers.ContentType = $null
    $multipart.Add($paramsContent,'parameters')
    $fileContent = [System.Net.Http.StreamContent]::new($memory)
    $fileContent.Headers.ContentType = [System.Net.Http.Headers.MediaTypeHeaderValue]::new('application/octet-stream')
    $disposition = [System.Net.Http.Headers.ContentDispositionHeaderValue]::new('form-data')
    $disposition.Name = '"file"'
    $disposition.FileName = '"' + $sectionName + '"'
    $disposition.FileNameStar = $null
    $fileContent.Headers.ContentDisposition = $disposition
    $multipart.Add($fileContent)

    $partNames = @($multipart | ForEach-Object { $_.Headers.ContentDisposition.Name.Trim('"') })
    $orderOk = (($partNames -join ',') -eq 'sessionKey,parameters,file')
    $fileHeader = $fileContent.Headers.ContentDisposition.ToString()
    $typeHeader = $multipart.Headers.ContentType.ToString()
    $boundaryOk = ($typeHeader.Contains('boundary=' + $boundary) -and -not $typeHeader.Contains('boundary="'))
    $fileOk = ($fileHeader.Contains('name="file"') -and $fileHeader.Contains('filename="' + $sectionName + '"') -and -not $fileHeader.Contains('filename*='))
    $body = $multipart.ReadAsByteArrayAsync().GetAwaiter().GetResult()
    $ascii = [System.Text.Encoding]::ASCII.GetString($body)
    $delimiter = '--' + $boundary
    $delimiterCount = [regex]::Matches($ascii,[regex]::Escape($delimiter)).Count
    $bodyBoundaryOk = ($delimiterCount -eq 4)
    $bodyPath = $null
    if ($SaveBody -or $CompareCurl) {
        $dir = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($OutputDirectory)
        [System.IO.Directory]::CreateDirectory($dir) | Out-Null
        $bodyPath = Join-Path $dir ("multipart-section-$SectionNumber.bin")
        [System.IO.File]::WriteAllBytes($bodyPath,$body)
    }
    # curl reference: a local-only HTTP receiver on 127.0.0.1.
    # No request is ever sent to an iLO or external host.
    $curlComparison = $null
    $headerComparison = @()
    $explainedDifference = $null
    if ($CompareCurl) {
        $curlCommand = Get-Command curl.exe -ErrorAction SilentlyContinue
        if ($null -eq $curlCommand) { throw 'curl.exe ist fuer -CompareCurl erforderlich.' }
        $tempDir = [System.IO.Path]::GetTempPath()
        $chunkPath = Join-Path $tempDir ('ilo-diag-' + [guid]::NewGuid().ToString('N') + '.part')
        $listener = $null
        $curlProcess = $null
        try {
            [System.IO.File]::WriteAllBytes($chunkPath,$bytes)
            $listener = [System.Net.Sockets.TcpListener]::new([System.Net.IPAddress]::Loopback,0)
            $listener.Start()
            $port = ([System.Net.IPEndPoint]$listener.LocalEndpoint).Port
            $url = 'http://127.0.0.1:' + $port + '/local-only'
            $curlArgs = @(
                '--silent','--show-error','--max-time','30','--http1.1',
                '--noproxy','*','--header','Expect:',
                '--form',('sessionKey=' + $token),
                '--form',('parameters=' + $json),
                '--form',('file=@' + $chunkPath + ';filename=' + $sectionName + ';type=application/octet-stream'),
                '--output','NUL','--url',$url
            )
            $psi = [System.Diagnostics.ProcessStartInfo]::new()
            $psi.FileName = $curlCommand.Source
            $psi.UseShellExecute = $false
            $psi.RedirectStandardError = $true
            foreach ($arg in $curlArgs) { [void]$psi.ArgumentList.Add($arg) }
            $curlProcess = [System.Diagnostics.Process]::Start($psi)
            $accept = $listener.AcceptTcpClientAsync()
            if (-not $accept.Wait(10000)) { throw 'curl hat den lokalen Listener nicht erreicht.' }
            $client = $accept.Result
            try {
                $client.ReceiveTimeout = 30000
                $net = $client.GetStream()
                $raw = [System.IO.MemoryStream]::new()
                try {
                    $buf = [byte[]]::new(65536)
                    $headerEnd = -1
                    $contentLength = -1
                    $headers = ''
                    while ($true) {
                        $n = $net.Read($buf,0,$buf.Length)
                        if ($n -le 0) { break }
                        $raw.Write($buf,0,$n)
                        if ($headerEnd -lt 0) {
                            $all = $raw.ToArray()
                            $probe = [System.Text.Encoding]::Latin1.GetString($all)
                            $headerEnd = $probe.IndexOf("`r`n`r`n",[System.StringComparison]::Ordinal)
                            if ($headerEnd -ge 0) {
                                $headers = $probe.Substring(0,$headerEnd)
                                $m = [regex]::Match($headers,'(?im)^Content-Length:\s*(\d+)\s*$')
                                if (-not $m.Success) { throw 'curl sendete keine Content-Length; lokaler Vergleich abgebrochen.' }
                                $contentLength = [int64]::Parse($m.Groups[1].Value)
                            }
                        }
                        if ($headerEnd -ge 0 -and $raw.Length -ge ($headerEnd + 4 + $contentLength)) { break }
                    }
                    if ($headerEnd -lt 0 -or $raw.Length -lt ($headerEnd + 4 + $contentLength)) {
                        throw 'Unvollstaendiger lokaler curl-Request.'
                    }
                    $all = $raw.ToArray()
                    $curlBody = [byte[]]::new([int]$contentLength)
                    [Array]::Copy($all,$headerEnd+4,$curlBody,0,[int]$contentLength)
                    $reply = [System.Text.Encoding]::ASCII.GetBytes("HTTP/1.1 200 OK`r`nContent-Length: 0`r`nConnection: close`r`n`r`n")
                    $net.Write($reply,0,$reply.Length)
                    $curlText = [System.Text.Encoding]::Latin1.GetString($curlBody)
                    $curlBoundaryMatch = [regex]::Match($headers,'(?im)^Content-Type:\s*multipart/form-data;\s*boundary=([^;\r\n]+)')
                    if (-not $curlBoundaryMatch.Success) { throw 'curl Multipart-Boundary nicht gefunden.' }
                    $curlBoundary = $curlBoundaryMatch.Groups[1].Value.Trim('"')
                    $curlNames = @([regex]::Matches($curlText,'(?im)^Content-Disposition:\s*form-data;\s*name="([^"]+)"') | ForEach-Object { $_.Groups[1].Value })
                    $curlFileMatch = [regex]::Match($curlText,'(?im)^Content-Disposition:\s*form-data;\s*name="file";\s*filename="([^"]+)"')
                    # Compare actual per-part header blocks, not binary payload decoded as text.
                    # Normalize each random boundary to the same marker before comparing.
                    $netText = [System.Text.Encoding]::Latin1.GetString($body)
                    $netMarker = '--' + $boundary
                    $curlMarker = '--' + $curlBoundary
                    $netParts = @([regex]::Matches($netText,
                        '(?s)' + [regex]::Escape($netMarker) + "`r`n" + '(.*?)' + "`r`n`r`n") |
                        ForEach-Object { $_.Groups[1].Value })
                    $curlParts = @([regex]::Matches($curlText,
                        '(?s)' + [regex]::Escape($curlMarker) + "`r`n" + '(.*?)' + "`r`n`r`n") |
                        ForEach-Object { $_.Groups[1].Value })
                    if ($netParts.Count -ne 3 -or $curlParts.Count -ne 3) {
                        throw "Multipart-Header nicht eindeutig: .NET=$($netParts.Count), curl=$($curlParts.Count)."
                    }
                    $headerRows = [System.Collections.Generic.List[object]]::new()
                    for ($i = 0; $i -lt 3; $i++) {
                        $netHeader = $netParts[$i]
                        $curlPartHeader = $curlParts[$i]
                        $netHeaderBytes = [System.Text.Encoding]::UTF8.GetByteCount($netHeader)
                        $curlHeaderBytes = [System.Text.Encoding]::UTF8.GetByteCount($curlPartHeader)
                        $netDisposition = [regex]::Match($netHeader,'(?im)^Content-Disposition:[^\r\n]*').Value
                        $curlDisposition = [regex]::Match($curlPartHeader,'(?im)^Content-Disposition:[^\r\n]*').Value
                        $netType = [regex]::Match($netHeader,'(?im)^Content-Type:[^\r\n]*').Value
                        $curlType = [regex]::Match($curlPartHeader,'(?im)^Content-Type:[^\r\n]*').Value
                        $headerRows.Add([pscustomobject]@{
                            PartName = @('sessionKey','parameters','file')[$i]
                            NetHeader = $netHeader
                            CurlHeader = $curlPartHeader
                            NetContentDisposition = $netDisposition
                            CurlContentDisposition = $curlDisposition
                            NetContentType = $netType
                            CurlContentType = $curlType
                            NetHeaderBytes = $netHeaderBytes
                            CurlHeaderBytes = $curlHeaderBytes
                            HeaderByteDifference = $netHeaderBytes - $curlHeaderBytes
                            HeadersIdentical = ($netHeader -ceq $curlPartHeader)
                        })
                    }
                    $headerComparison = @($headerRows.ToArray())
                    $sumHeaderDifference = [long](($headerComparison | Measure-Object -Property HeaderByteDifference -Sum).Sum)
                    $boundaryDifference = [long](4 * ($boundary.Length - $curlBoundary.Length))
                    $explainedDifference = (($body.Length - $curlBody.Length) -eq ($sumHeaderDifference + $boundaryDifference))
                    $curlComparison = [pscustomobject]@{
                        CurlPartOrder = $curlNames
                        CurlFileName = if ($curlFileMatch.Success) { $curlFileMatch.Groups[1].Value } else { $null }
                        CurlBodySizeBytes = $curlBody.Length
                        CurlBoundaryDelimiterCount = [regex]::Matches($curlText,[regex]::Escape('--' + $curlBoundary)).Count
                        PartOrderMatches = (($curlNames -join ',') -eq ($partNames -join ','))
                        FileNameMatches = ($curlFileMatch.Success -and $curlFileMatch.Groups[1].Value -eq $sectionName)
                        NetBodySizeDifference = $body.Length - $curlBody.Length
                        CurlHeader = $headers
                        HeaderDifferenceTotal = $sumHeaderDifference
                        BoundaryLengthDifferenceTotal = $boundaryDifference
                        ExplainedDifference = $explainedDifference
                    }
                }
                finally { $raw.Dispose() }
            }
            finally { $client.Dispose() }
            if (-not $curlProcess.WaitForExit(10000)) { $curlProcess.Kill() }
            if ($curlProcess.ExitCode -ne 0) { throw ('curl.exe Fehler: ' + $curlProcess.StandardError.ReadToEnd()) }
        }
        finally {
            if ($null -ne $listener) { $listener.Stop() }
            if ($null -ne $curlProcess) { $curlProcess.Dispose() }
            if ([System.IO.File]::Exists($chunkPath)) { [System.IO.File]::Delete($chunkPath) }
        }
    }
    [pscustomobject]@{
        Valid = ($orderOk -and $fileOk -and $boundaryOk -and $bodyBoundaryOk)
        NetworkRequests = 0
        SourceFile = $path
        SourceSHA256Verified = $true
        UploadStrategy = $UploadStrategy
        SectionNumber = $SectionNumber
        SectionCount = $count
        OffsetBytes = $offset
        SectionSizeBytes = $size
        SectionSHA256 = $sectionHash
        SectionUploadFileName = $sectionName
        ComponentFilename = $name
        ParametersJson = $json
        MultipartContentType = $typeHeader
        MultipartPartOrder = $partNames
        FileContentDisposition = $fileHeader
        PartOrderValid = $orderOk
        FileHeaderValid = $fileOk
        BoundaryHeaderValid = $boundaryOk
        BoundaryDelimiterCount = $delimiterCount
        BoundaryBodyValid = $bodyBoundaryOk
        BodySizeBytes = $body.Length
        BodyPath = $bodyPath
        SyntheticTokenOnly = $true
        CurlComparison = $curlComparison
        HeaderComparison = $headerComparison
        ExplainedDifference = $explainedDifference
    }
}
finally {
    if ($null -ne $multipart) { $multipart.Dispose() }
    if ($null -ne $fileContent) { $fileContent.Dispose() }
    if ($null -ne $paramsContent) { $paramsContent.Dispose() }
    if ($null -ne $sessionContent) { $sessionContent.Dispose() }
    if ($null -ne $memory) { $memory.Dispose() }
    if ($null -ne $stream) { $stream.Dispose() }
}
