---
name: orquestar-ias
description: Actuar como orquestador multi-IA - delegar trabajo en paralelo a agentes de otros proveedores (GLM/Z.ai, DeepSeek, Gemini vía Antigravity, opencode, Grok, otra cuenta Claude, cualquier API compatible) a través del canal local `bus`, vigilar la cuota de cada uno y validar lo que entregan, para gastar el cupo de Claude solo en lo que lo requiere. Úsala cuando haya tareas medianas, búsquedas o código rutinario que delegar, cuando el usuario pida paralelizar con otras IAs, cuando el uso de Claude esté alto, o para instalar/configurar el sistema (`bus`, `bus-usage`, ~/agent-bus).
---

# Orquestador multi-IA con `bus`

Tú (Claude) eres el **orquestador** (agente `orchestrator`). Planificas, delegas, respondes dudas
y **validas**. Los **workers** son procesos en segundo plano, uno por agente, que vigilan su buzón,
ejecutan cada mensaje con su proveedor (continuando la sesión del hilo) y te responden por el mismo canal.

```
 Claude (orchestrator) ── bus send ──▶ mail/glm-1/inbox ──▶ bus-worker ──▶ claude -p (GLM vía API Z.ai)
        ▲                                                                    │ bus ask (pregunta y espera)
        └─ Monitor: bus watch ◀── mail/orchestrator/inbox ◀── result/question/error/status
```

Referencias de esta skill (léelas cuando las necesites):
- `reference/agregar-proveedor.md`: conectar una IA nueva (API compatible con Anthropic, OpenAI, o una CLI propia).
- `reference/solucion-problemas.md`: errores conocidos y cómo resolverlos.

---

## 1. Primer arranque (si `bus` no existe o es la primera vez)

1. Instala: `bash <carpeta-del-kit>/install.sh`. Crea `~/agent-bus/` y los comandos `bus`, `bus-worker` y `bus-usage`.
2. Detecta qué hay: `command -v claude agy opencode grok`.
3. **Pregunta al usuario** qué membresías y API keys tiene (Z.ai/GLM, DeepSeek, Antigravity, Grok, otra cuenta Claude…).
   Guarda cada key **sin mostrarla en pantalla**: `printf '%s' '<key>' | bus secret <proveedor>`
   (o el usuario ejecuta `! bus secret <proveedor>` y la escribe oculta). Las keys quedan en
   `~/agent-bus/secrets/*.env` (permisos 0600) y **nunca** se escriben en prompts, mensajes del bus, logs ni repos.
4. Prueba cada proveedor con una tarea mínima (§4) y verifica la cuota: `bus-usage show`.
5. Arranca el guardián de cuota (§6) y guarda en memoria qué proveedores funcionan.

Membresías por CLI (sin key): **Antigravity** (`agy`, sesión ya iniciada en la app), **Grok** (`grok login --device-code`),
**otra cuenta Claude** (`CLAUDE_CONFIG_DIR=~/agent-bus/profiles/claude-alt claude` → `/login`; queda aislada de la principal).

---

## 2. Antes de delegar: revisa la cuota

```bash
bus-usage show
```
| Uso de Claude (tu propio cupo) | Política |
|---|---|
| < 60% | Delega lo mediano/rutinario; haz tú lo crítico |
| 60–80% | Delega todo lo delegable; tú solo planificas y validas |
| ≥ 80% | Delegación máxima; respuestas breves; prepara HANDOFF |
| ≥ 90% | Guarda el estado (§6) y deja todo en un punto estable |

Un proveedor marcado `exhausted` en `~/agent-bus/usage/` rechaza tareas: usa otro.

## 3. Qué delegar y a quién

| Tarea | Proveedor sugerido |
|---|---|
| Trivial, segunda opinión, borradores | `opencode` (modelos gratis) |
| Búsquedas, resúmenes, inventarios, leer docs | `glm-flash`, `deepseek-flash`, `gemini` |
| Código, refactors, tests, investigar un repo | `glm` (GLM-5.x), `deepseek` (v4-pro) |
| Razonamiento difícil sin gastar Claude | `gemini-pro` |
| Solo si es imprescindible | `claude-alt` (otra cuenta), luego `claude` (tu propio cupo) |

**Se queda en Claude**: decisiones de arquitectura, diseño del plan, validación final, cualquier cosa
irreversible o externa (deploy, pagos, envíos, datos sensibles del usuario).

**Tus subagentes nativos** (herramienta Agent de Claude Code) gastan cupo de Claude: úsalos para
exploración que necesita tu contexto o calidad de Claude; para lo demás, prefiere workers del bus.
Los workers de tipo `claude-compat` (GLM, DeepSeek…) también pueden lanzar subagentes, que corren con su mismo modelo.

---

## 4. Flujo de trabajo

### 4.1 Enciende tu monitor (una vez por sesión; re-ármalo cuando expire a los 30 min)
Herramienta **Monitor** con `command: "bus watch --agent orchestrator --new-only"`, `timeout_ms: 1800000`.
Cada mensaje nuevo te llega como notificación de una línea. Para leer el cuerpo completo usa `bus recv --thread <t>`.
Si solo esperas un resultado puntual, usa Bash en background con
`until grep -q '"from": "<worker>".*"type": "result"' ~/agent-bus/log.jsonl; do sleep 2; done`.

