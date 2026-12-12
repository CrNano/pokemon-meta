(function () {
  const META = window.META;
  const $ = (id) => document.getElementById(id);
  const esc = (s) => String(s ?? "").replace(/[&<>"]/g, (c) => ({ "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;" }[c]));
  const arr = (x) => (x == null ? [] : Array.isArray(x) ? x : [x]);

  if (!META || !META.formats) {
    $("sub").textContent = "Todavía no hay datos. Ejecuta scripts/update.ps1.";
    return;
  }

  const formats = arr(META.formats);
  const [y, m] = META.month.split("-");
  const monthName = new Date(+y, +m - 1, 1).toLocaleDateString("es", { month: "long", year: "numeric" });
  $("sub").textContent = `Estadísticas de ${monthName} · actualizado ${META.generated}`;
  $("foot").innerHTML = `Datos: <a href="${esc(META.source)}">estadísticas de uso de Smogon</a> (partidas en Pokémon Showdown). Los equipos se generan a partir de qué Pokémon aparecen juntos con más frecuencia; no son equipos de jugadores concretos.`;

  let current = formats[0];
  let query = "";

  function renderTabs() {
    $("tabs").innerHTML = formats.map((f, i) =>
      `<button class="tab" role="tab" data-i="${i}" aria-selected="${f === current}">${esc(f.name)}<small>${esc(f.game)}</small></button>`
    ).join("");
  }

  function renderTeams() {
    $("teams").innerHTML = arr(current.teams).map((t, i) => `
      <article class="team">
        <div class="team-head">
          <h3>Equipo ${i + 1} · núcleo ${esc(t.core)}</h3>
          <button class="copy" data-i="${i}">Copiar</button>
        </div>
        <div class="members">
          ${arr(t.members).map((p) => `
            <div class="member">
              <b>${esc(p.name)}</b>
              <div class="meta">${esc(p.item)}${p.item && p.ability ? " · " : ""}${esc(p.ability)}</div>
              ${p.tera ? `<div class="meta">Tera ${esc(p.tera)}</div>` : ""}
              ${p.spread ? `<div class="meta">${esc(p.spread.nature)}${p.spread.evs ? " · " + esc(p.spread.evs) : ""}</div>` : ""}
              <ul>${arr(p.moves).map((mv) => `<li>${esc(mv)}</li>`).join("")}</ul>
            </div>`).join("")}
        </div>
      </article>`).join("") || `<div class="empty">Sin equipos para este formato.</div>`;
  }

  function list(items, key = "name") {
    return `<ol>${arr(items).map((x) => `<li>${esc(x[key])} <span>${x.pct}%</span></li>`).join("")}</ol>`;
  }

  function renderUsage() {
    const rows = arr(current.usage).filter((p) => p.name.toLowerCase().includes(query));
    const max = Math.max(...arr(current.usage).map((p) => p.usage), 1);
    $("usage").innerHTML = rows.map((p) => `
      <details class="mon">
        <summary>
          <span class="rank">${p.rank}</span>
          <b>${esc(p.name)}</b>
          <span class="bar"><span style="width:${(100 * p.usage / max).toFixed(1)}%"></span></span>
          <span class="pct">${p.usage.toFixed(1)}%</span>
        </summary>
        <div class="detail">
          <div><h4>Movimientos</h4>${list(p.moves)}</div>
          <div><h4>Objetos</h4>${list(p.items)}</div>
          <div><h4>Habilidad</h4>${list(p.abilities)}
            ${p.tera ? `<h4 style="margin-top:10px">Tera</h4><ol><li>${esc(p.tera.name)} <span>${p.tera.pct}%</span></li></ol>` : ""}
            ${p.spread ? `<h4 style="margin-top:10px">Spread</h4><div>${esc(p.spread.nature)}${p.spread.evs ? " · " + esc(p.spread.evs) : ""}</div>` : ""}
          </div>
          <div><h4>Compañeros</h4><ol>${arr(p.teammates).map((t) => `<li>${esc(t)}</li>`).join("")}</ol></div>
        </div>
      </details>`).join("") || `<div class="empty">Ningún Pokémon coincide.</div>`;
  }

  function render() { renderTabs(); renderTeams(); renderUsage(); }

  $("tabs").addEventListener("click", (e) => {
    const b = e.target.closest(".tab");
    if (!b) return;
    current = formats[+b.dataset.i];
    render();
  });
  $("teams").addEventListener("click", async (e) => {
    const b = e.target.closest(".copy");
    if (!b) return;
    const text = arr(current.teams)[+b.dataset.i].export;
    try { await navigator.clipboard.writeText(text); b.textContent = "¡Copiado!"; }
    catch { window.prompt("Copia el equipo:", text); }
    setTimeout(() => (b.textContent = "Copiar"), 1500);
  });
  $("search").addEventListener("input", (e) => { query = e.target.value.trim().toLowerCase(); renderUsage(); });

  render();
})();
