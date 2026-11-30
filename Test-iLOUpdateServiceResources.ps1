#Requires -Version 7.0

<#
.SYNOPSIS
    Untersucht erkannte HPE iLO UpdateService-Ressourcen ausschließlich lesend.

.DESCRIPTION
    Lädt die vorhandenen ilo-update-Funktionen und Credentials,
    ermittelt zunächst die Update-Capabilities des angegebenen iLO
    und fragt anschließend erkannte HPE UpdateService-Ressourcen per GET ab.

    Untersucht werden:

    - Component Repository
    - Update Task Queue
    - Install Sets

    Das Skript führt ausschließlich GET-Anfragen aus.

    Es werden keine Firmwaredateien hochgeladen und keine Änderungen
    am HPE iLO vorgenommen.

.PARAMETER Address
    Hostname oder IP-Adresse des HPE iLO.

.PARAMETER ManagerModel
    iLO-Generation, zum Beispiel "iLO 5".

.PARAMETER ManagerFirmwareVersion
    Installierte iLO-Firmwareversion.

.PARAMETER CredentialPath
    Pfad zur lokalen Credential-Datei.

.PARAMETER TimeoutSec
    HTTP-Timeout pro Anfrage.

.PARAMETER SkipCertificateCheck
    Überspringt die TLS-Zertifikatsprüfung.

.EXAMPLE
    .\Test-iLOUpdateServiceResources.ps1 `
        -Address "ilo-beta-mountain.opti-net.at" `
        -ManagerModel "iLO 5" `
        -ManagerFirmwareVersion "3.22" `
        -SkipCertificateCheck `
        -Verbose
#>

[CmdletBinding()]
param (
    [Parameter(Mandatory)]
    [ValidateNotNullOrEmpty()]
    [string]$Address,

    [Parameter(Mandatory)]
    [ValidateSet(
        'iLO 4',
        'iLO 5',
        'iLO 6'
    )]
    [string]$ManagerModel,

    [Parameter()]
    [string]$ManagerFirmwareVersion,

    [Parameter()]
    [string]$CredentialPath,

    [Parameter()]
    [ValidateRange(1, 300)]
    [int]$TimeoutSec = 30,

    [Parameter()]
    [switch]$SkipCertificateCheck
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

# ------------------------------------------------------------
# 1. Projektpfade
# ------------------------------------------------------------

$FunctionsDirectory = Join-Path `
    -Path $PSScriptRoot `
    -ChildPath 'functions'

if ([string]::IsNullOrWhiteSpace($CredentialPath)) {
    $CredentialPath = Join-Path `
        -Path $PSScriptRoot `
        -ChildPath 'config\ilo-credential.xml'
}

# ------------------------------------------------------------
# 2. Benötigte Funktionen laden
# ------------------------------------------------------------

$RequiredFunctionFiles = @(
    'Import-iLOCredential.ps1'
    'Invoke-iLORedfishRequest.ps1'
    'Get-iLOUpdateCapabilities.ps1'
)

foreach ($FunctionFile in $RequiredFunctionFiles) {

    $FunctionPath = Join-Path `
        -Path $FunctionsDirectory `
        -ChildPath $FunctionFile

    if (-not (Test-Path -LiteralPath $FunctionPath -PathType Leaf)) {
        throw "Erforderliche Funktionsdatei fehlt: $FunctionPath"
    }

    Write-Verbose "Lade Funktion: $FunctionPath"

    . $FunctionPath
}

# ------------------------------------------------------------
# 3. Funktionen prüfen
# ------------------------------------------------------------

$RequiredCommands = @(
    'Import-iLOCredential'
    'Invoke-iLORedfishRequest'
    'Get-iLOUpdateCapabilities'
)

foreach ($CommandName in $RequiredCommands) {

    if (
        $null -eq (
            Get-Command `
                -Name $CommandName `
                -CommandType Function `
                -ErrorAction SilentlyContinue
        )
    ) {
        throw "Erforderliche Funktion '$CommandName' ist nicht geladen."
    }
}

