#Requires -Version 7.0

function Wait-iLOUpdateServiceReady {

    <#
    .SYNOPSIS
        Wartet read-only auf einen definierten Zustand des HPE iLO UpdateService.

    .DESCRIPTION
        Fragt den Redfish UpdateService eines HPE iLO wiederholt
        ausschließlich per HTTP GET ab.

        Die Funktion verändert keinerlei Ressourcen.

        Ausgewertet wird bevorzugt:

        Oem.Hpe.State

        Typische HPE-Zustände sind unter anderem:

        - Idle
        - Uploading
        - Verifying
        - Writing
        - Updating
        - Complete
        - Error

        Für den RepositoryOnly-Upload wird die Funktion insbesondere
        zwischen mehreren Upload-Sections verwendet.

        Ein erfolgreicher Rückgabestatus bedeutet lediglich, dass der
        UpdateService einen akzeptierten Endzustand erreicht hat.
        Die Funktion startet selbst keinerlei Firmwareoperation.

    .PARAMETER Address
        Hostname oder IP-Adresse des HPE iLO.

    .PARAMETER Credential
        PSCredential für die Authentifizierung.

    .PARAMETER UpdateServiceUri
        URI des Redfish UpdateService.

        Standard:
        /redfish/v1/UpdateService/

    .PARAMETER ReadyStates
        Zustände, die als erfolgreich abgeschlossen beziehungsweise
        bereit interpretiert werden.

        Standard:
        Complete
        Idle

    .PARAMETER ErrorStates
        Zustände, die einen sofortigen Fehler darstellen.

        Standard:
        Error

    .PARAMETER TimeoutSec
        Maximale Gesamtdauer des Pollings.

        Standard:
        180 Sekunden

    .PARAMETER PollIntervalSec
        Wartezeit zwischen zwei GET-Abfragen.

        Standard:
        2 Sekunden

    .PARAMETER RequestTimeoutSec
        Timeout einer einzelnen GET-Anfrage.

        Standard:
        30 Sekunden

    .PARAMETER SkipCertificateCheck
        Überspringt bei Bedarf die TLS-Zertifikatsprüfung.

    .EXAMPLE
        $ReadyResult = Wait-iLOUpdateServiceReady `
            -Address "ilo-beta-mountain.opti-net.at" `
            -Credential $Credential `
            -UpdateServiceUri "/redfish/v1/UpdateService/" `
            -SkipCertificateCheck `
            -Verbose

    .OUTPUTS
        PSCustomObject

        Eigenschaften:

        Address
        UpdateServiceUri
        InitialState
        FinalState
        Ready
        ErrorDetected
        TimedOut
        PollCount
        DurationSeconds
        LastResult
        Error
    #>

    [CmdletBinding()]
    param (
        [Parameter(Mandatory)]
        [ValidateNotNullOrEmpty()]
        [string]$Address,

        [Parameter(Mandatory)]
        [ValidateNotNull()]
        [System.Management.Automation.PSCredential]$Credential,

        [Parameter()]
        [ValidateNotNullOrEmpty()]
        [string]$UpdateServiceUri = '/redfish/v1/UpdateService/',

        [Parameter()]
        [ValidateNotNullOrEmpty()]
        [string[]]$ReadyStates = @(
            'Complete'
            'Idle'
        ),

        [Parameter()]
        [ValidateNotNullOrEmpty()]
        [string[]]$ErrorStates = @(
            'Error'
        ),

        [Parameter()]
        [ValidateRange(1, 3600)]
        [int]$TimeoutSec = 180,

        [Parameter()]
        [ValidateRange(1, 60)]
        [int]$PollIntervalSec = 2,

        [Parameter()]
        [ValidateRange(1, 300)]
        [int]$RequestTimeoutSec = 30,

        [Parameter()]
        [switch]$SkipCertificateCheck
    )

    Set-StrictMode -Version Latest

    # ------------------------------------------------------------
    # 1. Eingaben normalisieren
    # ------------------------------------------------------------

    if ([string]::IsNullOrWhiteSpace($Address)) {
        throw 'Für die UpdateService-Abfrage wurde keine iLO-Adresse angegeben.'
    }

    if ([string]::IsNullOrWhiteSpace($UpdateServiceUri)) {
        throw 'Die UpdateServiceUri darf nicht leer sein.'
    }

    $Address = $Address.Trim()
    $UpdateServiceUri = $UpdateServiceUri.Trim()

    if (-not $UpdateServiceUri.StartsWith('/')) {
        $UpdateServiceUri = "/$UpdateServiceUri"
    }

    $NormalizedReadyStates = @(
        $ReadyStates |
            ForEach-Object {
                if (-not [string]::IsNullOrWhiteSpace($_)) {
                    $_.Trim()
                }
            } |
            Where-Object {
                -not [string]::IsNullOrWhiteSpace($_)
            } |
            Select-Object -Unique
    )

    $NormalizedErrorStates = @(
        $ErrorStates |
            ForEach-Object {
                if (-not [string]::IsNullOrWhiteSpace($_)) {
                    $_.Trim()
                }
            } |
            Where-Object {
                -not [string]::IsNullOrWhiteSpace($_)
            } |
            Select-Object -Unique
    )

    if ($NormalizedReadyStates.Count -eq 0) {
        throw 'Es wurde kein gültiger ReadyState angegeben.'
    }

    if ($NormalizedErrorStates.Count -eq 0) {
        throw 'Es wurde kein gültiger ErrorState angegeben.'
    }

    # ------------------------------------------------------------
    # 2. Abhängigkeit prüfen
    # ------------------------------------------------------------

    $InvokeCommand = Get-Command `
        -Name 'Invoke-iLORedfishRequest' `
        -CommandType Function `
        -ErrorAction SilentlyContinue

    if ($null -eq $InvokeCommand) {
        throw "Die erforderliche Funktion 'Invoke-iLORedfishRequest' ist nicht geladen."
    }

    # ------------------------------------------------------------
    # 3. Request-Parameter vorbereiten
    # ------------------------------------------------------------

    $RequestParameters = @{
        Address    = $Address
        Credential = $Credential
        Path       = $UpdateServiceUri
        TimeoutSec = $RequestTimeoutSec
    }

    if ($SkipCertificateCheck) {
        $RequestParameters['SkipCertificateCheck'] = $true
    }

    # ------------------------------------------------------------
    # 4. Statuswerte vorbereiten
    # ------------------------------------------------------------

    $StartedAt = Get-Date
    $Deadline = $StartedAt.AddSeconds($TimeoutSec)

    $InitialState = $null
    $FinalState = $null

    $Ready = $false
    $ErrorDetected = $false
    $TimedOut = $false

    $PollCount = 0

    $LastResult = $null
    $LastError = $null

    $PreviousState = $null

    # ------------------------------------------------------------
    # 5. UpdateService pollen
    # ------------------------------------------------------------

    do {

        $PollCount++

        try {
            $LastResult = Invoke-iLORedfishRequest `
                @RequestParameters

            $LastError = $null
        }
        catch {
            $LastError = $_.Exception.Message

            Write-Verbose (
                "UpdateService-Abfrage $PollCount ist fehlgeschlagen: " +
                $LastError
            )

            if ((Get-Date) -ge $Deadline) {
                $TimedOut = $true
                break
            }

            Start-Sleep -Seconds $PollIntervalSec
            continue
        }

        # --------------------------------------------------------
        # State bevorzugt unter Oem.Hpe.State auslesen
        # --------------------------------------------------------

        $CurrentState = $null

        if (
            $LastResult.PSObject.Properties.Name -contains 'Oem' -and
            $null -ne $LastResult.Oem -and
            $LastResult.Oem.PSObject.Properties.Name -contains 'Hpe' -and
            $null -ne $LastResult.Oem.Hpe -and
            $LastResult.Oem.Hpe.PSObject.Properties.Name -contains 'State'
        ) {
            $CurrentState = [string]$LastResult.Oem.Hpe.State
        }

        # --------------------------------------------------------
        # Fallback auf direktes State
        # --------------------------------------------------------

        if (
            [string]::IsNullOrWhiteSpace($CurrentState) -and
            $LastResult.PSObject.Properties.Name -contains 'State'
        ) {
            $CurrentState = [string]$LastResult.State
        }

        if (-not [string]::IsNullOrWhiteSpace($CurrentState)) {
            $CurrentState = $CurrentState.Trim()
        }

        if (
            $null -eq $InitialState -and
            -not [string]::IsNullOrWhiteSpace($CurrentState)
        ) {
            $InitialState = $CurrentState
        }

        $FinalState = $CurrentState

        # --------------------------------------------------------
        # Nur Statuswechsel ausführlich melden
        # --------------------------------------------------------

        if (
            -not [string]::IsNullOrWhiteSpace($CurrentState) -and
            (
                [string]::IsNullOrWhiteSpace($PreviousState) -or
                -not $CurrentState.Equals(
                    $PreviousState,
                    [System.StringComparison]::OrdinalIgnoreCase
                )
            )
        ) {
            Write-Verbose (
                "UpdateService-Status auf '$Address': " +
                "$CurrentState"
            )

            $PreviousState = $CurrentState
        }

                # --------------------------------------------------------
        # Fehlerstatus?
        # --------------------------------------------------------

        if (
            -not [string]::IsNullOrWhiteSpace($CurrentState) -and
            $NormalizedErrorStates -contains $CurrentState
        ) {
            $ErrorDetected = $true
            break
        }

        # --------------------------------------------------------
        # ReadyState?
        # --------------------------------------------------------

        if (
            -not [string]::IsNullOrWhiteSpace($CurrentState) -and
            $NormalizedReadyStates -contains $CurrentState
        ) {
            $Ready = $true
            break
        }

        # --------------------------------------------------------
        # Timeout?
        # --------------------------------------------------------

        if ((Get-Date) -ge $Deadline) {
            $TimedOut = $true
            break
        }

        Start-Sleep -Seconds $PollIntervalSec
    }
    while ((Get-Date) -lt $Deadline)

    # ------------------------------------------------------------
    # 6. Timeout nach Schleifenende absichern
    # ------------------------------------------------------------

    if (
        -not $Ready -and
        -not $ErrorDetected -and
        (Get-Date) -ge $Deadline
    ) {
        $TimedOut = $true
    }

    # ------------------------------------------------------------
    # 7. Laufzeit bestimmen
    # ------------------------------------------------------------

    $FinishedAt = Get-Date

    $DurationSeconds = [Math]::Round(
        ($FinishedAt - $StartedAt).TotalSeconds,
        2
    )

    # ------------------------------------------------------------
    # 8. Fehlerbeschreibung erzeugen
    # ------------------------------------------------------------

    $ResultError = $null

    if ($ErrorDetected) {

        $ResultError = (
            "Der UpdateService meldet den Fehlerstatus " +
            "'$FinalState'."
        )
    }
    elseif ($TimedOut) {

        if (
            -not [string]::IsNullOrWhiteSpace(
                $LastError
            )
        ) {
            $ResultError = (
                "Timeout nach $TimeoutSec Sekunden. " +
                "Letzter GET-Fehler: $LastError"
            )
        }
        elseif (
            [string]::IsNullOrWhiteSpace(
                $FinalState
            )
        ) {
            $ResultError = (
                "Timeout nach $TimeoutSec Sekunden. " +
                'Es konnte kein auswertbarer UpdateService-Status ermittelt werden.'
            )
        }
        else {
            $ResultError = (
                "Timeout nach $TimeoutSec Sekunden. " +
                "Letzter UpdateService-Status: '$FinalState'."
            )
        }
    }
    elseif (-not $Ready) {

        $ResultError = (
            'Der UpdateService hat keinen akzeptierten ReadyState erreicht.'
        )
    }

    # ------------------------------------------------------------
    # 9. Ergebnis zurückgeben
    # ------------------------------------------------------------

    return [PSCustomObject]@{
        PSTypeName         = 'iLO.UpdateServiceReadyResult'
        Address            = $Address
        UpdateServiceUri   = $UpdateServiceUri
        ReadyStates        = $NormalizedReadyStates
        ErrorStates        = $NormalizedErrorStates

        InitialState       = $InitialState
        FinalState         = $FinalState

        Ready              = $Ready
        ErrorDetected      = $ErrorDetected
        TimedOut           = $TimedOut

        PollCount          = $PollCount
        DurationSeconds    = $DurationSeconds

        LastResult         = $LastResult
        Error              = $ResultError
    }
}