// Client REST P5 — 100% dynamique (FastAPI + PostgreSQL 15).
// Aucune donnée statique, aucun mode démo, aucun identifiant codé en dur.

const DEFAULT_API_BASE = "http://localhost:8000";
const STORAGE_KEY_API = "p5_api_base_url";

export function getApiBase() {
  if (window.P5_API_BASE) return String(window.P5_API_BASE).replace(/\/+$/, "");
  const saved = localStorage.getItem(STORAGE_KEY_API);
  return (saved || DEFAULT_API_BASE).replace(/\/+$/, "");
}

export function setApiBase(url) {
  const clean = String(url || DEFAULT_API_BASE).trim().replace(/\/+$/, "");
  localStorage.setItem(STORAGE_KEY_API, clean);
  return clean;
}

export class ApiError extends Error {
  constructor(message, status = 0, sqlstate = null) {
    super(message);
    this.name = "ApiError";
    this.status = status;
    this.sqlstate = sqlstate;
  }
}

export class P5ApiClient {
  constructor() {
    this.activeUserId = null;
  }

  setActiveUserId(userId) {
    this.activeUserId = userId ? Number(userId) : null;
  }

  _headers(extra = {}) {
    const headers = { "Content-Type": "application/json", ...extra };
    if (this.activeUserId) headers["X-User-Id"] = String(this.activeUserId);
    return headers;
  }

  _qs(params = {}) {
    const sp = new URLSearchParams();
    Object.entries(params).forEach(([k, v]) => {
      if (v !== undefined && v !== null && String(v).trim() !== "") {
        sp.set(k, String(v));
      }
    });
    const str = sp.toString();
    return str ? `?${str}` : "";
  }

  async _request(path, options = {}) {
    const url = `${getApiBase()}${path}`;
    let res;
    try {
      res = await fetch(url, {
        ...options,
        headers: this._headers(options.headers),
      });
    } catch {
      throw new ApiError(
        `Impossible de joindre l'API P5 (${getApiBase()}). Vérifiez que FastAPI et PostgreSQL 15 sont démarrés.`,
        0,
      );
    }

    if (res.status === 204) return null;

    let body = null;
    const contentType = res.headers.get("content-type") || "";
    if (contentType.includes("application/json")) {
      body = await res.json().catch(() => null);
    }

    if (!res.ok) {
      let detail = `Erreur HTTP ${res.status}`;
      if (body?.detail) {
        if (typeof body.detail === "string") {
          detail = body.detail;
        } else if (Array.isArray(body.detail)) {
          detail = body.detail.map((d) => d.msg || JSON.stringify(d)).join(" · ");
        }
      }
      throw new ApiError(detail, res.status, body?.sqlstate || null);
    }

    return body;
  }

  // Santé API + PostgreSQL
  checkHealth() {
    return this._request("/health");
  }

  // KPI temps réel (PostgreSQL)
  getSummary(mois) {
    return this._request(`/rooms/summary${this._qs({ mois })}`);
  }

  // Acteurs (comptes actifs issus de la table utilisateur + role)
  getActors() {
    return this._request("/validation/actors");
  }

  // Bâtiments
  getBuildings() {
    return this._request("/rooms/buildings");
  }

  createBuilding(payload) {
    return this._request("/rooms/buildings", {
      method: "POST",
      body: JSON.stringify(payload),
    });
  }

  deleteBuilding(id) {
    return this._request(`/rooms/buildings/${id}`, { method: "DELETE" });
  }

  // Salles
  getRooms(params = {}) {
    return this._request(`/rooms${this._qs(params)}`);
  }

  createRoom(payload) {
    return this._request("/rooms", {
      method: "POST",
      body: JSON.stringify(payload),
    });
  }

  updateRoom(id, payload) {
    return this._request(`/rooms/${id}`, {
      method: "PATCH",
      body: JSON.stringify(payload),
    });
  }

  deleteRoom(id) {
    return this._request(`/rooms/${id}`, { method: "DELETE" });
  }

  // Indisponibilités d'une salle
  getRoomUnavailabilities(roomId) {
    return this._request(`/rooms/${roomId}/unavailabilities`);
  }

  createRoomUnavailability(roomId, payload) {
    return this._request(`/rooms/${roomId}/unavailabilities`, {
      method: "POST",
      body: JSON.stringify(payload),
    });
  }

  deleteUnavailability(unavailId) {
    return this._request(`/rooms/unavailabilities/${unavailId}`, {
      method: "DELETE",
    });
  }

  // Export CSV (directement générés côté FastAPI / PostgreSQL)
  getOccupancyCsvUrl(mois) {
    return `${getApiBase()}/rooms/occupancy/export.csv${this._qs({ mois })}`;
  }

  getPlanningCsvUrl(fromIso, toIso, idSalle = null) {
    return `${getApiBase()}/rooms/planning/export.csv${this._qs({ from: fromIso, to: toIso, id_salle: idSalle })}`;
  }

  // Disponibilités & planning
  getAvailableRooms(fromIso, toIso, capacity) {
    return this._request(
      `/rooms/available${this._qs({ from: fromIso, to: toIso, capacity })}`,
    );
  }

  getPlanning(fromIso, toIso, idSalle = null) {
    return this._request(
      `/rooms/planning${this._qs({ from: fromIso, to: toIso, id_salle: idSalle })}`,
    );
  }

  // Activités éligibles & réservations
  getEligibleActivities() {
    return this._request("/reservations/activities");
  }

  getReservations(params = {}) {
    return this._request(`/reservations${this._qs(params)}`);
  }

  createReservation(payload) {
    return this._request("/reservations", {
      method: "POST",
      body: JSON.stringify({
        ...payload,
        demande_par: this.activeUserId,
      }),
    });
  }

  acceptReservation(id) {
    return this._request(`/reservations/${id}/accept`, {
      method: "PATCH",
      body: JSON.stringify({ traite_par: this.activeUserId }),
    });
  }

  rejectReservation(id, motif) {
    return this._request(`/reservations/${id}/reject`, {
      method: "PATCH",
      body: JSON.stringify({ traite_par: this.activeUserId, motif }),
    });
  }

  cancelReservation(id, motif = null) {
    return this._request(`/reservations/${id}/cancel`, {
      method: "PATCH",
      body: JSON.stringify({ traite_par: this.activeUserId, motif }),
    });
  }

  // Validation RVE
  getValidationQueue(params = {}) {
    return this._request(`/validation/queue${this._qs(params)}`);
  }

  getValidationHistory(params = {}) {
    return this._request(`/validation/history${this._qs(params)}`);
  }

  examineActivity(activityId) {
    return this._request(`/validation/${activityId}/examine`, {
      method: "POST",
      body: JSON.stringify({ id_validateur: this.activeUserId }),
    });
  }

  decideActivity(activityId, decision, commentaire) {
    return this._request(`/validation/${activityId}/decision`, {
      method: "POST",
      body: JSON.stringify({
        decision,
        commentaire: commentaire?.trim() || null,
        id_validateur: this.activeUserId,
      }),
    });
  }

  // Notifications
  getNotifications(params = {}) {
    return this._request(
      `/notifications${this._qs({
        id_utilisateur: this.activeUserId,
        ...params,
      })}`,
    );
  }

  markNotificationRead(id) {
    return this._request(
      `/notifications/${id}/read${this._qs({ id_utilisateur: this.activeUserId })}`,
      { method: "PATCH" },
    );
  }

  markAllNotificationsRead() {
    return this._request("/notifications/read-all", {
      method: "PATCH",
      body: JSON.stringify({ id_utilisateur: this.activeUserId }),
    });
  }
}
