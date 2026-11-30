# HPE iLO Update

PowerShell-basiertes Werkzeug zur zentralen Inventarisierung, Prüfung, Planung und späteren Aktualisierung der iLO-Firmware auf mehreren HPE ProLiant Servern.

Das Projekt verfolgt einen kontrollierten und modularen Ansatz. Komplexere Funktionen werden getrennt entwickelt, einzeln getestet und anschließend in das Hauptskript integriert.

> Aktueller Entwicklungsstand: v0.2.0 - Planning
>
> v0.1.0 Discovery ist abgeschlossen und als Git-Tag verfügbar.
>
> Auch v0.2.0 bleibt vollständig read-only. Firmware-Updates werden erst in einer späteren Entwicklungsphase implementiert.

---

## Ziel des Projekts

Das Projekt soll die Verwaltung und Aktualisierung mehrerer HPE iLO Management Controller über PowerShell vereinfachen und gleichzeitig einen kontrollierten, nachvollziehbaren Workflow ermöglichen.

Der geplante Gesamtprozess:

1. Server aus einer zentralen CSV-Datei einlesen
2. Konfiguration validieren
3. Credentials sicher lokal laden
4. Redfish-Erreichbarkeit prüfen
5. Serverinformationen ermitteln
6. iLO- und Firmwareinformationen ermitteln
7. Firmware-Zieldefinition laden
8. Installierte Firmware mit der Zielversion vergleichen
9. Firmware-Kompatibilität prüfen
10. Update-Plan erzeugen
11. Server explizit für Updates freigeben
12. Firmware später sequenziell aktualisieren
13. Ergebnis verifizieren und protokollieren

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

Die zusätzlichen Planning-Funktionen werden im Rahmen von v0.2.0 schrittweise implementiert.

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
- HPE iLO Firmware für spätere Planning- und Update-Funktionen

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
| `AllowUpdate` | Server ist für einen späteren Firmware-Update ausdrücklich freigegeben |

Für einen späteren Firmware-Update müssen grundsätzlich beide Werte gesetzt sein:

```text
Enabled=True
AllowUpdate=True
```

Standardmäßig gilt:

```text
AllowUpdate=False
```

Die Aufnahme eines Servers in die CSV führt dadurch niemals automatisch zu einem Firmware-Update.

---

## Firmware-Zielkonfiguration

Für v0.2.0 wird die Ziel-Firmware getrennt von der Serverliste definiert.

Geplant ist:

```text
config\ilo-firmware-targets.csv
```

Beispielstruktur:

```csv
iLOGeneration,TargetVersion,FirmwareFile,Enabled
iLO 5,3.xx,ilo5_xxx.bin,True
```

Die Details werden im Rahmen von v0.2.0 implementiert und getestet.

Die Trennung zwischen Serverliste und Firmware-Zieldefinition verhindert, dass dieselbe Zielversion für viele Server mehrfach gepflegt werden muss.

Die Zieldefinition soll später mindestens enthalten:

- iLO-Generation
- Zielversion
- Firmwaredatei
- Aktivierungsstatus
- SHA-256-Prüfsumme der verwendeten Firmwaredatei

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
config\ilo-credential.xml
```

---

## Implementierte Funktionen

### Import-iLOConfiguration.ps1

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

### Import-iLOCredential.ps1

Status: Implementiert und getestet

Aufgaben:

- lokale Credential-Datei prüfen
- Credential über Import-Clixml laden
- PSCredential validieren
- Benutzername prüfen
- SecureString prüfen
- Credential zurückgeben

---

### Invoke-iLORedfishRequest.ps1

Status: Implementiert und getestet

Zentrale Redfish-Kommunikationsschicht.

Der aktuelle Entwicklungsstand unterstützt ausschließlich:

```text
HTTP GET
```

Damit sind die bisherigen Entwicklungsstände technisch read-only.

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

### Test-iLOConnection.ps1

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

Ein einzelnes nicht erreichbares iLO beendet nicht den gesamten Discovery-Lauf.

---

### Get-iLOSystemInfo.ps1

Status: Implementiert und getestet

Ausgelesen werden derzeit:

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

### Get-iLOFirmwareInfo.ps1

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

Das Firmwareinventar bildet die Grundlage für den Ist-/Soll-Vergleich in v0.2.0.

---

### Write-iLOLog.ps1

Status: Implementiert und getestet

Die zentrale Logging-Funktion unterstützt:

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

## Hauptskript

### Update-HPEiLOFirmware.ps1

Status v0.1.0: Implementiert und getestet

Der aktuelle Discovery-Modus:

```powershell
.\Update-HPEiLOFirmware.ps1 `
    -Mode Discovery `
    -SkipCertificateCheck `
    -Verbose
```

Der Ablauf:

```text
Funktionen laden
      |
      v
Konfiguration laden
      |
      v
Credentials laden
      |
      v
Enabled-Server auswählen
      |
      v
Server sequenziell verarbeiten
      |
      +-- Connection Test
      |
      +-- System Info
      |
      +-- Firmware Info
      |
      v
Ergebnisse sammeln
      |
      v
Logging
      |
      v
CSV-Abschlussreport
```

