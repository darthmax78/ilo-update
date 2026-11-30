#Requires -Version 7.0

function Write-iLOLog {

    <#
    .SYNOPSIS
        Schreibt standardisierte Logeinträge für das ilo-update-Projekt.

    .DESCRIPTION
        Erzeugt einen einheitlichen Logeintrag mit Zeitstempel,
        Log-Level, optionalem Servernamen und Nachricht.

        Der Eintrag kann:
        - auf der Konsole ausgegeben werden
        - in eine UTF-8-Logdatei geschrieben werden

        Unterstützte Log-Level:
        - INFO
        - SUCCESS
        - WARNING
        - ERROR

        Die Funktion ist nicht für die Protokollierung von Credentials,
        Kennwörtern oder SecureStrings vorgesehen.

    .PARAMETER Message
        Nachricht, die protokolliert werden soll.

    .PARAMETER Level
        Log-Level.

        Erlaubte Werte:
        INFO
        SUCCESS
        WARNING
        ERROR

        Standard:
        INFO

    .PARAMETER Server
        Optionaler Hostname oder Bezeichner des betroffenen Servers.

    .PARAMETER LogPath
        Optionaler Pfad zur Logdatei.

        Wenn kein LogPath angegeben wird, erfolgt ausschließlich
        eine Konsolenausgabe.

    .PARAMETER NoConsole
        Unterdrückt die Ausgabe auf der Konsole.

        Ein vorhandener LogPath wird davon nicht beeinflusst.

    .EXAMPLE
        Write-iLOLog `
            -Level INFO `
            -Message "Discovery gestartet."

    .EXAMPLE
        Write-iLOLog `
            -Level SUCCESS `
            -Server "ilo-server01" `
            -Message "Systeminformationen erfolgreich gelesen." `
            -LogPath ".\logs\discovery.log"

    .OUTPUTS
        None
    #>

    [CmdletBinding()]
    param (
        [Parameter(Mandatory)]
        [ValidateNotNullOrEmpty()]
        [string]$Message,

        [Parameter()]
        [ValidateSet(
            'INFO',
            'SUCCESS',
            'WARNING',
            'ERROR'
        )]
        [string]$Level = 'INFO',

        [Parameter()]
        [string]$Server,

        [Parameter()]
        [string]$LogPath,

        [Parameter()]
        [switch]$NoConsole
    )

    Set-StrictMode -Version Latest

    # ------------------------------------------------------------
    # 1. Eingaben normalisieren
    # ------------------------------------------------------------

   if ([string]::IsNullOrWhiteSpace($Message)) {
    throw "Die Lognachricht darf nicht leer sein."
}

$Message = $Message.Trim()

    if (-not [STRING]::IsNullOrWhiteSpace($Server)) {
        $Server = $Server.Trim()
    }

    if (-not [STRING]::IsNullOrWhiteSpace($LogPath)) {
        $LogPath = $LogPath.Trim()
    }

    # ------------------------------------------------------------
    # 2. Zeitstempel erzeugen
    # ------------------------------------------------------------

    $Timestamp = Get-Date -Format 'yyyy-MM-dd HH:mm:ss'

    # ------------------------------------------------------------
    # 3. Logzeile erzeugen
    # ------------------------------------------------------------

    if ([STRING]::IsNullOrWhiteSpace($Server)) {

        $LogEntry = "[{0}] [{1}] {2}" -f `
            $Timestamp,
            $Level,
            $Message
    }
    else {

        $LogEntry = "[{0}] [{1}] [{2}] {3}" -f `
            $Timestamp,
            $Level,
            $Server,
            $Message
    }

    # ------------------------------------------------------------
    # 4. Konsolenausgabe
    # ------------------------------------------------------------

    if (-not $NoConsole) {

        switch ($Level) {

            'INFO' {
                Write-Host $LogEntry
            }

            'SUCCESS' {
                Write-Host $LogEntry -ForegroundColor Green
            }

            'WARNING' {
                Write-Host $LogEntry -ForegroundColor Yellow
            }

            'ERROR' {
                Write-Host $LogEntry -ForegroundColor Red
            }
        }
    }

    # ------------------------------------------------------------
    # 5. Logdatei schreiben
    # ------------------------------------------------------------

    if (-not [STRING]::IsNullOrWhiteSpace($LogPath)) {

        $LogDirectory = Split-Path `
            -Path $LogPath `
            -Parent

        if (-not [STRING]::IsNullOrWhiteSpace($LogDirectory)) {

            if (-not (Test-Path -LiteralPath $LogDirectory)) {

                try {
                    New-Item `
                        -ItemType Directory `
                        -Path $LogDirectory `
                        -Force `
                        -ErrorAction Stop |
                        Out-Null
                }
                catch {
                    throw "Logverzeichnis '$LogDirectory' konnte nicht erstellt werden: $($_.Exception.Message)"
                }
            }
        }

        try {
            Add-Content `
                -LiteralPath $LogPath `
                -Value $LogEntry `
                -Encoding utf8 `
                -ErrorAction Stop
        }
        catch {
            throw "Logeintrag konnte nicht in '$LogPath' geschrieben werden: $($_.Exception.Message)"
        }
    }
}