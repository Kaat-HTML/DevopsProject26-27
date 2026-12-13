FROM johly/airtrail:v3.14.0
# Na het inloggen via Authelia stuurt AirTrail naar "/", maar de app staat op /airtrail. Die redirect zit gecompileerd in de server-bundel, dus we vervangen die door "/airtrail/". Het bouwen faalt als de tekst niet gevonden wordt, bijvoorbeeld na een upgrade.
RUN f=$(grep -l 'oauth/consent?id=' /app/build/server/chunks/chunks/*.js) && sed -i 's#pending)}` : "/";#pending)}` : "/airtrail/";#' "$f" && grep -q 'pending)}` : "/airtrail/";' "$f"
