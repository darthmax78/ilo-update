# HPE iLO Update

PowerShell-basiertes Werkzeug zur zentralen Inventarisierung, Prüfung, Planung und kontrollierten Aktualisierung der iLO-Firmware auf mehreren HPE ProLiant Servern.

Das Projekt verfolgt einen kontrollierten und modularen Ansatz. Komplexere Funktionen werden getrennt entwickelt, einzeln getestet und anschließend in das Hauptskript integriert.

> **Aktueller Entwicklungsstand: v0.3.0 - Single Server Update**
>
> v0.1.0 Discovery ist abgeschlossen und als Git-Tag sowie GitHub Release verfügbar.
>
> v0.2.0 Planning ist abgeschlossen und als Git-Tag sowie GitHub Release verfügbar.
>
> v0.3.0 entwickelt erstmals bewusst schreibende Firmwarefunktionen. Der RepositoryOnly-Upload für den getesteten iLO-5-Raw-BIN-Pfad ist real bestätigt. Die eigentliche Firmwareinstallation ist noch nicht freigegeben.

---

## Ziel des Projekts

Das Projekt soll die Verwaltung und Aktualisierung mehrerer HPE iLO Management Controller über PowerShell vereinfachen und gleichzeitig einen kontrollierten, nachvollziehbaren Workflow ermöglichen.

Der Gesamtprozess:

1. Server aus einer zentralen CSV-Datei einlesen
2. Konfiguration validieren
3. Credentials sicher lokal laden
4. Redfish-Erreichbarkeit prüfen
5. Serverinformationen ermitteln
6. iLO- und Firmwareinformationen ermitteln
7. Firmware-Zieldefinition laden
8. Firmwarepaket und offiziellen HPE SHA-256 prüfen
9. Firmware-Kompatibilität prüfen
10. Installierte Firmware mit der Zielversion vergleichen
11. Update-Plan erzeugen
12. Administrative Freigabe über `AllowUpdate` getrennt bewerten
13. Update-PreCheck durchführen
14. HPE FWPKG lokal analysieren
15. Tatsächliches Firmware-Image aus `payload.json` bestimmen
16. Firmware-Image kontrolliert exportieren und erneut verifizieren
17. HPE-konforme Uploadstrategie bestimmen
18. Firmware auf genau ein explizit freigegebenes iLO in das Component Repository übertragen
19. Repository-Komponente und unveränderte Update Task Queue verifizieren
20. Firmwareupdate kontrolliert starten
21. Firmwareupdate überwachen
22. Wiedererreichbarkeit des iLO prüfen
23. Installierte Firmwareversion erneut auslesen
24. Update-Ergebnis verifizieren und protokollieren
25. Erst in einer späteren Version mehrere Server sequenziell aktualisieren

---

## Entwicklungsprinzip

```text
v0.1.0
Discovery
Read-only
    |
    v
v0.2.0
Planning
Read-only
    |
    v
v0.3.0
Single Server Update
Schreibend
    |
    v
v0.4.0
Rollout
Schreibend
```

Vor der ersten Firmwareinstallation existiert damit ein getesteter Discovery-, Planning-, PreCheck-, Paketvalidierungs- und RepositoryOnly-Unterbau.

v0.3.0 beschränkt schreibende Operationen bewusst auf einen einzelnen, explizit ausgewählten Server.

---

## Architektur

Das Projekt verwendet ein schlankes Hauptskript:

```text
Update-HPEiLOFirmware.ps1
```

Komplexere Aufgaben liegen in einzelnen PowerShell-Funktionen im Verzeichnis `functions`.

Vorteile:

- überschaubare Funktionen
- nachvollziehbare Änderungen
- isolierbare Fehler
- einfachere Tests
- klare Trennung zwischen Discovery, Planning und Update
- kontrollierte Erweiterung der Redfish-Funktionen
- getrennte Bewertung von Updatebedarf und administrativer Freigabe
- Sicherheitsprüfung unmittelbar vor jeder schreibenden Operation
- Trennung zwischen HPE Firmware Package und tatsächlichem Firmware-Image
- getrennte Funktionen für Capability Discovery, Sessionhandling, Upload, Überwachung und Verifikation
- fail-closed Verhalten bei nicht eindeutig bestätigten Voraussetzungen

---

## Projektstruktur

