# Family Sync Hub 0.3.8+14 – Demo-Abnahme

Basis: unverändertes Git-Archiv 0.3.7+12. Kein neuer Upload-Key,
keine Änderung an Application-ID, produktiver Datenbank oder TLS-Alias.
Die Client-Bibliothek sowie die Referenz-Test-App bleiben auf 0.3.5.
Die Demo ist ein reguläres Feature für jeden Nutzer, nicht nur für Reviewer.

## Build (Windows PowerShell, vorhandener Projektordner)

Nach Übernahme des ZIP-Inhalts:

```powershell
cd C:\dev\projects\family_sync_hub
powershell -ExecutionPolicy Bypass -File .\build_play.ps1
```

Erwartet: family_sync_hub_0.3.8-build14_play.aab.
Das Skript verwendet den bereits vorhandenen Upload-Key und prüft die
Signatur. Nicht neu generieren. Falls ein abweichender Keystore-Pfad
verwendet wurde, wie bisher mit -KeystorePath angeben.

Optional für die bisherige Debug-Installation:

```powershell
powershell -ExecutionPolicy Bypass -File .\build_apps.ps1
```

Erwartet: family_sync_hub-0.3.8.apk und unveränderter Test-Client 0.3.5.
Debug-APK nicht über die Play-Version installieren (andere Signatur).
Die produktive Play-Installation nur über den internen Play-Track
aktualisieren; nicht deinstallieren und keine App-Daten löschen.

## Testblock 1 – eigenständig und offline

1. Hub ggf. bewusst stoppen. Status, echte Hub-ID und Kopplungsliste notieren.
2. WLAN, Mobilfunk deaktivieren oder Flugmodus einschalten.
3. Dashboard: Demo-Modus / Demo mode. Es dürfen keine Rechte,
   Akkueinstellungen oder zweite Geräte erforderlich sein.
4. Über DE / EN die Sprache umschalten; Demo starten.
5. Erwartet: zwei gekoppelte Clients, lokale HTTPS-Adresse 127.0.0.1
   mit temporärem Port (NICHT 8765), Demo A Lesen & Schreiben,
   Demo B Nur Lesen. Beide sehen Tomatenpasta mit 2 Portionen, Revision 1,
   Cursor B = 1. Das Protokoll zeigt echte /pair- und /device-Antworten,
   angewendeten Push sowie Pull.
6. Exit/Demo beenden, zum Dashboard zurück: Hub weiter gestoppt,
   echte Hub-ID, echte Kopplungsliste und Protokoll unverändert
   (abgesehen von normalen regulären Service-Ereignissen).
7. Demo neu starten: wieder 2 Portionen, Revision 1, Cursor 1.

## Testblock 2 – Push / Pull

1. Demo starten. A: +1 Portion senden (Push).
2. A zeigt 3 Portionen bzw. Revision 2. B bleibt zunächst bei 2/Revision 1.
3. B: Änderung abrufen (Pull). B zeigt 3/Revision 2, Cursor 2.
4. Pull wiederholen: kein doppelter Datensatz, Cursor bleibt 2.
5. B: Schreiben versuchen. Erwartet: HTTP 403, B darf weiterhin
   lesen (ein erfolgreicher Pull wird protokolliert). Portionen,
   Revision und Cursor bleiben 3/2/2.

## Testblock 3 – echter Konflikt

1. Veraltete Revision senden. Server liefert pro Änderung status=conflict
   im HTTP-201-Push-Resultat (kein vorgetäuschter HTTP-409-Fehler).
   Serverstand bleibt unverändert. Die UI zeigt die vorgeschlagene Änderung.
2. Meine Änderung übernehmen: aktuelle Serverrevision wird gelesen,
   Änderung mit neuer Change-ID wirklich geschrieben, B nachgezogen.
   Erwartet nach Block 2: 5 Portionen, Revision 3, Cursor 3.
