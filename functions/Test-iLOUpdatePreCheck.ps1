#Requires -Version 7.0

function Test-iLOUpdatePreCheck {

    <#
    .SYNOPSIS
        Prüft alle Sicherheitsvoraussetzungen vor einem HPE iLO Firmwareupdate.

    .DESCRIPTION
        Bildet die letzte read-only Sicherheitsschranke vor einer
        schreibenden Firmwareoperation.

        Die Funktion prüft insbesondere:

        - explizite Serverauswahl
        - Enabled
        - AllowUpdate
        - DiscoveryStatus
        - technische Kompatibilität
        - VersionStatus
        - PlanStatus
        - Firmwaredatei vorhanden
        - offizieller Hersteller-Hash gültig
        - Planning-Hash gültig
        - Firmwaredatei unmittelbar vor Update erneut gehasht
        - offizieller Hash entspricht dem Planning-Hash
        - offizieller Hash entspricht dem aktuellen Hash
        - Planning-Hash entspricht dem aktuellen Hash

        Alle Blockierungsgründe werden gesammelt.

        Die Funktion führt keine Redfish-Schreiboperation aus.

    .PARAMETER Server
        Serverobjekt aus Import-iLOConfiguration.

    .PARAMETER Plan
        Planobjekt aus Get-iLOUpdatePlan beziehungsweise dem Planning-Lauf.

        Das Objekt muss mindestens enthalten:

        - Hostname
        - DiscoveryStatus
        - Compatible
        - VersionStatus
        - PlanStatus
        - FirmwarePath
        - FirmwareExists
        - ExpectedSHA256
        - FirmwareSHA256
        - HashVerified

    .PARAMETER SelectedServer
        Hostname des explizit ausgewählten Servers.

    .OUTPUTS
        PSCustomObject
    #>

    [CmdletBinding()]
    param (
        [Parameter(Mandatory)]
        [ValidateNotNull()]
        [PSObject]$Server,

        [Parameter(Mandatory)]
        [ValidateNotNull()]
        [PSObject]$Plan,

        [Parameter(Mandatory)]
        [ValidateNotNullOrEmpty()]
        [string]$SelectedServer,

        [Parameter(Mandatory)]
        [ValidateSet(
            'SUCCESS',
            'PARTIAL',
            'FAILED'
        )]
        [string]$DiscoveryStatus
    )

    Set-StrictMode -Version Latest

    # ------------------------------------------------------------
    # 1. Standardwerte vorbereiten
    # ------------------------------------------------------------

    $BlockingReasons = [System.Collections.Generic.List[string]]::new()

    $Hostname = $null
    $IPAddress = $null
    $Enabled = $false
    $AllowUpdate = $false

    $Compatible = $false
    $VersionStatus = $null
    $PlanStatus = $null

    $FirmwarePath = $null
    $FirmwareExists = $false
    $FirmwareExistsCurrent = $false

    $ExpectedSHA256 = $null
    $PlanningSHA256 = $null
    $CurrentSHA256 = $null

    $ExpectedHashValid = $false
    $PlanningHashValid = $false
    $CurrentHashValid = $false

    $PlanningMatchesExpected = $false
    $CurrentMatchesExpected = $false
    $CurrentMatchesPlanning = $false
    $AllHashesMatch = $false

    $PlanHashVerified = $false
    $ServerSelected = $false
    $UpdateReady = $false

    # ------------------------------------------------------------
    # 2. SelectedServer prüfen
    # ------------------------------------------------------------

    if ([string]::IsNullOrWhiteSpace($SelectedServer)) {
        throw 'Der explizit ausgewählte Server darf nicht leer sein.'
    }

    $SelectedServer = $SelectedServer.Trim()

    # ------------------------------------------------------------
    # 3. Serverobjekt prüfen
    # ------------------------------------------------------------

    $RequiredServerProperties = @(
        'Hostname'
        'IP'
        'Enabled'
        'AllowUpdate'
    )

    foreach ($PropertyName in $RequiredServerProperties) {

        if ($Server.PSObject.Properties.Name -notcontains $PropertyName) {
            throw "Dem Serverobjekt fehlt die erforderliche Eigenschaft '$PropertyName'."
        }
    }

    $Hostname = [string]$Server.Hostname
    $IPAddress = [string]$Server.IP
    $Enabled = [bool]$Server.Enabled
    $AllowUpdate = [bool]$Server.AllowUpdate

    if ([string]::IsNullOrWhiteSpace($Hostname)) {
        throw 'Das Serverobjekt enthält keinen gültigen Hostnamen.'
    }

    $Hostname = $Hostname.Trim()

    if (-not [string]::IsNullOrWhiteSpace($IPAddress)) {
        $IPAddress = $IPAddress.Trim()
    }

    # ------------------------------------------------------------
    # 4. Serverauswahl und Freigaben prüfen
    # ------------------------------------------------------------

    $ServerSelected = $Hostname.Equals(
        $SelectedServer,
        [System.StringComparison]::OrdinalIgnoreCase
    )

    if (-not $ServerSelected) {
        $BlockingReasons.Add(
            "Der ausgewählte Server '$SelectedServer' entspricht nicht dem Server '$Hostname'."
        )
    }

    if (-not $Enabled) {
        $BlockingReasons.Add(
            "Der Server '$Hostname' ist nicht aktiviert: Enabled=False."
        )
    }

    if (-not $AllowUpdate) {
        $BlockingReasons.Add(
            "Der Server '$Hostname' ist nicht für Updates freigegeben: AllowUpdate=False."
        )
    }

    # ------------------------------------------------------------
    # 5. Planobjekt prüfen
    # ------------------------------------------------------------

    $RequiredPlanProperties = @(
    'Hostname'
    'Compatible'
    'VersionStatus'
    'PlanStatus'
    'FirmwarePath'
    'FirmwareExists'
    'ExpectedSHA256'
    'FirmwareSHA256'
    'HashVerified'
)

    foreach ($PropertyName in $RequiredPlanProperties) {

        if ($Plan.PSObject.Properties.Name -notcontains $PropertyName) {
            throw "Dem Planobjekt fehlt die erforderliche Eigenschaft '$PropertyName'."
        }
    }

    $PlanHostname = [string]$Plan.Hostname
    $Compatible = [bool]$Plan.Compatible
    $VersionStatus = [string]$Plan.VersionStatus
    $PlanStatus = [string]$Plan.PlanStatus
    $FirmwarePath = [string]$Plan.FirmwarePath
    $FirmwareExists = [bool]$Plan.FirmwareExists
    $ExpectedSHA256 = [string]$Plan.ExpectedSHA256
    $PlanningSHA256 = [string]$Plan.FirmwareSHA256
    $PlanHashVerified = [bool]$Plan.HashVerified

    # ------------------------------------------------------------
    # 6. Server und Plan müssen zusammengehören
    # ------------------------------------------------------------

    if ([string]::IsNullOrWhiteSpace($PlanHostname)) {
        $BlockingReasons.Add(
            'Das Planobjekt enthält keinen Hostnamen.'
        )
    }
    else {

        $PlanHostname = $PlanHostname.Trim()

        if (
            -not $Hostname.Equals(
                $PlanHostname,
                [System.StringComparison]::OrdinalIgnoreCase
            )
        ) {
            $BlockingReasons.Add(
                "Das Planobjekt gehört zu '$PlanHostname' und nicht zu '$Hostname'."
            )
        }
    }

    # ------------------------------------------------------------
    # 7. Planning-Zustand prüfen
    # ------------------------------------------------------------

    if (
        [string]::IsNullOrWhiteSpace($DiscoveryStatus) -or
        $DiscoveryStatus -ne 'SUCCESS'
    ) {
        $BlockingReasons.Add(
            "DiscoveryStatus ist nicht SUCCESS: '$DiscoveryStatus'."
        )
    }

    if (-not $Compatible) {
        $BlockingReasons.Add(
            'Das Firmware-Target ist nicht als kompatibel bestätigt.'
        )
    }

    if ([string]::IsNullOrWhiteSpace($VersionStatus)) {
        $BlockingReasons.Add(
            'VersionStatus ist nicht vorhanden.'
        )
    }
    else {

        switch ($VersionStatus) {

            'UPDATE' {
                # Erwarteter Zustand.
            }

            'CURRENT' {
                $BlockingReasons.Add(
                    'Die installierte Firmware entspricht bereits der Zielversion: VersionStatus=CURRENT.'
                )
            }

            'NEWER_THAN_TARGET' {
                $BlockingReasons.Add(
                    'Die installierte Firmware ist neuer als die Zielversion: VersionStatus=NEWER_THAN_TARGET. Downgrade wird blockiert.'
                )
            }

            default {
                $BlockingReasons.Add(
                    "VersionStatus ist nicht UPDATE: '$VersionStatus'."
                )
            }
        }
    }

    if ([string]::IsNullOrWhiteSpace($PlanStatus)) {
        $BlockingReasons.Add(
            'PlanStatus ist nicht vorhanden.'
        )
    }
    elseif ($PlanStatus -ne 'APPROVED') {
        $BlockingReasons.Add(
            "PlanStatus ist nicht APPROVED: '$PlanStatus'."
        )
    }

    if (-not $PlanHashVerified) {
        $BlockingReasons.Add(
            'Das Planning-Ergebnis bestätigt den Hersteller-Hash nicht: HashVerified=False.'
        )
    }

    # ------------------------------------------------------------
    # 8. Firmwaredatei aktuell prüfen
    # ------------------------------------------------------------

    if ([string]::IsNullOrWhiteSpace($FirmwarePath)) {

        $BlockingReasons.Add(
            'Im Plan ist kein Firmwarepfad vorhanden.'
        )
    }
    else {

        $FirmwarePath = $FirmwarePath.Trim()

        $FirmwareExistsCurrent = Test-Path `
            -LiteralPath $FirmwarePath `
            -PathType Leaf

        if (-not $FirmwareExists) {
            $BlockingReasons.Add(
                'Das Planning-Ergebnis weist FirmwareExists=False aus.'
            )
        }

        if (-not $FirmwareExistsCurrent) {
            $BlockingReasons.Add(
                "Die Firmwaredatei ist unmittelbar vor dem Update nicht vorhanden: $FirmwarePath"
            )
        }
    }

    # ------------------------------------------------------------
    # 9. ExpectedSHA256 prüfen
    # ------------------------------------------------------------

    if ([string]::IsNullOrWhiteSpace($ExpectedSHA256)) {

        $BlockingReasons.Add(
            'Im Planning-Ergebnis ist kein offizieller ExpectedSHA256 vorhanden.'
        )
    }
    else {

        $ExpectedSHA256 = $ExpectedSHA256.Trim().ToUpperInvariant()

        if ($ExpectedSHA256 -match '^[A-F0-9]{64}$') {
            $ExpectedHashValid = $true
        }
        else {
            $BlockingReasons.Add(
                'Der offizielle ExpectedSHA256 ist ungültig.'
            )
        }
    }

    # ------------------------------------------------------------
    # 10. Planning-Hash prüfen
    # ------------------------------------------------------------

    if ([STRING]::IsNullOrWhiteSpace($PlanningSHA256)) {

        $BlockingReasons.Add(
            'Im Planning-Ergebnis ist kein lokal berechneter FirmwareSHA256 vorhanden.'
        )
    }
    else {

        $PlanningSHA256 = $PlanningSHA256.Trim().ToUpperInvariant()

        if ($PlanningSHA256 -match '^[A-F0-9]{64}$') {
            $PlanningHashValid = $true
        }
        else {
            $BlockingReasons.Add(
                'Der im Planning-Ergebnis gespeicherte FirmwareSHA256 ist ungültig.'
            )
        }
    }

    # ------------------------------------------------------------
    # 11. ExpectedSHA256 mit Planning-Hash vergleichen
    # ------------------------------------------------------------

    if (
        $ExpectedHashValid -and
        $PlanningHashValid
    ) {

        $PlanningMatchesExpected = $PlanningSHA256.Equals(
            $ExpectedSHA256,
            [System.StringComparison]::OrdinalIgnoreCase
        )

        if (-not $PlanningMatchesExpected) {
            $BlockingReasons.Add(
                'Der beim Planning berechnete SHA-256 entspricht nicht dem offiziellen HPE ExpectedSHA256.'
            )
        }
    }

    # ------------------------------------------------------------
    # 12. Firmwaredatei unmittelbar vor Update erneut hashen
    # ------------------------------------------------------------

    if ($FirmwareExistsCurrent) {

        try {
            $CurrentFileHash = Get-FileHash `
                -LiteralPath $FirmwarePath `
                -Algorithm SHA256 `
                -ErrorAction Stop

            $CurrentSHA256 = (
                [string]$CurrentFileHash.Hash
            ).Trim().ToUpperInvariant()

            if ($CurrentSHA256 -match '^[A-F0-9]{64}$') {
                $CurrentHashValid = $true
            }
            else {
                $BlockingReasons.Add(
                    'Der unmittelbar vor dem Update berechnete SHA-256 ist ungültig.'
                )
            }
        }
        catch {
            $BlockingReasons.Add(
                "Der aktuelle SHA-256 der Firmwaredatei konnte nicht berechnet werden: $($_.Exception.Message)"
            )
        }
    }

    # ------------------------------------------------------------
    # 13. Aktuellen Hash vergleichen
    # ------------------------------------------------------------

    if (
        $CurrentHashValid -and
        $ExpectedHashValid
    ) {

        $CurrentMatchesExpected = $CurrentSHA256.Equals(
            $ExpectedSHA256,
            [System.StringComparison]::OrdinalIgnoreCase
        )

        if (-not $CurrentMatchesExpected) {
            $BlockingReasons.Add(
                'Der aktuelle SHA-256 der Firmwaredatei entspricht nicht dem offiziellen HPE ExpectedSHA256.'
            )
        }
    }

    if (
        $CurrentHashValid -and
        $PlanningHashValid
    ) {

        $CurrentMatchesPlanning = $CurrentSHA256.Equals(
            $PlanningSHA256,
            [System.StringComparison]::OrdinalIgnoreCase
        )

        if (-not $CurrentMatchesPlanning) {
            $BlockingReasons.Add(
                'Der aktuelle SHA-256 der Firmwaredatei entspricht nicht dem Planning-Stand. Die Firmwaredatei wurde möglicherweise verändert oder ausgetauscht.'
            )
        }
    }

    # ------------------------------------------------------------
    # 14. Gesamten Hashstatus bestimmen
    # ------------------------------------------------------------

    $AllHashesMatch = (
        $ExpectedHashValid -and
        $PlanningHashValid -and
        $CurrentHashValid -and
        $PlanHashVerified -and
        $PlanningMatchesExpected -and
        $CurrentMatchesExpected -and
        $CurrentMatchesPlanning
    )

    # ------------------------------------------------------------
    # 15. Finale Updatefreigabe
    # ------------------------------------------------------------

    if (
        $BlockingReasons.Count -eq 0 -and
        $AllHashesMatch
    ) {
        $UpdateReady = $true
    }

    # ------------------------------------------------------------
    # 16. Ergebnis zurückgeben
    # ------------------------------------------------------------

    return [PSCustomObject]@{
        Hostname                = $Hostname
        IP                      = $IPAddress
        SelectedServer          = $SelectedServer
        ServerSelected          = $ServerSelected
        Enabled                 = $Enabled
        AllowUpdate             = $AllowUpdate
        DiscoveryStatus         = $DiscoveryStatus
        Compatible              = $Compatible
        VersionStatus           = $VersionStatus
        PlanStatus              = $PlanStatus
        FirmwarePath            = $FirmwarePath
        FirmwareExistsPlanned   = $FirmwareExists
        FirmwareExistsCurrent   = $FirmwareExistsCurrent
        ExpectedSHA256          = $ExpectedSHA256
        PlanningSHA256          = $PlanningSHA256
        CurrentSHA256           = $CurrentSHA256
        ExpectedHashValid       = $ExpectedHashValid
        PlanningHashValid       = $PlanningHashValid
        CurrentHashValid        = $CurrentHashValid
        PlanHashVerified        = $PlanHashVerified
        PlanningMatchesExpected = $PlanningMatchesExpected
        CurrentMatchesExpected  = $CurrentMatchesExpected
        CurrentMatchesPlanning  = $CurrentMatchesPlanning
        AllHashesMatch          = $AllHashesMatch
        BlockingReasonCount     = $BlockingReasons.Count
        BlockingReasons         = @($BlockingReasons)
        UpdateReady             = $UpdateReady
    }
}