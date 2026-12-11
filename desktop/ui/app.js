"use strict";
// Disegna lo stato preparato da Rust. Tutto il testo passa da textContent: i titoli delle chat non diventano mai HTML.
const { invoke } = window.__TAURI__.core;
const { listen } = window.__TAURI__.event;
const isPanel = window.__TAURI__.window.getCurrentWindow().label === "panel";
const lang = (navigator.language || "en").toLowerCase().startsWith("it") ? "it" : "en";
const locale = lang === "it" ? "it-IT" : "en-US";
const app = document.getElementById("app");
const dark = matchMedia("(prefers-color-scheme: dark)");

let S = {}, state, info;
const ui = { page: "overview", range: 24, open: new Set(), impact: null, configuring: false, picked: null };

const t = (key, ...args) => args.reduce((s, a, i) => s.replaceAll(`{${i}}`, a), S[key] ?? key);

function h(tag, props = {}, ...children) {
  const el = document.createElement(tag);
  for (const [k, v] of Object.entries(props)) {
    if (v === undefined || v === null || v === false) continue;
    if (k === "class") el.className = v;
    else if (k.startsWith("on")) el.addEventListener(k.slice(2), v);
    else if (k === "style") Object.assign(el.style, v);
    else if (k in el && !k.startsWith("aria")) el[k] = v;
    else el.setAttribute(k, v === true ? "" : v);
  }
  el.append(...children.flat(3).filter(c => c !== null && c !== undefined && c !== false));
  return el;
}
const div = (cls, ...c) => h("div", { class: cls }, ...c);
const span = (cls, ...c) => h("span", { class: cls }, ...c);

// Icone e segni degli strumenti: disegni nostri, non i marchi ufficiali.
const PATHS = {
  overview: "M3 11 12 4l9 7M5 10v10h14V10", activity: "M4 20V11M10 20V4M16 20v-7M2 20h20", impact: "M7 7h10v10H7zM10 3v4M14 3v4M10 17v4M14 17v4M3 10h4M3 14h4M17 10h4M17 14h4",
  tips: "M9 18h6M10 21h4M12 3a6 6 0 0 0-4 10c1 1 1 2 1 2h6s0-1 1-2a6 6 0 0 0-4-10z", settings: "M12 9a3 3 0 1 0 0 6 3 3 0 0 0 0-6zM12 2v3M12 19v3M2 12h3M19 12h3M5 5l2 2M17 17l2 2M19 5l-2 2M7 17l-2 2",
  refresh: "M20 12a8 8 0 1 1-3-6.2M20 3v5h-5", chevron: "m6 9 6 6 6-6", clock: "M12 3a9 9 0 1 0 0 18 9 9 0 0 0 0-18zM12 7v5l3 2", warn: "M12 4 2 20h20zM12 10v4M12 17v.5",
  check: "M12 3a9 9 0 1 0 0 18 9 9 0 0 0 0-18zm-4 9 3 3 5-6", bolt: "M13 2 4 14h7l-1 8 9-12h-7z", gauge: "M4 18a9 9 0 1 1 16 0M12 15l4-5", back: "M19 12H5M11 6l-6 6 6 6",
  claude: "M12 4v16M5 8l14 8M19 8 5 16", codex: "M12 3l8 4.5v9L12 21l-8-4.5v-9z", antigravity: "M12 3a9 9 0 1 0 0 18 9 9 0 0 0 0-18zm0 13V8m-4 4 4-4 4 4",
  gemini: "M12 3c1 5 4 8 9 9-5 1-8 4-9 9-1-5-4-8-9-9 5-1 8-4 9-9z", qwen: "M11 4a7 7 0 1 0 0 14 7 7 0 0 0 0-14zm3 11 6 6", opencode: "m8 7-5 5 5 5m8-10 5 5-5 5M14 4l-4 16",
  copilot: "M21 3 3 10l7 3 3 8z", amp: "M13 2 4 14h7l-1 8 9-12h-7z",
};
const COLORS = { claude: "--claude", codex: "--text", antigravity: "--antigravity", gemini: "--gemini", qwen: "--accent", opencode: "--text", copilot: "--positive", amp: "--warning" };

