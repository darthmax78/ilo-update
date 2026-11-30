#Requires -Version 7.0

function Get-iLOSystemInfo {

    <#
    .SYNOPSIS
        Liest Systeminformationen eines HPE ProLiant Servers über Redfish aus.

    .DESCRIPTION
        Verwendet den zuvor ermittelten Redfish Systems-Endpunkt und
        Invoke-iLORedfishRequest, um die Systemressource eines Servers
        auszulesen.

        Die Funktion arbeitet ausschließlich lesend.

    .PARAMETER Address
        Hostname oder IP-Adresse des HPE iLO.

    .PARAMETER Credential
        PSCredential für die Authentifizierung am HPE iLO.

    .PARAMETER SystemsUri
        URI der Redfish Systems Collection.

        Beispiel:
        /redfish/v1/Systems/

    .PARAMETER TimeoutSec
        Maximale Wartezeit einer Redfish-Anfrage in Sekunden.

        Standard:
        30 Sekunden

    .PARAMETER SkipCertificateCheck
        Überspringt die TLS-Zertifikatsprüfung.

    .EXAMPLE
        $SystemInfo = Get-iLOSystemInfo `
            -Address "ilo-longshot.opti-net.at" `
            -Credential $Credential `
            -SystemsUri $Connection.SystemsUri `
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
        [string]$SystemsUri,

        [Parameter()]
        [ValidateRange(1, 300)]
        [int]$TimeoutSec = 30,

        [Parameter()]
        [switch]$SkipCertificateCheck
    )

    Set-StrictMode -Version Latest

    # ------------------------------------------------------------
    # 1. Eingaben normalisieren und prüfen
    # ------------------------------------------------------------

    $Address = $Address.Trim()
    $SystemsUri = $SystemsUri.Trim()

    if ([string]::IsNullOrWhiteSpace($Address)) {
        throw "Für die Systemabfrage wurde keine iLO-Adresse angegeben."
    }

    if ([string]::IsNullOrWhiteSpace($SystemsUri)) {
        throw "Für die Systemabfrage wurde kein SystemsUri angegeben."
    }

    # ------------------------------------------------------------
    # 2. Gemeinsame Request-Parameter vorbereiten
    # ------------------------------------------------------------

    $BaseRequestParameters = @{
        Address    = $Address
        Credential = $Credential
        TimeoutSec = $TimeoutSec
    }

    if ($SkipCertificateCheck) {
        $BaseRequestParameters['SkipCertificateCheck'] = $true
    }

    # ------------------------------------------------------------
    # 3. Systems Collection abfragen
    # ------------------------------------------------------------

    Write-Verbose "Lese Redfish Systems Collection von '$Address'."

    $CollectionRequestParameters = $BaseRequestParameters.Clone()
    $CollectionRequestParameters['Path'] = $SystemsUri

    try {
        $SystemsCollection = Invoke-iLORedfishRequest `
            @CollectionRequestParameters
    }
    catch {
        throw "Systems Collection konnte auf '$Address' nicht gelesen werden: $($_.Exception.Message)"
    }

    # ------------------------------------------------------------
    # 4. Members prüfen
    # ------------------------------------------------------------

    if (
        $SystemsCollection.PSObject.Properties.Name -notcontains 'Members' -or
        $null -eq $SystemsCollection.Members
    ) {
        throw "Die Systems Collection auf '$Address' enthält keine Members."
    }

    $Members = @($SystemsCollection.Members)

    if ($Members.Count -eq 0) {
        throw "Die Systems Collection auf '$Address' enthält keine Systemressource."
    }

    if ($Members.Count -gt 1) {
        throw "Die Systems Collection auf '$Address' enthält unerwartet $($Members.Count) Systemressourcen."
    }

    $SystemMember = $Members[0]

    if (
        $null -eq $SystemMember -or
        $SystemMember.PSObject.Properties.Name -notcontains '@odata.id'
    ) {
        throw "Die Systemressource auf '$Address' enthält keine '@odata.id'."
    }

    $SystemUri = [string]$SystemMember.'@odata.id'

    if ([string]::IsNullOrWhiteSpace($SystemUri)) {
        throw "Die Systemressource auf '$Address' enthält eine leere '@odata.id'."
    }

    Write-Verbose "Systemressource gefunden: $SystemUri"

    # ------------------------------------------------------------
    # 5. Systemressource abfragen
    # ------------------------------------------------------------

    $SystemRequestParameters = $BaseRequestParameters.Clone()
    $SystemRequestParameters['Path'] = $SystemUri

    try {
        $System = Invoke-iLORedfishRequest `
            @SystemRequestParameters
    }
    catch {
        throw "Systemressource '$SystemUri' konnte auf '$Address' nicht gelesen werden: $($_.Exception.Message)"
    }

    # ------------------------------------------------------------
    # 6. Systeminformationen übernehmen
    # ------------------------------------------------------------

    $Result = [ordered]@{
        Address      = $Address
        SystemUri    = $SystemUri
        Name         = $null
        HostName     = $null
        Manufacturer = $null
        Model        = $null
        SerialNumber = $null
        SKU          = $null
        UUID         = $null
        PowerState   = $null
        BIOSVersion  = $null
    }

    if ($System.PSObject.Properties.Name -contains 'Name') {
        $Result.Name = [string]$System.Name
    }

    if ($System.PSObject.Properties.Name -contains 'HostName') {
        $Result.HostName = [string]$System.HostName
    }

    if ($System.PSObject.Properties.Name -contains 'Manufacturer') {
        $Result.Manufacturer = [string]$System.Manufacturer
    }

    if ($System.PSObject.Properties.Name -contains 'Model') {
        $Result.Model = [string]$System.Model
    }

    if ($System.PSObject.Properties.Name -contains 'SerialNumber') {
        $Result.SerialNumber = [string]$System.SerialNumber
    }

    if ($System.PSObject.Properties.Name -contains 'SKU') {
        $Result.SKU = [string]$System.SKU
    }

    if ($System.PSObject.Properties.Name -contains 'UUID') {
        $Result.UUID = [string]$System.UUID
    }

    if ($System.PSObject.Properties.Name -contains 'PowerState') {
        $Result.PowerState = [string]$System.PowerState
    }

    if ($System.PSObject.Properties.Name -contains 'BiosVersion') {
        $Result.BIOSVersion = [string]$System.BiosVersion
    }

    # ------------------------------------------------------------
    # 7. Ergebnis zurückgeben
    # ------------------------------------------------------------

    Write-Verbose "Systeminformationen von '$Address' erfolgreich gelesen."

    return [PSCustomObject]$Result
}