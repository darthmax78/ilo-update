#Requires -Version 7.0

<#
.SYNOPSIS
    Führt die HPE-iLO-Discovery oder eine read-only Update-Planung aus.

.DESCRIPTION
    Lädt die modularen Funktionen des ilo-update-Projekts und verarbeitet
    alle aktivierten Server aus der CSV-Konfiguration sequenziell.

    Unterstützte Betriebsarten:

    Discovery
        Ermittelt System-, iLO- und Firmwareinformationen.
        Erzeugt ein Laufzeitlog und einen Discovery-CSV-Report.

    Plan
        Führt dieselbe Live-Discovery durch und vergleicht anschließend
        die installierte iLO-Firmware mit einer lokalen Zieldefinition.

        Der Plan-Modus berücksichtigt:
        - erkannte iLO-Generation
        - installierte Firmwareversion
        - Zielversion
        - Firmwaredatei
        - SHA-256
        - technische Kompatibilität
        - AllowUpdate

    Beide Modi arbeiten vollständig read-only.

    Das Skript führt keine Firmwareübertragung, Installation,
    Redfish-POST-, PATCH- oder DELETE-Operation durch.

.PARAMETER Mode
    Betriebsmodus.

    Erlaubte Werte:
    - Discovery
    - Plan

.PARAMETER ConfigurationPath
    Pfad zur produktiven Serverliste.

.PARAMETER CredentialPath
    Pfad zur lokal verschlüsselten Credential-Datei.

.PARAMETER FirmwareTargetPath
    Pfad zur Firmware-Zielkonfiguration.

    Dieser Parameter wird nur im Plan-Modus verwendet.

.PARAMETER OutputDirectory
    Verzeichnis für Logdateien und CSV-Berichte.

.PARAMETER TimeoutSec
    Timeout je Redfish-Anfrage in Sekunden.

.PARAMETER SkipCertificateCheck
    Überspringt die TLS-Zertifikatsprüfung.

.PARAMETER UseIPAddress
    Verwendet die IP-Adresse aus der Serverkonfiguration statt
    des Hostnamens für Redfish-Verbindungen.

.EXAMPLE
    .\Update-HPEiLOFirmware.ps1 `
        -Mode Discovery `
        -SkipCertificateCheck `
        -TimeoutSec 30 `
        -Verbose

.EXAMPLE
    .\Update-HPEiLOFirmware.ps1 `
        -Mode Plan `
        -SkipCertificateCheck `
        -TimeoutSec 30 `
        -Verbose

.OUTPUTS
    CSV-Abschlussreport im konfigurierten Ausgabeverzeichnis.
#>