function icon(name, size = 16, color) {
  const s = document.createElementNS("http://www.w3.org/2000/svg", "svg");
  for (const [k, v] of Object.entries({ viewBox: "0 0 24 24", width: size, height: size, fill: "none", stroke: "currentColor", "stroke-width": 2, "stroke-linecap": "round", "stroke-linejoin": "round", "aria-hidden": "true" })) s.setAttribute(k, v);
  if (name === "chevron") s.classList.add("chevron");
  if (color) s.style.color = `var(${color})`;
  s.style.flex = "none";
  const p = document.createElementNS("http://www.w3.org/2000/svg", "path");
  p.setAttribute("d", PATHS[name]);
  s.append(p);
  return s;
}
const badge = (id, size = 20) => icon(id, size, COLORS[id]);
const logo = size => h("img", { src: `data:image/svg+xml,${encodeURIComponent(info.logo)}`, width: size, height: size, alt: "" });
const beta = tool => tool.beta && span("beta", "BETA");
const meter = (share, color, cls = "") => div(`meter ${cls}`, h("i", { style: { width: `${share > 0 ? Math.max(2, Math.min(share, 1) * 100) : 0}%`, background: `var(${color})` } }));
const level = p => p === undefined || p === null ? "--dim" : p >= 90 ? "--danger" : p >= 70 ? "--warning" : "--accent";

const clock = d => new Date(d).toLocaleTimeString(locale, { hour: "2-digit", minute: "2-digit", hourCycle: "h23" });
const percent = share => new Intl.NumberFormat(locale, { style: "percent", maximumFractionDigits: 0 }).format(share);
const compact = n => new Intl.NumberFormat(locale, { notation: "compact", maximumFractionDigits: 1 }).format(n);
const bytes = n => new Intl.NumberFormat(locale, { maximumFractionDigits: n >= 2 ** 30 ? 1 : 0 }).format(n >= 2 ** 30 ? n / 2 ** 30 : n / 2 ** 20) + (n >= 2 ** 30 ? " GB" : " MB");

// Modelli delle date di lang/*.json: "'alle' HH:mm", "EEE d MMM 'alle' HH:mm".
function when(date) {
  const d = new Date(date);
  const pattern = t(d.toDateString() === new Date().toDateString() ? "date.today" : "date.other");
  const part = o => d.toLocaleDateString(locale, o);
  return pattern.replace(/'([^']*)'|EEE|MMM|HH|mm|d/g, (m, quoted) =>
    quoted ?? { EEE: () => part({ weekday: "short" }), MMM: () => part({ month: "short" }), HH: () => String(d.getHours()).padStart(2, "0"), mm: () => String(d.getMinutes()).padStart(2, "0"), d: () => d.getDate() }[m]());
}

function timeLeft(date) {
  const minutes = Math.max(0, Math.round((new Date(date) - Date.now()) / 60000));
  const all = [[Math.floor(minutes / 1440), "day"], [Math.floor(minutes / 60) % 24, "hour"], [minutes % 60, "minute"]];
  const first = all.findIndex(u => u[0] > 0);
  return all.slice(first < 0 ? 2 : first).slice(0, 2).map(([n, unit]) => new Intl.NumberFormat(locale, { style: "unit", unit, unitDisplay: "narrow" }).format(n)).join(" ");
}

const enabled = () => state.tools.filter(x => state.settings.tools.includes(x.id));
const toolOf = id => state.tools.find(x => x.id === id);
const speed = pace => pace === null ? "--dim" : pace <= 1 ? "--accent" : pace <= 2 ? "--warning" : "--danger";
const times = pace => pace === null ? "—" : new Intl.NumberFormat(locale, { minimumFractionDigits: 1, maximumFractionDigits: 1 }).format(pace) + "×";

