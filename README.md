# HPE iLO Update

PowerShell-basiertes Werkzeug zur zentralen Inventarisierung, Prüfung, Planung und späteren Aktualisierung der iLO-Firmware auf mehreren HPE ProLiant Servern.

Das Projekt verfolgt einen kontrollierten und modularen Ansatz. Komplexere Funktionen werden getrennt entwickelt, einzeln getestet und anschließend in das Hauptskript integriert.

> Aktueller Entwicklungsstand: v0.2.0 - Planning
>
> v0.1.0 Discovery ist abgeschlossen und als Git-Tag sowie GitHub Release verfügbar.
>
> v0.2.0 erweitert das Projekt um eine vollständige read-only Update-Planung. Firmware-Updates werden weiterhin nicht durchgeführt.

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
8. Firmwaredatei und SHA-256 prüfen
9. Firmware-Kompatibilität prüfen
10. Installierte Firmware mit der Zielversion vergleichen
11. Update-Plan erzeugen
12. Administrative Freigabe über `AllowUpdate` getrennt bewerten
13. Firmware in einer späteren Version sequenziell aktualisieren
14. Ergebnis verifizieren und protokollieren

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

Damit existiert vor der ersten schreibenden Firmwareoperation ein vollständig getesteter Discovery- und Planning-Unterbau.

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
│   └── Get-iLOUpdatePlan.ps1
│
├── firmware\
│   └── README.md
│
└── logs\
    └── .gitkeep
```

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
- geeigneter iLO-Benutzer
- lokale HPE iLO Firmware für Planning und spätere Update-Funktionen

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
| `AllowUpdate` | Administrative Freigabe für einen späteren Firmware-Update |

Für einen späteren Firmware-Update müssen grundsätzlich beide Werte gesetzt sein:

```text
Enabled=True
AllowUpdate=True
```

Standardmäßig gilt:

```text
AllowUpdate=False
```

Die Aufnahme eines Servers in die CSV führt niemals automatisch zu einem Firmware-Update.

Im Plan-Modus beeinflusst `AllowUpdate` ausschließlich die Planentscheidung. Es wird weiterhin keine Änderung am iLO durchgeführt.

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

Struktur:

```csv
iLOGeneration,TargetVersion,FirmwareFile,Enabled
iLO 5,3.30,ilo5_330.bin,True
```

Die Werte im Beispiel dienen nur zur Darstellung der Struktur und stellen keine Empfehlung für eine bestimmte HPE Firmwareversion dar.

### Felder

| Feld | Bedeutung |
|---|---|
| `iLOGeneration` | Ziel-iLO-Generation, zum Beispiel `iLO 5` |
| `TargetVersion` | gewünschte Firmware-Zielversion |
| `FirmwareFile` | Dateiname der lokalen Firmwaredatei |
| `Enabled` | Zieldefinition ist für Planning aktiviert |

Die Funktion `Import-iLOFirmwareTarget.ps1` prüft:

- Zielkonfiguration vorhanden
- Pflichtfelder vorhanden
- gültige iLO-Generation
- gültige Zielversion
- Firmwaredateiname
- `Enabled` als Boolean
- Firmwaredatei vorhanden
- SHA-256 der Firmwaredatei
- doppelte iLO-Generationen

Firmwaredateien selbst werden nicht in Git gespeichert.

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

Zum Laden wird folgende Funktion verwendet:

```text
functions\Import-iLOCredential.ps1
```

Die Funktion prüft:

- Credential-Datei vorhanden
- erfolgreicher CLIXML-Import
- Rückgabe ist ein PSCredential
- Benutzername vorhanden
- Kennwort liegt als SecureString vor

Credentials oder Passwortinhalte werden nicht protokolliert.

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
- Boolean-Werte in System.Boolean konvertieren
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

Status: Implementiert und getestet

Zentrale Redfish-Kommunikationsschicht.

Der aktuelle Entwicklungsstand unterstützt ausschließlich:

```text
HTTP GET
```

Damit sind v0.1.0 und v0.2.0 technisch read-only.

Implementiert sind:

- HTTPS
- HTTP Basic Authentication
- PSCredential
- Timeout
- optionales SkipCertificateCheck
- Pfadvalidierung
- HTTP-Fehlerbehandlung
- Netzwerk- und Timeoutfehler
- strukturierte Rückgabe der Redfish-Antwort

---

## Test-iLOConnection.ps1

Status: Implementiert und getestet

Die Funktion prüft:

- Redfish Service Root erreichbar
- Redfish verfügbar
- Authentifizierung erfolgreich
- Hersteller
- Produkt
- Redfish-Version
- Systems-Endpunkt
- Managers-Endpunkt
- UpdateService-Endpunkt

Ein einzelnes nicht erreichbares iLO beendet nicht den gesamten Lauf.

---

## Get-iLOSystemInfo.ps1

Status: Implementiert und getestet

Ausgelesen werden:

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

Die Redfish-Systemressource wird dynamisch über die Systems Collection ermittelt.

---

## Get-iLOFirmwareInfo.ps1

Status: Implementiert und getestet

Die Funktion ermittelt dynamisch:

```text
Managers Collection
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