[CmdletBinding()]
param (
    [Parameter()]
    [ValidateSet(
        'Discovery',
        'Plan'
    )]
    [string]$Mode = 'Discovery',

    [Parameter()]
    [string]$ConfigurationPath,

    [Parameter()]
    [string]$CredentialPath,

    [Parameter()]
    [string]$FirmwareTargetPath,

    [Parameter()]
    [string]$OutputDirectory,

    [Parameter()]
    [ValidateRange(1, 300)]
    [int]$TimeoutSec = 30,

    [Parameter()]
    [switch]$SkipCertificateCheck,

    [Parameter()]
    [switch]$UseIPAddress
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

# ------------------------------------------------------------
# 1. Projektpfade festlegen
# ------------------------------------------------------------

$FunctionsDirectory = Join-Path `
    -Path $PSScriptRoot `
    -ChildPath 'functions'

if ([string]::IsNullOrWhiteSpace($ConfigurationPath)) {
    $ConfigurationPath = Join-Path `
        -Path $PSScriptRoot `
        -ChildPath 'config\ilo-hosts.csv'
}

if ([string]::IsNullOrWhiteSpace($CredentialPath)) {
    $CredentialPath = Join-Path `
        -Path $PSScriptRoot `
        -ChildPath 'config\ilo-credential.xml'
}

if ([string]::IsNullOrWhiteSpace($FirmwareTargetPath)) {
    $FirmwareTargetPath = Join-Path `
        -Path $PSScriptRoot `
        -ChildPath 'config\ilo-firmware-targets.csv'
}

if ([string]::IsNullOrWhiteSpace($OutputDirectory)) {
    $OutputDirectory = Join-Path `
        -Path $PSScriptRoot `
        -ChildPath 'logs'
}

# ------------------------------------------------------------
# 2. Funktionsdateien definieren
# ------------------------------------------------------------

$RequiredFunctionFiles = @(
    'Import-iLOConfiguration.ps1'
    'Import-iLOCredential.ps1'
    'Invoke-iLORedfishRequest.ps1'
    'Test-iLOConnection.ps1'
    'Get-iLOSystemInfo.ps1'
    'Get-iLOFirmwareInfo.ps1'
    'Write-iLOLog.ps1'
    'Import-iLOFirmwareTarget.ps1'
    'Compare-iLOFirmwareVersion.ps1'
    'Test-iLOFirmwareCompatibility.ps1'
    'Get-iLOUpdatePlan.ps1'
)

if (-not (Test-Path -LiteralPath $FunctionsDirectory -PathType Container)) {
    throw "Das Funktionsverzeichnis wurde nicht gefunden: $FunctionsDirectory"
}

# ------------------------------------------------------------
# 3. Funktionen laden
# ------------------------------------------------------------

foreach ($FunctionFileName in $RequiredFunctionFiles) {

    $FunctionFilePath = Join-Path `
        -Path $FunctionsDirectory `
        -ChildPath $FunctionFileName

    if (-not (Test-Path -LiteralPath $FunctionFilePath -PathType Leaf)) {
        throw "Erforderliche Funktionsdatei wurde nicht gefunden: $FunctionFilePath"
    }

    Write-Verbose "Lade Funktionsdatei: $FunctionFilePath"

    . $FunctionFilePath
}

# ------------------------------------------------------------
# 4. Geladene Funktionen prüfen
# ------------------------------------------------------------

$RequiredCommands = @(
    'Import-iLOConfiguration'
    'Import-iLOCredential'
    'Invoke-iLORedfishRequest'
    'Test-iLOConnection'
    'Get-iLOSystemInfo'
    'Get-iLOFirmwareInfo'
    'Write-iLOLog'
    'Import-iLOFirmwareTarget'
    'Compare-iLOFirmwareVersion'
    'Test-iLOFirmwareCompatibility'
    'Get-iLOUpdatePlan'
)

foreach ($CommandName in $RequiredCommands) {

    $Command = Get-Command `
        -Name $CommandName `
        -CommandType Function `
        -ErrorAction SilentlyContinue

    if ($null -eq $Command) {
        throw "Die erforderliche Funktion '$CommandName' wurde nicht geladen."
    }
}

# ------------------------------------------------------------
# 5. Ausgabeverzeichnis und Laufdateien vorbereiten
# ------------------------------------------------------------

if (-not (Test-Path -LiteralPath $OutputDirectory -PathType Container)) {

    New-Item `
        -ItemType Directory `
        -Path $OutputDirectory `
        -Force `
        -ErrorAction Stop |
        Out-Null
}

$RunTimestamp = Get-Date -Format 'yyyyMMdd_HHmmss'
$RunType = $Mode.ToLowerInvariant()

$LogPath = Join-Path `
    -Path $OutputDirectory `
    -ChildPath "ilo-$RunType`_$RunTimestamp.log"

$ReportPath = Join-Path `
    -Path $OutputDirectory `
    -ChildPath "ilo-$RunType`_$RunTimestamp.csv"

# ------------------------------------------------------------
# 6. Start protokollieren
# ------------------------------------------------------------

Write-iLOLog `
    -Level INFO `
    -Message "HPE iLO Lauf wird gestartet." `
    -LogPath $LogPath

Write-iLOLog `
    -Level INFO `
    -Message "Betriebsmodus: $Mode" `
    -LogPath $LogPath

Write-iLOLog `
    -Level INFO `
    -Message "Serverkonfiguration: $ConfigurationPath" `
    -LogPath $LogPath

if ($Mode -eq 'Plan') {
    Write-iLOLog `
        -Level INFO `
        -Message "Firmware-Zielkonfiguration: $FirmwareTargetPath" `
        -LogPath $LogPath
}

Write-iLOLog `
    -Level INFO `
    -Message "Timeout je Redfish-Anfrage: $TimeoutSec Sekunden" `
    -LogPath $LogPath

if ($SkipCertificateCheck) {
    Write-iLOLog `
        -Level WARNING `
        -Message "Die TLS-Zertifikatsprüfung ist für diesen Lauf deaktiviert." `
        -LogPath $LogPath
}

if ($UseIPAddress) {
    Write-iLOLog `
        -Level INFO `
        -Message "Für Redfish-Verbindungen werden die IP-Adressen aus der CSV verwendet." `
        -LogPath $LogPath
}
else {
    Write-iLOLog `
        -Level INFO `
        -Message "Für Redfish-Verbindungen werden die Hostnamen aus der CSV verwendet." `
        -LogPath $LogPath
}

