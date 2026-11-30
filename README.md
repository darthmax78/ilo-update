# HPE iLO Update

PowerShell-basiertes Werkzeug zur zentralen Inventarisierung, Prüfung, Planung und kontrollierten Aktualisierung der iLO-Firmware auf mehreren HPE ProLiant Servern.

Das Projekt verfolgt einen kontrollierten und modularen Ansatz. Komplexere Funktionen werden getrennt entwickelt, einzeln getestet und anschließend in das Hauptskript integriert.

> Aktueller Entwicklungsstand: v0.3.0 - Single Server Update
>
> v0.1.0 Discovery ist abgeschlossen und als Git-Tag sowie GitHub Release verfügbar.
>
> v0.2.0 Planning ist abgeschlossen und als Git-Tag sowie GitHub Release verfügbar.
>
> Mit v0.3.0 beginnt erstmals die Entwicklung bewusst schreibender Firmwarefunktionen.
>
> Der Updatepfad wird zunächst ausschließlich für genau einen explizit ausgewählten Server entwickelt und getestet.

---

## Ziel des Projekts

Das Projekt soll die Verwaltung und Aktualisierung mehrerer HPE iLO Management Controller über PowerShell vereinfachen und gleichzeitig einen kontrollierten und nachvollziehbaren Workflow ermöglichen.

Der Gesamtprozess:

1. Server aus einer zentralen CSV-Datei einlesen
2. Konfiguration validieren
3. Credentials sicher lokal laden
4. Redfish-Erreichbarkeit prüfen
5. Serverinformationen ermitteln
6. iLO- und Firmwareinformationen ermitteln
7. Firmware-Zieldefinition laden
8. offiziellen HPE SHA-256 der Firmwaredatei prüfen
9. Firmware-Kompatibilität prüfen
10. installierte Firmware mit der Zielversion vergleichen
11. Update-Plan erzeugen
12. administrative Freigabe über `AllowUpdate` getrennt bewerten
13. Update-PreCheck durchführen
14. HPE FWPKG lokal analysieren
15. tatsächliches Firmware-Image aus dem FWPKG bestimmen
16. Firmware-Image erneut lokal verifizieren
17. Firmware kontrolliert an genau ein explizit freigegebenes iLO übertragen
18. Firmwareupdate kontrolliert starten
19. Update-Status überwachen
20. Wiedererreichbarkeit des iLO prüfen
21. installierte Firmwareversion erneut auslesen
22. Update-Ergebnis verifizieren und protokollieren
23. erst in einer späteren Version mehrere Server sequenziell aktualisieren

---

## Entwicklungsprinzip

Das Projekt wird bewusst in getrennten Entwicklungsphasen aufgebaut:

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

Damit existiert vor der ersten Firmwareinstallation ein vollständig getesteter Discovery-, Planning- und PreCheck-Unterbau.

v0.3.0 führt schreibende Operationen bewusst nur für einen einzelnen, explizit ausgewählten Server ein.

Schreibende Funktionen werden schrittweise eingeführt. Jede neue Schreiboperation wird zunächst durch read-only Vorprüfungen, `SupportsShouldProcess`, `-WhatIf`, Parser-Tests und kontrollierte Einzeltests abgesichert.

---

## Architektur

Das Projekt verwendet ein schlankes Hauptskript:

```text
Update-HPEiLOFirmware.ps1
```

Komplexere Aufgaben werden in einzelne PowerShell-Funktionen im Verzeichnis `functions` ausgelagert.

Vorteile:

- überschaubare Funktionen
- nachvollziehbare Änderungen
- isolierbare Fehler
- einfachere Tests
- klare Trennung zwischen Discovery, Planning und Update
- bekannte funktionierende Stände über Git
- kontrollierte Erweiterung der Redfish-Funktionen
- getrennte Bewertung von technischem Updatebedarf und administrativer Freigabe
- Sicherheitsprüfung unmittelbar vor jeder schreibenden Operation
- Trennung zwischen Firmwarepaket und tatsächlichem Firmware-Image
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

Zusätzlich existiert während der Entwicklung ein read-only Diagnoseskript:

```text
Test-iLOUpdateServiceResources.ps1
```

Die v0.3.0-Funktionen werden schrittweise entwickelt und getestet.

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
- Hersteller-SHA-256 der verwendeten Firmwaredatei

PowerShell-Version prüfen:

```powershell
$PSVersionTable.PSVersion
```

Das Projekt benötigt mindestens PowerShell 7.0.

---

## Serverkonfiguration

Die produktive Serverliste befindet sich lokal unter:

```text
config\ilo-hosts.csv
```

Beispiel:

```csv
Hostname,IP,Enabled,AllowUpdate
ilo-server01,192.168.1.101,True,False
ilo-server02,192.168.1.102,True,False
```

Eine Beispielkonfiguration befindet sich im Repository:

```text
config\ilo-hosts.example.csv
```

### Felder

| Feld | Bedeutung |
|---|---|
| `Hostname` | Hostname des iLO Management Controllers |
| `IP` | Management-IP-Adresse |
| `Enabled` | Server wird vom Skript verarbeitet |
| `AllowUpdate` | Administrative Freigabe für einen Firmware-Update |

