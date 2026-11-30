#!/bin/sh
set -e
PW="$MARIADB_ROOT_PASSWORD"
mariadb-dump -uroot -p"$PW" store > /tmp/qa995-store.sql
wc -l /tmp/qa995-store.sql
mariadb -uroot -p"$PW" -e "SELECT COUNT(*) AS productos_activos FROM store.products"
mariadb -uroot -p"$PW" -e "DROP DATABASE IF EXISTS qa_995_restore; CREATE DATABASE qa_995_restore"
mariadb -uroot -p"$PW" qa_995_restore < /tmp/qa995-store.sql
mariadb -uroot -p"$PW" -e "SELECT COUNT(*) AS productos_restorados FROM qa_995_restore.products; SELECT COUNT(*) AS productos_activos_intactos FROM store.products"
mariadb -uroot -p"$PW" -e "DROP DATABASE qa_995_restore"
rm -f /tmp/qa995-store.sql
