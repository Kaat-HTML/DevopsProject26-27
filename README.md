# Self-hosted setup (DevOps projectopdracht)

Mijn eigen server thuis (`homepc`) draait een Docker Compose-stack met een reverse proxy, een infopagina, een eigen applicatie (Game Backlog) en een aantal diensten die ik zelf gebruik. Via Tailscale Funnel is alles publiek bereikbaar via HTTPS.

## Diensten en links

Alle links gaan via `https://homepc.tail4df462.ts.net`.

| Dienst | Link | Login |
| --- | --- | --- |
| Infopagina (deze setup uitgelegd) | https://homepc.tail4df462.ts.net/ | geen |
| AirTrail | https://homepc.tail4df462.ts.net/airtrail/ | eigen login |
| Discount Bandit (prijzen) | https://homepc.tail4df462.ts.net/prijzen/ | eigen login |
| 2FAuth (2FA-codes) | https://homepc.tail4df462.ts.net/2fauth/ | eigen login |
| Game Backlog (eigen app) | https://homepc.tail4df462.ts.net/backlog/ | basic auth: gebruikersnaam `lucas` + wachtwoord |
| Uptime Kuma (status) | https://homepc.tail4df462.ts.net:8443/ | eigen login |
| AdGuard Home (DNS-beheer) | https://homepc.tail4df462.ts.net:10000/ | eigen login |

Lokaal (zonder Funnel) kan de infopagina, Game Backlog en AdGuard Home ook via `http://info.localhost`, `http://backlog.localhost` en `http://adguard.localhost`. Dat werkt alleen op de server zelf.

## Architectuur

- **Caddy** is de reverse proxy. Hij luistert alleen op `127.0.0.1` en stuurt het verkeer door naar de juiste dienst. Caddy zelf vraagt geen certificaten aan: TLS wordt door Tailscale Funnel afgehandeld.
- **Tailscale Funnel** maakt de server publiek bereikbaar. Het gebruikt alleen de poorten 443 (Caddy, alle paden), 8443 (Uptime Kuma) en 10000 (AdGuard Home).
- **Netwerken**:
  - `proxy`: Caddy en alle diensten die via de proxy bereikbaar zijn.
  - `backend`: intern netwerk zonder internettoegang. Hier draaien de database van AirTrail (Postgres) en AirTrail zelf. De database is niet bereikbaar van buitenaf.
- **Infopagina** (`site/`) is een nginx-container die een read-only map serveert. Wijzigingen in `site/index.html` zijn meteen live.

## Mappenstructuur

| Pad | Inhoud |
| --- | --- |
| `docker-compose.yml` | Alle services, netwerken en volumes. De Game Backlog-image staat inline in deze file. |
| `proxy/Caddyfile` | Routes van de reverse proxy en de basic auth van Game Backlog. |
| `site/` | De statische infopagina. |
| `backup/` | Backup-image en het script `backup.sh` (restic). |
| `backlog/` | Mijn eigen applicatie (Python, Flask, SQLite). |
| `database/sqlite/` | Database van Discount Bandit (SQLite). |
| `2fauth/` | Data van 2FAuth. |
| `adguard/conf/`, `adguard/work/` | Configuratie en data van AdGuard Home. |
| `logs/` | Logs van Discount Bandit. |
| `.env.example` | Overzicht van alle variabelen. Kopieer dit naar `.env` en vul de waarden in. |

## Secrets

Secrets staan in `.env`. Dat bestand staat in `.gitignore` en hoort niet in git. In `.env.example` staan alleen de namen van de variabelen, zonder waarden.

## Opstarten (eerste keer)

1. Kopieer het voorbeeld en vul de waarden in:

   ```powershell
   Copy-Item .env.example .env
   ```

   `APP_KEY` moet in het formaat `base64:<uitvoer van openssl rand -base64 32>` staan.

2. Maak de wachtwoord-hash voor Game Backlog. Kies het wachtwoord zelf:

   ```powershell
   docker run --rm -it caddy:2.11.9 caddy hash-password
   ```

   Zet de hash in `.env` bij `BACKLOG_PASSWORD_HASH`, en verdubbel **elk** `$`-teken: `$2a$14$...` wordt `$$2a$$14$$...`. Compose vervangt anders `$`-variabelen en de hash raakt beschadigd. Caddy crasht dan en alle publieke diensten geven een 502.

