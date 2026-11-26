# Agregar un proveedor de IA

El catálogo vive en `~/agent-bus/providers.json`. Cada entrada tiene un `kind`, que define cómo se ejecuta,
y un `usage`, que define cómo se mide su cuota.

## A) API compatible con Anthropic (la vía preferida)
Z.ai (GLM), DeepSeek, Moonshot/Kimi, MiniMax, Qwen y otros publican un endpoint `/anthropic`. El worker corre
**Claude Code** apuntando a esa API, con un `CLAUDE_CONFIG_DIR` aislado en `~/agent-bus/profiles/<proveedor>`.
Así el modelo recibe todas las herramientas de Claude Code (leer/escribir archivos, bash, subagentes) y no toca el login principal.

```json
"kimi": {
  "kind": "claude-compat",
  "base_url": "https://<host>/anthropic",
  "key_file": "secrets/kimi.env", "key_var": "KIMI_API_KEY",
  "model": "<modelo-principal>", "small_model": "<modelo-rápido>",
  "usage": "none",
  "tier": "para qué conviene"
}
```
Luego: `printf '%s' '<key>' | bus secret kimi`.

Comprueba primero que el endpoint responde:
```bash
curl -s <base_url>/v1/messages -H "x-api-key: $KEY" -H 'anthropic-version: 2023-06-01' \
  -H 'Content-Type: application/json' -d '{"model":"<modelo>","max_tokens":20,"messages":[{"role":"user","content":"OK"}]}'
```
Para listar los modelos disponibles, la mayoría expone `GET <host>/models` o `/v1/models` (API estilo OpenAI).

Endpoints conocidos:
| Proveedor | base_url | uso |
|---|---|---|
| Z.ai (GLM) | `https://api.z.ai/api/anthropic` | `zai` → `GET https://api.z.ai/api/monitor/usage/quota/limit` (header `Authorization: <key>`) |
| DeepSeek | `https://api.deepseek.com/anthropic` | `deepseek` → `GET https://api.deepseek.com/user/balance` |

## B) Solo compatible con OpenAI
Configúralo como provider personalizado de **opencode** (en `~/.config/opencode/`, revisa `opencode --help`)
y usa `"kind": "opencode", "model": "<provider>/<modelo>"`.

## C) Membresía con CLI propia (sin API key)
| kind | CLI | modo headless que usa el worker | sesión |
|---|---|---|---|
| `agy` | Antigravity (Gemini, etc.) | `agy -p … --model M --output-format json --dangerously-skip-permissions` | `conversation_id`, se reanuda con `--conversation` |
| `opencode` | opencode | `opencode run -m M --format json --auto` | `sessionID`, se reanuda con `--session` |
| `grok` | Grok CLI | `grok -p … --output-format json --always-approve` | `-s <uuid>` para crear, `-r` para reanudar |
| `claude-account` | Claude Code | `claude -p … --output-format json` con `CLAUDE_CONFIG_DIR=<perfil>` | `--session-id` para crear, `--resume` para reanudar |

Modelos: `agy models`, `opencode models`.

### Nueva CLI (otro tipo)
En `bin/bus-worker` agrega:
1. En `build()`: la línea de comando headless, que recibe el prompt y reanuda la sesión si existe `sid`.
2. En `parse()`: la extracción de `(texto_final, session_id, es_error)` desde la salida JSON.
Prueba primero la CLI a mano con un "Responde solo: hola" y mira el formato exacto de la salida (también en errores).

## D) Medición de cuota (`usage`)
En `bin/bus-usage` agrega una función `usage_<x>(p)` que devuelva
`{"windows": [{"window": "5h", "percent": 37.0, "resets_at": "..."}]}` y regístrala en `ADAPTERS`.
Para saldo prepago usa `{"window": "saldo", "percent": 100 si es bajo, si no 0, "balance": 8.5}`.
Sin API de uso, pon `"usage": "none"`: queda la detección reactiva (si hace falta, amplía la expresión `QUOTA_RE` de `bus-worker`).
La cuota de Claude se lee con el token OAuth del perfil (`<perfil>/.credentials.json`) en
`GET https://api.anthropic.com/api/oauth/usage` (header `anthropic-beta: oauth-2025-04-20`).
