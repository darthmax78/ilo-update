#Requires -Version 7.0

function Remove-iLORedfishSession {

    <#
    .SYNOPSIS
        Entfernt eine zuvor erzeugte Redfish-Session von einem HPE iLO.

    .DESCRIPTION
        Löscht ausschließlich die übergebene Redfish-Session über
        deren SessionUri.

        Erwartet wird ein Sessionobjekt aus:

        New-iLORedfishSession.ps1

        Die Funktion verwendet den gespeicherten X-Auth-Token zur
        Authentifizierung des DELETE-Requests.

        Die Funktion unterstützt:

        -WhatIf
        -Confirm

        Der X-Auth-Token wird weder auf der Konsole noch per Verbose
        ausgegeben.

    .PARAMETER Session
        Sessionobjekt aus New-iLORedfishSession.

        Erwartete Eigenschaften:

        - Address
        - BaseUri
        - SessionUri
        - Token
        - TokenPresent
        - Created

    .PARAMETER TimeoutSec
        Maximale Wartezeit für das Löschen der Session.

        Standard:
        30 Sekunden

    .PARAMETER SkipCertificateCheck
        Überspringt bei Bedarf die TLS-Zertifikatsprüfung.

    .EXAMPLE
        Remove-iLORedfishSession `
            -Session $Session `
            -SkipCertificateCheck `
            -WhatIf

    .EXAMPLE
        Remove-iLORedfishSession `
            -Session $Session `
            -SkipCertificateCheck `
            -Confirm:$false

    .OUTPUTS
        PSCustomObject

        Eigenschaften:

        - Address
        - SessionUri
        - DeleteAttempted
        - Removed
        - StatusCode
        - StatusDescription
        - RemovedAt
        - WhatIf
        - Error
    #>

    [CmdletBinding(
        SupportsShouldProcess,
        ConfirmImpact = 'High'
    )]
    param (
        [Parameter(Mandatory)]
        [ValidateNotNull()]
        [PSObject]$Session,

        [Parameter()]
        [ValidateRange(1, 300)]
        [int]$TimeoutSec = 30,

        [Parameter()]
        [switch]$SkipCertificateCheck
    )

    Set-StrictMode -Version Latest

    # ------------------------------------------------------------
    # 1. Erforderliche Session-Eigenschaften prüfen
    # ------------------------------------------------------------

    $RequiredSessionProperties = @(
        'Address'
        'BaseUri'
        'SessionUri'
        'Token'
        'TokenPresent'
        'Created'
    )

    foreach ($PropertyName in $RequiredSessionProperties) {

        if ($Session.PSObject.Properties.Name -notcontains $PropertyName) {
            throw "Dem Sessionobjekt fehlt die erforderliche Eigenschaft '$PropertyName'."
        }
    }

    # ------------------------------------------------------------
    # 2. Session-Werte übernehmen
    # ------------------------------------------------------------

    $Address = [string]$Session.Address
    $BaseUri = [string]$Session.BaseUri
    $SessionUri = [string]$Session.SessionUri
    $Token = [string]$Session.Token
    $TokenPresent = [bool]$Session.TokenPresent
    $Created = [bool]$Session.Created

    # ------------------------------------------------------------
    # 3. Grundlegende Session-Prüfungen
    # ------------------------------------------------------------

    if ([string]::IsNullOrWhiteSpace($Address)) {
        throw 'Das Sessionobjekt enthält keine gültige iLO-Adresse.'
    }

    if ([string]::IsNullOrWhiteSpace($BaseUri)) {
        throw 'Das Sessionobjekt enthält keine gültige BaseUri.'
    }

    $Address = $Address.Trim()
    $BaseUri = $BaseUri.Trim()

    if (-not $Created) {
        throw (
            "Die übergebene Session für '$Address' wurde nicht als " +
            'erfolgreich erstellt markiert.'
        )
    }

    if (-not $TokenPresent) {
        throw (
            "Die übergebene Session für '$Address' enthält laut " +
            'Sessionstatus keinen Authentifizierungstoken.'
        )
    }

    if ([string]::IsNullOrWhiteSpace($Token)) {
        throw (
            "Die übergebene Session für '$Address' enthält keinen " +
            'verwendbaren X-Auth-Token.'
        )
    }

    $Token = $Token.Trim()

    if ([string]::IsNullOrWhiteSpace($SessionUri)) {
        throw (
            "Die übergebene Session für '$Address' enthält keine SessionUri."
        )
    }

    $SessionUri = $SessionUri.Trim()

    # ------------------------------------------------------------
    # 4. HTTPS-Basis-URI validieren
    # ------------------------------------------------------------

    try {
        $ParsedBaseUri = [System.Uri]$BaseUri
    }
    catch {
        throw "Die BaseUri der Session ist ungültig: '$BaseUri'."
    }

    if ($ParsedBaseUri.Scheme -ne 'https') {
        throw 'Redfish-Sessions dürfen ausschließlich über HTTPS entfernt werden.'
    }

    if ([string]::IsNullOrWhiteSpace($ParsedBaseUri.Authority)) {
        throw "Aus der BaseUri konnte kein gültiger Host ermittelt werden: '$BaseUri'."
    }

    # ------------------------------------------------------------
    # 5. SessionUri validieren und normalisieren
    # ------------------------------------------------------------

    if ($SessionUri -match '^https?://') {

        try {
            $AbsoluteSessionUri = [System.Uri]$SessionUri
        }
        catch {
            throw "Die SessionUri ist ungültig: '$SessionUri'."
        }

        if ($AbsoluteSessionUri.Scheme -ne 'https') {
            throw 'Eine absolute SessionUri muss HTTPS verwenden.'
        }

        if (
            -not $AbsoluteSessionUri.Authority.Equals(
                $ParsedBaseUri.Authority,
                [System.StringComparison]::OrdinalIgnoreCase
            )
        ) {
            throw (
                "Die SessionUri verweist auf einen anderen Host als " +
                "die BaseUri. BaseUri='$($ParsedBaseUri.Authority)', " +
                "SessionUri='$($AbsoluteSessionUri.Authority)'."
            )
        }

        $DeleteUri = $AbsoluteSessionUri.AbsoluteUri
        $NormalizedSessionUri = $AbsoluteSessionUri.PathAndQuery
    }
    else {

        if (-not $SessionUri.StartsWith('/')) {
            $SessionUri = "/$SessionUri"
        }

        $NormalizedSessionUri = $SessionUri

        $DeleteUri = (
            $BaseUri.TrimEnd('/') +
            '/' +
            $SessionUri.TrimStart('/')
        )
    }

    # ------------------------------------------------------------
    # 6. Zusätzliche Sicherheitsprüfung des Sessionpfads
    # ------------------------------------------------------------

    if (
        -not $NormalizedSessionUri.StartsWith(
            '/redfish/v1/SessionService/Sessions/',
            [System.StringComparison]::OrdinalIgnoreCase
        )
    ) {
        throw (
            "Die SessionUri '$NormalizedSessionUri' liegt nicht unter " +
            "'/redfish/v1/SessionService/Sessions/'. " +
            'Der DELETE-Request wird blockiert.'
        )
    }

    # Die Collection selbst darf niemals gelöscht werden.
    if (
        $NormalizedSessionUri.TrimEnd('/').Equals(
            '/redfish/v1/SessionService/Sessions',
            [System.StringComparison]::OrdinalIgnoreCase
        )
    ) {
        throw (
            'Die SessionUri verweist auf die Session Collection und nicht ' +
            'auf eine einzelne Session. Der DELETE-Request wird blockiert.'
        )
    }

    # ------------------------------------------------------------
    # 7. ShouldProcess / WhatIf
    # ------------------------------------------------------------

    $ActionDescription = (
        "Redfish-Session '$NormalizedSessionUri' entfernen"
    )

    if (
        -not $PSCmdlet.ShouldProcess(
            $Address,
            $ActionDescription
        )
    ) {
        return [PSCustomObject]@{
            PSTypeName        = 'iLO.RedfishSessionRemoval'
            Address           = $Address
            SessionUri        = $NormalizedSessionUri
            DeleteAttempted   = $false
            Removed           = $false
            StatusCode        = $null
            StatusDescription = $null
            RemovedAt         = $null
            WhatIf            = $true
            Error             = $null
        }
    }

    # ------------------------------------------------------------
    # 8. DELETE-Request vorbereiten
    # ------------------------------------------------------------

    $Headers = @{
        'X-Auth-Token' = $Token
        'OData-Version' = '4.0'
    }

    $RequestParameters = @{
        Uri                = $DeleteUri
        Method             = 'Delete'
        Headers            = $Headers
        TimeoutSec         = $TimeoutSec
        ErrorAction        = 'Stop'
        SkipHttpErrorCheck = $true
    }

    if ($SkipCertificateCheck) {
        $RequestParameters['SkipCertificateCheck'] = $true
    }

    # ------------------------------------------------------------
    # 9. Session löschen
    # ------------------------------------------------------------

    $Response = $null

    Write-Verbose (
        "Entferne Redfish-Session '$NormalizedSessionUri' " +
        "von '$Address'."
    )

    try {
        $Response = Invoke-WebRequest @RequestParameters
    }
    catch {

        return [PSCustomObject]@{
            PSTypeName        = 'iLO.RedfishSessionRemoval'
            Address           = $Address
            SessionUri        = $NormalizedSessionUri
            DeleteAttempted   = $true
            Removed           = $false
            StatusCode        = $null
            StatusDescription = $null
            RemovedAt         = $null
            WhatIf            = $false
            Error             = (
                "DELETE der Redfish-Session ist fehlgeschlagen: " +
                $_.Exception.Message
            )
        }
    }
    finally {
        # Lokale Tokenreferenz nach dem Request entfernen.
        $Token = $null
        $Headers = $null
    }

    # ------------------------------------------------------------
    # 10. HTTP-Status auswerten
    # ------------------------------------------------------------

    $StatusCode = [int]$Response.StatusCode
    $StatusDescription = [string]$Response.StatusDescription

    # Erfolgreiches DELETE kann je nach Implementierung
    # 200 OK oder 204 No Content liefern.
    $SuccessfulDeleteCodes = @(
        200
        204
    )

    if ($StatusCode -notin $SuccessfulDeleteCodes) {

        return [PSCustomObject]@{
            PSTypeName        = 'iLO.RedfishSessionRemoval'
            Address           = $Address
            SessionUri        = $NormalizedSessionUri
            DeleteAttempted   = $true
            Removed           = $false
            StatusCode        = $StatusCode
            StatusDescription = $StatusDescription
            RemovedAt         = $null
            WhatIf            = $false
            Error             = (
                "Redfish-Session konnte nicht entfernt werden. " +
                "HTTP $StatusCode $StatusDescription."
            )
        }
    }

    # ------------------------------------------------------------
    # 11. Erfolgreiches Ergebnis
    # ------------------------------------------------------------

    $RemovedAt = Get-Date

    Write-Verbose (
        "Redfish-Session '$NormalizedSessionUri' auf '$Address' " +
        'erfolgreich entfernt.'
    )

    return [PSCustomObject]@{
        PSTypeName        = 'iLO.RedfishSessionRemoval'
        Address           = $Address
        SessionUri        = $NormalizedSessionUri
        DeleteAttempted   = $true
        Removed           = $true
        StatusCode        = $StatusCode
        StatusDescription = $StatusDescription
        RemovedAt         = $RemovedAt
        WhatIf            = $false
        Error             = $null
    }
}