# ------------------------------------------------------------
# 7. Konfiguration und Credentials laden
# ------------------------------------------------------------

try {
    $Servers = Import-iLOConfiguration `
        -Path $ConfigurationPath `
        -Verbose:$VerbosePreference
}
catch {
    Write-iLOLog `
        -Level ERROR `
        -Message "Serverkonfiguration konnte nicht geladen werden: $($_.Exception.Message)" `
        -LogPath $LogPath

    throw
}

try {
    $Credential = Import-iLOCredential `
        -Path $CredentialPath `
        -Verbose:$VerbosePreference
}
catch {
    Write-iLOLog `
        -Level ERROR `
        -Message "Credentials konnten nicht geladen werden: $($_.Exception.Message)" `
        -LogPath $LogPath

    throw
}

# ------------------------------------------------------------
# 8. Firmware-Targets für den Plan-Modus laden
# ------------------------------------------------------------

$FirmwareTargets = @()
$EnabledFirmwareTargets = @()

if ($Mode -eq 'Plan') {

    try {
        $FirmwareTargets = @(
            Import-iLOFirmwareTarget `
                -Path $FirmwareTargetPath `
                -Verbose:$VerbosePreference
        )
    }
    catch {
        Write-iLOLog `
            -Level ERROR `
            -Message "Firmware-Zielkonfiguration konnte nicht geladen werden: $($_.Exception.Message)" `
            -LogPath $LogPath

        throw
    }

    $EnabledFirmwareTargets = @(
        $FirmwareTargets |
            Where-Object Enabled
    )

    Write-iLOLog `
        -Level INFO `
        -Message "$($FirmwareTargets.Count) Firmware-Targets wurden geladen." `
        -LogPath $LogPath

    Write-iLOLog `
        -Level INFO `
        -Message "$($EnabledFirmwareTargets.Count) Firmware-Targets sind aktiviert." `
        -LogPath $LogPath

    if ($EnabledFirmwareTargets.Count -eq 0) {
        Write-iLOLog `
            -Level WARNING `
            -Message "Es ist kein Firmware-Target aktiviert. Planning-Ergebnisse können daher inkompatibel sein." `
            -LogPath $LogPath
    }
}

# ------------------------------------------------------------
# 9. Aktivierte Server bestimmen
# ------------------------------------------------------------

$EnabledServers = @(
    $Servers |
        Where-Object Enabled
)

$DisabledServers = @(
    $Servers |
        Where-Object { -not $_.Enabled }
)

Write-iLOLog `
    -Level INFO `
    -Message "$($Servers.Count) Server wurden aus der Konfiguration geladen." `
    -LogPath $LogPath

Write-iLOLog `
    -Level INFO `
    -Message "$($EnabledServers.Count) Server sind für den Lauf aktiviert." `
    -LogPath $LogPath

if ($DisabledServers.Count -gt 0) {
    Write-iLOLog `
        -Level INFO `
        -Message "$($DisabledServers.Count) deaktivierte Server werden übersprungen." `
        -LogPath $LogPath
}

if ($EnabledServers.Count -eq 0) {
    Write-iLOLog `
        -Level WARNING `
        -Message "Es sind keine Server für den Lauf aktiviert." `
        -LogPath $LogPath

    return
}

# ------------------------------------------------------------
# 10. Ergebnislisten vorbereiten
# ------------------------------------------------------------

$DiscoveryResults = [System.Collections.Generic.List[object]]::new()
$PlanResults = [System.Collections.Generic.List[object]]::new()

$CurrentServerNumber = 0

# ------------------------------------------------------------
# 11. Aktivierte Server sequenziell verarbeiten
# ------------------------------------------------------------