Für einen Firmware-Update müssen grundsätzlich beide Werte gesetzt sein:

```text
Enabled=True
AllowUpdate=True
```

Standardmäßig gilt:

```text
AllowUpdate=False
```

Die Aufnahme eines Servers in die CSV führt niemals automatisch zu einem Firmware-Update.

Im Plan-Modus beeinflusst `AllowUpdate` ausschließlich die Planentscheidung.

Im Update-Modus ist `AllowUpdate=True` eine zwingende Voraussetzung. Die explizite Auswahl eines Servers darf diese Prüfung niemals umgehen.

---

## Firmware-Zielkonfiguration

Die Ziel-Firmware wird getrennt von der Serverliste definiert.

Produktive lokale Datei:

```text
config\ilo-firmware-targets.csv
```

Vorlage im Repository:

```text
config\ilo-firmware-targets.example.csv
```

Aktuelle Struktur:

```csv
iLOGeneration,TargetVersion,FirmwareFile,ExpectedSHA256,Enabled
iLO 5,3.23,ilo5_323.fwpkg,OFFIZIELLER_HPE_SHA256,True
```

### Felder

| Feld | Bedeutung |
|---|---|
| `iLOGeneration` | Ziel-iLO-Generation, zum Beispiel `iLO 5` |
| `TargetVersion` | gewünschte Firmware-Zielversion |
| `FirmwareFile` | lokales HPE Firmware Package |
| `ExpectedSHA256` | offizieller SHA-256 des HPE-Pakets |
| `Enabled` | Zieldefinition ist aktiviert |

Die Funktion `Import-iLOFirmwareTarget.ps1` prüft unter anderem:

- Zielkonfiguration vorhanden
- Pflichtfelder vorhanden
- gültige iLO-Generation
- gültige Zielversion
- Firmwaredateiname
- `ExpectedSHA256`
- `Enabled` als Boolean
- Firmwaredatei vorhanden
- lokalen SHA-256 der Firmwaredatei
- Übereinstimmung mit dem Hersteller-Hash
- doppelte iLO-Generationen

Die normalisierte Zieldefinition enthält:

```text
ExpectedSHA256
FirmwareSHA256
HashVerified
```

Nur wenn Hersteller-Hash und lokaler SHA-256 übereinstimmen, gilt:

```text
HashVerified=True
```

Firmwaredateien selbst werden nicht in Git gespeichert.

---

# HPE Firmware Package und Firmware-Image

Im Rahmen von v0.3.0 wurde festgestellt, dass das verwendete HPE iLO Firmware Package nicht direkt als Firmware-Image behandelt werden darf.

Das getestete Paket:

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

Das eigentliche Firmware-Image ist:

```text
ilo5_323.bin
```

Der Vertrauenspfad wird deshalb zweistufig aufgebaut:

```text
HPE Downloadportal
      |
      v
offizieller SHA-256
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
Device / Version / Target
      |
      v
ilo5_323.bin
      |
      v
FirmwareImageSHA256
```

Damit bleibt das vom Hersteller verifizierte FWPKG die Source of Trust, während für den eigentlichen Upload das im Paket beschriebene Firmware-Image verwendet wird.

---

## Getestetes FWPKG

Der lokale read-only Test von `ilo5_323.fwpkg` ergab:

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

Die drei im Paket enthaltenen iLO-5-Targets verwenden dasselbe Firmware-Image und dieselbe Zielversion.

---

## Credentials

iLO-Benutzername und Kennwort werden nicht in folgenden Bereichen gespeichert:

- PowerShell-Skripten
- CSV-Dateien
- Git
- GitHub

Die lokale Credential-Datei lautet:

```text
config\ilo-credential.xml
```

Sie wird mit folgendem Skript erzeugt:

```text
Initialize-iLOCredential.ps1
```

Aufruf:

```powershell
.\Initialize-iLOCredential.ps1
```

Credentials oder Passwortinhalte werden nicht protokolliert.

Auch Redfish-Session-Token werden nicht ausgegeben oder protokolliert.

---

## Git-Schutz

Die `.gitignore` verhindert, dass lokale und sensible Daten in das Repository aufgenommen werden.

Insbesondere ausgeschlossen sind:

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

Folgende Dateien dürfen nicht Bestandteil eines Commits sein:

```text
config\ilo-hosts.csv
config\ilo-firmware-targets.csv
config\ilo-credential.xml
```

Firmwaredateien und Laufzeit-Logs dürfen ebenfalls nicht eingecheckt werden.

---

# Implementierte Funktionen

## Import-iLOConfiguration.ps1

Status: Implementiert und getestet

Aufgaben:

- CSV laden
- Pflichtfelder validieren
- leere Werte erkennen
- IP-Adressen validieren
- Enabled validieren
- AllowUpdate validieren
- Boolean-Werte normalisieren
- doppelte Hostnamen erkennen
- doppelte IP-Adressen erkennen
- normalisierte Serverobjekte zurückgeben

---

## Import-iLOCredential.ps1

Status: Implementiert und getestet

Aufgaben:

- lokale Credential-Datei prüfen
- Credential über Import-Clixml laden
- PSCredential validieren
- Benutzername prüfen
- SecureString prüfen
- Credential zurückgeben

