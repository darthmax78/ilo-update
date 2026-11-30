# HPE iLO Update

PowerShell-basiertes Werkzeug zur zentralen Inventarisierung, Prüfung und späteren Aktualisierung der iLO-Firmware auf mehreren HPE ProLiant Servern.

Das Projekt verfolgt einen kontrollierten und modularen Ansatz. Komplexere Funktionen werden getrennt entwickelt, einzeln getestet und anschließend in das Hauptskript integriert.

> Aktueller Entwicklungsstand: v0.1.0 - Discovery
>
> Der aktuelle Stand arbeitet ausschließlich lesend. Firmware-Updates sind noch nicht implementiert.

---

## Ziel des Projekts

Das Projekt soll die Verwaltung und Aktualisierung mehrerer HPE iLO Management Controller über PowerShell vereinfachen.

Der geplante Ablauf:

1. Server aus einer zentralen CSV-Datei einlesen
2. Konfiguration validieren
3. Credentials sicher lokal laden
4. Redfish-Erreichbarkeit prüfen
5. Serverinformationen ermitteln
6. iLO- und Firmwareinformationen ermitteln
7. Installierte Firmware mit einer Zielversion vergleichen
8. Update-Plan erstellen
9. Server explizit für Updates freigeben
10. Firmware sequenziell aktualisieren
11. Ergebnis verifizieren und protokollieren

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
- klare Trennung zwischen Discovery und späteren Schreiboperationen
- nachvollziehbare Entwicklungsstände über Git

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
│   └── Write-iLOLog.ps1
│
├── firmware\
│   └── README.md
│
└── logs\
    └── .gitkeep
```

Die produktive Serverliste, Credential-Datei, Firmwaredateien und Logs werden nicht im Repository gespeichert.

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
- HPE iLO Firmware für spätere Update-Funktionen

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

Eine Beispielkonfiguration wird im Repository bereitgestellt:

```text
config\ilo-hosts.example.csv
```

### Felder

| Feld | Bedeutung |
|---|---|
| `Hostname` | Hostname des iLO Management Controllers |
| `IP` | Management-IP-Adresse |
| `Enabled` | Server wird verarbeitet |
| `AllowUpdate` | Server ist ausdrücklich für Firmware-Updates freigegeben |

Für einen späteren Firmware-Update müssen beide Werte gesetzt sein:

```text
Enabled=True
AllowUpdate=True
```

Standardmäßig gilt:

```text
AllowUpdate=False
```

Die bloße Aufnahme eines Servers in die CSV führt dadurch später nicht automatisch zu einem Firmware-Update.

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

Sie wird über folgendes Skript erzeugt:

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

Die `.gitignore` verhindert, dass lokale und sensible Daten regulär in das Repository aufgenommen werden.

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

Beispiel:

```powershell
. ".\functions\Import-iLOConfiguration.ps1"

$Servers = Import-iLOConfiguration `
    -Path ".\config\ilo-hosts.csv" `
    -Verbose
```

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

Beispiel:

```powershell
. ".\functions\Import-iLOCredential.ps1"

$Credential = Import-iLOCredential `
    -Path ".\config\ilo-credential.xml" `
    -Verbose
```

---

### Invoke-iLORedfishRequest.ps1

Status: Implementiert und getestet

Zentrale Redfish-Kommunikationsschicht.

Der aktuelle Entwicklungsstand unterstützt ausschließlich:

```text
HTTP GET
```

Damit kann die Funktion derzeit keine Konfigurations- oder Firmwareänderungen durchführen.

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

Beispiel:

```powershell
$Response = Invoke-iLORedfishRequest `
    -Address "ilo-server01.example.local" `
    -Credential $Credential `
    -Path "/redfish/v1/" `
    -SkipCertificateCheck `
    -Verbose
```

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

Die Funktion liefert ein strukturiertes Ergebnis:

```text
Address
Reachable
RedfishAvailable
Authenticated
Vendor
Product
RedfishVersion
SystemsUri
ManagersUri
UpdateServiceUri
Ready
Error
```

Ein nicht erreichbares iLO beendet nicht den gesamten Lauf.

Stattdessen wird beispielsweise zurückgegeben:

```text
Reachable : False
Ready     : False
Error     : <Verbindungsfehler>
```

Timeouts wurden ebenfalls getestet.

---

### Get-iLOSystemInfo.ps1

Status: Implementiert und getestet

Die Funktion verwendet den von Redfish veröffentlichten Systems-Endpunkt.

Es wird keine feste URI wie:

```text
/redfish/v1/Systems/1/
```

vorausgesetzt.

Stattdessen:

```text
Systems Collection
       |
       v
Members
       |
       v
@odata.id
       |
       v
System Resource
```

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

Beispiel:

```powershell
$SystemInfo = Get-iLOSystemInfo `
    -Address "ilo-server01.example.local" `
    -Credential $Credential `
    -SystemsUri $Connection.SystemsUri `
    -SkipCertificateCheck `
    -Verbose
