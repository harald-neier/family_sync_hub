# Family Sync Hub 0.2.2

Run `powershell -ExecutionPolicy Bypass -File .\build_apps.ps1` from the repository. Builds Hub and reference client APKs into the root and analyzes/tests the shared package. The old client_overlay directory is obsolete and no longer used by the build.

The library is at `packages/family_sync_client`. The reference application remains at `apps/family_sync_client` with its existing Android application ID and legacy secure-storage key to preserve pairing. New apps use their own appId and secure-storage key. See the package README. ECDSA P-256 Keystore implementation and pairing protocol are unchanged. No data synchronization yet. Server grants remain administrator-managed; tokens are scoped by the server's granted app list, not cryptographically bound to an app ID.

## 0.3.0 – Datenbank-Grundlage

SQLite speichert Datensätze getrennt nach App, Scope, Collection und ID.
App-Freigabe UND explizite Scope-Freigabe sind erforderlich. Schloss-Symbol
am Gerät öffnet die Scope-Verwaltung. `write` beinhaltet Lesen; `none` entzieht
Zugriff. Persönliche Scope-IDs können als UUID vergeben werden. Bestehende
Kopplungen bleiben unverändert, erhalten aber keine automatischen Scope-Rechte.
Die Test-App verwendet weiterhin den bisherigen sicheren Speicher und testet
`kuehlschrank/shared`. GET liefert maximal 100 Datensätze (Diagnose, keine
vollständige Synchronisation). POST erwartet collection, recordId, baseRevision,
payload (JSON-Objekt) und optional deleted. Neue Datensätze beginnen mit
baseRevision 0; veraltete Revisionen liefern HTTP 409. Zeit und Autor setzt der
Hub. Noch keine inkrementelle Synchronisation, Offline-Queue oder App-Token-Bindung.

## 0.3.1 – Push/Pull

SQLite v2 migriert vorhandene Datensätze inklusive Löschkennzeichen in ein Änderungsjournal. POST `/api/v1/sync/{app}/{scope}/push` akzeptiert `changes` (1–50, maximal 64 KiB), mit `changeId`, `collection`, `recordId`, `baseRevision`, `payload` und optional `deleted`. Identische Wiederholungen pro Gerät/App/Scope liefern das gespeicherte Ergebnis. Konflikte werden pro Änderung gemeldet; ungültige Batches werden zurückgerollt. POST `.../pull` mit `cursor` (initial 0) liefert bis zu 50 Änderungen, `nextCursor`, `hasMore`. Cursor erst nach lokaler Übernahme speichern. Beide Endpunkte antworten mit HTTP 201. Journal und Receipts werden noch nicht bereinigt. Testoberfläche speichert Cursor nicht dauerhaft; bei Scope-Wechsel manuell auf 0 setzen. Offline-Warteschlange folgt.

## 0.3.2 – Offline-Prototyp

`OfflineScope(client, 'shared')` nach `client.initialize()` einmal pro Scope erstellen und wiederverwenden. `enqueue(collection, recordId, payload)` speichert eine Änderung lokal; `snapshot()` liefert records, pending, conflicts, cursor und lastSync. Pending enthält die noch nicht bestätigten lokalen Werte. `synchronize()` überträgt und lädt Änderungen; bei Fehler erneut aufrufen. `resolve(changeId, keepLocal: true/false)` löst Konflikte bewusst auf. Ein offener Schreibvorgang pro Datensatz; weitere Bearbeitungen werden vorerst abgelehnt. Speicher ist pro Kopplung isoliert, alte Kopplungsdaten werden nicht automatisch gelöscht. Der verschlüsselte JSON-Snapshot ist ein Prototyp für kleine Datenmengen, keine skalierbare SQLite-Datenbank. Automatische Wiederholung im Hintergrund folgt separat.

## 0.3.3 – Automatische Synchronisation