function tipText(tip) {
  const time = tip.time && t("tip.when", clock(tip.time));
  return div("col tight grow",
    div("", t(tip.key, tip.arg ?? "")),
    time && div("small dim", [tip.folder && t("tip.folder", tip.folder), time].filter(Boolean).join(" · ")),
    tip.last && div("small dim", `«${tip.last}»`));
}

const refreshButton = () => h("button", { class: "icon", "data-k": "refresh", title: t("refresh"), "aria-label": t("refresh"), onclick: () => invoke("refresh") }, icon("refresh"));

function save(change) {
  state.settings = { ...state.settings, ...change };
  invoke("save_settings", { settings: state.settings });
  render();
}

// ---------- budget per modello ----------

const budgetOf = name => state.settings.budgets[name];

function modelRow(m) {
  const b = budgetOf(m.name);
  if (b.unit === "local") return div("col tight", div("row", span("grow cut", m.name), span("bold num", compact(m.output))), div("small dim", t("model.generated")));
  if (!(b.limit > 0)) return div("col tight", div("cut", m.name), div("small dim", t("model.nolimit")));
  const left = Math.max(0, b.limit - m.used);
  return div("col tight", div("cut", m.name), div("bold num", t(`model.left.${b.unit}`, compact(left), compact(b.limit))),
    meter(left / b.limit, level(m.used / b.limit * 100), "thin"), div("small dim", t("model.reset")));
}

function modelBars() {
  return [["local", true], ["cloud", false]].map(([kind, local]) => {
    const mine = state.models.filter(m => budgetOf(m.name) && (budgetOf(m.name).unit === "local") === local);
    return mine.length > 0 && div("panel col", div("bold", t(`model.${kind}`)), mine.map(modelRow));
  }).filter(Boolean);
}

function modelSetting(m) {
  const b = budgetOf(m.name);
  const set = change => {
    const budgets = { ...state.settings.budgets };
    const next = { unit: "", limit: 0, ...b, ...change };
    // cambiando unità il vecchio numero non ha più senso
    if (change.unit !== undefined) next.limit = 0;
    if (next.unit) budgets[m.name] = next; else delete budgets[m.name];
    save({ budgets });
  };
  const number = (key, label) => h("label", { class: "row" }, span("grow", label),
    h("input", { type: "number", min: 0, step: "any", "data-k": `${key}-${m.name}`, value: b[key] || "", onchange: e => set({ [key]: Math.max(0, +e.target.value || 0) }) }));
  return div("panel col",
    div("cut bold", m.name),
    h("select", { "data-k": `unit-${m.name}`, "aria-label": m.name, onchange: e => set({ unit: e.target.value }) },
      ["", "local", "calls", "tokens"].map(u => h("option", { value: u, selected: (b?.unit ?? "") === u }, t(`model.unit.${u || "none"}`)))),
    b && b.unit !== "local" && number("limit", t(`model.limit.${b.unit}`)));
}

// il nome di un limite viene dalla sua durata, che decide il piano; se non è nota vale il posto che occupa
function kind(limit, long) {
  const m = limit?.minutes ?? (long ? 10080 : 300);
  return m === 300 ? ["session"] : m === 10080 ? ["week"] : m >= 40320 ? ["month"] : m < 1440 ? ["hours", Math.round(m / 60)] : ["days", Math.round(m / 1440)];
}
const named = (prefix, limit, long, ...args) => { const [k, ...n] = kind(limit, long); return t(`${prefix}.${k}`, ...n, ...args); };
function runsOut(limit, long, date) {
  const [k] = kind(limit, long);
  return t(k === "session" ? "forecast.ends" : k === "week" || k === "month" ? `forecast.ends.${k}` : "forecast.ends.other", when(date));
}

// quanto si è consumato davvero, anche quando la percentuale è ferma
const used = tool => tool.ready && div("small dim", [tool.limits?.plan && t("tool.plan", tool.limits.plan), t("tool.used", compact(tool.tokens), compact(tool.month))].filter(Boolean).join(" · "));

