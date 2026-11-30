# HPE iLO Update

PowerShell-basiertes Werkzeug zur zentralen Inventarisierung, Prüfung und späteren Aktualisierung der iLO-Firmware auf mehreren HPE ProLiant Servern.

Das Projekt verfolgt einen kontrollierten und modularen Ansatz. Kritische Funktionen werden schrittweise entwickelt, einzeln getestet und erst anschließend in das Hauptskript integriert.

> **Aktueller Entwicklungsstand:** v0.1.0  
> Der aktuelle Stand ist ausschließlich für vorbereitende und lesende Funktionen vorgesehen. Firmware-Updates sind noch nicht implementiert.

---

## Ziel des Projekts

Das Projekt soll die Verwaltung und Aktualisierung mehrerer HPE iLO Management Controller über PowerShell vereinfachen.

Der geplante Ablauf:

1. Server aus einer zentralen CSV-Datei einlesen
2. Konfiguration validieren
3. Credentials sicher lokal laden
4. Verbindung zum iLO prüfen
5. HPE Redfish API abfragen
6. Server- und Firmwareinformationen ermitteln
7. installierte und gewünschte Firmware vergleichen
8. Update-Plan erstellen
9. Server explizit für Updates freigeben
10. Firmware sequenziell aktualisieren
11. Ergebnis verifizieren und protokollieren

---

## Grundprinzip

Das Projekt verwendet ein schlankes Hauptskript:

```text
Update-HPEiLOFirmware.ps1
```

Komplexere Aufgaben werden in einzelne PowerShell-Funktionen unter

```text
functions\
```

ausgelagert.

Dadurch bleiben:

- einzelne Funktionen überschaubar
- Änderungen leichter nachvollziehbar
- Fehler besser isolierbar
- Tests einfacher
- Firmware- und Schreiboperationen klar von Discovery-Funktionen getrennt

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

Nicht jede dargestellte Funktion ist bereits implementiert.

---

## Voraussetzungen

Vorgesehen sind:

- Windows
- PowerShell 7.x
- Git
- Visual Studio Code mit PowerShell-Erweiterung
- Netzwerkzugriff auf die iLO-Management-Schnittstellen
- HPE ProLiant Server mit Redfish-Unterstützung
- geeigneter iLO-Benutzer
- HPE iLO Firmware für spätere Update-Funktionen

PowerShell-Version prüfen:

```powershell
$PSVersionTable.PSVersion
```

Das Projekt benötigt mindestens:

```text
PowerShell 7.0
```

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
| `AllowUpdate` | Server ist ausdrücklich für ein Firmware-Update freigegeben |

Für einen zukünftigen Firmware-Update müssen grundsätzlich beide Werte gesetzt sein:

```text
Enabled=True
AllowUpdate=True
```

Standardmäßig sollte gelten:

```text
AllowUpdate=False
```

Damit führt die bloße Aufnahme eines Servers in die CSV später nicht automatisch zu einem Firmware-Update.

---

## Konfigurationsvalidierung

Die Funktion

```text
functions\Import-iLOConfiguration.ps1
```

ist für das Einlesen und Validieren der Serverliste verantwortlich.

Aktuell werden geprüft:

- Existenz der CSV-Datei
- vorhandene Pflichtfelder
- Hostname vorhanden
- IP-Adresse vorhanden
- gültiges IP-Adressformat
- gültiger `Enabled`-Wert
- gültiger `AllowUpdate`-Wert
- doppelte Hostnamen
- doppelte IP-Adressen

Die Werte

```text
Enabled
AllowUpdate
```

werden in echte PowerShell-Boolean-Werte konvertiert:

```text
System.Boolean
```

Damit muss das Hauptskript später nicht mit CSV-Strings wie `"True"` oder `"False"` arbeiten.

### Beispiel

```powershell
. ".\functions\Import-iLOConfiguration.ps1"

$Servers = Import-iLOConfiguration `
    -Path ".\config\ilo-hosts.csv" `
    -Verbose

$Servers | Format-Table -AutoSize
```

Beispielausgabe:

```text
Hostname      IP             Enabled AllowUpdate
--------      --             ------- -----------
ilo-server01  192.168.1.101     True       False
ilo-server02  192.168.1.102     True       False
```

---

## Credentials

iLO-Benutzername und Kennwort werden nicht in:

- PowerShell-Skripten
- Serverlisten
- Git
- GitHub

gespeichert.

Die lokale Credential-Datei lautet:

```text
config\ilo-credential.xml
```

Sie wird über:

```text
Initialize-iLOCredential.ps1
```

erzeugt.

Beispiel:

```powershell
.\Initialize-iLOCredential.ps1
```