# ------------------------------------------------------------
# 4. Credentials laden
# ------------------------------------------------------------

$Credential = Import-iLOCredential `
    -Path $CredentialPath

Write-Verbose "Credential erfolgreich geladen."

# ------------------------------------------------------------
# 5. Capabilities ermitteln
# ------------------------------------------------------------

$CapabilityParameters = @{
    Address                = $Address
    Credential             = $Credential
    ManagerModel           = $ManagerModel
    TimeoutSec             = $TimeoutSec
}

if (
    -not [string]::IsNullOrWhiteSpace(
        $ManagerFirmwareVersion
    )
) {
    $CapabilityParameters['ManagerFirmwareVersion'] = `
        $ManagerFirmwareVersion.Trim()
}

if ($SkipCertificateCheck) {
    $CapabilityParameters['SkipCertificateCheck'] = $true
}

Write-Host ''
Write-Host 'HPE iLO UpdateService Resource Test' -ForegroundColor Cyan
Write-Host '===================================' -ForegroundColor Cyan
Write-Host ''
Write-Host "Adresse:        $Address"
Write-Host "ManagerModel:   $ManagerModel"

if (
    -not [string]::IsNullOrWhiteSpace(
        $ManagerFirmwareVersion
    )
) {
    Write-Host "Firmware:       $ManagerFirmwareVersion"
}

Write-Host ''

$Capabilities = Get-iLOUpdateCapabilities `
    @CapabilityParameters

# ------------------------------------------------------------
# 6. Capability-Zusammenfassung
# ------------------------------------------------------------

Write-Host 'Capabilities' -ForegroundColor Cyan
Write-Host '------------' -ForegroundColor Cyan

$Capabilities |
    Select-Object `
        DetectedGeneration,
        OemNamespace,
        UpdateServiceAvailable,
        ServiceEnabled,
        RepositoryAvailable,
        UpdateQueueAvailable,
        InstallSetsAvailable,
        PreferredCandidateMethod,
        CapabilityStatus,
        CapabilityReady |
    Format-List

if ($Capabilities.BlockingReasonCount -gt 0) {

    Write-Host 'Blocking Reasons:' -ForegroundColor Red

    foreach ($Reason in $Capabilities.BlockingReasons) {
        Write-Host "  - $Reason" -ForegroundColor Red
    }
}

if ($Capabilities.DiscoveryWarningCount -gt 0) {

    Write-Host 'Discovery Warnings:' -ForegroundColor Yellow

    foreach ($Warning in $Capabilities.DiscoveryWarnings) {
        Write-Host "  - $Warning" -ForegroundColor Yellow
    }
}

# ------------------------------------------------------------
# 7. Gemeinsame GET-Parameter
# ------------------------------------------------------------

$RequestBase = @{
    Address    = $Address
    Credential = $Credential
    TimeoutSec = $TimeoutSec
}

if ($SkipCertificateCheck) {
    $RequestBase['SkipCertificateCheck'] = $true
}

# ------------------------------------------------------------
# 8. Testdefinitionen
# ------------------------------------------------------------

$ResourceTests = @(
    [PSCustomObject]@{
        Name      = 'Component Repository'
        Available = $Capabilities.RepositoryAvailable
        Uri       = $Capabilities.RepositoryUri
    }

    [PSCustomObject]@{
        Name      = 'Update Task Queue'
        Available = $Capabilities.UpdateQueueAvailable
        Uri       = $Capabilities.UpdateQueueUri
    }

    [PSCustomObject]@{
        Name      = 'Install Sets'
        Available = $Capabilities.InstallSetsAvailable
        Uri       = $Capabilities.InstallSetsUri
    }
)

$Results = [System.Collections.Generic.List[object]]::new()

# ------------------------------------------------------------
# 9. Ressourcen sequenziell lesen
# ------------------------------------------------------------