foreach ($Server in $EnabledServers) {

    $CurrentServerNumber++

    if ($UseIPAddress) {
        $Address = $Server.IP
    }
    else {
        $Address = $Server.Hostname
    }

    Write-iLOLog `
    -Level INFO `
    -Server $Server.Hostname `
    -Message "Verarbeitung wird gestartet ($CurrentServerNumber von $($EnabledServers.Count))." `
    -LogPath $LogPath

    # --------------------------------------------------------
    # Ergebnisvariablen für diesen Server
    # --------------------------------------------------------

    $Connection = $null
    $SystemInfo = $null
    $FirmwareInfo = $null

    $DiscoveryStatus = 'FAILED'
    $DiscoveryError = $null

    $StartedAt = Get-Date

    # --------------------------------------------------------
    # Verbindung prüfen
    # --------------------------------------------------------

    $ConnectionParameters = @{
        Address    = $Address
        Credential = $Credential
        TimeoutSec = $TimeoutSec
    }

    if ($SkipCertificateCheck) {
        $ConnectionParameters['SkipCertificateCheck'] = $true
    }

    try {
        $Connection = Test-iLOConnection @ConnectionParameters
    }
    catch {
        $DiscoveryError = "Verbindungstest konnte nicht ausgeführt werden: $($_.Exception.Message)"
    }

    if (
        $null -eq $Connection -or
        -not $Connection.Ready
    ) {

   if (
    [string]::IsNullOrWhiteSpace($DiscoveryError) -and
        $null -ne $Connection
        ) {
    $DiscoveryError = $Connection.Error
}

if ([string]::IsNullOrWhiteSpace($DiscoveryError)) {
    $DiscoveryError = 'Redfish-Verbindung ist nicht bereit.'
}

        Write-iLOLog `
            -Level ERROR `
            -Server $Server.Hostname `
            -Message "Redfish-Verbindung fehlgeschlagen: $DiscoveryError" `
            -LogPath $LogPath
    }
    else {

        Write-iLOLog `
            -Level SUCCESS `
            -Server $Server.Hostname `
            -Message "Redfish-Verbindung erfolgreich." `
            -LogPath $LogPath

        # ----------------------------------------------------
        # Systeminformationen lesen
        # ----------------------------------------------------

        try {
            $SystemParameters = @{
                Address    = $Address
                Credential = $Credential
                SystemsUri = $Connection.SystemsUri
                TimeoutSec = $TimeoutSec
            }

            if ($SkipCertificateCheck) {
                $SystemParameters['SkipCertificateCheck'] = $true
            }

            $SystemInfo = Get-iLOSystemInfo @SystemParameters

            Write-iLOLog `
                -Level SUCCESS `
                -Server $Server.Hostname `
                -Message "Systeminformationen erfolgreich gelesen." `
                -LogPath $LogPath
        }
        catch {
            $DiscoveryError = (
                "Systeminformationen konnten nicht gelesen werden: " +
                $_.Exception.Message
            )

            Write-iLOLog `
                -Level ERROR `
                -Server $Server.Hostname `
                -Message $DiscoveryError `
                -LogPath $LogPath
        }

        # ----------------------------------------------------
        # Firmwareinformationen lesen
        # ----------------------------------------------------

        if ($null -ne $SystemInfo) {

            try {
                $FirmwareParameters = @{
                    Address          = $Address
                    Credential       = $Credential
                    ManagersUri      = $Connection.ManagersUri
                    UpdateServiceUri = $Connection.UpdateServiceUri
                    TimeoutSec       = $TimeoutSec
                }

                if ($SkipCertificateCheck) {
                    $FirmwareParameters['SkipCertificateCheck'] = $true
                }

                $FirmwareInfo = Get-iLOFirmwareInfo @FirmwareParameters

                Write-iLOLog `
                    -Level SUCCESS `
                    -Server $Server.Hostname `
                    -Message "Firmwareinformationen erfolgreich gelesen." `
                    -LogPath $LogPath
            }
            catch {
                $DiscoveryError = (
                    "Firmwareinformationen konnten nicht gelesen werden: " +
                    $_.Exception.Message
                )

                Write-iLOLog `
                    -Level ERROR `
                    -Server $Server.Hostname `
                    -Message $DiscoveryError `
                    -LogPath $LogPath
            }
        }

        # ----------------------------------------------------
        # Discovery-Status bestimmen
        # ----------------------------------------------------

        if (
            $null -ne $SystemInfo -and
            $null -ne $FirmwareInfo
        ) {
            $DiscoveryStatus = 'SUCCESS'
            $DiscoveryError = $null
        }
        elseif (
            $null -ne $SystemInfo -or
            $null -ne $FirmwareInfo
        ) {
            $DiscoveryStatus = 'PARTIAL'
        }
    }

    $FinishedAt = Get-Date

    $DurationSeconds = [MATH]::Round(
        ($FinishedAt - $StartedAt).TotalSeconds,
        2
    )

    # --------------------------------------------------------
    # Fehlende Ergebnisobjekte durch sichere Standardobjekte
    # ersetzen
    # --------------------------------------------------------

    if ($null -eq $Connection) {
        $Connection = [PSCustomObject]@{
            Reachable        = $false
            RedfishAvailable = $false
            Authenticated    = $false
            Vendor           = $null
            Product          = $null
            RedfishVersion   = $null
            SystemsUri       = $null
            ManagersUri      = $null
            UpdateServiceUri = $null
            Ready            = $false
            Error            = $DiscoveryError
        }
    }

    if ($null -eq $SystemInfo) {
        $SystemInfo = [PSCustomObject]@{
            SystemUri    = $null
            Name         = $null
            HostName     = $null
            Manufacturer = $null
            Model        = $null
            SerialNumber = $null
            SKU          = $null
            UUID         = $null
            PowerState   = $null
            BIOSVersion  = $null
        }
    }

    if ($null -eq $FirmwareInfo) {
        $FirmwareInfo = [PSCustomObject]@{
            ManagerUri             = $null
            ManagerName            = $null
            ManagerModel           = $null
            iLOFirmwareVersion     = $null
            FirmwareInventoryUri   = $null
            FirmwareInventoryCount = 0
            FirmwareInventory      = @()
        }
    }

    # --------------------------------------------------------
    # Discovery-Ergebnisobjekt erzeugen
    # --------------------------------------------------------

    $DiscoveryResult = [PSCustomObject]@{
        Timestamp              = $FinishedAt.ToString('yyyy-MM-dd HH:mm:ss')
        Hostname               = $Server.Hostname
        IP                     = $Server.IP
        AddressUsed            = $Address
        Enabled                = $Server.Enabled
        AllowUpdate            = $Server.AllowUpdate
        Status                 = $DiscoveryStatus
        Reachable              = $Connection.Reachable
        RedfishAvailable       = $Connection.RedfishAvailable
        Authenticated          = $Connection.Authenticated
        Vendor                 = $Connection.Vendor
        Product                = $Connection.Product
        RedfishVersion         = $Connection.RedfishVersion
        SystemUri              = $SystemInfo.SystemUri
        SystemName             = $SystemInfo.Name
        OperatingSystemHost    = $SystemInfo.HostName
        Manufacturer           = $SystemInfo.Manufacturer
        Model                  = $SystemInfo.Model
        SerialNumber           = $SystemInfo.SerialNumber
        SKU                    = $SystemInfo.SKU
        UUID                   = $SystemInfo.UUID
        PowerState             = $SystemInfo.PowerState
        BIOSVersion            = $SystemInfo.BIOSVersion
        ManagerUri             = $FirmwareInfo.ManagerUri
        ManagerName            = $FirmwareInfo.ManagerName
        ManagerModel           = $FirmwareInfo.ManagerModel
        iLOFirmwareVersion     = $FirmwareInfo.iLOFirmwareVersion
        FirmwareInventoryUri   = $FirmwareInfo.FirmwareInventoryUri
        FirmwareInventoryCount = $FirmwareInfo.FirmwareInventoryCount
        DurationSeconds        = $DurationSeconds
        Error                  = $DiscoveryError
    }

    $DiscoveryResults.Add($DiscoveryResult)

    # --------------------------------------------------------
    # Discovery-Status protokollieren
    # --------------------------------------------------------

    if ($DiscoveryStatus -eq 'SUCCESS') {
        Write-iLOLog `
            -Level SUCCESS `
            -Server $Server.Hostname `
            -Message "Discovery erfolgreich abgeschlossen." `
            -LogPath $LogPath
    }
    elseif ($DiscoveryStatus -eq 'PARTIAL') {
        Write-iLOLog `
            -Level WARNING `
            -Server $Server.Hostname `
            -Message "Discovery teilweise abgeschlossen: $DiscoveryError" `
            -LogPath $LogPath
    }
    else {
        Write-iLOLog `
            -Level ERROR `
            -Server $Server.Hostname `
            -Message "Discovery fehlgeschlagen: $DiscoveryError" `
            -LogPath $LogPath
    }

    # --------------------------------------------------------
    # Read-only Update-Plan erzeugen
    # --------------------------------------------------------

    if ($Mode -eq 'Plan') {

        $PlanResult = $null

        # ----------------------------------------------------
        # Discovery war nicht erfolgreich
        # ----------------------------------------------------

        if ($DiscoveryStatus -ne 'SUCCESS') {

            $PlanResult = [PSCustomObject]@{
                Timestamp           = $FinishedAt.ToString('yyyy-MM-dd HH:mm:ss')
                Hostname            = $Server.Hostname
                IP                  = $Server.IP
                AddressUsed         = $Address
                DiscoveryStatus     = $DiscoveryStatus
                ManagerModel        = $FirmwareInfo.ManagerModel
                InstalledVersion    = $FirmwareInfo.iLOFirmwareVersion
                InstalledNormalized = $null
                TargetGeneration    = $null
                TargetVersion       = $null
                TargetNormalized    = $null
                FirmwareFile        = $null
                FirmwarePath        = $null
                ExpectedSHA256      = $null
                FirmwareSHA256      = $null
                HashVerified        = $false
                TargetEnabled       = $false
                FirmwareExists      = $false
                Compatible          = $false
                CompatibilityStatus = $null
                VersionComparison   = $null
                VersionStatus       = $null
                UpdateRequired      = $false
                AllowUpdate         = $Server.AllowUpdate
                UpdateApproved      = $false
                PlanStatus          = 'ERROR'
                Reason              = "Discovery war nicht erfolgreich: $DiscoveryError"
            }
        }
        else {

            # ------------------------------------------------
            # Passende Firmware-Targets ermitteln
            # ------------------------------------------------

            $MatchingTargets = @(
                $FirmwareTargets |
                    Where-Object {
                        -not [string]::IsNullOrWhiteSpace(
                            [string]$_.iLOGeneration
                        ) -and
                        $_.iLOGeneration.Equals(
                            $FirmwareInfo.ManagerModel,
                            [System.StringComparison]::OrdinalIgnoreCase
                        )
                    }
            )

            # ------------------------------------------------
            # Kein Target gefunden
            # ------------------------------------------------

            if ($MatchingTargets.Count -eq 0) {

                $PlanResult = [PSCustomObject]@{
                    Timestamp           = $FinishedAt.ToString('yyyy-MM-dd HH:mm:ss')
                    Hostname            = $Server.Hostname
                    IP                  = $Server.IP
                    AddressUsed         = $Address
                    DiscoveryStatus     = $DiscoveryStatus
                    ManagerModel        = $FirmwareInfo.ManagerModel
                    InstalledVersion    = $FirmwareInfo.iLOFirmwareVersion
                    InstalledNormalized = $null
                    TargetGeneration    = $null
                    TargetVersion       = $null
                    TargetNormalized    = $null
                    FirmwareFile        = $null
                    FirmwarePath        = $null
                    ExpectedSHA256      = $null
                    FirmwareSHA256      = $null
                    HashVerified        = $false
                    TargetEnabled       = $false
                    FirmwareExists      = $false
                    Compatible          = $false
                    CompatibilityStatus = 'TARGET_NOT_FOUND'
                    VersionComparison   = $null
                    VersionStatus       = $null
                    UpdateRequired      = $false
                    AllowUpdate         = $Server.AllowUpdate
                    UpdateApproved      = $false
                    PlanStatus          = 'INCOMPATIBLE'
                    Reason              = "Für '$($FirmwareInfo.ManagerModel)' wurde kein Firmware-Target gefunden."
                }
            }

            # ------------------------------------------------
            # Mehrere Targets gefunden
            # ------------------------------------------------

            elseif ($MatchingTargets.Count -gt 1) {

                $PlanResult = [PSCustomObject]@{
                    Timestamp           = $FinishedAt.ToString('yyyy-MM-dd HH:mm:ss')
                    Hostname            = $Server.Hostname
                    IP                  = $Server.IP
                    AddressUsed         = $Address
                    DiscoveryStatus     = $DiscoveryStatus
                    ManagerModel        = $FirmwareInfo.ManagerModel
                    InstalledVersion    = $FirmwareInfo.iLOFirmwareVersion
                    InstalledNormalized = $null
                    TargetGeneration    = $FirmwareInfo.ManagerModel
                    TargetVersion       = $null
                    TargetNormalized    = $null
                    FirmwareFile        = $null
                    FirmwarePath        = $null
                    ExpectedSHA256      = $null
                    FirmwareSHA256      = $null
                    HashVerified        = $false
                    TargetEnabled       = $false
                    FirmwareExists      = $false
                    Compatible          = $false
                    CompatibilityStatus = 'MULTIPLE_TARGETS'
                    VersionComparison   = $null
                    VersionStatus       = $null
                    UpdateRequired      = $false
                    AllowUpdate         = $Server.AllowUpdate
                    UpdateApproved      = $false
                    PlanStatus          = 'ERROR'
                    Reason              = "Für '$($FirmwareInfo.ManagerModel)' wurden mehrere Firmware-Targets gefunden."
                }
            }

            # ------------------------------------------------
            # Genau ein Target gefunden
            # ------------------------------------------------

            else {

                try {
                    $GeneratedPlan = Get-iLOUpdatePlan `
                        -Hostname $Server.Hostname `
                        -ManagerModel $FirmwareInfo.ManagerModel `
                        -InstalledVersion $FirmwareInfo.iLOFirmwareVersion `
                        -Target $MatchingTargets[0] `
                        -AllowUpdate $Server.AllowUpdate

                    $PlanResult = [PSCustomObject]@{
                        Timestamp           = $FinishedAt.ToString('yyyy-MM-dd HH:mm:ss')
                        Hostname            = $Server.Hostname
                        IP                  = $Server.IP
                        AddressUsed         = $Address
                        DiscoveryStatus     = $DiscoveryStatus
                        ManagerModel        = $GeneratedPlan.ManagerModel
                        InstalledVersion    = $GeneratedPlan.InstalledVersion
                        InstalledNormalized = $GeneratedPlan.InstalledNormalized
                        TargetGeneration    = $GeneratedPlan.TargetGeneration
                        TargetVersion       = $GeneratedPlan.TargetVersion
                        TargetNormalized    = $GeneratedPlan.TargetNormalized
                        FirmwareFile        = $GeneratedPlan.FirmwareFile
                        FirmwarePath        = $GeneratedPlan.FirmwarePath
                        ExpectedSHA256      = $GeneratedPlan.ExpectedSHA256
                        FirmwareSHA256      = $GeneratedPlan.FirmwareSHA256
                        HashVerified        = $GeneratedPlan.HashVerified
                        TargetEnabled       = $GeneratedPlan.TargetEnabled
                        FirmwareExists      = $GeneratedPlan.FirmwareExists
                        Compatible          = $GeneratedPlan.Compatible
                        CompatibilityStatus = $GeneratedPlan.CompatibilityStatus
                        VersionComparison   = $GeneratedPlan.VersionComparison
                        VersionStatus       = $GeneratedPlan.VersionStatus
                        UpdateRequired      = $GeneratedPlan.UpdateRequired
                        AllowUpdate         = $GeneratedPlan.AllowUpdate
                        UpdateApproved      = $GeneratedPlan.UpdateApproved
                        PlanStatus          = $GeneratedPlan.PlanStatus
                        Reason              = $GeneratedPlan.Reason
                    }
                }
                catch {
                    $PlanResult = [PSCustomObject]@{
                        Timestamp           = $FinishedAt.ToString('yyyy-MM-dd HH:mm:ss')
                        Hostname            = $Server.Hostname
                        IP                  = $Server.IP
                        AddressUsed         = $Address
                        DiscoveryStatus     = $DiscoveryStatus
                        ManagerModel        = $FirmwareInfo.ManagerModel
                        InstalledVersion    = $FirmwareInfo.iLOFirmwareVersion
                        InstalledNormalized = $null
                        TargetGeneration    = $null
                        TargetVersion       = $null
                        TargetNormalized    = $null
                        FirmwareFile        = $null
                        FirmwarePath        = $null
                        ExpectedSHA256      = $null
                        FirmwareSHA256      = $null
                        HashVerified        = $false
                        TargetEnabled       = $false
                        FirmwareExists      = $false
                        Compatible          = $false
                        CompatibilityStatus = $null
                        VersionComparison   = $null
                        VersionStatus       = $null
                        UpdateRequired      = $false
                        AllowUpdate         = $Server.AllowUpdate
                        UpdateApproved      = $false
                        PlanStatus          = 'ERROR'
                        Reason              = "Update-Plan konnte nicht erzeugt werden: $($_.Exception.Message)"
                    }
                }
            }
        }

        $PlanResults.Add($PlanResult)

        # ----------------------------------------------------
        # Planstatus protokollieren
        # ----------------------------------------------------

        switch ($PlanResult.PlanStatus) {

            'APPROVED' {
                Write-iLOLog `
                    -Level SUCCESS `
                    -Server $Server.Hostname `
                    -Message "Planstatus APPROVED: $($PlanResult.Reason)" `
                    -LogPath $LogPath
            }

            'CURRENT' {
                Write-iLOLog `
                    -Level SUCCESS `
                    -Server $Server.Hostname `
                    -Message "Planstatus CURRENT: $($PlanResult.Reason)" `
                    -LogPath $LogPath
            }

            'NOT_APPROVED' {
                Write-iLOLog `
                    -Level WARNING `
                    -Server $Server.Hostname `
                    -Message "Planstatus NOT_APPROVED: $($PlanResult.Reason)" `
                    -LogPath $LogPath
            }

            'NEWER_THAN_TARGET' {
                Write-iLOLog `
                    -Level WARNING `
                    -Server $Server.Hostname `
                    -Message "Planstatus NEWER_THAN_TARGET: $($PlanResult.Reason)" `
                    -LogPath $LogPath
            }

            'INCOMPATIBLE' {
                Write-iLOLog `
                    -Level ERROR `
                    -Server $Server.Hostname `
                    -Message "Planstatus INCOMPATIBLE: $($PlanResult.Reason)" `
                    -LogPath $LogPath
            }

            default {
                Write-iLOLog `
                    -Level ERROR `
                    -Server $Server.Hostname `
                    -Message "Planstatus ERROR: $($PlanResult.Reason)" `
                    -LogPath $LogPath
            }
        }
    }
}

# ------------------------------------------------------------
# 12. CSV-Abschlussreport erzeugen
# ------------------------------------------------------------

if ($Mode -eq 'Plan') {
    $ReportData = $PlanResults
}
else {
    $ReportData = $DiscoveryResults
}

try {
    $ReportData |
        Export-Csv `
            -LiteralPath $ReportPath `
            -NoTypeInformation `
            -Encoding utf8 `
            -Delimiter ';' `
            -ErrorAction Stop
}
catch {
    Write-iLOLog `
        -Level ERROR `
        -Message "$Mode-Report konnte nicht geschrieben werden: $($_.Exception.Message)" `
        -LogPath $LogPath

    throw
}

# ------------------------------------------------------------
# 13. Abschlussstatistik
# ------------------------------------------------------------

if ($Mode -eq 'Plan') {

    $ApprovedCount = @(
        $PlanResults |
            Where-Object PlanStatus -eq 'APPROVED'
    ).Count

    $NotApprovedCount = @(
        $PlanResults |
            Where-Object PlanStatus -eq 'NOT_APPROVED'
    ).Count

    $CurrentCount = @(
        $PlanResults |
            Where-Object PlanStatus -eq 'CURRENT'
    ).Count

    $NewerCount = @(
        $PlanResults |
            Where-Object PlanStatus -eq 'NEWER_THAN_TARGET'
    ).Count

    $IncompatibleCount = @(
        $PlanResults |
            Where-Object PlanStatus -eq 'INCOMPATIBLE'
    ).Count

    $PlanErrorCount = @(
        $PlanResults |
            Where-Object PlanStatus -eq 'ERROR'
    ).Count

    Write-iLOLog `
        -Level INFO `
        -Message (
            "Planning abgeschlossen. " +
            "Freigegeben: $ApprovedCount, " +
            "nicht freigegeben: $NotApprovedCount, " +
            "aktuell: $CurrentCount, " +
            "neuer als Ziel: $NewerCount, " +
            "inkompatibel: $IncompatibleCount, " +
            "Fehler: $PlanErrorCount."
        ) `
        -LogPath $LogPath
}
else {

    $SuccessCount = @(
        $DiscoveryResults |
            Where-Object Status -eq 'SUCCESS'
    ).Count

    $PartialCount = @(
        $DiscoveryResults |
            Where-Object Status -eq 'PARTIAL'
    ).Count

    $FailedCount = @(
        $DiscoveryResults |
            Where-Object Status -eq 'FAILED'
    ).Count

    Write-iLOLog `
        -Level INFO `
        -Message (
            "Discovery abgeschlossen. " +
            "Erfolgreich: $SuccessCount, " +
            "teilweise: $PartialCount, " +
            "fehlgeschlagen: $FailedCount."
        ) `
        -LogPath $LogPath
}

Write-iLOLog `
    -Level INFO `
    -Message "Logdatei: $LogPath" `
    -LogPath $LogPath

Write-iLOLog `
    -Level INFO `
    -Message "CSV-Report: $ReportPath" `
    -LogPath $LogPath

# ------------------------------------------------------------
# 14. Ergebnis auf der Konsole anzeigen
# ------------------------------------------------------------

if ($Mode -eq 'Plan') {

    $PlanResults |
        Format-Table `
            Hostname,
            ManagerModel,
            InstalledNormalized,
            TargetNormalized,
            VersionStatus,
            AllowUpdate,
            PlanStatus `
            -AutoSize
}
else {

    $DiscoveryResults |
        Format-Table `
            Hostname,
            IP,
            Status,
            Model,
            SerialNumber,
            iLOFirmwareVersion,
            PowerState,
            DurationSeconds `
            -AutoSize
}