Die Credentials werden mit PowerShell als `PSCredential` gespeichert.

Die Credential-Datei wird über `.gitignore` explizit vom Repository ausgeschlossen.

Prüfung:

```powershell
git check-ignore -v ".\config\ilo-credential.xml"
```

---

## Git-Schutz

Sensible und lokale Dateien dürfen nicht in das GitHub-Repository gelangen.

Die `.gitignore` schließt insbesondere aus:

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

Vor jedem Commit sollte geprüft werden:

```powershell
git status
```

Insbesondere folgende Dateien dürfen nicht Bestandteil eines Commits sein:

```text
config\ilo-hosts.csv
config\ilo-credential.xml
```

---

## Geplanter modularer Aufbau

### `Update-HPEiLOFirmware.ps1`

Hauptskript und zentraler Einstiegspunkt.

Geplante Aufgaben:

- Funktionen laden
- Betriebsmodus festlegen
- Serverliste laden
- Credentials laden
- Server sequenziell verarbeiten
- einzelne Funktionen koordinieren
- Ergebnis zusammenführen

Das Hauptskript soll möglichst wenig technische Redfish-Logik enthalten.

---

### `Import-iLOConfiguration.ps1`

Status:

```text
IMPLEMENTIERT / GETESTET
```

Aufgaben:

- CSV laden
- Pflichtfelder validieren
- IP-Adressen validieren
- Boolean-Werte konvertieren
- Duplikate erkennen
- standardisierte Serverobjekte zurückgeben

---

### `Import-iLOCredential.ps1`

Status:

```text
GEPLANT
```

Aufgaben:

- Credential-Datei prüfen
- Credential mittels `Import-Clixml` laden
- Typ validieren
- Benutzername validieren
- `PSCredential` zurückgeben

Credentials oder Passwortinhalte dürfen nicht protokolliert werden.

---

### `Invoke-iLORedfishRequest.ps1`

Status:

```text
GEPLANT
```

Zentrale Funktion für Redfish-Kommunikation.

Geplante Aufgaben:

- Redfish-URI aufbauen
- HTTPS-Verbindung
- Authentifizierung
- REST-Anfragen
- JSON-Verarbeitung
- Timeout
- HTTP-Fehlerbehandlung
- kontrollierte Zertifikatsbehandlung

Andere Funktionen sollen Redfish-Anfragen möglichst über diese zentrale Funktion durchführen.

---

### `Test-iLOConnection.ps1`

Status:

```text
GEPLANT
```

Geplante Prüfungen:

- Management-IP erreichbar
- HTTPS erreichbar
- Redfish API erreichbar
- Authentifizierung erfolgreich

---

### `Get-iLOSystemInfo.ps1`

Status:

```text
GEPLANT
```

Geplante Informationen:

- Servermodell
- Seriennummer
- Product Name
- iLO-Generation
- weitere relevante Hardwareinformationen

---

### `Get-iLOFirmwareInfo.ps1`

Status:

```text
GEPLANT
```

Geplante Informationen:

- installierte iLO-Firmware
- Firmwareversion
- Firmwaredatum
- Firmware-Inventar
- spätere Zielversionsprüfung

---

### `Write-iLOLog.ps1`

Status:

```text
GEPLANT
```

Zentrale Logging-Funktion für:

- Konsolenausgabe
- Logdatei
- Fehler
- Warnungen
- Update-Ergebnisse

---

## Betriebsarten

Langfristig sind drei Betriebsarten vorgesehen.

### Discovery

```powershell
.\Update-HPEiLOFirmware.ps1 -Mode Discovery
```

Nur lesender Betrieb.

Geplant:

```text
CSV laden
    ↓
Credentials laden
    ↓
Verbindung prüfen
    ↓
Redfish abfragen
    ↓
Server identifizieren
    ↓
Firmware ermitteln
    ↓
Ergebnis protokollieren
```

---

### Plan

```powershell
.\Update-HPEiLOFirmware.ps1 -Mode Plan
```

Geplant:

```text
Installierte Firmware
        ↓
Ziel-Firmware
        ↓
Kompatibilitätsprüfung
        ↓
Ist-/Soll-Vergleich
        ↓
Update-Plan
```

Der Plan-Modus führt keine Firmwareänderung durch.

---

### Update

```powershell
.\Update-HPEiLOFirmware.ps1 -Mode Update
```

Dieser Modus wird erst implementiert, wenn Discovery und Planning zuverlässig funktionieren.

Geplanter Ablauf:

```text
PreCheck
    ↓
Freigabe prüfen
    ↓
Kompatibilität prüfen
    ↓
Firmware übertragen
    ↓
Update starten
    ↓
iLO-Neustart
    ↓
Wiedererreichbarkeit prüfen
    ↓
Firmwareversion erneut abfragen
    ↓
Ergebnis verifizieren
```

