# Family Sync Hub – Google Play

Version 0.3.8+14, Basis 0.3.7+12 (erster interner Play-Test).
Android-Paket: `at.familysynchub.family_sync_hub`.
Nur der Hub, nicht die Referenz-Test-App, wird hochgeladen.
Produktive API, SQLite-Schema, TLS-Identität und Berechtigungslogik bleiben erhalten.
Neu ist der isolierte Demo-Modus; siehe DEMO_TEST.md. Ziel-API 36; compileSdk
mindestens 36. Der bisherige Debug-Build bleibt verfügbar.
Diese Version enthält zusätzlich einen lokalen Datenschutzhinweis.
Der Release-Manifest schließt App-Daten von Android Auto Backup und
Geräteübertragung aus (auch die release-spezifischen Ausschlussregeln).
Es gibt keinen Export des Hub-Speichers in dieser Version.

## 1. Patch anwenden und Upload-Key einmalig erstellen

Prüfe zuerst, dass der lokale Branch auf 0.3.7+12 basiert
und keine neueren Änderungen überschrieben werden. Auf Windows:

```powershell
cd C:\dev\projects\family_sync_hub
git status --short
Get-Content .\pubspec.yaml | Select-String '^version:'
Expand-Archive "$env:USERPROFILE\Downloads\family_sync_hub-0.3.8-source.zip" -DestinationPath . -Force

# Nur wenn JAVA_HOME/Path noch nicht gesetzt sind:
$env:JAVA_HOME = "C:\Program Files\Android\Android Studio\jbr"
$env:Path = "$env:JAVA_HOME\bin;$env:Path"
java -version

# Eigener, dauerhafter Upload-Schlüssel für den Hub.
$signDir = Join-Path $env:USERPROFILE ".family-sync-signing"
New-Item -ItemType Directory -Force -Path $signDir | Out-Null
$key = Join-Path $signDir "family-sync-upload.p12"
if (!(Test-Path -LiteralPath $key)) {
    keytool -genkeypair -v -keystore $key -storetype PKCS12 -alias family-sync-upload -keyalg RSA -keysize 2048 -validity 10000
    if ($LASTEXITCODE -ne 0) { throw 'Key generation failed' }
}
```

Wähle ein starkes Kennwort und sichere Schlüsseldatei und Kennwort
getrennt an sicheren Orten. Nicht in Git, ZIP, Chat oder Play Console
hochladen. Der PKCS12-Schlüssel nutzt dasselbe Kennwort für Store
und Schlüssel. Bereits existierenden Upload-Keystore nicht ersetzen.
Der separate Voc-Wizard-Upload-Key bleibt unangetastet.

## 2. AAB generieren

```powershell
powershell -ExecutionPolicy Bypass -File .\build_play.ps1 -KeystorePath $key
```

Das Skript prüft den Paketnamen, führt flutter pub get, analyze lib test,
test aus, fragt das Kennwort verdeckt ab und erzeugt das Release-AAB.
Es verwendet die Anmeldedaten nur in der Prozessumgebung, löscht diese
nach dem Build beziehungsweise stellt die vorherigen Werte wieder her.
Es prüft die JAR-Signatur sowie den SHA-256-Zertifikatsfingerabdruck
gegen den angegebenen PKCS12-Schlüssel. Kein Fallback auf Debug-Key.

Erwartete Datei im Projekt-Root:
`family_sync_hub_0.3.8-build14_play.aab`.

Den Android SDK Platform 36 und eine vollständige JDK-Installation
mit keytool/jarsigner verwenden (wie bei Voc Wizard).
Die ZIP enthält den vollständigen Quellcode; das kompilierte AAB und die Flutter-,
Gradle- und PowerShell-Laufzeittests müssen am Entwicklungs-PC erfolgen.

## 3. Lokale und Play-Abnahme

- Bisherigen aktiven Hub nicht deinstallieren! Debug-APK und Play-App
  können bei gleicher Paket-ID wegen unterschiedlicher Signatur nicht
  übereinander installiert werden. Deinstallation/Android-Datenlöschen
  zerstört insbesondere SQLite-Daten und den lokalen TLS-Schlüssel;
  alle betroffenen Clients müssen neu gekoppelt werden. Vorzugsweise
  zunächst ein separates Android-Gerät ohne bestehenden Hub benutzen.
- Release erst auf einem Testgerät installieren; im WLAN den Hub starten,
  Status, sichtbare Benachrichtigung, QR-Code und Stoppen prüfen.
- Mit einem separaten Android-Testgerät mit Voc Wizard 1.13.4 koppeln.
  Im Hub unter Gekoppelte Apps > Voc Wizard > Schloss die Rolle
  Lern-App setzen. Lernstoff synchronisieren, Karte bewerten, erneut syncen.
  Parent (falls verfügbar) separat koppeln und Rolle Parent wählen.
  Kontrolle: Elternrolle kann nur lesen, Lern-App kann nur den eigenen
  Fortschritt schreiben/lesen. Hub stoppen; Clients bleiben offline nutzbar.
- Keine echten Familiennamen, Lernfortschritte oder Kopplungscodes in
  öffentlich zugänglichen Testvideos zeigen. Testdaten verwenden.
- Play-Version auf einem Testgerät später per Play Store aktualisieren.

