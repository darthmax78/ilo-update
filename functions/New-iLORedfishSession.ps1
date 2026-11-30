#Requires -Version 7.0

function New-iLORedfishSession {

    <#
    .SYNOPSIS
        Erstellt eine authentifizierte Redfish-Session auf einem HPE iLO.

    .DESCRIPTION
        Erstellt über den standardisierten Redfish SessionService eine
        authentifizierte Session.

        Der Redfish SessionService erwartet einen POST mit Benutzername
        und Kennwort. Bei Erfolg liefert der Controller:

        - HTTP 201 Created
        - X-Auth-Token
        - Location der Session-Ressource

        Der zurückgegebene X-Auth-Token ist vertraulich und darf weder
        ausgegeben noch protokolliert werden.

        Die Session muss nach Verwendung mit
        Remove-iLORedfishSession entfernt werden.

        Die Funktion unterstützt ShouldProcess:

        -WhatIf
            Führt keinen POST aus und erzeugt keine Session.

        -Confirm
            Fordert vor dem Erstellen der Session eine Bestätigung an.

    .PARAMETER Address
        Hostname oder IP-Adresse des HPE iLO.

        Beispiele:

        ilo-server01.example.local
        192.168.1.101

    .PARAMETER Credential
        PSCredential für die Anmeldung am HPE iLO.

    .PARAMETER SessionCollectionUri
        URI der Redfish Session Collection.

        Standard:

        /redfish/v1/SessionService/Sessions/

    .PARAMETER TimeoutSec
        Maximale Wartezeit für die Session-Erstellung in Sekunden.

        Standard:

        30 Sekunden

    .PARAMETER SkipCertificateCheck
        Überspringt bei Bedarf die TLS-Zertifikatsprüfung.

    .EXAMPLE
        $Session = New-iLORedfishSession `
            -Address "ilo-beta-mountain.opti-net.at" `
            -Credential $Credential `
            -SkipCertificateCheck `
            -WhatIf

    .EXAMPLE
        $Session = New-iLORedfishSession `
            -Address "ilo-beta-mountain.opti-net.at" `
            -Credential $Credential `
            -SkipCertificateCheck `
            -Confirm

    .OUTPUTS
        PSCustomObject

        Eigenschaften:

        - Address
        - BaseUri
        - SessionCollectionUri
        - SessionUri
        - SessionLocationHeader
        - Token
        - TokenPresent
        - Created
        - CreatedAt
        - StatusCode
        - StatusDescription
        - WhatIf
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

        [Parameter()]
        [ValidateNotNullOrEmpty()]
        [string]$SessionCollectionUri = '/redfish/v1/SessionService/Sessions/',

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
        throw 'Für die Redfish-Session wurde keine iLO-Adresse angegeben.'
    }

    if ([string]::IsNullOrWhiteSpace($SessionCollectionUri)) {
        throw 'Die URI der Redfish Session Collection darf nicht leer sein.'
    }

    $Address = $Address.Trim()
    $SessionCollectionUri = $SessionCollectionUri.Trim()

    if ([string]::IsNullOrWhiteSpace($Credential.UserName)) {
        throw 'Das angegebene Credential enthält keinen Benutzernamen.'
    }

    if ($null -eq $Credential.Password) {
        throw 'Das angegebene Credential enthält kein Kennwort.'
    }

    # ------------------------------------------------------------
    # 2. Adresse und Basis-URI normalisieren
    # ------------------------------------------------------------

    $NormalizedAddress = $Address

    if ($NormalizedAddress -match '^https?://') {

        try {
            $AddressUri = [System.Uri]$NormalizedAddress
        }
        catch {
            throw "Die angegebene iLO-Adresse ist ungültig: $Address"
        }

        if ($AddressUri.Scheme -ne 'https') {
            throw 'Redfish-Sessions dürfen ausschließlich über HTTPS erstellt werden.'
        }

        if ([string]::IsNullOrWhiteSpace($AddressUri.Authority)) {
            throw "Aus der iLO-Adresse konnte kein gültiger Host ermittelt werden: $Address"
        }

        $BaseUri = "https://$($AddressUri.Authority)"
        $NormalizedAddress = $AddressUri.Authority
    }
    else {
        $NormalizedAddress = $NormalizedAddress.TrimEnd('/')
        $BaseUri = "https://$NormalizedAddress"
    }

    if (-not $SessionCollectionUri.StartsWith('/')) {
        $SessionCollectionUri = "/$SessionCollectionUri"
    }

    $SessionRequestUri = (
        $BaseUri.TrimEnd('/') +
        '/' +
        $SessionCollectionUri.TrimStart('/')
    )

    # ------------------------------------------------------------
    # 3. WhatIf-/ShouldProcess-Ergebnis vorbereiten
    # ------------------------------------------------------------

    $ActionDescription = (
        'Authentifizierte Redfish-Session über ' +
        "'$SessionCollectionUri' erstellen"
    )

    if (
        -not $PSCmdlet.ShouldProcess(
            $NormalizedAddress,
            $ActionDescription
        )
    ) {
        return [PSCustomObject]@{
            PSTypeName            = 'iLO.RedfishSession'
            Address               = $NormalizedAddress
            BaseUri               = $BaseUri
            SessionCollectionUri   = $SessionCollectionUri
            SessionUri             = $null
            SessionLocationHeader  = $null
            Token                  = $null
            TokenPresent           = $false
            Created                = $false
            CreatedAt              = $null
            StatusCode             = $null
            StatusDescription      = $null
            WhatIf                 = $true
        }
    }

    # ------------------------------------------------------------
    # 4. Request-Body vorbereiten
    # ------------------------------------------------------------

    $PlainTextPassword = $null
    $RequestBody = $null
    $Response = $null

    try {
        $PlainTextPassword = $Credential.GetNetworkCredential().Password

        if ([string]::IsNullOrWhiteSpace($PlainTextPassword)) {
            throw 'Das angegebene Credential enthält ein leeres Kennwort.'
        }

        $RequestPayload = [ordered]@{
            UserName = $Credential.UserName
            Password = $PlainTextPassword
        }

        $RequestBody = $RequestPayload |
            ConvertTo-Json `
                -Depth 3 `
                -Compress

        # --------------------------------------------------------
        # 5. Request-Parameter vorbereiten
        # --------------------------------------------------------

        $RequestParameters = @{
            Uri                = $SessionRequestUri
            Method             = 'Post'
            ContentType        = 'application/json'
            Body               = $RequestBody
            TimeoutSec         = $TimeoutSec
            ErrorAction        = 'Stop'
            SkipHttpErrorCheck = $true
        }

        if ($SkipCertificateCheck) {
            $RequestParameters['SkipCertificateCheck'] = $true
        }

        Write-Verbose (
            "Erstelle Redfish-Session auf '$NormalizedAddress' " +
            "über '$SessionCollectionUri'."
        )

        # Benutzername, Kennwort, Request-Body und späterer Token
        # werden bewusst nicht per Verbose ausgegeben.

        $Response = Invoke-WebRequest @RequestParameters
    }
    catch {
        throw (
            "Redfish-Session konnte auf '$NormalizedAddress' " +
            "nicht erstellt age)"
        )
    }
    finally {
        # Referenzen auf Klartextdaten so früh wie möglich entfernen.
        $PlainTextPassword = $null
        $RequestBody = $null
        $RequestPayload = $null
    }

    # ------------------------------------------------------------
    # 6. HTTP-Status prüfen
    # ------------------------------------------------------------

    $StatusCode = [int]$Response.StatusCode
    $StatusDescription = [string]$Response.StatusDescription

    if ($StatusCode -ne 201) {

        $ResponseError = $null

        if (-not [STRING]::IsNullOrWhiteSpace($Response.Content)) {

            try {
                $ErrorObject = $Response.Content |
                    ConvertFrom-Json `
                        -ErrorAction Stop

                if (
                    $ErrorObject.PSObject.Properties.Name -contains 'error' -and
                    $null -ne $ErrorObject.error
                ) {
                    if (
                        $ErrorObject.error.PSObject.Properties.Name -contains 'message'
                    ) {
                        $ResponseError = [string]$ErrorObject.error.message
                    }
                }
            }
            catch {
                # Antwortinhalt kann nicht zuverlässig als JSON gelesen werden.
                # Der Inhalt wird wegen möglicher sensitiver Daten nicht ausgegeben.
            }
        }

        if ([STRING]::IsNullOrWhiteSpace($ResponseError)) {
            $ResponseError = 'Keine sichere Redfish-Fehlermeldung verfügbar.'
        }

        throw (
            "Redfish-Session konnte auf '$NormalizedAddress' nicht " +
            "erstellt werden. HTTP $StatusCode $StatusDescription. " +
            $ResponseError
        )
    }

    # ------------------------------------------------------------
    # 7. X-Auth-Token sicher auslesen
    # ------------------------------------------------------------

    $Token = $null

    if ($Response.Headers.ContainsKey('X-Auth-Token')) {
        $TokenHeader = $Response.Headers['X-Auth-Token']

        if ($TokenHeader -is [System.Array]) {
            $Token = [string]$TokenHeader[0]
        }
        else {
            $Token = [string]$TokenHeader
        }
    }

    if ([STRING]::IsNullOrWhiteSpace($Token)) {
        throw (
            "Die Redfish-Session wurde mit HTTP 201 erstellt, " +
            "aber der Header 'X-Auth-Token' fehlt."
        )
    }

    $Token = $Token.Trim()

    # ------------------------------------------------------------
    # 8. Location-Header auslesen
    # ------------------------------------------------------------

    $SessionLocationHeader = $null

    if ($Response.Headers.ContainsKey('Location')) {
        $LocationHeader = $Response.Headers['Location']

        if ($LocationHeader -is [System.Array]) {
            $SessionLocationHeader = [string]$LocationHeader[0]
        }
        else {
            $SessionLocationHeader = [string]$LocationHeader
        }
    }

    if ([STRING]::IsNullOrWhiteSpace($SessionLocationHeader)) {
        throw (
            "Die Redfish-Session wurde mit HTTP 201 erstellt, " +
            "aber der Header 'Location' fehlt. " +
            'Die Session könnte nicht zuverlässig gelöscht werden.'
        )
    }

    $SessionLocationHeader = $SessionLocationHeader.Trim()

    # ------------------------------------------------------------
    # 9. Session-URI normalisieren
    # ------------------------------------------------------------

    $SessionUri = $SessionLocationHeader

    if ($SessionUri -match '^https?://') {

        try {
            $AbsoluteSessionUri = [System.Uri]$SessionUri
        }
        catch {
            throw (
                "Der Location-Header enthält keine gültige URI: " +
                "'$SessionLocationHeader'."
            )
        }

        if (
            -not $AbsoluteSessionUri.Authority.Equals(
                $NormalizedAddress,
                [System.StringComparison]::OrdinalIgnoreCase
            )
        ) {
            throw (
                "Der Location-Header verweist auf einen anderen Host: " +
                "'$SessionLocationHeader'."
            )
        }

        $SessionUri = $AbsoluteSessionUri.PathAndQuery
    }

    if (-not $SessionUri.StartsWith('/')) {
        $SessionUri = "/$SessionUri"
    }

    # ------------------------------------------------------------
    # 10. Ergebnis zurückgeben
    # ------------------------------------------------------------

    $CreatedAt = Get-Date

    Write-Verbose (
        "Redfish-Session auf '$NormalizedAddress' erfolgreich erstellt. " +
        "Session-Ressource: '$SessionUri'."
    )

    # Der Token wird absichtlich nicht ausgegeben.

    return [PSCustomObject]@{
        PSTypeName            = 'iLO.RedfishSession'
        Address               = $NormalizedAddress
        BaseUri               = $BaseUri
        SessionCollectionUri   = $SessionCollectionUri
        SessionUri             = $SessionUri
        SessionLocationHeader  = $SessionLocationHeader
        Token                  = $Token
        TokenPresent           = $true
        Created                = $true
        CreatedAt              = $CreatedAt
        StatusCode             = $StatusCode
        StatusDescription      = $StatusDescription
        WhatIf                 = $false
    }
}