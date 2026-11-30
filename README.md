# HPE iLO Update

PowerShell-basiertes Werkzeug zur zentralen Inventarisierung, Prüfung, Planung und kontrollierten Aktualisierung der iLO-Firmware auf mehreren HPE ProLiant Servern.

Das Projekt verfolgt einen kontrollierten und modularen Ansatz. Komplexere Funktionen werden getrennt entwickelt, einzeln getestet und anschließend in das Hauptskript integriert.

> Aktueller Entwicklungsstand: v0.3.0 - Single Server Update
>
> v0.1.0 Discovery ist abgeschlossen und als Git-Tag sowie GitHub Release verfügbar.
>
> v0.2.0 Planning ist abgeschlossen und als Git-Tag sowie GitHub Release verfügbar.
>
> Mit v0.3.0 beginnt erstmals die Entwicklung bewusst schreibender Firmwarefunktionen. Der Update-Modus wird zunächst auf genau einen explizit ausgewählten Server pro Lauf beschränkt.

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
13. Update-PreCheck durchführen
14. Firmware auf genau ein explizit freigegebenes iLO übertragen
15. Firmwareupdate starten und überwachen
16. Wiedererreichbarkeit des iLO prüfen
17. Installierte Firmwareversion erneut auslesen
18. Update-Ergebnis verifizieren und protokollieren
19. Erst in einer späteren Version mehrere Server sequenziell aktualisieren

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

v0.3.0 führt Schreiboperationen bewusst nur für einen einzelnen, explizit ausgewählten Server ein.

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
- getrennte Funktionen für Upload, Update, Überwachung und Verifikation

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

Die zusätzlichen v0.3.0-Funktionen werden schrittweise implementiert.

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
- lokale HPE iLO Firmware für Planning und Update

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

Im Plan-Modus beeinflusst `AllowUpdate` ausschließlich die Planentscheidung.

Im Update-Modus wird `AllowUpdate=True` zu einer zwingenden Voraussetzung. Die explizite Auswahl eines Servers darf diese Prüfung niemals umgehen.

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

In v0.3.0 wird die Firmwaredatei unmittelbar vor dem Upload erneut geprüft und erneut gehasht. Eine seit Planning veränderte Firmwaredatei muss den Updatevorgang blockieren.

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

Status: Implementiert und für read-only Zugriffe getestet

Zentrale Redfish-Kommunikationsschicht.

Bis einschließlich v0.2.0 unterstützt die Funktion ausschließlich:

```text
HTTP GET
```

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

Im Rahmen von v0.3.0 wird die Funktion kontrolliert ausschließlich um die tatsächlich für den HPE iLO Firmwareupdate benötigten HTTP-Methoden erweitert.

Das bestehende GET-Verhalten muss dabei unverändert erhalten bleiben.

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
InstalledVersion    : 3.22 Sep 21 2026
TargetVersion       : 3.30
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

In v0.2.0 wurde bestätigt, dass auch `APPROVED` ausschließlich eine read-only Planentscheidung ist.

---

# Geplante v0.3.0-Funktionen

## Test-iLOUpdatePreCheck.ps1

Status: Als Nächstes

Die Funktion bildet die letzte Sicherheitsschranke vor jeder schreibenden Redfish-Operation.

Mindestens folgende Bedingungen müssen erfüllt sein:

```text
Server explizit ausgewählt
Enabled=True
AllowUpdate=True
DiscoveryStatus=SUCCESS
Compatible=True
VersionStatus=UPDATE
PlanStatus=APPROVED
FirmwareExists=True
SHA-256 gültig
SHA-256 seit Planning unverändert
```

Nur dann darf zurückgegeben werden:

```text
UpdateReady=True
```

Andernfalls:

```text
UpdateReady=False
```

mit eindeutigem Blockierungsgrund.

---

## Send-iLOFirmware.ps1

Status: Geplant

Aufgaben:

- PreCheck-Ergebnis prüfen
- Firmwaredatei erneut prüfen
- SHA-256 erneut berechnen
- Firmware ausschließlich bei `UpdateReady=True` übertragen
- Upload-Ergebnis strukturiert zurückgeben
- Uploadfehler protokollieren

