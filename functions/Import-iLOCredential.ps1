#Requires -Version 7.0

function Import-iLOCredential {

    <#
    .SYNOPSIS
        Lädt die lokal gespeicherten HPE-iLO-Credentials.

    .DESCRIPTION
        Importiert eine mit Export-Clixml erzeugte Credential-Datei
        und prüft, ob ein gültiges PSCredential-Objekt geladen wurde.

        Es werden weder Kennwort noch SecureString ausgegeben oder
        protokolliert.

    .PARAMETER Path
        Pfad zur lokalen Credential-Datei.

    .EXAMPLE
        $Credential = Import-iLOCredential `
            -Path ".\config\ilo-credential.xml"

    .OUTPUTS
        System.Management.Automation.PSCredential
    #>

    [CmdletBinding()]
    param (
        [Parameter(Mandatory)]
        [ValidateNotNullOrEmpty()]
        [string]$Path
    )

    Set-StrictMode -Version Latest

    # ------------------------------------------------------------
    # 1. Credential-Datei prüfen
    # ------------------------------------------------------------

    if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) {
        throw "Die Credential-Datei wurde nicht gefunden: $Path"
    }

    $ResolvedPath = (Resolve-Path -LiteralPath $Path).Path

    Write-Verbose "Credential-Datei wird geladen: $ResolvedPath"

    # ------------------------------------------------------------
    # 2. Credential importieren
    # ------------------------------------------------------------

    try {
        $Credential = Import-Clixml `
            -LiteralPath $ResolvedPath `
            -ErrorAction Stop
    }
    catch {
        throw "Die Credential-Datei konnte nicht geladen werden: $($_.Exception.Message)"
    }

    # ------------------------------------------------------------
    # 3. Rückgabeobjekt prüfen
    # ------------------------------------------------------------

    if ($null -eq $Credential) {
        throw "Die Credential-Datei enthält kein verwertbares Credential."
    }

    if ($Credential -isnot [System.Management.Automation.PSCredential]) {
        throw "Die Credential-Datei enthält kein gültiges PSCredential-Objekt."
    }

    # ------------------------------------------------------------
    # 4. Benutzername prüfen
    # ------------------------------------------------------------

    if ([string]::IsNullOrWhiteSpace($Credential.UserName)) {
        throw "Das geladene Credential enthält keinen gültigen Benutzernamen."
    }

    # ------------------------------------------------------------
    # 5. SecureString prüfen
    # ------------------------------------------------------------

    if ($null -eq $Credential.Password) {
        throw "Das geladene Credential enthält kein Kennwort."
    }

    # ------------------------------------------------------------
    # 6. Ergebnis zurückgeben
    # ------------------------------------------------------------

    Write-Verbose "Credential für Benutzer '$($Credential.UserName)' erfolgreich geladen."

    return $Credential
}