Ausgelesen werden unter anderem:

- Manager URI
- Manager Name
- Manager Model
- installierte iLO-Firmwareversion
- UpdateService URI
- FirmwareInventory URI
- Anzahl Firmware-Komponenten
- Firmwareinventar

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

Credentials und SecureString-Inhalte werden nicht protokolliert.

---

## Import-iLOFirmwareTarget.ps1

Status: Implementiert und getestet

Die Funktion lädt und validiert die Firmware-Zieldefinition.

Geprüft werden unter anderem:

- CSV-Struktur
- iLO-Generation
- Zielversion
- Firmwaredateiname
- Enabled
- Firmwaredatei vorhanden
- SHA-256
- doppelte Zieldefinitionen

Die Funktion verändert weder Firmwaredateien noch iLO-Systeme.

---

## Compare-iLOFirmwareVersion.ps1

Status: Implementiert und getestet

Die Funktion normalisiert und vergleicht Firmwareversionen semantisch.

Beispiel:

```text
InstalledVersion : 3.22 Sep 21 2026
TargetVersion    : 3.30

InstalledNormalized : 3.22
TargetNormalized    : 3.30
VersionStatus       : UPDATE
```

Unterstützte Ergebnisse:

```text
UPDATE
CURRENT
NEWER_THAN_TARGET
```

Der Vergleich erfolgt über `System.Version` und nicht als Stringvergleich.

Ein automatisches Downgrade wird nicht abgeleitet.

---

## Test-iLOFirmwareCompatibility.ps1

Status: Implementiert und getestet

Die Funktion prüft die grundsätzliche technische Verwendbarkeit eines Firmware-Targets für ein erkanntes iLO.

Unter anderem werden geprüft:

- Target aktiviert
- iLO-Generation
- Zielversion
- Firmwaredatei vorhanden
- SHA-256 vorhanden und gültig
- erkannte iLO-Generation entspricht dem Target

Mögliche Ergebnisse sind unter anderem:

```text
COMPATIBLE
TARGET_DISABLED
WRONG_ILO_GENERATION
FIRMWARE_FILE_NOT_FOUND
FIRMWARE_HASH_MISSING
FIRMWARE_HASH_INVALID
```

`AllowUpdate` und der eigentliche Versionsvergleich gehören bewusst nicht zu dieser Funktion.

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

Die technische Updateentscheidung und die administrative Freigabe bleiben getrennt.

Mögliche PlanStatus-Werte:

```text
APPROVED
NOT_APPROVED
CURRENT
NEWER_THAN_TARGET
INCOMPATIBLE
ERROR
```

### Bedeutung

`APPROVED`

Ein Update ist technisch erforderlich, kompatibel und über `AllowUpdate=True` administrativ freigegeben.

`NOT_APPROVED`

Ein Update ist technisch erforderlich und kompatibel, aber `AllowUpdate=False`.

`CURRENT`

Die installierte Version entspricht der Zielversion.

`NEWER_THAN_TARGET`

Die installierte Firmware ist neuer als das konfigurierte Target. Es wird kein Downgrade geplant.

`INCOMPATIBLE`

Das Firmware-Target passt technisch nicht zum erkannten iLO.

`ERROR`

Der Plan kann aufgrund einer fehlerhaften Discovery oder nicht auswertbarer Daten nicht erstellt werden.

Auch `APPROVED` führt in v0.2.0 zu keinerlei Änderung am iLO.

---

# Hauptskript

## Update-HPEiLOFirmware.ps1

Status: Discovery implementiert, Planning implementiert und im Multi-Server-Lauf getestet

Unterstützte Modi:

```text
Discovery
Plan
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

Der Discovery-Modus aus v0.1.0 wurde nach der Erweiterung erneut erfolgreich als Regressionstest ausgeführt.

Der Plan-Modus führt dieselbe Live-Discovery aus und erzeugt anschließend pro erfolgreich erkanntem iLO eine read-only Planentscheidung.

Ein Fehler auf einem Server beendet weder Discovery noch Planning für die übrigen Server.

---

## Discovery-Report

Der Discovery-Modus erzeugt:

```text
logs\ilo-discovery_YYYYMMDD_HHMMSS.log
logs\ilo-discovery_YYYYMMDD_HHMMSS.csv
```

Der CSV-Report enthält unter anderem:

- Hostname
- IP-Adresse
- Status
- Erreichbarkeit
- Authentifizierungsstatus
- Hersteller
- Produkt
- Modell
- Seriennummer
- SKU
- UUID
- Power State
- BIOS-Version
- iLO-Modell
- installierte iLO-Firmware
- Anzahl FirmwareInventory-Einträge
- Laufzeit
- Fehlerbeschreibung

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
- installierte Firmwareversion
- normalisierte installierte Version
- TargetGeneration
- TargetVersion
- normalisierte Zielversion
- FirmwareFile
- FirmwarePath
- FirmwareSHA256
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

Der vollständige Ablauf wurde mit mehreren Servereinträgen getestet.

Erfolgreiche und nicht erreichbare Server können innerhalb desselben Durchlaufs verarbeitet werden.

Ein Timeout eines einzelnen Systems beendet den Gesamtlauf nicht.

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
Firmwaredatei und SHA-256
      |
      v
Kompatibilitätsprüfung
      |
      v
Semantischer Versionsvergleich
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

Der vollständige Plan-Modus wurde mit mehreren Servern getestet.

Im aktuellen integrierten Test ergaben sich unter anderem:

```text
3.22 -> 3.30
AllowUpdate=False
VersionStatus=UPDATE
PlanStatus=NOT_APPROVED
```

Ein nicht erreichbares System wurde als:

```text
PlanStatus=ERROR
```

ausgewiesen, ohne den Gesamtlauf abzubrechen.

Die verwendete Zielversion und Test-Firmwaredatei dienen ausschließlich dem Funktionstest des Planning-Workflows.

---

# Betriebsarten

## Discovery

Status: Implementiert und getestet

```powershell
.\Update-HPEiLOFirmware.ps1 -Mode Discovery
```

Der Discovery-Modus ist vollständig read-only.

---

## Plan

Status: Implementiert und im Multi-Server-Test erfolgreich

```powershell
.\Update-HPEiLOFirmware.ps1 -Mode Plan
```

Ablauf:

```text
Discovery
    |
    v
Installierte iLO-Version
    |
    +--------------------+
    |                    |
    v                    v
Firmwaredatei       Zieldefinition
    |                    |
    +---------+----------+
              |
              v
     Kompatibilität prüfen
              |
              v
      Ist-/Soll-Vergleich
              |
              v
        AllowUpdate
              |
              v
         Update-Plan
```

Der Plan-Modus ist vollständig read-only.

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

`VersionStatus` beschreibt den technischen Versionszustand.

`AllowUpdate` beschreibt die administrative Freigabe.

`PlanStatus` führt beide Informationen zu einer read-only Planentscheidung zusammen.

Auch `PlanStatus=APPROVED` löst in v0.2.0 keinerlei Firmwareänderung aus.

---

## Update

Status: Noch nicht implementiert

```powershell
.\Update-HPEiLOFirmware.ps1 -Mode Update
```

Dieser Modus wird erst ab v0.3.0 entwickelt.

Vorgesehener Ablauf:

```text
Update-Plan
    |
    v
PreCheck
    |
    v
AllowUpdate?
    |
    v
Firmware kompatibel?
    |
    v
Firmware übertragen
    |
    v
Update starten
    |
    v
iLO-Neustart
    |
    v
Wiedererreichbarkeit
    |
    v
Version erneut auslesen
    |
    v
Verifikation
```

Updates sollen standardmäßig sequenziell stattfinden.

---

## Sicherheitsprinzipien

- Keine Credentials im Quellcode
- Keine Credentials in Git
- Keine produktiven Serverlisten in Git
- Keine produktiven Firmware-Zieldefinitionen in Git
- Keine Firmwaredateien in Git
- Discovery vor Planning
- Planning vor Update
- Schreibende Funktionen getrennt von lesenden Funktionen
- Explizite Update-Freigabe über AllowUpdate
- Updatebedarf und Updatefreigabe werden getrennt bewertet
- Kein automatisches Downgrade
- Updates standardmäßig sequenziell
- Fehler eines Servers dürfen den gesamten Lauf nicht beenden
- Firmwareversion nach einem späteren Update erneut überprüfen
- Neue Funktionen einzeln testen, bevor sie integriert werden
- v0.1.0 und v0.2.0 verwenden ausschließlich Redfish GET

---

## Entwicklungs- und Testprinzip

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

Bekannte PowerShell-Fehlerbilder werden vor einem Funktionstest gezielt geprüft.

Dazu gehören insbesondere statische .NET-Aufrufe wie:

```powershell
:IsNullOrWhiteSpace(...)
:TryParse(...)
[System.Net.IPAddress]::TryParse(...)
:Round(...)
```

Vor Integrationsläufen wird das Hauptskript zusätzlich mit dem PowerShell-Parser geprüft:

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

Erwartetes Ergebnis:

```text
0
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
- [x] positiver Connection-Test
- [x] negativer Connection- und Timeout-Test
- [x] Get-iLOSystemInfo.ps1
- [x] System Discovery gegen realen DL380
- [x] Get-iLOFirmwareInfo.ps1
- [x] Firmware Discovery gegen realen DL380
- [x] FirmwareInventory
- [x] Write-iLOLog.ps1
- [x] Discovery-Integration in Update-HPEiLOFirmware.ps1
- [x] Verarbeitung mehrerer CSV-Server
- [x] Fehlerisolierung pro Server
- [x] Discovery-Abschlussreport
- [x] Git-Checkpoint
- [x] Git-Tag v0.1.0
- [x] GitHub Release v0.1.0

