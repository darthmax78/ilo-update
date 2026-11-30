#Requires -Version 7.0

function Invoke-iLORedfishRequest {

    <#
    .SYNOPSIS
        Führt eine lesende Redfish-Anfrage gegen ein HPE iLO aus.

    .DESCRIPTION
        Zentrale Kommunikationsfunktion für Redfish-Abfragen innerhalb
        des ilo-update-Projekts.

        Die aktuelle Version unterstützt ausschließlich HTTP GET.

        Dadurch kann diese Funktion im aktuellen Entwicklungsstand
        keine Änderungen am HPE iLO durchführen.

    .PARAMETER Address
        Hostname oder IP-Adresse des HPE iLO.

    .PARAMETER Credential
        PSCredential für die Authentifizierung am HPE iLO.

    .PARAMETER Path
        Redfish-Pfad.

        Beispiel:
        /redfish/v1/
        /redfish/v1/Systems/

    .PARAMETER TimeoutSec
        Maximale Wartezeit für die HTTP-Anfrage in Sekunden.

        Standard:
        30 Sekunden

    .PARAMETER SkipCertificateCheck
        Überspringt die Prüfung des TLS-Zertifikats.

        Diese Option ist für Umgebungen mit selbstsignierten
        iLO-Zertifikaten vorgesehen.

        Standardmäßig wird die Zertifikatsprüfung NICHT deaktiviert.

    .EXAMPLE
        $Result = Invoke-iLORedfishRequest `
            -Address "192.168.1.101" `
            -Credential $Credential `
            -Path "/redfish/v1/"

    .EXAMPLE
        $Result = Invoke-iLORedfishRequest `
            -Address "192.168.1.101" `
            -Credential $Credential `
            -Path "/redfish/v1/Systems/" `
            -SkipCertificateCheck `
            -Verbose

    .OUTPUTS
        PSCustomObject
    #>

    [CmdletBinding()]
    param (
        [Parameter(Mandatory)]
        [ValidateNotNullOrEmpty()]
        [string]$Address,

        [Parameter(Mandatory)]
        [ValidateNotNull()]
        [System.Management.Automation.PSCredential]$Credential,

        [Parameter(Mandatory)]
        [ValidateNotNullOrEmpty()]
        [string]$Path,

        [Parameter()]
        [ValidateRange(1, 300)]
        [int]$TimeoutSec = 30,

        [Parameter()]
        [switch]$SkipCertificateCheck
    )

    Set-StrictMode -Version Latest

    # ------------------------------------------------------------
    # 1. Eingaben normalisieren
    # ------------------------------------------------------------

    $Address = $Address.Trim()
    $Path = $Path.Trim()

    if ([string]::IsNullOrWhiteSpace($Address)) {
        throw "Für die Redfish-Anfrage wurde keine iLO-Adresse angegeben."
    }

    if ([string]::IsNullOrWhiteSpace($Path)) {
        throw "Für die Redfish-Anfrage wurde kein Redfish-Pfad angegeben."
    }

    if ([string]::IsNullOrWhiteSpace($Credential.UserName)) {
        throw "Das übergebene Credential enthält keinen Benutzernamen."
    }

    # ------------------------------------------------------------
    # 2. Adresse normalisieren
    # ------------------------------------------------------------

    if ($Address.StartsWith('https://')) {
        $BaseUri = $Address.TrimEnd('/')
    }
    elseif ($Address.StartsWith('http://')) {
        throw "Unverschlüsselte HTTP-Verbindungen werden nicht unterstützt."
    }
    else {
        $BaseUri = "https://$($Address.TrimEnd('/'))"
    }

    # ------------------------------------------------------------
    # 3. Redfish-Pfad normalisieren
    # ------------------------------------------------------------

    if (-not $Path.StartsWith('/')) {
        $Path = "/$Path"
    }

    if (-not $Path.StartsWith('/redfish/', [System.StringComparison]::OrdinalIgnoreCase)) {
        throw "Ungültiger Redfish-Pfad '$Path'. Der Pfad muss mit '/redfish/' beginnen."
    }

    $Uri = "$BaseUri$Path"

    # ------------------------------------------------------------
    # 4. REST-Parameter vorbereiten
    # ------------------------------------------------------------

    $RequestParameters = @{
        Uri         = $Uri
        Method      = 'Get'
        Credential  = $Credential
        Authentication = 'Basic'
        TimeoutSec  = $TimeoutSec
        ErrorAction = 'Stop'
    }

    if ($SkipCertificateCheck) {
        $RequestParameters['SkipCertificateCheck'] = $true
    }

    # ------------------------------------------------------------
    # 5. Redfish GET ausführen
    # ------------------------------------------------------------

    Write-Verbose "Redfish GET: $Uri"

    try {

        $Response = Invoke-RestMethod @RequestParameters

    }
    catch {

    $Exception = $_.Exception
    $StatusCode = $null

    $HasResponseProperty = (
        $Exception.PSObject.Properties.Name -contains 'Response'
    )

    if (
        $HasResponseProperty -and
        $null -ne $Exception.Response
    ) {
        try {
            $StatusCode = [int]$Exception.Response.StatusCode
        }
        catch {
            $StatusCode = $null
        }
    }

        if ($null -ne $StatusCode) {

            switch ($StatusCode) {

                401 {
                    throw "Redfish-Authentifizierung fehlgeschlagen für '$Address' (HTTP 401 Unauthorized)."
                }

                403 {
                    throw "Zugriff auf '$Path' wurde von '$Address' verweigert (HTTP 403 Forbidden)."
                }

                404 {
                    throw "Redfish-Ressource '$Path' wurde auf '$Address' nicht gefunden (HTTP 404 Not Found)."
                }

                default {
                    throw "Redfish-Anfrage an '$Address' ist mit HTTP-Status $StatusCode fehlgeschlagen: $($Exception.Message)"
                }
            }
        }

        throw "Redfish-Anfrage an '$Address' ist fehlgeschlagen: $($Exception.Message)"
    }

    # ------------------------------------------------------------
    # 6. Antwort prüfen
    # ------------------------------------------------------------

    if ($null -eq $Response) {
        throw "Redfish-Anfrage an '$Address' hat keine Antwort geliefert."
    }

    # ------------------------------------------------------------
    # 7. Ergebnis zurückgeben
    # ------------------------------------------------------------

    return $Response
}