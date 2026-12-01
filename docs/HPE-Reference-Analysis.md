# HPE-Referenzanalyse für iLO 5 Firmwareuploads

**Projekt:** `ilo-update`  
**Entwicklungsstand:** v0.3.0 - Single Server Update  
**Testsystem:** `ilo-beta-mountain.opti-net.at`  
**iLO-Version:** 3.22  
**Zielfirmware:** 3.23  
**Status:** Referenzanalyse für `RAW_BIN_SINGLE` abgeschlossen und real bestätigt

## 1. Zusammenfassung

Die Referenzanalyse hat die Ursache der vorherigen fehlgeschlagenen Uploadversuche geklärt.

Das verwendete HPE-Firmwarepaket `ilo5_323.fwpkg` ist ein `FWPKG-v2`-Container. Das darin beschriebene Firmwareimage ist `ilo5_323.bin` mit einer Größe von `33.557.086` Byte.

Die frühere Annahme

```text
BIN > 32 MiB
    -> immer fragmentieren
```

war für den konkreten Raw-BIN-Pfad ohne separate `.compsig` falsch.

Die HPE-Referenzimplementierung in `UploadComponentCommand.py` behandelt eine Datei ohne separate Component Signature vor der 32-MiB-Splitlogik als einzelnen Upload:

```text
Raw BIN ohne .compsig
        |
        v
vollständige Datei
Section = 0
```

Dieser Pfad wurde anschließend real gegen iLO 5 3.22 erfolgreich getestet.

## 2. Bestätigter Uploadpfad

```text
offizieller HPE SHA-256
        |
        v
ilo5_323.fwpkg
        |
        v
PackageHashVerified=True
        |
        v
payload.json validieren
        |
        v
ilo5_323.bin bestimmen
        |
        v
FirmwareImageSHA256
        |
        v
lokal extrahieren
        |
        v
ExportedImageSHA256 erneut prüfen
        |
        v
RAW_BIN_SINGLE
        |
        v
Section 0 = vollständige 33.557.086 Byte
        |
        v
RepositoryOnly Upload
        |
        v
Repository verifizieren
        |
        v
Queue weiterhin leer
```

## 3. Bestätigte HPE-Referenzerkenntnisse

### FwpkgCommand.py

- [x] `FWPKG-v2` wird von HPE separat behandelt.
- [x] `payload.json` wird ausgewertet.
- [x] `FirmwareImages` werden ausgewertet.
- [x] `DirectFlashOk=True` führt beim untersuchten iLO-Image zu Component Type A.
- [x] Der eigentliche Upload wird an `UploadComponentCommand` delegiert.
- [x] `flashfwpkg` kann bei Type A/B sowohl `UpdateTarget` als auch `UpdateRepository` aktivieren und ist daher nicht direkt unser RepositoryOnly-Verfahren.

### UploadComponentCommand.py

- [x] `uploadcomp` unterstützt RepositoryOnly als Standardverhalten: Repository aktiv, Target-Flash deaktiviert.
- [x] Ohne angegebene oder gefundene `.compsig` wird vor der Größenprüfung ein einzelnes Uploadobjekt mit `Section=0` zurückgegeben.
- [x] Die 32-MiB-Splitlogik gilt im analysierten Codepfad erst danach.
- [x] Section-Nummerierung ist 0-basiert.
- [x] Bei echten fragmentierten Komponenten bleibt der logische Originaldateiname erhalten.
- [x] HPE verwendet im analysierten Uploadpfad `ETag`.
- [x] HPE verwendet `UpdateRecoverySet` und `TPMOverride` im Parameters-JSON.
- [x] HPE wartet nach jedem Uploadobjekt auf einen terminalen UpdateService-Zustand.

## 4. Lokale Paket- und Imagevalidierung