```text
ilo-update\
│
├── README.md
├── INSTALL.md
├── .gitignore
├── Test-iLOFirmwareMultipart.ps1
│
├── docs\
│   └── HPE-Reference-Analysis.md
│
├── Update-HPEiLOFirmware.ps1
├── Initialize-iLOCredential.ps1
│
├── config\
│   ├── ilo-hosts.example.csv
│   ├── ilo-hosts.csv
│   ├── ilo-firmware-targets.example.csv
│   ├── ilo-firmware-targets.csv
│   └── ilo-credential.xml
│
├── functions\
│   ├── Import-iLOConfiguration.ps1
│   ├── Import-iLOCredential.ps1
│   ├── Invoke-iLORedfishRequest.ps1
│   ├── Test-iLOConnection.ps1
│   ├── Get-iLOSystemInfo.ps1
│   ├── Get-iLOFirmwareInfo.ps1
│   ├── Write-iLOLog.ps1
│   ├── Import-iLOFirmwareTarget.ps1
│   ├── Compare-iLOFirmwareVersion.ps1
│   ├── Test-iLOFirmwareCompatibility.ps1
│   ├── Get-iLOUpdatePlan.ps1
│   ├── Test-iLOUpdatePreCheck.ps1
│   ├── Get-iLOUpdateCapabilities.ps1
│   ├── Wait-iLOUpdateServiceReady.ps1
│   ├── New-iLORedfishSession.ps1
│   ├── Remove-iLORedfishSession.ps1
│   ├── Read-iLOFirmwarePackage.ps1
│   ├── Export-iLOFirmwareImage.ps1
│   ├── Send-iLOFirmware.ps1
│   ├── Start-iLOFirmwareUpdate.ps1
│   ├── Wait-iLOFirmwareUpdate.ps1
│   └── Test-iLOFirmwareUpdateResult.ps1
│
├── firmware\
│   └── README.md
│
└── logs\
    └── .gitkeep
```

Die v0.3.0-Funktionen werden weiterhin schrittweise implementiert und getestet.

Produktive Serverlisten, Credentials, Firmwaredateien, lokale Firmware-Zieldefinitionen und Laufzeit-Logs werden nicht im Repository gespeichert.

---

## Voraussetzungen

- Windows
- PowerShell 7.x
- Git
- Visual Studio Code
- Microsoft PowerShell Extension für Visual Studio Code
- Netzwerkzugriff auf die iLO-Management-Schnittstellen
- HPE ProLiant Server mit Redfish-Unterstützung
- geeigneter iLO-Benutzer mit den für den jeweiligen Betriebsmodus erforderlichen Berechtigungen
- lokale HPE iLO Firmware
- offizieller Hersteller-SHA-256 der verwendeten Firmwaredatei

```powershell
$PSVersionTable.PSVersion
```

Das Projekt benötigt mindestens PowerShell 7.0.

---

## Serverkonfiguration

Produktive Serverliste:

```text
config\ilo-hosts.csv
```

Beispiel:

```csv
Hostname,IP,Enabled,AllowUpdate
ilo-server01,192.168.1.101,True,False
ilo-server02,192.168.1.102,True,False
```

Vorlage:

```text
config\ilo-hosts.example.csv
```

| Feld | Bedeutung |
|---|---|
| `Hostname` | Hostname des iLO Management Controllers |
| `IP` | Management-IP-Adresse |
| `Enabled` | Server wird vom Skript verarbeitet |
| `AllowUpdate` | Administrative Freigabe für einen Firmware-Update |

Für einen Firmware-Update müssen grundsätzlich gelten:

```text
Enabled=True
AllowUpdate=True
```

Standardmäßig gilt `AllowUpdate=False`. Die Aufnahme eines Servers in die CSV führt niemals automatisch zu einem Firmwareupdate.

---

## Firmware-Zielkonfiguration

Produktive lokale Datei:

```text
config\ilo-firmware-targets.csv
```

Vorlage:

```text
config\ilo-firmware-targets.example.csv
```

Aktuelle Struktur:

```csv
iLOGeneration,TargetVersion,FirmwareFile,ExpectedSHA256,Enabled
iLO 5,3.23,ilo5_323.fwpkg,OFFIZIELLER_HPE_SHA256,True
```

| Feld | Bedeutung |
|---|---|
| `iLOGeneration` | Ziel-iLO-Generation, zum Beispiel `iLO 5` |
| `TargetVersion` | gewünschte Firmware-Zielversion |
| `FirmwareFile` | lokales HPE Firmware Package |
| `ExpectedSHA256` | offizieller SHA-256 des HPE-Pakets |
| `Enabled` | Zieldefinition ist aktiviert |

`Import-iLOFirmwareTarget.ps1` prüft unter anderem:

- CSV-Struktur und Pflichtfelder
- iLO-Generation und Zielversion
- Firmwaredatei und `ExpectedSHA256`
- `Enabled`
- Dateiexistenz
- lokalen SHA-256
- Übereinstimmung mit dem Hersteller-Hash
- doppelte Zieldefinitionen

---

# HPE Firmware Package und Firmware-Image

Das verwendete Paket:

```text
ilo5_323.fwpkg
```

ist ein:

```text
PackageFormat : FWPKG-v2
PackageType   : ComboFirmware
```

und enthält unter anderem:

```text
ilo5_323.bin
ilo5_323.xml
payload.json
readme.txt
```

Das tatsächliche Firmware-Image ist:

```text
ilo5_323.bin
```

Die lokale Vertrauenskette:

```text
HPE Download / offizieller SHA-256
              |
              v
       ilo5_323.fwpkg
              |
              v
 PackageHashVerified=True
              |
              v
        payload.json
              |
              v
 iLO 5 / Version 3.23 / Targets
              |
              v
        ilo5_323.bin
              |
              v
      FirmwareImageSHA256
              |
              v
          Export
              |
              v
      ExportVerified=True
```

### Bestätigte Paketdaten

```text
PackageFile            : ilo5_323.fwpkg
PackageSizeBytes       : 33586973
PackageFormat          : FWPKG-v2
PackageType            : ComboFirmware
PackageHashVerified    : True
DetectedManagerModel   : iLO 5
DetectedVersion        : 3.23
TargetCount            : 3
FirmwareImageFile      : ilo5_323.bin
FirmwareImageSizeBytes : 33557086
FirmwareImageSHA256    : 352B752BA83564D4AE86DBC5A798EC3C0D41E9BBD3E2011657C491D060955A72
FirmwareType           : Firmware
DirectFlashOk          : True
UefiFlashable          : True
PLDMImage              : False
ResetRequired          : False
ServerPowerOff         : False
SysPowerON             : False
DelayAfterInstallSec   : 120
InstallDurationSec     : 600
ValidationErrorCount   : 0
WarningCount           : 0
Valid                  : True
```

---

# HPE-Referenzanalyse und Uploadstrategie

Die HPE-Referenzimplementierungen `FwpkgCommand.py` und `UploadComponentCommand.py` wurden untersucht.

Für unser konkretes Raw-BIN ohne separate `.compsig` ist die entscheidende Erkenntnis:

```text
Raw BIN ohne .compsig
        |
        v
keine automatische 32-MiB-Fragmentierung
        |
        v
vollständige Datei
Section = 0
```

Die frühere Annahme

```text
BIN > 32 MiB -> immer fragmentieren
```

war für diesen Pfad falsch und führte dazu, dass nur die ersten 32 MiB eines 33.557.086-Byte-Images übertragen wurden. iLO quittierte die unvollständige Firmware anschließend mit `iLO.2.25.UpdateInvalidFile`.

## Upload-Entscheidungsmatrix

| Szenario | Strategie | Status |
|---|---|---|
| Raw-BIN ohne separate `.compsig` | `RAW_BIN_SINGLE` | **Real bestätigt** |
| Signierte Komponente <= 32 MiB | `SIGNED_COMPONENT_SINGLE` | Noch separat zu testen |
| Signierte Komponente > 32 MiB | `SIGNED_COMPONENT_CHUNKED` | Noch separat zu testen |
| FWPKG-v2 Direct Upload | `FWPKG_V2_DIRECT` | Erkannt, noch nicht für produktiven Upload freigegeben |

Für `RAW_BIN_SINGLE` gilt:

```text
FirmwareFile  : ilo5_323.bin
SizeBytes     : 33557086
ChunkedUpload : False
SectionCount  : 1
Section       : 0
```

Der HPE-konforme Parameter-Payload:

```json
{
  "UpdateRepository": true,
  "UpdateTarget": false,
  "ETag": "<client-generated>",
  "Section": 0,
  "UpdateRecoverySet": false,
  "TPMOverride": false
}
```

Die ausführliche Analyse befindet sich unter:

```text
docs\HPE-Reference-Analysis.md
```

---

## Credentials

Credentials werden nicht in Quellcode, CSV, Git oder GitHub gespeichert.

```text
config\ilo-credential.xml
```

Erzeugung:

```powershell
.\Initialize-iLOCredential.ps1
```

Credentials, SecureStrings und Redfish-Session-Token werden nicht protokolliert.

---

## Git-Schutz