// ---------- pannello rapido ----------

function card(tool) {
  const head = (...right) => div("row base", span("bold", tool.short), beta(tool), ...right);
  if (!tool.publishesLimits) {
    const plain = div("card", head(span("grow"), span("big num", compact(tool.tokens))), div("small dim", tool.ready ? t("tokens.today", tool.calls) : t("reading")));
    plain.style.setProperty("--tint", "var(--accent)");
    return plain;
  }
  const weekly = !tool.limits?.session;
  const limit = tool.limits?.session ?? tool.limits?.week;
  const forecast = weekly ? tool.week : tool.session;
  let danger = false, sentence = t("nodata", tool.short);
  if (limit) {
    if (forecast.state === "endsAt") { sentence = runsOut(limit, weekly, forecast.date); danger = true; }
    else sentence = t(forecast.state === "safe" ? "forecast.safe" : "forecast.measuring");
  } else if (!tool.ready) sentence = t("reading");
  const tint = danger ? "--danger" : level(limit?.percent);
  const open = ui.open.has(tool.id) && tool.limits;
  const el = h("button", { class: `card ${open ? "open" : ""}`, "data-k": tool.id, "aria-expanded": String(!!open), title: t("a11y.card"), onclick: () => { ui.open[ui.open.has(tool.id) ? "delete" : "add"](tool.id); render(); } },
    head(limit && span("small dim", named("short", limit, weekly)), span("grow"), span("big num", limit ? `${limit.percent}%` : "—"), icon("chevron", 14)),
    meter((limit?.percent ?? 0) / 100, tint),
    div(`row ${danger ? "danger" : ""}`, icon(danger ? "warn" : "clock"), span("grow", sentence)),
    used(tool),
    open && [h("hr"), tool.limits.session && limitRow(named("limit", tool.limits.session, false), tool.limits.session, tool.session), tool.limits.week && limitRow(named("limit", tool.limits.week, true), tool.limits.week, tool.week)]);
  el.style.setProperty("--tint", `var(${tint})`);
  return el;
}

function limitRow(name, limit, forecast) {
  let note = !limit.resetDate && limit.reset === "—" ? t("limit.expired") : t("limit.reset", limit.resetDate ? when(limit.resetDate) : limit.reset);
  const danger = forecast.state === "endsAt";
  if (danger) note += t("limit.ends", when(forecast.date));
  return div("col tight", div("row", span("grow", name), span("bold num", `${limit.percent}%`)), meter(limit.percent / 100, danger ? "--danger" : "--accent", "thin"), div(`small ${danger ? "danger" : "dim"}`, note));
}

function fold(key, title, count, content) {
  const open = localStorage.getItem(key) === "1";
  return div("fold col", h("button", { class: open ? "open" : "", "data-k": key, "aria-expanded": String(open), onclick: () => { localStorage.setItem(key, open ? "0" : "1"); render(); } }, icon("chevron", 14), span("grow", title), span("small dim num", count)), open && content());
}

function quickRequests() {
  const top = state.requests.slice(0, 5);
  if (!top.length) return div("dim", t("empty.requests"));
  return top.map(r => {
    const text = r.text || t("attachment");
    return h("div", { class: "col tight", title: r.long || text }, div("row", span("grow cut", text), enabled().length > 1 && span("small dim", toolOf(r.tool)?.short), span("dim num", percent(r.share))), meter(r.share, "--accent", "thin"));
  });
}

