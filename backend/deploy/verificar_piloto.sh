#!/usr/bin/env bash
# Banco de pruebas aislado. PostgreSQL local, permisos de administración por sudo.
set -euo pipefail
cd "$(dirname "$0")/.."
export KADIR_PRUEBA="kadir_prueba_$(tr -d '-' </proc/sys/kernel/random/uuid)"
[[ "$KADIR_PRUEBA" =~ ^kadir_prueba_[0-9a-f]{32}$ ]]
psql_admin() {
  sudo -n -u postgres psql -Xq -v ON_ERROR_STOP=1 -d app_db -c "$1"
}
psql_admin "CREATE SCHEMA $KADIR_PRUEBA AUTHORIZATION kadir_web"
limpiar_ensayo() {
  psql_admin "SET client_min_messages TO warning; DROP SCHEMA $KADIR_PRUEBA CASCADE"
  echo 'Esquema de prueba retirado'
}
trap limpiar_ensayo EXIT
venv/bin/python -B deploy/verificar_piloto.py
