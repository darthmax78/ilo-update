#Requires -Version 7.0

function Get-iLOUpdatePlan {

    <#
    .SYNOPSIS
        Erstellt einen read-only Update-Plan für ein HPE iLO.

    .DESCRIPTION
        Kombiniert:

        - erkannte iLO-Generation
        - installierte iLO-Firmwareversion
        - Firmware-Zieldefinition
        - Firmware-Kompatibilität
        - Hersteller-Hash
        - lokal berechneten Firmware-Hash
        - semantischen Versionsvergleich
        - administrative Freigabe über AllowUpdate

        Die Funktion führt keine Änderung am iLO durch.

        Mögliche PlanStatus-Werte:

        APPROVED
        NOT_APPROVED
        CURRENT
        NEWER_THAN_TARGET
        INCOMPATIBLE
        ERROR

    .PARAMETER Hostname
        Hostname oder Bezeichner des Servers.

    .PARAMETER ManagerModel
        Erkannte iLO-Generation.

    .PARAMETER InstalledVersion
        Installierte iLO-Firmwareversion.

    .PARAMETER Target
        Von Import-iLOFirmwareTarget erzeugtes Target-Objekt.

    .PARAMETER AllowUpdate
        Administrative Update-Freigabe aus der Serverkonfiguration.

    .OUTPUTS
        PSCustomObject
    #>

    [CmdletBinding()]
    param (
        [Parameter(Mandatory)]
        [ValidateNotNullOrEmpty()]
        [string]$Hostname,

        [Parameter(Mandatory)]
        [ValidateNotNullOrEmpty()]
        [string]$ManagerModel,

        [Parameter(Mandatory)]
        [ValidateNotNullOrEmpty()]
        [string]$InstalledVersion,

        [Parameter(Mandatory)]
        [ValidateNotNull()]
        [PSObject]$Target,

        [Parameter(Mandatory)]
        [bool]$AllowUpdate
    )

    Set-StrictMode -Version Latest

    # ------------------------------------------------------------
    # 1. Eingaben normalisieren und prüfen
    # ------------------------------------------------------------

    if ([string]::IsNullOrWhiteSpace($Hostname)) {
        throw 'Der Hostname für den Update-Plan darf nicht leer sein.'
    }

    if ([string]::IsNullOrWhiteSpace($ManagerModel)) {
        throw 'Das erkannte iLO ManagerModel darf nicht leer sein.'
    }

    if ([string]::IsNullOrWhiteSpace($InstalledVersion)) {
        throw 'Die installierte iLO-Firmwareversion darf nicht leer sein.'
    }

    $Hostname = $Hostname.Trim()
    $ManagerModel = $ManagerModel.Trim()
    $InstalledVersion = $InstalledVersion.Trim()

    # ------------------------------------------------------------
    # 2. Target-Werte für Ergebnisobjekt vorbereiten
    # ------------------------------------------------------------

    $TargetGeneration = $null
    $TargetVersion = $null
    $FirmwareFile = $null
    $FirmwarePath = $null
    $ExpectedSHA256 = $null
    $FirmwareSHA256 = $null
    $HashVerified = $false
    $TargetEnabled = $false
    $FirmwareExists = $false

    if ($Target.PSObject.Properties.Name -contains 'iLOGeneration') {
        $TargetGeneration = [string]$Target.iLOGeneration
    }

    if ($Target.PSObject.Properties.Name -contains 'TargetVersion') {
        $TargetVersion = [string]$Target.TargetVersion
    }

    if ($Target.PSObject.Properties.Name -contains 'FirmwareFile') {
        $FirmwareFile = [string]$Target.FirmwareFile
    }

    if ($Target.PSObject.Properties.Name -contains 'FirmwarePath') {
        $FirmwarePath = [string]$Target.FirmwarePath
    }

    if ($Target.PSObject.Properties.Name -contains 'ExpectedSHA256') {
        $ExpectedSHA256 = [string]$Target.ExpectedSHA256
    }

    if ($Target.PSObject.Properties.Name -contains 'FirmwareSHA256') {
        $FirmwareSHA256 = [string]$Target.FirmwareSHA256
    }

    if ($Target.PSObject.Properties.Name -contains 'HashVerified') {
        $HashVerified = [bool]$Target.HashVerified
    }

    if ($Target.PSObject.Properties.Name -contains 'Enabled') {
        $TargetEnabled = [bool]$Target.Enabled
    }

    if ($Target.PSObject.Properties.Name -contains 'FirmwareExists') {
        $FirmwareExists = [bool]$Target.FirmwareExists
    }

    # ------------------------------------------------------------
    # 3. Ergebnisobjekt vorbereiten
    # ------------------------------------------------------------

    $Result = [ordered]@{
        Hostname            = $Hostname
        ManagerModel        = $ManagerModel
        InstalledVersion    = $InstalledVersion
        InstalledNormalized = $null
        TargetGeneration    = $TargetGeneration
        TargetVersion       = $TargetVersion
        TargetNormalized    = $null
        FirmwareFile        = $FirmwareFile
        FirmwarePath        = $FirmwarePath
        ExpectedSHA256      = $ExpectedSHA256
        FirmwareSHA256      = $FirmwareSHA256
        HashVerified        = $HashVerified
        TargetEnabled       = $TargetEnabled
        FirmwareExists      = $FirmwareExists
        Compatible          = $false
        CompatibilityStatus = $null
        VersionComparison   = $null
        VersionStatus       = $null
        UpdateRequired      = $false
        AllowUpdate         = $AllowUpdate
        UpdateApproved      = $false
        PlanStatus          = $null
        Reason              = $null
    }

    # ------------------------------------------------------------
    # 4. Firmware-Kompatibilität prüfen
    # ------------------------------------------------------------

    try {
        $Compatibility = Test-iLOFirmwareCompatibility `
            -ManagerModel $ManagerModel `
            -InstalledVersion $InstalledVersion `
            -Target $Target
    }
    catch {
        $Result.PlanStatus = 'ERROR'
        $Result.Reason = (
            'Firmware-Kompatibilität konnte nicht geprüft werden: ' +
            $_.Exception.Message
        )

        return [PSCustomObject]$Result
    }

    $Result.ExpectedSHA256 = $Compatibility.ExpectedSHA256
    $Result.FirmwareSHA256 = $Compatibility.FirmwareSHA256
    $Result.HashVerified = $Compatibility.HashVerified
    $Result.Compatible = $Compatibility.Compatible
    $Result.CompatibilityStatus = $Compatibility.CompatibilityStatus

    if (-not $Compatibility.Compatible) {
        $Result.PlanStatus = 'INCOMPATIBLE'
        $Result.Reason = $Compatibility.Reason

        return [PSCustomObject]$Result
    }

    # ------------------------------------------------------------
    # 5. Firmwareversionen vergleichen
    # ------------------------------------------------------------

    try {
        $VersionComparison = Compare-iLOFirmwareVersion `
            -InstalledVersion $InstalledVersion `
            -TargetVersion $TargetVersion
    }
    catch {
        $Result.PlanStatus = 'ERROR'
        $Result.Reason = (
            'Firmwareversionen konnten nicht verglichen werden: ' +
            $_.Exception.Message
        )

        return [PSCustomObject]$Result
    }

    $Result.InstalledNormalized = $VersionComparison.InstalledNormalized
    $Result.TargetNormalized = $VersionComparison.TargetNormalized
    $Result.VersionComparison = $VersionComparison.Comparison
    $Result.VersionStatus = $VersionComparison.VersionStatus

    # ------------------------------------------------------------
    # 6. Plan aus Versionsstatus und Freigabe ableiten
    # ------------------------------------------------------------

    switch ($VersionComparison.VersionStatus) {

        'CURRENT' {
            $Result.UpdateRequired = $false
            $Result.UpdateApproved = $false
            $Result.PlanStatus = 'CURRENT'
            $Result.Reason = (
                "Die installierte iLO-Firmwareversion " +
                "'$($Result.InstalledNormalized)' entspricht der " +
                "Zielversion '$($Result.TargetNormalized)'."
            )
        }

        'UPDATE' {
            $Result.UpdateRequired = $true

            if ($AllowUpdate) {
                $Result.UpdateApproved = $true
                $Result.PlanStatus = 'APPROVED'
                $Result.Reason = (
                    "Ein Firmwareupdate von Version " +
                    "'$($Result.InstalledNormalized)' auf " +
                    "'$($Result.TargetNormalized)' ist erforderlich " +
                    'und administrativ freigegeben.'
                )
            }
            else {
                $Result.UpdateApproved = $false
                $Result.PlanStatus = 'NOT_APPROVED'
                $Result.Reason = (
                    "Ein Firmwareupdate von Version " +
                    "'$($Result.InstalledNormalized)' auf " +
                    "'$($Result.TargetNormalized)' ist erforderlich, " +
                    'aber AllowUpdate ist nicht aktiviert.'
                )
            }
        }

        'NEWER_THAN_TARGET' {
            $Result.UpdateRequired = $false
            $Result.UpdateApproved = $false
            $Result.PlanStatus = 'NEWER_THAN_TARGET'
            $Result.Reason = (
                "Die installierte iLO-Firmwareversion " +
                "'$($Result.InstalledNormalized)' ist neuer als die " +
                "Zielversion '$($Result.TargetNormalized)'. " +
                'Es wird kein Downgrade geplant.'
            )
        }

        default {
            $Result.UpdateRequired = $false
            $Result.UpdateApproved = $false
            $Result.PlanStatus = 'ERROR'
            $Result.Reason = (
                "Unbekannter Versionsstatus " +
                "'$($VersionComparison.VersionStatus)'."
            )
        }
    }

    # ------------------------------------------------------------
    # 7. Ergebnis zurückgeben
    # ------------------------------------------------------------

    return [PSCustomObject]$Result
}