function quickPanel() {
  if (!state.settings.tools.length) {
    return [div("col center", logo(56), div("", t("welcome.text")), h("button", { class: "primary", onclick: () => invoke("open_main", { page: "overview" }) }, t("welcome.start")))];
  }
  const pace = state.pace === null ? t("pace.none") : t(state.pace <= 1 ? "pace.calm" : state.pace <= 2 ? "pace.steady" : "pace.fast", times(state.pace));
  const tips = state.tips.length ? state.tips : [{ key: "tip.ok" }];
  return [
    div(`cards ${enabled().length > 5 ? "scroll" : ""}`, enabled().map(card)),
    ...modelBars(),
    div("row small dim", icon("gauge", 14), span("grow", pace)),
    h("hr"),
    fold("showRequests", t("section.requests"), Math.min(5, state.requests.length), quickRequests),
    fold("showTips", t("section.tips"), state.tips.filter(x => x.key !== "tip.ok").length, () => tips.map(x => div("row", icon(x.key === "tip.ok" ? "check" : "bolt"), tipText(x)))),
    h("hr"),
    div("row", h("button", { class: "plain", "data-k": "open", onclick: () => invoke("open_main", { page: "overview" }) }, t("open.app")), span("grow"), h("button", { class: "plain", "data-k": "quit", onclick: () => invoke("quit") }, t("quit"))),
    div("row", span("grow small dim", state.updated ? t("updated", clock(state.updated)) : t("reading")), refreshButton(),
      h("button", { class: "icon", "data-k": "gear", title: t("menu.settings"), "aria-label": t("menu.settings"), onclick: () => invoke("open_main", { page: "settings" }) }, icon("settings"))),
  ];
}

// ---------- finestra ----------

function toolCard(tool) {
  const session = tool.limits?.session;
  const limit = session ?? tool.limits?.week;
  const publishes = tool.publishesLimits;
  const alive = publishes ? !!limit : tool.calls > 0;
  const big = publishes ? (limit ? `${limit.percent}%` : "—") : compact(tool.tokens);
  const unit = publishes ? named("card.of", limit, !session && !!limit) : t("card.tokens");
  let note = t("reading"), danger = false;
  if (tool.ready) {
    if (!publishes) note = t("tokens.today", tool.calls);
    else if (!limit) note = t("nodata", tool.short);
    else note = limit.resetDate ? t("reset.in", timeLeft(limit.resetDate)) : limit.reset === "—" ? t("limit.expired") : t("limit.reset", limit.reset);
  }
  const forecast = session ? tool.session : tool.week;
  if (publishes && forecast.state === "endsAt") { note = runsOut(limit, !session, forecast.date); danger = true; }
  return div("panel col",
    div("row", badge(tool.id, 24), span("bold", tool.name), beta(tool), span("grow"), h("span", { class: `dot ${alive ? "live" : ""}`, title: t(alive ? "card.live" : "card.idle") })),
    div("row base", span("huge num", big), span("dim", unit)),
    publishes && meter((limit?.percent ?? 0) / 100, danger ? "--danger" : level(limit?.percent)),
    h("div", { class: `row ${danger ? "danger" : ""}`, title: note }, icon(danger ? "warn" : "clock"), span("grow cut", note)),
    session && tool.limits.week && div("small dim", named("card", tool.limits.week, true, `${tool.limits.week.percent}`)),
    publishes && used(tool),
    tool.context != null && div("small dim", t("tool.context", tool.context)));
}

