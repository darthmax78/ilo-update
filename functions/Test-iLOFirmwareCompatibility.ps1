#Requires -Version 7.0

function Test-iLOFirmwareCompatibility {

    <#
    .SYNOPSIS
        Prüft die grundsätzliche Kompatibilität eines Firmware-Targets
        mit einem erkannten HPE iLO.

    .DESCRIPTION
        Vergleicht die aus der Discovery ermittelte iLO-Generation mit
        einer Firmware-Zieldefinition.

        Zusätzlich werden folgende Voraussetzungen geprüft:

        - iLO-Generation vorhanden
        - installierte Firmwareversion vorhanden
        - Target aktiviert
        - Target-iLO-Generation vorhanden
        - Zielversion vorhanden
        - Firmwaredatei vorhanden
        - offizieller ExpectedSHA256 vorhanden und gültig
        - lokal berechneter FirmwareSHA256 vorhanden und gültig
        - Hersteller-Hash und lokaler Hash stimmen überein
        - iLO-Generation stimmt mit dem Target überein

        Die Funktion führt keinen Versionsvergleich durch.
        Die Funktion berücksichtigt AllowUpdate nicht.
        Die Funktion führt keinerlei Änderungen durch.

    .PARAMETER ManagerModel
        Erkannte iLO-Generation beziehungsweise das Manager-Modell.

        Beispiel:
        iLO 5

    .PARAMETER InstalledVersion
        Installierte iLO-Firmwareversion.

        Beispiel:
        3.22 Sep 21 2026

    .PARAMETER Target
        Von Import-iLOFirmwareTarget erzeugtes Target-Objekt.

    .EXAMPLE
        $Compatibility = Test-iLOFirmwareCompatibility `
            -ManagerModel $FirmwareInfo.ManagerModel `
            -InstalledVersion $FirmwareInfo.iLOFirmwareVersion `
            -Target $Targets[0]

    .OUTPUTS
        PSCustomObject
    #>

    [CmdletBinding()]
    param (
        [Parameter(Mandatory)]
        [ValidateNotNullOrEmpty()]
        [string]$ManagerModel,

        [Parameter(Mandatory)]
        [ValidateNotNullOrEmpty()]
        [string]$InstalledVersion,

        [Parameter(Mandatory)]
        [ValidateNotNull()]
        [PSObject]$Target
    )

    Set-StrictMode -Version Latest

    # ------------------------------------------------------------
    # 1. Eingaben normalisieren
    # ------------------------------------------------------------

    if ([string]::IsNullOrWhiteSpace($ManagerModel)) {
        throw 'Das erkannte iLO ManagerModel darf nicht leer sein.'
    }

    if ([string]::IsNullOrWhiteSpace($InstalledVersion)) {
        throw 'Die installierte iLO-Firmwareversion darf nicht leer sein.'
    }

    $ManagerModel = $ManagerModel.Trim()
    $InstalledVersion = $InstalledVersion.Trim()

    # ------------------------------------------------------------
    # 2. Erforderliche Target-Eigenschaften prüfen
    # ------------------------------------------------------------

    $RequiredTargetProperties = @(
        'iLOGeneration'
        'TargetVersion'
        'FirmwareFile'
        'FirmwarePath'
        'FirmwareExists'
        'ExpectedSHA256'
        'FirmwareSHA256'
        'HashVerified'
        'Enabled'
    )

    foreach ($PropertyName in $RequiredTargetProperties) {

        if ($Target.PSObject.Properties.Name -notcontains $PropertyName) {
            throw "Dem Firmware-Target fehlt die erforderliche Eigenschaft '$PropertyName'."
        }
    }

    # ------------------------------------------------------------
    # 3. Target-Werte übernehmen
    # ------------------------------------------------------------

    $TargetGeneration = [string]$Target.iLOGeneration
    $TargetVersion = [string]$Target.TargetVersion
    $FirmwareFile = [string]$Target.FirmwareFile
    $FirmwarePath = [string]$Target.FirmwarePath
    $ExpectedSHA256 = [string]$Target.ExpectedSHA256
    $FirmwareSHA256 = [string]$Target.FirmwareSHA256
    $HashVerified = [bool]$Target.HashVerified
    $TargetEnabled = [bool]$Target.Enabled
    $FirmwareExists = [bool]$Target.FirmwareExists

    if (-not [string]::IsNullOrWhiteSpace($TargetGeneration)) {
        $TargetGeneration = $TargetGeneration.Trim()
    }

    if (-not [string]::IsNullOrWhiteSpace($TargetVersion)) {
        $TargetVersion = $TargetVersion.Trim()
    }

    if (-not [string]::IsNullOrWhiteSpace($FirmwareFile)) {
        $FirmwareFile = $FirmwareFile.Trim()
    }

    if (-not [string]::IsNullOrWhiteSpace($FirmwarePath)) {
        $FirmwarePath = $FirmwarePath.Trim()
    }

    if (-not [string]::IsNullOrWhiteSpace($ExpectedSHA256)) {
        $ExpectedSHA256 = $ExpectedSHA256.Trim().ToUpperInvariant()
    }

    if (-not [string]::IsNullOrWhiteSpace($FirmwareSHA256)) {
        $FirmwareSHA256 = $FirmwareSHA256.Trim().ToUpperInvariant()
    }

    # ------------------------------------------------------------
    # 4. Ergebnisobjekt vorbereiten
    # ------------------------------------------------------------

    $Result = [ordered]@{
        ManagerModel        = $ManagerModel
        InstalledVersion    = $InstalledVersion
        TargetGeneration    = $TargetGeneration
        TargetVersion       = $TargetVersion
        FirmwareFile        = $FirmwareFile
        FirmwarePath        = $FirmwarePath
        ExpectedSHA256      = $ExpectedSHA256
        FirmwareSHA256      = $FirmwareSHA256
        HashVerified        = $HashVerified
        TargetEnabled       = $TargetEnabled
        FirmwareExists      = $FirmwareExists
        Compatible          = $false
        CompatibilityStatus = $null
        Reason              = $null
    }

    # ------------------------------------------------------------
    # 5. Target aktiviert?
    # ------------------------------------------------------------

    if (-not $TargetEnabled) {

        $Result.CompatibilityStatus = 'TARGET_DISABLED'
        $Result.Reason = "Firmware-Target für '$TargetGeneration' ist deaktiviert."

        return [PSCustomObject]$Result
    }

    # ------------------------------------------------------------
    # 6. Target-iLO-Generation prüfen
    # ------------------------------------------------------------

    if ([string]::IsNullOrWhiteSpace($TargetGeneration)) {

        $Result.CompatibilityStatus = 'TARGET_GENERATION_MISSING'
        $Result.Reason = 'Das Firmware-Target enthält keine iLO-Generation.'

        return [PSCustomObject]$Result
    }

    # ------------------------------------------------------------
    # 7. Zielversion prüfen
    # ------------------------------------------------------------

    if ([string]::IsNullOrWhiteSpace($TargetVersion)) {

        $Result.CompatibilityStatus = 'TARGET_VERSION_MISSING'
        $Result.Reason = "Das Firmware-Target für '$TargetGeneration' enthält keine Zielversion."

        return [PSCustomObject]$Result
    }

    # ------------------------------------------------------------
    # 8. Firmwaredatei prüfen
    # ------------------------------------------------------------

    if ([string]::IsNullOrWhiteSpace($FirmwareFile)) {

        $Result.CompatibilityStatus = 'FIRMWARE_FILE_MISSING'
        $Result.Reason = "Das Firmware-Target für '$TargetGeneration' enthält keinen Firmwaredateinamen."

        return [PSCustomObject]$Result
    }

    if ([string]::IsNullOrWhiteSpace($FirmwarePath)) {

        $Result.CompatibilityStatus = 'FIRMWARE_PATH_MISSING'
        $Result.Reason = "Das Firmware-Target für '$TargetGeneration' enthält keinen Firmwarepfad."

        return [PSCustomObject]$Result
    }

    if (-not $FirmwareExists) {

        $Result.CompatibilityStatus = 'FIRMWARE_FILE_NOT_FOUND'
        $Result.Reason = "Die Firmwaredatei '$FirmwareFile' wurde nicht gefunden."

        return [PSCustomObject]$Result
    }

    # ------------------------------------------------------------
    # 9. Hersteller- und Planning-Hash prüfen
    # ------------------------------------------------------------

    if ([string]::IsNullOrWhiteSpace($ExpectedSHA256)) {

        $Result.CompatibilityStatus = 'EXPECTED_HASH_MISSING'
        $Result.Reason = "Für die Firmwaredatei '$FirmwareFile' fehlt der offizielle ExpectedSHA256."

        return [PSCustomObject]$Result
    }

    if ($ExpectedSHA256 -notmatch '^[A-F0-9]{64}$') {

        $Result.CompatibilityStatus = 'EXPECTED_HASH_INVALID'
        $Result.Reason = "Der offizielle ExpectedSHA256 der Firmwaredatei '$FirmwareFile' ist ungültig."

        return [PSCustomObject]$Result
    }

    if ([string]::IsNullOrWhiteSpace($FirmwareSHA256)) {

        $Result.CompatibilityStatus = 'FIRMWARE_HASH_MISSING'
        $Result.Reason = "Für die Firmwaredatei '$FirmwareFile' fehlt der lokal berechnete SHA-256."

        return [PSCustomObject]$Result
    }

    if ($FirmwareSHA256 -notmatch '^[A-F0-9]{64}$') {

        $Result.CompatibilityStatus = 'FIRMWARE_HASH_INVALID'
        $Result.Reason = "Der lokal berechnete SHA-256 der Firmwaredatei '$FirmwareFile' ist ungültig."

        return [PSCustomObject]$Result
    }

    if (-not $HashVerified) {

        $Result.CompatibilityStatus = 'FIRMWARE_HASH_MISMATCH'
        $Result.Reason = (
            "Der lokal berechnete SHA-256 der Firmwaredatei '$FirmwareFile' " +
            'entspricht nicht dem offiziellen ExpectedSHA256.'
        )

        return [PSCustomObject]$Result
    }

    if (
        -not $FirmwareSHA256.Equals(
            $ExpectedSHA256,
            [System.StringComparison]::OrdinalIgnoreCase
        )
    ) {

        $Result.CompatibilityStatus = 'FIRMWARE_HASH_MISMATCH'
        $Result.Reason = (
            "Der lokal berechnete SHA-256 der Firmwaredatei '$FirmwareFile' " +
            'entspricht nicht dem offiziellen ExpectedSHA256.'
        )

        return [PSCustomObject]$Result
    }

    # ------------------------------------------------------------
    # 10. iLO-Generation vergleichen
    # ------------------------------------------------------------

    if (
        -not $ManagerModel.Equals(
            $TargetGeneration,
            [System.StringComparison]::OrdinalIgnoreCase
        )
    ) {

        $Result.CompatibilityStatus = 'WRONG_ILO_GENERATION'
        $Result.Reason = (
            "Erkanntes iLO '$ManagerModel' passt nicht zum " +
            "Firmware-Target '$TargetGeneration'."
        )

        return [PSCustomObject]$Result
    }

    # ------------------------------------------------------------
    # 11. Kompatibel
    # ------------------------------------------------------------

    $Result.Compatible = $true
    $Result.CompatibilityStatus = 'COMPATIBLE'
    $Result.Reason = (
        "Firmware-Target '$TargetGeneration' ist grundsätzlich " +
        "mit dem erkannten iLO '$ManagerModel' kompatibel. " +
        'Der lokale Firmware-Hash entspricht dem offiziellen Hersteller-Hash.'
    )

    return [PSCustomObject]$Result
}