---

## Invoke-iLORedfishRequest.ps1

Status: Implementiert und für read-only Zugriffe getestet

Zentrale GET-basierte Redfish-Kommunikationsschicht.

Implementiert sind:

- HTTPS
- HTTP Basic Authentication
- PSCredential
- Timeout
- optionales SkipCertificateCheck
- Pfadvalidierung
- HTTP-Fehlerbehandlung
- Netzwerk- und Timeoutfehler
- strukturierte Rückgabe

Die Funktion bleibt für die bestehende Discovery- und Planning-Kette unverändert read-only.

Schreibende Spezialoperationen werden in v0.3.0 bewusst in getrennten Funktionen implementiert.

---

## Test-iLOConnection.ps1

Status: Implementiert und getestet

Die Funktion prüft:

- Redfish Service Root
- Erreichbarkeit
- Redfish-Verfügbarkeit
- Authentifizierung
- Hersteller
- Produkt
- Redfish-Version
- Systems
- Managers
- UpdateService

---

## Get-iLOSystemInfo.ps1

Status: Implementiert und getestet

Ausgelesen werden unter anderem:

- System URI
- Name
- HostName
- Hersteller
- Modell
- Seriennummer
- SKU
- UUID
- Power State
- BIOS-Version

---

## Get-iLOFirmwareInfo.ps1

Status: Implementiert und getestet

Ermittelt:

```text
Managers
   |
   v
Manager Resource
   |
   v
iLO-Informationen

UpdateService
   |
   v
FirmwareInventory
   |
   v
Firmware-Komponenten
```

---

## Write-iLOLog.ps1

Status: Implementiert und getestet

Unterstützt:

- INFO
- SUCCESS
- WARNING
- ERROR
- farbliche Konsolenausgabe
- UTF-8-Logdateien
- optionalen Serverbezug
- NoConsole-Modus

Credentials, Kennwörter, SecureStrings und Session-Token werden nicht protokolliert.

---

## Import-iLOFirmwareTarget.ps1

Status: Implementiert und getestet

Die Funktion lädt und validiert die Firmware-Zieldefinition.

Geprüft werden unter anderem:

- CSV-Struktur
- iLO-Generation
- Zielversion
- Firmwarepaket
- ExpectedSHA256
- Enabled
- Firmwaredatei vorhanden
- lokaler SHA-256
- Übereinstimmung mit ExpectedSHA256
- doppelte Zieldefinitionen

---

## Compare-iLOFirmwareVersion.ps1

Status: Implementiert und getestet

Unterstützte Ergebnisse:

```text
UPDATE
CURRENT
NEWER_THAN_TARGET
```

Der Vergleich erfolgt über `System.Version`.

Ein automatisches Downgrade wird nicht abgeleitet.

---

## Test-iLOFirmwareCompatibility.ps1

Status: Implementiert und getestet

Prüft unter anderem:

- Target aktiviert
- iLO-Generation
- Zielversion
- Firmwarepaket vorhanden
- ExpectedSHA256
- FirmwareSHA256
- HashVerified
- Generation entspricht Target

Mögliche Ergebnisse sind unter anderem:

```text
COMPATIBLE
TARGET_DISABLED
WRONG_ILO_GENERATION
FIRMWARE_FILE_NOT_FOUND
EXPECTED_HASH_MISSING
EXPECTED_HASH_INVALID
FIRMWARE_HASH_MISSING
FIRMWARE_HASH_INVALID
FIRMWARE_HASH_MISMATCH
```

---

## Get-iLOUpdatePlan.ps1

Status: Implementiert und getestet

Die Funktion kombiniert:

```text
Firmware-Discovery
        +
Firmware-Target
        +
Compatibility
        +
Versionsvergleich
        +
AllowUpdate
        |
        v
Planentscheidung
```

Mögliche PlanStatus-Werte:

```text
APPROVED
NOT_APPROVED
CURRENT
NEWER_THAN_TARGET
INCOMPATIBLE
ERROR
```

Auch `APPROVED` führt im Plan-Modus zu keinerlei Änderung am iLO.

---

# Implementierte v0.3.0-Funktionen

## Test-iLOUpdatePreCheck.ps1

Status: Implementiert und getestet

Die Funktion ist die letzte Sicherheitsschranke vor schreibenden Operationen.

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
HashVerified
```

Die Hashkette:

```text
ExpectedSHA256
       =
PlanningSHA256
       =
