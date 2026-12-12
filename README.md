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
