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
        - semantischen Versionsvergleich
        - administrative Freigabe über AllowUpdate

        Die Funktion führt keine Änderung am iLO durch.

        Mögliche PlanStatus-Werte:

        APPROVED
            Update ist erforderlich, kompatibel und über
            AllowUpdate freigegeben.

        NOT_APPROVED
            Update ist erforderlich und kompatibel, aber nicht
            über AllowUpdate freigegeben.

        CURRENT
            Installierte Version entspricht der Zielversion.

        NEWER_THAN_TARGET
            Installierte Version ist neuer als die Zielversion.
            Es wird kein Downgrade geplant.

        INCOMPATIBLE
            Firmware-Target ist mit dem erkannten iLO nicht kompatibel
            oder erfüllt die technischen Voraussetzungen nicht.

        ERROR
            Der Plan konnte aufgrund fehlerhafter oder unvollständiger
            Eingangsdaten nicht erstellt werden.

    .PARAMETER Hostname
        Hostname oder Bezeichner des Servers.

    .PARAMETER ManagerModel
        Erkannte iLO-Generation.

        Beispiel:
        iLO 5

    .PARAMETER InstalledVersion
        Installierte iLO-Firmwareversion.

        Beispiel:
        3.22 Sep 21 2026

    .PARAMETER Target
        Von Import-iLOFirmwareTarget erzeugtes Target-Objekt.

    .PARAMETER AllowUpdate
        Administrative Update-Freigabe aus der Serverkonfiguration.

        Diese Freigabe wird unabhängig vom technischen Updatebedarf
        bewertet.

    .EXAMPLE
        $Plan = Get-iLOUpdatePlan `
            -Hostname "ilo-longshot.opti-net.at" `
            -ManagerModel $FirmwareInfo.ManagerModel `
            -InstalledVersion $FirmwareInfo.iLOFirmwareVersion `
            -Target $Targets[0] `
            -AllowUpdate $false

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
        throw "Der Hostname für den Update-Plan darf nicht leer sein."
    }

    if ([string]::IsNullOrWhiteSpace($ManagerModel)) {
        throw "Das erkannte iLO ManagerModel darf nicht leer sein."
    }

    if ([string]::IsNullOrWhiteSpace($InstalledVersion)) {
        throw "Die installierte iLO-Firmwareversion darf nicht leer sein."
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
    $FirmwareSHA256 = $null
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

    if ($Target.PSObject.Properties.Name -contains 'FirmwareSHA256') {
        $FirmwareSHA256 = [string]$Target.FirmwareSHA256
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
        Hostname               = $Hostname
        ManagerModel           = $ManagerModel
        InstalledVersion       = $InstalledVersion
        InstalledNormalized    = $null
        TargetGeneration       = $TargetGeneration
        TargetVersion          = $TargetVersion
        TargetNormalized       = $null
        FirmwareFile           = $FirmwareFile
        FirmwarePath           = $FirmwarePath
        FirmwareSHA256         = $FirmwareSHA256
        TargetEnabled          = $TargetEnabled
        FirmwareExists         = $FirmwareExists
        Compatible             = $false
        CompatibilityStatus    = $null
        VersionComparison      = $null
        VersionStatus          = $null
        UpdateRequired         = $false
        AllowUpdate            = $AllowUpdate
        UpdateApproved         = $false
        PlanStatus             = $null
        Reason                 = $null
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
            "Firmware-Kompatibilität konnte nicht geprüft werden: " +
            $_.Exception.Message
        )

        return [PSCustomObject]$Result
    }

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
            "Firmwareversionen konnten nicht verglichen werden: " +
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
                    "und administrativ freigegeben."
                )
            }
            else {
                $Result.UpdateApproved = $false
                $Result.PlanStatus = 'NOT_APPROVED'
                $Result.Reason = (
                    "Ein Firmwareupdate von Version " +
                    "'$($Result.InstalledNormalized)' auf " +
                    "'$($Result.TargetNormalized)' ist erforderlich, " +
                    "aber AllowUpdate ist nicht aktiviert."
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
                "Es wird kein Downgrade geplant."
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