#Requires -Version 7.0

<#
.SYNOPSIS
    Führt die HPE-iLO-Discovery über eine CSV-Serverliste aus.

.DESCRIPTION
    Lädt die modularen Funktionen des ilo-update-Projekts und führt
    für alle aktivierten Server eine ausschließlich lesende
    Redfish-Discovery durch.

    Der aktuelle Entwicklungsstand unterstützt nur den Modus Discovery.

    Pro Server werden geprüft beziehungsweise ermittelt:

    - Redfish-Verbindung
    - Authentifizierung
    - HPE-Produkt
    - Systeminformationen
    - iLO-Modell
    - installierte iLO-Firmware
    - Anzahl der Firmware-Inventareinträge

    Ergebnisse werden protokolliert und als CSV-Datei exportiert.

.PARAMETER Mode
    Betriebsmodus des Skripts.

    Aktuell unterstützt:
    Discovery

.PARAMETER ConfigurationPath
    Pfad zur produktiven Serverliste.

.PARAMETER CredentialPath
    Pfad zur lokalen Credential-Datei.

.PARAMETER OutputDirectory
    Verzeichnis für Logdateien und CSV-Berichte.

.PARAMETER TimeoutSec
    Timeout je Redfish-Anfrage in Sekunden.

.PARAMETER SkipCertificateCheck
    Überspringt die TLS-Zertifikatsprüfung.

.PARAMETER UseIPAddress
    Verwendet die IP-Adresse aus der CSV statt des Hostnamens
    für die Redfish-Verbindung.

.EXAMPLE
    .\Update-HPEiLOFirmware.ps1 `
        -Mode Discovery `
        -SkipCertificateCheck `
        -Verbose

.EXAMPLE
    .\Update-HPEiLOFirmware.ps1 `
        -Mode Discovery `
        -UseIPAddress `
        -SkipCertificateCheck `
        -TimeoutSec 20

.OUTPUTS
    CSV-Abschlussreport im konfigurierten Ausgabeverzeichnis.
#>

[CmdletBinding()]
param (
    [Parameter()]
    [ValidateSet('Discovery')]
    [string]$Mode = 'Discovery',

    [Parameter()]
    [string]$ConfigurationPath,

    [Parameter()]
    [string]$CredentialPath,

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

if ([STRING]::IsNullOrWhiteSpace($ConfigurationPath)) {
    $ConfigurationPath = Join-Path `
        -Path $PSScriptRoot `
        -ChildPath 'config\ilo-hosts.csv'
}

if ([STRING]::IsNullOrWhiteSpace($CredentialPath)) {
    $CredentialPath = Join-Path `
        -Path $PSScriptRoot `
        -ChildPath 'config\ilo-credential.xml'
}

if ([STRING]::IsNullOrWhiteSpace($OutputDirectory)) {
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

$LogPath = Join-Path `
    -Path $OutputDirectory `
    -ChildPath "ilo-discovery_$RunTimestamp.log"

$ReportPath = Join-Path `
    -Path $OutputDirectory `
    -ChildPath "ilo-discovery_$RunTimestamp.csv"

# ------------------------------------------------------------
# 6. Start protokollieren
# ------------------------------------------------------------

Write-iLOLog `
    -Level INFO `
    -Message "HPE iLO Discovery wird gestartet." `
    -LogPath $LogPath

Write-iLOLog `
    -Level INFO `
    -Message "Betriebsmodus: $Mode" `
    -LogPath $LogPath

Write-iLOLog `
    -Level INFO `
    -Message "Serverkonfiguration: $ConfigurationPath" `
    -LogPath $LogPath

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
# 8. Aktivierte Server bestimmen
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
    -Message "$($EnabledServers.Count) Server sind für Discovery aktiviert." `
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
        -Message "Es sind keine Server für die Discovery aktiviert." `
        -LogPath $LogPath

    return
}

# ------------------------------------------------------------
# 9. Ergebnisliste vorbereiten
# ------------------------------------------------------------

$DiscoveryResults = [System.Collections.Generic.List[object]]::new()

$CurrentServerNumber = 0