```gitignore
# Credentials
config/*.xml

# Productive server inventory
config/ilo-hosts.csv

# Productive firmware target configuration
config/ilo-firmware-targets.csv

# HPE firmware packages
firmware/*.bin
firmware/*.fwpkg

# Logs and reports
logs/*.log
logs/*.csv

# Temporary files
*.tmp
*.bak

# VS Code local settings
.vscode/
```

Vor jedem Commit:

```powershell
git status
```

---

# Implementierte Funktionen

## Import-iLOConfiguration.ps1

**Status:** Implementiert und getestet

- CSV laden und validieren
- IP-Adressen validieren
- `Enabled` und `AllowUpdate` normalisieren
- doppelte Hostnamen und IP-Adressen erkennen
- normalisierte Serverobjekte zurückgeben

## Import-iLOCredential.ps1

**Status:** Implementiert und getestet

- lokale Credential-Datei prüfen
- CLIXML importieren
- PSCredential und SecureString validieren

## Invoke-iLORedfishRequest.ps1

**Status:** Implementiert und für read-only Zugriffe getestet

Zentrale GET-basierte Redfish-Kommunikationsschicht für Discovery und Planning.

## Test-iLOConnection.ps1

**Status:** Implementiert und getestet

Prüft Service Root, Authentifizierung, Systems, Managers und UpdateService.

## Get-iLOSystemInfo.ps1

**Status:** Implementiert und getestet

Liest System URI, Name, HostName, Hersteller, Modell, Seriennummer, SKU, UUID, Power State und BIOS-Version.

## Get-iLOFirmwareInfo.ps1

**Status:** Implementiert und getestet

Liest Managerinformationen, installierte iLO-Version, UpdateService und FirmwareInventory.

## Write-iLOLog.ps1

**Status:** Implementiert und getestet

Unterstützt INFO, SUCCESS, WARNING und ERROR sowie UTF-8-Logs und optionalen Serverbezug.

## Import-iLOFirmwareTarget.ps1

**Status:** Implementiert und getestet

Validiert Firmware-Zieldefinition, Hersteller-Hash und lokale Firmwaredatei.

## Compare-iLOFirmwareVersion.ps1

**Status:** Implementiert und getestet

Ergebnisse:

```text
UPDATE
CURRENT
NEWER_THAN_TARGET
```

## Test-iLOFirmwareCompatibility.ps1

**Status:** Implementiert und getestet

Prüft technische Verwendbarkeit von Zieldefinition, Generation, Datei und Hash.

## Get-iLOUpdatePlan.ps1

**Status:** Implementiert und getestet

PlanStatus:

```text
APPROVED
NOT_APPROVED
CURRENT
NEWER_THAN_TARGET
INCOMPATIBLE
ERROR
```

---

# Implementierte v0.3.0-Funktionen

## Test-iLOUpdatePreCheck.ps1

**Status:** Implementiert und getestet

Letzte Sicherheitsschranke vor schreibenden Operationen.

Geprüft werden unter anderem:

```text
ServerSelected
Enabled
AllowUpdate
DiscoveryStatus
Compatible
VersionStatus
PlanStatus
FirmwareExists
ExpectedSHA256
PlanningSHA256
CurrentSHA256
```

Nur bei vollständig bestandenem PreCheck:

```text
UpdateReady=True
```

## Get-iLOUpdateCapabilities.ps1

**Status:** Implementiert und gegen reales iLO 5 getestet

Erkennt unter anderem:

- UpdateService
- ServiceEnabled
- FirmwareInventory und SoftwareInventory
- SimpleUpdate
- HttpPushUri
- MultipartHttpPushUri
- Component Repository
- Update Task Queue
- Install Sets
- OEM HPE Namespace

## New-iLORedfishSession.ps1

**Status:** Implementiert und getestet

Redfish-Sessionerzeugung erfolgreich mit HTTP 201 getestet.

## Remove-iLORedfishSession.ps1

**Status:** Implementiert und getestet

Entfernt die konkrete Session; Cleanup wird über `try/finally` abgesichert.

## Wait-iLOUpdateServiceReady.ps1

**Status:** Implementiert und getestet

Überwacht read-only die UpdateService-Zustände und blockiert bei `Error` oder Timeout.

## Read-iLOFirmwarePackage.ps1

**Status:** Implementiert und getestet

- FWPKG lokal öffnen
- Hersteller-Hash prüfen
- `payload.json` lesen
- PackageFormat und PackageType erkennen
- Device, Version und Targets prüfen
- Firmwareimage bestimmen
- Firmwareimage direkt im Archiv hashen
- keine dauerhafte Extraktion