3. Controleer de compose-configuratie zonder de secrets te tonen:

   ```powershell
   docker compose config --quiet
   ```

   Gebruik nooit `docker compose config` zonder `--quiet`: dat print alle secrets.

4. Zet Funnel aan (eenmalig, in PowerShell op de server):

   ```powershell
   tailscale funnel --bg 80
   tailscale funnel --bg --https=8443 8081
   tailscale funnel --bg --https=10000 8082
   ```

   Funnel moet eerst aanstaan voor de node in het Tailscale-account.

5. Start de stack:

   ```powershell
   docker compose up -d
   ```

6. Controleer of alles draait:

   ```powershell
   docker compose ps
   docker compose logs caddy
   ```

   Alle services horen `running` te zijn en Caddy mag geen fouten loggen.

## Dagelijks gebruik

- Status: `docker compose ps`
- Logs van een dienst: `docker compose logs -f <dienst>`, bijvoorbeeld `backlog`.
- Stoppen: `docker compose down` (volumes blijven behouden).

## Automatisch uitrollen

Een push naar `main` start de workflow [deploy.yml](.github/workflows/deploy.yml). Die draait op een self-hosted GitHub Actions runner op deze server en werkt in de projectmap (niet in een kopie):

1. `git pull --ff-only` van `main`.
2. Controle van `docker-compose.yml` en de Caddyfile. Bij een fout blijven de draaiende containers ongewijzigd.
3. `docker compose up -d --build --remove-orphans`. Als `proxy/Caddyfile` is veranderd, wordt Caddy opnieuw aangemaakt.
4. Controle dat de infopagina via Caddy een 200 teruggeeft.

De deploy raakt de runtime-data (databases, logs, AdGuard-data) niet aan: die staat niet in git.

**Eenmalig instellen op homepc**

1. Op GitHub: Settings > Actions > Runners > New self-hosted runner, kies Windows x64. Installeer de runner in een map buiten het project, bijvoorbeeld `C:\actions-runner`, en voer het `config.cmd`-commando uit dat GitHub toont. Start daarna `run.cmd` in een terminal die open blijft.
2. Op GitHub: Settings > Secrets and variables > Actions > Variables. Maak een variabele `DEPLOY_DIR` aan met het volledige pad naar deze projectmap.
3. Docker Desktop moet draaien en de runner moet onder je eigen Windows-account draaien, want Docker-toegang is per gebruiker.

**Handmatig uitrollen**: Actions > Deploy > Run workflow.

**Terugdraaien**: maak met `git revert <commit>` een commit die de wijziging ongedaan maakt, en push die. De deploy rolt dan de vorige versie uit.

## Aanpassen

- **Een Caddy-route wijzigen** (`proxy/Caddyfile`): Caddy leest deze file via een bind mount van één bestand. Een gewone herstart pakt de wijziging dan niet op. Gebruik:

  ```powershell
  docker compose up -d --force-recreate --no-deps caddy
  ```

- **Een nieuwe dienst toevoegen**:
  1. Voeg de service toe aan `docker-compose.yml`, op het netwerk `proxy` (en `backend` als er een database bij hoort).
  2. Voeg een route toe aan `proxy/Caddyfile`, bijvoorbeeld `handle_path /naam/*`.
  3. Pin de image op een exacte versie.
  4. Als de dienst publiek moet, kan dat alleen via een van de Funnel-poorten 443, 8443 of 10000. Gebruik zo nodig een extra Caddy-poort en zet die via Funnel open.
  5. Herstart Caddy met de force-recreate hierboven.

- **Image-versie verhogen**: pas de tag in `docker-compose.yml` aan en voer `docker compose up -d <dienst>` uit. Zet de images altijd op een vaste versie, niet op `latest`.

- **Game Backlog aanpassen**: wijzig `backlog/app.py` en bouw opnieuw met `docker compose up -d --build backlog`.

- **Wachtwoord van Game Backlog wijzigen**: maak een nieuwe hash (stap 2 hierboven), pas `.env` aan en herstart Caddy met de force-recreate.

- **Een nieuwe secret toevoegen**: voeg de variabele toe aan `.env` en aan `.env.example` (zonder waarde).

- **Infopagina aanpassen**: wijzig `site/index.html`. De wijziging is direct zichtbaar, er is geen herstart nodig.

## Backups