Fehler eines Servers beenden den gesamten Lauf nicht.

---

## Discovery-Report

v0.1.0 erzeugt pro Lauf:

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

## Getestete Discovery-Kette

Der vollständige Ablauf wurde erfolgreich mit mehreren Servereinträgen getestet.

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

Erfolgreiche und nicht erreichbare Server können innerhalb desselben Durchlaufs verarbeitet werden.

Ein Timeout eines einzelnen Systems beendet den Gesamtlauf nicht.

---

# Betriebsarten

## Discovery

Status: Implementiert

```powershell
.\Update-HPEiLOFirmware.ps1 -Mode Discovery
```

Der Discovery-Modus ist vollständig read-only.

---

## Plan

Status: Entwicklung in v0.2.0

```powershell
.\Update-HPEiLOFirmware.ps1 -Mode Plan
```

Der geplante Ablauf:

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
         Update-Plan
```

Der Plan-Modus bleibt vollständig read-only.

Mögliche Plan-Statuswerte sollen unter anderem sein:

```text
CURRENT
UPDATE
NEWER_THAN_TARGET
NOT_APPROVED
INCOMPATIBLE
ERROR
```

Ein Status `UPDATE` bedeutet lediglich, dass technisch eine neuere Zielversion vorhanden ist.

Die tatsächliche Update-Freigabe wird separat über `AllowUpdate` bewertet.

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
- Keine Firmwaredateien in Git
- Discovery vor Planning
- Planning vor Update
- Schreibende Funktionen getrennt von lesenden Funktionen
- Explizite Update-Freigabe über AllowUpdate
- Kein automatisches Downgrade
- Updates standardmäßig sequenziell
- Fehler eines Servers dürfen den gesamten Lauf nicht beenden
- Firmwareversion nach einem späteren Update erneut überprüfen
- Neue Funktionen einzeln testen, bevor sie integriert werden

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
Git-Checkpoint
```

Bekannte PowerShell-Fehlerbilder werden vor einem Funktionstest gezielt geprüft.

Dazu gehören insbesondere statische .NET-Aufrufe wie:

```powershell
[string]::IsNullOrWhiteSpace(...)
[bool]::TryParse(...)
[System.Net.IPAddress]::TryParse(...)
[math]::Round(...)
```

---

# Entwicklungsstand

## v0.1.0 - Discovery

Status: Abgeschlossen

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

---

## v0.2.0 - Planning

Status: In Entwicklung

Ziel: Vollständige read-only Planung eines späteren iLO-Firmwareupdates.

Offen:

- [ ] Firmware-Zielkonfiguration definieren
- [ ] config\ilo-firmware-targets.example.csv erstellen
- [ ] Import-iLOFirmwareTarget.ps1
- [ ] Firmwaredatei auf Existenz prüfen
- [ ] SHA-256 der Firmwaredatei ermitteln
- [ ] Compare-iLOFirmwareVersion.ps1
- [ ] Versionsnormalisierung implementieren
- [ ] Versionsvergleich testen
- [ ] Test-iLOFirmwareCompatibility.ps1
- [ ] Get-iLOUpdatePlan.ps1
- [ ] CURRENT erkennen
- [ ] UPDATE erkennen
- [ ] NEWER_THAN_TARGET erkennen
- [ ] AllowUpdate separat bewerten
- [ ] NOT_APPROVED ausweisen
- [ ] Planning-Modus in Update-HPEiLOFirmware.ps1 integrieren
- [ ] Planning-CSV erzeugen
- [ ] Positiv- und Negativtests
- [ ] Gesamttest über mehrere Server
- [ ] Git-Checkpoint v0.2.0

Nicht Bestandteil von v0.2.0:

- [ ] Firmware hochladen
- [ ] Redfish POST verwenden
- [ ] Redfish PATCH verwenden
- [ ] UpdateService verändern
- [ ] iLO neu starten
- [ ] Firmware installieren

---

## v0.3.0 - Single Server Update

Status: Geplant

- [ ] Firmware-Upload
- [ ] Update eines explizit freigegebenen Testservers
- [ ] Update-Status überwachen
- [ ] iLO-Neustart erkennen
- [ ] Wiedererreichbarkeit prüfen
- [ ] Firmwareversion erneut auslesen
- [ ] Update verifizieren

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

v0.1.0 Discovery ist abgeschlossen.

Die Entwicklung wird mit v0.2.0 Planning fortgesetzt.

Der nächste konkrete Baustein ist die Definition der Firmware-Zielkonfiguration:

```text
config\ilo-firmware-targets.example.csv
```

Danach folgt:

```text
functions\Import-iLOFirmwareTarget.ps1
```

v0.2.0 bleibt vollständig read-only und führt keine Änderungen an den HPE iLO Management Controllern durch.