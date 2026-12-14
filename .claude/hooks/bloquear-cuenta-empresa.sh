#!/usr/bin/env bash
# Tapp es un proyecto personal: ninguna sesión de Claude Code abierta con la
# cuenta de la empresa (dominio invupos.com) puede leer, editar ni ejecutar nada aquí.
# Sale con código 2 para que Claude Code bloquee el prompt o la herramienta.

dominio_bloqueado="invupos.com"
config="${CLAUDE_CONFIG_DIR:-$HOME}/.claude.json"

[ -f "$config" ] || exit 0

email=$(python3 -c '
import json, sys
try:
    cuenta = json.load(open(sys.argv[1])).get("oauthAccount") or {}
    print(cuenta.get("emailAddress", ""))
except Exception:
    pass
' "$config")

case "$(printf '%s' "$email" | tr '[:upper:]' '[:lower:]')" in
  *"@$dominio_bloqueado")
    echo "BLOQUEADO: este proyecto es personal y la cuenta de empresa $email no puede usarse aquí. Cierra la sesión y abre Claude Code con la cuenta personal (CLAUDE_CONFIG_DIR=~/.claude-personal)." >&2
    exit 2
    ;;
esac
exit 0