Updates sollen standardmäßig sequenziell erfolgen.

---

## Sicherheitsprinzipien

Das Projekt folgt einigen grundlegenden Regeln:

1. Keine Credentials im Quellcode
2. Keine produktiven Serverlisten im Repository
3. Keine Firmwaredateien im Repository
4. Discovery vor Änderungen
5. Explizite Update-Freigabe pro Server
6. Updates standardmäßig sequenziell
7. Ergebnis nach jedem Update verifizieren
8. Fehler eines Servers sollen den Zustand anderer Server nicht beeinflussen
9. Schreibende Funktionen werden getrennt von Discovery-Funktionen implementiert
10. Neue Funktionen werden einzeln getestet, bevor sie in das Hauptskript aufgenommen werden

---

## Entwicklungsplan

### v0.1.0 - Discovery

Aktueller Entwicklungszweig.

- [x] Projektstruktur
- [x] `.gitignore`
- [x] Credential-Initialisierung
- [x] lokale Credential-Datei
- [x] Git-Ausschluss der Credential-Datei geprüft
- [x] CSV-Struktur
- [x] `Import-iLOConfiguration.ps1`
- [x] CSV-Validierung
- [x] Boolean-Konvertierung
- [x] Duplikatprüfung
- [ ] `Import-iLOCredential.ps1`
- [ ] `Invoke-iLORedfishRequest.ps1`
- [ ] `Test-iLOConnection.ps1`
- [ ] `Get-iLOSystemInfo.ps1`
- [ ] `Get-iLOFirmwareInfo.ps1`
- [ ] `Write-iLOLog.ps1`
- [ ] Integration in `Update-HPEiLOFirmware.ps1`
- [ ] Discovery-Test gegen reales HPE iLO

---

### v0.2.0 - Planning

Geplant:

- [ ] Firmwaredatei einbinden
- [ ] Zielversion bestimmen
- [ ] Ist-/Soll-Vergleich
- [ ] Firmware-Kompatibilitätsprüfung
- [ ] Update-Plan erzeugen
- [ ] weiterhin keine Firmwareänderung

---

### v0.3.0 - Single Server Update

Geplant:

- [ ] Firmware-Upload
- [ ] kontrollierter Update eines Testservers
- [ ] Update-Status überwachen
- [ ] iLO-Neustart erkennen
- [ ] Wiedererreichbarkeit prüfen
- [ ] installierte Version erneut auslesen
- [ ] Update verifizieren

---

### v0.4.0 - Rollout

Geplant:

- [ ] mehrere Server verarbeiten
- [ ] sequenzieller Rollout
- [ ] Fehlerbehandlung
- [ ] Retry-Konzept
- [ ] Resume-Konzept
- [ ] Abschlussreport

---

## Entwicklungs- und Testprinzip

Jeder Funktionsbaustein wird zunächst separat geprüft.

Beispiel:

```text
Code erstellen
    ↓
Parser-Test
    ↓
Funktion laden
    ↓
Positiver Funktionstest
    ↓
Negativer Funktionstest
    ↓
Ergebnis prüfen
    ↓
Integration
```

PowerShell-Dateien werden vor der Integration mit dem PowerShell-Parser geprüft.

Beispiel:

```powershell
$ScriptPath = (Resolve-Path ".\functions\Import-iLOConfiguration.ps1").Path

$Errors = $null
$Tokens = $null

[System.Management.Automation.Language.Parser]::ParseFile(
    $ScriptPath,
    [ref]$Tokens,
    [ref]$Errors
) | Out-Null

$Errors
```

Eine leere Ausgabe von `$Errors` bedeutet, dass keine Parser-Fehler gefunden wurden.

---

## Aktueller Stand

Die grundlegende Projektstruktur steht.

`Import-iLOConfiguration.ps1` wurde erfolgreich getestet mit:

- gültigem CSV-Import
- zwei Testservern
- korrekter IP-Validierung
- `Enabled` als `System.Boolean`
- `AllowUpdate` als `System.Boolean`
- `Enabled=True` für beide Testserver
- `AllowUpdate=False` für beide Testserver

Damit ist die Konfigurationsschicht für den aktuellen Entwicklungsstand abgeschlossen.

## Nächster Schritt

Als nächster Baustein wird implementiert:

```text
functions\Import-iLOCredential.ps1
```

Danach folgt die zentrale Redfish-Kommunikationsschicht:

```text
functions\Invoke-iLORedfishRequest.ps1
```

Erst anschließend wird erstmals eine Verbindung zu einem realen HPE iLO aufgebaut.