## Export-iLOFirmwareImage.ps1

**Status:** Implementiert und getestet

Exportiert ausschließlich das von `Read-iLOFirmwarePackage.ps1` verifizierte Firmwareimage, hasht es erneut und veröffentlicht es nur bei erfolgreicher Größen- und Hashprüfung.

## Test-iLOFirmwareMultipart.ps1

**Status:** Implementiert und lokal getestet

Lokales Diagnoseskript ohne iLO-POST.

Unterstützt:

- `RAW_BIN_SINGLE`
- synthetischen Session-Token
- .NET Multipart-Erzeugung
- lokalen cURL-Referenzvergleich über `127.0.0.1`
- Headervergleich
- Boundary-Prüfung
- Section- und Größenprüfung

## Send-iLOFirmware.ps1

**Status:** RepositoryOnly für `RAW_BIN_SINGLE` real bestätigt

Implementiert:

- `SupportsShouldProcess`
- `ConfirmImpact=High`
- `-WhatIf`
- PreCheck- und Capability-Prüfung
- getrennte Paket- und Image-Hashketten
- `ExportResult` als verifiziertes Uploadartefakt
- Upload-Entscheidungsmatrix
- `RAW_BIN_SINGLE`
- sicherer Redfish-Session-Lifecycle
- HPE-konformer Multipart-Upload
- Repository-GET vor und nach Upload
- Queue-GET vor und nach Upload
- UpdateService-Polling
- Repository-Komponentenverifikation
- Blockierung unerwarteter Task-Erzeugung

### Real bestätigter RepositoryOnly-Upload

```text
Status                    : REPOSITORY_UPLOAD_VERIFIED
UploadStrategy            : RAW_BIN_SINGLE
FirmwareFile              : ilo5_323.bin
FirmwareSizeBytes         : 33557086
UploadAttempted           : True
UploadAccepted            : True
UploadVerified            : True
ComponentVerified         : True
RepositoryCountBefore     : 6
RepositoryCountAfter      : 7
UploadedComponentUri      : /redfish/v1/UpdateService/ComponentRepository/48b0cf65/
UploadedFilename          : ilo5_323.bin
UploadedVersion           : 3.23
UploadedSizeBytes         : 33557086
QueueCountBefore          : 0
QueueCountAfter           : 0
UnexpectedTaskCreated     : False
UpdateRepositoryRequested : True
UpdateTargetRequested     : False
UpdateStarted             : False
SessionCreated            : True
SessionRemoved            : True
BlockingReasonCount       : 0
WarningCount              : 0
```

Damit wurde die Firmware ausschließlich in das Component Repository übertragen. Es wurde kein Update-Task erzeugt und kein Firmwareupdate gestartet.

---

# Noch geplante v0.3.0-Funktionen

## Start-iLOFirmwareUpdate.ps1

**Status:** Nächster Schritt

Die Funktion darf ausschließlich mit einem `REPOSITORY_UPLOAD_VERIFIED`-Ergebnis arbeiten.

Vorgesehene Voraussetzungen:

```text
UploadResult.Status            = REPOSITORY_UPLOAD_VERIFIED
UploadResult.UploadVerified    = True
UploadResult.ComponentVerified = True
UploadResult.UpdateStarted     = False
UploadResult.QueueCountAfter   = 0
```

Aufgaben:

- PreCheck erneut validieren
- PlanStatus erneut prüfen
- Repository-Komponente erneut lesen
- Filename, Version und Größe gegen UploadResult prüfen
- Queue erneut prüfen
- `SupportsShouldProcess` und `ConfirmImpact=High`
- `-WhatIf`-Modus
- Update-Task kontrolliert erzeugen
- Task-/Job-ID erfassen
- Startfehler blockierend behandeln

## Wait-iLOFirmwareUpdate.ps1

**Status:** Geplant

- Update-Task überwachen
- Timeout berücksichtigen
- iLO-Neustart erkennen
- temporäre Nichterreichbarkeit behandeln
- Wiedererreichbarkeit bestätigen

## Test-iLOFirmwareUpdateResult.ps1

**Status:** Geplant

- Firmwareversion nach Update erneut auslesen
- Ist-/Soll-Vergleich
- SUCCESS ausschließlich bei bestätigter Zielversion
- FAILED bei abweichender Version

---

# Hauptskript

## Update-HPEiLOFirmware.ps1

```text
Discovery : Implementiert und getestet
Plan      : Implementiert und getestet
Update    : Entwicklung in v0.3.0
```

### Discovery