```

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

Das Firmwareinventar enthält pro Komponente:

```text
Name
Version
Description
Updateable
Uri
```

Damit steht die technische Grundlage für einen späteren Ist-/Soll-Vergleich der iLO-Firmware bereit.

---

## Aktuell getestete Discovery-Kette

Der bisher getestete Ablauf:

```text
Credential laden
      |
      v
Redfish Service Root
      |
      v
Connection Test
      |
      v
Systems Collection
      |
      v
Systeminformationen
      |
      v
Managers Collection
      |
      v
iLO-Informationen
      |
      v
UpdateService
      |
      v
FirmwareInventory
```

Die gesamte bisherige Discovery arbeitet ausschließlich lesend.

---

## Geplante Funktionen

### Write-iLOLog.ps1

Status: Als Nächstes

Zentrale Logging-Funktion.

Geplant sind:

- INFO
- WARNING
- ERROR
- SUCCESS
- Konsolenausgabe
- Logdatei
- strukturierte Laufzeitinformationen

Credentials und SecureString-Inhalte dürfen nicht protokolliert werden.

---

### Update-HPEiLOFirmware.ps1

Status: Integration ausständig

Das Hauptskript soll die bereits implementierten Funktionen koordinieren.

Geplanter Discovery-Ablauf:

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
CSV-Report
```

Ein Fehler auf einem Server darf den gesamten Lauf nicht abbrechen.

---

## Betriebsarten

### Discovery

```powershell
.\Update-HPEiLOFirmware.ps1 -Mode Discovery
```

Ausschließlich lesender Betrieb.

### Plan

```powershell
.\Update-HPEiLOFirmware.ps1 -Mode Plan
```

Geplant:

```text
Installierte iLO-Firmware
        |
        v
Zielversion
        |
        v
Kompatibilitätsprüfung
        |
        v
Ist-/Soll-Vergleich
        |
        v
Update-Plan
```

Der Plan-Modus führt keine Firmwareänderung durch.

### Update

```powershell
.\Update-HPEiLOFirmware.ps1 -Mode Update
```

Dieser Modus wird erst implementiert, wenn Discovery und Planning stabil funktionieren.

Vorgesehener Ablauf:

```text
PreCheck
    |
    v
Enabled?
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

1. Keine Credentials im Quellcode
2. Keine Credentials in Git
3. Keine produktiven Serverlisten in Git
4. Keine Firmwaredateien in Git
5. Discovery vor Änderungen
6. Schreibende Funktionen getrennt von lesenden Funktionen
7. Explizite Update-Freigabe über AllowUpdate
8. Updates standardmäßig sequenziell
9. Fehler eines Servers dürfen den gesamten Lauf nicht beenden
10. Firmwareversion nach Updates erneut überprüfen
11. Neue Funktionen einzeln testen, bevor sie integriert werden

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

Parser-Test am Beispiel einer Funktion:

```powershell
$ScriptPath = (Resolve-Path ".\functions\Get-iLOFirmwareInfo.ps1").Path

$Errors = $null
$Tokens = $null

[System.Management.Automation.Language.Parser]::ParseFile(
    $ScriptPath,
    [ref]$Tokens,
    [ref]$Errors
) | Out-Null

$Errors
```

Keine Ausgabe von `$Errors` bedeutet, dass keine Parserfehler erkannt wurden.

---

## Entwicklungsstand

### v0.1.0 - Discovery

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

Noch offen:

- [ ] Verarbeitung der vollständigen CSV-Serverliste
- [ ] Discovery-Abschlussreport

---

### v0.2.0 - Planning

Geplant:

- [ ] Firmwaredatei einbinden
- [ ] Ziel-iLO-Version bestimmen
- [ ] Ist-/Soll-Vergleich
- [ ] Kompatibilitätsprüfung
- [ ] Update-Plan erzeugen
- [ ] weiterhin keine Firmwareänderung

---

### v0.3.0 - Single Server Update

Geplant:

- [ ] Firmware-Upload
- [ ] Update eines explizit freigegebenen Testservers
- [ ] Update-Status überwachen
- [ ] iLO-Neustart erkennen
- [ ] Wiedererreichbarkeit prüfen
- [ ] Firmwareversion erneut auslesen
- [ ] Update verifizieren

---

### v0.4.0 - Rollout

Geplant:

- [ ] mehrere Server verarbeiten
- [ ] sequenzieller Rollout
- [ ] Fehlerbehandlung
- [ ] Retry
- [ ] Resume
- [ ] Abschlussreport

---

## Nächster Schritt

Als nächster Baustein wird implementiert:

```text
functions\Write-iLOLog.ps1
```

Danach werden die getesteten Funktionen im Hauptskript:

```text
Update-HPEiLOFirmware.ps1
```

zu einem vollständigen Discovery-Lauf über die Serverliste zusammengeführt.

Erst nach erfolgreichem Abschluss dieser Discovery-Phase wird v0.1.0 als erster vollständiger Stand betrachtet.