Der konkrete Uploadmechanismus wird erst nach Untersuchung des vom realen HPE iLO 5 bereitgestellten UpdateService festgelegt.

---

## Start-iLOFirmwareUpdate.ps1

Status: Geplant

Aufgaben:

- Firmwareinstallation kontrolliert starten
- PlanStatus erneut berücksichtigen
- Update-Task oder Job-ID erfassen
- unmittelbare Startfehler erkennen
- Ergebnis strukturiert zurückgeben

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
- Ist-/Soll-Vergleich durchführen
- Erfolg nur bei bestätigter Zielversion melden
- abweichende Firmwareversion als Fehler behandeln

---

# Hauptskript

## Update-HPEiLOFirmware.ps1

Status:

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

Geplanter Aufruf für v0.3.0:

```powershell
.\Update-HPEiLOFirmware.ps1 `
    -Mode Update `
    -Server "ilo-server01.example.local" `
    -SkipCertificateCheck
```

Der Update-Modus wird zunächst auf genau einen explizit angegebenen Server pro Lauf begrenzt.

Die explizite Serverauswahl ersetzt niemals:

```text
Enabled=True
AllowUpdate=True
PlanStatus=APPROVED
```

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

Unter anderem wurden Ende-zu-Ende erfolgreich geprüft:

```text
UPDATE + AllowUpdate=False
    -> NOT_APPROVED

UPDATE + AllowUpdate=True
    -> APPROVED

Discovery-Fehler
    -> ERROR
```

Auch bei:

```text
PlanStatus=APPROVED
```

wurden keinerlei Änderungen am HPE iLO durchgeführt.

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

`VersionStatus` beschreibt den technischen Versionszustand.

`AllowUpdate` beschreibt die administrative Freigabe.

`PlanStatus` führt beide Informationen zu einer read-only Planentscheidung zusammen.

---

## Update

Status: Entwicklung in v0.3.0

Der Update-Modus führt erstmals bewusst schreibende Redfish-Operationen aus.

Für v0.3.0 wird er auf genau einen explizit angegebenen Server pro Lauf beschränkt.

Geplanter Aufruf:

```powershell
.\Update-HPEiLOFirmware.ps1 `
    -Mode Update `
    -Server "ilo-server01.example.local" `
    -SkipCertificateCheck
```

### Sicherheitskette

```text
Server explizit angegeben
        |
        v
Server in Konfiguration vorhanden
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
Firmwaredatei vorhanden
        |
        v
SHA-256 erneut berechnen
        |
        v
SHA-256 entspricht Planning-Stand
        |
        v
UpdateReady=True
```

Folgende Zustände müssen ein Update blockieren:

```text
Server nicht eindeutig ausgewählt
Enabled=False
AllowUpdate=False
DiscoveryStatus ungleich SUCCESS
CURRENT
NEWER_THAN_TARGET
INCOMPATIBLE
ERROR
Firmwaredatei fehlt
SHA-256 ungültig
SHA-256 seit Planning verändert
PlanStatus ungleich APPROVED
```

### Geplanter Update-Ablauf

```text
Read-only Planning
        |
        v
Update-PreCheck
        |
        v
Firmwaredatei erneut prüfen
        |
        v
SHA-256 erneut berechnen
        |
        v
Firmware übertragen
        |
        v
Update starten
        |
        v
Update-Status überwachen
        |
        v
iLO-Wiedererreichbarkeit prüfen
        |
        v
Firmwareversion erneut auslesen
        |
        v
Ist-/Soll-Vergleich
        |
    +---+---+
    |       |
 SUCCESS  FAILED
```

SUCCESS darf erst gesetzt werden, nachdem die installierte Firmwareversion erneut über Redfish ausgelesen und gegen die Zielversion verifiziert wurde.

---

# Sicherheitsprinzipien