# ------------------------------------------------------------
# 10. Aktivierte Server sequenziell verarbeiten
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
        -Message "Discovery wird gestartet ($CurrentServerNumber von $($EnabledServers.Count))." `
        -LogPath $LogPath

    # --------------------------------------------------------
    # Ergebnisvariablen für diesen Server
    # --------------------------------------------------------

    $Connection       = $null
    $SystemInfo       = $null
    $FirmwareInfo     = $null
    $DiscoveryStatus  = 'FAILED'
    $DiscoveryError   = $null
    $StartedAt        = Get-Date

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

    $Connection = Test-iLOConnection @ConnectionParameters

    if (-not $Connection.Ready) {

        $DiscoveryError = $Connection.Error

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
                Address     = $Address
                Credential  = $Credential
                SystemsUri  = $Connection.SystemsUri
                TimeoutSec  = $TimeoutSec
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
            $DiscoveryError = "Systeminformationen konnten nicht gelesen werden: $($_.Exception.Message)"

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
                $DiscoveryError = "Firmwareinformationen konnten nicht gelesen werden: $($_.Exception.Message)"

                Write-iLOLog `
                    -Level ERROR `
                    -Server $Server.Hostname `
                    -Message $DiscoveryError `
                    -LogPath $LogPath
            }
        }

        # ----------------------------------------------------
        # Status bestimmen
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
    # Ergebnisobjekt erzeugen
    # --------------------------------------------------------

    if ($null -eq $Connection) {
    $Connection = [PSCustomObject]@{
        Reachable        = $false
        RedfishAvailable = $false
        Authenticated    = $false
        Vendor           = $null
        Product          = $null
        RedfishVersion   = $null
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
    }
}

    $DiscoveryResult = [PSCustomObject]@{
        Timestamp             = $FinishedAt.ToString('yyyy-MM-dd HH:mm:ss')
        Hostname              = $Server.Hostname
        IP                    = $Server.IP
        AddressUsed           = $Address
        Enabled               = $Server.Enabled
        AllowUpdate           = $Server.AllowUpdate
        Status                = $DiscoveryStatus
        Reachable             = $Connection.Reachable
        RedfishAvailable      = $Connection.RedfishAvailable
        Authenticated         = $Connection.Authenticated
        Vendor                = $Connection.Vendor
        Product               = $Connection.Product
        RedfishVersion        = $Connection.RedfishVersion
        SystemUri             = $SystemInfo.SystemUri
        SystemName            = $SystemInfo.Name
        OperatingSystemHost   = $SystemInfo.HostName
        Manufacturer          = $SystemInfo.Manufacturer
        Model                 = $SystemInfo.Model
        SerialNumber          = $SystemInfo.SerialNumber
        SKU                   = $SystemInfo.SKU
        UUID                  = $SystemInfo.UUID
        PowerState            = $SystemInfo.PowerState
        BIOSVersion           = $SystemInfo.BIOSVersion
        ManagerUri            = $FirmwareInfo.ManagerUri
        ManagerName           = $FirmwareInfo.ManagerName
        ManagerModel          = $FirmwareInfo.ManagerModel
        iLOFirmwareVersion    = $FirmwareInfo.iLOFirmwareVersion
        FirmwareInventoryUri  = $FirmwareInfo.FirmwareInventoryUri
        FirmwareInventoryCount = $FirmwareInfo.FirmwareInventoryCount
        DurationSeconds       = $DurationSeconds
        Error                 = $DiscoveryError
    }

    $DiscoveryResults.Add($DiscoveryResult)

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
}

# ------------------------------------------------------------
# 11. CSV-Abschlussreport erzeugen
# ------------------------------------------------------------

try {
    $DiscoveryResults |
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
        -Message "Discovery-Report konnte nicht geschrieben werden: $($_.Exception.Message)" `
        -LogPath $LogPath

    throw
}

# ------------------------------------------------------------
# 12. Abschlussstatistik
# ------------------------------------------------------------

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
    -Message "Discovery abgeschlossen. Erfolgreich: $SuccessCount, teilweise: $PartialCount, fehlgeschlagen: $FailedCount." `
    -LogPath $LogPath

Write-iLOLog `
    -Level INFO `
    -Message "Logdatei: $LogPath" `
    -LogPath $LogPath

Write-iLOLog `
    -Level INFO `
    -Message "CSV-Report: $ReportPath" `
    -LogPath $LogPath

# ------------------------------------------------------------
# 13. Ergebnis auf der Konsole anzeigen
# ------------------------------------------------------------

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