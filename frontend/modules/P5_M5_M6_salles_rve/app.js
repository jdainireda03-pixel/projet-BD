import { P5ApiClient, getApiBase, setApiBase } from "./api.js";

const api = new P5ApiClient();
const ROOMS_LIMIT = 12;
const RES_LIMIT = 15;
const NOTIF_POLL_MS = 30000;

const TAB_META = {
  rooms: ["Catalogue des salles", "Gestion CRUD des salles, bâtiments, indisponibilités et occupation mensuelle (PostgreSQL)"],
  planning: ["Planning d'occupation", "Vue hebdomadaire dynamique issue de la vue SQL v_planning_salle"],
  reservations: ["Réservations & demandes", "Suggestion via fn_salles_libres(), contrôles RG4/RG5 et acceptation SERIALIZABLE"],
  validation: ["File de validation RVE", "Workflow atomique SOUMISE → EN_EXAMEN → VALIDEE / REFUSEE / MODIFICATION (M6)"],
};

function currentMonthValue() {
  const now = new Date();
  return `${now.getUTCFullYear()}-${String(now.getUTCMonth() + 1).padStart(2, "0")}`;
}

function getMondayUtc(date = new Date()) {
  const d = new Date(Date.UTC(date.getUTCFullYear(), date.getUTCMonth(), date.getUTCDate()));
  const day = d.getUTCDay();
  const diff = day === 0 ? -6 : 1 - day;
  d.setUTCDate(d.getUTCDate() + diff);
  return d;
}

function toDatetimeLocalValue(date) {
  const pad = (n) => String(n).padStart(2, "0");
  return `${date.getUTCFullYear()}-${pad(date.getUTCMonth() + 1)}-${pad(date.getUTCDate())}T${pad(date.getUTCHours())}:${pad(date.getUTCMinutes())}`;
}

const state = {
  online: false,
  activeTab: "rooms",
  mois: currentMonthValue(),
  actors: [],
  buildings: [],
  roomsPage: 1,
  roomsTotal: 0,
  rooms: [],
  allRoomsForSelect: [],
  resPage: 1,
  resTotal: 0,
  reservations: [],
  activities: [],
  queue: [],
  history: [],
  notifications: [],
  unreadCount: 0,
  selectedActivityId: null,
  weekStart: getMondayUtc(),
  pendingAction: null,
  searchTimer: null,
  notifTimer: null,
};

const $ = (sel) => document.querySelector(sel);
const $$ = (sel) => Array.from(document.querySelectorAll(sel));

