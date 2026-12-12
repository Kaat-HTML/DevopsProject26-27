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

Nog niet ingesteld. De plannen: versleutelde kopieën van de volumes en de database-dumps, lokaal en extern, plus een getest terugzetten. GitHub is geen backup voor data, het bewaart alleen code en configuratie.

## Open punten

- Backups bouwen en testen.
- Automatisch uitrollen bij een push (nu gebeurt er niets bij een push).
- Python-image van Game Backlog vastpinnen op een exacte versie.
- Runtime-data (databases, logs, AdGuard-data) uit git halen. Die staan nu nog getrackt.
- Registratie dichtzetten bij 2FAuth en Discount Bandit.
- Secrets roteren die in eerdere commits publiek stonden.
