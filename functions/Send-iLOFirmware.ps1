#Requires -Version 7.0

function Send-iLOFirmware {

    <#
    .SYNOPSIS
        Lädt eine Firmwarekomponente ausschließlich in das HPE iLO Repository.

    .DESCRIPTION
        Führt den ersten kontrollierten Schreibvorgang des ilo-update-Projekts aus.

        Die Funktion unterstützt gegenwärtig ausschließlich RepositoryOnly:

        - UpdateRepository = true
        - UpdateTarget     = false
        - Section          = 0

        Dadurch wird die Firmwaredatei in das HPE iLO Component Repository
        hochgeladen, aber nicht installiert und nicht unmittelbar geflasht.

        Vor dem Upload prüft die Funktion:

        - RepositoryOnly wurde explizit angegeben
        - PreCheck.UpdateReady ist True
        - BlockingReasonCount ist 0
        - alle SHA-256-Werte stimmen überein
        - CapabilityReady ist True
        - UpdateService ist verfügbar und aktiviert
        - HttpPush wird unterstützt
        - Component Repository ist verfügbar
        - Update Task Queue ist verfügbar
        - Firmwaredatei existiert weiterhin
        - Firmwaredatei wurde seit dem PreCheck nicht verändert
        - optionales Component Signature File ist vorhanden

        Unmittelbar vor und nach dem Upload werden das Component Repository
        und die Update Task Queue per GET gelesen.

        Nach dem Upload wird geprüft:

        - Upload wurde vom iLO akzeptiert
        - Firmwarekomponente ist im Repository auffindbar
        - Dateiname stimmt überein
        - Dateigröße stimmt überein
        - Update Task Queue wurde nicht unerwartet verändert

        Die Redfish-Session wird in einem finally-Block entfernt.

        Die Funktion unterstützt:

        -WhatIf
        -Confirm

        Bei -WhatIf werden alle lesenden Sicherheitsprüfungen durchgeführt,
        aber weder eine Redfish-Session erstellt noch eine Datei hochgeladen.

    .PARAMETER Address
        Hostname oder IP-Adresse des HPE iLO.

    .PARAMETER Credential
        PSCredential für die Authentifizierung.

    .PARAMETER PreCheck
        Ergebnisobjekt aus Test-iLOUpdatePreCheck.

    .PARAMETER Capabilities
        Ergebnisobjekt aus Get-iLOUpdateCapabilities.

    .PARAMETER RepositoryOnly
        Muss explizit angegeben werden.

        Die Funktion unterstützt derzeit keinen anderen Uploadmodus.

    .PARAMETER ComponentSignaturePath
        Optionaler Pfad zu einer zum Firmwarepaket gehörenden
        Component-Signature-Datei mit der Endung .compsig.

    .PARAMETER TimeoutSec
        Timeout für einzelne HTTP-Anfragen.

    .PARAMETER RepositoryVerificationTimeoutSec
        Maximale Wartezeit auf die Sichtbarkeit der hochgeladenen
        Komponente im Repository.

    .PARAMETER PollIntervalSec
        Intervall zwischen den read-only Repository-Abfragen.

    .PARAMETER SkipCertificateCheck
        Überspringt bei Bedarf die TLS-Zertifikatsprüfung.

    .EXAMPLE
        $UploadPreview = Send-iLOFirmware `
            -Address "ilo-beta-mountain.opti-net.at" `
            -Credential $Credential `
            -PreCheck $PreCheck `
            -Capabilities $Capabilities `
            -RepositoryOnly `
            -SkipCertificateCheck `
            -WhatIf

    .EXAMPLE
        $UploadResult = Send-iLOFirmware `
            -Address "ilo-beta-mountain.opti-net.at" `
            -Credential $Credential `
            -PreCheck $PreCheck `
            -Capabilities $Capabilities `
            -RepositoryOnly `
            -SkipCertificateCheck `
            -Confirm

    .OUTPUTS
        PSCustomObject
    #>

    [CmdletBinding(
        SupportsShouldProcess,
        ConfirmImpact = 'High'
    )]
    param (
        [Parameter(Mandatory)]
        [ValidateNotNullOrEmpty()]
        [string]$Address,

        [Parameter(Mandatory)]
        [ValidateNotNull()]
        [System.Management.Automation.PSCredential]$Credential,

        [Parameter(Mandatory)]
        [ValidateNotNull()]
        [PSObject]$PreCheck,

        [Parameter(Mandatory)]
        [ValidateNotNull()]
        [PSObject]$Capabilities,

        [Parameter(Mandatory)]
        [ValidateNotNull()]
        [PSObject]$ExportResult,

        [Parameter(Mandatory)]
        [switch]$RepositoryOnly,

        [Parameter()]
        [string]$ComponentSignaturePath,

        [Parameter()]
        [ValidateRange(1, 1800)]
        [int]$TimeoutSec = 300,

        [Parameter()]
        [ValidateRange(5, 1800)]
        [int]$RepositoryVerificationTimeoutSec = 180,

        [Parameter()]
        [ValidateRange(1, 60)]
        [int]$PollIntervalSec = 5,

        [Parameter()]
        [switch]$SkipCertificateCheck
    )

    Set-StrictMode -Version Latest

    # ------------------------------------------------------------
    # 1. Standardwerte und Ergebnislisten
    # ------------------------------------------------------------

    $BlockingReasons = [System.Collections.Generic.List[string]]::new()
    $Warnings = [System.Collections.Generic.List[string]]::new()

    $UploadAttempted = $false
    $UploadAccepted = $false
    $UploadVerified = $false
    $ComponentVerified = $false

    $SessionCreated = $false
    $SessionRemoved = $false
    $SessionRemovalError = $null

    $StatusCode = $null
    $StatusDescription = $null
    $UploadError = $null
    $UploadResponseContent = $null

    # FWPKG-Vertrauenskette aus Planning und PreCheck.
    $PackagePath = $null
    $PackageFile = $null

    $ExpectedPackageSHA256 = $null
    $PlanningPackageSHA256 = $null
    $PreCheckPackageSHA256 = $null
    $PackageHashesMatch = $false

    # Tatsächliches Uploadartefakt aus Export-iLOFirmwareImage.
    $FirmwarePath = $null
    $FirmwareFile = $null
    $FirmwareSizeBytes = $null

    $ExpectedImageSHA256 = $null
    $ExportedImageSHA256 = $null
    $UploadSHA256 = $null
    $ImageHashesMatch = $false

    # Gesamtzustand für bestehende Ergebnis- und Sicherheitslogik.
    $HashesMatch = $false

    $HttpPushUri = $null
    $RepositoryUri = $null
    $UpdateQueueUri = $null

    $RepositoryCountBefore = $null
    $RepositoryCountAfter = $null
    $QueueCountBefore = $null
    $QueueCountAfter = $null

    $RepositoryMemberUrisBefore = @()
    $RepositoryMemberUrisAfter = @()
    $NewRepositoryMemberUris = @()

    $UploadedComponentUri = $null
    $UploadedFilename = $null
    $UploadedVersion = $null
    $UploadedSizeBytes = $null
    $UploadedComponentUriInternal = $null

    $UnexpectedTaskCreated = $false
    $UpdateTargetRequested = $false
    $UpdateStarted = $false

    $UploadCurrentEtag = [guid]::NewGuid().ToString('N')

    # ------------------------------------------------------------
    # Chunked Upload
    # ------------------------------------------------------------

    # HPE erlaubt pro Upload-Section maximal 32 MiB.
    [long]$MaximumSectionSizeBytes = 32MB

    $ChunkedUpload = $false
    $SectionCount = 0

    $SectionPlan = [System.Collections.Generic.List[object]]::new()
    $SectionResults = [System.Collections.Generic.List[object]]::new()

    $CurrentSectionNumber = $null
    $CurrentSectionOffset = $null
    $CurrentSectionSizeBytes = $null

    $Session = $null
    $RemovalResult = $null

    $Handler = $null
    $HttpClient = $null
    $MultipartContent = $null
    $SessionKeyContent = $null
    $ParametersContent = $null
    $FirmwareStream = $null
    $FirmwareContent = $null
    $SignatureStream = $null
    $SignatureContent = $null
    $HttpResponse = $null

    # ------------------------------------------------------------
    # 2. Eingaben normalisieren
    # ------------------------------------------------------------

    if ([string]::IsNullOrWhiteSpace($Address)) {
        throw 'Für den Firmwareupload wurde keine iLO-Adresse angegeben.'
    }

    $Address = $Address.Trim()

    if ([string]::IsNullOrWhiteSpace($Credential.UserName)) {
        throw 'Das angegebene Credential enthält keinen Benutzernamen.'
    }

    if ($null -eq $Credential.Password) {
        throw 'Das angegebene Credential enthält kein Kennwort.'
    }

    if (-not $RepositoryOnly) {
        $BlockingReasons.Add(
            'Send-iLOFirmware unterstützt derzeit ausschließlich RepositoryOnly.'
        )
    }

    # Harte interne Sicherheitsvorgaben.
    $UpdateRepository = $true
    $UpdateTarget = $false
    $Section = 0

    # ------------------------------------------------------------
    # 3. Abhängigkeiten prüfen
    # ------------------------------------------------------------

    $RequiredCommands = @(
        'Invoke-iLORedfishRequest'
        'New-iLORedfishSession'
        'Remove-iLORedfishSession'
        'Wait-iLOUpdateServiceReady'
    )

    foreach ($CommandName in $RequiredCommands) {

        $Command = Get-Command `
            -Name $CommandName `
            -CommandType Function `
            -ErrorAction SilentlyContinue

        if ($null -eq $Command) {
            throw "Die erforderliche Funktion '$CommandName' ist nicht geladen."
        }
    }

    # ------------------------------------------------------------
    # 4. PreCheck-Eigenschaften prüfen
    # ------------------------------------------------------------

    $RequiredPreCheckProperties = @(
        'Hostname'
        'UpdateReady'
        'BlockingReasonCount'
        'FirmwarePath'
        'FirmwareExistsCurrent'
        'ExpectedSHA256'
        'PlanningSHA256'
        'CurrentSHA256'
        'AllHashesMatch'
    )

    foreach ($PropertyName in $RequiredPreCheckProperties) {

        if ($PreCheck.PSObject.Properties.Name -notcontains $PropertyName) {
            throw "Dem PreCheck-Objekt fehlt die Eigenschaft '$PropertyName'."
        }
    }

    $PreCheckHostname = [string]$PreCheck.Hostname
    $PreCheckUpdateReady = [bool]$PreCheck.UpdateReady
    $PreCheckBlockingReasonCount = [int]$PreCheck.BlockingReasonCount

    $PackagePath = [string]$PreCheck.FirmwarePath

    $ExpectedPackageSHA256 = [string]$PreCheck.ExpectedSHA256
    $PlanningPackageSHA256 = [string]$PreCheck.PlanningSHA256
    $PreCheckPackageSHA256 = [string]$PreCheck.CurrentSHA256

    if (
        -not [string]::IsNullOrWhiteSpace(
            $PackagePath
        )
    ) {
        $PackagePath = $PackagePath.Trim()
        $PackageFile = [System.IO.Path]::GetFileName(
            $PackagePath
        )
    }

    if (
        [STRING]::IsNullOrWhiteSpace($PreCheckHostname) -or
        -not $PreCheckHostname.Equals(
            $Address,
            [System.StringComparison]::OrdinalIgnoreCase
        )
    ) {
        $BlockingReasons.Add(
            "Das PreCheck-Ergebnis gehört nicht eindeutig zum Ziel '$Address'."
        )
    }

    if (-not $PreCheckUpdateReady) {
        $BlockingReasons.Add(
            'Der Update-PreCheck hat UpdateReady=False geliefert.'
        )
    }

    if ($PreCheckBlockingReasonCount -gt 0) {

        $BlockingReasons.Add(
            "Der Update-PreCheck enthält $PreCheckBlockingReasonCount Blockierungsgründe."
        )

        if (
            $PreCheck.PSObject.Properties.Name -contains
            'BlockingReasons'
        ) {
            foreach ($Reason in @($PreCheck.BlockingReasons)) {

                if (
                    -not [string]::IsNullOrWhiteSpace(
                        [string]$Reason
                    )
                ) {
                    $BlockingReasons.Add(
                        "PreCheck: $Reason"
                    )
                }
            }
        }
    }

    if (-not [bool]$PreCheck.FirmwareExistsCurrent) {
        $BlockingReasons.Add(
            'Der PreCheck bestätigt die Firmwaredatei nicht als vorhanden.'
        )
    }

    if (-not [bool]$PreCheck.AllHashesMatch) {
        $BlockingReasons.Add(
            'Der PreCheck bestätigt die dreistufige Hashkette nicht.'
        )
    }

    # ------------------------------------------------------------
    # 5. ExportResult prüfen
    # ------------------------------------------------------------

    $RequiredExportResultProperties = @(
        'SourcePackagePath'
        'SourcePackageFile'
        'PackageHashVerifiedCurrent'
        'FirmwareImageFile'
        'ExpectedImageSizeBytes'
        'ExportedImageSizeBytes'
        'ExpectedImageSHA256'
        'ExportedImageSHA256'
        'ImageSizeVerified'
        'ImageHashVerified'
        'ExportPath'
        'ExportVerified'
        'Status'
        'BlockingReasonCount'
    )

    foreach ($PropertyName in $RequiredExportResultProperties) {

        if (
            $ExportResult.PSObject.Properties.Name -notcontains
            $PropertyName
        ) {
            throw (
                "Dem ExportResult-Objekt fehlt die erforderliche " +
                "Eigenschaft '$PropertyName'."
            )
        }
    }

    if (-not [bool]$ExportResult.PackageHashVerifiedCurrent) {
        $BlockingReasons.Add(
            'ExportResult bestätigt den aktuellen FWPKG-Hash nicht.'
        )
    }

    if (-not [bool]$ExportResult.ImageSizeVerified) {
        $BlockingReasons.Add(
            'ExportResult bestätigt die Größe des Firmware-Images nicht.'
        )
    }

    if (-not [bool]$ExportResult.ImageHashVerified) {
        $BlockingReasons.Add(
            'ExportResult bestätigt den SHA-256 des Firmware-Images nicht.'
        )
    }

    if (-not [bool]$ExportResult.ExportVerified) {
        $BlockingReasons.Add(
            'Das Firmware-Image ist nicht mit ExportVerified=True bestätigt.'
        )
    }

    if ([int]$ExportResult.BlockingReasonCount -gt 0) {

        $BlockingReasons.Add(
            "ExportResult enthält $($ExportResult.BlockingReasonCount) " +
            'Blockierungsgründe.'
        )

        if (
            $ExportResult.PSObject.Properties.Name -contains
            'BlockingReasons'
        ) {
            foreach ($Reason in @(
                $ExportResult.BlockingReasons
            )) {
                if (
                    -not [string]::IsNullOrWhiteSpace(
                        [string]$Reason
                    )
                ) {
                    $BlockingReasons.Add(
                        "ExportResult: $Reason"
                    )
                }
            }
        }
    }

    $AcceptedExportStatuses = @(
        'EXPORT_VERIFIED'
        'EXISTING_IMAGE_VERIFIED'
    )

    $ExportStatus = [string]$ExportResult.Status

    if ($ExportStatus -notin $AcceptedExportStatuses) {
        $BlockingReasons.Add(
            "ExportResult besitzt keinen zulässigen Status: '$ExportStatus'."
        )
    }

    $ExportSourcePackagePath = (
        [string]$ExportResult.SourcePackagePath
    )

    if (
        [string]::IsNullOrWhiteSpace(
            $ExportSourcePackagePath
        )
    ) {
        $BlockingReasons.Add(
            'ExportResult enthält keinen SourcePackagePath.'
        )
    }
    elseif (
        [string]::IsNullOrWhiteSpace(
            $PackagePath
        ) -or
        -not (
            (
                [System.IO.Path]::GetFullPath(
                    $ExportSourcePackagePath
                )
            ).Equals(
                [System.IO.Path]::GetFullPath(
                    $PackagePath
                ),
                [System.StringComparison]::OrdinalIgnoreCase
            )
        )
    ) {
        $BlockingReasons.Add(
            'ExportResult stammt nicht aus dem FWPKG des aktuellen PreChecks.'
        )
    }

    $FirmwarePath = [string]$ExportResult.ExportPath
    $FirmwareFile = [string]$ExportResult.FirmwareImageFile
    $FirmwareSizeBytes = [long]$ExportResult.ExportedImageSizeBytes

    $ExpectedImageSHA256 = (
        [string]$ExportResult.ExpectedImageSHA256
    )

    $ExportedImageSHA256 = (
        [string]$ExportResult.ExportedImageSHA256
    )

    # ------------------------------------------------------------
    # 5. Capability-Eigenschaften prüfen
    # ------------------------------------------------------------

    $RequiredCapabilityProperties = @(
        'Address'
        'CapabilityReady'
        'UpdateServiceAvailable'
        'UpdateServiceUri'
        'ServiceEnabled'
        'HttpPushSupported'
        'HttpPushUri'
        'RepositoryAvailable'
        'RepositoryUri'
        'UpdateQueueAvailable'
        'UpdateQueueUri'
    )

    foreach ($PropertyName in $RequiredCapabilityProperties) {

        if (
            $Capabilities.PSObject.Properties.Name -notcontains
            $PropertyName
        ) {
            throw "Dem Capability-Objekt fehlt die Eigenschaft '$PropertyName'."
        }
    }

    $CapabilityAddress = [string]$Capabilities.Address

    if (
        [STRING]::IsNullOrWhiteSpace($CapabilityAddress) -or
        -not $CapabilityAddress.Equals(
            $Address,
            [System.StringComparison]::OrdinalIgnoreCase
        )
    ) {
        $BlockingReasons.Add(
            "Das Capability-Ergebnis gehört nicht eindeutig zum Ziel '$Address'."
        )
    }

    if (-not [bool]$Capabilities.CapabilityReady) {
        $BlockingReasons.Add(
            'Die Update-Capabilities sind nicht freigegeben: CapabilityReady=False.'
        )
    }

    if (-not [bool]$Capabilities.UpdateServiceAvailable) {
        $BlockingReasons.Add(
            'Der Redfish UpdateService ist nicht verfügbar.'
        )
    }

    if ([bool]$Capabilities.ServiceEnabled -ne $true) {
        $BlockingReasons.Add(
            'Der Redfish UpdateService ist nicht aktiviert.'
        )
    }

    if (-not [bool]$Capabilities.HttpPushSupported) {
        $BlockingReasons.Add(
            'Das iLO veröffentlicht keinen unterstützten HttpPushUri.'
        )
    }

    if (-not [bool]$Capabilities.RepositoryAvailable) {
        $BlockingReasons.Add(
            'Das HPE Component Repository ist nicht verfügbar.'
        )
    }

    if (-not [bool]$Capabilities.UpdateQueueAvailable) {
        $BlockingReasons.Add(
            'Die HPE Update Task Queue ist nicht verfügbar.'
        )
    }

    $HttpPushUri = [string]$Capabilities.HttpPushUri
    $RepositoryUri = [string]$Capabilities.RepositoryUri
    $UpdateQueueUri = [string]$Capabilities.UpdateQueueUri

    if ([string]::IsNullOrWhiteSpace($HttpPushUri)) {
        $BlockingReasons.Add(
            'Das Capability-Ergebnis enthält keinen HttpPushUri.'
        )
    }
    else {
        $HttpPushUri = $HttpPushUri.Trim()
    }

    if ([string]::IsNullOrWhiteSpace($RepositoryUri)) {
        $BlockingReasons.Add(
            'Das Capability-Ergebnis enthält keine RepositoryUri.'
        )
    }
    else {
        $RepositoryUri = $RepositoryUri.Trim()
    }

    if ([string]::IsNullOrWhiteSpace($UpdateQueueUri)) {
        $BlockingReasons.Add(
            'Das Capability-Ergebnis enthält keine UpdateQueueUri.'
        )
    }
    else {
        $UpdateQueueUri = $UpdateQueueUri.Trim()
    }

    # ------------------------------------------------------------
    # Uploadartefakt unmittelbar vor Upload prüfen
    # ------------------------------------------------------------

    if ([string]::IsNullOrWhiteSpace($FirmwarePath)) {

        $BlockingReasons.Add(
            'ExportResult enthält keinen ExportPath.'
        )
    }
    else {

        $FirmwarePath = $FirmwarePath.Trim()

        if (
            -not (
                Test-Path `
                    -LiteralPath $FirmwarePath `
                    -PathType Leaf
            )
        ) {
            $BlockingReasons.Add(
                "Das exportierte Firmware-Image ist nicht vorhanden: " +
                $FirmwarePath
            )
        }
        else {

            $FirmwarePath = (
                Resolve-Path -LiteralPath $FirmwarePath
            ).Path

            $CurrentFirmwareFile = [System.IO.Path]::GetFileName(
                $FirmwarePath
            )

            if (
                [string]::IsNullOrWhiteSpace(
                    $FirmwareFile
                )
            ) {
                $BlockingReasons.Add(
                    'ExportResult enthält keinen FirmwareImageFile-Wert.'
                )
            }
            elseif (
                -not $CurrentFirmwareFile.Equals(
                    $FirmwareFile,
                    [System.StringComparison]::OrdinalIgnoreCase
                )
            ) {
                $BlockingReasons.Add(
                    "Der Dateiname des exportierten Firmware-Images stimmt " +
                    "nicht mit ExportResult überein. ExportResult: " +
                    "'$FirmwareFile'; aktuell: '$CurrentFirmwareFile'."
                )
            }

            $FirmwareFileInfo = Get-Item `
                -LiteralPath $FirmwarePath `
                -ErrorAction Stop

            $CurrentFirmwareSizeBytes = (
                [long]$FirmwareFileInfo.Length
            )

            if ($CurrentFirmwareSizeBytes -le 0) {
                $BlockingReasons.Add(
                    "Das exportierte Firmware-Image '$FirmwarePath' ist leer."
                )
            }

            if (
                $CurrentFirmwareSizeBytes -ne
                $FirmwareSizeBytes
            ) {
                $BlockingReasons.Add(
                    'Die Größe des exportierten Firmware-Images hat sich ' +
                    "verändert. ExportResult: $FirmwareSizeBytes Byte; " +
                    "aktuell: $CurrentFirmwareSizeBytes Byte."
                )
            }

            try {
                $UploadSHA256 = (
                    Get-FileHash `
                        -LiteralPath $FirmwarePath `
                        -Algorithm SHA256 `
                        -ErrorAction Stop
                ).Hash.Trim().ToUpperInvariant()
            }
            catch {
                $BlockingReasons.Add(
                    'Der SHA-256 des exportierten Firmware-Images konnte ' +
                    "nicht erneut berechnet werden: $($_.Exception.Message)"
                )
            }
        }
    }

    # ------------------------------------------------------------
    # Hashketten getrennt validieren
    # ------------------------------------------------------------

    $HashPattern = '^[A-F0-9]{64}$'

    # ------------------------------------------------------------
    # FWPKG-Vertrauenskette
    # ------------------------------------------------------------

    $PackageHashValues = [ordered]@{
        ExpectedPackageSHA256 = $ExpectedPackageSHA256
        PlanningPackageSHA256 = $PlanningPackageSHA256
        PreCheckPackageSHA256 = $PreCheckPackageSHA256
    }

    [string[]]$PackageHashNames = @(
        $PackageHashValues.Keys |
            ForEach-Object {
                [string]$_
            }
    )

    foreach ($HashName in $PackageHashNames) {

        $HashValue = [string]$PackageHashValues[$HashName]

        if ([string]::IsNullOrWhiteSpace($HashValue)) {

            $BlockingReasons.Add(
                "Der Paket-Hashwert '$HashName' fehlt."
            )

            continue
        }

        $HashValue = $HashValue.Trim().ToUpperInvariant()
        $PackageHashValues[$HashName] = $HashValue

        if ($HashValue -notmatch $HashPattern) {
            $BlockingReasons.Add(
                "Der Paket-Hashwert '$HashName' ist kein gültiger SHA-256."
            )
        }
    }

    $ExpectedPackageSHA256 = (
        [string]$PackageHashValues.ExpectedPackageSHA256
    )

    $PlanningPackageSHA256 = (
        [string]$PackageHashValues.PlanningPackageSHA256
    )

    $PreCheckPackageSHA256 = (
        [string]$PackageHashValues.PreCheckPackageSHA256
    )

    if (
        $ExpectedPackageSHA256 -match $HashPattern -and
        $PlanningPackageSHA256 -match $HashPattern -and
        $PreCheckPackageSHA256 -match $HashPattern
    ) {
        $PackageHashesMatch = (
            $ExpectedPackageSHA256.Equals(
                $PlanningPackageSHA256,
                [System.StringComparison]::OrdinalIgnoreCase
            ) -and
            $ExpectedPackageSHA256.Equals(
                $PreCheckPackageSHA256,
                [System.StringComparison]::OrdinalIgnoreCase
            )
        )

        if (-not $PackageHashesMatch) {
            $BlockingReasons.Add(
                'ExpectedPackageSHA256, PlanningPackageSHA256 und ' +
                'PreCheckPackageSHA256 stimmen nicht überein.'
            )
        }
    }

    # ------------------------------------------------------------
    # Firmware-Image-Vertrauenskette
    # ------------------------------------------------------------

    $ImageHashValues = [ordered]@{
        ExpectedImageSHA256 = $ExpectedImageSHA256
        ExportedImageSHA256 = $ExportedImageSHA256
        UploadSHA256        = $UploadSHA256
    }

    [string[]]$ImageHashNames = @(
        $ImageHashValues.Keys |
            ForEach-Object {
                [string]$_
            }
    )

    foreach ($HashName in $ImageHashNames) {

        $HashValue = [string]$ImageHashValues[$HashName]

        if ([string]::IsNullOrWhiteSpace($HashValue)) {
            $BlockingReasons.Add(
                "Der Image-Hashwert '$HashName' fehlt."
            )

            continue
        }

        $HashValue = $HashValue.Trim().ToUpperInvariant()
        $ImageHashValues[$HashName] = $HashValue

        if ($HashValue -notmatch $HashPattern) {
            $BlockingReasons.Add(
                "Der Image-Hashwert '$HashName' ist kein gültiger SHA-256."
            )
        }
    }

    $ExpectedImageSHA256 = (
        [string]$ImageHashValues.ExpectedImageSHA256
    )

    $ExportedImageSHA256 = (
        [string]$ImageHashValues.ExportedImageSHA256
    )

    $UploadSHA256 = (
        [string]$ImageHashValues.UploadSHA256
    )

    if (
        $ExpectedImageSHA256 -match $HashPattern -and
        $ExportedImageSHA256 -match $HashPattern -and
        $UploadSHA256 -match $HashPattern
    ) {
        $ImageHashesMatch = (
            $ExpectedImageSHA256.Equals(
                $ExportedImageSHA256,
                [System.StringComparison]::OrdinalIgnoreCase
            ) -and
            $ExpectedImageSHA256.Equals(
                $UploadSHA256,
                [System.StringComparison]::OrdinalIgnoreCase
            )
        )

        if (-not $ImageHashesMatch) {
            $BlockingReasons.Add(
                'ExpectedImageSHA256, ExportedImageSHA256 und ' +
                'UploadSHA256 stimmen nicht überein.'
            )
        }
    }

    $HashesMatch = (
        $PackageHashesMatch -and
        $ImageHashesMatch
    )
    
    # ------------------------------------------------------------
    # 7. Uploadstrategie bestimmen
    # ------------------------------------------------------------

    $FirmwareExtension = (
        [System.IO.Path]::GetExtension(
            $FirmwareFile
        )
    ).ToLowerInvariant()

    $HasComponentSignature = (
        -not [string]::IsNullOrWhiteSpace(
            $ComponentSignaturePath
        )
    )

    switch ($FirmwareExtension) {

        '.bin' {

            if (-not $HasComponentSignature) {

                $UploadStrategy = 'RAW_BIN_SINGLE'

                $UploadRequiresChunking = $false
                $UploadRequiresSignature = $false

                $UploadStrategyReason = (
                    'Raw-BIN ohne separate Component Signature. ' +
                    'HPE uploadcomp verwendet hierfür einen ' +
                    'einzelnen vollständigen Upload.'
                )
            }
            else {

                $UploadRequiresSignature = $true

                if (
                    $FirmwareSizeBytes -gt
                    $MaximumSectionSizeBytes
                ) {

                    $UploadStrategy = 'SIGNED_COMPONENT_CHUNKED'
                    $UploadRequiresChunking = $true

                    $UploadStrategyReason = (
                        'Signierte Komponente größer als 32 MiB. ' +
                        'HPE uploadcomp verwendet fragmentierte Uploads.'
                    )
                }
                else {

                    $UploadStrategy = 'SIGNED_COMPONENT_SINGLE'
                    $UploadRequiresChunking = $false

                    $UploadStrategyReason = (
                        'Signierte Komponente innerhalb der ' +
                        '32-MiB-Grenze.'
                    )
                }
            }
        }

        '.fwpkg' {

            $UploadStrategy = 'FWPKG_V2_DIRECT'

            $UploadRequiresChunking = $false
            $UploadRequiresSignature = $false

            $UploadStrategyReason = (
                'FWPKG-v2: direkter Paketupload gemäß ' +
                'HPE-Referenzimplementierung. ' +
                'Versionsabhängige Freigabe noch erforderlich.'
            )
        }

        default {

            $UploadStrategy = 'UNSUPPORTED'

            $BlockingReasons.Add(
                "Für die Dateiendung '$FirmwareExtension' " +
                'ist keine freigegebene Uploadstrategie definiert.'
            )
        }
    }

    Write-Verbose (
        "Uploadstrategie: $UploadStrategy. " +
        "$UploadStrategyReason"
    )

       # ------------------------------------------------------------
    # 7a. Upload-Sections entsprechend Strategie planen
    # ------------------------------------------------------------

    if (
        $null -ne $FirmwareSizeBytes -and
        $FirmwareSizeBytes -gt 0
    ) {

        $SectionPlan.Clear()

        switch ($UploadStrategy) {

            'RAW_BIN_SINGLE' {

                $ChunkedUpload = $false
                $SectionCount = 1

                $SectionPlan.Add(
                    [PSCustomObject]@{
                        SectionNumber     = 0
                        OffsetBytes       = [long]0
                        SizeBytes         = [long]$FirmwareSizeBytes
                        ComponentFilename = $FirmwareFile
                        UpdateRepository  = $true
                        UpdateTarget      = $false
                    }
                )
            }

            'SIGNED_COMPONENT_SINGLE' {

                $ChunkedUpload = $false
                $SectionCount = 1

                $SectionPlan.Add(
                    [PSCustomObject]@{
                        SectionNumber     = 0
                        OffsetBytes       = [long]0
                        SizeBytes         = [long]$FirmwareSizeBytes
                        ComponentFilename = $FirmwareFile
                        UpdateRepository  = $true
                        UpdateTarget      = $false
                    }
                )
            }

            'SIGNED_COMPONENT_CHUNKED' {

                $ChunkedUpload = $true

                $SectionCount = [int][Math]::Ceiling(
                    $FirmwareSizeBytes /
             [double]$MaximumSectionSizeBytes
                )

                for (
                    $PlannedSectionNumber = 0
                    $PlannedSectionNumber -lt $SectionCount
                    $PlannedSectionNumber++
                ) {

                    [long]$PlannedOffsetBytes = (
                        [long]$PlannedSectionNumber *
                        $MaximumSectionSizeBytes
                    )

                    [long]$PlannedRemainingBytes = (
                        $FirmwareSizeBytes -
                        $PlannedOffsetBytes
                    )

                    [long]$PlannedSizeBytes = :Min(
                        $MaximumSectionSizeBytes,
                        $PlannedRemainingBytes
                    )

                    if ($PlannedSizeBytes -le 0) {

                        $BlockingReasons.Add(
                            "Für Section $PlannedSectionNumber wurde " +
                            "eine ungültige Größe berechnet."
                        )

                        continue
                    }

                    $SectionPlan.Add(
                        [PSCustomObject]@{
                            SectionNumber     = $PlannedSectionNumber
                            OffsetBytes       = $PlannedOffsetBytes
                            SizeBytes         = $PlannedSizeBytes
                            ComponentFilename = $FirmwareFile
                            UpdateRepository  = $true
                            UpdateTarget      = $false
                        }
                    )
                }
            }

            'FWPKG_V2_DIRECT' {

                $ChunkedUpload = $false
                $SectionCount = 0

                $BlockingReasons.Add(
                    'FWPKG_V2_DIRECT ist erkannt, aber noch nicht ' +
                    'für den tatsächlichen Upload freigegeben.'
                )
            }

            default {

                $ChunkedUpload = $false
                $SectionCount = 0

                $BlockingReasons.Add(
                    "Für UploadStrategy '$UploadStrategy' ist " +
                    'keine freigegebene Section-Planung vorhanden.'
                )
            }
        }

        # --------------------------------------------------------
        # Section-Plan validieren
        # --------------------------------------------------------

        if ($SectionCount -gt 0) {

            if ($SectionPlan.Count -ne $SectionCount) {

                $BlockingReasons.Add(
                    "Der Section-Plan enthält $($SectionPlan.Count) " +
                    "Sections, erwartet wurden $SectionCount."
                )
            }

            $PlannedTotalBytes = (
                $SectionPlan |
                    Measure-Object `
                        -Property SizeBytes `
                        -Sum
            ).Sum

            if (
                $null -eq $PlannedTotalBytes -or
                [long]$PlannedTotalBytes -ne $FirmwareSizeBytes
            ) {

                $BlockingReasons.Add(
                    "Die Summe der geplanten Sections entspricht " +
                    "nicht der Firmwaregröße. Firmware: " +
                    "$FirmwareSizeBytes Byte; geplant: " +
                    "$PlannedTotalBytes Byte."
                )
            }
        }
    }
    else {

        $BlockingReasons.Add(
            'Die Größe der Firmwaredatei ist für die Section-Planung ungültig.'
        )
    }

    # ------------------------------------------------------------
    # 8. Optionales Component Signature File prüfen
    # ------------------------------------------------------------

    $SignaturePath = $null
    $SignatureFile = $null
    $SignatureSizeBytes = $null

    if (
        -not [string]::IsNullOrWhiteSpace(
            $ComponentSignaturePath
        )
    ) {

        $ComponentSignaturePath = $ComponentSignaturePath.Trim()

        if (
            -not (
                Test-Path `
                    -LiteralPath $ComponentSignaturePath `
                    -PathType Leaf
            )
        ) {
            $BlockingReasons.Add(
                "Die Component-Signature-Datei wurde nicht gefunden: $ComponentSignaturePath"
            )
        }
        else {

            $SignaturePath = (
                Resolve-Path -LiteralPath $ComponentSignaturePath
            ).Path

            $SignatureFile = [System.IO.Path]::GetFileName(
                $SignaturePath
            )

            $SignatureInfo = Get-Item `
                -LiteralPath $SignaturePath `
                -ErrorAction Stop

            $SignatureSizeBytes = [long]$SignatureInfo.Length

            if ($SignatureSizeBytes -le 0) {
                $BlockingReasons.Add(
                    "Die Component-Signature-Datei '$SignaturePath' ist leer."
                )
            }

            if (
                -not $SignatureFile.EndsWith(
                    '.compsig',
                    [System.StringComparison]::OrdinalIgnoreCase
                )
            ) {
                $BlockingReasons.Add(
                    "Die Component-Signature-Datei '$SignatureFile' besitzt nicht die Endung '.compsig'."
                )
            }
        }
    }

    # ------------------------------------------------------------
    # 9. Gemeinsame read-only GET-Parameter
    # ------------------------------------------------------------

    $GetRequestBase = @{
        Address    = $Address
        Credential = $Credential
        TimeoutSec = [Math]::Min($TimeoutSec, 300)
    }

    if ($SkipCertificateCheck) {
        $GetRequestBase['SkipCertificateCheck'] = $true
    }

    # ------------------------------------------------------------
    # 10. Repository und Queue vor Upload lesen
    # ------------------------------------------------------------

    $RepositoryBefore = $null
    $QueueBefore = $null
    $RepositoryBeforeETag = $null

    if ($BlockingReasons.Count -eq 0) {

        try {
            $RepositoryParameters = $GetRequestBase.Clone()
            $RepositoryParameters['Path'] = $RepositoryUri

            $RepositoryBefore = Invoke-iLORedfishRequest `
                @RepositoryParameters

            if (
                $RepositoryBefore.PSObject.Properties.Name -contains
                '@odata.etag'
            ) {
                $RepositoryBeforeETag = [string]$RepositoryBefore.'@odata.etag'
            }

                        $RepositoryMemberUrisBefore = @(
                $RepositoryBefore.Members |
                    ForEach-Object {
                        [string]$_.'@odata.id'
                    } |
                    Where-Object {
                        -not [string]::IsNullOrWhiteSpace(
                            [string]$_
                        )
                    }
            )

            if (
                $RepositoryBefore.PSObject.Properties.Name -contains
                'Members@odata.count'
            ) {
                $RepositoryCountBefore = $RepositoryBefore.'Members@odata.count'
                
            }
            else {
                $RepositoryCountBefore = $RepositoryMemberUrisBefore.Count
            }
        }
        catch {
            $BlockingReasons.Add(
                "Das Component Repository konnte vor dem Upload nicht gelesen werden: $($_.Exception.Message)"
            )
        }

        try {
            $QueueParameters = $GetRequestBase.Clone()
            $QueueParameters['Path'] = $UpdateQueueUri

            $QueueBefore = Invoke-iLORedfishRequest `
                @QueueParameters

            if (
                $QueueBefore.PSObject.Properties.Name -contains
                'Members@odata.count'
            ) {
                $QueueCountBefore = $QueueBefore.'Members@odata.count'
                
            }
            else {
                $QueueCountBefore = @($QueueBefore.Members).Count
            }
        }
        catch {
            $BlockingReasons.Add(
                "Die Update Task Queue konnte vor dem Upload nicht gelesen werden: $($_.Exception.Message)"
            )
        }
    }

    # ------------------------------------------------------------
    # 11. Ergebnisfunktion vorbereiten
    # ------------------------------------------------------------

    function New-UploadResult {

        param (
            [Parameter(Mandatory)]
            [string]$ResultStatus
        )

        return [PSCustomObject]@{
            PSTypeName                   = 'iLO.FirmwareRepositoryUpload'
            Address                      = $Address
            RepositoryOnly               = [bool]$RepositoryOnly

            UploadAttempted              = $UploadAttempted
            UploadAccepted               = $UploadAccepted
            UploadVerified               = $UploadVerified
            ComponentVerified            = $ComponentVerified

            FirmwarePath                 = $FirmwarePath
            FirmwareFile                 = $FirmwareFile
            FirmwareSizeBytes            = $FirmwareSizeBytes

            MaximumSectionSizeBytes     = $MaximumSectionSizeBytes
            ChunkedUpload               = $ChunkedUpload
            SectionCount                = $SectionCount
            SectionPlan                 = @($SectionPlan)
            SectionResults              = @($SectionResults)

            ComponentSignaturePath        = $SignaturePath
            ComponentSignatureFile        = $SignatureFile
            ComponentSignatureSizeBytes   = $SignatureSizeBytes

            PackagePath                = $PackagePath
            PackageFile                = $PackageFile

            ExpectedPackageSHA256      = $ExpectedPackageSHA256
            PlanningPackageSHA256      = $PlanningPackageSHA256
            PreCheckPackageSHA256      = $PreCheckPackageSHA256
            PackageHashesMatch         = $PackageHashesMatch

            ExpectedImageSHA256        = $ExpectedImageSHA256
            ExportedImageSHA256        = $ExportedImageSHA256
            UploadSHA256               = $UploadSHA256
            ImageHashesMatch           = $ImageHashesMatch

            HashesMatch                = $HashesMatch

            ExportStatus               = $ExportStatus
            ExportVerified             = [bool]$ExportResult.ExportVerified
            ImageSizeVerified          = [bool]$ExportResult.ImageSizeVerified
            ImageHashVerified          = [bool]$ExportResult.ImageHashVerified

            HttpPushUri                  = $HttpPushUri
            RepositoryUri                = $RepositoryUri
            UpdateQueueUri               = $UpdateQueueUri

            UploadCurrentEtag            = $UploadCurrentEtag
            RepositoryETagBefore         = $RepositoryBeforeETag

            RepositoryCountBefore        = $RepositoryCountBefore
            RepositoryCountAfter         = $RepositoryCountAfter

            QueueCountBefore             = $QueueCountBefore
            QueueCountAfter              = $QueueCountAfter

            UploadedComponentUri          = $UploadedComponentUri
            UploadedComponentUriInternal  = $UploadedComponentUriInternal
            UploadedFilename              = $UploadedFilename
            UploadedVersion               = $UploadedVersion
            UploadedSizeBytes             = $UploadedSizeBytes

            UnexpectedTaskCreated         = $UnexpectedTaskCreated
            UpdateRepositoryRequested     = $UpdateRepository
            UpdateTargetRequested         = $UpdateTarget
            UpdateStarted                 = $UpdateStarted

            SessionCreated                = $SessionCreated
            SessionRemoved                = $SessionRemoved
            SessionRemovalError           = $SessionRemovalError

            HttpStatusCode                = $StatusCode
            HttpStatusDescription         = $StatusDescription
            UploadResponseContent         = $UploadResponseContent

            Status                        = $ResultStatus
            BlockingReasonCount           = $BlockingReasons.Count
            BlockingReasons               = @($BlockingReasons)
            WarningCount                  = $Warnings.Count
            Warnings                      = @($Warnings)
            Error                         = $UploadError

            UploadStrategy           = $UploadStrategy
            UploadStrategyReason     = $UploadStrategyReason

            UploadRequiresChunking   = $UploadRequiresChunking
            UploadRequiresSignature  = $UploadRequiresSignature
        }
    }

    # ------------------------------------------------------------
    # 12. Bei Blockierung abbrechen
    # ------------------------------------------------------------

    if ($BlockingReasons.Count -gt 0) {
        return New-UploadResult -ResultStatus 'BLOCKED'
    }

    # ------------------------------------------------------------
    # 13. ShouldProcess / WhatIf
    # ------------------------------------------------------------

    $ActionDescription = (
        "Firmware '$FirmwareFile' ausschließlich in das Component " +
        'Repository hochladen. ' +
        'UpdateRepository=True; UpdateTarget=False'
    )

    if (
        -not $PSCmdlet.ShouldProcess(
            $Address,
            $ActionDescription
        )
    ) {
        return New-UploadResult -ResultStatus 'WHATIF'
    }

    # ------------------------------------------------------------
    # 14. Upload-URI normalisieren
    # ------------------------------------------------------------

    if ($Address -match '^https?://') {

        try {
            $AddressUri = [System.Uri]$Address
        }
        catch {
            $BlockingReasons.Add(
                "Die angegebene iLO-Adresse ist ungültig: '$Address'."
            )

            return New-UploadResult -ResultStatus 'BLOCKED'
        }

        if ($AddressUri.Scheme -ne 'https') {
            $BlockingReasons.Add(
                'Der Firmwareupload ist ausschließlich über HTTPS zulässig.'
            )

            return New-UploadResult -ResultStatus 'BLOCKED'
        }

        $BaseUri = "https://$($AddressUri.Authority)"
    }
    else {
        $BaseUri = "https://$($Address.TrimEnd('/'))"
    }

    if ($HttpPushUri -match '^https?://') {

        try {
            $UploadUri = [System.Uri]$HttpPushUri
        }
        catch {
            $BlockingReasons.Add(
                "Der HttpPushUri ist ungültig: '$HttpPushUri'."
            )

            return New-UploadResult -ResultStatus 'BLOCKED'
        }

        if ($UploadUri.Scheme -ne 'https') {
            $BlockingReasons.Add(
                'Der HttpPushUri verwendet kein HTTPS.'
            )

            return New-UploadResult -ResultStatus 'BLOCKED'
        }

        if (
            -not $UploadUri.Authority.Equals(
                ([System.Uri]$BaseUri).Authority,
                [System.StringComparison]::OrdinalIgnoreCase
            )
        ) {
            $BlockingReasons.Add(
                'Der HttpPushUri verweist auf einen anderen Host.'
            )

            return New-UploadResult -ResultStatus 'BLOCKED'
        }

        $AbsoluteUploadUri = $UploadUri.AbsoluteUri
    }
    else {
        $AbsoluteUploadUri = (
            $BaseUri.TrimEnd('/') +
            '/' +
            $HttpPushUri.TrimStart('/')
        )
    }

        # ------------------------------------------------------------
        # 15. Session erstellen und Upload durchführen
        # ------------------------------------------------------------

    try {

        # --------------------------------------------------------
        # Redfish-Session erstellen
        # --------------------------------------------------------

        $Session = New-iLORedfishSession `
            -Address $Address `
            -Credential $Credential `
            -TimeoutSec ([Math]::Min($TimeoutSec, 300)) `
            -SkipCertificateCheck:$SkipCertificateCheck `
            -Confirm:$false

        if (
            $null -eq $Session -or
            -not $Session.Created -or
            -not $Session.TokenPresent -or
            [string]::IsNullOrWhiteSpace(
                [string]$Session.Token
            )
        ) {
            throw 'Die Redfish-Session wurde nicht vollständig erstellt.'
        }

        $SessionCreated = $true

        # --------------------------------------------------------
        # HTTP-Client vorbereiten
        # --------------------------------------------------------

        $Handler = [System.Net.Http.HttpClientHandler]::new()

        if ($SkipCertificateCheck) {
            $Handler.ServerCertificateCustomValidationCallback = (
                [System.Net.Http.HttpClientHandler]::
                    DangerousAcceptAnyServerCertificateValidator
            )
        }

        $HttpClient = [System.Net.Http.HttpClient]::new(
            $Handler
        )

        $HttpClient.Timeout = [TimeSpan]::FromSeconds(
            $TimeoutSec
        )

        $HttpClient.DefaultRequestHeaders.Accept.Add(
            [System.Net.Http.Headers.MediaTypeWithQualityHeaderValue]::new(
                'application/json'
            )
        )

        $HttpClient.DefaultRequestHeaders.Add(
            'OData-Version',
            '4.0'
        )

        $HttpClient.DefaultRequestHeaders.Add(
            'X-Auth-Token',
            [string]$Session.Token
        )

        $HttpClient.DefaultRequestHeaders.Add(
            'Cookie',
            "sessionKey=$($Session.Token)"
        )

        $HttpClient.DefaultRequestHeaders.ExpectContinue = $false

        # --------------------------------------------------------
        # Originaldatei einmal öffnen
        # --------------------------------------------------------

        $FirmwareStream = [System.IO.File]::Open(
            $FirmwarePath,
            [System.IO.FileMode]::Open,
            [System.IO.FileAccess]::Read,
            [System.IO.FileShare]::Read
        )

        $UploadAttempted = $true

        # --------------------------------------------------------
        # Sections streng sequenziell übertragen
        # --------------------------------------------------------

        for (
            $SectionNumber = 0
            $SectionNumber -lt $SectionCount
            $SectionNumber++
        ) {

            # ----------------------------------------------------
            # Section-Daten aus dem geprüften SectionPlan übernehmen
            # ----------------------------------------------------

            if ($SectionNumber -ge $SectionPlan.Count) {
                throw (
                    "Section $SectionNumber existiert nicht im " +
                    'geprüften SectionPlan.'
                )
            }

            $CurrentSectionPlan = $SectionPlan[$SectionNumber]

            $CurrentSectionNumber = [int](
                $CurrentSectionPlan.SectionNumber
            )

            $CurrentSectionOffset = [long](
                $CurrentSectionPlan.OffsetBytes
            )

            $CurrentSectionSizeBytes = [long](
                $CurrentSectionPlan.SizeBytes
            )

            if ($CurrentSectionNumber -ne $SectionNumber) {
                throw (
                    "SectionPlan ist inkonsistent. Erwartet: " +
                    "$SectionNumber; tatsächlich: $CurrentSectionNumber."
                )
            }

            if (
                $CurrentSectionOffset -lt 0 -or
                $CurrentSectionSizeBytes -le 0 -or
                $CurrentSectionOffset -gt $FirmwareSizeBytes -or
                $CurrentSectionSizeBytes -gt (
                    $FirmwareSizeBytes - $CurrentSectionOffset
                )
            ) {
                throw (
                    "Section $SectionNumber besitzt ungültige " +
                    'Offset- oder Größenwerte.'
                )
            }

            if ($CurrentSectionSizeBytes -le 0) {
                throw (
                    "Für Section $SectionNumber wurde eine ungültige " +
                    "Größe von $CurrentSectionSizeBytes Byte berechnet."
                )
            }

            if ($ChunkedUpload) {
                $SectionUploadFileName = (
                    $FirmwareFile +
                    '.part' +
                    ($SectionNumber + 1)
                )
            }
            else {
                $SectionUploadFileName = $FirmwareFile
            }

            Write-Verbose (
                "Bereite RepositoryOnly-Section $SectionNumber " +
                "von $($SectionCount - 1) vor. " +
                "Offset=$CurrentSectionOffset Byte, " +
                "Größe=$CurrentSectionSizeBytes Byte."
            )

            # ----------------------------------------------------
            # Quelldatei auf Section-Anfang setzen
            # ----------------------------------------------------

            $FirmwareStream.Position = $CurrentSectionOffset

            $SectionMemoryStream = (
                [System.IO.MemoryStream]::new(
                    [int]$CurrentSectionSizeBytes
                )
            )

            try {

                # ------------------------------------------------
                # Exakt die Bytes dieser Section lesen
                # ------------------------------------------------

                $Buffer = [byte[]]::new(1MB)

                [long]$BytesStillRequired = (
                    $CurrentSectionSizeBytes
                )

                while ($BytesStillRequired -gt 0) {

                    $BytesRequested = [int][Math]::Min(
                        $Buffer.Length,
                        $BytesStillRequired
                    )

                   
                    $BytesRead = $FirmwareStream.Read(
                        $Buffer,
                        0,
                        $BytesRequested
                    )

                    if ($BytesRead -le 0) {
                        throw (
                            "Die Firmwaredatei endete unerwartet " +
                            "beim Lesen von Section $SectionNumber."
                        )
                    }

                    $SectionMemoryStream.Write(
                        $Buffer,
                        0,
                        $BytesRead
                    )

                    $BytesStillRequired -= $BytesRead
                }

                 if (
                    $SectionMemoryStream.Length -ne
                    $CurrentSectionSizeBytes
                ) {
                    throw (
                        "Die eingelesene Firmwaregröße stimmt nicht mit dem " +
                        "SectionPlan überein. Erwartet: " +
                        "$CurrentSectionSizeBytes Byte; gelesen: " +
                        "$($SectionMemoryStream.Length) Byte."
                    )
                }

                Write-Verbose (
                    "Firmware-Section vollständig eingelesen: " +
                    "$($SectionMemoryStream.Length) Byte."
                )
                
                $SectionMemoryStream.Position = 0

                # ------------------------------------------------
                # HPE-Uploadparameter entsprechend Uploadstrategie
                # ------------------------------------------------

                $UploadParameterObject = [ordered]@{
                    UpdateRepository = $true
                    UpdateTarget     = $false
                    ETag             = $UploadCurrentEtag
                    Section          = $SectionNumber
                    UpdateRecoverySet = $false
                    TPMOverride       = $false
                }

                # Nur fragmentierte Komponenten benötigen
                # den Namen der zusammengesetzten Datei.
                if ($ChunkedUpload) {
                    $UploadParameterObject['ComponentFilename'] = (
                        $FirmwareFile
                    )
                }

                $UploadParameterJson = (
                    $UploadParameterObject |
                        ConvertTo-Json `
                            -Depth 3 `
                            -Compress
                )

                # ------------------------------------------------
                # Multipart-Container erzeugen
                # ------------------------------------------------

                $MultipartBoundary = (
                    '------------------------' +
                    [guid]::NewGuid().ToString('N')
                )

                $MultipartContent = (
                    [System.Net.Http.MultipartFormDataContent]::new(
                        $MultipartBoundary
                    )
                )

                $BoundaryParameter = (
                    $MultipartContent.Headers.ContentType.Parameters |
                        Where-Object {
                            $_.Name -eq 'boundary'
                        } |
                        Select-Object -First 1
                )

                if ($null -eq $BoundaryParameter) {
                    throw 'Der Multipart-Boundary-Parameter konnte nicht ermittelt werden.'
                }

                # Quotes explizit entfernen.
                $BoundaryParameter.Value = $MultipartBoundary

                $SessionKeyContent = (
                    [System.Net.Http.StringContent]::new(
                        [string]$Session.Token,
                        [System.Text.Encoding]::UTF8
                    )
                )

                $MultipartContent.Add(
                    $SessionKeyContent,
                    'sessionKey'
                )
                $SessionKeyContent.Headers.ContentDisposition.Name = '"sessionKey"'

                $ParametersContent = (
                    [System.Net.Http.StringContent]::new(
                        $UploadParameterJson,
                        [System.Text.Encoding]::UTF8
                    )
                )

                # Wie beim HPE curl --form Beispiel als normales
                # Multipart-Formfeld übertragen.
                $ParametersContent.Headers.ContentType = $null

                $MultipartContent.Add(
                    $ParametersContent,
                    'parameters'
                )
                $ParametersContent.Headers.ContentDisposition.Name = '"parameters"'

                $ParametersContentDisposition = (
                    $ParametersContent.Headers.ContentDisposition.ToString()
                )

                if ($null -ne $ParametersContent.Headers.ContentType) {
                    $ParametersContentType = (
                        $ParametersContent.Headers.ContentType.ToString()
                    )
                }
                else {
                    $ParametersContentType = $null
                }

                Write-Verbose (
                    "Parameters Content-Disposition: " +
                    "$ParametersContentDisposition"
                )

                Write-Verbose (
                    "Parameters Content-Type: " +
                    "$ParametersContentType"
                )

                # ------------------------------------------------
                # Section als Firmwareteil hinzufügen
                # ------------------------------------------------

                $FirmwareContent = (
                    [System.Net.Http.StreamContent]::new(
                        $SectionMemoryStream
                    )
                )

                $FirmwareContent.Headers.ContentType = (
                    [System.Net.Http.Headers.MediaTypeHeaderValue]::new(
                        'application/octet-stream'
                    )
                )

                # Für alle Sections bleibt der originale Dateiname erhalten.
               $FirmwareContentDisposition = (
                    [System.Net.Http.Headers.ContentDispositionHeaderValue]::new(
                        'form-data'
                    )
                )

                $FirmwareContentDisposition.Name = '"file"'

                $FirmwareContentDisposition.FileName = (
                    '"' + $SectionUploadFileName + '"'
                )

                $FirmwareContentDisposition.FileNameStar = $null

                $FirmwareContent.Headers.ContentDisposition = (
                    $FirmwareContentDisposition
                )

                $MultipartContent.Add(
                    $FirmwareContent
                )

                # ------------------------------------------------
                # Optionale Component Signature
                # ------------------------------------------------

                if (
                    -not [string]::IsNullOrWhiteSpace(
                        $SignaturePath
                    )
                ) {

                    $SignatureStream = [System.IO.File]::Open(
                        $SignaturePath,
                        [System.IO.FileMode]::Open,
                        [System.IO.FileAccess]::Read,
                        [System.IO.FileShare]::Read
                    )

                    $SignatureContent = (
                        [System.Net.Http.StreamContent]::new(
                            $SignatureStream
                        )
                    )

                    $SignatureContent.Headers.ContentType = (
                        [System.Net.Http.Headers.MediaTypeHeaderValue]::new(
                            'application/octet-stream'
                        )
                    )

                    $SignatureContentDisposition = (
                        [System.Net.Http.Headers.ContentDispositionHeaderValue]::new(
                            'form-data'
                        )
                    )

                    $SignatureContentDisposition = (
                        [System.Net.Http.Headers.ContentDispositionHeaderValue]::new(
                            'form-data'
                        )
                    )

                    $SignatureContentDisposition.Name = '"compsig"'

                    $SignatureContentDisposition.FileName = (
                        '"' + $SignatureFile + '"'
                    )

                    $SignatureContentDisposition.FileNameStar = $null

                    $SignatureContent.Headers.ContentDisposition = (
                        $SignatureContentDisposition
                    )

                    $MultipartContent.Add(
                        $SignatureContent
                    )
                }

                # ------------------------------------------------
                # Section senden
                # ------------------------------------------------

               Write-Verbose (
                    "Übertrage RepositoryOnly-Section " +
                    "$SectionNumber von $($SectionCount - 1). " +
                    "SectionUploadFileName='$SectionUploadFileName'; " +
                    "ComponentFilename='$FirmwareFile'; " +
                    "UpdateRepository=True; UpdateTarget=False."
                )

$MultipartContentType = (
    $MultipartContent.Headers.ContentType.ToString()
)

$FirmwareContentType = (
    $FirmwareContent.Headers.ContentType.ToString()
)

$FirmwareContentDisposition = (
    $FirmwareContent.Headers.ContentDisposition.ToString()
)

Write-Verbose "Multipart Content-Type: $MultipartContentType"
Write-Verbose "Firmware Content-Type: $FirmwareContentType"
Write-Verbose "Firmware Content-Disposition: $FirmwareContentDisposition"
Write-Verbose "Parameters JSON: $UploadParameterJson"

                $HttpResponse = $HttpClient.PostAsync(
                    $AbsoluteUploadUri,
                    $MultipartContent
                ).GetAwaiter().GetResult()

                                $StatusCode = [int]$HttpResponse.StatusCode

                $StatusDescription = (
                    [string]$HttpResponse.ReasonPhrase
                )

                $UploadResponseContent = $null

                if ($null -ne $HttpResponse.Content) {

                    try {
                        $UploadResponseContent = (
                            $HttpResponse.Content.ReadAsStringAsync()
                        ).GetAwaiter().GetResult()
                    }
                    catch {
                        $Warnings.Add(
                            "Der HTTP-Antwortinhalt für Section " +
                            "$SectionNumber konnte nicht gelesen werden: " +
                            $_.Exception.Message
                        )
                    }
                }

                $SectionAccepted = (
                    $HttpResponse.IsSuccessStatusCode
                )

                # ------------------------------------------------
                # Section-Ergebnis sichern
                # ------------------------------------------------

               $SectionResults.Add(
                    [PSCustomObject]@{
                        SectionNumber              = $SectionNumber
                        OffsetBytes                = $CurrentSectionOffset
                        SizeBytes                  = $CurrentSectionSizeBytes
                        ComponentFilename          = $FirmwareFile
                        UpdateRepository           = $true
                        UpdateTarget               = $false
                        UploadCurrentEtag          = $UploadCurrentEtag
                        ParametersJson             = $UploadParameterJson
                        MultipartContentType       = $MultipartContentType
                        MultipartBoundary          = $MultipartBoundary
                        FirmwareContentType        = $FirmwareContentType
                        FirmwareContentDisposition = $FirmwareContentDisposition
                        HttpStatusCode             = $StatusCode
                        HttpStatusDescription      = $StatusDescription
                        Accepted                   = $SectionAccepted
                        ResponseContent            = $UploadResponseContent
                        ParametersContentDisposition = $ParametersContentDisposition
                        ParametersContentType        = $ParametersContentType
                        SectionUploadFileName       = $SectionUploadFileName
                    }
                )

                if (-not $SectionAccepted) {
                    throw (
                        "RepositoryOnly-Section $SectionNumber wurde " +
                        "vom iLO abgelehnt. HTTP $StatusCode " +
                        "$StatusDescription."
                    )
                }

                Write-Verbose (
                    "RepositoryOnly-Section $SectionNumber wurde " +
                    "vom iLO akzeptiert."
                )
            }
            finally {

                # ------------------------------------------------
                # Section-spezifische Ressourcen freigeben
                # ------------------------------------------------

                if ($null -ne $SignatureContent) {
                    $SignatureContent.Dispose()
                    $SignatureContent = $null
                }

                if ($null -ne $SignatureStream) {
                    $SignatureStream.Dispose()
                    $SignatureStream = $null
                }

                if ($null -ne $FirmwareContent) {
                    $FirmwareContent.Dispose()
                    $FirmwareContent = $null
                }

                if ($null -ne $ParametersContent) {
                    $ParametersContent.Dispose()
                    $ParametersContent = $null
                }

                if ($null -ne $SessionKeyContent) {
                    $SessionKeyContent.Dispose()
                    $SessionKeyContent = $null
                }

                if ($null -ne $MultipartContent) {
                    $MultipartContent.Dispose()
                    $MultipartContent = $null
                }

                if ($null -ne $HttpResponse) {
                    $HttpResponse.Dispose()
                    $HttpResponse = $null
                }

                if ($null -ne $SectionMemoryStream) {
                    $SectionMemoryStream.Dispose()
                }
            }

            # ----------------------------------------------------
            # Zwischen Sections auf UpdateService warten
            # ----------------------------------------------------

            if ($SectionNumber -lt ($SectionCount - 1)) {

                Write-Verbose (
                    "Section $SectionNumber wurde übertragen. " +
                    "Warte auf einen bereiten UpdateService vor Section " +
                    "$($SectionNumber + 1)."
                )

                $UpdateServiceReadyResult = Wait-iLOUpdateServiceReady `
                    -Address $Address `
                    -Credential $Credential `
                    -UpdateServiceUri $Capabilities.UpdateServiceUri `
                    -TimeoutSec $RepositoryVerificationTimeoutSec `
                    -PollIntervalSec $PollIntervalSec `
                    -RequestTimeoutSec ([Math]::Min($TimeoutSec, 300)) `
                    -SkipCertificateCheck:$SkipCertificateCheck `
                    -Verbose:$VerbosePreference

                if (-not $UpdateServiceReadyResult.Ready) {

                    $ReadyError = $UpdateServiceReadyResult.Error

                    if ([string]::IsNullOrWhiteSpace($ReadyError)) {
                        $ReadyError = (
                            "UpdateService erreichte nach Section " +
                            "$SectionNumber keinen bereiten Zustand."
                        )
                    }

                    throw (
                        "Section $SectionNumber wurde vom iLO akzeptiert, " +
                        "aber der UpdateService ist nicht bereit für die " +
                        "nächste Section. $ReadyError"
                    )
                }

                Write-Verbose (
                    "UpdateService ist nach Section $SectionNumber bereit. " +
                    "FinalState='$($UpdateServiceReadyResult.FinalState)', " +
                    "PollCount=$($UpdateServiceReadyResult.PollCount), " +
                    "Duration=$($UpdateServiceReadyResult.DurationSeconds)s."
                )
            }
        }

        # --------------------------------------------------------
        # Gesamten Section-Upload bewerten
        # --------------------------------------------------------

        $RejectedSections = @(
            $SectionResults |
                Where-Object {
                    -not $_.Accepted
                }
        )

        $UploadAccepted = (
            $SectionResults.Count -eq $SectionCount -and
            $RejectedSections.Count -eq 0
        )

        if (-not $UploadAccepted) {
            throw (
                "Nicht alle geplanten RepositoryOnly-Sections wurden " +
                'erfolgreich vom iLO akzeptiert.'
            )
        }
    }
    catch {
        $UploadError = $_.Exception.Message
    }
    finally {

        # --------------------------------------------------------
        # Verbleibende Uploadressourcen freigeben
        # --------------------------------------------------------

        if ($null -ne $SignatureContent) {
            $SignatureContent.Dispose()
            $SignatureContent = $null
        }

        if ($null -ne $SignatureStream) {
            $SignatureStream.Dispose()
            $SignatureStream = $null
        }

        if ($null -ne $FirmwareContent) {
            $FirmwareContent.Dispose()
            $FirmwareContent = $null
        }

        if ($null -ne $FirmwareStream) {
            $FirmwareStream.Dispose()
            $FirmwareStream = $null
        }

        if ($null -ne $ParametersContent) {
            $ParametersContent.Dispose()
            $ParametersContent = $null
        }

        if ($null -ne $SessionKeyContent) {
            $SessionKeyContent.Dispose()
            $SessionKeyContent = $null
        }

        if ($null -ne $MultipartContent) {
            $MultipartContent.Dispose()
            $MultipartContent = $null
        }

        if ($null -ne $HttpResponse) {
            $HttpResponse.Dispose()
            $HttpResponse = $null
        }

        if ($null -ne $HttpClient) {
            $HttpClient.Dispose()
            $HttpClient = $null
        }

        if ($null -ne $Handler) {
            $Handler.Dispose()
            $Handler = $null
        }

        # --------------------------------------------------------
        # Session unabhängig vom Uploadresultat entfernen
        # --------------------------------------------------------

        if (
            $null -ne $Session -and
            $Session.Created
        ) {
            try {
                $RemovalResult = Remove-iLORedfishSession `
                    -Session $Session `
                    -TimeoutSec ([Math]::Min($TimeoutSec, 300)) `
                    -SkipCertificateCheck:$SkipCertificateCheck `
                    -Confirm:$false

                $SessionRemoved = [bool]$RemovalResult.Removed

                if (-not $SessionRemoved) {

                    $SessionRemovalError = $RemovalResult.Error
                    

                    $Warnings.Add(
                        "Die Redfish-Session konnte nach dem Upload " +
                        "nicht bestätigt entfernt werden: " +
                        $SessionRemovalError
                    )
                }
            }
            catch {
                $SessionRemovalError = $_.Exception.Message

                $Warnings.Add(
                    "Beim Entfernen der Redfish-Session ist ein " +
                    "Fehler aufgetreten: $SessionRemovalError"
                )
            }
        }

        # Lokale Tokenreferenz entfernen.
        $Session = $null
    }

    # ------------------------------------------------------------
    # 16. Bei Uploadfehler abbrechen
    # ------------------------------------------------------------

    if (-not $UploadAccepted) {
        return New-UploadResult -ResultStatus 'UPLOAD_FAILED'
    }

    # ------------------------------------------------------------
    # 17. Repository-Verifikation nach Upload
    # ------------------------------------------------------------

    $VerificationDeadline = (
        Get-Date
    ).AddSeconds($RepositoryVerificationTimeoutSec)

    $MatchingComponent = $null

    do {
        try {
            $RepositoryParameters = $GetRequestBase.Clone()
            $RepositoryParameters['Path'] = $RepositoryUri

            $RepositoryAfter = Invoke-iLORedfishRequest `
                @RepositoryParameters

                        $RepositoryMemberUrisAfter = @(
                $RepositoryAfter.Members |
                    ForEach-Object {
                        [string]$_.'@odata.id'
                    } |
                    Where-Object {
                        -not [string]::IsNullOrWhiteSpace(
                            [string]$_
                        )
                    }
            )

            if (
                $RepositoryAfter.PSObject.Properties.Name -contains
                'Members@odata.count'
            ) {
                $RepositoryCountAfter = $RepositoryAfter.'Members@odata.count'
                
            }
            else {
                $RepositoryCountAfter = $RepositoryMemberUrisAfter.Count
            }

            $NewRepositoryMemberUris = @(
                $RepositoryMemberUrisAfter |
                    Where-Object {
                        $_ -notin $RepositoryMemberUrisBefore
                    }
            )

            $CandidateMemberUris = @(
                $NewRepositoryMemberUris
                $RepositoryMemberUrisAfter
            ) |
                Select-Object -Unique

            foreach ($MemberUri in $CandidateMemberUris) {

                try {
                    $MemberParameters = $GetRequestBase.Clone()
                    $MemberParameters['Path'] = $MemberUri

                    $Component = Invoke-iLORedfishRequest `
                        @MemberParameters

                    $ComponentFilename = $null

                    if (
                        $Component.PSObject.Properties.Name -contains
                        'Filename'
                    ) {
                        $ComponentFilename = [string]$Component.Filename
                    }

                    if (
                        -not [string]::IsNullOrWhiteSpace(
                            $ComponentFilename
                        ) -and
                        $ComponentFilename.Equals(
                            $FirmwareFile,
                            [System.StringComparison]::OrdinalIgnoreCase
                        )
                    ) {
                        $MatchingComponent = $Component
                        $UploadedComponentUri = $MemberUri
                        break
                    }
                }
                catch {
                    $Warnings.Add(
                        "Repository-Komponente '$MemberUri' konnte während der Verifikation nicht gelesen werden: $($_.Exception.Message)"
                    )
                }
            }
        }
        catch {
            $Warnings.Add(
                "Das Repository konnte während der Uploadverifikation nicht gelesen werden: $($_.Exception.Message)"
            )
        }

        if ($null -ne $MatchingComponent) {
            break
        }

        if ((Get-Date) -lt $VerificationDeadline) {
            Start-Sleep -Seconds $PollIntervalSec
        }
    }
    while ((Get-Date) -lt $VerificationDeadline)

    # ------------------------------------------------------------
    # 18. Komponentenmetadaten verifizieren
    # ------------------------------------------------------------

    if ($null -eq $MatchingComponent) {

        $UploadError = (
            "Die Firmwarekomponente '$FirmwareFile' wurde nach dem Upload " +
            'nicht im Component Repository gefunden.'
        )

        return New-UploadResult `
            -ResultStatus 'COMPONENT_NOT_FOUND'
    }

    $UploadedFilename = [string]$MatchingComponent.Filename

    if (
        $MatchingComponent.PSObject.Properties.Name -contains
        'Version'
    ) {
        $UploadedVersion = [string]$MatchingComponent.Version
    }

    if (
        $MatchingComponent.PSObject.Properties.Name -contains
        'SizeBytes'
    ) {
        $UploadedSizeBytes = [long]$MatchingComponent.SizeBytes
    }

    if (
        $MatchingComponent.PSObject.Properties.Name -contains
        'ComponentUri'
    ) {
        $UploadedComponentUriInternal = $MatchingComponent.ComponentUri
        
    }

    $FilenameMatches = (
        -not [string]::IsNullOrWhiteSpace($UploadedFilename) -and
        $UploadedFilename.Equals(
            $FirmwareFile,
            [System.StringComparison]::OrdinalIgnoreCase
        )
    )

    $SizeMatches = (
        $null -ne $UploadedSizeBytes -and
        $UploadedSizeBytes -eq $FirmwareSizeBytes
    )

    if (-not $FilenameMatches) {
        $BlockingReasons.Add(
            'Der Dateiname der Repository-Komponente stimmt nicht mit der lokalen Firmwaredatei überein.'
        )
    }

    if (-not $SizeMatches) {
        $BlockingReasons.Add(
            "Die Größe der Repository-Komponente stimmt nicht überein. Lokal: $FirmwareSizeBytes Byte; Repository: $UploadedSizeBytes Byte."
        )
    }

    $ComponentVerified = (
        $FilenameMatches -and
        $SizeMatches
    )

    # ------------------------------------------------------------
    # 19. Update Task Queue nach Upload prüfen
    # ------------------------------------------------------------

    try {
        $QueueParameters = $GetRequestBase.Clone()
        $QueueParameters['Path'] = $UpdateQueueUri

        $QueueAfter = Invoke-iLORedfishRequest `
            @QueueParameters

        if (
            $QueueAfter.PSObject.Properties.Name -contains
            'Members@odata.count'
        ) {
            $QueueCountAfter = $QueueAfter.'Members@odata.count'
            
        }
        else {
            $QueueCountAfter = @($QueueAfter.Members).Count
        }

        if ($QueueCountAfter -gt $QueueCountBefore) {

            $UnexpectedTaskCreated = $true

            $BlockingReasons.Add(
                "Der RepositoryOnly-Upload hat unerwartet die Update Task Queue verändert. Vorher: $QueueCountBefore; nachher: $QueueCountAfter."
            )
        }
    }
    catch {
        $BlockingReasons.Add(
            "Die Update Task Queue konnte nach dem Upload nicht verifiziert werden: $($_.Exception.Message)"
        )
    }

    # ------------------------------------------------------------
    # 20. Finalen Status bestimmen
    # ------------------------------------------------------------

    $UpdateStarted = $UnexpectedTaskCreated

    $UploadVerified = (
        $UploadAccepted -and
        $ComponentVerified -and
        -not $UnexpectedTaskCreated -and
        $BlockingReasons.Count -eq 0
    )

    if ($UnexpectedTaskCreated) {
        $FinalStatus = 'UNEXPECTED_UPDATE_TASK_CREATED'
    }
    elseif (-not $ComponentVerified) {
        $FinalStatus = 'COMPONENT_METADATA_MISMATCH'
    }
    elseif ($BlockingReasons.Count -gt 0) {
        $FinalStatus = 'REPOSITORY_VERIFICATION_FAILED'
    }
    elseif ($UploadVerified) {
        $FinalStatus = 'REPOSITORY_UPLOAD_VERIFIED'
    }
    else {
        $FinalStatus = 'UPLOAD_RESPONSE_INVALID'
    }

    return New-UploadResult -ResultStatus $FinalStatus
}