CurrentSHA256
```

muss vollständig bestätigt sein.

Alle Blockierungsgründe werden gesammelt:

```text
BlockingReasons
```

Nur bei vollständig bestandenem PreCheck:

```text
UpdateReady=True
```

Der positive Ende-zu-Ende-Test gegen einen realen `APPROVED`-Server war erfolgreich.

---

## Get-iLOUpdateCapabilities.ps1

Status: Implementiert und gegen reales iLO 5 getestet

Die Funktion untersucht die tatsächlich vom Controller veröffentlichten Update-Capabilities ausschließlich per GET.

Berücksichtigt werden:

- iLO 4
- iLO 5
- iLO 6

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
- Component Repository
- Update Task Queue
- Install Sets

Beim getesteten iLO 5 mit Firmware 3.22 wurden erkannt:

```text
UpdateService        : verfügbar
ServiceEnabled       : True
SimpleUpdate         : unterstützt
HttpPush             : unterstützt
MultipartHttpPush    : nicht unterstützt
Component Repository : verfügbar
Update Task Queue    : verfügbar
Install Sets         : verfügbar
Oem Namespace        : Hpe
```

---

## New-iLORedfishSession.ps1

Status: Implementiert und getestet

Erstellt eine Redfish-Session über:

```text
/redfish/v1/SessionService/Sessions/
```

Getestet:

```text
HTTP 201 Created
TokenPresent=True
SessionUri vorhanden
```

Der Session-Token wird nicht protokolliert.

---

## Remove-iLORedfishSession.ps1

Status: Implementiert und getestet

Entfernt ausschließlich die zuvor erzeugte konkrete Redfish-Session.

Getestet:

```text
DeleteAttempted=True
Removed=True
HTTP 200
```

Session-Cleanup wird über `try/finally` abgesichert.

---

## Wait-iLOUpdateServiceReady.ps1

Status: Implementiert und read-only getestet

Pollt ausschließlich per GET den Zustand des UpdateService.

Ausgewertet werden insbesondere:

```text
Idle
Uploading
Verifying
Writing
Updating
Complete
Error
```

Read-only Test gegen das reale iLO 5:

```text
InitialState    : Idle
FinalState      : Idle
Ready           : True
ErrorDetected   : False
TimedOut        : False
PollCount       : 1
```

Die Funktion wird für den kontrollierten sequenziellen Upload mehrerer Sections verwendet.

---

## Read-iLOFirmwarePackage.ps1

Status: Implementiert und getestet

Analysiert ein HPE FWPKG vollständig lokal und read-only.

Aufgaben:

- FWPKG-SHA-256 berechnen
- offiziellen ExpectedSHA256 prüfen
- ZIP-Struktur öffnen
- payload.json lesen
- PackageFormat prüfen
- PackageType prüfen
- DeviceName bestimmen
- Firmwareversion bestimmen
- Target-IDs sammeln
- FirmwareImages bestimmen
- eindeutiges Firmware-Image auswählen
- DirectFlashOk auswerten
- FirmwareImage direkt im Archiv hashen
- keine dauerhafte Extraktion durchführen

Für `ilo5_323.fwpkg` wurde erfolgreich ermittelt:

```text
FWPKG-v2
ComboFirmware
iLO 5
3.23
3 Targets
ilo5_323.bin
33557086 Byte
DirectFlashOk=True
Valid=True
```

---

## Send-iLOFirmware.ps1

Status: Implementiert, Sicherheits- und WhatIf-Pfad getestet, Uploadpfad in Überarbeitung

Die Funktion unterstützt derzeit ausschließlich:

```text
RepositoryOnly
```

Harte interne Vorgaben:

```text
UpdateRepository=True
UpdateTarget=False
```

Implementiert sind:

- PreCheck-Prüfung
- Capability-Prüfung
- vollständige Hashprüfung unmittelbar vor Upload
- SupportsShouldProcess
- ConfirmImpact=High
- `-WhatIf`
- Redfish-Sessionhandling
- garantierter Session-Cleanup
- Repository-GET vor Upload
- Update-Queue-GET vor Upload
- Multipart-Upload
- automatischer Section-Plan für Images über 32 MiB
- sequenzielle Sections
- UpdateService-Polling zwischen Sections
- Repository-Verifikation nach Upload
- Queue-Verifikation nach Upload
- strukturierte SectionResults
- strukturierte BlockingReasons
- strukturierte Warnings

### Aktueller Erkenntnisstand

Mehrere kontrollierte RepositoryOnly-Uploadversuche mit dem vollständigen:

```text
ilo5_323.fwpkg
```

wurden vom iLO mit:

```text
HTTP 400 Bad Request
```

abgelehnt.

Dabei wurde bestätigt:

```text
UpdateTarget=False
UpdateStarted=False
Session Cleanup erfolgreich
Update Task Queue unverändert
```

Die Analyse des FWPKG hat anschließend gezeigt, dass das Paket selbst ein Container ist und als tatsächliches Firmware-Image:

```text
ilo5_323.bin
```

enthält.

Der Uploadpfad wird deshalb auf das aus dem verifizierten FWPKG stammende Firmware-Image umgestellt.

Es erfolgt kein weiterer FWPKG-Uploadtest.

---

# Geplante v0.3.0-Funktionen

## Export-iLOFirmwareImage.ps1

Status: Nächster Schritt

Ziel:

Das von `Read-iLOFirmwarePackage.ps1` validierte Firmware-Image kontrolliert aus dem FWPKG bereitstellen.

Vorgesehene Prüfungen:

- PackageInfo.Valid=True
- PackageHashVerified=True
- ValidationErrorCount=0
- FirmwareType=Firmware
- DirectFlashOk=True
- FirmwareImageFile vorhanden
- FirmwareImageSHA256 gültig
- Image aus genau dem geprüften FWPKG extrahieren
- extrahiertes Image erneut hashen
- Hash gegen FirmwareImageSHA256 prüfen
- bei Abweichung Export löschen und blockieren

Ergebnis unter anderem:

```text
SourcePackage
FirmwareImageFile
ExportPath

