#Requires -Version 7.0

function Get-iLOUpdateCapabilities {

    <#
    .SYNOPSIS
        Ermittelt die read-only Firmware-Update-Fähigkeiten eines HPE iLO.

    .DESCRIPTION
        Fragt ausschließlich lesend den Redfish Service Root und den
        veröffentlichten UpdateService eines HPE iLO ab.

        Die Funktion unterstützt die Erkennung von Fähigkeiten für:

        - iLO 4
        - iLO 5
        - iLO 6

        Dabei wird nicht allein anhand der iLO-Generation entschieden.
        Maßgeblich sind die vom konkreten Controller veröffentlichten
        Redfish- und OEM-Eigenschaften.

        Erkannt werden unter anderem:

        - UpdateService
        - ServiceEnabled
        - FirmwareInventory
        - SoftwareInventory
        - SimpleUpdate
        - HttpPushUri
        - MultipartHttpPushUri
        - TaskService
        - Oem.Hp
        - Oem.Hpe
        - Repository
        - Update Task Queue
        - Install Sets

        Die Funktion führt ausschließlich HTTP GET über
        Invoke-iLORedfishRequest aus.

        Es erfolgen kein Upload, kein POST, kein PATCH, kein DELETE
        und keine Änderung am HPE iLO.

    .PARAMETER Address
        Hostname oder IP-Adresse des HPE iLO.

    .PARAMETER Credential
        PSCredential für die Authentifizierung am HPE iLO.

    .PARAMETER ManagerModel
        Erkannte iLO-Generation.

        Beispiele:
        iLO 4
        iLO 5
        iLO 6

    .PARAMETER ManagerFirmwareVersion
        Optional: installierte iLO-Firmwareversion.

    .PARAMETER UpdateServiceUri
        Optional: bereits ermittelte URI des UpdateService.

        Wenn keine URI angegeben wird, verwendet die Funktion den
        vom Redfish Service Root veröffentlichten Endpunkt.

    .PARAMETER TimeoutSec
        Timeout je Redfish-Anfrage in Sekunden.

    .PARAMETER SkipCertificateCheck
        Überspringt bei Bedarf die TLS-Zertifikatsprüfung.

    .EXAMPLE
        $Capabilities = Get-iLOUpdateCapabilities `
            -Address "ilo-beta-mountain.opti-net.at" `
            -Credential $Credential `
            -ManagerModel "iLO 5" `
            -ManagerFirmwareVersion "3.22" `
            -UpdateServiceUri "/redfish/v1/UpdateService/" `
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
        [string]$ManagerModel,

        [Parameter()]
        [string]$ManagerFirmwareVersion,

        [Parameter()]
        [string]$UpdateServiceUri,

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

    if ([string]::IsNullOrWhiteSpace($Address)) {
        throw 'Für die Capability-Abfrage wurde keine iLO-Adresse angegeben.'
    }

    if ([string]::IsNullOrWhiteSpace($ManagerModel)) {
        throw 'Für die Capability-Abfrage wurde kein ManagerModel angegeben.'
    }

    $Address = $Address.Trim()
    $ManagerModel = $ManagerModel.Trim()

    if (-not[STRING]::IsNullOrWhiteSpace($ManagerFirmwareVersion)) {
        $ManagerFirmwareVersion = $ManagerFirmwareVersion.Trim()
    }

    if (-not [string]::IsNullOrWhiteSpace($UpdateServiceUri)) {
        $UpdateServiceUri = $UpdateServiceUri.Trim()
    }

    # ------------------------------------------------------------
    # 2. Ergebnislisten vorbereiten
    # ------------------------------------------------------------

    $CandidateUpdateMethods = [System.Collections.Generic.List[string]]::new()
    $BlockingReasons = [System.Collections.Generic.List[string]]::new()
    $DiscoveryWarnings = [System.Collections.Generic.List[string]]::new()

    # ------------------------------------------------------------
    # 3. Ergebniswerte vorbereiten
    # ------------------------------------------------------------

    $DetectedGeneration = $null
    $ApiFamily = 'Unknown'
    $OemNamespace = $null

    $ServiceRootAvailable = $false
    $UpdateServiceAvailable = $false
    $ServiceEnabled = $null

    $FirmwareInventoryAvailable = $false
    $SoftwareInventoryAvailable = $false
    $TaskServiceAvailable = $false

    $SimpleUpdateSupported = $false
    $HttpPushSupported = $false
    $MultipartPushSupported = $false

    $RepositoryAvailable = $false
    $UpdateQueueAvailable = $false
    $InstallSetsAvailable = $false

    $FirmwareInventoryUri = $null
    $SoftwareInventoryUri = $null
    $TaskServiceUri = $null

    $HttpPushUri = $null
    $MultipartHttpPushUri = $null
    $SimpleUpdateTarget = $null

    $RepositoryUri = $null
    $UpdateQueueUri = $null
    $InstallSetsUri = $null

    $PreferredCandidateMethod = $null
    $CapabilityStatus = 'UNKNOWN'
    $CapabilityReady = $false

    $ServiceRoot = $null
    $UpdateService = $null

    # ------------------------------------------------------------
    # 4. iLO-Generation aus ManagerModel normalisieren
    # ------------------------------------------------------------

    $GenerationMatch = [regex]::Match(
        $ManagerModel,
        '(?i)\biLO\s*([456])\b'
    )

    if ($GenerationMatch.Success) {
        $DetectedGeneration = "iLO $($GenerationMatch.Groups[1].Value)"
    }
    else {
        $DetectedGeneration = $ManagerModel

        $BlockingReasons.Add(
            "Die iLO-Generation konnte aus ManagerModel '$ManagerModel' nicht eindeutig als iLO 4, iLO 5 oder iLO 6 erkannt werden."
        )
    }

    # ------------------------------------------------------------
    # 5. Gemeinsame Request-Parameter vorbereiten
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
    # 6. Redfish Service Root lesen
    # ------------------------------------------------------------

    Write-Verbose "Lese Redfish Service Root von '$Address'."

    $RootRequestParameters = $BaseRequestParameters.Clone()
    $RootRequestParameters['Path'] = '/redfish/v1/'

    try {
        $ServiceRoot = Invoke-iLORedfishRequest @RootRequestParameters
        $ServiceRootAvailable = $true
        $ApiFamily = 'Redfish'
    }
    catch {
        $BlockingReasons.Add(
            "Redfish Service Root konnte nicht gelesen werden: $($_.Exception.Message)"
        )
    }

    # ------------------------------------------------------------
    # 7. Service-Root-Eigenschaften auswerten
    # ------------------------------------------------------------

    if ($ServiceRootAvailable) {

        if (
            $ServiceRoot.PSObject.Properties.Name -contains 'TaskService' -and
            $null -ne $ServiceRoot.TaskService -and
            $ServiceRoot.TaskService.PSObject.Properties.Name -contains '@odata.id'
        ) {
            $TaskServiceUri = [string]$ServiceRoot.TaskService.'@odata.id'

            if (-not[STRING]::IsNullOrWhiteSpace($TaskServiceUri)) {
                $TaskServiceUri = $TaskServiceUri.Trim()
                $TaskServiceAvailable = $true
            }
        }

        if ([string]::IsNullOrWhiteSpace($UpdateServiceUri)) {

            if (
                $ServiceRoot.PSObject.Properties.Name -contains 'UpdateService' -and
                $null -ne $ServiceRoot.UpdateService -and
                $ServiceRoot.UpdateService.PSObject.Properties.Name -contains '@odata.id'
            ) {
                $UpdateServiceUri = [string]$ServiceRoot.UpdateService.'@odata.id'
            }
        }

        # --------------------------------------------------------
        # OEM-Namespace bereits am Service Root erkennen
        # --------------------------------------------------------

        if (
            $ServiceRoot.PSObject.Properties.Name -contains 'Oem' -and
            $null -ne $ServiceRoot.Oem
        ) {
            if ($ServiceRoot.Oem.PSObject.Properties.Name -contains 'Hpe') {
                $OemNamespace = 'Hpe'
            }
            elseif ($ServiceRoot.Oem.PSObject.Properties.Name -contains 'Hp') {
                $OemNamespace = 'Hp'
            }
        }
    }

    # ------------------------------------------------------------
    # 8. UpdateService-Verfügbarkeit prüfen
    # ------------------------------------------------------------

    if ([string]::IsNullOrWhiteSpace($UpdateServiceUri)) {

        if ($DetectedGeneration -eq 'iLO 4') {
            $DiscoveryWarnings.Add(
                'Der Redfish Service Root veröffentlicht keinen UpdateService. Bei iLO 4 kann ein separates Legacy-Verfahren erforderlich sein.'
            )

            $CapabilityStatus = 'LEGACY_INVESTIGATION_REQUIRED'
        }
        else {
            $BlockingReasons.Add(
                'Der Redfish Service Root veröffentlicht keinen UpdateService.'
            )

            $CapabilityStatus = 'UPDATE_SERVICE_NOT_AVAILABLE'
        }
    }
    else {

        $UpdateServiceUri = $UpdateServiceUri.Trim()

        Write-Verbose "Lese UpdateService von '$Address': $UpdateServiceUri"

        $UpdateServiceParameters = $BaseRequestParameters.Clone()
        $UpdateServiceParameters['Path'] = $UpdateServiceUri

        try {
            $UpdateService = Invoke-iLORedfishRequest `
                @UpdateServiceParameters

            $UpdateServiceAvailable = $true
        }
        catch {
            $BlockingReasons.Add(
                "UpdateService '$UpdateServiceUri' konnte nicht gelesen werden: $($_.Exception.Message)"
            )

            $CapabilityStatus = 'UPDATE_SERVICE_READ_FAILED'
        }
    }

    # ------------------------------------------------------------
    # 9. UpdateService-Basiswerte auswerten
    # ------------------------------------------------------------

    if ($UpdateServiceAvailable) {

        if ($UpdateService.PSObject.Properties.Name -contains 'ServiceEnabled') {
            $ServiceEnabled = [bool]$UpdateService.ServiceEnabled
        }

        if (
            $UpdateService.PSObject.Properties.Name -contains 'FirmwareInventory' -and
            $null -ne $UpdateService.FirmwareInventory -and
            $UpdateService.FirmwareInventory.PSObject.Properties.Name -contains '@odata.id'
        ) {
            $FirmwareInventoryUri = [string]$UpdateService.FirmwareInventory.'@odata.id'

            if (-not [string]::IsNullOrWhiteSpace($FirmwareInventoryUri)) {
                $FirmwareInventoryUri = $FirmwareInventoryUri.Trim()
                $FirmwareInventoryAvailable = $true
            }
        }

        if (
            $UpdateService.PSObject.Properties.Name -contains 'SoftwareInventory' -and
            $null -ne $UpdateService.SoftwareInventory -and
            $UpdateService.SoftwareInventory.PSObject.Properties.Name -contains '@odata.id'
        ) {
            $SoftwareInventoryUri = [string]$UpdateService.SoftwareInventory.'@odata.id'

            if (-not[STRING]::IsNullOrWhiteSpace($SoftwareInventoryUri)) {
                $SoftwareInventoryUri = $SoftwareInventoryUri.Trim()
                $SoftwareInventoryAvailable = $true
            }
        }

        # --------------------------------------------------------
        # HTTP Push erkennen
        # --------------------------------------------------------

        if ($UpdateService.PSObject.Properties.Name -contains 'HttpPushUri') {
            $HttpPushUri = [string]$UpdateService.HttpPushUri

            if (-not[STRING]::IsNullOrWhiteSpace($HttpPushUri)) {
                $HttpPushUri = $HttpPushUri.Trim()
                $HttpPushSupported = $true
                $CandidateUpdateMethods.Add('HTTP_PUSH')
            }
        }

        # --------------------------------------------------------
        # Multipart HTTP Push erkennen
        # --------------------------------------------------------

        if (
            $UpdateService.PSObject.Properties.Name -contains 'MultipartHttpPushUri'
        ) {
            $MultipartHttpPushUri = [string]$UpdateService.MultipartHttpPushUri

            if (-not[STRING]::IsNullOrWhiteSpace($MultipartHttpPushUri)) {
                $MultipartHttpPushUri = $MultipartHttpPushUri.Trim()
                $MultipartPushSupported = $true
                $CandidateUpdateMethods.Add('MULTIPART_HTTP_PUSH')
            }
        }

        # --------------------------------------------------------
        # SimpleUpdate erkennen
        # --------------------------------------------------------

        if (
            $UpdateService.PSObject.Properties.Name -contains 'Actions' -and
            $null -ne $UpdateService.Actions
        ) {
            $SimpleUpdateProperty = $UpdateService.Actions.PSObject.Properties |
                Where-Object {
                    $_.Name -match 'SimpleUpdate$'
                } |
                Select-Object -First 1

            if ($null -ne $SimpleUpdateProperty) {

                $SimpleUpdateAction = $SimpleUpdateProperty.Value

                if (
                    $null -ne $SimpleUpdateAction -and
                    $SimpleUpdateAction.PSObject.Properties.Name -contains 'target'
                ) {
                    $SimpleUpdateTarget = [string]$SimpleUpdateAction.target

                    if (-not[STRING]::IsNullOrWhiteSpace($SimpleUpdateTarget)) {
                        $SimpleUpdateTarget = $SimpleUpdateTarget.Trim()
                        $SimpleUpdateSupported = $true
                        $CandidateUpdateMethods.Add('SIMPLE_UPDATE')
                    }
                }
            }
        }

        # --------------------------------------------------------
        # OEM-Namespace erkennen
        # --------------------------------------------------------

        if (
            $UpdateService.PSObject.Properties.Name -contains 'Oem' -and
            $null -ne $UpdateService.Oem
        ) {

            if ($UpdateService.Oem.PSObject.Properties.Name -contains 'Hpe') {
                $OemNamespace = 'Hpe'
            }
            elseif ($UpdateService.Oem.PSObject.Properties.Name -contains 'Hp') {
                $OemNamespace = 'Hp'
            }
        }

        # --------------------------------------------------------
        # HPE-OEM-Ressourcen untersuchen
        # --------------------------------------------------------

        $OemObject = $null

        if (
            -not[STRING]::IsNullOrWhiteSpace($OemNamespace) -and
            $null -ne $UpdateService.Oem
        ) {
            $OemObject = $UpdateService.Oem.PSObject.Properties[
                $OemNamespace
            ].Value
        }

        if ($null -ne $OemObject) {

            # ----------------------------------------------------
            # Repository
            # ----------------------------------------------------

            $RepositoryProperty = $OemObject.PSObject.Properties |
                Where-Object {
                    $_.Name -match '(?i)Repository'
                } |
                Select-Object -First 1

            if ($null -ne $RepositoryProperty) {

                $RepositoryObject = $RepositoryProperty.Value

                if (
                    $null -ne $RepositoryObject -and
                    $RepositoryObject.PSObject.Properties.Name -contains '@odata.id'
                ) {
                    $RepositoryUri = [string]$RepositoryObject.'@odata.id'
                }
                elseif ($RepositoryObject -is [string]) {
                    $RepositoryUri = [string]$RepositoryObject
                }

                if (-not[STRING]::IsNullOrWhiteSpace($RepositoryUri)) {
                    $RepositoryUri = $RepositoryUri.Trim()
                    $RepositoryAvailable = $true
                    $CandidateUpdateMethods.Add('HPE_REPOSITORY')
                }
            }

            # ----------------------------------------------------
            # Update Task Queue
            # ----------------------------------------------------

            $QueueProperty = $OemObject.PSObject.Properties |
                Where-Object {
                    $_.Name -match '(?i)(UpdateTaskQueue|TaskQueue|UpdateQueue)'
                } |
                Select-Object -First 1

            if ($null -ne $QueueProperty) {

                $QueueObject = $QueueProperty.Value

                if (
                    $null -ne $QueueObject -and
                    $QueueObject.PSObject.Properties.Name -contains '@odata.id'
                ) {
                    $UpdateQueueUri = [string]$QueueObject.'@odata.id'
                }
                elseif ($QueueObject -is [string]) {
                    $UpdateQueueUri = [string]$QueueObject
                }

                if (-not[STRING]::IsNullOrWhiteSpace($UpdateQueueUri)) {
                    $UpdateQueueUri = $UpdateQueueUri.Trim()
                    $UpdateQueueAvailable = $true
                }
            }

            # ----------------------------------------------------
            # Install Sets
            # ----------------------------------------------------

            $InstallSetsProperty = $OemObject.PSObject.Properties |
                Where-Object {
                    $_.Name -match '(?i)InstallSets?'
                } |
                Select-Object -First 1

            if ($null -ne $InstallSetsProperty) {

                $InstallSetsObject = $InstallSetsProperty.Value

                if (
                    $null -ne $InstallSetsObject -and
                    $InstallSetsObject.PSObject.Properties.Name -contains '@odata.id'
                ) {
                    $InstallSetsUri = [string]$InstallSetsObject.'@odata.id'
                }
                elseif ($InstallSetsObject -is [string]) {
                    $InstallSetsUri = [string]$InstallSetsObject
                }

                if (-not[STRING]::IsNullOrWhiteSpace($InstallSetsUri)) {
                    $InstallSetsUri = $InstallSetsUri.Trim()
                    $InstallSetsAvailable = $true
                }
            }
        }
    }

    # ------------------------------------------------------------
    # 10. Zusätzliche read-only OEM-Links rekursiv erkennen
    # ------------------------------------------------------------

    if (
        $UpdateServiceAvailable -and
        $null -ne $UpdateService
    ) {

        $UpdateServiceJson = $UpdateService |
            ConvertTo-Json `
                -Depth 20 `
                -Compress

        if (
            -not $RepositoryAvailable -and
            $UpdateServiceJson -match '(?i)Repository'
        ) {
            $DiscoveryWarnings.Add(
                'Im UpdateService wurde ein Repository-Hinweis gefunden, aber keine eindeutige Repository-URI konnte automatisch ermittelt werden.'
            )
        }

        if (
            -not $UpdateQueueAvailable -and
            $UpdateServiceJson -match '(?i)(UpdateTaskQueue|TaskQueue|UpdateQueue)'
        ) {
            $DiscoveryWarnings.Add(
                'Im UpdateService wurde ein Update-Queue-Hinweis gefunden, aber keine eindeutige Queue-URI konnte automatisch ermittelt werden.'
            )
        }

        if (
            -not $InstallSetsAvailable -and
            $UpdateServiceJson -match '(?i)InstallSets?'
        ) {
            $DiscoveryWarnings.Add(
                'Im UpdateService wurde ein Install-Set-Hinweis gefunden, aber keine eindeutige InstallSets-URI konnte automatisch ermittelt werden.'
            )
        }
    }

    # ------------------------------------------------------------
    # 11. ServiceEnabled auswerten
    # ------------------------------------------------------------

    if (
        $UpdateServiceAvailable -and
        $ServiceEnabled -eq $false
    ) {
        $BlockingReasons.Add(
            'Der Redfish UpdateService ist vorhanden, aber ServiceEnabled=False.'
        )
    }

    # ------------------------------------------------------------
    # 12. Kandidaten deduplizieren
    # ------------------------------------------------------------

    $UniqueCandidateMethods = @(
        $CandidateUpdateMethods |
            Select-Object -Unique
    )

    # ------------------------------------------------------------
    # 13. Vorläufig bevorzugtes Verfahren ableiten
    # ------------------------------------------------------------

    if ('MULTIPART_HTTP_PUSH' -in $UniqueCandidateMethods) {
        $PreferredCandidateMethod = 'MULTIPART_HTTP_PUSH'
    }
    elseif ('HTTP_PUSH' -in $UniqueCandidateMethods) {
        $PreferredCandidateMethod = 'HTTP_PUSH'
    }
    elseif ('SIMPLE_UPDATE' -in $UniqueCandidateMethods) {
        $PreferredCandidateMethod = 'SIMPLE_UPDATE'
    }
    elseif ('HPE_REPOSITORY' -in $UniqueCandidateMethods) {
        $PreferredCandidateMethod = 'HPE_REPOSITORY'
    }

    # ------------------------------------------------------------
    # 14. Capability-Status bestimmen
    # ------------------------------------------------------------

    if ($BlockingReasons.Count -gt 0) {

        $CapabilityStatus = 'BLOCKED'
        $CapabilityReady = $false
    }
    elseif (
        $DetectedGeneration -eq 'iLO 4' -and
        -not $UpdateServiceAvailable
    ) {

        $CapabilityStatus = 'LEGACY_INVESTIGATION_REQUIRED'
        $CapabilityReady = $false
    }
    elseif (
        $UpdateServiceAvailable -and
        $UniqueCandidateMethods.Count -gt 0
    ) {

        $CapabilityStatus = 'SUPPORTED_METHOD_FOUND'
        $CapabilityReady = $true
    }
    elseif ($UpdateServiceAvailable) {

        $CapabilityStatus = 'UPDATE_SERVICE_WITHOUT_SUPPORTED_METHOD'
        $CapabilityReady = $false

        $BlockingReasons.Add(
            'Der UpdateService ist erreichbar, veröffentlicht aber kein derzeit erkanntes Updateverfahren.'
        )
    }
    else {

        $CapabilityStatus = 'NOT_SUPPORTED'
        $CapabilityReady = $false
    }

    # ------------------------------------------------------------
    # 15. Ergebnis zurückgeben
    # ------------------------------------------------------------

    return [PSCustomObject]@{
        Address                    = $Address
        ManagerModel               = $ManagerModel
        ManagerFirmwareVersion     = $ManagerFirmwareVersion
        DetectedGeneration         = $DetectedGeneration
        ApiFamily                  = $ApiFamily
        OemNamespace               = $OemNamespace

        ServiceRootAvailable       = $ServiceRootAvailable
        UpdateServiceAvailable     = $UpdateServiceAvailable
        UpdateServiceUri           = $UpdateServiceUri
        ServiceEnabled             = $ServiceEnabled

        FirmwareInventoryAvailable = $FirmwareInventoryAvailable
        FirmwareInventoryUri       = $FirmwareInventoryUri
        SoftwareInventoryAvailable = $SoftwareInventoryAvailable
        SoftwareInventoryUri       = $SoftwareInventoryUri

        TaskServiceAvailable       = $TaskServiceAvailable
        TaskServiceUri             = $TaskServiceUri

        SimpleUpdateSupported      = $SimpleUpdateSupported
        SimpleUpdateTarget         = $SimpleUpdateTarget

        HttpPushSupported          = $HttpPushSupported
        HttpPushUri                = $HttpPushUri

        MultipartPushSupported     = $MultipartPushSupported
        MultipartHttpPushUri       = $MultipartHttpPushUri

        RepositoryAvailable        = $RepositoryAvailable
        RepositoryUri              = $RepositoryUri

        UpdateQueueAvailable       = $UpdateQueueAvailable
        UpdateQueueUri             = $UpdateQueueUri

        InstallSetsAvailable       = $InstallSetsAvailable
        InstallSetsUri             = $InstallSetsUri

        CandidateUpdateMethods     = $UniqueCandidateMethods
        PreferredCandidateMethod   = $PreferredCandidateMethod

        CapabilityStatus           = $CapabilityStatus
        CapabilityReady            = $CapabilityReady

        BlockingReasonCount        = $BlockingReasons.Count
        BlockingReasons            = @($BlockingReasons)

        DiscoveryWarningCount      = $DiscoveryWarnings.Count
        DiscoveryWarnings          = @($DiscoveryWarnings)
    }
}