# Orquestador multi-IA para Claude Code

Convierte a tu Claude Code en un **orquestador**: reparte tareas en paralelo a otras IAs
(GLM de Z.ai, DeepSeek, Gemini con Antigravity, opencode, Grok, otra cuenta Claude o cualquier API compatible),
conversa con ellas mientras trabajan, valida lo que entregan y vigila la cuota de cada una
para que tu plan de Claude rinda más. Ninguna tarea queda a medias si se acaba el cupo.

## Qué trae
- `SKILL.md`: la skill que le enseña a Claude a orquestar.
- `bin/`: el sistema (`bus`, el canal; `bus-worker`, los agentes; `bus-usage`, la cuota). Solo usa Python 3, sin dependencias.
- `providers.example.json`: catálogo de IAs, **sin keys**.
- `install.sh`: instala todo en `~/agent-bus` y la skill en `~/.claude/skills/orquestar-ias`.

## Opción A: sin instalar nada, solo el prompt
Copia el contenido de [`PROMPT.md`](PROMPT.md) y pégalo en tu Claude Code: lo construye desde cero en tu equipo.

## Opción B: instalar este kit ya probado (pégale esto a tu Claude Code)
> Clona https://github.com/Bizzgrowth/orquestador-multi-ia e instala el orquestador multi-IA: lee su `SKILL.md`, ejecuta `install.sh`,
> detecta qué CLIs de IA tengo, pregúntame qué API keys y membresías tengo, guárdalas con `bus secret`
> sin mostrarlas, prueba cada proveedor con una tarea corta delegada, valida los resultados tú mismo,
> muéstrame `bus-usage show` y deja corriendo el guardián de cuota al 90%.

Requisitos: Linux o macOS, `python3` y Claude Code. Opcionales según lo que tengas: `agy` (Antigravity), `opencode`, `grok`.

## Ver a los agentes en vivo
Cada worker registra lo que hace en `~/agent-bus/workers/<nombre>/live.jsonl`: mensajes recibidos,
razonamiento, cada herramienta con su resultado, respuestas y el final. Para seguirlo desde la terminal:
`tail -f ~/agent-bus/workers/<nombre>/live.jsonl | jq -r '"\(.k): \(.t)"'`.

## Proveedores deshabilitados
Pon `"enabled": false` en una entrada de `providers.json` para que `bus spawn` la rechace (útil para una key
de saldo prepago que no quieres gastar). Solo se fuerza con `--force`, y `bus-usage` deja de consultarla.

## Qué necesitas tú
- Las **API keys** de tus proveedores (Z.ai, DeepSeek…). Se guardan solo en tu equipo (`~/agent-bus/secrets`, permisos 0600).
- Las **membresías por CLI** (Antigravity, Grok) con sesión ya iniciada.

## Uso diario
Pídele a Claude cosas como *"delega esto a GLM y a Gemini en paralelo y valida"*, o simplemente trabaja normal:
la skill le indica que revise la cuota y que delegue lo mediano por su cuenta.
