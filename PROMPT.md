# Prompt: convertir a Claude Code en orquestador multi-IA

Copia todo el bloque y pégalo en tu Claude Code. Construye el sistema desde cero en tu equipo,
te pide tus propias keys, prueba cada IA y al final se crea la skill a sí mismo.

````text
Quiero que te conviertas en ORQUESTADOR MULTI-IA. Construye en mi equipo un sistema local para delegar trabajo en paralelo a agentes de otras IAs (GLM de Z.ai, DeepSeek, Gemini vía Antigravity, opencode, Grok, otra cuenta Claude o cualquier API compatible), comunicarte con ellos mientras trabajan, vigilar la cuota de cada proveedor y validar lo que entregan. Objetivo: gastar mi cupo de Claude solo en lo que de verdad lo requiere (planificar, decidir, validar) y delegar lo mediano, rutinario y las búsquedas.

## 0. Antes de construir
1. Detecta qué hay: `command -v python3 claude agy opencode grok`. Para cada CLI que exista, revisa su `--help` y su modo no interactivo.
2. Pregúntame qué API keys y membresías tengo (Z.ai/GLM, DeepSeek, Antigravity, Grok, otra cuenta Claude…).
3. Las keys NUNCA van en prompts, mensajes, logs, commits ni en la skill: guárdalas en ~/agent-bus/secrets/<proveedor>.env con permisos 0600 (carpeta 0700).

## 1. Arquitectura (solo Python 3, sin dependencias, todo local, sin puertos)
~/agent-bus/
  bin/bus           CLI del canal de mensajes
  bin/bus-worker    daemon: un proceso por agente worker
  bin/bus-usage     puente de cuota + guardián
  providers.json    catálogo de IAs
  prompts/worker-protocol.md
  secrets/ profiles/ mail/ workers/ usage/ sandbox/   log.jsonl
Enlaza los 3 binarios en ~/.local/bin. Todo con permisos 0700/0600.