```powershell
.\Update-HPEiLOFirmware.ps1 `
    -Mode Discovery `
    -SkipCertificateCheck `
    -TimeoutSec 5
```

### Planning

```powershell
.\Update-HPEiLOFirmware.ps1 `
    -Mode Plan `
    -SkipCertificateCheck `
    -TimeoutSec 5
```

### Update

Der Update-Modus wird erst nach abgeschlossenem Single-Server-End-to-End-Test in das Hauptskript integriert.

Geplanter Aufruf:

```powershell
.\Update-HPEiLOFirmware.ps1 `
    -Mode Update `
    -Server "ilo-server01.example.local" `
    -SkipCertificateCheck
```

---

## Discovery-Report

```text
logs\ilo-discovery_YYYYMMDD_HHMMSS.log
logs\ilo-discovery_YYYYMMDD_HHMMSS.csv
```

## Planning-Report

```text
logs\ilo-plan_YYYYMMDD_HHMMSS.log
logs\ilo-plan_YYYYMMDD_HHMMSS.csv
```

Der Planning-Report enthält unter anderem:

- Hostname
- IP-Adresse
- DiscoveryStatus
- ManagerModel
- installierte Firmwareversion
- TargetGeneration
- TargetVersion
- FirmwareFile
- FirmwarePath
- ExpectedSHA256
- FirmwareSHA256
- HashVerified
- Compatible
- VersionStatus
- UpdateRequired
- AllowUpdate
- PlanStatus
- Reason

---

# Betriebsarten

## Discovery

**Status:** Implementiert und getestet

```powershell
.\Update-HPEiLOFirmware.ps1 -Mode Discovery
```

Vollständig read-only.

## Plan

**Status:** Implementiert, getestet und mit v0.2.0 veröffentlicht

```powershell
.\Update-HPEiLOFirmware.ps1 -Mode Plan
```

### VersionStatus

```text
CURRENT
UPDATE
NEWER_THAN_TARGET
```

### PlanStatus

```text
APPROVED
NOT_APPROVED
CURRENT
NEWER_THAN_TARGET
INCOMPATIBLE
ERROR
```

## Update

**Status:** Entwicklung in v0.3.0

Der RepositoryOnly-Upload auf einen explizit freigegebenen Testserver ist real bestätigt. Die Firmwareinstallation ist noch gesperrt.

### Sicherheitskette

```text
Server explizit ausgewählt
        |
        v
Enabled=True
        |
        v
AllowUpdate=True
        |
        v
DiscoveryStatus=SUCCESS
        |
        v
Compatible=True
        |
        v
VersionStatus=UPDATE
        |
        v
PlanStatus=APPROVED
        |
        v
PreCheck.UpdateReady=True
        |
        v
FWPKG + Hersteller-Hash verifizieren
        |
        v
Firmwareimage bestimmen und exportieren
        |
        v
Image-Hash erneut verifizieren
        |
        v
Uploadstrategie bestimmen
        |
        v
RAW_BIN_SINGLE
        |
        v
RepositoryOnly Upload
        |
        v
Repository-Komponente verifizieren
        |
        v
Queue weiterhin unverändert
        |
        v
[aktuelle Entwicklungsgrenze]
        |
        v
Firmwareinstallation
```

---

# Sicherheitsprinzipien

- Keine Credentials im Quellcode oder Git
- Keine produktiven Serverlisten oder Firmware-Zieldefinitionen in Git
- Keine Firmwaredateien in Git
- Keine Session-Tokens in Logs
- Discovery vor Planning
- Planning vor Update
- explizite Serverauswahl
- `Enabled=True` erforderlich
- `AllowUpdate=True` erforderlich
- `PlanStatus=APPROVED` erforderlich
- `PreCheck.UpdateReady=True` erforderlich
- offizieller HPE SHA-256 wird geprüft
- FWPKG wird lokal validiert
- tatsächliches Firmwareimage wird aus `payload.json` bestimmt
- exportiertes Firmwareimage wird separat erneut gehasht
- Uploadstrategie wird explizit bestimmt
- `SupportsShouldProcess` für kritische Schreiboperationen
- `-WhatIf` vor realen Schreibtests
- `ConfirmImpact=High` für den Firmwareupload
- RepositoryOnly muss `UpdateTarget=False` garantieren
- kein automatisches Downgrade
- `CURRENT` wird nicht aktualisiert
- `NEWER_THAN_TARGET` wird nicht heruntergestuft
- fehlgeschlagene PreChecks blockieren jede Schreiboperation
- Redfish-Sessions werden garantiert aufgeräumt
- Firmwareinstallation erst nach verifiziertem Repositoryupload
- SUCCESS erst nach erneutem Auslesen der installierten Zielversion
- keine Multi-Server-Updates vor abgeschlossenem Single-Server-Test

---

# Entwicklungs- und Testprinzip

```text
Funktion erstellen
      |
      v
