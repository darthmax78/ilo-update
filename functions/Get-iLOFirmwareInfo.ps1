#Requires -Version 7.0

function Get-iLOFirmwareInfo {

    <#
    .SYNOPSIS
        Liest iLO- und Firmwareinformationen eines HPE ProLiant Servers
        über Redfish aus.

    .DESCRIPTION
        Verwendet die zuvor ermittelten Redfish-Endpunkte Managers und
        UpdateService.

        Die Funktion ermittelt:
        - Manager-Ressource des iLO
        - iLO-Modell
        - iLO-Firmwareversion
        - FirmwareInventory-Endpunkt
        - vorhandene Firmware-Inventareinträge

        Die Funktion arbeitet ausschließlich lesend.

    .PARAMETER Address
        Hostname oder IP-Adresse des HPE iLO.

    .PARAMETER Credential
        PSCredential für die Authentifizierung am HPE iLO.

    .PARAMETER ManagersUri
        URI der Redfish Managers Collection.

        Beispiel:
        /redfish/v1/Managers/

    .PARAMETER UpdateServiceUri
        URI des Redfish UpdateService.

        Beispiel:
        /redfish/v1/UpdateService/

    .PARAMETER TimeoutSec
        Maximale Wartezeit einer Redfish-Anfrage in Sekunden.

        Standard:
        30 Sekunden

    .PARAMETER SkipCertificateCheck
        Überspringt bei Bedarf die TLS-Zertifikatsprüfung.

    .EXAMPLE
        $FirmwareInfo = Get-iLOFirmwareInfo `
            -Address "ilo-longshot.opti-net.at" `
            -Credential $Credential `
            -ManagersUri $Connection.ManagersUri `
            -UpdateServiceUri $Connection.UpdateServiceUri `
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
        [string]$ManagersUri,

        [Parameter(Mandatory)]
        [ValidateNotNullOrEmpty()]
        [string]$UpdateServiceUri,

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

    $Address          = $Address.Trim()
    $ManagersUri      = $ManagersUri.Trim()
    $UpdateServiceUri = $UpdateServiceUri.Trim()

    if ([string]::IsNullOrWhiteSpace($Address)) {
        throw "Für die Firmwareabfrage wurde keine iLO-Adresse angegeben."
    }

    if ([string]::IsNullOrWhiteSpace($ManagersUri)) {
        throw "Für die Firmwareabfrage wurde kein ManagersUri angegeben."
    }

    if ([string]::IsNullOrWhiteSpace($UpdateServiceUri)) {
        throw "Für die Firmwareabfrage wurde kein UpdateServiceUri angegeben."
    }

    # ------------------------------------------------------------
    # 2. Gemeinsame Request-Parameter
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
    # 3. Managers Collection lesen
    # ------------------------------------------------------------

    Write-Verbose "Lese Redfish Managers Collection von '$Address'."

    $ManagerCollectionParameters = $BaseRequestParameters.Clone()
    $ManagerCollectionParameters['Path'] = $ManagersUri

    try {
        $ManagersCollection = Invoke-iLORedfishRequest `
            @ManagerCollectionParameters
    }
    catch {
        throw "Managers Collection konnte auf '$Address' nicht gelesen werden: $($_.Exception.Message)"
    }

    if (
        $ManagersCollection.PSObject.Properties.Name -notcontains 'Members' -or
        $null -eq $ManagersCollection.Members
    ) {
        throw "Die Managers Collection auf '$Address' enthält keine Members."
    }

    $ManagerMembers = @($ManagersCollection.Members)

    if ($ManagerMembers.Count -eq 0) {
        throw "Die Managers Collection auf '$Address' enthält keine Manager-Ressource."
    }

    # ------------------------------------------------------------
    # 4. iLO Manager-Ressource bestimmen
    # ------------------------------------------------------------

    $ManagerUri = $null

    foreach ($ManagerMember in $ManagerMembers) {

        if (
            $null -ne $ManagerMember -and
            $ManagerMember.PSObject.Properties.Name -contains '@odata.id'
        ) {
            $CandidateUri = [string]$ManagerMember.'@odata.id'

            if (-not [string]::IsNullOrWhiteSpace($CandidateUri)) {
                $ManagerUri = $CandidateUri
                break
            }
        }
    }

    if ([string]::IsNullOrWhiteSpace($ManagerUri)) {
        throw "Es konnte keine gültige Manager-Ressource auf '$Address' ermittelt werden."
    }

    Write-Verbose "Manager-Ressource gefunden: $ManagerUri"

    # ------------------------------------------------------------
    # 5. Manager-Ressource lesen
    # ------------------------------------------------------------

    $ManagerRequestParameters = $BaseRequestParameters.Clone()
    $ManagerRequestParameters['Path'] = $ManagerUri

    try {
        $Manager = Invoke-iLORedfishRequest `
            @ManagerRequestParameters
    }
    catch {
        throw "Manager-Ressource '$ManagerUri' konnte auf '$Address' nicht gelesen werden: $($_.Exception.Message)"
    }

    # ------------------------------------------------------------
    # 6. UpdateService lesen
    # ------------------------------------------------------------

    Write-Verbose "Lese Redfish UpdateService von '$Address'."

    $UpdateServiceParameters = $BaseRequestParameters.Clone()
    $UpdateServiceParameters['Path'] = $UpdateServiceUri

    try {
        $UpdateService = Invoke-iLORedfishRequest `
            @UpdateServiceParameters
    }
    catch {
        throw "UpdateService konnte auf '$Address' nicht gelesen werden: $($_.Exception.Message)"
    }

    # ------------------------------------------------------------
    # 7. FirmwareInventory URI bestimmen
    # ------------------------------------------------------------

    $FirmwareInventoryUri = $null

    if (
        $UpdateService.PSObject.Properties.Name -contains 'FirmwareInventory' -and
        $null -ne $UpdateService.FirmwareInventory -and
        $UpdateService.FirmwareInventory.PSObject.Properties.Name -contains '@odata.id'
    ) {
        $FirmwareInventoryUri = [string]$UpdateService.FirmwareInventory.'@odata.id'
    }

    # ------------------------------------------------------------
    # 8. FirmwareInventory lesen
    # ------------------------------------------------------------

    $FirmwareInventory = @()

    if (-not [string]::IsNullOrWhiteSpace($FirmwareInventoryUri)) {

        Write-Verbose "Lese Firmware Inventory: $FirmwareInventoryUri"

        $InventoryRequestParameters = $BaseRequestParameters.Clone()
        $InventoryRequestParameters['Path'] = $FirmwareInventoryUri

        try {
            $InventoryCollection = Invoke-iLORedfishRequest `
                @InventoryRequestParameters
        }
        catch {
            throw "Firmware Inventory konnte auf '$Address' nicht gelesen werden: $($_.Exception.Message)"
        }

        if (
            $InventoryCollection.PSObject.Properties.Name -contains 'Members' -and
            $null -ne $InventoryCollection.Members
        ) {

            foreach ($InventoryMember in @($InventoryCollection.Members)) {

                if (
                    $null -eq $InventoryMember -or
                    $InventoryMember.PSObject.Properties.Name -notcontains '@odata.id'
                ) {
                    continue
                }

                $InventoryMemberUri = [string]$InventoryMember.'@odata.id'

                if ([string]::IsNullOrWhiteSpace($InventoryMemberUri)) {
                    continue
                }

                $InventoryMemberParameters = $BaseRequestParameters.Clone()
                $InventoryMemberParameters['Path'] = $InventoryMemberUri

                try {
                    $InventoryItem = Invoke-iLORedfishRequest `
                        @InventoryMemberParameters
                }
                catch {
                    Write-Verbose "Firmware-Eintrag '$InventoryMemberUri' konnte nicht gelesen werden: $($_.Exception.Message)"
                    continue
                }

                $InventoryName         = $null
                $InventoryVersion      = $null
                $InventoryDescription  = $null
                $InventoryUpdateable   = $null

                if ($InventoryItem.PSObject.Properties.Name -contains 'Name') {
                    $InventoryName = [string]$InventoryItem.Name
                }

                if ($InventoryItem.PSObject.Properties.Name -contains 'Version') {
                    $InventoryVersion = [string]$InventoryItem.Version
                }

                if ($InventoryItem.PSObject.Properties.Name -contains 'Description') {
                    $InventoryDescription = [string]$InventoryItem.Description
                }

                if ($InventoryItem.PSObject.Properties.Name -contains 'Updateable') {
                    $InventoryUpdateable = [bool]$InventoryItem.Updateable
                }

                $FirmwareInventory += [PSCustomObject]@{
                    Name        = $InventoryName
                    Version     = $InventoryVersion
                    Description = $InventoryDescription
                    Updateable  = $InventoryUpdateable
                    Uri         = $InventoryMemberUri
                }
            }
        }
    }

    # ------------------------------------------------------------
    # 9. iLO Managerinformationen übernehmen
    # ------------------------------------------------------------

    $ManagerName            = $null
    $ManagerModel           = $null
    $ManagerFirmwareVersion = $null

    if ($Manager.PSObject.Properties.Name -contains 'Name') {
        $ManagerName = [string]$Manager.Name
    }

    if ($Manager.PSObject.Properties.Name -contains 'Model') {
        $ManagerModel = [string]$Manager.Model
    }

    if ($Manager.PSObject.Properties.Name -contains 'FirmwareVersion') {
        $ManagerFirmwareVersion = [string]$Manager.FirmwareVersion
    }

    # ------------------------------------------------------------
    # 10. Ergebnis erstellen
    # ------------------------------------------------------------

    $Result = [PSCustomObject]@{
        Address                = $Address
        ManagerUri             = $ManagerUri
        ManagerName            = $ManagerName
        ManagerModel           = $ManagerModel
        iLOFirmwareVersion     = $ManagerFirmwareVersion
        UpdateServiceUri       = $UpdateServiceUri
        FirmwareInventoryUri   = $FirmwareInventoryUri
        FirmwareInventoryCount = $FirmwareInventory.Count
        FirmwareInventory      = $FirmwareInventory
    }

    Write-Verbose "Firmwareinformationen von '$Address' erfolgreich gelesen."

    return $Result
}