Für `ilo5_323.fwpkg` wurde bestätigt:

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
DirectFlashOk          : True
ValidationErrorCount   : 0
WarningCount           : 0
Valid                  : True
```

Der lokale Export ergab:

```text
PackageHashVerifiedCurrent : True
ExpectedImageSizeBytes     : 33557086
ExportedImageSizeBytes     : 33557086
ImageSizeVerified          : True
ImageHashVerified          : True
ExportVerified             : True
Status                     : EXPORT_VERIFIED
```

## 5. Multipart-Referenzvergleich

`Test-iLOFirmwareMultipart.ps1` wurde auf `RAW_BIN_SINGLE` erweitert und lokal mit `curl.exe` verglichen.

Bestätigt:

- [x] SectionCount = 1
- [x] Section = 0
- [x] vollständige 33.557.086 Byte
- [x] Multipart-Feldreihenfolge `sessionKey, parameters, file`
- [x] Firmware-Dateiname `ilo5_323.bin`
- [x] `ETag`
- [x] `UpdateRepository=true`
- [x] `UpdateTarget=false`
- [x] `UpdateRecoverySet=false`
- [x] `TPMOverride=false`
- [x] Boundary-Struktur gültig
- [x] Content-Disposition geprüft
- [x] Größenunterschied zwischen .NET und cURL vollständig erklärt

Der lokale Streamtest bestätigte:

```text
ExpectedBytes : 33557086
ActualBytes   : 33557086
SizeMatches   : True
```

## 6. Real bestätigter RepositoryOnly-Upload

Der erste reale `RAW_BIN_SINGLE`-Upload war erfolgreich.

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

Der tatsächlich gesendete Parameters-Payload war:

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

Damit ist belegt:

- [x] vollständiges Raw-BIN wird als eine Section übertragen
- [x] iLO akzeptiert die Datei mit HTTP 200
- [x] iLO schreibt die Komponente ins Repository
- [x] Dateiname stimmt
- [x] Version 3.23 wird erkannt
- [x] Größe 33.557.086 Byte stimmt
- [x] Update Task Queue bleibt unverändert leer
- [x] kein Firmwareupdate wurde gestartet
- [x] Redfish-Session wurde sauber entfernt

## 7. Ursache der früheren Fehler

Die früheren Tests sendeten nur die ersten 32 MiB des Raw-BIN-Images. iLO akzeptierte den Multipart-POST zwar teilweise auf HTTP-Ebene, verwarf die unvollständige Firmware anschließend mit:

```text
iLO.2.25.UpdateInvalidFile
```

Die entscheidende Korrektur war die HPE-konforme Strategie:

```text
RAW_BIN_SINGLE
ChunkedUpload=False
SectionCount=1
Section=0
SizeBytes=33557086
```

## 8. Entscheidungsmatrix

| Szenario | Strategie | Status |
|---|---|---|
| Raw-BIN ohne separate `.compsig` | `RAW_BIN_SINGLE` | **Real bestätigt** |
| Signierte Komponente <= 32 MiB | `SIGNED_COMPONENT_SINGLE` | Implementiert/noch separat zu testen |
| Signierte Komponente > 32 MiB | `SIGNED_COMPONENT_CHUNKED` | Implementiert/noch separat zu testen |
| FWPKG-v2 Direct Upload | `FWPKG_V2_DIRECT` | Erkannt, noch nicht für produktiven Upload freigegeben |

## 9. Freigabestatus

### RepositoryOnly

- [x] PreCheck erfolgreich
- [x] HPE Package Hash verifiziert
- [x] Firmwareimage aus FWPKG bestimmt
- [x] Firmwareimage exportiert und erneut gehasht
- [x] `RAW_BIN_SINGLE` lokal validiert
- [x] cURL-Referenzvergleich erfolgreich
- [x] realer RepositoryOnly-Upload erfolgreich
- [x] Repository-Komponente verifiziert
- [x] Update Queue unverändert
- [x] `UpdateTarget=False`
- [x] `UpdateStarted=False`
- [x] Session Cleanup erfolgreich

### Firmwareinstallation

Noch **nicht freigegeben**.

- [ ] `Start-iLOFirmwareUpdate.ps1` implementieren
- [ ] ausschließlich verifiziertes `UploadResult` akzeptieren
- [ ] Repository-Komponente vor Task-Erzeugung erneut prüfen
- [ ] Task Queue vor Task-Erzeugung erneut prüfen
- [ ] `PlanStatus=APPROVED` erneut prüfen
- [ ] `UpdateReady=True` erneut prüfen
- [ ] `SupportsShouldProcess` und `ConfirmImpact=High`
- [ ] `-WhatIf`-Pfad implementieren
- [ ] Update-Task/Job-ID erfassen
- [ ] Update überwachen
- [ ] Zielversion nach Update erneut per Redfish verifizieren

## 10. Nächster Schritt

Der nächste Entwicklungsbaustein ist:

```text
functions/Start-iLOFirmwareUpdate.ps1
```

Die Funktion darf ausschließlich mit einem zuvor erfolgreich verifizierten Repository-Upload arbeiten:

```text
UploadResult.Status            = REPOSITORY_UPLOAD_VERIFIED
UploadResult.UploadVerified    = True
UploadResult.ComponentVerified = True
UploadResult.UpdateStarted     = False
UploadResult.QueueCountAfter   = 0
```

Bis zur Implementierung und Prüfung dieses Bausteins wird kein Firmwareupdate gestartet.