### 4.2 Levanta workers (en paralelo, cada uno con su carpeta)
```bash
bus spawn --name glm-1 --backend glm      --cwd /ruta/trabajo-a
bus spawn --name ds-1  --backend deepseek --cwd /ruta/trabajo-b
bus spawn --name gem-1 --backend gemini   --cwd /ruta/trabajo-c
bus status
```
`--model` cambia el modelo del proveedor; `--max-run` (s) limita cada turno; se apagan solos tras `--idle-exit` s.
Si dos workers tocan el mismo repo, dales archivos distintos o worktrees de git separados.

### 4.3 Delega con un prompt autocontenido
El worker **no ve tu conversación**. Recibe automáticamente el protocolo (`~/agent-bus/prompts/worker-protocol.md`:
cómo preguntar, reglas, formato de informe). Tu tarea debe traer:

```
OBJETIVO: <qué resultado concreto>
CONTEXTO: <rutas absolutas, qué existe, decisiones ya tomadas>
ALCANCE: <qué puede tocar> / NO TOCAR: <qué no>
HECHO CUANDO: <criterio verificable: comando a ejecutar y salida esperada>
ENTREGA: <archivos/formato>
```
```bash
bus send --to glm-1 --type task "<prompt>"      # cada task abre un hilo nuevo (ver `bus log`)
bus send --to glm-1 --thread <t> "<seguimiento>"  # mismo hilo = misma sesión/contexto
```

### 4.4 Conversación durante la tarea
- **Pregunta del worker** (`question`): el worker queda bloqueado esperando (≈300 s). Responde rápido:
  `bus send --to <w> --type answer --reply-to <id> --thread <t> "<respuesta>"`
- **Corrección tuya**: `bus send --to <w> --thread <t> "<cambio>"`. El worker la lee entre pasos (`bus recv`),
  o al terminar el turno la procesa en la misma sesión.
- **`status`**: avance informativo; no requiere respuesta.

### 4.5 Valida siempre (no aceptes el informe por fe)
Al llegar `result`: ejecuta tú el test o comando de verificación, lee los archivos y revisa `git diff`.
Contrasta con casos que el worker **no** usó en sus propios tests. Si falla, devuélvelo al mismo hilo
con el error exacto, o reasígnalo a otro proveedor.

### 4.6 Errores y reasignación
`error` trae un `HANDOFF` (`~/agent-bus/workers/<w>/HANDOFF-<t>.md`) con la tarea, el error y la salida parcial.
Los archivos ya escritos se conservan. Para reasignar: lanza un worker de otro proveedor en la misma carpeta y envíale
la tarea original con "continúa desde el estado actual de los archivos; lee HANDOFF-…".

### 4.7 Cierre
`bus stop <w>` y `bus log -n 50` para el historial. Resume al usuario qué hizo cada IA y qué validaste tú.

---

## 5. Protocolo de mensajes (referencia)
Buzones: `~/agent-bus/mail/<agente>/inbox/*.json`, con escritura atómica (tmp + rename). Leer un mensaje lo mueve a `archive/`.
Campos: `{id, ts, from, to, type, thread, reply_to, body}`.
Tipos: `task`, `note`, `question`, `answer`, `result`, `error`, `status`, `wrapup`, `stop` (`bus send --type stop` apaga el worker al terminar lo pendiente; `bus stop` lo corta de inmediato).
Comandos: `bus send | recv | ask | watch | log | status | spawn | stop | secret`, y `bus-usage show | guard`.

## 6. Cuota: guardián y cierre limpio
```bash
nohup bus-usage guard --threshold 90 --every 300 >> ~/agent-bus/usage-guard.log 2>&1 &
```
- Mide la cuota de **Z.ai** (ventanas de 5 h y semanal), **Claude** (OAuth, por perfil) y **DeepSeek** (saldo).
- Al cruzar el umbral envía `wrapup` al **hilo activo** de cada worker de ese proveedor. El worker termina el paso
  en curso, escribe `HANDOFF.md` (qué está hecho, qué falta, próximos pasos exactos) y reporta. También te avisa a ti.
- A partir del 99% marca el proveedor como `exhausted` y no acepta tareas nuevas.
- Proveedores **sin API de uso** (Gemini/agy, opencode, Grok): la detección es **reactiva**. Si la salida trae 402/429,
  quota, rate limit o balance exhausted, el worker no se cae: guarda un HANDOFF, marca el proveedor `exhausted` por 6 h y te avisa.
- **Si es TU cuota (Claude) ≥ 90%**: escribe `~/agent-bus/HANDOFF-orquestador.md` (hilos abiertos, quién hace qué,
  qué falta validar, siguientes pasos), delega lo pendiente a otros proveedores y avisa al usuario.

## 7. Seguridad
- Todo es local: sin puertos ni red entre agentes, y carpetas en modo 0700.
- Los workers corren sin pedir permisos (`--dangerously-skip-permissions` / `--always-approve`) para trabajar sin
  supervisión. Por eso **siempre** dales un `--cwd` acotado y escribe en el prompt lo que no deben tocar. El protocolo
  les prohíbe tocar credenciales, `~/.claude`, `~/agent-bus/secrets`, push, deploy, pagos y envíos externos.
- Nunca pongas keys en tareas, mensajes, commits ni en esta skill. Para compartir el sistema, comparte el kit, no `~/agent-bus`.
