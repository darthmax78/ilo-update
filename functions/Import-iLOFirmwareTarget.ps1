#Requires -Version 7.0

function Import-iLOFirmwareTarget {

    <#
    .SYNOPSIS
        Lädt und validiert die Firmware-Zielkonfiguration.

    .DESCRIPTION
        Importiert die Zieldefinitionen für HPE iLO Firmware aus
        einer CSV-Datei.

        Erwartete Pflichtfelder:
        - iLOGeneration
        - TargetVersion
        - FirmwareFile
        - Enabled

        Die Funktion validiert:
        - Existenz der Zielkonfiguration
        - Vorhandensein der Pflichtfelder
        - iLO-Generation
        - Zielversion
        - Firmwaredateiname
        - Enabled als Boolean
        - doppelte iLO-Generationen

        Für aktivierte Zieldefinitionen wird zusätzlich geprüft,
        ob die angegebene Firmwaredatei vorhanden ist.

        Für vorhandene Firmwaredateien wird ein SHA-256-Hash
        berechnet.

        Die Funktion arbeitet vollständig read-only.

    .PARAMETER Path
        Pfad zur Firmware-Zielkonfiguration.

    .PARAMETER FirmwareDirectory
        Verzeichnis mit den lokalen Firmwaredateien.

        Wenn kein Pfad angegeben wird, verwendet die Funktion
        standardmäßig das Verzeichnis "firmware" relativ zum
        Projektstamm.

    .EXAMPLE
        $Targets = Import-iLOFirmwareTarget `
            -Path ".\config\ilo-firmware-targets.csv"

    .EXAMPLE
        $Targets = Import-iLOFirmwareTarget `
            -Path ".\config\ilo-firmware-targets.csv" `
            -FirmwareDirectory ".\firmware" `
            -Verbose

    .OUTPUTS
        PSCustomObject

        Eigenschaften:
        - iLOGeneration
        - TargetVersion
        - FirmwareFile
        - FirmwarePath
        - FirmwareExists
        - FirmwareSHA256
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

    $FirmwareDirectory = $FirmwareDirectory.Trim()

    if ([string]::IsNullOrWhiteSpace($FirmwareDirectory)) {
        throw "Es wurde kein gültiges Firmwareverzeichnis angegeben."
    }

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

        # Zeile 1 enthält die CSV-Kopfzeile.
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

        # In diesem Modul prüfen wir nur das Basisformat.
        # Der eigentliche semantische Versionsvergleich erfolgt später
        # in Compare-iLOFirmwareVersion.ps1.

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

        # Die CSV soll nur einen Dateinamen enthalten.
        # Absolute Pfade oder Unterverzeichnisse sind nicht vorgesehen.

        if ([System.IO.Path]::GetFileName($FirmwareFile) -ne $FirmwareFile) {
            throw "FirmwareFile '$FirmwareFile' für '$iLOGeneration' darf nur einen Dateinamen enthalten."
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

        # --------------------------------------------------------
        # Firmwaredatei für aktivierte Ziele prüfen
        # --------------------------------------------------------

        if ($EnabledValue -and -not $FirmwareExists) {
            throw "Firmwaredatei für das aktivierte Ziel '$iLOGeneration' wurde nicht gefunden: $FirmwarePath"
        }

        # --------------------------------------------------------
        # SHA-256 bestimmen
        # --------------------------------------------------------

        if ($FirmwareExists) {

            try {
                $FirmwareHash = Get-FileHash `
                    -LiteralPath $FirmwarePath `
                    -Algorithm SHA256 `
                    -ErrorAction Stop

                $FirmwareSHA256 = $FirmwareHash.Hash
            }
            catch {
                throw "SHA-256 für Firmwaredatei '$FirmwarePath' konnte nicht ermittelt werden: $($_.Exception.Message)"
            }
        }

        # --------------------------------------------------------
        # Normalisiertes Target-Objekt
        # --------------------------------------------------------

        $Result.Add(
            [PSCustomObject]@{
                iLOGeneration   = $iLOGeneration
                TargetVersion   = $TargetVersion
                FirmwareFile    = $FirmwareFile
                FirmwarePath    = $FirmwarePath
                FirmwareExists  = $FirmwareExists
                FirmwareSHA256  = $FirmwareSHA256
                Enabled         = $EnabledValue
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