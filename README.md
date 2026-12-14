# Self-hosted setup (DevOps projectopdracht)

Mijn eigen server thuis (`homepc`) draait een Docker Compose-stack met een reverse proxy, een infopagina, een eigen applicatie (Game Backlog) en een aantal diensten die ik zelf gebruik. Via Tailscale Funnel is alles publiek bereikbaar via HTTPS. Alle diensten behalve de infopagina vragen eerst een login bij Authelia (single sign-on).

## Diensten en links

Alle links gaan via `https://devops26-27.tail4df462.ts.net`.

| Dienst | Link | Login |
| --- | --- | --- |
| Infopagina (deze setup uitgelegd) | https://devops26-27.tail4df462.ts.net/ | geen |
| Authelia (inlogpagina) | https://devops26-27.tail4df462.ts.net/authelia/ | hier log je in voor de diensten hieronder |
| AirTrail | https://devops26-27.tail4df462.ts.net/airtrail/ | Authelia (SSO) |
| 2FAuth (2FA-codes) | https://devops26-27.tail4df462.ts.net/2fauth/ | Authelia (SSO) |
| Game Backlog (eigen app) | https://devops26-27.tail4df462.ts.net/backlog/ | Authelia (geen eigen login) |
| Uptime Kuma (status) | https://devops26-27.tail4df462.ts.net:8443/ | Authelia, daarna eigen login |
| AdGuard Home (DNS-beheer) | https://devops26-27.tail4df462.ts.net:10000/ | Authelia, daarna eigen login |

## Architectuur

- **Caddy** is de reverse proxy. Hij luistert alleen op `127.0.0.1` en stuurt het verkeer door naar de juiste dienst. Caddy zelf vraagt geen certificaten aan: TLS wordt door Tailscale Funnel afgehandeld.
- **Tailscale Funnel** maakt de server publiek bereikbaar. Het gebruikt alleen de poorten 443 (Caddy, alle paden), 8443 (Uptime Kuma) en 10000 (AdGuard Home).
- **Authelia** (`authelia/`) is de centrale login. Caddy stuurt elk verzoek naar een beveiligde dienst eerst langs Authelia (`forward_auth`, het `gate`-blok in `proxy/Caddyfile`). AirTrail en 2FAuth loggen daarna via OIDC in bij Authelia. Game Backlog vertrouwt alleen de `Remote-User`-header die Caddy meestuurt.
- **Netwerken**:
  - `proxy`: Caddy en alle diensten die via de proxy bereikbaar zijn.
  - `backend`: intern netwerk zonder internettoegang. Hier draaien de database van AirTrail (Postgres), AirTrail zelf en de backup-container (die zit ook in `proxy`, zodat hij naar Backblaze kan). De database is niet bereikbaar van buitenaf.
  - `backlog-net`: intern netwerk zonder internettoegang, met alleen Caddy en Game Backlog. Zo is Caddy het enige toegangspunt tot Backlog.
- **Infopagina** (`site/`) is een nginx-container die een read-only map serveert. Wijzigingen in `site/index.html` zijn meteen live.

## Mappenstructuur