function overview() {
  const top = state.requests[0];
  const tip = state.tips[0] ?? { key: "tip.ok" };
  const change = state.pace === null ? "—" : new Intl.NumberFormat(locale, { style: "percent", maximumFractionDigits: 0, signDisplay: "exceptZero" }).format(state.pace - 1);
  const column = (title, name, ...content) => div("col tight", div("row bold", icon(name), title), ...content);
  const hours = state.hours.slice(-ui.range);
  const max = Math.max(1, ...hours);
  const now = state.updated ? new Date(state.updated).getTime() : Date.now();
  const at = i => clock(new Date(now + (i - hours.length + 1) * 3600000).setMinutes(0));
  const step = ui.range === 24 ? 4 : 1;
  return [
    div("grid", enabled().map(toolCard)),
    ...modelBars(),
    div("panel stats",
      column(t("stat.pace"), "gauge", h("div", { class: "mid num", style: { color: `var(${speed(state.pace)})` } }, change), div("dim", t(state.pace === null ? "pace.none" : "stat.pace.text"))),
      h("div", { title: top?.long ?? "" }, column(t("stat.cost"), "activity", top ? [div("row base", span("mid num", percent(top.share)), span("", t("stat.cost.unit"))), div("dim", t("stat.cost.time", clock(top.time)))] : div("dim", t("empty.requests")))),
      h("button", { "data-k": "tip", onclick: () => go("tips") }, column(t("stat.tip"), "tips", div("", t(tip.key, tip.arg ?? ""))))),
    div("panel col", div("bold", t("chart.title")),
      h("div", { class: "chart", role: "img", "aria-label": t("chart.title") }, hours.map((w, i) => h("i", { title: `${at(i)} · ${compact(Math.round(w))}`, style: { height: `${(w / max) * 100}%`, opacity: w > 0 ? 1 : 0.25 } }))),
      div("axis small dim num", hours.map((_, i) => span("", (hours.length - 1 - i) % step === 0 ? at(i) : "")))),
  ];
}

function activity() {
  if (!state.requests.length) return div("dim center col", t("empty.requests"));
  return state.requests.map(r => h("div", { class: "panel col tight", title: r.long || t("attachment") },
    div("row", r.tool && badge(r.tool, 18),
      div("col grow", div("cut", r.text || t("attachment")), r.chat && div("small dim cut", [r.chat.title, r.chat.folder && t("tip.folder", r.chat.folder)].filter(Boolean).join(" · "))),
      span("dim num", clock(r.time)), span("bold num", percent(r.share))),
    meter(r.share, "--accent", "thin")));
}

function impact() {
  const data = ui.impact;
  if (!data) return div("dim", t("reading"));
  if (!data.loads.length) return div("dim center col", t("impact.none"));
  const cpu = Math.min(100, data.loads.reduce((s, l) => s + l.cpu, 0));
  const memory = data.loads.reduce((s, l) => s + l.memory, 0);
  const share = memory / data.totalMemory;
  const [key, color] = cpu >= 50 || share >= 0.25 ? ["impact.heavy", "--danger"] : cpu >= 20 || share >= 0.12 ? ["impact.medium", "--warning"] : ["impact.light", "--positive"];
  const gauge = (title, value, part, note) => div("col tight grow", div("dim", title), div("huge num", value), meter(part, "--accent"), div("small dim", note));
  return [
    div("panel col", h("div", { class: "row bold", style: { color: `var(${color})` } }, icon("gauge"), t(key)),
      h("div", { class: "grid" }, gauge(t("impact.cpu"), percent(cpu / 100), cpu / 100, t("impact.cpu.text")), gauge(t("impact.memory"), bytes(memory), share, t("impact.memory.text", percent(share), bytes(data.totalMemory))))),
    data.loads.map(l => div("panel row", badge(l.tool, 24), div("col tight grow", div("bold cut", l.folder || toolOf(l.tool).name), div("small dim", t("impact.processes", toolOf(l.tool).short, l.processes))), span("num", percent(l.cpu / 100)), span("bold num", bytes(l.memory)))),
    div("small dim", t("impact.note")),
  ];
}

const advice = () => (state.tips.length ? state.tips : [{ key: "tip.ok" }]).map(x => div("panel row", icon(x.key === "tip.ok" ? "check" : "tips", 18, "--highlight"), tipText(x)));

function toggle(key, checked, onchange, disabled) {
  return h("input", { type: "checkbox", class: "switch", role: "switch", "data-k": key, checked, disabled, onchange });
}

function updateButton() {
  const u = ui.update;
  if (u?.state === "new") return h("button", { class: "primary", "data-k": "update", onclick: () => invoke("open_releases") }, t("update.download", u.version));
  return [
    h("button", { class: "plain", "data-k": "update", disabled: u?.state === "checking", onclick: async () => { ui.update = { state: "checking" }; render(); ui.update = await invoke("update_status").catch(() => ({ state: "error" })); render(); } }, t("update.check")),
    u && div("small dim", { role: "status" }, t(`update.${u.state}`)),
  ];
}

