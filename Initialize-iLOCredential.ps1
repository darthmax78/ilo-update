#Requires -Version 7.0

[CmdletBinding()]
param()

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$ConfigDirectory = Join-Path -Path $PSScriptRoot -ChildPath 'config'
$CredentialPath  = Join-Path -Path $ConfigDirectory -ChildPath 'ilo-credential.xml'

Write-Host ''
Write-Host 'HPE iLO Credential Setup' -ForegroundColor Cyan
Write-Host '========================' -ForegroundColor Cyan
Write-Host ''

if (-not (Test-Path -LiteralPath $ConfigDirectory)) {
    New-Item `
        -ItemType Directory `
        -Path $ConfigDirectory `
        -Force | Out-Null
}

if (Test-Path -LiteralPath $CredentialPath) {
    Write-Warning "Eine Credential-Datei existiert bereits:"
    Write-Host "  $CredentialPath"
    Write-Host ''

    $Overwrite = Read-Host 'Credential-Datei überschreiben? (J/N)'

    if ($Overwrite -notin @('J', 'j')) {
        Write-Host ''
        Write-Host 'Vorgang abgebrochen. Bestehende Datei wurde nicht verändert.' `
            -ForegroundColor Yellow
        exit 0
    }
}

Write-Host 'Bitte die Zugangsdaten für HPE iLO eingeben.'
Write-Host ''

$Credential = Get-Credential -Message 'HPE iLO Credentials'

if ($null -eq $Credential) {
    throw 'Es wurden keine Credentials angegeben.'
}

if ([string]::IsNullOrWhiteSpace($Credential.UserName)) {
    throw 'Der Benutzername darf nicht leer sein.'
}

$Credential | Export-Clixml -LiteralPath $CredentialPath

if (-not (Test-Path -LiteralPath $CredentialPath)) {
    throw 'Die Credential-Datei konnte nicht erstellt werden.'
}

Write-Host ''
Write-Host 'Credential wurde erfolgreich gespeichert:' -ForegroundColor Green
Write-Host "  $CredentialPath"
Write-Host ''
Write-Host "Benutzer: $($Credential.UserName)"
Write-Host ''
Write-Host 'WICHTIG: Die Credential-Datei darf nicht in Git eingecheckt werden.' `
    -ForegroundColor Yellow