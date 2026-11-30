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

Das Projekt ben# ilo-update
