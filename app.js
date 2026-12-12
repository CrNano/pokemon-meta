(function () {
  const LIVE = window.LIVE, SMOGON = window.SMOGON;
  const $ = (id) => document.getElementById(id);
  const esc = (s) => String(s ?? "").replace(/[&<>"]/g, (c) => ({ "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;" }[c]));
  const arr = (x) => (x == null ? [] : Array.isArray(x) ? x : [x]);
  const PAGE = 24;
  const ARCH = { tailwind: "Tailwind", "trick-room": "Trick Room", sun: "Sol", rain: "Lluvia", sand: "Arena", snow: "Nieve" };

  // ---- Construir lista de formatos (pestañas) ----
  const tabs = [];
  if (LIVE) {
    tabs.push({
      name: `VGC Reg ${LIVE.regulation}`, game: "en vivo", live: true,
      usage: arr(LIVE.usage), teams: arr(LIVE.teams), cores: arr(LIVE.cores),
    });
  }
  if (SMOGON) {
    arr(SMOGON.formats).forEach((f) => tabs.push({ name: f.name, game: f.game, usage: arr(f.usage), teams: arr(f.teams), cores: [] }));
  }
  if (!tabs.length) { $("sub").textContent = "Todavía no hay datos. Ejecuta scripts/update.ps1."; return; }

  const parts = [];
  if (LIVE) parts.push(`Datos en vivo actualizados ${LIVE.generated}`);
  if (SMOGON) {
    const [y, m] = SMOGON.month.split("-");
    parts.push(`Smogon: ${new Date(+y, +m - 1, 1).toLocaleDateString("es", { month: "long", year: "numeric" })}`);
  }
  $("sub").textContent = parts.join(" · ");
  $("foot").innerHTML = `Fuentes: <a href="https://www.pikalytics.com/">Pikalytics</a> (uso, builds y top teams),
    <a href="https://play.limitlesstcg.com/">Limitless</a> (equipos de torneo) y
    <a href="https://www.smogon.com/stats/">estadísticas de Smogon</a> (formatos de Showdown, mensual).
    Los equipos "Smogon" se generan a partir de qué Pokémon aparecen juntos; los demás son equipos reales de jugadores.`;

  let tab = tabs[0];
  const st = { q: "", source: "all", sort: "featured", arch: null, shown: PAGE, usageQ: "" };

  // ---- Pestañas ----
  function renderTabs() {
    $("tabs").innerHTML = tabs.map((t, i) =>
      `<button class="tab${t.live ? " live" : ""}" role="tab" data-i="${i}" aria-selected="${t === tab}">${esc(t.name)}<small>${esc(t.game)}</small></button>`).join("");
  }

  // ---- Equipos ----
  function recordScore(r) {
    if (!r) return -1;
    const [w, l] = r.split("-").map(Number);
    return w / Math.max(1, w + l) + w / 1000;
  }
  function filteredTeams() {
    const terms = st.q.toLowerCase().split(/[,\s]+/).filter(Boolean);
    let list = tab.teams.filter((t) => {
      if (st.source !== "all" && t.source !== st.source) return false;
      if (st.arch && !arr(t.archetypes).includes(st.arch)) return false;
      const names = arr(t.members).map((m) => m.name.toLowerCase()).join("|");
      return terms.every((q) => names.includes(q));
    });
    const by = {
      featured: (a, b) => (a.pikaRank ?? 999) - (b.pikaRank ?? 999) || (a.placing ?? 99) - (b.placing ?? 99) || (b.players ?? 0) - (a.players ?? 0),
      recent: (a, b) => (b.date ?? "").localeCompare(a.date ?? "") || (a.placing ?? 99) - (b.placing ?? 99),
      big: (a, b) => (b.players ?? 0) - (a.players ?? 0) || (a.placing ?? 99) - (b.placing ?? 99),
      record: (a, b) => recordScore(b.record) - recordScore(a.record),
    };
    return list.slice().sort(by[st.sort]);
  }
  function placingText(p) { return p === 1 ? "1.º" : p ? `${p}.º` : ""; }

  function teamCard(t, i) {
    const full = arr(t.members).some((m) => m.moves && m.moves.length);
    const meta = [
      t.record && `<b>${esc(t.record)}</b>`,
      t.placing && `${placingText(t.placing)} de ${t.players ?? "?"}`,
      t.date && esc(t.date),
    ].filter(Boolean).join(" · ");
    return `
    <article class="team">
      <div class="team-head">
        <div>
          <h3>${esc(t.author)}</h3>
          <div class="event">${esc(t.event)}</div>
          <div class="event">${meta}</div>
        </div>
        <div class="team-actions">
          <span class="badge src-${esc(t.source).toLowerCase()}">${esc(t.source)}${t.pikaRank ? ` · Top ${t.pikaRank}` : ""}</span>
          ${full ? `<button class="copy" data-i="${i}">Copiar</button>` : ""}
          ${t.url ? `<a class="link" href="${esc(t.url)}" target="_blank" rel="noopener">Ver</a>` : ""}
        </div>
      </div>
      ${arr(t.archetypes).length ? `<div class="tags">${arr(t.archetypes).map((a) => `<span>${esc(ARCH[a] || a)}</span>`).join("")}</div>` : ""}
      <div class="members">
        ${arr(t.members).map((p) => `
          <div class="member">
            <b>${esc(p.name)}</b>
            ${p.item || p.ability ? `<div class="meta">${esc(p.item)}${p.item && p.ability ? " · " : ""}${esc(p.ability)}</div>` : ""}
            ${p.tera ? `<div class="meta">Tera ${esc(p.tera)}</div>` : ""}
            ${p.nature ? `<div class="meta">${esc(p.nature)}${p.evs ? " · " + esc(p.evs) : ""}</div>` : ""}
            ${arr(p.moves).length ? `<ul>${arr(p.moves).map((mv) => `<li>${esc(mv)}</li>`).join("")}</ul>` : ""}
          </div>`).join("")}
      </div>
    </article>`;
  }

  let currentList = [];
  function renderTeams() {
    const sources = [...new Set(tab.teams.map((t) => t.source))];
    $("team-source").innerHTML = `<option value="all">Todas las fuentes</option>` +
      sources.map((s) => `<option value="${esc(s)}"${st.source === s ? " selected" : ""}>${esc(s)}</option>`).join("");
    $("team-source").hidden = sources.length < 2;
    $("team-sort").hidden = !tab.live;

    const archs = [...new Set(tab.teams.flatMap((t) => arr(t.archetypes)))];
    $("archetypes").innerHTML = archs.length ? [`<button class="chip" data-a="" aria-pressed="${!st.arch}">Todos</button>`]
      .concat(archs.map((a) => `<button class="chip" data-a="${esc(a)}" aria-pressed="${st.arch === a}">${esc(ARCH[a] || a)}</button>`)).join("") : "";

    $("teams-title").textContent = tab.live ? "Equipos de torneo" : "Equipos del meta";
    $("teams-hint").textContent = tab.live
      ? "Equipos reales de torneos recientes. \"Copiar\" da el texto para importar en Showdown."
      : "Armados con los Pokémon que más se usan juntos. \"Copiar\" da el texto para Showdown.";

    currentList = filteredTeams();
    $("team-count").textContent = `${currentList.length} equipo${currentList.length === 1 ? "" : "s"}`;
    $("teams").innerHTML = currentList.slice(0, st.shown).map(teamCard).join("") ||
      `<div class="empty">Ningún equipo coincide con el filtro.</div>`;
    $("more").hidden = currentList.length <= st.shown;
    $("more").textContent = `Ver más equipos (${currentList.length - st.shown} restantes)`;
  }

  // ---- Núcleos ----
  function renderCores() {
    $("cores-section").hidden = !tab.cores.length;
    if (!tab.cores.length) return;
    const groups = [2, 3, 4].map((n) => tab.cores.filter((c) => c.size === n)).filter((g) => g.length);
    $("cores").innerHTML = groups.map((g) => `
      <div class="core-col">
        <h4>${g[0].size} Pokémon</h4>
        <ol>${g.map((c) => `<li><button class="core" data-mons="${esc(arr(c.mons).join(","))}">${esc(arr(c.mons).join(" + "))}</button><span>${c.pct}%</span></li>`).join("")}</ol>
      </div>`).join("");
  }

  // ---- Uso ----
  function list(items) {
    return `<ol>${arr(items).map((x) => `<li>${esc(x.name)} <span>${x.pct}%</span></li>`).join("")}</ol>`;
  }
  function renderUsage() {
    const rows = tab.usage.filter((p) => p.name.toLowerCase().includes(st.usageQ));
    const max = Math.max(...tab.usage.map((p) => p.usage), 1);
    $("usage").innerHTML = rows.map((p) => {
      const hasDetail = arr(p.moves).length || arr(p.builds).length;
      return `
      <details class="mon"${hasDetail ? "" : " data-empty"}>
        <summary>
          <span class="rank">${p.rank}</span>
          <b>${esc(p.name)}</b>
          <span class="bar"><span style="width:${(100 * p.usage / max).toFixed(1)}%"></span></span>
          <span class="pct">${p.usage.toFixed(1)}%</span>
          <span class="wr">${p.winrate != null ? `${p.winrate}% vic.` : ""}</span>
        </summary>
        ${hasDetail ? `<div class="detail">
          ${arr(p.moves).length ? `<div><h4>Movimientos</h4>${list(p.moves)}</div>` : ""}
          ${arr(p.items).length ? `<div><h4>Objetos</h4>${list(p.items)}</div>` : ""}
          <div>
            ${arr(p.abilities).length ? `<h4>Habilidad</h4>${list(p.abilities)}` : ""}
            ${p.tera ? `<h4 class="gap">Tera</h4><ol><li>${esc(p.tera.name)} <span>${p.tera.pct}%</span></li></ol>` : ""}
            ${p.spread ? `<h4 class="gap">Spread</h4><div>${esc(p.spread.nature)}${p.spread.evs ? " · " + esc(p.spread.evs) : ""}</div>` : ""}
            ${p.ladder ? `<h4 class="gap">En ranked</h4><div>${esc(p.ladder)}</div>` : ""}
          </div>
          ${arr(p.teammates).length ? `<div><h4>Compañeros</h4><ol>${arr(p.teammates).map((t) => `<li>${esc(t)}</li>`).join("")}</ol></div>` : ""}
          ${arr(p.builds).length ? `<div class="builds"><h4>Builds de torneo</h4>${arr(p.builds).map((b) => `
            <div class="build">
              <div class="build-head"><b>${b.share}% de equipos</b>${b.winrate != null ? ` · ${b.winrate}% de victorias` : ""}</div>
              ${b.best ? `<div class="meta">Mejor resultado: ${esc(b.best)}</div>` : ""}
              <pre>${esc(b.paste)}</pre>
            </div>`).join("")}</div>` : ""}
        </div>` : ""}
      </details>`;
    }).join("") || `<div class="empty">Ningún Pokémon coincide.</div>`;
  }

  function render() { renderTabs(); renderTeams(); renderCores(); renderUsage(); }

  // ---- Eventos ----
  $("tabs").addEventListener("click", (e) => {
    const b = e.target.closest(".tab"); if (!b) return;
    tab = tabs[+b.dataset.i];
    Object.assign(st, { q: "", source: "all", arch: null, shown: PAGE, usageQ: "" });
    $("team-search").value = ""; $("search").value = "";
    render();
  });
  $("team-search").addEventListener("input", (e) => { st.q = e.target.value; st.shown = PAGE; renderTeams(); });
  $("team-source").addEventListener("change", (e) => { st.source = e.target.value; st.shown = PAGE; renderTeams(); });
  $("team-sort").addEventListener("change", (e) => { st.sort = e.target.value; st.shown = PAGE; renderTeams(); });
  $("archetypes").addEventListener("click", (e) => {
    const b = e.target.closest(".chip"); if (!b) return;
    st.arch = b.dataset.a || null; st.shown = PAGE; renderTeams();
  });
  $("more").addEventListener("click", () => { st.shown += PAGE; renderTeams(); });
  $("cores").addEventListener("click", (e) => {
    const b = e.target.closest(".core"); if (!b) return;
    st.q = b.dataset.mons.replace(/,/g, ", "); $("team-search").value = st.q; st.shown = PAGE;
    renderTeams(); $("team-search").scrollIntoView({ behavior: "smooth", block: "center" });
  });
  $("teams").addEventListener("click", async (e) => {
    const b = e.target.closest(".copy"); if (!b) return;
    const text = currentList[+b.dataset.i].export;
    try { await navigator.clipboard.writeText(text); b.textContent = "¡Copiado!"; }
    catch { window.prompt("Copia el equipo:", text); }
    setTimeout(() => (b.textContent = "Copiar"), 1500);
  });
  $("search").addEventListener("input", (e) => { st.usageQ = e.target.value.trim().toLowerCase(); renderUsage(); });

  render();
})();