## 4. Play Console

Neue App erstellen: Family Sync Hub, Deutsch (Deutschland), App,
kostenlos. Beabsichtigte Kategorie Tools, Zielgruppe erwachsene
Hub-Verwalter (nur wählen, wenn dies tatsächlich der Zielgruppe
entspricht). Die Kinder-App Voc Wizard bleibt getrennt.

Interner Test > neuen Release erstellen > oben erzeugtes AAB hochladen,
Play App Signing einrichten, Testerliste auswählen, Release veröffentlichen.
Den Teilnahme-Link erst aus der Console kopieren, wenn die App existiert.

Kurzbeschreibung (unter 80 Zeichen):
Lokaler WLAN-Hub für den sicheren Datenaustausch gekoppelter Apps.

Beschreibung:
Family Sync Hub verbindet kompatible Apps im eigenen WLAN. Der Hub
läuft auf einem Android-Gerät und speichert gemeinsame Daten lokal.
Geräte werden über einen einmalig gültigen QR-Code gekoppelt. Freigaben
für Lern-Apps und Parent-Geräte lassen sich getrennt verwalten.
Der Dienst lässt sich jederzeit starten oder stoppen. Die App benötigt
kein Benutzerkonto und keinen eigenen Cloud-Dienst. Für die eigentliche
Datensynchronisierung wird eine kompatible Client-App benötigt.

Versionshinweise:
<de-DE>
Integrierter Demo-Modus mit Beispieldaten, sicherer lokaler Kopplung,
Push/Pull, Freigaben und Konfliktbehandlung – ohne zweites Gerät.
</de-DE>

Vor einem geschlossenen/öffentlichen Test: Store-Icon (vorhanden im
Ordner assets/icon/launcher.png, ggf. auf 512 x 512 skalieren),
Screenshots, Feature-Grafik, vollständige Datenschutzerklärung mit
verifizierten Betreiber-/Kontaktdaten und öffentlich erreichbarer URL,
Altersfreigabe, App-Inhalte, Zielgruppe und Datensicherheit prüfen.
Keine Datensicherheitsantwort allein aus "keine Cloud" ableiten:
Der Hub sendet Nutzerdaten an autorisierte Geräte über WLAN und
speichert eingehende Nutzerdaten lokal. Google definiert Datenerhebung
auch als Übertragung vom Gerät. Die App verarbeitet keine Daten in einer
vom Entwickler betriebenen Cloud; die Übermittlung an gekoppelte
Geräte ist Kernfunktion. Bei ausschließlich internem Test ist das
Data-Safety-Formular laut Google nicht erforderlich.

## 5. Vordergrunddienst (Foreground Service)

Das bestehende Manifest deklariert FOREGROUND_SERVICE_SPECIAL_USE und
specialUse: User enabled local Wi-Fi server for family device synchronization.
Dies ist bewusst zunächst nicht umgestellt; Google muss bestätigen,
ob specialUse passt oder einen anderen Typ verlangt. Keine zusätzlichen
Berechtigungen nur zur Umgehung der Klassifizierung hinzufügen.

English draft for the declaration:
The user explicitly starts a local HTTPS server to let authorized
companion apps synchronize on the same Wi-Fi network. The notification
shows that the server is running and provides a Stop action. It remains
available when the user switches to a companion app. If interrupted
or deferred, paired clients cannot synchronize until the hub is running
again. No account or developer-hosted cloud service is required.

Video: Start the hub in the dashboard, show the ongoing notification,
switch to a paired Voc Wizard test device, synchronize sample data,
then return to the hub and stop it (also show the Stop notification action).
Upload the video at a reviewer-accessible URL; no real user data.

Google requires description, interruption impact and a demonstration
video URL for declared foreground-service types. Do not invent a URL.

## 6. Reviewer access

English reviewer instructions (built-in demo, also available to all users):
No account, second device, Wi-Fi connection or companion app is needed
to try the built-in demo. On the dashboard tap "Demo-Modus / Demo mode",
switch to English using the EN button if necessary, then tap "Start demo".
Two built-in clients securely pair with a separate local HTTPS server.
Tap "A: Send +1 serving (Push)" and "B: Fetch changes (Pull)" to see the
recipe update. Tap "B: Try writing" to verify that the read-only client's
write is rejected. Tap "Send stale revision" to demonstrate a conflict,
then choose either resolution. Tap "Exit demo" to discard the sample data.
The demo uses the actual Hub API, pairing, permission checks and an
isolated in-memory database. It does not activate the Wi-Fi foreground
service or access real family data.

For testing the regular LAN foreground-service functionality, Wi-Fi and
a compatible app on a second device are still needed: start the real Hub
with "Hub starten", tap "Gerät koppeln", scan the one-time QR code in the
companion app and test synchronization. The demo is not a replacement
for the actual foreground-service declaration/video.

The demo's existence does not guarantee Play approval. In the Console,
describe the actual architecture and provide real available test access
and the declaration video, if requested.

## References

https://support.google.com/googleplay/android-developer/answer/11926878
https://support.google.com/googleplay/android-developer/answer/13392821
https://support.google.com/googleplay/android-developer/answer/10787469
https://support.google.com/googleplay/android-developer/answer/15748846
https://support.google.com/googleplay/android-developer/answer/14151465
