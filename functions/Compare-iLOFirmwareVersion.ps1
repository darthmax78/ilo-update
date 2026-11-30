#Requires -Version 7.0

function Compare-iLOFirmwareVersion {

    <#
    .SYNOPSIS
        Vergleicht eine installierte iLO-Firmwareversion mit einer Zielversion.

    .DESCRIPTION
        Normalisiert zwei Versionsangaben und führt anschließend einen
        semantischen Versionsvergleich mit System.Version durch.

        Beispiel:

        InstalledVersion:
        3.22 Sep 21 2026

        TargetVersion:
        3.30

        Normalisiert:

        3.22
        3.30

        Result:
        UPDATE

        Mögliche Ergebniswerte:

        UPDATE
            Die installierte Version ist älter als die Zielversion.

        CURRENT
            Installierte Version und Zielversion sind identisch.

        NEWER_THAN_TARGET
            Die installierte Version ist neuer als die Zielversion.

        Die Funktion führt keinerlei Änderungen durch.

    .PARAMETER InstalledVersion
        Vom iLO gelieferte installierte Firmwareversion.

        Beispiele:
        3.22
        3.22 Sep 21 2026

    .PARAMETER TargetVersion
        Gewünschte Zielversion.

        Beispiel:
        3.30

    .EXAMPLE
        Compare-iLOFirmwareVersion `
            -InstalledVersion "3.22 Sep 21 2026" `
            -TargetVersion "3.30"

    .OUTPUTS
        PSCustomObject

        Eigenschaften:
        - InstalledVersion
        - TargetVersion
        - InstalledNormalized
        - TargetNormalized
        - Comparison
        - VersionStatus
    #>

    [CmdletBinding()]
    param (
        [Parameter(Mandatory)]
        [ValidateNotNullOrEmpty()]
        [string]$InstalledVersion,

        [Parameter(Mandatory)]
        [ValidateNotNullOrEmpty()]
        [string]$TargetVersion
    )

    Set-StrictMode -Version Latest

    # ------------------------------------------------------------
    # 1. Eingabewerte prüfen
    # ------------------------------------------------------------

    if ([string]::IsNullOrWhiteSpace($InstalledVersion)) {
        throw "Die installierte Firmwareversion darf nicht leer sein."
    }

    if ([string]::IsNullOrWhiteSpace($TargetVersion)) {
        throw "Die Zielversion darf nicht leer sein."
    }

    $InstalledVersion = $InstalledVersion.Trim()
    $TargetVersion = $TargetVersion.Trim()

    # ------------------------------------------------------------
    # 2. Versionsnummer aus installierter Version extrahieren
    # ------------------------------------------------------------

    $InstalledMatch = [regex]::Match(
        $InstalledVersion,
        '\d+(?:\.\d+){1,3}'
    )

    if (-not $InstalledMatch.Success) {
        throw "Aus der installierten Firmwareversion '$InstalledVersion' konnte keine gültige Versionsnummer ermittelt werden."
    }

    $InstalledNormalized = $InstalledMatch.Value

    # ------------------------------------------------------------
    # 3. Versionsnummer aus Zielversion extrahieren
    # ------------------------------------------------------------

    $TargetMatch = [regex]::Match(
        $TargetVersion,
        '\d+(?:\.\d+){1,3}'
    )

    if (-not $TargetMatch.Success) {
        throw "Aus der Zielversion '$TargetVersion' konnte keine gültige Versionsnummer ermittelt werden."
    }

    $TargetNormalized = $TargetMatch.Value

    # ------------------------------------------------------------
    # 4. Normalisierte Versionen validieren
    # ------------------------------------------------------------

    $InstalledVersionObject = $null

    if (-not [version]::TryParse(
        $InstalledNormalized,
        [ref]$InstalledVersionObject
    )) {
        throw "Die normalisierte installierte Version '$InstalledNormalized' ist keine gültige Versionsnummer."
    }

    $TargetVersionObject = $null

    if (-not [version]::TryParse(
        $TargetNormalized,
        [ref]$TargetVersionObject
    )) {
        throw "Die normalisierte Zielversion '$TargetNormalized' ist keine gültige Versionsnummer."
    }

    # ------------------------------------------------------------
    # 5. Versionsvergleich durchführen
    # ------------------------------------------------------------

    $RawComparison = $InstalledVersionObject.CompareTo(
        $TargetVersionObject
    )

    if ($RawComparison -lt 0) {
        $Comparison = -1
        $VersionStatus = 'UPDATE'
    }
    elseif ($RawComparison -gt 0) {
        $Comparison = 1
        $VersionStatus = 'NEWER_THAN_TARGET'
    }
    else {
        $Comparison = 0
        $VersionStatus = 'CURRENT'
    }

    # ------------------------------------------------------------
    # 6. Ergebnis erzeugen
    # ------------------------------------------------------------

    return [PSCustomObject]@{
        InstalledVersion    = $InstalledVersion
        TargetVersion       = $TargetVersion
        InstalledNormalized = $InstalledNormalized
        TargetNormalized    = $TargetNormalized
        Comparison          = $Comparison
        VersionStatus       = $VersionStatus
    }
}