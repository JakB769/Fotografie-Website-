# Fotogalerie für Kunden

Seite: https://jakb769.github.io/Fotografie-Website-/

- **Fotograf** meldet sich an, legt Galerien an, lädt die Erstauswahl hoch (1080p-Vorschau, Metadaten werden übernommen) und später die fertigen Fotos (unverändert, volle Auflösung).
- **Kunde** öffnet `…/?g=<geheimer Code>`, wählt mit ♡, bewertet 1–5 Sterne, schickt die Auswahl ab und lädt später die fertigen Fotos herunter.

Technik:
- Daten und Login: Supabase-Projekt „Fotografie“ (`aziebljrutkglavifpyt`, Frankfurt).
- Fotos: Supabase-Speicher, Bucket `fotos` (1 GB gratis). Optional später Cloudflare R2: Bucket `fotogalerie` anlegen, Secrets setzen und die öffentliche Adresse in `R2PUB` in `index.html` eintragen.
- Uploads und Löschen laufen über die Edge Function `r2` (`supabase/functions/r2`). Sie prüft, ob der Aufrufer Fotograf ist, und hat die geheimen R2-Schlüssel als Secrets (`R2_ACCESS_KEY_ID`, `R2_SECRET_ACCESS_KEY`, `R2_ENDPOINT`, optional `R2_BUCKET`).
- Der erste registrierte Account wird automatisch Fotograf.
