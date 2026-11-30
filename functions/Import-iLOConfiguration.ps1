#Requires -Version 7.0

function Import-iLOConfiguration {

    <#
    .SYNOPSIS
        Lädt und validiert die HPE-iLO-Serverkonfiguration aus einer CSV-Datei.

    .DESCRIPTION
        Importiert die Serverliste für das ilo-update-Projekt.

        Erwartete Pflichtfelder:
        - Hostname
        - IP
        - Enabled
        - AllowUpdate

        Die Funktion validiert:
        - Existenz der CSV-Datei
        - Vorhandensein der Pflichtfelder
        - leere Hostnamen
        - leere IP-Adressen
        - gültige IP-Adressen
        - gültige Boolean-Werte
        - doppelte Hostnamen
        - doppelte IP-Adressen

        Enabled und AllowUpdate werden als echte Boolean-Werte
        zurückgegeben.

    .PARAMETER Path
        Pfad zur CSV-Datei.

    .EXAMPLE
        $Servers = Import-iLOConfiguration `
            -Path ".\config\ilo-hosts.csv"

    .OUTPUTS
        PSCustomObject

        Eigenschaften:
        - Hostname
        - IP
        - Enabled
        - AllowUpdate
    #>

    [CmdletBinding()]
    param (
        [Parameter(Mandatory)]
        [ValidateNotNullOrEmpty()]
        [string]$Path
    )

    Set-StrictMode -Version Latest

    # ------------------------------------------------------------
    # 1. Datei prüfen
    # ------------------------------------------------------------

    if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) {
        throw "Die Serverkonfiguration wurde nicht gefunden: $Path"
    }

    $ResolvedPath = (Resolve-Path -LiteralPath $Path).Path

    Write-Verbose "Serverkonfiguration wird geladen: $ResolvedPath"

    # ------------------------------------------------------------
    # 2. CSV einlesen
    # ------------------------------------------------------------

    try {
        $Servers = @(
            Import-Csv `
                -LiteralPath $ResolvedPath `
                -ErrorAction Stop
        )
    }
    catch {
        throw "Die Serverkonfiguration konnte nicht gelesen werden: $($_.Exception.Message)"
    }

    if ($Servers.Count -eq 0) {
        throw "Die Serverkonfiguration enthält keine Server: $ResolvedPath"
    }

    # ------------------------------------------------------------
    # 3. Pflichtfelder prüfen
    # ------------------------------------------------------------

    $RequiredColumns = @(
        'Hostname'
        'IP'
        'Enabled'
        'AllowUpdate'
    )

    $AvailableColumns = @(
        $Servers[0].PSObject.Properties.Name
    )

    foreach ($Column in $RequiredColumns) {

        if ($Column -notin $AvailableColumns) {
            throw "Pflichtfeld '$Column' fehlt in der Serverkonfiguration."
        }
    }

    # ------------------------------------------------------------
    # 4. Servereinträge validieren und normalisieren
    # ------------------------------------------------------------

    $Result = [System.Collections.Generic.List[object]]::new()

    $RowNumber = 1

    foreach ($Server in $Servers) {

        # Zeile 1 enthält die CSV-Kopfzeile.
        $RowNumber++

        # --------------------------------------------------------
        # Hostname
        # --------------------------------------------------------

        $Hostname = [string]$Server.Hostname

        if ([string]::IsNullOrWhiteSpace($Hostname)) {
            throw "Hostname fehlt in CSV-Zeile $RowNumber."
        }

        $Hostname = $Hostname.Trim()

        # --------------------------------------------------------
        # IP-Adresse
        # --------------------------------------------------------

        $IPAddressText = [string]$Server.IP

        if ([string]::IsNullOrWhiteSpace($IPAddressText)) {
            throw "IP-Adresse fehlt für '$Hostname' in CSV-Zeile $RowNumber."
        }

        $IPAddressText = $IPAddressText.Trim()

        $ParsedIPAddress = $null

        if (-not [System.Net.IPAddress]::TryParse(
            $IPAddressText,
            [ref]$ParsedIPAddress
        )) {
            throw "Ungültige IP-Adresse '$IPAddressText' für '$Hostname' in CSV-Zeile $RowNumber."
        }

        # --------------------------------------------------------
        # Enabled
        # --------------------------------------------------------

        $EnabledText = [string]$Server.Enabled

        if ([string]::IsNullOrWhiteSpace($EnabledText)) {
            throw "Enabled fehlt für '$Hostname' in CSV-Zeile $RowNumber."
        }

        $EnabledText = $EnabledText.Trim()
        $EnabledValue = $false

        if (-not [bool]::TryParse(
            $EnabledText,
            [ref]$EnabledValue
        )) {
            throw "Ungültiger Enabled-Wert '$EnabledText' für '$Hostname' in CSV-Zeile $RowNumber. Erlaubt sind True oder False."
        }

        # --------------------------------------------------------
        # AllowUpdate
        # --------------------------------------------------------

        $AllowUpdateText = [string]$Server.AllowUpdate

        if ([string]::IsNullOrWhiteSpace($AllowUpdateText)) {
            throw "AllowUpdate fehlt für '$Hostname' in CSV-Zeile $RowNumber."
        }

        $AllowUpdateText = $AllowUpdateText.Trim()
        $AllowUpdateValue = $false

        if (-not [bool]::TryParse(
            $AllowUpdateText,
            [ref]$AllowUpdateValue
        )) {
            throw "Ungültiger AllowUpdate-Wert '$AllowUpdateText' für '$Hostname' in CSV-Zeile $RowNumber. Erlaubt sind True oder False."
        }

        # --------------------------------------------------------
        # Normalisiertes Objekt erstellen
        # --------------------------------------------------------

        $Result.Add(
            [PSCustomObject]@{
                Hostname    = $Hostname
                IP          = $IPAddressText
                Enabled     = $EnabledValue
                AllowUpdate = $AllowUpdateValue
            }
        )
    }

    # ------------------------------------------------------------
    # 5. Doppelte Hostnamen prüfen
    # ------------------------------------------------------------

    $DuplicateHostnames = @(
        $Result |
            Group-Object -Property Hostname |
            Where-Object Count -gt 1
    )

    if ($DuplicateHostnames.Count -gt 0) {

        $Names = (
            $DuplicateHostnames.Name |
                Sort-Object
        ) -join ', '

        throw "Doppelte Hostnamen in der Serverkonfiguration gefunden: $Names"
    }

    # ------------------------------------------------------------
    # 6. Doppelte IP-Adressen prüfen
    # ------------------------------------------------------------

    $DuplicateIPs = @(
        $Result |
            Group-Object -Property IP |
            Where-Object Count -gt 1
    )

    if ($DuplicateIPs.Count -gt 0) {

        $Addresses = (
            $DuplicateIPs.Name |
                Sort-Object
        ) -join ', '

        throw "Doppelte IP-Adressen in der Serverkonfiguration gefunden: $Addresses"
    }

    # ------------------------------------------------------------
    # 7. Ergebnis zurückgeben
    # ------------------------------------------------------------

    Write-Verbose "$($Result.Count) Server erfolgreich geladen."

    return $Result
}