foreach ($ResourceTest in $ResourceTests) {

    Write-Host ''
    Write-Host "Prüfe: $($ResourceTest.Name)" -ForegroundColor Cyan

    $Status = $null
    $ErrorMessage = $null
    $Response = $null

    if (-not $ResourceTest.Available) {

        $Status = 'NOT_ADVERTISED'

        Write-Host `
            '  Ressource wird vom Capability-Scan nicht angeboten.' `
            -ForegroundColor Yellow
    }
    elseif (
        [string]::IsNullOrWhiteSpace(
            [string]$ResourceTest.Uri
        )
    ) {

        $Status = 'URI_MISSING'

        $ErrorMessage = (
            'Capability wurde erkannt, aber es ist keine ' +
            'eindeutige URI vorhanden.'
        )

        Write-Host "  $ErrorMessage" -ForegroundColor Yellow
    }
    else {

        Write-Host "  URI: $($ResourceTest.Uri)"

        $RequestParameters = $RequestBase.Clone()
        $RequestParameters['Path'] = $ResourceTest.Uri

        try {

            $Response = Invoke-iLORedfishRequest `
                @RequestParameters

            $Status = 'SUCCESS'

            Write-Host '  GET erfolgreich.' -ForegroundColor Green
        }
        catch {

            $Status = 'FAILED'
            $ErrorMessage = $_.Exception.Message

            Write-Host `
                "  GET fehlgeschlagen: $ErrorMessage" `
                -ForegroundColor Red
        }
    }

    # --------------------------------------------------------
    # Basisinformationen der Antwort bestimmen
    # --------------------------------------------------------

    $ODataType = $null
    $ResponseName = $null
    $MemberCount = $null

    if ($null -ne $Response) {

        if (
            $Response.PSObject.Properties.Name -contains '@odata.type'
        ) {
            $ODataType = [string]$Response.'@odata.type'
        }

        if (
            $Response.PSObject.Properties.Name -contains 'Name'
        ) {
            $ResponseName = [string]$Response.Name
        }

        if (
            $Response.PSObject.Properties.Name -contains 'Members'
        ) {
            $MemberCount = @($Response.Members).Count
        }
        elseif (
            $Response.PSObject.Properties.Name -contains 'Members@odata.count'
        ) {
            $MemberCount = [int]$Response.'Members@odata.count'
        }
    }

    # --------------------------------------------------------
    # Ergebnis speichern
    # --------------------------------------------------------

    $Results.Add(
        [PSCustomObject]@{
            ResourceName = $ResourceTest.Name
            Advertised   = $ResourceTest.Available
            Uri          = $ResourceTest.Uri
            Status       = $Status
            ODataType    = $ODataType
            Name         = $ResponseName
            MemberCount  = $MemberCount
            Error        = $ErrorMessage
            Response     = $Response
        }
    )
}

# ------------------------------------------------------------
# 10. Zusammenfassung
# ------------------------------------------------------------

Write-Host ''
Write-Host 'Zusammenfassung' -ForegroundColor Cyan
Write-Host '---------------' -ForegroundColor Cyan

$Results |
    Select-Object `
        ResourceName,
        Advertised,
        Uri,
        Status,
        MemberCount |
    Format-Table -AutoSize

# ------------------------------------------------------------
# 11. Antwortobjekte kompakt anzeigen
# ------------------------------------------------------------

foreach ($Result in $Results) {

    if (
        $Result.Status -ne 'SUCCESS' -or
        $null -eq $Result.Response
    ) {
        continue
    }

    Write-Host ''
    Write-Host "$($Result.ResourceName) - Antwort" -ForegroundColor Cyan
    Write-Host ('-' * ($Result.ResourceName.Length + 10)) -ForegroundColor Cyan

    $Result.Response |
        Format-List *
}

# ------------------------------------------------------------
# 12. Testresultat zurückgeben
# ------------------------------------------------------------

return [PSCustomObject]@{
    Address      = $Address
    ManagerModel = $ManagerModel
    Capabilities = $Capabilities
    Resources    = @($Results)
}