- Keine Credentials im Quellcode
- Keine Credentials in Git
- Keine produktiven Serverlisten in Git
- Keine produktiven Firmware-Zieldefinitionen in Git
- Keine Firmwaredateien in Git
- Discovery vor Planning
- Planning vor Update
- Schreibende Funktionen werden erst ab v0.3.0 eingeführt
- Schreibende Funktionen bleiben von lesenden Funktionen getrennt
- v0.3.0 verarbeitet im Update-Modus genau einen explizit angegebenen Server
- Die Serverauswahl ersetzt niemals Enabled oder AllowUpdate
- Explizite Update-Freigabe über AllowUpdate
- PlanStatus=APPROVED ist zwingende Voraussetzung für ein Update
- Updatebedarf und Updatefreigabe werden getrennt bewertet
- Firmwaredatei und SHA-256 werden unmittelbar vor dem Upload erneut geprüft
- Eine seit Planning veränderte Firmwaredatei wird blockiert
- CURRENT wird nicht aktualisiert
- NEWER_THAN_TARGET wird nicht heruntergestuft
- Kein automatisches Downgrade
- Ein fehlgeschlagener PreCheck verhindert jede schreibende Redfish-Operation
- Fehler eines Servers dürfen Discovery und Planning nicht abbrechen
- Firmwareversion wird nach einem Update erneut ausgelesen
- SUCCESS wird erst nach bestätigter Zielversion gesetzt
- Neue Funktionen werden einzeln getestet, bevor sie integriert werden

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

Ab v0.3.0 gilt zusätzlich:

