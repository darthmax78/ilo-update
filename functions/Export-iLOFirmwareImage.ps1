#Requires -Version 7.0

function Export-iLOFirmwareImage {

    <#
    .SYNOPSIS
        Exportiert ein geprüftes Firmware-Image aus einem HPE FWPKG.

    .DESCRIPTION
        Exportiert ausschließlich das Firmware-Image, das zuvor durch
        Read-iLOFirmwarePackage.ps1 eindeutig bestimmt und validiert wurde.

        Sicherheitsablauf:

        1. PackageInfo validieren
        2. SourcePackage erneut auf Existenz prüfen
        3. FWPKG-SHA-256 erneut berechnen
        4. Paket-Hash gegen CalculatedPackageSHA256 prüfen
        5. Firmware-Image im FWPKG eindeutig finden
        6. Image zunächst in eine temporäre Datei extrahieren
        7. Größe prüfen
        8. SHA-256 der temporären Datei berechnen
        9. Hash gegen FirmwareImageSHA256 prüfen
        10. Datei erst danach unter dem endgültigen Namen veröffentlichen

        Bei einem Fehler wird die temporäre Datei entfernt.

        Die Funktion führt keine Netzwerk- oder Redfish-Operationen aus.

        SupportsShouldProcess ermöglicht:

        -WhatIf
        -Confirm

    .PARAMETER PackageInfo
        Ergebnisobjekt aus Read-iLOFirmwarePackage.ps1.

    .PARAMETER DestinationDirectory
        Lokales Zielverzeichnis für das verifizierte Firmware-Image.

        Beispiel:

        .\firmware\extracted

    .PARAMETER Overwrite
        Erlaubt das Ersetzen einer bereits vorhandenen Zieldatei.

        Vor dem Ersetzen wird die neue Datei vollständig in eine temporäre
        Datei extrahiert und verifiziert.

    .EXAMPLE
        $ExportPreview = Export-iLOFirmwareImage `
            -PackageInfo $PackageInfo `
            -DestinationDirectory ".\firmware\extracted" `
            -WhatIf `
            -Verbose

    .EXAMPLE
        $ExportResult = Export-iLOFirmwareImage `
            -PackageInfo $PackageInfo `
            -DestinationDirectory ".\firmware\extracted" `
            -Confirm `
            -Verbose

    .OUTPUTS
        PSCustomObject
    #>

    [CmdletBinding(
        SupportsShouldProcess,
        ConfirmImpact = 'Medium'
    )]
    param (
        [Parameter(Mandatory)]
        [ValidateNotNull()]
        [PSObject]$PackageInfo,

        [Parameter(Mandatory)]
        [ValidateNotNullOrEmpty()]
        [string]$DestinationDirectory,

        [Parameter()]
        [switch]$Overwrite
    )

    Set-StrictMode -Version Latest

    # ------------------------------------------------------------
    # 1. Standardwerte
    # ------------------------------------------------------------

    $BlockingReasons = [System.Collections.Generic.List[string]]::new()
    $Warnings = [System.Collections.Generic.List[string]]::new()

    $SourcePackagePath = $null
    $SourcePackageFile = $null
    $SourcePackageSizeBytes = $null

    $ExpectedPackageSHA256 = $null
    $CurrentPackageSHA256 = $null
    $PackageHashVerifiedCurrent = $false

    $FirmwareImageFile = $null
    $ExpectedImageSizeBytes = $null
    $ExpectedImageSHA256 = $null

    $ResolvedDestinationDirectory = $null
    $ExportPath = $null
    $TemporaryExportPath = $null

    $ExportedImageSizeBytes = $null
    $ExportedImageSHA256 = $null

    $ImageSizeVerified = $false
    $ImageHashVerified = $false
    $ExportVerified = $false

    $ExportAttempted = $false
    $ExistingFileFound = $false
    $ExistingFileReused = $false
    $ExistingFileReplaced = $false
    $TemporaryFileRemoved = $false

    $Status = 'UNKNOWN'
    $ExportError = $null

    $Archive = $null
    $SourceStream = $null
    $DestinationStream = $null

    # ------------------------------------------------------------
    # 2. Erforderliche PackageInfo-Eigenschaften prüfen
    # ------------------------------------------------------------

    $RequiredPackageInfoProperties = @(
        'PackagePath'
        'PackageFile'
        'PackageSizeBytes'
        'CalculatedPackageSHA256'
        'PackageHashVerified'
        'FirmwareImageFile'
        'FirmwareImageSizeBytes'
        'FirmwareImageSHA256'
        'FirmwareType'
        'DirectFlashOk'
        'ValidationErrorCount'
        'Valid'
    )

    foreach ($PropertyName in $RequiredPackageInfoProperties) {

        if (
            $PackageInfo.PSObject.Properties.Name -notcontains
            $PropertyName
        ) {
            throw (
                "Dem PackageInfo-Objekt fehlt die erforderliche " +
                "Eigenschaft '$PropertyName'."
            )
        }
    }

    # ------------------------------------------------------------
    # 3. PackageInfo übernehmen
    # ------------------------------------------------------------

    $SourcePackagePath = [string]$PackageInfo.PackagePath
    $SourcePackageFile = [string]$PackageInfo.PackageFile
    $SourcePackageSizeBytes = [long]$PackageInfo.PackageSizeBytes

    $ExpectedPackageSHA256 = (
        [string]$PackageInfo.CalculatedPackageSHA256
    )

    $FirmwareImageFile = [string]$PackageInfo.FirmwareImageFile

    $ExpectedImageSizeBytes = (
        [long]$PackageInfo.FirmwareImageSizeBytes
    )

    $ExpectedImageSHA256 = (
        [string]$PackageInfo.FirmwareImageSHA256
    )

    # ------------------------------------------------------------
    # 4. PackageInfo-Sicherheitsstatus prüfen
    # ------------------------------------------------------------

    if (-not [bool]$PackageInfo.Valid) {
        $BlockingReasons.Add(
            'Das PackageInfo-Objekt ist nicht als Valid=True gekennzeichnet.'
        )
    }

    if ([int]$PackageInfo.ValidationErrorCount -gt 0) {

        $BlockingReasons.Add(
            "Das PackageInfo-Objekt enthält " +
            "$($PackageInfo.ValidationErrorCount) Validierungsfehler."
        )

        if (
            $PackageInfo.PSObject.Properties.Name -contains
            'ValidationErrors'
        ) {
            foreach ($ValidationError in @(
                $PackageInfo.ValidationErrors
            )) {
                if (
                    -not [string]::IsNullOrWhiteSpace(
                        [string]$ValidationError
                    )
                ) {
                    $BlockingReasons.Add(
                        "PackageInfo: $ValidationError"
                    )
                }
            }
        }
    }

    if (-not [bool]$PackageInfo.PackageHashVerified) {
        $BlockingReasons.Add(
            'Das FWPKG ist nicht mit PackageHashVerified=True bestätigt.'
        )
    }

    if (
        [string]::IsNullOrWhiteSpace(
            [string]$PackageInfo.FirmwareType
        ) -or
        -not ([string]$PackageInfo.FirmwareType).Equals(
            'Firmware',
            [System.StringComparison]::OrdinalIgnoreCase
        )
    ) {
        $BlockingReasons.Add(
            'Das ausgewählte Package-Image ist nicht als Firmware gekennzeichnet.'
        )
    }

    if (-not [bool]$PackageInfo.DirectFlashOk) {
        $BlockingReasons.Add(
            'Das ausgewählte Firmware-Image ist nicht mit DirectFlashOk=True gekennzeichnet.'
        )
    }

    # ------------------------------------------------------------
    # 5. Paketpfad prüfen
    # ------------------------------------------------------------

    if ([string]::IsNullOrWhiteSpace($SourcePackagePath)) {

        $BlockingReasons.Add(
            'PackageInfo enthält keinen gültigen PackagePath.'
        )
    }
    elseif (
        -not (
            Test-Path `
                -LiteralPath $SourcePackagePath `
                -PathType Leaf
        )
    ) {
        $BlockingReasons.Add(
            "Das geprüfte FWPKG ist nicht mehr vorhanden: " +
            $SourcePackagePath
        )
    }
    else {
        $SourcePackagePath = (
            Resolve-Path -LiteralPath $SourcePackagePath
        ).Path

        $CurrentPackageInfo = Get-Item `
            -LiteralPath $SourcePackagePath `
            -ErrorAction Stop

        if (
            [long]$CurrentPackageInfo.Length -ne
            $SourcePackageSizeBytes
        ) {
            $BlockingReasons.Add(
                "Die Größe des FWPKG hat sich seit der Paketanalyse " +
                "verändert. Erwartet: $SourcePackageSizeBytes Byte; " +
                "aktuell: $($CurrentPackageInfo.Length) Byte."
            )
        }
    }

    # ------------------------------------------------------------
    # 6. Paket-Hash erneut berechnen
    # ------------------------------------------------------------

    $HashPattern = '^[A-F0-9]{64}$'

    if (
        -not [string]::IsNullOrWhiteSpace(
            $SourcePackagePath
        ) -and
        (
            Test-Path `
                -LiteralPath $SourcePackagePath `
                -PathType Leaf
        )
    ) {
        try {
            $CurrentPackageSHA256 = (
                Get-FileHash `
                    -LiteralPath $SourcePackagePath `
                    -Algorithm SHA256 `
                    -ErrorAction Stop
            ).Hash.Trim().ToUpperInvariant()
        }
        catch {
            $BlockingReasons.Add(
                "Der aktuelle SHA-256 des FWPKG konnte nicht " +
                "berechnet werden: $($_.Exception.Message)"
            )
        }
    }

    if (
        -not [string]::IsNullOrWhiteSpace(
            $ExpectedPackageSHA256
        )
    ) {
        $ExpectedPackageSHA256 = (
            $ExpectedPackageSHA256.Trim().ToUpperInvariant()
        )
    }

    if ($ExpectedPackageSHA256 -notmatch $HashPattern) {
        $BlockingReasons.Add(
            'CalculatedPackageSHA256 aus PackageInfo ist ungültig.'
        )
    }

    if ($CurrentPackageSHA256 -notmatch $HashPattern) {
        $BlockingReasons.Add(
            'Der aktuell berechnete FWPKG-SHA-256 ist ungültig.'
        )
    }

    if (
        $ExpectedPackageSHA256 -match $HashPattern -and
        $CurrentPackageSHA256 -match $HashPattern
    ) {
        $PackageHashVerifiedCurrent = (
            $ExpectedPackageSHA256.Equals(
                $CurrentPackageSHA256,
                [System.StringComparison]::OrdinalIgnoreCase
            )
        )

        if (-not $PackageHashVerifiedCurrent) {
            $BlockingReasons.Add(
                'Das FWPKG wurde seit Read-iLOFirmwarePackage verändert.'
            )
        }
    }

    # ------------------------------------------------------------
    # 7. Firmware-Image-Metadaten prüfen
    # ------------------------------------------------------------

    if ([string]::IsNullOrWhiteSpace($FirmwareImageFile)) {
        $BlockingReasons.Add(
            'PackageInfo enthält keinen FirmwareImageFile-Wert.'
        )
    }
    else {
        $FirmwareImageFile = $FirmwareImageFile.Trim()

        $LeafFirmwareImageFile = (
            [System.IO.Path]::GetFileName(
                $FirmwareImageFile
            )
        )

        if (
            -not $LeafFirmwareImageFile.Equals(
                $FirmwareImageFile,
                [System.StringComparison]::Ordinal
            )
        ) {
            $BlockingReasons.Add(
                "FirmwareImageFile '$FirmwareImageFile' enthält " +
                'einen nicht zulässigen Verzeichnispfad.'
            )
        }

        if (
            $FirmwareImageFile.IndexOfAny(
                [System.IO.Path]::GetInvalidFileNameChars()
            ) -ge 0
        ) {
            $BlockingReasons.Add(
                "FirmwareImageFile '$FirmwareImageFile' enthält " +
                'ungültige Dateinamenzeichen.'
            )
        }
    }

    if ($ExpectedImageSizeBytes -le 0) {
        $BlockingReasons.Add(
            'FirmwareImageSizeBytes ist ungültig.'
        )
    }

    if (
        -not [string]::IsNullOrWhiteSpace(
            $ExpectedImageSHA256
        )
    ) {
        $ExpectedImageSHA256 = (
            $ExpectedImageSHA256.Trim().ToUpperInvariant()
        )
    }

    if ($ExpectedImageSHA256 -notmatch $HashPattern) {
        $BlockingReasons.Add(
            'FirmwareImageSHA256 aus PackageInfo ist ungültig.'
        )
    }

    # ------------------------------------------------------------
    # 8. Zielverzeichnis vorbereiten
    # ------------------------------------------------------------

    if ([string]::IsNullOrWhiteSpace($DestinationDirectory)) {
        throw 'DestinationDirectory darf nicht leer sein.'
    }

    $DestinationDirectory = $DestinationDirectory.Trim()

    try {
        $ResolvedDestinationDirectory = (
            $ExecutionContext.SessionState.Path.
                GetUnresolvedProviderPathFromPSPath(
                    $DestinationDirectory
                )
        )
    }
    catch {
        throw (
            "DestinationDirectory ist ungültig: " +
            $_.Exception.Message
        )
    }

    if (
        -not [string]::IsNullOrWhiteSpace(
            $FirmwareImageFile
        )
    ) {
        $ExportPath = Join-Path `
            -Path $ResolvedDestinationDirectory `
            -ChildPath $FirmwareImageFile

        $TemporaryExportPath = Join-Path `
            -Path $ResolvedDestinationDirectory `
            -ChildPath (
                '.' +
                $FirmwareImageFile +
                '.' +
                [guid]::NewGuid().ToString('N') +
                '.tmp'
            )
    }

    # ------------------------------------------------------------
    # 9. Ergebnisfunktion
    # ------------------------------------------------------------

    function New-ExportResult {

        param (
            [Parameter(Mandatory)]
            [string]$ResultStatus
        )

        return [PSCustomObject]@{
            PSTypeName                  = 'iLO.FirmwareImageExport'

            SourcePackagePath           = $SourcePackagePath
            SourcePackageFile           = $SourcePackageFile
            SourcePackageSizeBytes      = $SourcePackageSizeBytes

            ExpectedPackageSHA256       = $ExpectedPackageSHA256
            CurrentPackageSHA256        = $CurrentPackageSHA256
            PackageHashVerifiedCurrent  = $PackageHashVerifiedCurrent

            FirmwareImageFile           = $FirmwareImageFile
            ExpectedImageSizeBytes      = $ExpectedImageSizeBytes
            ExportedImageSizeBytes      = $ExportedImageSizeBytes

            ExpectedImageSHA256         = $ExpectedImageSHA256
            ExportedImageSHA256         = $ExportedImageSHA256

            ImageSizeVerified           = $ImageSizeVerified
            ImageHashVerified           = $ImageHashVerified

            DestinationDirectory        = $ResolvedDestinationDirectory
            ExportPath                  = $ExportPath
            TemporaryExportPath         = $TemporaryExportPath

            ExportAttempted             = $ExportAttempted
            ExistingFileFound           = $ExistingFileFound
            ExistingFileReused          = $ExistingFileReused
            ExistingFileReplaced        = $ExistingFileReplaced
            TemporaryFileRemoved        = $TemporaryFileRemoved

            ExportVerified              = $ExportVerified

            Status                      = $ResultStatus

            BlockingReasonCount         = $BlockingReasons.Count
            BlockingReasons             = @($BlockingReasons)

            WarningCount                = $Warnings.Count
            Warnings                    = @($Warnings)

            Error                       = $ExportError
        }
    }

    # ------------------------------------------------------------
    # 10. Bei Blockierung abbrechen
    # ------------------------------------------------------------

    if ($BlockingReasons.Count -gt 0) {
        return New-ExportResult -ResultStatus 'BLOCKED'
    }

    # ------------------------------------------------------------
    # 11. Vorhandene Zieldatei prüfen
    # ------------------------------------------------------------

    if (
        Test-Path `
            -LiteralPath $ExportPath `
            -PathType Leaf
    ) {
        $ExistingFileFound = $true

        try {
            $ExistingFileInfo = Get-Item `
                -LiteralPath $ExportPath `
                -ErrorAction Stop

            $ExistingFileSHA256 = (
                Get-FileHash `
                    -LiteralPath $ExportPath `
                    -Algorithm SHA256 `
                    -ErrorAction Stop
            ).Hash.Trim().ToUpperInvariant()
        }
        catch {
            $BlockingReasons.Add(
                "Die bestehende Zieldatei konnte nicht geprüft werden: " +
                $_.Exception.Message
            )

            return New-ExportResult -ResultStatus 'BLOCKED'
        }

        $ExistingFileSizeMatches = (
            [long]$ExistingFileInfo.Length -eq
            $ExpectedImageSizeBytes
        )

        $ExistingFileHashMatches = (
            $ExistingFileSHA256.Equals(
                $ExpectedImageSHA256,
                [System.StringComparison]::OrdinalIgnoreCase
            )
        )

        if (
            $ExistingFileSizeMatches -and
            $ExistingFileHashMatches
        ) {
            $ExportedImageSizeBytes = (
                [long]$ExistingFileInfo.Length
            )

            $ExportedImageSHA256 = $ExistingFileSHA256

            $ImageSizeVerified = $true
            $ImageHashVerified = $true
            $ExportVerified = $true
            $ExistingFileReused = $true

            $Warnings.Add(
                "Die Zieldatei '$ExportPath' war bereits vorhanden " +
                'und wurde anhand von Größe und SHA-256 wiederverwendet.'
            )

            return New-ExportResult `
                -ResultStatus 'EXISTING_IMAGE_VERIFIED'
        }

        if (-not $Overwrite) {
            $BlockingReasons.Add(
                "Die Zieldatei '$ExportPath' ist bereits vorhanden, " +
                'entspricht aber nicht dem erwarteten Firmware-Image. ' +
                'Ohne -Overwrite wird sie nicht ersetzt.'
            )

            return New-ExportResult -ResultStatus 'BLOCKED'
        }

        $Warnings.Add(
            "Die bestehende Zieldatei '$ExportPath' wird erst nach " +
            'erfolgreicher Verifikation der neu extrahierten Datei ersetzt.'
        )
    }

    # ------------------------------------------------------------
    # 12. ShouldProcess / WhatIf
    # ------------------------------------------------------------

    $ActionDescription = (
        "Firmware-Image '$FirmwareImageFile' aus dem verifizierten " +
        "FWPKG '$SourcePackageFile' extrahieren, erneut hashen und " +
        "unter '$ExportPath' bereitstellen"
    )

    if (
        -not $PSCmdlet.ShouldProcess(
            $ExportPath,
            $ActionDescription
        )
    ) {
        return New-ExportResult -ResultStatus 'WHATIF'
    }

    # ------------------------------------------------------------
    # 13. Zielverzeichnis erstellen
    # ------------------------------------------------------------

    try {
        if (
            -not (
                Test-Path `
                    -LiteralPath $ResolvedDestinationDirectory `
                    -PathType Container
            )
        ) {
            [System.IO.Directory]::CreateDirectory(
                $ResolvedDestinationDirectory
            ) | Out-Null
        }
    }
    catch {
        $ExportError = (
            'Das Zielverzeichnis konnte nicht erstellt werden: ' +
            $_.Exception.Message
        )

        return New-ExportResult `
            -ResultStatus 'DESTINATION_DIRECTORY_FAILED'
    }

    # ------------------------------------------------------------
    # 14. FWPKG öffnen und Image eindeutig suchen
    # ------------------------------------------------------------

    try {
        Add-Type `
            -AssemblyName System.IO.Compression.FileSystem `
            -ErrorAction Stop

        $Archive = [System.IO.Compression.ZipFile]::OpenRead(
            $SourcePackagePath
        )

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
            throw (
                "Das Firmware-Image '$FirmwareImageFile' wurde im " +
                'FWPKG nicht gefunden.'
            )
        }

        if ($ImageEntries.Count -gt 1) {
            throw (
                "Das Firmware-Image '$FirmwareImageFile' ist im " +
                'FWPKG mehrfach vorhanden.'
            )
        }

        $ImageEntry = $ImageEntries[0]

        if (
            [long]$ImageEntry.Length -ne
            $ExpectedImageSizeBytes
        ) {
            throw (
                "Die Größe des Firmware-Images im FWPKG stimmt nicht " +
                "mit PackageInfo überein. Erwartet: " +
                "$ExpectedImageSizeBytes Byte; Archiv: " +
                "$($ImageEntry.Length) Byte."
            )
        }

        # --------------------------------------------------------
        # 15. Image in temporäre Datei extrahieren
        # --------------------------------------------------------

        $ExportAttempted = $true

        $SourceStream = $ImageEntry.Open()

        $DestinationStream = [System.IO.File]::Open(
            $TemporaryExportPath,
            [System.IO.FileMode]::CreateNew,
            [System.IO.FileAccess]::Write,
            [System.IO.FileShare]::None
        )

        $SourceStream.CopyTo(
            $DestinationStream
        )

        $DestinationStream.Flush()

        $DestinationStream.Dispose()
        $DestinationStream = $null

        $SourceStream.Dispose()
        $SourceStream = $null

        Write-Verbose (
            "Temporäres Firmware-Image wurde geschrieben: " +
            "'$TemporaryExportPath'."
        )

        if (
            -not [System.IO.File]::Exists(
                $TemporaryExportPath
            )
        ) {
            throw (
                "Die temporäre Firmwaredatei existiert unmittelbar " +
                "nach dem Schreiben nicht: '$TemporaryExportPath'."
            )
        }

        # --------------------------------------------------------
        # 16. Temporäre Datei verifizieren
        # --------------------------------------------------------

        if (
            [string]::IsNullOrWhiteSpace(
                $TemporaryExportPath
            )
        ) {
            throw 'Der Pfad der temporären Exportdatei ist leer.'
        }

        if (
            -not [System.IO.File]::Exists(
                $TemporaryExportPath
            )
        ) {
            throw (
                "Die temporäre Exportdatei wurde nach der Extraktion " +
                "nicht gefunden: '$TemporaryExportPath'."
            )
        }

        $TemporaryFileInfo = (
            [System.IO.FileInfo]::new(
                $TemporaryExportPath
            )
        )

        $ExportedImageSizeBytes = (
            [long]$TemporaryFileInfo.Length
        )

        if (
            $ExportedImageSizeBytes -ne
            $ExpectedImageSizeBytes
        ) {
            throw (
                'Die Größe der extrahierten Firmwaredatei stimmt nicht. ' +
                "Erwartet: $ExpectedImageSizeBytes Byte; exportiert: " +
                "$ExportedImageSizeBytes Byte."
            )
        }

        $ExportedImageSHA256 = (
            Get-FileHash `
                -LiteralPath $TemporaryExportPath `
                -Algorithm SHA256 `
                -ErrorAction Stop
        ).Hash.Trim().ToUpperInvariant()

        $ImageSizeVerified = (
            $ExportedImageSizeBytes -eq
            $ExpectedImageSizeBytes
        )

        $ImageHashVerified = (
            $ExportedImageSHA256.Equals(
                $ExpectedImageSHA256,
                [System.StringComparison]::OrdinalIgnoreCase
            )
        )

        if (-not $ImageSizeVerified) {
            throw (
                'Die Größe der extrahierten Firmwaredatei stimmt nicht. ' +
                "Erwartet: $ExpectedImageSizeBytes Byte; exportiert: " +
                "$ExportedImageSizeBytes Byte."
            )
        }

        if (-not $ImageHashVerified) {
            throw (
                'Der SHA-256 der extrahierten Firmwaredatei stimmt ' +
                'nicht mit FirmwareImageSHA256 aus PackageInfo überein.'
            )
        }

        # --------------------------------------------------------
        # 17. Verifizierte Datei veröffentlichen
        # --------------------------------------------------------

        if (
            Test-Path `
                -LiteralPath $ExportPath `
                -PathType Leaf
        ) {
            [System.IO.File]::Move(
                $TemporaryExportPath,
                $ExportPath,
                $true
            )

            $ExistingFileReplaced = $true
        }
        else {
            [System.IO.File]::Move(
                $TemporaryExportPath,
                $ExportPath
            )
        }

        $TemporaryExportPath = $null
        $ExportVerified = $true
        $Status = 'EXPORT_VERIFIED'
    }
    catch {
        $ExportError = $_.Exception.Message
        $Status = 'EXPORT_FAILED'
    }
    finally {

        if ($null -ne $DestinationStream) {
            $DestinationStream.Dispose()
            $DestinationStream = $null
        }

        if ($null -ne $SourceStream) {
            $SourceStream.Dispose()
            $SourceStream = $null
        }

        if ($null -ne $Archive) {
            $Archive.Dispose()
            $Archive = $null
        }

        if (
            -not [string]::IsNullOrWhiteSpace(
                $TemporaryExportPath
            ) -and
            [System.IO.File]::Exists(
                $TemporaryExportPath
            )
        ) {
            try {
                [System.IO.File]::Delete(
                    $TemporaryExportPath
                )

                $TemporaryFileRemoved = (
                    -not [System.IO.File]::Exists(
                        $TemporaryExportPath
                    )
                )

                if (-not $TemporaryFileRemoved) {
                    $Warnings.Add(
                        "Die temporäre Exportdatei konnte nicht bestätigt " +
                        "entfernt werden: '$TemporaryExportPath'."
                    )
                }
            }
            catch {
                $Warnings.Add(
                    "Die temporäre Exportdatei konnte nicht entfernt " +
                    "werden: $($_.Exception.Message)"
                )
            }
        }
    }

    # ------------------------------------------------------------
    # 18. Abschließende Zieldateiprüfung
    # ------------------------------------------------------------

    if ($ExportVerified) {

        try {
            $FinalFileInfo = Get-Item `
                -LiteralPath $ExportPath `
                -ErrorAction Stop

            $FinalFileSHA256 = (
                Get-FileHash `
                    -LiteralPath $ExportPath `
                    -Algorithm SHA256 `
                    -ErrorAction Stop
            ).Hash.Trim().ToUpperInvariant()

            $FinalSizeMatches = (
                [long]$FinalFileInfo.Length -eq
                $ExpectedImageSizeBytes
            )

            $FinalHashMatches = (
                $FinalFileSHA256.Equals(
                    $ExpectedImageSHA256,
                    [System.StringComparison]::OrdinalIgnoreCase
                )
            )

            if (
                -not $FinalSizeMatches -or
                -not $FinalHashMatches
            ) {
                $ExportVerified = $false
                $Status = 'FINAL_FILE_VERIFICATION_FAILED'

                $BlockingReasons.Add(
                    'Die abschließende Prüfung der veröffentlichten ' +
                    'Firmwaredatei ist fehlgeschlagen.'
                )
            }
        }
        catch {
            $ExportVerified = $false
            $Status = 'FINAL_FILE_VERIFICATION_FAILED'

            $BlockingReasons.Add(
                'Die veröffentlichte Firmwaredatei konnte nicht ' +
                "abschließend geprüft werden: $($_.Exception.Message)"
            )
        }
    }

    return New-ExportResult -ResultStatus $Status
}