function esc(value) {
  return String(value ?? "")
    .replace(/&/g, "&amp;")
    .replace(/</g, "&lt;")
    .replace(/>/g, "&gt;")
    .replace(/"/g, "&quot;");
}

function fmtDateTime(iso) {
  if (!iso) return "—";
  const d = new Date(iso);
  if (Number.isNaN(d.getTime())) return String(iso);
  return d.toLocaleString("fr-FR", {
    day: "2-digit",
    month: "short",
    hour: "2-digit",
    minute: "2-digit",
  });
}

function fmtDay(d) {
  return d.toLocaleDateString("fr-FR", {
    weekday: "short",
    day: "2-digit",
    month: "short",
    timeZone: "UTC",
  });
}

function badgeClass(status) {
  switch (status) {
    case "DISPONIBLE":
    case "ACCEPTEE":
    case "VALIDEE":
      return "badge-emerald";
    case "EN_ATTENTE":
    case "SOUMISE":
    case "MODIFICATION":
      return "badge-amber";
    case "MAINTENANCE":
    case "REFUSEE":
    case "INDISPONIBLE":
      return "badge-rose";
    case "EN_EXAMEN":
      return "badge-indigo";
    default:
      return "badge-slate";
  }
}

function showToast(msg, type = "info") {
  const el = document.createElement("div");
  el.className = `toast ${type}`;
  el.textContent = msg;
  $("#toastContainer").appendChild(el);
  setTimeout(() => el.remove(), 4800);
}

function handleError(err) {
  const code = err?.sqlstate ? ` [SQLSTATE ${err.sqlstate}]` : err?.status ? ` [HTTP ${err.status}]` : "";
  showToast(`${err?.message || "Erreur inattendue."}${code}`, "error");
}

function openModal(id) { $(`#${id}`).classList.remove("hidden"); }
function closeModal(id) { $(`#${id}`).classList.add("hidden"); }

function setConnectionUi(online, detail = "") {
  state.online = online;
  $("#connDot").classList.toggle("online", online);
  $("#connDot").classList.toggle("offline", !online);
  $("#connLabel").textContent = online ? "PostgreSQL connecté" : "Déconnecté";
  $("#connMeta").textContent = online ? getApiBase() : (detail || "API/BD indisponible");
  $("#connectionBanner").classList.toggle("hidden", online);
  if (!online) {
    $("#connectionBannerDetail").textContent = detail || `Vérifiez que FastAPI tourne sur ${getApiBase()} et que PostgreSQL 15 est démarré.`;
  }
}

function switchTab(tab) {
  state.activeTab = tab;
  $$(".nav-item").forEach((b) => b.classList.toggle("active", b.dataset.tab === tab));
  $$(".tab-panel").forEach((p) => p.classList.toggle("active", p.id === `tab-${tab}`));
  const [title, sub] = TAB_META[tab] || ["", ""];
  $("#pageTitle").textContent = title;
  $("#pageSubtitle").textContent = sub;
  if (tab === "planning" && state.online) loadPlanning();
}

function clearUiWhenOffline() {
  state.rooms = [];
  state.reservations = [];
  state.queue = [];
  state.history = [];
  state.notifications = [];
  state.unreadCount = 0;

  $("#kpiRoomsAvail").textContent = "—";
  $("#kpiRoomsMeta").textContent = "hors ligne";
  $("#kpiResPending").textContent = "—";
  $("#kpiConflictMeta").textContent = "hors ligne";
  $("#kpiValQueue").textContent = "—";
  $("#kpiOccupancy").textContent = "—";

  const offlineHtml = `<div class="card empty-state" style="grid-column:1/-1">En attente de connexion à FastAPI + PostgreSQL 15 (<code>${esc(getApiBase())}</code>).</div>`;
  $("#roomGrid").innerHTML = offlineHtml;
  $("#roomsPagination").innerHTML = "";
  $("#planningTable").innerHTML = `<tbody><tr><td class="empty-state">Aucune donnée : API/BD hors ligne.</td></tr></tbody>`;
  $("#reservationsTbody").innerHTML = `<tr><td colspan="5" class="empty-state">Aucune donnée : API/BD hors ligne.</td></tr>`;
  $("#reservationsPagination").innerHTML = "";
  $("#validationQueueList").innerHTML = `<div class="empty-state">Aucune donnée : API/BD hors ligne.</div>`;
  $("#validationDetailCard").innerHTML = `<div class="empty-state">Connectez PostgreSQL 15 pour consulter la file de validation RVE.</div>`;
  $("#validationHistoryTbody").innerHTML = `<tr><td colspan="6" class="empty-state">Aucune donnée : API/BD hors ligne.</td></tr>`;
  $("#actorSelect").innerHTML = `<option value="">Indisponible</option>`;
  $("#actorRoleHint").textContent = "API hors ligne";
  renderNotifications();
}

async function bootstrap() {
  try {
    const health = await api.checkHealth();
    setConnectionUi(true, `DB: ${health.db_name}`);
    await loadActors();
    await refreshAll();
    startNotifPolling();
  } catch (err) {
    setConnectionUi(false, err.message);
    clearUiWhenOffline();
    stopNotifPolling();
  }
}

const P5_RELEVANT_PERMS = [
  "SALLE_GERER",
  "RESERVATION_DEMANDER",
  "RESERVATION_TRAITER",
  "ACTIVITE_VALIDER",
];

function renderActorPermissions(actor) {
  const perms = Array.isArray(actor?.permissions) ? actor.permissions : [];
  const matching = P5_RELEVANT_PERMS.filter((p) => perms.includes(p));
  const el = $("#actorPermsList");
  if (!el) return;
  el.innerHTML = matching.length
    ? matching.map((p) => `<span class="perm-chip">${esc(p)}</span>`).join("")
    : `<span class="perm-chip none">Lecture seule (P5)</span>`;
}

async function loadActors() {
  const actors = await api.getActors();
  state.actors = actors;
  const sel = $("#actorSelect");
  if (!actors.length) {
    sel.innerHTML = `<option value="">Aucun utilisateur actif</option>`;
    api.setActiveUserId(null);
    $("#actorRoleHint").textContent = "Chargez 43_jeu_essai_reservations.sql";
    renderActorPermissions(null);
    return;
  }

  const savedId = Number(localStorage.getItem("p5_active_user_id") || 0);
  const chosen = actors.find((a) => a.id_utilisateur === savedId) || actors[0];
  sel.innerHTML = actors
    .map((a) => `<option value="${a.id_utilisateur}">${esc(a.login)} (${esc(a.role_code)})</option>`)
    .join("");
  sel.value = String(chosen.id_utilisateur);
  api.setActiveUserId(chosen.id_utilisateur);
  $("#actorRoleHint").textContent = `${chosen.role_libelle} · ${chosen.email}`;
  renderActorPermissions(chosen);
}

async function refreshAll() {
  if (!state.online) return bootstrap();
  try {
    await Promise.all([
      loadSummary(),
      loadBuildings(),
      loadAllRoomsForSelects(),
      loadRooms(),
      loadActivities(),
      loadReservations(),
      loadValidationQueue(),
      loadValidationHistory(),
      loadNotifications(),
    ]);
    if (state.activeTab === "planning") await loadPlanning();
  } catch (err) {
    if (err.status === 0 || err.status === 503) {
      setConnectionUi(false, err.message);
      clearUiWhenOffline();
      stopNotifPolling();
      return;
    }
    handleError(err);
  }
}

async function loadSummary() {
  const s = await api.getSummary(state.mois);
  $("#kpiRoomsAvail").textContent = String(s.salles_disponibles ?? 0);
  $("#kpiRoomsMeta").textContent = `${s.salles_maintenance ?? 0} en maintenance · ${s.salles_total ?? 0} au total`;
  $("#kpiResPending").textContent = String(s.reservations_en_attente ?? 0);
  $("#kpiConflictMeta").textContent = s.conflits_potentiels
    ? `${s.conflits_potentiels} conflit(s) horaire(s) détecté(s)`
    : "aucun conflit actif";
  $("#kpiValQueue").textContent = String(s.activites_file_rve ?? 0);
  $("#kpiOccupancy").textContent = `${Number(s.occupation_moyenne_pct ?? 0).toFixed(1)}%`;
  $("#kpiOccupancyMeta").textContent = `mois ${s.mois} (base 220 h)`;

  $("#navRoomsCount").textContent = String(s.salles_total ?? 0);
  $("#navPendingResCount").textContent = String(s.reservations_en_attente ?? 0);
  $("#navQueueCount").textContent = String(s.activites_file_rve ?? 0);
}

async function loadBuildings() {
  const buildings = await api.getBuildings();
  state.buildings = buildings;

  const filterSel = $("#roomBuildingFilter");
  const prevFilter = filterSel.value;
  filterSel.innerHTML = `<option value="">Tous les bâtiments</option>` +
    buildings.map((b) => `<option value="${b.id_batiment}">${esc(b.nom)}</option>`).join("");
  filterSel.value = prevFilter;

  $("#roomBuildingInput").innerHTML = buildings
    .map((b) => `<option value="${b.id_batiment}">${esc(b.nom)}</option>`)
    .join("");

  $("#buildingsTbody").innerHTML = buildings.length
    ? buildings.map((b) => `
      <tr>
        <td><strong>${esc(b.nom)}</strong></td>
        <td>${esc(b.code || "—")}</td>
        <td>${b.nb_salles}</td>
        <td><button class="btn btn-rose btn-xs" data-del-building="${b.id_batiment}">Supprimer</button></td>
      </tr>
    `).join("")
    : `<tr><td colspan="4" class="empty-state">Aucun bâtiment en base.</td></tr>`;

  $$("[data-del-building]").forEach((btn) =>
    btn.addEventListener("click", () =>
      askConfirm(
        "Supprimer le bâtiment ?",
        "PostgreSQL bloquera la suppression (HTTP 409) si des salles y sont rattachées.",
        false,
        async () => {
          await api.deleteBuilding(Number(btn.dataset.delBuilding));
          showToast("Bâtiment supprimé.", "success");
          await refreshAll();
        },
      ),
    ),
  );
}

async function loadAllRoomsForSelects() {
  const data = await api.getRooms({ limit: 200, mois: state.mois });
  state.allRoomsForSelect = data.items || [];

  const fillSelect = (id, placeholder) => {
    const sel = $(id);
    const prev = sel.value;
    sel.innerHTML = (placeholder ? `<option value="">${placeholder}</option>` : "") +
      state.allRoomsForSelect
        .map((r) => `<option value="${r.id_salle}">${esc(r.nom)} — ${r.capacite} pl. (${esc(r.etat)})</option>`)
        .join("");
    if (prev && state.allRoomsForSelect.some((r) => String(r.id_salle) === prev)) {
      sel.value = prev;
    }
  };

  fillSelect("#resRoomSelect", "");
  fillSelect("#resRoomFilter", "Toutes salles");
  fillSelect("#planningRoomFilter", "Toutes les salles");
}

async function loadRooms() {
  const data = await api.getRooms({
    q: $("#roomSearch").value.trim(),
    id_batiment: $("#roomBuildingFilter").value,
    etat: $("#roomStateFilter").value,
    capacite_min: $("#roomCapFilter").value,
    mois: state.mois,
    page: state.roomsPage,
    limit: ROOMS_LIMIT,
  });

  state.rooms = data.items || [];
  state.roomsTotal = data.total || 0;
  renderRooms();
}

function renderRooms() {
  if (!state.rooms.length) {
    $("#roomGrid").innerHTML = `<div class="card empty-state" style="grid-column:1/-1">Aucune salle trouvée en base pour ces critères.</div>`;
  } else {
    $("#roomGrid").innerHTML = state.rooms.map((r) => {
      const equip = Array.isArray(r.equipements) ? r.equipements : [];
      const taux = Math.min(100, Number(r.taux_occupation_pct || 0));
      return `
        <article class="room-card">
          <div class="room-top">
            <div>
              <div class="room-name">${esc(r.nom)}</div>
              <div class="room-bat">${esc(r.batiment_nom)} · ${r.nb_reservations_acceptees} rés. · ${r.nb_indisponibilites} indisp.</div>
            </div>
            <span class="badge ${badgeClass(r.etat)}">${esc(r.etat)}</span>
          </div>
          <div class="room-meta-row">
            <span>Capacité : <strong>${r.capacite} places</strong></span>
            <span>Occupation : <strong>${taux.toFixed(1)}%</strong></span>
          </div>
          <div class="occupancy-bar"><div class="occupancy-fill" style="width:${taux}%"></div></div>
          <div class="chip-list">
            ${equip.length ? equip.map((e) => `<span class="chip">${esc(String(e).replace(/_/g, " "))}</span>`).join("") : `<span class="room-bat">Aucun équipement renseigné</span>`}
          </div>
          <div class="room-actions">
            <button class="btn btn-outline btn-xs" data-edit-room="${r.id_salle}">Modifier</button>
            <button class="btn btn-outline btn-xs" data-unavail-room="${r.id_salle}" data-unavail-name="${esc(r.nom)}">Indispo (${r.nb_indisponibilites})</button>
            <button class="btn btn-primary btn-xs" data-book-room="${r.id_salle}" ${r.etat !== "DISPONIBLE" ? "disabled" : ""}>Réserver</button>
            <button class="btn btn-rose btn-xs" data-del-room="${r.id_salle}" data-del-name="${esc(r.nom)}">Suppr.</button>
          </div>
        </article>
      `;
    }).join("");
  }

  $$("[data-edit-room]").forEach((b) =>
    b.addEventListener("click", () => openRoomModal(Number(b.dataset.editRoom))),
  );
  $$("[data-unavail-room]").forEach((b) =>
    b.addEventListener("click", () => openUnavailModal(Number(b.dataset.unavailRoom), b.dataset.unavailName)),
  );
  $$("[data-book-room]").forEach((b) =>
    b.addEventListener("click", () => {
      switchTab("reservations");
      $("#resRoomSelect").value = b.dataset.bookRoom;
    }),
  );
  $$("[data-del-room]").forEach((b) =>
    b.addEventListener("click", () =>
      askConfirm(
        `Supprimer « ${b.dataset.delName} » ?`,
        "PostgreSQL refusera la suppression (HTTP 409) si des réservations référencent encore cette salle.",
        false,
        async () => {
          await api.deleteRoom(Number(b.dataset.delRoom));
          showToast("Salle supprimée.", "success");
          await refreshAll();
        },
      ),
    ),
  );

  renderPagination("#roomsPagination", state.roomsPage, ROOMS_LIMIT, state.roomsTotal, (next) => {
    state.roomsPage = next;
    loadRooms().catch(handleError);
  });
}

function renderPagination(containerSel, page, limit, total, onPage) {
  const totalPages = Math.max(1, Math.ceil(total / limit));
  const el = $(containerSel);
  if (!total) {
    el.innerHTML = "";
    return;
  }
  el.innerHTML = `
    <span>${total} résultat(s) · page ${page} / ${totalPages}</span>
    <div class="pagination-btns">
      <button class="btn btn-outline btn-xs" data-pg="prev" ${page <= 1 ? "disabled" : ""}>← Précédent</button>
      <button class="btn btn-outline btn-xs" data-pg="next" ${page >= totalPages ? "disabled" : ""}>Suivant →</button>
    </div>
  `;
  el.querySelector('[data-pg="prev"]').addEventListener("click", () => onPage(page - 1));
  el.querySelector('[data-pg="next"]').addEventListener("click", () => onPage(page + 1));
}

async function loadPlanning() {
  const start = new Date(state.weekStart);
  const end = new Date(start);
  end.setUTCDate(start.getUTCDate() + 6);
  const days = Array.from({ length: 6 }, (_, i) => {
    const d = new Date(start);
    d.setUTCDate(start.getUTCDate() + i);
    return d;
  });

  $("#weekLabel").textContent = `${fmtDay(days[0])} — ${fmtDay(days[5])}`;
  const roomFilterId = $("#planningRoomFilter").value ? Number($("#planningRoomFilter").value) : null;
  const events = await api.getPlanning(start.toISOString(), end.toISOString(), roomFilterId);

  const visibleRooms = roomFilterId
    ? state.allRoomsForSelect.filter((r) => r.id_salle === roomFilterId)
    : state.allRoomsForSelect;

  if (!visibleRooms.length) {
    $("#planningTable").innerHTML = `<tbody><tr><td class="empty-state">Aucune salle enregistrée en base.</td></tr></tbody>`;
    return;
  }

  const head = `<thead><tr><th>Salle</th>${days.map((d) => `<th>${fmtDay(d)}</th>`).join("")}</tr></thead>`;
  const rows = visibleRooms.map((room) => {
    const cells = days.map((day) => {
      const ds = new Date(day);
      ds.setUTCHours(0, 0, 0, 0);
      const de = new Date(day);
      de.setUTCHours(23, 59, 59, 999);
      const dayIso = `${day.getUTCFullYear()}-${String(day.getUTCMonth() + 1).padStart(2, "0")}-${String(day.getUTCDate()).padStart(2, "0")}`;
      const matched = events.filter((e) => e.id_salle === room.id_salle && new Date(e.debut) < de && new Date(e.fin) > ds);
      return `<td class="planning-slot" data-slot-room="${room.id_salle}" data-slot-day="${dayIso}" title="Cliquer pour demander une réservation">${matched.map((e) => `
        <div class="event-pill event-${esc(e.statut)}">
          <strong>${new Date(e.debut).toLocaleTimeString("fr-FR", { hour: "2-digit", minute: "2-digit" })}–${new Date(e.fin).toLocaleTimeString("fr-FR", { hour: "2-digit", minute: "2-digit" })}</strong><br/>
          ${esc(e.activite_titre || e.motif)}
        </div>
      `).join("")}</td>`;
    }).join("");
    return `<tr><td class="planning-room-cell">${esc(room.nom)}<div class="room-bat">${room.capacite} pl.</div></td>${cells}</tr>`;
  }).join("");

  $("#planningTable").innerHTML = `${head}<tbody>${rows}</tbody>`;

  $$(".planning-slot").forEach((cell) =>
    cell.addEventListener("click", () => {
      switchTab("reservations");
      $("#resRoomSelect").value = cell.dataset.slotRoom;
      $("#resStart").value = `${cell.dataset.slotDay}T09:00`;
      $("#resEnd").value = `${cell.dataset.slotDay}T11:00`;
      updateSuggestedRooms();
    }),
  );
}

async function loadActivities() {
  const activities = await api.getEligibleActivities();
  state.activities = activities;

  const actSel = $("#resActivitySelect");
  const prevAct = actSel.value;
  actSel.innerHTML = activities.length
    ? activities.map((a) => `<option value="${a.id_activite}">${esc(a.titre)} — ${a.nb_participants_prevus} part. (${esc(a.etat)})</option>`).join("")
    : `<option value="">Aucune activité éligible</option>`;
  if (prevAct && activities.some((a) => String(a.id_activite) === prevAct)) actSel.value = prevAct;

  const histSel = $("#historyActivityFilter");
  const prevHist = histSel.value;
  histSel.innerHTML = `<option value="">Toutes les activités</option>` +
    activities.map((a) => `<option value="${a.id_activite}">${esc(a.titre)}</option>`).join("");
  histSel.value = prevHist;

  if (!$("#resStart").value) {
    const start = new Date();
    start.setUTCDate(start.getUTCDate() + 1);
    start.setUTCHours(9, 0, 0, 0);
    const end = new Date(start);
    end.setUTCHours(11, 0, 0, 0);
    $("#resStart").value = toDatetimeLocalValue(start);
    $("#resEnd").value = toDatetimeLocalValue(end);
  }
  await updateSuggestedRooms();
}

async function updateSuggestedRooms() {
  const container = $("#suggestedRoomsList");
  const act = state.activities.find((a) => String(a.id_activite) === $("#resActivitySelect").value);
  const start = $("#resStart").value;
  const end = $("#resEnd").value;

  if (!act || !start || !end) {
    container.innerHTML = `<span class="room-bat">Sélectionnez une activité et un créneau.</span>`;
    return;
  }
  if (new Date(end) <= new Date(start)) {
    container.innerHTML = `<span class="badge badge-rose">Fin doit être après début</span>`;
    return;
  }

  try {
    const freeRooms = await api.getAvailableRooms(`${start}:00Z`, `${end}:00Z`, act.nb_participants_prevus || 1);
    if (!freeRooms.length) {
      container.innerHTML = `<span class="badge badge-rose">Aucune salle libre de capacité ≥ ${act.nb_participants_prevus}</span>`;
      return;
    }
    container.innerHTML = freeRooms
      .map((r) => `<button type="button" class="chip-btn" data-pick-room="${r.id_salle}">${esc(r.nom)} (${r.capacite} pl.)</button>`)
      .join("");
    $$("[data-pick-room]").forEach((btn) =>
      btn.addEventListener("click", () => {
        $("#resRoomSelect").value = btn.dataset.pickRoom;
        showToast("Salle libre sélectionnée.", "info");
      }),
    );
  } catch (err) {
    container.innerHTML = `<span class="badge badge-rose">${esc(err.message)}</span>`;
  }
}

async function loadReservations() {
  const data = await api.getReservations({
    statut: $("#resStatusFilter").value,
    id_salle: $("#resRoomFilter").value,
    page: state.resPage,
    limit: RES_LIMIT,
  });
  state.reservations = data.items || [];
  state.resTotal = data.total || 0;
  renderReservationsTable();
}

function renderReservationsTable() {
  const tbody = $("#reservationsTbody");
  if (!state.reservations.length) {
    tbody.innerHTML = `<tr><td colspan="5" class="empty-state">Aucune réservation trouvée.</td></tr>`;
    $("#reservationsPagination").innerHTML = "";
    return;
  }

  tbody.innerHTML = state.reservations.map((r) => {
    const alerts = [];
    if (r.en_conflit) alerts.push(`<span class="badge badge-rose">Conflit RG5</span>`);
    if (r.has_indisponibilite) alerts.push(`<span class="badge badge-rose">Indispo</span>`);
    if (r.capacite_insuffisante) alerts.push(`<span class="badge badge-amber">Cap. &lt; public</span>`);

    const actions = [];
    if (r.statut === "EN_ATTENTE") {
      actions.push(`<button class="btn btn-emerald btn-xs" data-res-accept="${r.id_reservation}">Accepter</button>`);
      actions.push(`<button class="btn btn-rose btn-xs" data-res-reject="${r.id_reservation}">Refuser</button>`);
    }
    if (r.statut === "EN_ATTENTE" || r.statut === "ACCEPTEE") {
      actions.push(`<button class="btn btn-outline btn-xs" data-res-cancel="${r.id_reservation}">Annuler</button>`);
    }

    return `
      <tr>
        <td><strong>${esc(r.salle_nom)}</strong><div class="room-bat">${r.salle_capacite} pl.</div></td>
        <td>
          <strong>${esc(r.activite_titre)}</strong>
          <div class="room-bat">${esc(r.club_nom)} · ${r.nb_participants_prevus} part.</div>
          ${r.motif_refus ? `<div class="room-bat" style="color:#be123c">${esc(r.motif_refus)}</div>` : ""}
        </td>
        <td style="white-space:nowrap">${fmtDateTime(r.debut)}<br/><span class="room-bat">→ ${fmtDateTime(r.fin)}</span></td>
        <td>
          <div class="badge-stack">
            <span class="badge ${badgeClass(r.statut)}">${esc(r.statut)}</span>
            ${alerts.join("")}
          </div>
        </td>
        <td><div class="action-group">${actions.join("")}</div></td>
      </tr>
    `;
  }).join("");

  $$("[data-res-accept]").forEach((btn) =>
    btn.addEventListener("click", async () => {
      try {
        await api.acceptReservation(Number(btn.dataset.resAccept));
        showToast("Réservation acceptée (transaction SERIALIZABLE validée).", "success");
        await refreshAll();
      } catch (err) {
        handleError(err);
      }
    }),
  );

  $$("[data-res-reject]").forEach((btn) =>
    btn.addEventListener("click", () =>
      askConfirm(
        `Refuser la réservation #${btn.dataset.resReject}`,
        "Saisissez un motif optionnel qui sera enregistré et envoyé en notification.",
        true,
        async (motif) => {
          await api.rejectReservation(Number(btn.dataset.resReject), motif);
          showToast("Réservation refusée.", "success");
          await refreshAll();
        },
        false,
      ),
    ),
  );

  $$("[data-res-cancel]").forEach((btn) =>
    btn.addEventListener("click", () =>
      askConfirm(
        `Annuler la réservation #${btn.dataset.resCancel}`,
        "Le créneau sera immédiatement libéré pour les autres clubs.",
        true,
        async (motif) => {
          await api.cancelReservation(Number(btn.dataset.resCancel), motif);
          showToast("Réservation annulée, créneau libéré.", "success");
          await refreshAll();
        },
        false,
      ),
    ),
  );

  renderPagination("#reservationsPagination", state.resPage, RES_LIMIT, state.resTotal, (next) => {
    state.resPage = next;
    loadReservations().catch(handleError);
  });
}

async function loadValidationQueue() {
  const queue = await api.getValidationQueue();
  state.queue = queue;
  if (!state.selectedActivityId || !queue.some((a) => a.id_activite === state.selectedActivityId)) {
    state.selectedActivityId = queue[0]?.id_activite || null;
  }
  renderValidationQueue();
}

function renderValidationQueue() {
  $("#rveQueueBadge").textContent = `${state.queue.length} activité(s)`;
  const listEl = $("#validationQueueList");

  if (!state.queue.length) {
    listEl.innerHTML = `<div class="empty-state">Aucune activité SOUMISE ou EN_EXAMEN dans PostgreSQL.</div>`;
    $("#validationDetailCard").innerHTML = `<div class="empty-state">File RVE vide.</div>`;
    return;
  }

  listEl.innerHTML = state.queue.map((a) => `
    <div class="queue-item ${a.id_activite === state.selectedActivityId ? "selected" : ""}" data-select-act="${a.id_activite}">
      <div class="queue-item-title">${esc(a.titre)}</div>
      <div class="queue-item-sub">${esc(a.club_nom)} · ${a.nb_participants_prevus} part. · ${Number(a.budget_prevu || 0).toLocaleString("fr-FR")} DH</div>
      <div class="badge-stack">
        <span class="badge ${badgeClass(a.etat)}">${esc(a.etat)}</span>
        ${a.reservation_en_conflit ? `<span class="badge badge-rose">Conflit salle</span>` : ""}
      </div>
    </div>
  `).join("");

  $$("[data-select-act]").forEach((el) =>
    el.addEventListener("click", () => {
      state.selectedActivityId = Number(el.dataset.selectAct);
      renderValidationQueue();
    }),
  );

  const selected = state.queue.find((a) => a.id_activite === state.selectedActivityId);
  if (!selected) return;

  $("#validationDetailCard").innerHTML = `
    <div class="card-header-inline">
      <h2 class="card-title">${esc(selected.titre)}</h2>
      <span class="badge ${badgeClass(selected.etat)}">${esc(selected.etat)}</span>
    </div>
    ${selected.reservation_en_conflit ? `<div class="alert-inline">⚠ La réservation liée (${esc(selected.salle_nom)}) est actuellement en conflit horaire (RG5).</div>` : ""}
    <p class="card-desc">${esc(selected.description || "Aucune description.")}</p>
    <div class="detail-grid">
      <div class="detail-item"><span>Club organisateur</span><strong>${esc(selected.club_nom)}</strong></div>
      <div class="detail-item"><span>Type</span><strong>${esc(selected.type_activite || "—")}</strong></div>
      <div class="detail-item"><span>Créneau</span><strong>${fmtDateTime(selected.date_debut)} → ${fmtDateTime(selected.date_fin)}</strong></div>
      <div class="detail-item"><span>Public / Budget prévu</span><strong>${selected.nb_participants_prevus} pers. · ${Number(selected.budget_prevu || 0).toLocaleString("fr-FR")} DH</strong></div>
      <div class="detail-item"><span>Salle associée</span><strong>${selected.salle_nom ? `${esc(selected.salle_nom)} (${esc(selected.reservation_statut)})` : "Aucune"}</strong></div>
      <div class="detail-item"><span>Créée par / soumise le</span><strong>${esc(selected.cree_par_login)} · ${fmtDateTime(selected.soumise_le)}</strong></div>
    </div>
    <label class="field">
      <span>Commentaire de la RVE (obligatoire pour refus — RG2)</span>
      <textarea id="rveCommentInput" class="input" placeholder="Justification de la décision..."></textarea>
    </label>
    <div class="decision-bar">
      ${selected.etat === "SOUMISE" ? `<button class="btn btn-indigo" id="examineBtn">🔎 Passer en examen</button>` : ""}
      <button class="btn btn-emerald" data-decide="VALIDEE">✓ Valider</button>
      <button class="btn btn-amber" data-decide="MODIFICATION">↻ Demander modification</button>
      <button class="btn btn-rose" data-decide="REFUSEE">✕ Refuser</button>
    </div>
  `;

  const examineBtn = $("#examineBtn");
  if (examineBtn) {
    examineBtn.addEventListener("click", async () => {
      try {
        await api.examineActivity(selected.id_activite);
        showToast("Activité passée à EN_EXAMEN.", "success");
        await refreshAll();
      } catch (err) {
        handleError(err);
      }
    });
  }

  $$("[data-decide]").forEach((btn) =>
    btn.addEventListener("click", async () => {
      const decision = btn.dataset.decide;
      const comment = $("#rveCommentInput").value;
      try {
        const res = await api.decideActivity(selected.id_activite, decision, comment);
        showToast(
          `Décision ${decision} enregistrée atomiquement${res?.nouvel_etat ? ` (état → ${res.nouvel_etat})` : ""}.`,
          "success",
        );
        state.selectedActivityId = null;
        await refreshAll();
      } catch (err) {
        handleError(err);
      }
    }),
  );
}

async function loadValidationHistory() {
  const history = await api.getValidationHistory({
    id_activite: $("#historyActivityFilter").value,
  });
  state.history = history;

  const tbody = $("#validationHistoryTbody");
  if (!history.length) {
    tbody.innerHTML = `<tr><td colspan="6" class="empty-state">Aucune décision en base.</td></tr>`;
    return;
  }
  tbody.innerHTML = history.map((h) => `
    <tr>
      <td><strong>${esc(h.activite_titre)}</strong></td>
      <td>${esc(h.club_nom)}</td>
      <td>${esc(h.validateur_login)}</td>
      <td><span class="badge ${badgeClass(h.decision)}">${esc(h.decision)}</span></td>
      <td>${esc(h.commentaire || "—")}</td>
      <td style="white-space:nowrap">${fmtDateTime(h.date_decision)}</td>
    </tr>
  `).join("");
}

async function loadNotifications() {
  const data = await api.getNotifications();
  state.notifications = data.items || [];
  state.unreadCount = data.unread_count || 0;
  renderNotifications();
}

function renderNotifications() {
  const badge = $("#notifBadge");
  badge.textContent = String(state.unreadCount);
  badge.classList.toggle("hidden", state.unreadCount === 0);

  const list = $("#notifList");
  if (!state.notifications.length) {
    list.innerHTML = `<div class="empty-state">Aucune notification pour cet utilisateur.</div>`;
    return;
  }
  list.innerHTML = state.notifications.map((n) => `
    <div class="notif-item ${n.lu ? "" : "unread"}" data-notif-id="${n.id_notification}" data-notif-link="${esc(n.lien || "")}">
      <div class="notif-item-title">${esc(n.titre)}</div>
      <div class="notif-item-msg">${esc(n.message)}</div>
      <div class="notif-item-time">${fmtDateTime(n.cree_le)}</div>
    </div>
  `).join("");

  $$("[data-notif-id]").forEach((el) =>
    el.addEventListener("click", async () => {
      try {
        await api.markNotificationRead(Number(el.dataset.notifId));
        const link = el.dataset.notifLink.replace(/^\//, "");
        if (link === "validation" || link === "reservations") {
          switchTab(link);
          $("#notifPopover").classList.add("hidden");
        }
        await loadNotifications();
      } catch (err) {
        handleError(err);
      }
    }),
  );
}

function startNotifPolling() {
  stopNotifPolling();
  state.notifTimer = setInterval(() => {
    if (state.online && api.activeUserId) loadNotifications().catch(() => {});
  }, NOTIF_POLL_MS);
}

function stopNotifPolling() {
  if (state.notifTimer) {
    clearInterval(state.notifTimer);
    state.notifTimer = null;
  }
}

function openRoomModal(roomId = null) {
  const room = roomId ? state.allRoomsForSelect.find((r) => r.id_salle === roomId) : null;
  $("#roomModalTitle").textContent = room ? `Modifier « ${room.nom} »` : "Ajouter une salle";
  $("#roomIdInput").value = room ? String(room.id_salle) : "";
  $("#roomNameInput").value = room ? room.nom : "";
  $("#roomBuildingInput").value = room ? String(room.id_batiment) : String(state.buildings[0]?.id_batiment || "");
  $("#roomCapInput").value = room ? String(room.capacite) : "";
  $("#roomStateInput").value = room ? room.etat : "DISPONIBLE";
  $("#roomEquipInput").value = room && Array.isArray(room.equipements) ? room.equipements.join(", ") : "";
  openModal("roomModal");
}

async function openUnavailModal(roomId, roomName) {
  $("#unavailRoomIdInput").value = String(roomId);
  $("#unavailModalTitle").textContent = `Indisponibilités — ${roomName}`;
  $("#unavailStartInput").value = "";
  $("#unavailEndInput").value = "";
  $("#unavailMotifInput").value = "";
  openModal("unavailModal");
  await renderRoomUnavailabilities(roomId);
}

async function renderRoomUnavailabilities(roomId) {
  try {
    const list = await api.getRoomUnavailabilities(roomId);
    $("#unavailTbody").innerHTML = list.length
      ? list.map((u) => `
        <tr>
          <td style="white-space:nowrap">${fmtDateTime(u.debut)}</td>
          <td style="white-space:nowrap">${fmtDateTime(u.fin)}</td>
          <td>${esc(u.motif)}</td>
          <td><button class="btn btn-rose btn-xs" data-del-unavail="${u.id_indisponibilite}">Suppr.</button></td>
        </tr>
      `).join("")
      : `<tr><td colspan="4" class="empty-state">Aucune indisponibilité enregistrée.</td></tr>`;

    $$("[data-del-unavail]").forEach((btn) =>
      btn.addEventListener("click", async () => {
        try {
          await api.deleteUnavailability(Number(btn.dataset.delUnavail));
          showToast("Indisponibilité supprimée.", "success");
          await renderRoomUnavailabilities(roomId);
          await loadRooms();
        } catch (err) {
          handleError(err);
        }
      }),
    );
  } catch (err) {
    handleError(err);
  }
}

function askConfirm(title, description, showMotif, onConfirm, motifRequired = false) {
  $("#actionModalTitle").textContent = title;
  $("#actionModalDesc").textContent = description;
  $("#actionMotifField").classList.toggle("hidden", !showMotif);
  $("#actionMotifInput").value = "";
  $("#actionMotifInput").required = Boolean(showMotif && motifRequired);
  state.pendingAction = onConfirm;
  openModal("actionModal");
}

function bindEvents() {
  $$(".nav-item").forEach((btn) => btn.addEventListener("click", () => switchTab(btn.dataset.tab)));
  $$("[data-close-modal]").forEach((btn) => btn.addEventListener("click", () => closeModal(btn.dataset.closeModal)));

  $("#globalMonthInput").value = state.mois;
  $("#globalMonthInput").addEventListener("change", (e) => {
    if (e.target.value) {
      state.mois = e.target.value;
      refreshAll();
    }
  });

  $("#refreshAllBtn").addEventListener("click", refreshAll);
  $("#retryConnectionBtn").addEventListener("click", bootstrap);
  $("#quickReserveBtn").addEventListener("click", () => switchTab("reservations"));

  $("#actorSelect").addEventListener("change", async (e) => {
    const id = Number(e.target.value);
    api.setActiveUserId(id);
    localStorage.setItem("p5_active_user_id", String(id));
    const actor = state.actors.find((a) => a.id_utilisateur === id);
    $("#actorRoleHint").textContent = actor ? `${actor.role_libelle} · ${actor.email}` : "—";
    renderActorPermissions(actor);
    if (state.online) await loadNotifications().catch(handleError);
  });

  $("#exportOccupancyBtn").addEventListener("click", () => {
    window.open(api.getOccupancyCsvUrl(state.mois), "_blank");
  });

  $("#exportPlanningBtn").addEventListener("click", () => {
    const start = new Date(state.weekStart);
    const end = new Date(start);
    end.setUTCDate(start.getUTCDate() + 6);
    const roomFilterId = $("#planningRoomFilter").value ? Number($("#planningRoomFilter").value) : null;
    window.open(api.getPlanningCsvUrl(start.toISOString(), end.toISOString(), roomFilterId), "_blank");
  });

  $("#configApiBtn").addEventListener("click", () => {
    $("#apiBaseUrlInput").value = getApiBase();
    openModal("apiConfigModal");
  });
  $("#apiConfigForm").addEventListener("submit", async (e) => {
    e.preventDefault();
    setApiBase($("#apiBaseUrlInput").value);
    closeModal("apiConfigModal");
    await bootstrap();
  });

  // Filtres catalogue
  $("#roomSearch").addEventListener("input", () => {
    clearTimeout(state.searchTimer);
    state.searchTimer = setTimeout(() => {
      state.roomsPage = 1;
      loadRooms().catch(handleError);
    }, 250);
  });
  ["#roomBuildingFilter", "#roomStateFilter", "#roomCapFilter"].forEach((sel) =>
    $(sel).addEventListener("change", () => {
      state.roomsPage = 1;
      loadRooms().catch(handleError);
    }),
  );

  // Bâtiments & salles
  $("#manageBuildingsBtn").addEventListener("click", () => openModal("buildingsModal"));
  $("#buildingForm").addEventListener("submit", async (e) => {
    e.preventDefault();
    try {
      await api.createBuilding({
        nom: $("#buildingNameInput").value.trim(),
        code: $("#buildingCodeInput").value.trim() || null,
      });
      $("#buildingForm").reset();
      showToast("Bâtiment ajouté en base.", "success");
      await refreshAll();
    } catch (err) {
      handleError(err);
    }
  });

  $("#addRoomBtn").addEventListener("click", () => openRoomModal());
  $("#roomForm").addEventListener("submit", async (e) => {
    e.preventDefault();
    const id = $("#roomIdInput").value ? Number($("#roomIdInput").value) : null;
    const payload = {
      nom: $("#roomNameInput").value.trim(),
      id_batiment: Number($("#roomBuildingInput").value),
      capacite: Number($("#roomCapInput").value),
      etat: $("#roomStateInput").value,
      equipements: $("#roomEquipInput").value.split(",").map((s) => s.trim()).filter(Boolean),
    };
    try {
      if (id) await api.updateRoom(id, payload);
      else await api.createRoom(payload);
      closeModal("roomModal");
      showToast(id ? "Salle mise à jour dans PostgreSQL." : "Salle créée dans PostgreSQL.", "success");
      await refreshAll();
    } catch (err) {
      handleError(err);
    }
  });

  // Indisponibilités
  $("#unavailForm").addEventListener("submit", async (e) => {
    e.preventDefault();
    const roomId = Number($("#unavailRoomIdInput").value);
    try {
      await api.createRoomUnavailability(roomId, {
        debut: `${$("#unavailStartInput").value}:00Z`,
        fin: `${$("#unavailEndInput").value}:00Z`,
        motif: $("#unavailMotifInput").value.trim(),
      });
      $("#unavailMotifInput").value = "";
      showToast("Indisponibilité ajoutée.", "success");
      await renderRoomUnavailabilities(roomId);
      await loadRooms();
    } catch (err) {
      handleError(err);
    }
  });

  // Planning
  $("#prevWeekBtn").addEventListener("click", () => {
    state.weekStart.setUTCDate(state.weekStart.getUTCDate() - 7);
    loadPlanning().catch(handleError);
  });
  $("#nextWeekBtn").addEventListener("click", () => {
    state.weekStart.setUTCDate(state.weekStart.getUTCDate() + 7);
    loadPlanning().catch(handleError);
  });
  $("#todayWeekBtn").addEventListener("click", () => {
    state.weekStart = getMondayUtc();
    loadPlanning().catch(handleError);
  });
  $("#planningRoomFilter").addEventListener("change", () => loadPlanning().catch(handleError));

  // Réservations
  ["#resStatusFilter", "#resRoomFilter"].forEach((sel) =>
    $(sel).addEventListener("change", () => {
      state.resPage = 1;
      loadReservations().catch(handleError);
    }),
  );
  ["#resActivitySelect", "#resStart", "#resEnd"].forEach((sel) =>
    $(sel).addEventListener("change", updateSuggestedRooms),
  );
  $("#refreshSuggestionsBtn").addEventListener("click", updateSuggestedRooms);

  $("#reservationForm").addEventListener("submit", async (e) => {
    e.preventDefault();
    try {
      await api.createReservation({
        id_activite: Number($("#resActivitySelect").value),
        id_salle: Number($("#resRoomSelect").value),
        debut: `${$("#resStart").value}:00Z`,
        fin: `${$("#resEnd").value}:00Z`,
      });
      showToast("Demande enregistrée dans PostgreSQL (EN_ATTENTE).", "success");
      await refreshAll();
    } catch (err) {
      handleError(err);
    }
  });

  // Historique RVE
  $("#historyActivityFilter").addEventListener("change", () => loadValidationHistory().catch(handleError));

  // Confirmation modale
  $("#actionForm").addEventListener("submit", async (e) => {
    e.preventDefault();
    const fn = state.pendingAction;
    const motif = $("#actionMotifInput").value.trim() || null;
    closeModal("actionModal");
    state.pendingAction = null;
    if (fn) {
      try {
        await fn(motif);
      } catch (err) {
        handleError(err);
      }
    }
  });

  // Cloche notifications
  $("#notifBellBtn").addEventListener("click", (e) => {
    e.stopPropagation();
    const pop = $("#notifPopover");
    pop.classList.toggle("hidden");
    $("#notifBellBtn").setAttribute("aria-expanded", String(!pop.classList.contains("hidden")));
  });
  $("#markAllReadBtn").addEventListener("click", async () => {
    try {
      await api.markAllNotificationsRead();
      await loadNotifications();
      showToast("Notifications marquées comme lues.", "info");
    } catch (err) {
      handleError(err);
    }
  });
  document.addEventListener("click", (e) => {
    if (!e.target.closest(".notif-wrap")) $("#notifPopover").classList.add("hidden");
  });
}

bindEvents();
bootstrap();