De backups gaan met [restic](https://restic.net/) naar Backblaze B2. Alles wordt versleuteld voordat het de server verlaat. Het script staat in `backup/backup.sh` en draait in de container `backup`. Die staat achter het profiel `backup`, dus `docker compose up -d` start hem nooit. GitHub is geen backup voor data: het bewaart alleen code en configuratie.

**Wat er in een backup zit**

- Databases, als consistente dump terwijl de diensten draaien: `pg_dump` voor AirTrail en `sqlite3 .backup` voor Discount Bandit, 2FAuth, Game Backlog en Uptime Kuma.
- Bestanden: AirTrail-uploads, de data van Uptime Kuma en 2FAuth (zonder de ruwe database-bestanden, die staan als dump in de snapshot), de AdGuard-configuratie en `.env`.
- `.env` zit er bewust in. `APP_KEY` en `TWOFAUTH_APP_KEY` zijn nodig om teruggezette gegevens te kunnen lezen.

**Niet in de backup**: Caddy-certificaten (`caddy_data`, `caddy_config`; Caddy maakt die opnieuw aan), AdGuard-statistieken en -filters (`adguard/work`) en logs.

**Eenmalig instellen**

1. Maak in Backblaze B2 een privé bucket aan, bijvoorbeeld `homepc-backups`.
2. Maak een application key met toegang tot die bucket. Bewaar `keyID` en `applicationKey` meteen: de key wordt maar één keer getoond.
3. Vul deze waarden in `.env` in (niet in git):

   ```
   RESTIC_REPOSITORY=b2:homepc-backups:homepc
   RESTIC_PASSWORD=<lang wachtwoord>
   B2_ACCOUNT_ID=<keyID>
   B2_ACCOUNT_KEY=<applicationKey>
   ```

   `RESTIC_PASSWORD` versleutelt de backups. Bewaar dit wachtwoord ook buiten de server, bijvoorbeeld in een wachtwoordmanager. Zonder dit wachtwoord zijn de backups onbruikbaar, ook al staat `.env` op de server zelf. Gebruik geen `$` in deze waarden.

**Backup maken** (handmatig; de eerste keer maakt het script de repository in B2 aan):

```powershell
docker compose --profile backup run --rm --no-deps --build backup
```

**Terugzetten testen**

```powershell
docker compose --profile backup run --rm --no-deps backup restore-test
```

Dit zet de laatste snapshot terug in een tijdelijke map in de container en herstelt de AirTrail-dump in een aparte database `airtrail_restore_test`. Daarna vergelijkt het de rijen met de live database en controleert het de SQLite-bestanden, de AdGuard- en AirTrail-bestanden en `.env`. De live database blijft ongemoeid. Draai dit direct na een backup: als er in AirTrail in de tussentijd data is bijgekomen, faalt de rijenvergelijking terwijl de backup in orde is.

**Snapshots bekijken**

```powershell
docker compose --profile backup run --rm --no-deps backup restic snapshots
```

**Terugzetten van een echte backup** (handmatig):

1. Zet de laatste snapshot terug naar de map `restore\` op de host:

   ```powershell
   docker compose --profile backup run --rm --no-deps -v "${PWD}\restore:/restore" backup restic restore latest --target /restore
   ```

2. Stop de stack met `docker compose down`, zet de bestanden terug en start weer met `docker compose up -d`. De paden in de snapshot beginnen met `work\` en `src\`:

   | Uit `restore\` | Terug naar |
   | --- | --- |
   | `work\dumps\airtrail.dump` | Inladen met `pg_restore` in de database `airtrail` van de `db`-container |
   | `work\dumps\discountbandit.sqlite` | `database\sqlite\database.sqlite` |
   | `work\dumps\2fauth.sqlite` | `2fauth\database.sqlite` |
   | `work\dumps\backlog.sqlite` | volume `backlog_data`, als `backlog.db` |
   | `work\dumps\uptimekuma.sqlite` | volume `uptimekuma_data`, als `kuma.db` (verwijder eerst `kuma.db-wal` en `kuma.db-shm`) |
   | `src\airtrail-uploads\` | volume `airtrail_uploads` |
   | `src\uptimekuma\` | volume `uptimekuma_data` |
   | `src\2fauth\` | `2fauth\` |
   | `src\adguard-conf\` | `adguard\conf\` |
   | `src\env\.env` | `.env` |

## Open punten

- Backups automatisch laten draaien (nu handmatig).
- Automatisch uitrollen: de runner op homepc registreren en de eerste deploy groen krijgen (zie hierboven).
- Registratie dichtzetten bij 2FAuth en Discount Bandit.
- Secrets roteren die in eerdere commits publiek stonden.