| Pad | Inhoud |
| --- | --- |
| `docker-compose.yml` | Alle services, netwerken en volumes. De Game Backlog-image staat inline in deze file. |
| `proxy/Caddyfile` | Routes van de reverse proxy. Beveiligde routes gebruiken het `gate`-blok (Authelia). |
| `authelia/` | Configuratie van Authelia. Het gebruikersbestand en de geheimen staan in git-ignore (zie [Login (SSO)](#login-sso)). |
| `scripts/` | Hulpscripts, bijvoorbeeld `maak-authelia-secrets.ps1`. |
| `site/` | De statische infopagina. |
| `backup/` | Backup-image en het script `backup.sh` (restic). |
| `backlog/` | Mijn eigen applicatie (Python, Flask, SQLite). |
| `2fauth/` | Data van 2FAuth. |
| `2fauth-image/` | Dockerfile die de 2FAuth-image vastpint op 9.0.1 en de SSO-knop van "OpenID" naar "Authelia" zet. Het bouwen faalt als de tekst na een upgrade niet meer klopt. |
| `airtrail-image/` | Dockerfile die de AirTrail-image vastpint op v3.14.0 en na het inloggen naar `/airtrail/` laat gaan in plaats van `/`. Het bouwen faalt als de tekst na een upgrade niet meer klopt. |
| `adguard/conf/`, `adguard/work/` | Configuratie en data van AdGuard Home. |
| `.env.example` | Overzicht van alle variabelen. Kopieer dit naar `.env` en vul de waarden in. |

## Secrets

Secrets staan in `.env` en in `authelia/secrets/`. Beide staan in `.gitignore` en horen niet in git. In `.env.example` staan alleen de namen van de variabelen, zonder waarden. De geheimen voor Authelia maakt het script `scripts/maak-authelia-secrets.ps1` aan. Het gebruikersbestand `authelia/users_database.yml` maak je zelf, zie [Login (SSO)](#login-sso).

## Login (SSO)

Authelia is de centrale login. Caddy controleert bij elk verzoek naar een beveiligde dienst of je ingelogd bent. Zonder sessie kom je op de inlogpagina `https://devops26-27.tail4df462.ts.net/authelia/`. Eén login geldt voor alle beveiligde diensten.

- **AirTrail** stuurt je direct door naar Authelia (`OAUTH_AUTO_LOGIN`). Het eigen wachtwoordformulier is via `?autoLogin=false` nog bereikbaar. Het account moet eerst aan Authelia gekoppeld zijn onder Instellingen → Beveiliging. AirTrail stuurt de login terug naar `https://devops26-27.tail4df462.ts.net/login` (zonder `/airtrail`), daarom staat die URL in `authelia/configuration.yml` en routeert Caddy `/login` en `/_app/*` naar AirTrail. Na het inloggen gaat AirTrail naar `/airtrail/` (zie `airtrail-image/`).
- **2FAuth** logt via OIDC in: kies de knop om in te loggen met Authelia op de loginpagina van de dienst. 2FAuth stuurt na het inloggen naar `/accounts` zonder het `/2fauth`-subpad, daarom stuurt Caddy `/accounts` door naar `/2fauth/accounts`.
- **Game Backlog** heeft geen eigen login. Die is alleen beschermd door Authelia.
- **Uptime Kuma en AdGuard Home** vragen na Authelia nog hun eigen login. Die ondersteunen geen SSO.

**Gebruikers aanmaken** (eenmalig, en opnieuw bij een nieuwe gebruiker):

1. Kopieer het voorbeeld:

   ```powershell
   Copy-Item authelia\users_database.yml.example authelia\users_database.yml
   ```

2. Maak per gebruiker een wachtwoord-hash. Kies het wachtwoord zelf en typ het in de prompt. Het wachtwoord komt nergens in een bestand; alleen de hash komt in `users_database.yml`:

   ```powershell
   docker run --rm -it authelia/authelia:4.39.28 authelia crypto hash generate argon2
   ```

3. Kopieer de waarde na `Digest:` (die begint met `$argon2id$`) naar het veld `password:` van die gebruiker, tussen enkele aanhalingstekens. Vul ook de naam en het e-mailadres in. 2FAuth koppelt via het e-mailadres: als dat adres al bij een ander 2FAuth-account hoort, weigert 2FAuth de SSO-login.

4. Herstart Authelia zodat het bestand opnieuw wordt ingelezen:

   ```powershell
   docker compose restart authelia
   ```

Het bestand bevat alleen hashes, maar het staat toch niet in git. Het wordt direct in de container gemount en niet door Compose ingelezen, dus `$`-tekens hoef je hier niet te verdubbelen. Zonder dit bestand start Authelia niet en krijgen de beveiligde diensten een 502.

Het account `leerkracht` heeft een eigen wachtwoord. Geef dat wachtwoord buiten git om door.

## Opstarten (eerste keer)

1. Kopieer het voorbeeld en vul de waarden in:

   ```powershell
   Copy-Item .env.example .env
   ```

2. Maak de geheimen voor Authelia aan. Het script draait één keer op homepc (Docker Desktop moet aanstaan). Bestaande geheimen worden niet overschreven:

   ```powershell
   .\scripts\maak-authelia-secrets.ps1
   ```

   Het script zet de geheimen in `authelia\secrets\` en de clientgeheimen voor AirTrail en 2FAuth in `.env`. Het toont de waarden niet. Maak daarna het gebruikersbestand aan, zie [Login (SSO)](#login-sso), voordat je de stack start. Een oude `BACKLOG_PASSWORD_HASH` in `.env` is niet meer nodig en mag weg.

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
3. `docker compose up -d --build --remove-orphans`, daarna wordt Caddy altijd opnieuw aangemaakt. Een gewijzigde `proxy/Caddyfile` wordt alleen actief in een nieuwe Caddy-container.
4. Controle dat de infopagina via Caddy een 200 teruggeeft.

De deploy raakt de runtime-data (databases, logs, AdGuard-data) niet aan: die staat niet in git.

**Eenmalig instellen op homepc**

1. Op GitHub: Settings > Actions > Runners > New self-hosted runner, kies Windows x64. Installeer de runner in een map buiten het project, bijvoorbeeld `C:\actions-runner`, en voer het `config.cmd`-commando uit dat GitHub toont. Start daarna `run.cmd` in een terminal die open blijft.
2. Op GitHub: Settings > Secrets and variables > Actions > Variables. Maak een variabele `DEPLOY_DIR` aan met het volledige pad naar deze projectmap.
3. Docker Desktop moet draaien en de runner moet onder je eigen Windows-account draaien, want Docker-toegang is per gebruiker.
4. Zorg dat `authelia\users_database.yml` in de projectmap staat en dat de Authelia-geheimen er zijn (`.\scripts\maak-authelia-secrets.ps1`, zie [Opstarten](#opstarten-eerste-keer)). Zonder die bestanden start Authelia niet en krijgen de beveiligde diensten een 502. Zie ook [Login (SSO)](#login-sso).

**Handmatig uitrollen**: Actions > Deploy > Run workflow.

**Terugdraaien**: maak met `git revert <commit>` een commit die de wijziging ongedaan maakt, en push die. De deploy rolt dan de vorige versie uit.

## Aanpassen

- **Een Caddy-route wijzigen** (`proxy/Caddyfile`): Caddy leest deze file via een bind mount van één bestand. Een gewone herstart pakt de wijziging dan niet op. Gebruik:

  ```powershell
  docker compose up -d --force-recreate --no-deps caddy
  ```

- **Een nieuwe dienst toevoegen**:
  1. Voeg de service toe aan `docker-compose.yml`, op het netwerk `proxy` (en `backend` als er een database bij hoort).
  2. Voeg een route toe aan `proxy/Caddyfile` volgens het patroon van een bestaande route: `handle /naam/*`, dan `import gate` (de login), dan `uri strip_prefix /naam`, dan `reverse_proxy`. Zonder `import gate` is de dienst publiek zonder login.
  3. Pin de image op een exacte versie.
  4. Als de dienst publiek moet, kan dat alleen via een van de Funnel-poorten 443, 8443 of 10000. Gebruik zo nodig een extra Caddy-poort en zet die via Funnel open.
  5. Herstart Caddy met de force-recreate hierboven.

- **Image-versie verhogen**: pas de tag in `docker-compose.yml` aan en voer `docker compose up -d <dienst>` uit. Zet de images altijd op een vaste versie, niet op `latest`.

- **Game Backlog aanpassen**: wijzig `backlog/app.py` en bouw opnieuw met `docker compose up -d --build backlog`.

- **Wachtwoord of gebruiker van de login wijzigen**: pas `authelia\users_database.yml` aan (zie [Login (SSO)](#login-sso)) en herstart Authelia met `docker compose restart authelia`.

- **Een nieuwe secret toevoegen**: voeg de variabele toe aan `.env` en aan `.env.example` (zonder waarde).

- **Infopagina aanpassen**: wijzig `site/index.html`. De wijziging is direct zichtbaar, er is geen herstart nodig.

## Backups

De backups gaan met [restic](https://restic.net/) naar Backblaze B2. Alles wordt versleuteld voordat het de server verlaat. Het script staat in `backup/backup.sh` en draait in de container `backup`. Die staat achter het profiel `backup`, dus `docker compose up -d` start hem nooit. GitHub is geen backup voor data: het bewaart alleen code en configuratie.

**Wat er in een backup zit**

- Databases, als consistente dump terwijl de diensten draaien: `pg_dump` voor AirTrail en `sqlite3 .backup` voor 2FAuth, Game Backlog, Uptime Kuma en Authelia.
- Bestanden: AirTrail-uploads, de data van Uptime Kuma en 2FAuth (zonder de ruwe database-bestanden, die staan als dump in de snapshot), de AdGuard-configuratie, `.env`, de Authelia-geheimen (`authelia\secrets\`) en het gebruikersbestand (`authelia\users_database.yml`).
- `.env` zit er bewust in. `TWOFAUTH_APP_KEY` is nodig om de teruggezette 2FAuth-gegevens te kunnen lezen.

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

Dit zet de laatste snapshot terug in een tijdelijke map in de container en herstelt de AirTrail-dump in een aparte database `airtrail_restore_test`. Daarna vergelijkt het de rijen met de live database en controleert het de SQLite-bestanden, de AdGuard- en AirTrail-bestanden, `.env`, de Authelia-geheimen en het gebruikersbestand. Die laatste twee moeten op de host bestaan, anders faalt de test (zie [Login (SSO)](#login-sso)). De live database blijft ongemoeid. Draai dit direct na een backup: als er in AirTrail in de tussentijd data is bijgekomen, faalt de rijenvergelijking terwijl de backup in orde is.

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
   | `work\dumps\2fauth.sqlite` | `2fauth\database.sqlite` |
   | `work\dumps\backlog.sqlite` | volume `backlog_data`, als `backlog.db` |
   | `work\dumps\uptimekuma.sqlite` | volume `uptimekuma_data`, als `kuma.db` (verwijder eerst `kuma.db-wal` en `kuma.db-shm`) |
   | `src\airtrail-uploads\` | volume `airtrail_uploads` |
   | `src\uptimekuma\` | volume `uptimekuma_data` |
   | `src\2fauth\` | `2fauth\` |
   | `src\adguard-conf\` | `adguard\conf\` |
   | `src\env\.env` | `.env` |
   | `work\dumps\authelia.sqlite` | `authelia\db.sqlite3` (verwijder eerst `authelia\db.sqlite3-journal` als die bestaat) |
   | `src\authelia\secrets\` | `authelia\secrets\` |
   | `src\authelia\users_database.yml` | `authelia\users_database.yml` |

## Handmatige stappen (niet in git)

Deze dingen staan niet in de repository. Zonder deze stappen werkt de setup niet, of niet volledig:

- **Funnel**: de drie `tailscale funnel`-commando's, zie [Opstarten](#opstarten-eerste-keer).
- **Backblaze B2**: de bucket en application key, zie [Backups](#backups).
- **Authelia**: `authelia\users_database.yml` en `authelia\secrets\`, zie [Login (SSO)](#login-sso).
- **GitHub-runner**: `run.cmd` moet draaien om deploys uit te voeren. Laat hem bij het inloggen starten, bijvoorbeeld via de Taakplanner onder je eigen account, zodat hij na een herstart vanzelf werkt.

## Open punten

- Backups automatisch laten draaien (nu handmatig). De restore-test is gedaan vóór de laatste Authelia-wijzigingen en moet opnieuw.
- Inloggen via SSO: laptop en telefoon werken. De laatste aanpassingen bij AirTrail en 2FAuth moeten nog op beide apparaten worden gecontroleerd.
- Uptime Kuma en AdGuard Home vragen na Authelia nog een eigen login. Bij Kuma kan dat uit (Disable Auth in de instellingen van Kuma). Die instelling staat in de Kuma-database en dus niet in git.
- Registratie dichtzetten bij 2FAuth.
- Secrets roteren die in eerdere commits publiek stonden.
- Netwerken verder opdelen: de meeste diensten delen nu het netwerk `proxy`.
- Naast 443 staan ook de poorten 8443 (Uptime Kuma) en 10000 (AdGuard Home) publiek open. Dat wijkt af van het voorbeeld in de opdracht.