function settings() {
  const s = state.settings;
  const heading = name => h("h2", {}, t(`set.${name}`));
  return [
    heading("general"),
    h("label", { class: "panel setting" }, div("col tight grow", div("bold", t("menu.login")), div("small dim", t("set.login.text"))),
      toggle("login", info.autostart, async e => { info.autostart = await invoke("set_autostart", { on: e.target.checked }); render(); })),
    div("panel col", div("bold", t("menu.appearance")), div("themes", ["light", "dark", "system"].map(a =>
      h("button", { "data-k": a, "aria-pressed": String(s.appearance === a), onclick: () => save({ appearance: a }) }, div(`swatch ${a}`), t(`appearance.${a}`))))),
    heading("bar"),
    h("div", { class: "panel col" }, div("bold", t("bar.nolimit")),
      [["bar_tokens", "bar.tokens"], ["bar_context", "bar.context"]].map(([k, label]) => h("label", { class: "setting" }, h("input", { type: "checkbox", "data-k": k, checked: s[k] !== false, onchange: e => save({ [k]: e.target.checked }) }), t(label)))),
    h("div", { class: "panel col", role: "radiogroup", "aria-label": t("menu.bar") }, div("bold", t("menu.bar")),
      ["both", "session", "week", "pace", "iconOnly"].map(b => h("label", { class: "setting" }, h("input", { type: "radio", name: "bar", "data-k": b, checked: s.bar === b, onchange: () => save({ bar: b }) }), t(b === "iconOnly" ? "bar.icon" : `bar.${b}`)))),
    heading("tools"),
    state.tools.map(tool => {
      const on = s.tools.includes(tool.id);
      return h("label", { class: "panel setting" }, badge(tool.id), div("row grow", tool.name, beta(tool)),
        span(`small ${tool.installed ? "positive" : "dim"}`, t(tool.installed ? "tools.found.short" : "tools.missing.short")),
        toggle(tool.id, on, e => save({ tools: e.target.checked ? [...s.tools, tool.id] : s.tools.filter(x => x !== tool.id) }), on && s.tools.length === 1)); // almeno uno resta acceso
    }),
    div("small dim", t("tools.note")),
    h("h2", {}, t("model.title")),
    state.models.length ? state.models.map(modelSetting) : div("dim", t("model.empty")),
    div("small dim", t("model.note")),
    heading("advanced"),
    div("panel col", div("bold", t("set.folders")), enabled().map(tool => div("col tight", div("", tool.name), h("code", { class: "dim" }, tool.folder), tool.id === "antigravity" && info.os === "windows" && div("small dim", t("antigravity.windows"))))),
    heading("info"),
    div("panel col center", logo(72), div("mid", "VAIKIAN"), div("dim", info.version), updateButton(), div("", t("welcome.free")),
      h("button", { class: "link", "data-k": "repo", onclick: () => invoke("open_repo") }, "github.com/julesna888/vaikian"),
      h("button", { class: "plain", "data-k": "quit", onclick: () => invoke("quit") }, t("quit"))),
  ];
}