Nach `client.initialize()` und erfolgreicher Kopplung einen `AutoSyncController(OfflineScope(client, 'shared'))` erstellen und `start()` aufrufen. Änderungen über `enqueue` und Konfliktauflösung über `resolve` des Controllers ausführen. `addListener` meldet Statusänderungen; `lastError` enthält den letzten Fehler. `stop()` vor Scope- oder Kopplungswechsel abwarten, anschließend `dispose()`. Die Automatik arbeitet im Vordergrund, beim Resume und mit periodischen Wiederholungen (15 Sekunden, Fehler-Backoff 5–80 Sekunden). Kein Betrieb bei beendeter App und keine unmittelbare WLAN-Ereigniserkennung. In der Test-App ist die Automatik bewusst standardmäßig aus.

## 0.3.4 – App-zentrierte Kopplung
Neue Clients senden appId bei der Kopplung. Kühlschrank und Küchenzauber erhalten shared/write automatisch. Voc Wizard und unbekannte Apps benötigen Scope-Freigaben. Alt-Kopplungen behalten ihre Rechte; ältere Clients ohne appId benötigen weiterhin manuelle Freigaben.


## 0.3.5 - App-Icons

Neue Android-Launcher-Icons fuer Hub und Test-Client in allen fuenf Pixeldichten. Originalbilder unter assets/icon/launcher.png im jeweiligen App-Projekt. Keine Aenderung der Synchronisationslogik.

## 0.3.6 – Rollen für Voc Wizard

Im Gerätebereich Voc Wizard am Schloss die Rolle wählen: Lern-App
(gemeinsamer Lernstoff schreiben, eigener Fortschritt schreiben/lesen),
Parent (nur Lesen) oder keine Datenfreigabe. Die Rollen betreffen die
Datenbereiche vw_catalog_v2 und vw_progress_v2. Bestehende Kopplungen
bleiben erhalten; einmalige Rollenfreigabe nötig. Andere Apps und deren
bisherige allgemeine Datenbereich-Freigaben werden nicht verändert.
Spezielle Endpunkte record/manifests im bestehenden Sync-Pfad lesen
aktuelle Datensätze, ohne das gesamte Änderungsjournal auszulesen.

## 0.3.7 – Google Play Vorbereitung

Der Hub veröffentlicht ausschließlich das bestehende Paket
at.familysynchub.family_sync_hub; der separate Test-Client bleibt
ein Debug-Werkzeug. `build_play.ps1` erstellt nach Analyse und Tests ein
mit dem separaten Upload-Schlüssel signiertes AAB. Siehe PLAY_STORE.md.
Der HTTPS-Dienst, das Datenbankschema, die Kopplungsidentität und die
Rollenvergabe bleiben unverändert. Neu: API 36, Datenschutzhinweis,
Release-Backup-Ausschluss und korrigierte Versionsanzeige.

## 0.3.8 – integrierter Demo-Modus

Über **Demo-Modus / Demo mode** auf dem Dashboard können alle Nutzer den
Datenfluss ohne zweites Gerät, WLAN oder Konto ausprobieren. **Demo starten**
koppelt zwei interne Beispiel-Clients (App Küchenzauber), legt ein Rezept
an und ruft es ab. Push, Pull, eine serverseitig abgelehnte Schreibanfrage
(HTTP 403) und ein echter Revisionskonflikt sind interaktiv nachvollziehbar.
DE/EN umschaltbar. Siehe DEMO_TEST.md für die Abnahme und Reviewer-Hinweise.

Die Demo verwendet die unveränderten API-Routen des echten Hub-Servers,
einen ausschließlich an 127.0.0.1 gebundenen temporären HTTPS-Port,
Zertifikat-Pinning, eigene zufällige Pairing-Codes und Tokens, einen
separaten TLS-Schlüssel und eine SQLite-In-Memory-Datenbank. Sie nutzt
keinen Foreground-Service, mDNS oder echte Hub-Präferenzen. Demo-Tokens,
Kopplungen und Daten werden nicht dauerhaft gespeichert; beim Verlassen
wird der Demo-Server geschlossen und sein TLS-Schlüssel entfernt (nach
erzwungenem Prozessabbruch spätestens beim nächsten Demo-Start).
Der reguläre WLAN-Hub bleibt separat nutzbar. Es gibt keine Änderung
der produktiven SQLite-Schemaversion oder des produktiven TLS-Alias.
Der Test-Client und die Client-Bibliothek bleiben unverändert bei 0.3.5.
