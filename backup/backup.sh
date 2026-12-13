#!/bin/sh
# Backup van de homepc-stack naar een restic-repository (Backblaze B2).
# Gebruik: backup.sh [backup|restore-test|<commando>]
#   backup        maakt dumps, een nieuwe snapshot en ruimt oude snapshots op (standaard)
#   restore-test  zet de laatste snapshot terug in /restore en controleert die
#   <commando>    wordt uitgevoerd, bv. "restic snapshots"
set -eu

DUMPS=/work/dumps
RESTORE=/restore

backup() {
    mkdir -p "$DUMPS"

    # Postgres: logische dump, consistent terwijl de app draait
    pg_dump --format=custom --file="$DUMPS/airtrail.dump"
    # SQLite: online backup via de sqlite-API, consistent terwijl de app draait
    sqlite3 /src/discountbandit/database.sqlite ".backup '$DUMPS/discountbandit.sqlite'"
    sqlite3 /src/2fauth/database.sqlite ".backup '$DUMPS/2fauth.sqlite'"
    sqlite3 /src/backlog/backlog.db ".backup '$DUMPS/backlog.sqlite'"
    sqlite3 /src/uptimekuma/kuma.db ".backup '$DUMPS/uptimekuma.sqlite'"
    # Authelia kan nog niet gestart zijn; zonder database is er niets om te dumpen
    if [ -f /src/authelia/db.sqlite3 ]; then
        sqlite3 /src/authelia/db.sqlite3 ".backup '$DUMPS/authelia.sqlite'"
    fi

    restic cat config >/dev/null 2>&1 || restic init
    # De ruwe SQLite-bestanden worden overgeslagen; hun inhoud zit in de dumps
    restic backup --tag homepc \
        --exclude '/src/uptimekuma/kuma.db*' \
        --exclude '/src/2fauth/database.sqlite*' \
        --exclude '/src/authelia/db.sqlite3*' \
        "$DUMPS" /src/airtrail-uploads /src/uptimekuma /src/2fauth /src/adguard-conf /src/env /src/authelia
    restic forget --keep-daily 7 --keep-weekly 4 --keep-monthly 6 --prune
}

count_rows() {
    for t in $(psql -At -d "$1" -c "SELECT table_name FROM information_schema.tables WHERE table_schema = 'public' ORDER BY 1"); do
        echo "$t $(psql -At -d "$1" -c "SELECT count(*) FROM \"$t\"")"
    done
}

restore_test() {
    rm -rf "$RESTORE"
    mkdir -p "$RESTORE"
    restic restore latest --target "$RESTORE"

    # Postgres: zet de dump terug in een aparte database, de live database blijft ongemoeid
    dropdb --if-exists airtrail_restore_test
    createdb airtrail_restore_test
    pg_restore --no-owner --dbname=airtrail_restore_test "$RESTORE$DUMPS/airtrail.dump"
    count_rows airtrail >/tmp/live-counts
    count_rows airtrail_restore_test >/tmp/restored-counts
    diff /tmp/live-counts /tmp/restored-counts
    dropdb airtrail_restore_test

    for db in "$RESTORE$DUMPS"/*.sqlite; do
        [ "$(sqlite3 "$db" 'PRAGMA integrity_check')" = ok ] || { echo "FOUT: $db is beschadigd" >&2; exit 1; }
    done

    diff -r /src/adguard-conf "$RESTORE/src/adguard-conf"
    diff -r /src/airtrail-uploads "$RESTORE/src/airtrail-uploads"
    cmp /src/env/.env "$RESTORE/src/env/.env"
    diff -r /src/authelia/secrets "$RESTORE/src/authelia/secrets"
    cmp /src/authelia/users_database.yml "$RESTORE/src/authelia/users_database.yml"

    rm -rf "$RESTORE"
    echo "Restore-test geslaagd"
}

case "${1:-backup}" in
    backup) backup ;;
    restore-test) restore_test ;;
    *) exec "$@" ;;
esac