ExpectedImageSHA256
ExportedImageSHA256
HashVerified

ImageSizeBytes
DirectFlashOk
TargetIds
Version

ExportVerified
```

---

## Start-iLOFirmwareUpdate.ps1

Status: Geplant

Aufgaben:

- Firmwareinstallation kontrolliert starten
- PlanStatus erneut berücksichtigen
- Update nur nach bestandenem PreCheck zulassen
- Update-Task beziehungsweise Job-ID erfassen
- unmittelbare Startfehler erkennen

---

## Wait-iLOFirmwareUpdate.ps1

Status: Geplant

Aufgaben:

- Update-Status überwachen
- Timeout berücksichtigen
- iLO-Neustart erkennen
- temporäre Nichterreichbarkeit unterscheiden
- Wiedererreichbarkeit feststellen
- Updatefehler erkennen

---

## Test-iLOFirmwareUpdateResult.ps1

Status: Geplant

Aufgaben:

- installierte Firmware nach Update erneut auslesen
- installierte Version erneut normalisieren
- Ist-/Soll-Vergleich
- SUCCESS nur bei bestätigter Zielversion
- FAILED bei abweichender Version
- Abschlussstatus protokollieren

---

# Hauptskript

## Update-HPEiLOFirmware.ps1

Status:

```text
Discovery : Implementiert und getestet
Plan      : Implementiert und getestet
Update    : Entwicklung in v0.3.0
```

Unterstützte produktive Modi derzeit:

```text
Discovery
Plan
```

Der Update-Modus wird erst in das Hauptskript integriert, nachdem der komplette Single-Server-Updatepfad isoliert getestet wurde.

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

Geplanter späterer Aufruf:

```powershell
.\Update-HPEiLOFirmware.ps1 `
    -Mode Update `
    -Server "ilo-server01.example.local" `
    -SkipCertificateCheck
```

Der Update-Modus wird zunächst auf genau einen explizit angegebenen Server pro Lauf begrenzt.

---

## Discovery-Report

Der Discovery-Modus erzeugt:

```text
logs\ilo-discovery_YYYYMMDD_HHMMSS.log
logs\ilo-discovery_YYYYMMDD_HHMMSS.csv
```

---

## Planning-Report

Der Plan-Modus erzeugt:

```text
logs\ilo-plan_YYYYMMDD_HHMMSS.log
logs\ilo-plan_YYYYMMDD_HHMMSS.csv
```

Der Planning-Report enthält unter anderem:

- Hostname
- IP-Adresse
- DiscoveryStatus
- ManagerModel
- InstalledVersion
- InstalledNormalized
- TargetGeneration
- TargetVersion
- TargetNormalized
- FirmwareFile
- FirmwarePath
- ExpectedSHA256
- FirmwareSHA256
- HashVerified
- TargetEnabled
- FirmwareExists
- Compatible
- CompatibilityStatus
- VersionComparison
- VersionStatus
- UpdateRequired
- AllowUpdate
- UpdateApproved
- PlanStatus
- Reason

---

## Getestete Discovery-Kette

```text
CSV-Konfiguration
      |
      v
Credentials
      |
      v
Redfish Service Root
      |
      v
Connection Test
      |
      v
Systeminformationen
      |
      v
iLO-Informationen
      |
      v
FirmwareInventory
      |
      v
Logging
      |
      v
CSV-Abschlussreport
```

Mehrere erreichbare und nicht erreichbare Server können innerhalb desselben Laufs verarbeitet werden.

---

## Getestete Planning-Kette

```text
CSV-Konfiguration
      |
      v
Live Discovery
      |
      v
iLO-Generation und Ist-Version
      |
      v
Firmware-Zieldefinition
      |
      v
ExpectedSHA256
      |
      v
FirmwareSHA256
      |
      v
HashVerified
      |
      v
Kompatibilitätsprüfung
      |
      v
Versionsvergleich
      |
      v
AllowUpdate
      |
      v
PlanStatus
      |
      v
Planning-CSV
```

Ende-zu-Ende getestet wurden:

```text
UPDATE + AllowUpdate=False
    -> NOT_APPROVED

UPDATE + AllowUpdate=True
    -> APPROVED

Discovery-Fehler
    -> ERROR
```

Auch `APPROVED` führt im Plan-Modus zu keinerlei Änderung am iLO.

---

# Betriebsarten

## Discovery

Status: Implementiert und getestet

```powershell
.\Update-HPEiLOFirmware.ps1 -Mode Discovery
```

Vollständig read-only.

---

## Plan

Status: Implementiert, getestet und mit v0.2.0 veröffentlicht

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

---

## Update

Status: Entwicklung in v0.3.0

Der Update-Modus wird erst nach isoliertem Single-Server-End-to-End-Test in das Hauptskript integriert.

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
ExpectedSHA256 geprüft
        |
        v
PlanningSHA256 geprüft
        |
        v
CurrentSHA256 geprüft
        |
        v
UpdateReady=True
        |
        v
FWPKG lokal analysieren
        |
        v
PackageHashVerified=True
        |
        v
FirmwareImage bestimmen
        |
        v
