#Requires -Version 7.0

function Import-iLOFirmwareTarget {

    <#
    .SYNOPSIS
        Lädt und validiert die Firmware-Zielkonfiguration.

    .DESCRIPTION
        Importiert Zieldefinitionen für HPE iLO Firmware aus einer
        CSV-Datei.

        Erwartete Pflichtfelder:

        - iLOGeneration
        - TargetVersion
        - FirmwareFile
        - ExpectedSHA256
        - Enabled

        ExpectedSHA256 ist die vom Hersteller veröffentlichte
        SHA-256-Prüfsumme.

        Für vorhandene Firmwaredateien wird der lokale SHA-256
        neu berechnet und mit ExpectedSHA256 verglichen.

        Aktivierte Targets werden nur akzeptiert, wenn:

        - die Firmwaredatei vorhanden ist
        - ExpectedSHA256 gültig ist
        - der lokal berechnete SHA-256 gültig ist
        - beide Hashwerte übereinstimmen

        Die Funktion arbeitet vollständig read-only.

    .PARAMETER Path
        Pfad zur Firmware-Zielkonfiguration.

    .PARAMETER FirmwareDirectory
        Verzeichnis mit den lokalen Firmwaredateien.

        Wenn kein Pfad angegeben wird, verwendet die Funktion
        das Verzeichnis "firmware" relativ zum Projektstamm.

    .EXAMPLE
        $Targets = Import-iLOFirmwareTarget `
            -Path ".\config\ilo-firmware-targets.csv" `
            -Verbose

    .OUTPUTS
        PSCustomObject

        Eigenschaften:

        - iLOGeneration
        - TargetVersion
        - FirmwareFile
        - FirmwarePath
        - FirmwareExists
        - ExpectedSHA256
        - FirmwareSHA256
        - HashVerified
        - Enabled
    #>

    [CmdletBinding()]
    param (
        [Parameter(Mandatory)]
        [ValidateNotNullOrEmpty()]
        [string]$Path,

        [Parameter()]
        [string]$FirmwareDirectory
    )

    Set-StrictMode -Version Latest

    # ------------------------------------------------------------
    # 1. Zielkonfiguration prüfen
    # ------------------------------------------------------------

    if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) {
        throw "Die Firmware-Zielkonfiguration wurde nicht gefunden: $Path"
    }

    $ResolvedPath = (Resolve-Path -LiteralPath $Path).Path

    Write-Verbose "Firmware-Zielkonfiguration wird geladen: $ResolvedPath"

    # ------------------------------------------------------------
    # 2. Firmwareverzeichnis bestimmen
    # ------------------------------------------------------------

    if ([string]::IsNullOrWhiteSpace($FirmwareDirectory)) {

        $ConfigurationDirectory = Split-Path `
            -Path $ResolvedPath `
            -Parent

        $ProjectDirectory = Split-Path `
            -Path $ConfigurationDirectory `
            -Parent

        $FirmwareDirectory = Join-Path `
            -Path $ProjectDirectory `
            -ChildPath 'firmware'
    }

    if ([string]::IsNullOrWhiteSpace($FirmwareDirectory)) {
        throw 'Es wurde kein gültiges Firmwareverzeichnis angegeben.'
    }

    $FirmwareDirectory = $FirmwareDirectory.Trim()

    if (-not (Test-Path -LiteralPath $FirmwareDirectory -PathType Container)) {
        throw "Das Firmwareverzeichnis wurde nicht gefunden: $FirmwareDirectory"
    }

    $ResolvedFirmwareDirectory = (
        Resolve-Path -LiteralPath $FirmwareDirectory
    ).Path

    Write-Verbose "Firmwareverzeichnis: $ResolvedFirmwareDirectory"

    # ------------------------------------------------------------
    # 3. CSV einlesen
    # ------------------------------------------------------------

    try {
        $Targets = @(
            Import-Csv `
                -LiteralPath $ResolvedPath `
                -ErrorAction Stop
        )
    }
    catch {
        throw "Die Firmware-Zielkonfiguration konnte nicht gelesen werden: $($_.Exception.Message)"
    }

    if ($Targets.Count -eq 0) {
        throw "Die Firmware-Zielkonfiguration enthält keine Zieldefinitionen: $ResolvedPath"
    }

    # ------------------------------------------------------------
    # 4. Pflichtfelder prüfen
    # ------------------------------------------------------------

    $RequiredColumns = @(
        'iLOGeneration'
        'TargetVersion'
        'FirmwareFile'
        'ExpectedSHA256'
        'Enabled'
    )

    $AvailableColumns = @(
        $Targets[0].PSObject.Properties.Name
    )

    foreach ($Column in $RequiredColumns) {

        if ($Column -notin $AvailableColumns) {
            throw "Pflichtfeld '$Column' fehlt in der Firmware-Zielkonfiguration."
        }
    }

    # ------------------------------------------------------------
    # 5. Zieldefinitionen validieren
    # ------------------------------------------------------------

    $Result = [System.Collections.Generic.List[object]]::new()
    $RowNumber = 1

    foreach ($Target in $Targets) {

        $RowNumber++

        # --------------------------------------------------------
        # iLO-Generation
        # --------------------------------------------------------

        $iLOGeneration = [string]$Target.iLOGeneration

        if ([string]::IsNullOrWhiteSpace($iLOGeneration)) {
            throw "iLOGeneration fehlt in CSV-Zeile $RowNumber."
        }

        $iLOGeneration = $iLOGeneration.Trim()

        # --------------------------------------------------------
        # Zielversion
        # --------------------------------------------------------

        $TargetVersion = [string]$Target.TargetVersion

        if ([string]::IsNullOrWhiteSpace($TargetVersion)) {
            throw "TargetVersion fehlt für '$iLOGeneration' in CSV-Zeile $RowNumber."
        }

        $TargetVersion = $TargetVersion.Trim()
        $ParsedTargetVersion = $null

        if (-not [version]::TryParse(
            $TargetVersion,
            [ref]$ParsedTargetVersion
        )) {
            throw "Ungültige TargetVersion '$TargetVersion' für '$iLOGeneration' in CSV-Zeile $RowNumber."
        }

        # --------------------------------------------------------
        # Firmwaredatei
        # --------------------------------------------------------

        $FirmwareFile = [string]$Target.FirmwareFile

        if ([string]::IsNullOrWhiteSpace($FirmwareFile)) {
            throw "FirmwareFile fehlt für '$iLOGeneration' in CSV-Zeile $RowNumber."
        }

        $FirmwareFile = $FirmwareFile.Trim()

        if ([System.IO.Path]::GetFileName($FirmwareFile) -ne $FirmwareFile) {
            throw "FirmwareFile '$FirmwareFile' für '$iLOGeneration' darf nur einen Dateinamen enthalten."
        }

        # --------------------------------------------------------
        # Offiziellen Hersteller-Hash prüfen
        # --------------------------------------------------------

        $ExpectedSHA256 = [string]$Target.ExpectedSHA256

        if ([string]::IsNullOrWhiteSpace($ExpectedSHA256)) {
            throw "ExpectedSHA256 fehlt für '$iLOGeneration' in CSV-Zeile $RowNumber."
        }

        $ExpectedSHA256 = $ExpectedSHA256.Trim().ToUpperInvariant()

        if ($ExpectedSHA256 -notmatch '^[A-F0-9]{64}$') {
            throw "ExpectedSHA256 für '$iLOGeneration' ist ungültig. Erwartet werden exakt 64 hexadezimale Zeichen."
        }

        # --------------------------------------------------------
        # Enabled
        # --------------------------------------------------------

        $EnabledText = [string]$Target.Enabled

        if ([string]::IsNullOrWhiteSpace($EnabledText)) {
            throw "Enabled fehlt für '$iLOGeneration' in CSV-Zeile $RowNumber."
        }

        $EnabledText = $EnabledText.Trim()
        $EnabledValue = $false

        if (-not [bool]::TryParse(
            $EnabledText,
            [ref]$EnabledValue
        )) {
            throw "Ungültiger Enabled-Wert '$EnabledText' für '$iLOGeneration' in CSV-Zeile $RowNumber. Erlaubt sind True oder False."
        }

        # --------------------------------------------------------
        # Firmwarepfad auflösen
        # --------------------------------------------------------

        $FirmwarePath = Join-Path `
            -Path $ResolvedFirmwareDirectory `
            -ChildPath $FirmwareFile

        $FirmwareExists = Test-Path `
            -LiteralPath $FirmwarePath `
            -PathType Leaf

        $FirmwareSHA256 = $null
        $HashVerified = $false

        # --------------------------------------------------------
        # Firmwaredatei für aktivierte Targets prüfen
        # --------------------------------------------------------

        if ($EnabledValue -and -not $FirmwareExists) {
            throw "Firmwaredatei für das aktivierte Ziel '$iLOGeneration' wurde nicht gefunden: $FirmwarePath"
        }

        # --------------------------------------------------------
        # Lokalen SHA-256 bestimmen
        # --------------------------------------------------------

        if ($FirmwareExists) {

            try {
                $FirmwareHash = Get-FileHash `
                    -LiteralPath $FirmwarePath `
                    -Algorithm SHA256 `
                    -ErrorAction Stop

                $FirmwareSHA256 = (
                    [string]$FirmwareHash.Hash
                ).Trim().ToUpperInvariant()
            }
            catch {
                throw "SHA-256 für Firmwaredatei '$FirmwarePath' konnte nicht ermittelt werden: $($_.Exception.Message)"
            }

            if ($FirmwareSHA256 -notmatch '^[A-F0-9]{64}$') {
                throw "Der lokal berechnete SHA-256 der Firmwaredatei '$FirmwarePath' ist ungültig."
            }

            $HashVerified = $FirmwareSHA256.Equals(
                $ExpectedSHA256,
                [System.StringComparison]::OrdinalIgnoreCase
            )
        }

        # --------------------------------------------------------
        # Hashabweichung bei aktiviertem Target blockieren
        # --------------------------------------------------------

        if (
            $EnabledValue -and
            $FirmwareExists -and
            -not $HashVerified
        ) {
            throw (
                "SHA-256-Prüfung für Firmwaredatei '$FirmwarePath' fehlgeschlagen. " +
                "HPE ExpectedSHA256: '$ExpectedSHA256'. " +
                "Lokal berechnet: '$FirmwareSHA256'."
            )
        }

        # --------------------------------------------------------
        # Normalisiertes Target-Objekt
        # --------------------------------------------------------

        $Result.Add(
            [PSCustomObject]@{
                iLOGeneration  = $iLOGeneration
                TargetVersion  = $TargetVersion
                FirmwareFile   = $FirmwareFile
                FirmwarePath   = $FirmwarePath
                FirmwareExists = $FirmwareExists
                ExpectedSHA256 = $ExpectedSHA256
                FirmwareSHA256 = $FirmwareSHA256
                HashVerified   = $HashVerified
                Enabled        = $EnabledValue
            }
        )
    }

    # ------------------------------------------------------------
    # 6. Doppelte iLO-Generationen prüfen
    # ------------------------------------------------------------

    $DuplicateGenerations = @(
        $Result |
            Group-Object -Property iLOGeneration |
            Where-Object Count -gt 1
    )

    if ($DuplicateGenerations.Count -gt 0) {

        $GenerationNames = (
            $DuplicateGenerations.Name |
                Sort-Object
        ) -join ', '

        throw "Doppelte iLO-Generationen in der Firmware-Zielkonfiguration gefunden: $GenerationNames"
    }

    # ------------------------------------------------------------
    # 7. Ergebnis zurückgeben
    # ------------------------------------------------------------

    Write-Verbose "$($Result.Count) Firmware-Zieldefinitionen erfolgreich geladen."

    return $Result
}