3. Nochmals Veraltete Revision senden. Serverstand behalten:
   keine neue Revision; beide bleiben bei 5 Portionen, Cursor 3.
4. Beispieldaten zurücksetzen: wieder 2 Portionen, Revision 1, Cursor 1.
5. System-Zurück und Demo beenden jeweils testen. Neu starten:
   keine alten Demo-Kopplungen oder Datensätze.

## Testblock 4 – wichtigste Regression: produktiver WLAN-Hub

1. Vor dem Update einen echten Test-Client koppeln (z. B. Küchenzauber
   oder Voc Wizard). WLAN-Hub starten. Test-Datensatz synchronisieren.
2. Update über denselben Signatur-/Installationskanal durchführen.
   Hub wieder erreichbar? Bei Bedarf einmal öffnen. Kein erneutes Koppeln.
3. Echte Hub-ID und Kopplung prüfen, Demo starten, auf einem zweiten
   Gerät während der geöffneten Demo echte Daten lesen und schreiben.
4. Echte Kopplung während aktiver Demo testen, soweit ein zusätzliches
   Testgerät/Installationsprofil vorhanden ist; QR/TLS-Pin müssen den
   regulären Hub erreichen. Demo verwendet einen anderen TLS-Alias.
5. Demo beenden; echte Daten, Scopes, Voc-Wizard-Rollen und
   realer Hub bleiben erhalten. Echte Clients müssen weiter koppeln
   und synchronisieren können, ohne einen neuen TLS-Pin anzufordern.
6. Demo bei gestopptem Hub starten und wieder verlassen: er darf
   nicht automatisch aktiviert werden. Im Flugmodus ggf. prüfen.
7. App bei aktiver Demo über Android beenden, wieder öffnen, neue Demo
   starten: alle Beispieldaten sind frisch. Wird der Prozess gewaltsam
   beendet, räumt der nächste Demo-Start den separaten TLS-Alias auf.
8. Falls möglich mit einem weiteren Gerät im WLAN prüfen:
   temporärer Demo-Port ist von außen nicht erreichbar; echtes HTTPS
   auf Port 8765 bleibt erreichbar, wenn der Hub läuft.

## Play Console – App-Zugriff / Reviewer instructions

English text, see also PLAY_STORE.md:

No account, second device or Wi-Fi is required for the built-in demo.
Tap "Demo-Modus / Demo mode", switch to English (EN) if necessary,
then tap "Start demo". Two built-in clients pair with an isolated
HTTPS hub. Tap "A: Send +1 serving (Push)" and "B: Fetch changes (Pull)".
Tap "B: Try writing" to test the read-only permission. Tap "Send stale
revision", then choose a conflict resolution. Tap "Exit demo" to discard
sample data. The demo uses actual Hub APIs, certificate pinning,
pairing, permissions and an in-memory SQLite database. For regular
foreground-service and LAN use, a compatible second device on Wi-Fi
is still required.

Versionshinweise:

<de-DE>
Neuer integrierter Demo-Modus: sichere lokale Kopplung, Push/Pull,
Berechtigungen und Konfliktbehandlung mit Beispieldaten – ohne
zweites Gerät oder WLAN.
</de-DE>

<en-US>
New built-in demo: secure local pairing, push/pull, permissions and
conflict resolution with sample data – no second device or Wi-Fi needed.
</en-US>

## Automatisierte Tests

test/demo_session_test.dart prüft den Demo-Client gegen ein Test-Double
des HTTP-Vertrags, einschließlich isolierter Zieladresse, Pull-Cursor,
403, Konflikt und Reset. test/demo_widget_test.dart prüft den Einstieg
und Sprachwechsel. Der vorhandene Dashboard-Test bleibt bestehen.
Die echte TLS-/SQLite-/Keystore-Integration muss auf Android ausgeführt
werden; die oben stehenden Testblöcke sind dafür maßgeblich.