```text
Kein Schreibtest vor bestandenem PreCheck.
Keine Erweiterung auf mehrere Server vor erfolgreichem Single-Server-Test.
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

Status: Abgeschlossen und veröffentlicht

Git-Tag:

```text
v0.2.0
```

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
- [x] Git-Checkpoint v0.2.0
- [x] Git-Tag v0.2.0
- [x] GitHub Release v0.2.0

---

## v0.3.0 - Single Server Update

Status: In Entwicklung

Ziel: Kontrolliertes Firmwareupdate auf genau einem explizit ausgewählten HPE iLO.

v0.3.0 ist der erste Entwicklungsstand, der schreibende Redfish-Operationen enthalten wird.

### Sicherheitsbasis

- [x] Server muss explizit ausgewählt sein
- [x] Server muss in ilo-hosts.csv vorhanden sein
- [x] Enabled=True zwingend prüfen
- [x] AllowUpdate=True zwingend prüfen
- [x] DiscoveryStatus=SUCCESS zwingend prüfen
- [x] Compatible=True zwingend prüfen
- [x] VersionStatus=UPDATE zwingend prüfen
- [x] PlanStatus=APPROVED zwingend prüfen
- [x] CURRENT blockieren
- [x] NEWER_THAN_TARGET blockieren
- [x] INCOMPATIBLE blockieren
- [x] ERROR blockieren
- [x] Firmwaredatei unmittelbar vor Upload erneut prüfen
- [x] SHA-256 unmittelbar vor Upload erneut berechnen
- [x] offiziellen HPE ExpectedSHA256 prüfen
- [x] Planning-SHA-256 gegen ExpectedSHA256 prüfen
- [x] aktuellen SHA-256 gegen ExpectedSHA256 prüfen
- [x] aktuellen SHA-256 gegen Planning-Stand prüfen
- [x] veränderte Firmwaredatei blockieren
- [x] fehlende Firmwaredatei blockieren

### PreCheck

- [x] Test-iLOUpdatePreCheck.ps1
- [x] strukturiertes PreCheck-Ergebnis definieren
- [x] BlockingReasons sammeln
- [x] UpdateReady=True nur bei vollständig bestandenem PreCheck
- [x] Blockierungsgründe eindeutig ausweisen
- [x] echter HPE-Firmware-Hash Ende-zu-Ende getestet
- [x] PreCheck mit realem APPROVED-Server erfolgreich
- [ ] Negativtest für AllowUpdate=False
- [ ] Negativtest für CURRENT
- [ ] Negativtest für NEWER_THAN_TARGET
- [ ] Negativtest für inkompatibles Target
- [ ] Negativtest für fehlende Firmwaredatei
- [ ] Negativtest für geänderten SHA-256

### HPE Redfish UpdateService

- [ ] UpdateService-Capabilities des realen iLO 5 read-only untersuchen
- [ ] unterstützten Firmware-Uploadmechanismus ermitteln
- [ ] unterstützten Installationsmechanismus ermitteln
- [ ] verwendete Redfish-Endpunkte dokumentieren
- [ ] erforderliche HTTP-Methoden dokumentieren
- [ ] erforderliche Berechtigungen prüfen

### Redfish-Schreibschicht

- [ ] Invoke-iLORedfishRequest kontrolliert erweitern
- [ ] nur tatsächlich benötigte HTTP-Methoden freigeben
- [ ] GET-Verhalten unverändert erhalten
- [ ] HTTP-Fehlerbehandlung für Schreiboperationen ergänzen
- [ ] schreibende und lesende Requests eindeutig protokollieren

### Firmwareübertragung

- [ ] Send-iLOFirmware.ps1
- [ ] Firmware unmittelbar vor Upload erneut hashen
- [ ] Upload ausschließlich nach bestandenem PreCheck
- [ ] Uploadfehler erkennen
- [ ] Firmware-Upload protokollieren

### Firmwareinstallation

- [ ] Start-iLOFirmwareUpdate.ps1
- [ ] Update nur bei PlanStatus=APPROVED starten
- [ ] Update-Task beziehungsweise Job-ID erfassen
- [ ] Startfehler kontrolliert behandeln

### Überwachung

- [ ] Wait-iLOFirmwareUpdate.ps1
- [ ] Update-Status überwachen
- [ ] Timeout definieren
- [ ] iLO-Neustart erkennen
- [ ] temporäre Nichterreichbarkeit korrekt behandeln
- [ ] Wiedererreichbarkeit prüfen

### Verifikation

- [ ] Test-iLOFirmwareUpdateResult.ps1
- [ ] Firmwareversion nach Update erneut auslesen
- [ ] Zielversion mit installierter Version vergleichen
- [ ] SUCCESS nur bei bestätigter Zielversion
- [ ] FAILED bei abweichender Version
- [ ] Abschlussstatus protokollieren

### End-to-End-Test

- [ ] genau einen dedizierten Testserver auswählen
- [ ] Server explizit mit AllowUpdate=True freigeben
- [ ] Planning unmittelbar vor Update erneut durchführen
- [ ] Update-PreCheck erfolgreich durchführen
- [ ] Firmware auf Test-iLO übertragen
- [ ] Firmwareupdate starten
- [ ] Update überwachen
- [ ] iLO-Wiedererreichbarkeit bestätigen
- [ ] Firmwareversion verifizieren
- [ ] vollständigen Update-Report prüfen

### Abschluss v0.3.0

- [ ] Discovery-Regressionslauf
- [ ] Planning-Regressionslauf
- [ ] README aktualisieren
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
- [ ] Discovery- und Planning-Regressionslauf
- [ ] Git-Checkpoint v0.4.0
- [ ] Git-Tag v0.4.0
- [ ] GitHub Release v0.4.0

---

# Nächster Schritt

v0.1.0 Discovery und v0.2.0 Planning sind abgeschlossen und veröffentlicht.

Mit v0.3.0 beginnt erstmals die Entwicklung schreibender Firmwarefunktionen.

Der erste Baustein ist bewusst noch vollständig read-only:

```text
functions\Test-iLOUpdatePreCheck.ps1
```

Die Funktion bildet die letzte Sicherheitsschranke vor jeder schreibenden Operation.

Ein Update darf nur vorbereitet werden, wenn mindestens folgende Bedingungen erfüllt sind:

```text
Server explizit ausgewählt
Enabled=True
AllowUpdate=True
DiscoveryStatus=SUCCESS
Compatible=True
VersionStatus=UPDATE
PlanStatus=APPROVED
FirmwareExists=True
SHA-256 gültig
SHA-256 seit Planning unverändert
```

Erwartetes positives Ergebnis:

```text
UpdateReady=True
```

Jede nicht erfüllte Voraussetzung muss stattdessen zu:

```text
UpdateReady=False
```

mit einem eindeutigen Blockierungsgrund führen.

Erst nach vollständigem Test dieser PreCheck-Schicht wird der reale HPE Redfish UpdateService read-only untersucht.

Danach werden ausschließlich die tatsächlich für iLO 5 benötigten Redfish-Schreiboperationen implementiert.

Der Update-Modus bleibt in v0.3.0 zunächst auf genau einen explizit ausgewählten Server pro Lauf beschränkt.