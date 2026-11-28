# Solución de problemas (lecciones de las pruebas)

| Síntoma | Causa / solución |
|---|---|
| `[claude-code:unrecognized_model] {"model":"glm-…"}` en stderr | Inofensivo: Claude Code no conoce el nombre del modelo, pero lo usa igual. |
| `total_cost_usd` alto con GLM/DeepSeek | Es una estimación de Claude Code con precios de Claude, no el cobro real. El cobro real es del plan o saldo del proveedor. |
| La API de Z.ai devuelve otro modelo (p.ej. pides `glm-4.6` y responde `glm-5.3-flash`) | El plan enruta los modelos viejos. Usa los nombres de `GET https://api.z.ai/api/paas/v4/models`. |
| opencode: `provider.no-route / Model unavailable` | Ese modelo gratis no está disponible ahora. Prueba otro de `opencode models`. |
| Grok: `402 … usage balance exhausted` | Sin saldo. El worker lo marca `exhausted` por 6 h y responde error con HANDOFF. |
| Grok: `Not signed in` | `grok login --device-code`. |
| `bus-usage`: `sin login en …/claude-alt` | Falta `CLAUDE_CONFIG_DIR=~/agent-bus/profiles/claude-alt claude` → `/login`. |
| `bus-usage`: error 401 en Claude | Token OAuth vencido: abre `claude` en ese perfil una vez para que lo renueve. |
| El worker no contesta | `bus status` (¿`detenido`?), `tail ~/agent-bus/workers/<w>/worker.log`. Si está `busy` mucho rato, puede estar en una tarea larga; `--max-run` lo corta y envía un error con HANDOFF. |
| La pregunta del worker quedó sin respuesta | `bus ask` expira (el protocolo del worker usa `--wait 300`; el comando trae 600 s por defecto) y el worker sigue con su mejor criterio. Responde más rápido o pon una espera mayor en el prompt. |
| El monitor dejó de avisar | Los Monitor expiran (máx. 30 min). Vuelve a armarlo. Lo pendiente sigue en el buzón: `bus recv`. |
| `wrapup` sin efecto | Si el worker está ocupado, lo procesa al terminar el turno actual (en su hilo activo). Si estaba libre y sin hilos, se ignora. |
| Proveedor marcado `exhausted` por error | `rm ~/agent-bus/usage/<proveedor>.json`. |
| Un mensaje se "perdió" | Todos quedan en `~/agent-bus/log.jsonl` (`bus log --thread <t>`) y los leídos en `mail/<agente>/archive/`. |
| Un worker quedó `detenido` sin entregar | Revisa `workers/<w>/worker.log`. Desde esta versión, un evento raro del stream ya no tumba al worker, y la sesión se guarda al empezar cada turno: relánzalo con `bus spawn` y escríbele en el mismo hilo (`bus send --thread <t>`) para que retome con su contexto. |
| El turno se cortó por `--max-run` | Los archivos se conservan. Pídele en el mismo hilo que cierre e informe, o sube `--max-run` para tareas grandes. |