Bekannte Fehlerbilder prüfen
      |
      v
Parser-Test
      |
      v
Funktion laden
      |
      v
Read-only Test / WhatIf
      |
      v
Positivtest
      |
      v
Negativtest
      |
      v
Integration
      |
      v
Regressionstest
      |
      v
Git-Checkpoint
```

Vor Integrationsläufen:

```powershell
$ScriptPath = (Resolve-Path ".\Update-HPEiLOFirmware.ps1").Path
$Errors = $null
$Tokens = $null

[System.Management.Automation.Language.Parser]::ParseFile(
    $ScriptPath,
    [ref]$Tokens,
    [ref]$Errors
) | Out-Null

$Errors.Count
```

Erwartet: `0`.

Ab v0.3.0 gilt zusätzlich:

```text
Kein Schreibtest ohne bestandenen Parser-Test.
Kein Schreibtest ohne bestandenen PreCheck.
Kein Schreibtest ohne vorherigen WhatIf-Lauf.
Keine automatische Wiederholung eines fehlgeschlagenen Schreibversuchs.
Keine Erweiterung auf mehrere Server vor erfolgreichem Single-Server-End-to-End-Test.
```

---

# Entwicklungsstand

## v0.1.0 - Discovery

**Status:** Abgeschlossen und veröffentlicht

- [x] Projektstruktur
- [x] Credential-Initialisierung
- [x] Serverkonfiguration
- [x] Redfish GET
- [x] Connection Test
- [x] System Discovery
- [x] Firmware Discovery
- [x] Logging
- [x] Multi-Server-Verarbeitung
- [x] Fehlerisolierung
- [x] Discovery-Report
- [x] Git-Tag v0.1.0
- [x] GitHub Release v0.1.0

## v0.2.0 - Planning

**Status:** Abgeschlossen und veröffentlicht

- [x] Firmware-Zielkonfiguration
- [x] Hersteller-SHA-256
- [x] Firmware-Target-Import
- [x] Versionsvergleich
- [x] Compatibility
- [x] Update-Plan
- [x] AllowUpdate getrennt bewerten
- [x] NOT_APPROVED / APPROVED
- [x] Planning-CSV
- [x] integrierte Positiv- und Negativtests
- [x] bestätigt, dass APPROVED keine Änderung am iLO auslöst
- [x] Git-Tag v0.2.0
- [x] GitHub Release v0.2.0

## v0.3.0 - Single Server Update

**Status:** In Entwicklung

### Sicherheitsbasis und PreCheck

- [x] explizite Serverauswahl
- [x] `Enabled=True`
- [x] `AllowUpdate=True`
- [x] `DiscoveryStatus=SUCCESS`
- [x] `Compatible=True`
- [x] `VersionStatus=UPDATE`
- [x] `PlanStatus=APPROVED`
- [x] Firmwaredatei und Hash unmittelbar vor Schreiboperationen prüfen
- [x] vollständige Paket-Hashkette
- [x] BlockingReasons
- [x] `UpdateReady=True` nur bei bestandenem PreCheck

### Capabilities und Sessionhandling

- [x] `Get-iLOUpdateCapabilities.ps1`
- [x] Repository, Queue und Install Sets erkannt
- [x] `New-iLORedfishSession.ps1`
- [x] `Remove-iLORedfishSession.ps1`
- [x] `Wait-iLOUpdateServiceReady.ps1`
- [x] garantierter Session-Cleanup

### Firmware Package und Image

- [x] `Read-iLOFirmwarePackage.ps1`
- [x] `FWPKG-v2` erkannt
- [x] `payload.json` validiert
- [x] `ilo5_323.bin` als Firmwareimage bestimmt
- [x] Image-Größe 33.557.086 Byte bestätigt
- [x] Image-SHA-256 bestimmt
- [x] `Export-iLOFirmwareImage.ps1`
- [x] Export erneut gehasht
- [x] `ExportVerified=True`

### HPE-Referenzanalyse

- [x] `FwpkgCommand.py` analysiert
- [x] `UploadComponentCommand.py` analysiert
- [x] `RAW_BIN_SINGLE` abgeleitet
- [x] 32-MiB-Fehlannahme für Raw-BIN ohne `.compsig` korrigiert
- [x] `ETag`, `Section`, `UpdateRecoverySet`, `TPMOverride` an Referenz angeglichen
- [x] lokaler cURL-Vergleich
- [x] Stream-Länge vollständig geprüft

### RepositoryOnly-Upload

- [x] `Send-iLOFirmware.ps1`
- [x] `RAW_BIN_SINGLE`
- [x] `ChunkedUpload=False`
- [x] `SectionCount=1`
- [x] vollständige 33.557.086 Byte als Section 0
- [x] `UpdateRepository=True`
- [x] `UpdateTarget=False`
- [x] realer Upload HTTP-seitig akzeptiert
- [x] Repository-Komponente verifiziert
- [x] `ilo5_323.bin` im Repository
- [x] Version `3.23` im Repository
- [x] Größe `33.557.086` Byte im Repository
- [x] Queue vor und nach Upload `0`
- [x] kein unerwarteter Task
- [x] kein Firmwareupdate gestartet
- [x] Session sauber entfernt
- [x] `Status=REPOSITORY_UPLOAD_VERIFIED`

### Firmwareinstallation

- [ ] `Start-iLOFirmwareUpdate.ps1`
- [ ] verifiziertes UploadResult als zwingende Voraussetzung
- [ ] Repository-Komponente erneut validieren
- [ ] Queue erneut validieren
- [ ] `SupportsShouldProcess`
- [ ] `ConfirmImpact=High`
- [ ] `-WhatIf`
- [ ] Update Task kontrolliert erzeugen
- [ ] Task-/Job-ID erfassen

### Überwachung

- [ ] `Wait-iLOFirmwareUpdate.ps1`
- [ ] Update-Status überwachen
- [ ] Timeout
- [ ] iLO-Neustart erkennen
- [ ] Wiedererreichbarkeit prüfen

### Verifikation

- [ ] `Test-iLOFirmwareUpdateResult.ps1`
- [ ] Firmwareversion nach Update erneut auslesen
- [ ] SUCCESS nur bei bestätigter Zielversion
- [ ] FAILED bei abweichender Version

### End-to-End-Test

- [x] dedizierter Testserver
- [x] Planning und PreCheck
- [x] RepositoryOnly-Upload
- [x] Repository-Verifikation
- [x] bestätigt: kein Update gestartet
- [ ] Firmwareupdate starten
- [ ] Update überwachen
- [ ] Wiedererreichbarkeit bestätigen
- [ ] Firmwareversion verifizieren
- [ ] vollständigen Update-Report prüfen

### Abschluss v0.3.0

- [ ] Discovery-Regressionslauf
- [ ] Planning-Regressionslauf
- [ ] Update-Regressions- und Negativtests
- [ ] README final aktualisieren
- [ ] Git-Checkpoint v0.3.0
- [ ] Git-Tag v0.3.0
- [ ] GitHub Release v0.3.0

---

## v0.4.0 - Rollout

**Status:** Geplant

- [ ] mehrere Server im Update-Modus verarbeiten
- [ ] sequenziellen Rollout implementieren
- [ ] Parallelupdates standardmäßig verhindern
- [ ] Fehlerbehandlung pro Server
- [ ] Retry-Konzept
- [ ] Resume-Konzept
- [ ] bereits erfolgreich aktualisierte Server erkennen
- [ ] fehlgeschlagene Server getrennt ausweisen
- [ ] Abschlussreport
- [ ] vollständiger Regressionstest
- [ ] Git-Tag v0.4.0
- [ ] GitHub Release v0.4.0

---

# Nächster Schritt

Der RepositoryOnly-Pfad für das getestete iLO-5-Raw-BIN ist erfolgreich abgeschlossen.

Der nächste Entwicklungsbaustein ist:

```text
functions\Start-iLOFirmwareUpdate.ps1
```

Die Funktion darf ausschließlich ein zuvor verifiziertes Upload-Ergebnis akzeptieren:

```text
Status            = REPOSITORY_UPLOAD_VERIFIED
UploadVerified    = True
ComponentVerified = True
UpdateStarted     = False
QueueCountAfter   = 0
```

Vor der ersten Task-Erzeugung werden PreCheck, PlanStatus, Repository-Komponente und Update Task Queue erneut read-only geprüft.

Erst nach bestandenem Parser-Test, `-WhatIf` und den entsprechenden Sicherheitsprüfungen wird genau ein kontrollierter Firmwareupdate-Test auf dem dedizierten Test-iLO freigegeben.
