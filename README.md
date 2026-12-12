# Meta Pokémon

Página estática con el meta competitivo: Pokémon más usados, sus sets (movimientos, objetos, habilidad, spread, tera) y equipos de ejemplo listos para importar en Showdown.

Formatos: VGC 2026 Reg M-C (Bo3), Battle Stadium Singles Reg M-C, Champions OU y Gen 9 OU.

## Cómo verla

Abre `index.html` en el navegador. No necesita servidor.

## Actualización

`scripts/update.ps1` descarga las estadísticas de uso más recientes de [Smogon](https://www.smogon.com/stats/), regenera `data/meta.js` y hace commit (y push, si el repo tiene remoto).

Una tarea programada de Windows ("Pokemon Meta Update") lo corre todos los días a las 9:00. Smogon publica estadísticas una vez al mes, así que la mayoría de los días no hay cambios y no se hace commit.

Para correrlo a mano:

```powershell
powershell -ExecutionPolicy Bypass -File scripts\update.ps1
```

Para cambiar formatos, edita la lista `$Formats` al inicio del script.

Los equipos se generan a partir de qué Pokémon aparecen juntos con más frecuencia; no son equipos de jugadores concretos.
