#Requires -Version 7.0

function Test-iLOConnection {

    <#
    .SYNOPSIS
        Prüft die Redfish-Verbindung zu einem HPE iLO.

    .DESCRIPTION
        Führt einen lesenden Verbindungstest gegen den Redfish
        Service Root eines HPE iLO durch.

        Die Funktion verwendet Invoke-iLORedfishRequest und prüft:

        - Erreichbarkeit des Redfish Service Root
        - erfolgreiche Authentifizierung
        - Hersteller
        - Produkt
        - Redfish-Version
        - Verfügbarkeit von Systems
        - Verfügbarkeit von Managers
        - Verfügbarkeit von UpdateService

        Fehler eines einzelnen iLO werden nicht ungefiltert nach außen
        geworfen. Stattdessen wird ein strukturiertes Ergebnisobjekt
        mit Ready = False und einer Fehlerbeschreibung zurückgegeben.

    .PARAMETER Address
        Hostname oder IP-Adresse des HPE iLO.

    .PARAMETER Credential
        PSCredential für die Authentifizierung am HPE iLO.

    .PARAMETER TimeoutSec
        Maximale Wartezeit für die Redfish-Anfrage in Sekunden.

        Standard:
        30 Sekunden

    .PARAMETER SkipCertificateCheck
        Überspringt die TLS-Zertifikatsprüfung.

        Diese Option ist für Umgebungen vorgesehen, in denen
        selbstsignierte oder nicht vertrauenswürdige iLO-Zertifikate
        verwendet werden.

    .EXAMPLE
        $Result = Test-iLOConnection `
            -Address "ilo-longshot.opti-net.at" `
            -Credential $Credential `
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

        [Parameter()]
        [ValidateRange(1, 300)]
        [int]$TimeoutSec = 30,

        [Parameter()]
        [switch]$SkipCertificateCheck
    )

    Set-StrictMode -Version Latest

    # ------------------------------------------------------------
    # 1. Adresse normalisieren
    # ------------------------------------------------------------

    $Address = $Address.Trim()

    if ([string]::IsNullOrWhiteSpace($Address)) {
        throw "Für den iLO-Verbindungstest wurde keine Adresse angegeben."
    }

    # ------------------------------------------------------------
    # 2. Ergebnisobjekt vorbereiten
    # ------------------------------------------------------------

    $Result = [ordered]@{
        Address          = $Address
        Reachable        = $false
        RedfishAvailable = $false
        Authenticated    = $false
        Vendor           = $null
        Product          = $null
        RedfishVersion   = $null
        SystemsUri       = $null
        ManagersUri      = $null
        UpdateServiceUri = $null
        Ready            = $false
        Error            = $null
    }

    # ------------------------------------------------------------
    # 3. Redfish Service Root abfragen
    # ------------------------------------------------------------

    Write-Verbose "Prüfe iLO Redfish Service Root: $Address"

    try {

        $RequestParameters = @{
            Address     = $Address
            Credential  = $Credential
            Path        = '/redfish/v1/'
            TimeoutSec  = $TimeoutSec
        }

        if ($SkipCertificateCheck) {
            $RequestParameters['SkipCertificateCheck'] = $true
        }

        $Response = Invoke-iLORedfishRequest @RequestParameters

        $Result.Reachable        = $true
        $Result.RedfishAvailable = $true
        $Result.Authenticated    = $true
    }
    catch {

        $Result.Error = $_.Exception.Message

        Write-Verbose "iLO-Verbindungstest fehlgeschlagen: $($Result.Error)"

        return [PSCustomObject]$Result
    }

    # ------------------------------------------------------------
    # 4. Basisinformationen übernehmen
    # ------------------------------------------------------------

    if ($Response.PSObject.Properties.Name -contains 'Vendor') {
        $Result.Vendor = [string]$Response.Vendor
    }

    if ($Response.PSObject.Properties.Name -contains 'Product') {
        $Result.Product = [string]$Response.Product
    }

    if ($Response.PSObject.Properties.Name -contains 'RedfishVersion') {
        $Result.RedfishVersion = [string]$Response.RedfishVersion
    }

    # ------------------------------------------------------------
    # 5. Systems-Endpunkt prüfen
    # ------------------------------------------------------------

    if (
        $Response.PSObject.Properties.Name -contains 'Systems' -and
        $null -ne $Response.Systems -and
        $Response.Systems.PSObject.Properties.Name -contains '@odata.id'
    ) {
        $Result.SystemsUri = [string]$Response.Systems.'@odata.id'
    }

    # ------------------------------------------------------------
    # 6. Managers-Endpunkt prüfen
    # ------------------------------------------------------------

    if (
        $Response.PSObject.Properties.Name -contains 'Managers' -and
        $null -ne $Response.Managers -and
        $Response.Managers.PSObject.Properties.Name -contains '@odata.id'
    ) {
        $Result.ManagersUri = [string]$Response.Managers.'@odata.id'
    }

        # ------------------------------------------------------------
    # 7. UpdateService-Endpunkt prüfen
    # ------------------------------------------------------------

    if (
        $Response.PSObject.Properties.Name -contains 'UpdateService' -and
        $null -ne $Response.UpdateService -and
        $Response.UpdateService.PSObject.Properties.Name -contains '@odata.id'
    ) {
        $Result.UpdateServiceUri = [string]$Response.UpdateService.'@odata.id'
    }

    # ------------------------------------------------------------
    # 8. Hersteller prüfen
    # ------------------------------------------------------------

    if ([string]::IsNullOrWhiteSpace($Result.Vendor)) {
        $Result.Error = 'Der Redfish Service Root enthält keine Herstellerinformation.'

        return [PSCustomObject]$Result
    }

    if ($Result.Vendor -ne 'HPE') {
        $Result.Error = "Nicht unterstützter Redfish-Hersteller '$($Result.Vendor)'. Erwartet wird 'HPE'."

        return [PSCustomObject]$Result
    }

    # ------------------------------------------------------------
    # 9. Erforderliche Redfish-Endpunkte prüfen
    # ------------------------------------------------------------

    $MissingEndpoints = [System.Collections.Generic.List[string]]::new()

    if ([string]::IsNullOrWhiteSpace($Result.SystemsUri)) {
        $MissingEndpoints.Add('Systems')
    }

    if ([string]::IsNullOrWhiteSpace($Result.ManagersUri)) {
        $MissingEndpoints.Add('Managers')
    }

    if ([string]::IsNullOrWhiteSpace($Result.UpdateServiceUri)) {
        $MissingEndpoints.Add('UpdateService')
    }

    if ($MissingEndpoints.Count -gt 0) {
        $Result.Error = "Erforderliche Redfish-Endpunkte fehlen: $($MissingEndpoints -join ', ')"

        return [PSCustomObject]$Result
    }

    # ------------------------------------------------------------
    # 10. Verbindung als einsatzbereit markieren
    # ------------------------------------------------------------

    $Result.Ready = $true

    Write-Verbose "iLO '$Address' ist für weitere Redfish-Abfragen bereit."

    return [PSCustomObject]$Result
}