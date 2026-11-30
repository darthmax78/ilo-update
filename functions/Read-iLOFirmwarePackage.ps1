#Requires -Version 7.0

function Read-iLOFirmwarePackage {

    <#
    .SYNOPSIS
        Analysiert ein HPE iLO FWPKG vollständig lokal und read-only.

    .DESCRIPTION
        Öffnet ein HPE Firmware Package (.fwpkg), liest payload.json
        und ermittelt die darin enthaltenen Firmware-Images.

        Die Funktion:

        - verändert die FWPKG-Datei nicht
        - extrahiert keine Dateien dauerhaft
        - führt keine Netzwerkoperationen aus
        - führt keine Redfish-Operationen aus
        - führt keinen Firmwareupload aus

        Optional kann der SHA-256 des FWPKG gegen einen offiziellen
        ExpectedSHA256 geprüft werden.

        Der SHA-256 des eigentlichen Firmware-Images wird direkt aus
        dem ZIP-Entry berechnet, ohne das Image auf die Platte zu schreiben.

        Für das ausgewählte Firmware-Image werden unter anderem geprüft:

        - DeviceName
        - Version
        - Target
        - FileName
        - Type
        - DirectFlashOk
        - UefiFlashable
        - PLDMImage
        - ResetRequired
        - ServerPowerOff
        - SysPowerON

    .PARAMETER Path
        Pfad zur HPE FWPKG-Datei.

    .PARAMETER ExpectedSHA256
        Optionaler offizieller SHA-256 des vollständigen FWPKG.

    .PARAMETER ExpectedManagerModel
        Optional erwartete iLO-Generation.

        Beispiele:

        iLO 4
        iLO 5
        iLO 6

        Wenn angegeben, muss mindestens ein Device-Eintrag im Paket
        zu dieser Generation passen.

    .PARAMETER ExpectedVersion
        Optional erwartete Firmwareversion.

        Beispiel:

        3.23

    .EXAMPLE
        $PackageInfo = Read-iLOFirmwarePackage `
            -Path ".\firmware\ilo5_323.fwpkg" `
            -ExpectedSHA256 "3CDD69C6BF649503F446C11D8DC52DC7CB15EAC916217B83B194B32F886C6403" `
            -ExpectedManagerModel "iLO 5" `
            -ExpectedVersion "3.23" `
            -Verbose

    .OUTPUTS
        PSCustomObject
    #>

    [CmdletBinding()]
    param (
        [Parameter(Mandatory)]
        [ValidateNotNullOrEmpty()]
        [string]$Path,

        [Parameter()]
        [string]$ExpectedSHA256,

        [Parameter()]
        [ValidateSet(
            'iLO 4',
            'iLO 5',
            'iLO 6'
        )]
        [string]$ExpectedManagerModel,

        [Parameter()]
        [string]$ExpectedVersion
    )

    Set-StrictMode -Version Latest

    # ------------------------------------------------------------
    # 1. Standardwerte vorbereiten
    # ------------------------------------------------------------

    $ValidationErrors = [System.Collections.Generic.List[string]]::new()
    $Warnings = [System.Collections.Generic.List[string]]::new()

    $ResolvedPath = $null
    $PackageFile = $null
    $PackageSizeBytes = $null

    $CalculatedPackageSHA256 = $null
    $ExpectedPackageSHA256Valid = $false
    $PackageHashVerified = $false

    $PackageFormat = $null
    $PackageType = $null
    $PackageUpdatableBy = @()
    $DeviceClass = $null

    $Payload = $null

    $MatchingDevices = @()
    $TargetIds = @()

    $SelectedFirmwareImage = $null
    $FirmwareImageFile = $null
    $FirmwareImageSizeBytes = $null
    $FirmwareImageSHA256 = $null

    $Archive = $null
    $ImageStream = $null
    $HashAlgorithm = $null

    $Valid = $false

    # ------------------------------------------------------------
    # 2. Paketpfad prüfen
    # ------------------------------------------------------------

    if ([string]::IsNullOrWhiteSpace($Path)) {
        throw 'Der Pfad zur Firmwaredatei darf nicht leer sein.'
    }

    if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) {
        throw "Das Firmwarepaket wurde nicht gefunden: $Path"
    }

    $ResolvedPath = (
        Resolve-Path -LiteralPath $Path
    ).Path

    $PackageFile = [System.IO.Path]::GetFileName(
        $ResolvedPath
    )

    if (
        -not $PackageFile.EndsWith(
            '.fwpkg',
            [System.StringComparison]::OrdinalIgnoreCase
        )
    ) {
        $ValidationErrors.Add(
            "Die Datei '$PackageFile' besitzt nicht die erwartete Endung '.fwpkg'."
        )
    }

    $PackageFileInfo = Get-Item `
        -LiteralPath $ResolvedPath `
        -ErrorAction Stop

    $PackageSizeBytes = [long]$PackageFileInfo.Length

    if ($PackageSizeBytes -le 0) {
        $ValidationErrors.Add(
            "Das Firmwarepaket '$PackageFile' ist leer."
        )
    }

    # ------------------------------------------------------------
    # 3. SHA-256 des vollständigen FWPKG berechnen
    # ------------------------------------------------------------

    try {
        $CalculatedPackageSHA256 = (
            Get-FileHash `
                -LiteralPath $ResolvedPath `
                -Algorithm SHA256 `
                -ErrorAction Stop
        ).Hash.Trim().ToUpperInvariant()
    }
    catch {
        throw (
            "Der SHA-256 des Firmwarepakets konnte nicht bestimmt werden: " +
            $_.Exception.Message
        )
    }

    if (
        $CalculatedPackageSHA256 -notmatch
        '^[A-F0-9]{64}$'
    ) {
        $ValidationErrors.Add(
            'Der berechnete SHA-256 des FWPKG ist ungültig.'
        )
    }

    # ------------------------------------------------------------
    # 4. Optional offiziellen Paket-Hash prüfen
    # ------------------------------------------------------------

    if (
        -not [string]::IsNullOrWhiteSpace(
            $ExpectedSHA256
        )
    ) {

        $ExpectedSHA256 = (
            $ExpectedSHA256.Trim().ToUpperInvariant()
        )

        $ExpectedPackageSHA256Valid = (
            $ExpectedSHA256 -match '^[A-F0-9]{64}$'
        )

        if (-not $ExpectedPackageSHA256Valid) {
            $ValidationErrors.Add(
                'Der angegebene ExpectedSHA256 ist ungültig.'
            )
        }
        elseif (
            $CalculatedPackageSHA256.Equals(
                $ExpectedSHA256,
                [System.StringComparison]::OrdinalIgnoreCase
            )
        ) {
            $PackageHashVerified = $true
        }
        else {
            $ValidationErrors.Add(
                'Der SHA-256 des FWPKG entspricht nicht dem angegebenen ExpectedSHA256.'
            )
        }
    }
    else {
        $Warnings.Add(
            'Für das FWPKG wurde kein offizieller ExpectedSHA256 zur Verifikation angegeben.'
        )
    }

    # ------------------------------------------------------------
    # 5. ZIP-Unterstützung laden
    # ------------------------------------------------------------

    try {
        Add-Type `
            -AssemblyName System.IO.Compression.FileSystem `
            -ErrorAction Stop
    }
    catch {
        throw (
            'System.IO.Compression.FileSystem konnte nicht geladen werden: ' +
            $_.Exception.Message
        )
    }

    # ------------------------------------------------------------
    # 6. FWPKG öffnen
    # ------------------------------------------------------------

    try {
        $Archive = [System.IO.Compression.ZipFile]::OpenRead(
            $ResolvedPath
        )
    }
    catch {
        throw (
            "Das FWPKG '$PackageFile' konnte nicht als Archiv geöffnet werden: " +
            $_.Exception.Message
        )
    }

    try {

        # --------------------------------------------------------
        # 7. payload.json suchen
        # --------------------------------------------------------

        $PayloadEntries = @(
            $Archive.Entries |
                Where-Object {
                    $_.FullName.Equals(
                        'payload.json',
                        [System.StringComparison]::OrdinalIgnoreCase
                    )
                }
        )

        if ($PayloadEntries.Count -eq 0) {
            throw "payload.json wurde im FWPKG '$PackageFile' nicht gefunden."
        }

        if ($PayloadEntries.Count -gt 1) {
            throw "payload.json ist im FWPKG '$PackageFile' mehrfach vorhanden."
        }

        $PayloadEntry = $PayloadEntries[0]

        # --------------------------------------------------------
        # 8. payload.json lesen
        # --------------------------------------------------------

        $PayloadReader = $null

        try {
            $PayloadReader = [System.IO.StreamReader]::new(
                $PayloadEntry.Open()
            )

            $PayloadJson = $PayloadReader.ReadToEnd()
        }
        finally {
            if ($null -ne $PayloadReader) {
                $PayloadReader.Dispose()
            }
        }

        if ([string]::IsNullOrWhiteSpace($PayloadJson)) {
            throw "payload.json im FWPKG '$PackageFile' ist leer."
        }

        try {
            $Payload = $PayloadJson |
                ConvertFrom-Json `
                    -ErrorAction Stop
        }
        catch {
            throw (
                'payload.json konnte nicht als JSON interpretiert werden: ' +
                $_.Exception.Message
            )
        }

        # --------------------------------------------------------
        # 9. Grundlegende Payload-Eigenschaften prüfen
        # --------------------------------------------------------

        if (
            $Payload.PSObject.Properties.Name -contains
            'PackageFormat'
        ) {
            $PackageFormat = [string]$Payload.PackageFormat
        }

        if (
            $Payload.PSObject.Properties.Name -contains
            'Type'
        ) {
            $PackageType = [string]$Payload.Type
        }

        if (
            $Payload.PSObject.Properties.Name -contains
            'DeviceClass'
        ) {
            $DeviceClass = [string]$Payload.DeviceClass
        }

        if (
            $Payload.PSObject.Properties.Name -contains
            'UpdatableBy'
        ) {
            $PackageUpdatableBy = @(
                $Payload.UpdatableBy
            )
        }

        if ([string]::IsNullOrWhiteSpace($PackageFormat)) {
            $ValidationErrors.Add(
                'payload.json enthält kein PackageFormat.'
            )
        }

        if ([string]::IsNullOrWhiteSpace($PackageType)) {
            $ValidationErrors.Add(
                'payload.json enthält keinen Pakettyp.'
            )
        }

        # --------------------------------------------------------
        # 10. Devices prüfen
        # --------------------------------------------------------

        if (
            $Payload.PSObject.Properties.Name -notcontains
            'Devices'
        ) {
            throw 'payload.json enthält keine Devices-Eigenschaft.'
        }

        if ($null -eq $Payload.Devices) {
            throw 'payload.json enthält keine gültige Devices-Struktur.'
        }

        if (
            $Payload.Devices.PSObject.Properties.Name -notcontains
            'Device'
        ) {
            throw 'payload.json enthält keine Device-Einträge.'
        }

        $Devices = @(
            $Payload.Devices.Device
        )

        if ($Devices.Count -eq 0) {
            throw 'payload.json enthält keine Firmware-Zielgeräte.'
        }

        # --------------------------------------------------------
        # 11. Optional nach erwarteter iLO-Generation filtern
        # --------------------------------------------------------

        if (
            -not [string]::IsNullOrWhiteSpace(
                $ExpectedManagerModel
            )
        ) {

            $MatchingDevices = @(
                $Devices |
                    Where-Object {
                        -not [string]::IsNullOrWhiteSpace(
                            [string]$_.DeviceName
                        ) -and
                        ([string]$_.DeviceName).Equals(
                            $ExpectedManagerModel,
                            [System.StringComparison]::OrdinalIgnoreCase
                        )
                    }
            )

            if ($MatchingDevices.Count -eq 0) {
                $ValidationErrors.Add(
                    "Das FWPKG enthält kein Device für '$ExpectedManagerModel'."
                )
            }
        }
        else {
            $MatchingDevices = $Devices
        }

        # --------------------------------------------------------
        # 12. Erwartete Version prüfen
        # --------------------------------------------------------

        if (
            -not [string]::IsNullOrWhiteSpace(
                $ExpectedVersion
            ) -and
            $MatchingDevices.Count -gt 0
        ) {

            $MatchingVersionDevices = @(
                $MatchingDevices |
                    Where-Object {
                        -not [string]::IsNullOrWhiteSpace(
                            [string]$_.Version
                        ) -and
                        ([string]$_.Version).Equals(
                            $ExpectedVersion,
                            [System.StringComparison]::OrdinalIgnoreCase
                        )
                    }
            )

            if ($MatchingVersionDevices.Count -eq 0) {
                $ValidationErrors.Add(
                    "Das FWPKG enthält für '$ExpectedManagerModel' nicht die erwartete Version '$ExpectedVersion'."
                )
            }
            else {
                $MatchingDevices = $MatchingVersionDevices
            }
        }

        # --------------------------------------------------------
        # 13. Target-IDs sammeln
        # --------------------------------------------------------

        $TargetIds = @(
            $MatchingDevices |
                ForEach-Object {
                    [string]$_.Target
                } |
                Where-Object {
                    -not [string]::IsNullOrWhiteSpace($_)
                } |
                Select-Object -Unique
        )

        # ----------------------------------
        # 14. FirmwareImages sammeln
        # --------------------------------------------------------

        $FirmwareImageCandidates = @()

        foreach ($Device in $MatchingDevices) {

            if (
                $Device.PSObject.Properties.Name -notcontains
                'FirmwareImages'
            ) {
                continue
            }

            foreach ($Image in @($Device.FirmwareImages)) {

                if ($null -eq $Image) {
                    continue
                }

                $FirmwareImageCandidates += $Image
            }
        }

        if ($FirmwareImageCandidates.Count -eq 0) {

            $ValidationErrors.Add(
                'Für die ausgewählten Devices wurden keine FirmwareImages gefunden.'
            )
        }

        # --------------------------------------------------------
        # 15. Eindeutige Firmwaredateinamen bestimmen
        # --------------------------------------------------------

       $FirmwareImageFileNames = @(
            $FirmwareImageCandidates |
                ForEach-Object {
                    [string]$_.FileName
                } |
                Where-Object {
                    -not [string]::IsNullOrWhiteSpace(
                        [string]$_
                    )
                } |
                Select-Object -Unique
        )

        if ($FirmwareImageFileNames.Count -eq 0) {

            $ValidationErrors.Add(
                'Die FirmwareImages enthalten keinen Dateinamen.'
            )
        }
        elseif ($FirmwareImageFileNames.Count -gt 1) {

            $ValidationErrors.Add(
                "Das FWPKG enthält mehrere unterschiedliche FirmwareImages: $($FirmwareImageFileNames -join ', ')."
            )
        }
        else {

            $FirmwareImageFile = $FirmwareImageFileNames[0]

            $SelectedFirmwareImage = (
                $FirmwareImageCandidates |
                    Where-Object {
                        ([string]$_.FileName).Equals(
                            $FirmwareImageFile,
                            [System.StringComparison]::OrdinalIgnoreCase
                        )
                    } |
                    Select-Object -First 1
            )
        }

        # --------------------------------------------------------
        # 16. Firmwareimage im Archiv suchen
        # --------------------------------------------------------

        $FirmwareImageEntry = $null

        if (
            -not [string]::IsNullOrWhiteSpace(
                $FirmwareImageFile
            )
        ) {

            $ImageEntries = @(
                $Archive.Entries |
                    Where-Object {
                        $_.FullName.Equals(
                            $FirmwareImageFile,
                            [System.StringComparison]::OrdinalIgnoreCase
                        )
                    }
            )

            if ($ImageEntries.Count -eq 0) {

                $ValidationErrors.Add(
                    "Das in payload.json angegebene FirmwareImage '$FirmwareImageFile' wurde im FWPKG nicht gefunden."
                )
            }
            elseif ($ImageEntries.Count -gt 1) {

                $ValidationErrors.Add(
                    "Das FirmwareImage '$FirmwareImageFile' ist im FWPKG mehrfach vorhanden."
                )
            }
            else {
                $FirmwareImageEntry = $ImageEntries[0]
                $FirmwareImageSizeBytes = [long]$FirmwareImageEntry.Length
            }
        }

        # --------------------------------------------------------
        # 17. SHA-256 des enthaltenen Firmwareimages berechnen
        # --------------------------------------------------------

        if ($null -ne $FirmwareImageEntry) {

            try {
                $ImageStream = $FirmwareImageEntry.Open()

                $HashAlgorithm = (
                    [System.Security.Cryptography.SHA256]::Create()
                )

                $ImageHashBytes = $HashAlgorithm.ComputeHash(
                    $ImageStream
                )

                $FirmwareImageSHA256 = (
                    [System.BitConverter]::ToString(
                        $ImageHashBytes
                    ).Replace('-', '')
                ).ToUpperInvariant()
            }
            catch {
                $ValidationErrors.Add(
                    "Der SHA-256 des FirmwareImages '$FirmwareImageFile' konnte nicht berechnet werden: $($_.Exception.Message)"
                )
            }
            finally {

                if ($null -ne $HashAlgorithm) {
                    $HashAlgorithm.Dispose()
                    $HashAlgorithm = $null
                }

                if ($null -ne $ImageStream) {
                    $ImageStream.Dispose()
                    $ImageStream = $null
                }
            }

            if (
                -not [string]::IsNullOrWhiteSpace(
                    $FirmwareImageSHA256
                ) -and
                $FirmwareImageSHA256 -notmatch
                '^[A-F0-9]{64}$'
            ) {
                $ValidationErrors.Add(
                    "Der berechnete SHA-256 des FirmwareImages '$FirmwareImageFile' ist ungültig."
                )
            }
        }

        # --------------------------------------------------------
        # 18. Firmware-Metadaten validieren
        # --------------------------------------------------------

        $FirmwareType = $null
        $DirectFlashOk = $false
        $UefiFlashable = $false
        $PLDMImage = $false
        $ResetRequired = $false
        $ServerPowerOff = $false
        $SysPowerON = $false
        $DelayAfterInstallSec = $null
        $InstallDurationSec = $null
        $Order = $null

        if ($null -ne $SelectedFirmwareImage) {

            if (
                $SelectedFirmwareImage.PSObject.Properties.Name -contains
                'Type'
            ) {
                $FirmwareType = [string]$SelectedFirmwareImage.Type
            }

            if (
                $SelectedFirmwareImage.PSObject.Properties.Name -contains
                'DirectFlashOk'
            ) {
                $DirectFlashOk = [bool]$SelectedFirmwareImage.DirectFlashOk
            }

            if (
                $SelectedFirmwareImage.PSObject.Properties.Name -contains
                'UefiFlashable'
            ) {
                $UefiFlashable = [bool]$SelectedFirmwareImage.UefiFlashable
            }

            if (
                $SelectedFirmwareImage.PSObject.Properties.Name -contains
                'PLDMImage'
            ) {
                $PLDMImage = [bool]$SelectedFirmwareImage.PLDMImage
            }

            if (
                $SelectedFirmwareImage.PSObject.Properties.Name -contains
                'ResetRequired'
            ) {
                $ResetRequired = [bool]$SelectedFirmwareImage.ResetRequired
            }

            if (
                $SelectedFirmwareImage.PSObject.Properties.Name -contains
                'ServerPowerOff'
            ) {
                $ServerPowerOff = [bool]$SelectedFirmwareImage.ServerPowerOff
            }

            if (
                $SelectedFirmwareImage.PSObject.Properties.Name -contains
                'SysPowerON'
            ) {
                $SysPowerON = [bool]$SelectedFirmwareImage.SysPowerON
            }

            if (
                $SelectedFirmwareImage.PSObject.Properties.Name -contains
                'DelayAfterInstallSec'
            ) {
                $DelayAfterInstallSec = (
                    [int]$SelectedFirmwareImage.DelayAfterInstallSec
                )
            }

            if (
                $SelectedFirmwareImage.PSObject.Properties.Name -contains
                'InstallDurationSec'
            ) {
                $InstallDurationSec = (
                    [int]$SelectedFirmwareImage.InstallDurationSec
                )
            }

            if (
                $SelectedFirmwareImage.PSObject.Properties.Name -contains
                'Order'
            ) {
                $Order = [int]$SelectedFirmwareImage.Order
            }

            if (
                [STRING]::IsNullOrWhiteSpace($FirmwareType) -or
                $FirmwareType -ne 'Firmware'
            ) {
                $ValidationErrors.Add(
                    "Das ausgewählte Image '$FirmwareImageFile' ist nicht als Firmware gekennzeichnet."
                )
            }

            if (-not $DirectFlashOk) {
                $Warnings.Add(
                    "Das FirmwareImage '$FirmwareImageFile' ist nicht mit DirectFlashOk=True gekennzeichnet."
                )
            }
        }

        # --------------------------------------------------------
        # 19. Eindeutigkeit der Device-Metadaten prüfen
        # --------------------------------------------------------

        $DetectedDeviceNames = @(
            $MatchingDevices |
                ForEach-Object {
                    [string]$_.DeviceName
                } |
                Where-Object {
                    -not [string]::IsNullOrWhiteSpace(
                        [string]$_
                    )
                } |
                Select-Object -Unique
        )

        $DetectedVersions = @(
            $MatchingDevices |
                ForEach-Object {
                    [string]$_.Version
                } |
                Where-Object {
                    -not [string]::IsNullOrWhiteSpace(
                        [string]$_
                    )
                } |
                Select-Object -Unique
        )

        if ($DetectedDeviceNames.Count -gt 1) {
            $ValidationErrors.Add(
                "Mehrere unterschiedliche DeviceNames wurden gefunden: $($DetectedDeviceNames -join ', ')."
            )
        }

        if ($DetectedVersions.Count -gt 1) {
            $ValidationErrors.Add(
                "Mehrere unterschiedliche Firmwareversionen wurden gefunden: $($DetectedVersions -join ', ')."
            )
        }

        $DetectedManagerModel = $null
        $DetectedVersion = $null

        if ($DetectedDeviceNames.Count -eq 1) {
            $DetectedManagerModel = $DetectedDeviceNames[0]
        }

        if ($DetectedVersions.Count -eq 1) {
            $DetectedVersion = $DetectedVersions[0]
        }

        # --------------------------------------------------------
        # 20. Abschließende Validierung
        # --------------------------------------------------------

        $Valid = (
            $ValidationErrors.Count -eq 0 -and
            $null -ne $Payload -and
            -not [string]::IsNullOrWhiteSpace(
                $FirmwareImageFile
            ) -and
            $null -ne $FirmwareImageSizeBytes -and
            $FirmwareImageSizeBytes -gt 0 -and
            -not [string]::IsNullOrWhiteSpace(
                $FirmwareImageSHA256
            )
        )

        # --------------------------------------------------------
        # 21. Ergebnis
        # --------------------------------------------------------

        return [PSCustomObject]@{
            PSTypeName              = 'iLO.FirmwarePackageInfo'

            PackagePath             = $ResolvedPath
            PackageFile             = $PackageFile
            PackageSizeBytes        = $PackageSizeBytes

            ExpectedPackageSHA256   = $ExpectedSHA256
            CalculatedPackageSHA256 = $CalculatedPackageSHA256
            PackageHashVerified     = $PackageHashVerified

            PackageFormat           = $PackageFormat
            PackageType             = $PackageType
            DeviceClass             = $DeviceClass
            PackageUpdatableBy      = $PackageUpdatableBy

            DetectedManagerModel    = $DetectedManagerModel
            DetectedVersion         = $DetectedVersion

            TargetCount             = $TargetIds.Count
            TargetIds               = $TargetIds

            FirmwareImageFile       = $FirmwareImageFile
            FirmwareImageSizeBytes  = $FirmwareImageSizeBytes
            FirmwareImageSHA256     = $FirmwareImageSHA256
            FirmwareType            = $FirmwareType

            DirectFlashOk           = $DirectFlashOk
            UefiFlashable           = $UefiFlashable
            PLDMImage               = $PLDMImage
            ResetRequired           = $ResetRequired
            ServerPowerOff          = $ServerPowerOff
            SysPowerON              = $SysPowerON

            DelayAfterInstallSec    = $DelayAfterInstallSec
            InstallDurationSec      = $InstallDurationSec
            Order                   = $Order

            DeviceCount             = $MatchingDevices.Count
            Devices                 = @($MatchingDevices)

            Payload                 = $Payload

            ValidationErrorCount    = $ValidationErrors.Count
            ValidationErrors        = @($ValidationErrors)

            WarningCount            = $Warnings.Count
            Warnings                = @($Warnings)

            Valid                   = $Valid
        }
    }
    finally {

        if ($null -ne $HashAlgorithm) {
            $HashAlgorithm.Dispose()
        }

        if ($null -ne $ImageStream) {
            $ImageStream.Dispose()
        }

        if ($null -ne $Archive) {
            $Archive.Dispose()
        }
    }
}