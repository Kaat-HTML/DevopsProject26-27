FROM 2fauth/2fauth:9.0.1
# De SSO-knop van 2FAuth heet standaard "OpenID". De tekst zit gecompileerd in de frontend-bundel, dus die vervangen we door "Authelia". Het bouwen faalt als de tekst niet gevonden wordt, bijvoorbeeld na een upgrade.
RUN f=$(grep -l 'label.openid' /srv/public/build/assets/*.js) && sed -i 's/s:`OpenID`/s:`Authelia`/g' "$f" && grep -q 's:`Authelia`' "$f"