---

## v0.2.0 - Planning

Status: Funktional abgeschlossen, Release-Vorbereitung

Ziel: Vollständige read-only Planung eines späteren iLO-Firmwareupdates.

Erledigt:

- [x] Firmware-Zielkonfiguration definieren
- [x] config\ilo-firmware-targets.example.csv erstellen
- [x] Import-iLOFirmwareTarget.ps1
- [x] Firmwaredatei auf Existenz prüfen
- [x] SHA-256 der Firmwaredatei ermitteln
- [x] Compare-iLOFirmwareVersion.ps1
- [x] Versionsnormalisierung implementieren
- [x] Versionsvergleich testen
- [x] CURRENT erkennen
- [x] UPDATE erkennen
- [x] NEWER_THAN_TARGET erkennen
- [x] Test-iLOFirmwareCompatibility.ps1
- [x] Get-iLOUpdatePlan.ps1
- [x] AllowUpdate separat bewerten
- [x] NOT_APPROVED ausweisen
- [x] APPROVED ausweisen
- [x] Planning-Modus in Update-HPEiLOFirmware.ps1 integrieren
- [x] Planning-CSV erzeugen
- [x] Discovery-Regressionslauf nach Planning-Integration
- [x] Positiv- und Negativtests
- [x] Gesamttest über mehrere Server
- [x] Timeout- und Fehlerfall im integrierten Planning
- [x] NOT_APPROVED Ende-zu-Ende getestet
- [x] APPROVED Ende-zu-Ende getestet
- [x] bestätigt, dass APPROVED keine Änderung am iLO auslöst
- [x] README für v0.2.0 aktualisiert

Offen:

- [ ] Git-Checkpoint v0.2.0
- [ ] Git-Tag v0.2.0
- [ ] GitHub Release v0.2.0

Nicht Bestandteil von v0.2.0:

- [ ] Firmware hochladen
- [ ] Redfish POST verwenden
- [ ] Redfish PATCH verwenden
- [ ] UpdateService verändern
- [ ] iLO neu starten
- [ ] Firmware installieren

## v0.3.0 - Single Server Update

Status: Geplant

- [ ] Firmware-Upload
- [ ] PreChecks für schreibenden Modus
- [ ] Update nur bei PlanStatus APPROVED
- [ ] Update eines explizit freigegebenen Testservers
- [ ] Update-Status überwachen
- [ ] iLO-Neustart erkennen
- [ ] Wiedererreichbarkeit prüfen
- [ ] Firmwareversion erneut auslesen
- [ ] Update verifizieren
- [ ] Fehler- und Recovery-Szenarien testen

---

## v0.4.0 - Rollout

Status: Geplant

- [ ] mehrere Server verarbeiten
- [ ] sequenzieller Rollout
- [ ] Fehlerbehandlung
- [ ] Retry
- [ ] Resume
- [ ] Abschlussreport

---

# Nächster Schritt

Die Discovery- und Planning-Kette ist integriert und im Multi-Server-Lauf erfolgreich getestet.

Vor Abschluss von v0.2.0 wird noch ein vollständiger Ende-zu-Ende-Test für:

```text
VersionStatus=UPDATE
AllowUpdate=True
PlanStatus=APPROVED
```

durchgeführt.

Dabei muss bestätigt werden, dass auch `APPROVED` im Plan-Modus ausschließlich eine read-only Planentscheidung darstellt und keinerlei Änderung am HPE iLO auslöst.

Anschließend folgen:

```text
README final prüfen
Git-Checkpoint v0.2.0
Git-Tag v0.2.0
GitHub Release v0.2.0
```

Erst danach beginnt v0.3.0 mit den ersten bewusst schreibenden Firmwareoperationen.