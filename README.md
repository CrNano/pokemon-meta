# Meta Pokémon

Página estática con el meta competitivo de Pokémon Champions y Showdown: cientos de equipos de torneo con sets completos, núcleos más comunes, uso con % de victorias y builds.

## Fuentes

- **[Pikalytics](https://www.pikalytics.com/)**: uso, % de victorias, builds, núcleos y top teams de la regulación VGC actual (se detecta sola).
- **[Limitless](https://play.limitlesstcg.com/)**: equipos completos del top 8/16 de torneos recientes.
- **[Smogon](https://www.smogon.com/stats/)**: estadísticas mensuales de VGC, BSS, Champions OU y Gen 9 OU, con equipos generados por co-ocurrencia.

## Cómo verla

Abre `index.html` en el navegador (no necesita servidor) o entra a la versión de GitHub Pages.

## Actualización

`scripts/update.ps1` regenera `data/live.js` (diario) y `data/smogon.js` (cuando Smogon publica un mes nuevo), hace commit y push.

Una tarea programada de Windows ("Pokemon Meta Update") lo corre todos los días a las 9:00. Para correrlo a mano:

```powershell
powershell -ExecutionPolicy Bypass -File scripts\update.ps1
```

La configuración (formatos, días de torneos, mínimo de jugadores) está al inicio del script.
