# RHTFLOW TEST: Exchange-E-Mail-Eingang

Nur RHTFLOW TEST, nur aktive Benutzer mit den bestehenden Kontovoraussetzungen. Der Menüpunkt zeigt offene und verworfene Vorschläge; die Liste zeigt jeweils die neuesten 100. Normale Tickets und die Produktionsdatenbank werden nicht geändert. Erst „Speichern“ im vorausgefüllten Ticketformular erzeugt ein Ticket. Es gibt keine ausgehenden E-Mails, keine automatische Antwort und keine Änderungen am Exchange-Postfach. Importiert werden Betreff, Absender, Empfangszeit und Mailtext als Klartext; automatische Übernahme von Mailanhängen gehört nicht zu diesem Pilot.

## Microsoft 365 vorbereiten

1. Einen separaten Testordner in einem freigegebenen Postfach anlegen und ausschließlich künstliche Beispielmails dort ablegen. Der Import kann einen eindeutig benannten Ordner „TESTSYSTEM“ auf oberster Ebene oder direkt unter dem Posteingang finden. Alternativ die exakte Ordner-ID hinterlegen. Es werden keine Nachrichten aus dem normalen Posteingang gelesen.
2. Eine eigene Entra-App für TEST anlegen. Tenant-ID und Client-ID identifizieren die App. Durch einen Exchange-Administrator **Application Mail.Read** in **Exchange Application RBAC** ausschließlich für das genehmigte Postfach zuweisen. Keine mandantenweiten Mailrechte in Entra erteilen; diese wirken zusätzlich. Den erlaubten Zugriff auf das Testpostfach und den verweigerten Zugriff auf ein anderes Postfach prüfen. Exchange begrenzt auf das Postfach; der Importer zusätzlich auf die konfigurierte Ordner-ID.
3. Das Client Secret direkt in den Secrets der Edge Functions des **Supabase-Testprojekts** speichern, nicht im Git-Repository, Chat, Frontend oder Produktionsprojekt.

[Microsoft: Exchange Application RBAC](https://learn.microsoft.com/en-us/exchange/permissions-exo/application-rbac) · [Microsoft: unveränderliche IDs](https://learn.microsoft.com/en-us/graph/outlook-immutable-id)

## TEST konfigurieren

Im Supabase-Testprojekt beim Edge-Dienst `rhtflow-test-exchange-sync`:

| Secret / Einstellung | Zweck |
| --- | --- |
| `EXCHANGE_TENANT_ID`, `EXCHANGE_CLIENT_ID`, `EXCHANGE_CLIENT_SECRET` | Zugangsdaten der dedizierten TEST-App |
| `EXCHANGE_TEST_MAILBOX`, `EXCHANGE_TEST_FOLDER_NAME` | freigegebenes Postfach und genau `TESTSYSTEM` (alternativ `EXCHANGE_TEST_FOLDER_ID`) |
| `EXCHANGE_IMPORT_FROM` | UTC-Startzeit als ISO-Datum; ältere E-Mails werden übersprungen |
| `EXCHANGE_SYNC_KEY` | unabhängiger Zufallswert mit mindestens 32 Zeichen, nur für den Hintergrundaufruf |
| `EXCHANGE_ENABLED` | nur für einen ausdrücklich aktivierten Hintergrundabruf auf `true` setzen |

Für den ersten manuellen Abruf in RHTFLOW TEST mit einem aktiven Benutzer anmelden und **E-Mail-Eingang → Testordner abrufen** wählen. Dabei ist kein separater Trigger-Schlüssel und keine Aktivierung eines Hintergrundjobs nötig. Ohne festen Startzeitpunkt werden beim manuellen Abruf nur Testmails aus den letzten 24 Stunden berücksichtigt. Das Postfach wird nie verändert. Für einen regelmäßigen Job sind Startzeit, Trigger-Schlüssel und ausdrückliche Aktivierung erforderlich. Bei Drosselung die `Retry-After`-Angabe beachten. Der Dienst speichert den letzten erfolgreich verarbeiteten Delta-Zeiger.

Unter **Verwaltung → Benutzerverwaltung → Season-Editor** kann dem Menüpunkt **E-Mail-Eingang** je Season ein eigenes Icon zugewiesen werden. Es gilt für Desktopleiste, Smartphone-Menü und Seitenkopf.


[Supabase: Edge Functions planen](https://supabase.com/docs/guides/functions/schedule-functions)