FirmwareImage erneut verifizieren
        |
        v
RepositoryOnly Upload
        |
        v
Repository verifizieren
        |
        v
Update Queue kontrollieren
        |
        v
Firmwareinstallation
        |
        v
Update überwachen
        |
        v
Firmwareversion erneut auslesen
        |
        v
Ist = Soll?
```

---

# Sicherheitsprinzipien

- Keine Credentials im Quellcode
- Keine Credentials in Git
- Keine produktiven Serverlisten in Git
- Keine produktiven Firmware-Zieldefinitionen in Git
- Keine Firmwaredateien in Git
- Keine Session-Token in Logs
- Discovery vor Planning
- Planning vor Update
- explizite Serverauswahl
- Enabled=True erforderlich
- AllowUpdate=True erforderlich
- PlanStatus=APPROVED erforderlich
- PreCheck.UpdateReady=True erforderlich
- Updatebedarf und Updatefreigabe getrennt bewerten
- offizieller HPE SHA-256 wird geprüft
- lokale Firmwaredatei wird beim Planning erneut gehasht
- Firmwaredatei wird unmittelbar vor Schreiboperationen erneut geprüft
- vollständige Hashkette muss konsistent sein
- FWPKG wird lokal validiert
- tatsächliches Firmware-Image wird aus payload.json bestimmt
- Firmware-Image wird separat gehasht
- Schreibende Funktionen bleiben von lesenden Funktionen getrennt
- SupportsShouldProcess für kritische Schreiboperationen
- `-WhatIf` vor realen Schreibtests
- ConfirmImpact=High für den Firmwareupload
- UpdateTarget bleibt beim RepositoryOnly-Upload fest auf False
- kein automatisches Downgrade
- CURRENT wird nicht aktualisiert
- NEWER_THAN_TARGET wird nicht heruntergestuft
- fehlgeschlagene PreChecks blockieren jede Schreiboperation
- Redfish-Sessions werden garantiert aufgeräumt
- SUCCESS erst nach erneutem Auslesen der Firmwareversion
- keine Multi-Server-Updates vor abgeschlossenem Single-Server-Test

---

# Entwicklungs- und Testprinzip

Jeder Funktionsbaustein wird einzeln entwickelt:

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

Bekannte PowerShell-Fehlerbilder werden gezielt geprüft, insbesondere statische .NET-Aufrufe:

```powershell
:IsNullOrWhiteSpace(...)
:TryParse(...)
[System.Net.IPAddress]::TryParse(...)
:Round(...)
[System.IO.Path]::GetFileName(...)
[System.StringComparison]::OrdinalIgnoreCase
```

Parser-Test:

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

Erwartet:

```text
0
```

Ab v0.3.0 gilt zusätzlich:

```text
Kein Schreibtest ohne bestandenen Parser-Test.

Kein Schreibtest ohne bestandenen PreCheck.

Kein Schreibtest ohne vorherigen WhatIf-Lauf.

Keine Erweiterung auf mehrere Server vor erfolgreichem
Single-Server-End-to-End-Test.