function welcome() {
  if (!ui.configuring) {
    return div("welcome center", logo(96), h("h1", {}, "VAIKIAN"), div("", t("welcome.text")),
      h("button", { class: "primary", "data-k": "start", onclick: () => { ui.configuring = true; render(); } }, t("welcome.start")), div("small dim", t("welcome.free")));
  }
  ui.picked ??= new Set(state.tools.filter(x => x.installed).map(x => x.id));
  return div("welcome",
    div("row", h("button", { class: "icon", "data-k": "back", "aria-label": t("back"), onclick: () => { ui.configuring = false; render(); } }, icon("back")), h("h1", {}, t("setup.title"))),
    div("dim", t("setup.text")),
    div("list", state.tools.map(tool => h("label", { class: "setting" },
      h("input", { type: "checkbox", "data-k": tool.id, checked: ui.picked.has(tool.id), onchange: e => { ui.picked[e.target.checked ? "add" : "delete"](tool.id); render(); } }),
      badge(tool.id, 22), div("row grow", tool.name, beta(tool)), tool.installed && span("small positive", t("tools.found.short"))))),
    div("small dim", t("tools.note")),
    h("button", { class: "primary", "data-k": "continue", disabled: !ui.picked.size, onclick: () => { ui.page = "overview"; save({ tools: [...ui.picked] }); } }, t("tools.continue")));
}

const PAGES = { overview, activity, impact, tips: advice, settings };

function go(page) {
  ui.page = page;
  render();
  document.getElementById("content")?.scrollTo(0, 0);
  watchImpact();
}

// Il peso sul computer si misura solo mentre la pagina è aperta e visibile.
let watching = false;
async function watchImpact() {
  if (watching) return;
  watching = true;
  while (ui.page === "impact" && !isPanel) {
    if (!document.hidden) { ui.impact = await invoke("impact"); render(); }
    await new Promise(r => setTimeout(r, 3000));
  }
  watching = false;
}

function shell() {
  const scroll = document.getElementById("content")?.scrollTop ?? 0;
  const content = h("div", { id: "content" }, PAGES[ui.page]());
  app.replaceChildren(
    h("nav", {}, div("brand", logo(34), "VAIKIAN"), Object.keys(PAGES).map(p => h("button", { "data-k": `nav-${p}`, "aria-current": ui.page === p && "page", onclick: () => go(p) }, icon(p), t(`page.${p}`)))),
    h("main", {}, h("header", {}, div("grow", h("h1", {}, t(`page.${ui.page}`)), div("dim", t(`page.${ui.page}.text`))),
      ui.page === "overview" && h("select", { "data-k": "range", "aria-label": t("range.label"), onchange: e => { ui.range = +e.target.value; render(); } }, [24, 5].map(n => h("option", { value: n, selected: ui.range === n }, t(`range.${n}`)))),
      refreshButton()), content));
  content.scrollTop = scroll;
}

function render() {
  const choice = state.settings.appearance;
  document.documentElement.dataset.theme = choice === "system" ? (dark.matches ? "dark" : "light") : choice;
  const focused = document.activeElement?.dataset?.k;
  if (isPanel) {
    app.className = "quick";
    app.replaceChildren(...quickPanel().flat());
  } else if (!state.settings.tools.length) {
    app.className = "window";
    app.replaceChildren(welcome());
  } else {
    app.className = "window";
    shell();
  }
  if (focused) app.querySelector(`[data-k="${focused}"]`)?.focus();
}

async function start() {
  info = await invoke("init", { lang });
  S = info.strings;
  state = info.state;
  ui.page = info.page ?? "overview";
  document.documentElement.lang = lang;
  document.body.classList.toggle("panel-window", isPanel);
  document.documentElement.classList.toggle("glass", isPanel && info.os === "macos");
  await listen("state", e => { state = e.payload; if (document.activeElement?.type !== "number") render(); }); // non cancellare ciò che si sta scrivendo
  await listen("page", e => { if (!isPanel) go(e.payload); });
  dark.addEventListener("change", render);
  addEventListener("keydown", e => {
    if (e.key === "Escape" && isPanel) invoke("hide_panel");
    if ((e.ctrlKey || e.metaKey) && e.key === "r") { e.preventDefault(); invoke("refresh"); }
  });
  addEventListener("contextmenu", e => e.preventDefault());
  // il pannello è alto quanto il suo contenuto
  if (isPanel) new ResizeObserver(() => invoke("fit_panel", { height: Math.ceil(app.getBoundingClientRect().height) })).observe(app);
  render();
  watchImpact();
}
start();
