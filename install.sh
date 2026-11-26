#!/usr/bin/env bash
# Instala el orquestador multi-IA (agent-bus) y la skill para Claude Code.
# Uso:  bash install.sh            (no pide keys; se agregan luego con `bus secret <proveedor>`)
set -euo pipefail
KIT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="${BUS_ROOT:-$HOME/agent-bus}"
BIN="$HOME/.local/bin"
SKILL="$HOME/.claude/skills/orquestar-ias"

command -v python3 >/dev/null || { echo "Falta python3"; exit 1; }
mkdir -p "$ROOT"/{bin,prompts,secrets,profiles/claude-alt,mail,workers,usage,sandbox} "$BIN" "$SKILL/reference"
chmod -R go-rwx "$ROOT"

cp "$KIT"/bin/bus "$KIT"/bin/bus-worker "$KIT"/bin/bus-usage "$ROOT/bin/"
chmod 700 "$ROOT"/bin/*
cp "$KIT/prompts/worker-protocol.md" "$ROOT/prompts/"
if [ -f "$ROOT/providers.json" ]; then
  echo "providers.json ya existe: se conserva (el de ejemplo queda en providers.example.json)"
  cp "$KIT/providers.example.json" "$ROOT/providers.example.json"
else
  cp "$KIT/providers.example.json" "$ROOT/providers.json"
fi
for b in bus bus-worker bus-usage; do ln -sf "$ROOT/bin/$b" "$BIN/$b"; done

cp "$KIT/SKILL.md" "$SKILL/SKILL.md"
cp "$KIT"/reference/*.md "$SKILL/reference/"

echo
echo "Instalado en $ROOT  (CLIs: bus, bus-worker, bus-usage en $BIN)"
case ":$PATH:" in *":$BIN:"*) ;; *) echo "AVISO: agrega $BIN a tu PATH";; esac
echo
echo "CLIs de proveedores detectadas:"
for c in claude agy opencode grok; do printf '  %-9s %s\n' "$c" "$(command -v $c || echo 'no instalada')"; done
echo
echo "Siguiente paso: guardar las keys que tengas, p.ej.:"
echo "  bus secret glm        # Z.ai (GLM)"
echo "  bus secret deepseek   # DeepSeek"
echo "y verificar:  bus-usage show"