Nach einem fehlgeschlagenen Schreibversuch erfolgt keine
automatische Wiederholung.
```

---

# Entwicklungsstand

## v0.1.0 - Discovery

Status: Abgeschlossen und veröffentlicht

Git-Tag:

```text
v0.1.0
```

Erledigt:

- [x] Projektstruktur
- [x] .gitignore
- [x] Credential-Initialisierung
- [x] Git-Schutz für Credentials
- [x] CSV-Struktur
- [x] Import-iLOConfiguration.ps1
- [x] Import-iLOCredential.ps1
- [x] Invoke-iLORedfishRequest.ps1
- [x] Redfish GET gegen reales iLO
- [x] HTTP- und Timeout-Fehlerbehandlung
- [x] Test-iLOConnection.ps1
- [x] Connection-Positivtest
- [x] Connection-/Timeout-Negativtest
- [x] Get-iLOSystemInfo.ps1
- [x] System Discovery
- [x] Get-iLOFirmwareInfo.ps1
- [x] Firmware Discovery
- [x] FirmwareInventory
- [x] Write-iLOLog.ps1
- [x] Discovery-Integration
- [x] Verarbeitung mehrerer Server
- [x] Fehlerisolierung
- [x] Discovery-Report
- [x] Git-Checkpoint
- [x] Git-Tag v0.1.0
- [x] GitHub Release v0.1.0

---

## v0.2.0 - Planning

Status: Abgeschlossen und veröffentlicht

Git-Tag:

```text
v0.2.0
```

Erledigt:

- [x] Firmware-Zielkonfiguration
- [x] ExpectedSHA256
- [x] Import-iLOFirmwareTarget.ps1
- [x] Hersteller-Hash verifizieren
- [x] Compare-iLOFirmwareVersion.ps1
- [x] Versionsnormalisierung
- [x] CURRENT
- [x] UPDATE
- [x] NEWER_THAN_TARGET
- [x] Test-iLOFirmwareCompatibility.ps1
- [x] Get-iLOUpdatePlan.ps1
- [x] AllowUpdate separat bewerten
- [x] NOT_APPROVED
- [x] APPROVED
- [x] Planning-Integration
- [x] Planning-CSV
- [x] Discovery-Regressionslauf
- [x] Positiv- und Negativtests
- [x] Multi-Server-Test
- [x] Timeout-/Fehlerfall
- [x] NOT_APPROVED Ende-zu-Ende
- [x] APPROVED Ende-zu-Ende
- [x] bestätigt, dass APPROVED keine Änderung am iLO auslöst
- [x] Git-Checkpoint v0.2.0
- [x] Git-Tag v0.2.0
- [x] GitHub Release v0.2.0

---

## v0.3.0 - Single Server Update

Status: In Entwicklung

Ziel: Kontrolliertes Firmwareupdate auf genau einem explizit ausgewählten HPE iLO.

### Sicherheitsbasis

- [x] Server explizit auswählen
- [x] Server in ilo-hosts.csv prüfen
- [x] Enabled=True prüfen
- [x] AllowUpdate=True prüfen
- [x] DiscoveryStatus=SUCCESS prüfen
- [x] Compatible=True prüfen
- [x] VersionStatus=UPDATE prüfen
- [x] PlanStatus=APPROVED prüfen
- [x] CURRENT blockieren
- [x] NEWER_THAN_TARGET blockieren
- [x] INCOMPATIBLE blockieren
- [x] ERROR blockieren
- [x] Firmwaredatei unmittelbar vor Upload erneut prüfen
- [x] ExpectedSHA256 prüfen
- [x] PlanningSHA256 prüfen
- [x] CurrentSHA256 prüfen
- [x] veränderte Firmwaredatei blockieren
- [x] fehlende Firmwaredatei blockieren

### PreCheck

- [x] Test-iLOUpdatePreCheck.ps1
- [x] strukturiertes Ergebnis
- [x] BlockingReasons
- [x] UpdateReady=True nur bei vollständig bestandenem PreCheck
- [x] realer APPROVED-Positivtest
- [x] echter HPE-Paket-Hash Ende-zu-Ende getestet
- [ ] vollständige Negativtest-Matrix abschließen

### Update-Capabilities

- [x] Get-iLOUpdateCapabilities.ps1
- [x] iLO 4 berücksichtigen
- [x] iLO 5 berücksichtigen
- [x] iLO 6 berücksichtigen
- [x] UpdateService erkennen
- [x] ServiceEnabled
- [x] FirmwareInventory
- [x] SoftwareInventory
- [x] SimpleUpdate
- [x] HttpPushUri
- [x] MultipartHttpPushUri
- [x] Oem.Hpe
- [x] Repository
- [x] Update Task Queue
- [x] Install Sets
- [x] reales iLO 5 3.22 getestet
- [x] Repository read-only untersucht
- [x] Repository-Komponente untersucht
- [x] Queue untersucht
- [x] Install Sets untersucht
- [x] UpdateService-Actions untersucht

### Sessionhandling

- [x] New-iLORedfishSession.ps1
- [x] HTTP 201 getestet
- [x] X-Auth-Token erhalten
- [x] SessionUri ermittelt
- [x] Token nicht protokollieren
- [x] Remove-iLORedfishSession.ps1
- [x] DELETE getestet
- [x] HTTP 200 bestätigt
- [x] try/finally Cleanup

### UpdateService-Überwachung

- [x] Wait-iLOUpdateServiceReady.ps1
- [x] ausschließlich GET
- [x] Idle erkennen
- [x] Complete berücksichtigen
- [x] Error erkennen
- [x] Timeout
- [x] Polling
- [x] realer read-only Test gegen iLO 5

### Firmware Package

- [x] Read-iLOFirmwarePackage.ps1
- [x] FWPKG lokal öffnen
- [x] offiziellen Paket-SHA-256 prüfen
- [x] payload.json lesen
- [x] PackageFormat erkennen
- [x] PackageType erkennen
- [x] DeviceName prüfen
- [x] Version prüfen
- [x] Target-IDs sammeln
- [x] FirmwareImages analysieren
- [x] eindeutiges Firmware-Image bestimmen
- [x] DirectFlashOk prüfen
- [x] FirmwareImageSHA256 direkt im Archiv berechnen
- [x] reales ilo5_323.fwpkg erfolgreich validiert
- [x] ilo5_323.bin als tatsächliches Firmware-Image identifiziert
- [x] Paketvalidierung mit Valid=True abgeschlossen

### Firmware-Image Export

- [ ] Export-iLOFirmwareImage.ps1
- [ ] FirmwareImage aus geprüftem FWPKG extrahieren
- [ ] extrahiertes Binary erneut hashen
- [ ] SHA-256 gegen FirmwareImageSHA256 prüfen
- [ ] falschen Hash blockieren
- [ ] temporäre Datei bei Fehler entfernen
- [ ] ExportVerified=True nur bei vollständiger Übereinstimmung

### RepositoryOnly-Upload

- [x] Send-iLOFirmware.ps1 Grundgerüst
- [x] SupportsShouldProcess
- [x] ConfirmImpact=High
- [x] WhatIf
- [x] PreCheck-Anbindung
- [x] Capability-Anbindung
- [x] Repository vor Upload lesen
- [x] Queue vor Upload lesen
- [x] UpdateRepository=True fest vorgeben
- [x] UpdateTarget=False fest vorgeben
- [x] Redfish-Session verwenden
- [x] garantierter Session-Cleanup
- [x] Upload-Hashprüfung
- [x] 32-MiB-Section-Plan
- [x] SectionPlan bereits im WhatIf sichtbar
- [x] Section-Summe gegen Dateigröße prüfen
- [x] sequenzieller Section-Pfad
- [x] UpdateService-Polling zwischen Sections
- [x] Uploadfehler stoppen weitere Sections
- [x] mehrere fehlgeschlagene FWPKG-Uploads sicher abgefangen
- [x] bei Fehler kein UpdateTarget
- [x] bei Fehler kein Firmwareupdate gestartet
- [x] bei Fehler Session korrekt bereinigt
- [ ] Uploadpfad auf verifiziertes Firmware-Image umstellen
- [ ] Section-Plan für Firmware-Image erzeugen
- [ ] erster RepositoryOnly-Upload des Firmware-Images
- [ ] Repository-Komponente nach Upload verifizieren
- [ ] Queue nach Upload verifizieren
- [ ] bestätigen, dass kein Firmwareupdate gestartet wurde

### Firmwareinstallation

- [ ] Start-iLOFirmwareUpdate.ps1
- [ ] nur verifizierte Repository-Komponente zulassen
- [ ] nur PlanStatus=APPROVED zulassen
- [ ] Update Task erzeugen
- [ ] Task-/Job-ID erfassen
- [ ] Startfehler behandeln

### Überwachung

- [ ] Wait-iLOFirmwareUpdate.ps1
- [ ] Update-Task überwachen
- [ ] Timeout
- [ ] iLO-Neustart erkennen
- [ ] temporäre Nichterreichbarkeit behandeln
- [ ] Wiedererreichbarkeit prüfen

### Verifikation

- [ ] Test-iLOFirmwareUpdateResult.ps1
- [ ] Firmwareversion nach Update erneut lesen
- [ ] Zielversion vergleichen
- [ ] SUCCESS ausschließlich bei bestätigter Zielversion
- [ ] FAILED bei abweichender Version
- [ ] Abschlussstatus protokollieren

### End-to-End-Test

- [x] dedizierten Testserver festgelegt
- [x] Server mit AllowUpdate=True freigegeben
- [x] Planning für Testserver
- [x] Update-PreCheck erfolgreich
- [x] Update-Capabilities erfolgreich
- [x] Repository und Queue vor Schreibtest geprüft
- [x] Session Create/Delete gegen reales iLO getestet
- [ ] verifiziertes Firmware-Image bereitstellen
- [ ] RepositoryOnly-Upload des Firmware-Images
- [ ] Repository-Komponente verifizieren
- [ ] Firmwareupdate starten
- [ ] Update überwachen
- [ ] iLO-Wiedererreichbarkeit bestätigen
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

Status: Geplant

- [ ] mehrere Server im Update-Modus verarbeiten
- [ ] sequenziellen Rollout implementieren
- [ ] Parallelupdates standardmäßig verhindern
- [ ] Fehlerbehandlung pro Server
- [ ] Retry-Konzept
- [ ] Resume-Konzept
- [ ] bereits erfolgreich aktualisierte Server erkennen
- [ ] fehlgeschlagene Server getrennt ausweisen
- [ ] Abschlussreport
- [ ] Discovery-/Planning-/Update-Regressionslauf
- [ ] Git-Checkpoint v0.4.0
- [ ] Git-Tag v0.4.0
- [ ] GitHub Release v0.4.0

---

# Nächster Schritt

v0.1.0 Discovery und v0.2.0 Planning sind abgeschlossen und veröffentlicht.

v0.3.0 Single Server Update befindet sich in aktiver Entwicklung.

Discovery, Planning, PreCheck, Capability Discovery, Sessionhandling und die lokale Analyse des HPE Firmware Package sind bereits funktionsfähig.

Die Analyse des realen:

```text
ilo5_323.fwpkg
```

hat bestätigt, dass das FWPKG ein verifizierter Container ist und als tatsächliches Firmware-Image:

```text
ilo5_323.bin
```

enthält.

Der nächste Baustein ist deshalb:

```text
functions\Export-iLOFirmwareImage.ps1
```

Ziel:

```text
verifiziertes ilo5_323.fwpkg
        |
        v
Read-iLOFirmwarePackage
        |
        v
ilo5_323.bin bestimmen
        |
        v
Image kontrolliert extrahieren
        |
        v
FirmwareImageSHA256 erneut berechnen
        |
        v
Hash identisch?
    +---+---+
    |       |
   Ja      Nein
    |       |
    v       v
Export    BLOCKED
Verified
```

Erst das erfolgreich exportierte und erneut verifizierte Firmware-Image wird an `Send-iLOFirmware.ps1` übergeben.

Der bisherige Upload des vollständigen FWPKG wird nicht weiterverfolgt.

Nach erfolgreichem RepositoryOnly-Upload des Firmware-Images wird ausschließlich per GET geprüft:

```text
Repository enthält Firmware-Image
Update Task Queue unverändert
UpdateTarget=False
UpdateStarted=False
```

Erst danach beginnt die Implementierung der eigentlichen Firmwareinstallation.