### 1.1 Canal `bus`
- Buzón por agente: mail/<agente>/inbox/*.json. Escritura atómica (archivo .tmp + os.rename). Nombre del archivo: <time_ns>-<id>.json, para que se ordenen.
- "Leer" = mover a mail/<agente>/archive/ con os.rename. Es atómico: si dos lectores compiten, solo uno lo obtiene.
- Mensaje: {id, ts, from, to, type, thread, reply_to, body}. Tipos: task, note, question, answer, result, error, status, wrapup, stop.
- Cada envío se agrega también a log.jsonl (historial).
- Variables de entorno: BUS_AGENT (identidad; por defecto "orchestrator"), BUS_THREAD (hilo por defecto) y BUS_ORCH.
- Subcomandos:
  - `send --to X [--type] [--thread] [--reply-to] "cuerpo"`: imprime el id.
  - `recv [--agent] [--wait s] [--thread] [--reply-to] [--types a,b] [--peek] [--json]`: si no hay mensajes, sale con código 1.
  - `ask "pregunta" [--to orchestrator] [--wait 600]`: envía un `question` y espera solo el mensaje con reply_to igual a su id. Imprime la respuesta; si se acaba el tiempo, sale con código 2 e imprime "sigue con tu mejor criterio".
  - `watch [--agent] [--new-only]`: imprime 1 línea por cada mensaje nuevo, sin consumirlo. Es la fuente de eventos para tu herramienta Monitor.
  - `log [-n] [--thread]`
  - `status`: lista los workers (vivo, busy o idle, hilo, mensajes en el buzón).
  - `spawn --name N --backend <proveedor> --cwd DIR [--model] [--idle-exit 1800] [--max-run 1200]`: lanza bus-worker desacoplado (start_new_session).
  - `stop N`
  - `secret <proveedor>`: lee la key por stdin, o la pide oculta con getpass, y la guarda en el key_file del proveedor con 0600.

### 1.2 Worker `bus-worker`
Bucle:
1. Lee su buzón cada 2 s; procesa los `wrapup` primero.
2. Antes de ejecutar, revisa usage/<proveedor>.json. Si dice `exhausted`, responde `error` ("reasigna") sin ejecutar nada.
3. Ejecuta el proveedor en el --cwd y **reanuda la sesión de ese hilo** (mapa hilo→session_id en workers/<n>/sessions.json).
4. Envía la respuesta final como `result` (con reply_to = id del mensaje).
5. Escribe workers/<n>/state.json con {pid, backend, model, status, thread, last_thread, cwd}.
6. Se apaga solo tras --idle-exit segundos sin trabajo.

Al primer mensaje de cada hilo, antepone el prompt de protocolo (§1.4). Le pasa al proceso del proveedor BUS_AGENT, BUS_THREAD, BUS_ORCH y el PATH con ~/agent-bus/bin, para que el agente pueda usar `bus`.

Si el proveedor falla (error, timeout o salida no parseable):
- Escribe workers/<n>/HANDOFF-<hilo>.md con la tarea, el error y la salida parcial.
- Envía `error` con la ruta del HANDOFF. Los archivos ya escritos se conservan.
- Si el error coincide con cuota/límite, marca usage/<proveedor>.json como {"status":"exhausted","epoch":…}. La marca caduca a las 6 h. Regex de cuota (insensible a mayúsculas): `rate.?limit|quota|RESOURCE_EXHAUSTED|usage limit|limit reached|insufficient.?balance|balance exhausted|\b40[23]\b|\b429\b|"code":\s*"?(1113|1308|1310)|overloaded|credit`.

`wrapup`:
- Si llega con un hilo desconocido, aplícalo al last_thread del worker. Esto es importante: si no, se ejecuta en una sesión vacía que no recuerda la tarea.
- El prompt de wrapup dice: "la cuota está por agotarse; termina el paso actual, no empieces nada nuevo, escribe HANDOFF.md (qué está hecho, qué falta, próximos pasos exactos, archivos tocados) y da tu informe".

`stop`: termina el bucle.

### 1.3 Backends (`kind` en providers.json). Prompt pasado como argumento, stdin=DEVNULL, timeout=--max-run
- `claude-compat`: cualquier API compatible con Anthropic (Z.ai, DeepSeek, Kimi, MiniMax, Qwen…). Corre Claude Code con ese modelo, así el modelo tiene todas las herramientas de Claude Code.
  - Comando: `claude -p PROMPT --output-format json --dangerously-skip-permissions --model M` y luego `--session-id <uuid nuevo>` o `--resume <sid>`.
  - Entorno: quita ANTHROPIC_API_KEY y define:
    - CLAUDE_CONFIG_DIR=~/agent-bus/profiles/<proveedor> (aislado: no toca mi login)
    - ANTHROPIC_BASE_URL y ANTHROPIC_AUTH_TOKEN=<key>
    - ANTHROPIC_MODEL, ANTHROPIC_DEFAULT_OPUS_MODEL y ANTHROPIC_DEFAULT_SONNET_MODEL = modelo principal
    - ANTHROPIC_DEFAULT_HAIKU_MODEL = modelo rápido
    - CLAUDE_CODE_SUBAGENT_MODEL = modelo principal
    - CLAUDE_CODE_DISABLE_NONESSENTIAL_TRAFFIC=1
  - Parseo: la última línea JSON de stdout trae `result`, `session_id` e `is_error`.
- `claude-account`: otra cuenta Claude. Igual que el anterior, pero sin variables de API: solo CLAUDE_CONFIG_DIR=<perfil> (login una vez con `CLAUDE_CONFIG_DIR=<perfil> claude` → /login). La cuenta principal usa el perfil por defecto.
- `agy` (Antigravity/Gemini): `agy -p PROMPT --model M --output-format json --dangerously-skip-permissions [--conversation <id>]`. El JSON trae {conversation_id, status:"SUCCESS", response}. Modelos: `agy models`.
- `opencode`: `opencode run -m M --format json --auto [--session <id>] PROMPT`. Emite NDJSON: concatena `part.text` de los eventos type=text; type=error es un fallo; `sessionID` es la sesión. Modelos: `opencode models` (los gratis a veces dan provider.no-route: prueba otro).
- `grok`: `grok -p PROMPT --output-format json --always-approve --cwd DIR [-s <uuid> | -r <sid>]`. Un JSON con type=error es un fallo. Login: `grok login --device-code`.

### 1.4 prompts/worker-protocol.md (se antepone al primer mensaje del hilo)
"Eres {name}, worker de un sistema multi-agente coordinado por {orch}; tu directorio es {cwd}.
- Tu respuesta final se envía sola como result.
- Si una duda te bloquea: `bus ask "pregunta" --wait 300`.
- En tareas largas puedes reportar avance (máximo 1 cada pocos minutos): `bus send --to {orch} --type status "..."`.
- Entre pasos grandes revisa correcciones con `bus recv --wait 0`.
- No inventes resultados.
- Trabaja solo en tu directorio. No borres lo que no creaste.
- No toques credenciales, ~/.claude ni ~/agent-bus/secrets. Nada de push, deploy, pagos ni envíos externos.
- Verifica antes de reportar.
- Formato del informe: ESTADO (hecho|parcial|bloqueado) / RESUMEN / ARCHIVOS / VERIFICACIÓN / NOTAS."

### 1.5 providers.json (entradas iniciales; agrega solo las que yo tenga)
- glm: claude-compat, base_url https://api.z.ai/api/anthropic, key ZAI_API_KEY, modelo principal = el más nuevo de `GET https://api.z.ai/api/paas/v4/models`, modelo rápido = la variante flash, usage "zai".
- glm-flash: igual que glm, con la variante flash como modelo principal.
- deepseek / deepseek-flash: claude-compat, base_url https://api.deepseek.com/anthropic, key DEEPSEEK_API_KEY, modelos según `GET https://api.deepseek.com/models`, usage "deepseek".
- gemini (Flash) / gemini-pro: agy.
- opencode: un modelo gratis.
- grok: kind grok.
- claude: claude-account, perfil por defecto, usage "claude-oauth".
- claude-alt: claude-account, perfil ~/agent-bus/profiles/claude-alt, usage "claude-oauth".
Cada entrada lleva un campo "tier" que dice para qué conviene.

### 1.6 bus-usage
`show` imprime, por proveedor, cada ventana con su % y su hora de reinicio:
- zai: `GET https://api.z.ai/api/monitor/usage/quota/limit` con header `Authorization: <key>` (sin "Bearer"). Lee data.limits[]: percentage, nextResetTime (en ms); unit 3 = horas (ventana de 5 h), unit 6 = semana. Si no viene success, muestra msg.
- claude-oauth: lee el accessToken de <perfil>/.credentials.json (claudeAiOauth.accessToken) y llama `GET https://api.anthropic.com/api/oauth/usage` con `Authorization: Bearer <token>` y `anthropic-beta: oauth-2025-04-20`. Usa limits[] (percent, resets_at, is_active) o, si no hay, five_hour/seven_day.utilization.
- deepseek: `GET https://api.deepseek.com/user/balance` con Bearer. Muestra el saldo en USD y lo marca bajo si queda menos de 1.
- none: "detección reactiva".

`guard --threshold 90 --every 300`:
- Al cruzar el umbral: marca usage/<p>.json como near-limit y envía `wrapup` al **hilo activo** de cada worker vivo de ese proveedor. Avisa al orchestrator por el bus e imprímelo.
- Desde 99%: marca `exhausted`.
- Si el uso baja del umbral (la ventana se reinició): limpia la marca.

## 2. Cómo trabajas tú como orquestador
1. Al iniciar un trabajo grande, ejecuta `bus-usage show`. Política según MI uso de Claude:
   - menos de 60%: delega lo mediano;
   - 60–80%: delega todo lo delegable;
   - 80% o más: delegación máxima y respuestas breves;
   - 90% o más: escribe ~/agent-bus/HANDOFF-orquestador.md (hilos abiertos, quién hace qué, qué falta validar), delega lo pendiente y avísame.
2. Asignación por costo:
   - opencode (gratis): trivial;
   - glm-flash, deepseek-flash o gemini: búsquedas, resúmenes y docs;
   - glm o deepseek: código, tests y refactors;
   - gemini-pro: razonamiento difícil;
   - claude-alt y luego claude: solo si es imprescindible.
   Lo crítico, lo irreversible o lo externo se queda contigo. Tus subagentes nativos gastan mi cupo de Claude: prefiere workers del bus.
3. Arma la herramienta Monitor con `bus watch --agent orchestrator --new-only` (timeout 30 min; vuelve a armarla cuando expire). Para esperar un resultado puntual, usa un Bash en background con un `until grep … log.jsonl` en vez de consultar en bucle.
4. Un worker por carpeta (o un worktree de git por worker). Cada tarea, autocontenida: OBJETIVO / CONTEXTO (rutas absolutas) / ALCANCE y NO TOCAR / HECHO CUANDO (comando y salida esperada) / ENTREGA. El worker no ve esta conversación.
5. Si un worker pregunta (`question`), responde rápido: `bus send --to W --type answer --reply-to <id> --thread <t> "..."`.
6. VALIDA SIEMPRE tú mismo: ejecuta los tests, prueba con casos que el worker no usó y revisa el diff. Si falla, devuelve el error exacto al mismo hilo o reasigna a otro proveedor.
7. Si llega un `error` con HANDOFF, lánzale la tarea a otro proveedor en la misma carpeta: "continúa desde el estado actual; lee el HANDOFF".
8. Al terminar: `bus stop`, y dime qué hizo cada IA y qué validaste tú.

## 3. Lecciones aprendidas (no las redescubras)
- Con claude-compat, el aviso `[claude-code:unrecognized_model]` es inofensivo, y `total_cost_usd` es una estimación ficticia: el cobro real es del plan del proveedor.
- Los modelos viejos de Z.ai se enrutan a otros: usa los nombres de /models.
- Un 402 "balance exhausted" (por ejemplo de Grok) significa sin saldo: hay que marcar el proveedor, no reintentar en bucle.
- Un worker ocupado solo ve wrapup o correcciones cuando revisa `bus recv` o al terminar su turno.
- Antigravity, opencode y Grok no exponen su cuota: solo se puede detectar por los errores.
- Los workers corren sin pedir permisos: dales siempre un --cwd acotado.

## 4. Pruebas obligatorias antes de darlo por listo
a) Con cada proveedor que tenga, delega en paralelo una tarea de menos de 5 minutos. Por ejemplo, a GLM: "crea primos.py con test; ANTES pregúntale al orquestador con bus ask qué nombre de archivo usar". Responde la pregunta y valida tú el resultado.
b) Simula la cuota: `bus-usage guard --threshold 5 --once` con un worker que ya haya hecho una tarea. Debe escribir un HANDOFF.md que recuerde esa tarea. Luego borra usage/*.json.
c) Pídele a otra IA que verifique tu documentación contra tu código, y corrige las discrepancias.
d) Deja corriendo `nohup bus-usage guard --threshold 90 --every 300 >> ~/agent-bus/usage-guard.log 2>&1 &`.

## 5. Al final
Crea la skill ~/.claude/skills/orquestar-ias/SKILL.md (frontmatter: name, y una description que diga cuándo usarla: delegar a otras IAs, paralelizar, uso de Claude alto). Debe resumir §2, §3, los comandos y cómo agregar un proveedor nuevo:
- API compatible con Anthropic: agrega una entrada claude-compat;
- API solo compatible con OpenAI: configúrala como provider de opencode;
- CLI nueva: agrega su build()/parse() en bus-worker;
- medición de cuota nueva: agrega un adaptador en bus-usage.
Guarda en tu memoria qué proveedores funcionan, y muéstrame la tabla final: proveedor | estado | cuota.
````
