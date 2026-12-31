import type {
  ActivityDetail,
  ActivityFileItem,
  ActivityHistoryRow,
  ActivityItem,
  ActivityType,
  AdeItem,
  AdeMember,
  AttendanceRow,
  AuditLogRow,
  AvailableRoom,
  BilanItem,
  BudgetRow,
  BuildingItem,
  BureauHistoryRow,
  CalendarEvent,
  ClubItem,
  ClubMember,
  ClubStatRow,
  DashboardKpi,
  GeneratedDocument,
  ImportStudentsResult,
  MandateDetail,
  MandateItem,
  MonthlyStatRow,
  NotificationsResponse,
  PageResponse,
  PdfPayload,
  PermissionItem,
  PlanningEntry,
  ReservationItem,
  RoleItem,
  RoomItem,
  RoomOccupancyRow,
  RoomUnavailability,
  SpeakerItem,
  SponsorItem,
  SponsorshipItem,
  StudentItem,
  TokenResponse,
  UserProfile,
  ValidationHistoryRow,
  ValidationQueueRow,
} from '../types/api';

const STORAGE_TOKEN_KEY = 'enset_ve_access_token';
const STORAGE_REFRESH_KEY = 'enset_ve_refresh_token';

const API_BASE = (import.meta.env.VITE_API_URL as string | undefined)?.replace(/\/+$/, '') || '/api';

export class ApiError extends Error {
  status: number;

  constructor(status: number, message: string) {
    super(message);
    this.status = status;
  }
}

export function getStoredTokens(): { accessToken: string | null; refreshToken: string | null } {
  return {
    accessToken: localStorage.getItem(STORAGE_TOKEN_KEY),
    refreshToken: localStorage.getItem(STORAGE_REFRESH_KEY),
  };
}

export function saveTokens(accessToken: string, refreshToken: string): void {
  localStorage.setItem(STORAGE_TOKEN_KEY, accessToken);
  localStorage.setItem(STORAGE_REFRESH_KEY, refreshToken);
}

export function clearTokens(): void {
  localStorage.removeItem(STORAGE_TOKEN_KEY);
  localStorage.removeItem(STORAGE_REFRESH_KEY);
}

async function parseErrorMessage(response: Response): Promise<string> {
  try {
    const body = await response.json();
    if (typeof body?.detail === 'string') return body.detail;
    if (Array.isArray(body?.detail) && body.detail[0]?.msg) return body.detail[0].msg;
  } catch {
    // non-json error response
  }
  return `Impossible de traiter la demande (${response.status}).`;
}

async function tryRefreshAccessToken(): Promise<string | null> {
  const { refreshToken } = getStoredTokens();
  if (!refreshToken) return null;

  const res = await fetch(`${API_BASE}/auth/refresh`, {
    method: 'POST',
    headers: { 'Content-Type': 'application/json' },
    body: JSON.stringify({ refresh_token: refreshToken }),
  });
  if (!res.ok) {
    clearTokens();
    return null;
  }
  const data = (await res.json()) as TokenResponse;
  saveTokens(data.access_token, data.refresh_token);
  return data.access_token;
}

async function authorizedFetch(path: string, init: RequestInit = {}, retry = true): Promise<Response> {
  const { accessToken } = getStoredTokens();
  const headers = new Headers(init.headers);
  if (accessToken) {
    headers.set('Authorization', `Bearer ${accessToken}`);
  }

  const res = await fetch(`${API_BASE}${path}`, {
    ...init,
    headers,
  });

  if (res.status === 401 && retry) {
    const refreshed = await tryRefreshAccessToken();
    if (refreshed) {
      return authorizedFetch(path, init, false);
    }
  }

  if (!res.ok) {
    throw new ApiError(res.status, await parseErrorMessage(res));
  }
  return res;
}

async function requestJson<T>(path: string, init: RequestInit = {}): Promise<T> {
  const res = await authorizedFetch(path, init);
  if (res.status === 204) return undefined as T;
  return (await res.json()) as T;
}

function jsonInit(method: string, body?: unknown): RequestInit {
  return {
    method,
    headers: { 'Content-Type': 'application/json' },
    body: body !== undefined ? JSON.stringify(body) : undefined,
  };
}

function buildQuery(params: Record<string, string | number | boolean | undefined | null>): string {
  const search = new URLSearchParams();
  for (const [key, value] of Object.entries(params)) {
    if (value !== undefined && value !== null && value !== '') {
      search.set(key, String(value));
    }
  }
  const qs = search.toString();
  return qs ? `?${qs}` : '';
}

function extractFilename(disposition: string | null, fallback: string): string {
  if (!disposition) return fallback;
  const match = disposition.match(/filename="?([^"]+)"?/i);
  return match?.[1] || fallback;
}

// ---------------------------------------------------------------------------
// Auth & Profile
// ---------------------------------------------------------------------------
export async function login(loginName: string, password: string): Promise<TokenResponse> {
  const res = await fetch(`${API_BASE}/auth/login`, jsonInit('POST', { login: loginName.trim(), password }));
  if (!res.ok) {
    throw new ApiError(res.status, await parseErrorMessage(res));
  }
  const data = (await res.json()) as TokenResponse;
  saveTokens(data.access_token, data.refresh_token);
  return data;
}

export async function logout(): Promise<void> {
  const { refreshToken } = getStoredTokens();
  clearTokens();
  if (!refreshToken) return;
  try {
    await fetch(`${API_BASE}/auth/logout`, jsonInit('POST', { refresh_token: refreshToken }));
  } catch {
    // ignore
  }
}

export async function forgotPassword(email: string): Promise<{ message: string }> {
  const res = await fetch(`${API_BASE}/auth/forgot-password`, jsonInit('POST', { email }));
  if (!res.ok) throw new ApiError(res.status, await parseErrorMessage(res));
  return (await res.json()) as { message: string };
}

export function fetchMe(): Promise<UserProfile> {
  return requestJson<UserProfile>('/auth/me');
}

export function changePassword(current_password: string, new_password: string): Promise<{ message: string }> {
  return requestJson<{ message: string }>('/auth/change-password', jsonInit('POST', { current_password, new_password }));
}

// ---------------------------------------------------------------------------
// Admin: Users, Roles, Permissions
// ---------------------------------------------------------------------------
export function fetchUsers(params?: { role?: string; actif?: boolean; q?: string }): Promise<UserProfile[]> {
  return requestJson<UserProfile[]>(`/users${buildQuery(params || {})}`);
}

export function createUser(payload: {
  login: string;
  email: string;
  password: string;
  role_code: string;
  id_etudiant?: number | null;
  id_parrain?: number | null;
}): Promise<UserProfile> {
  return requestJson<UserProfile>('/users', jsonInit('POST', payload));
}

export function updateUser(
  userId: number,
  payload: { email?: string; role_code?: string; actif?: boolean; unlock?: boolean },
): Promise<UserProfile> {
  return requestJson<UserProfile>(`/users/${userId}`, jsonInit('PATCH', payload));
}

export function resetUserInitialPassword(userId: number): Promise<{ message: string }> {
  return requestJson<{ message: string }>(`/users/${userId}/reset-initial-password`, { method: 'POST' });
}

export function fetchRoles(): Promise<RoleItem[]> {
  return requestJson<RoleItem[]>('/roles');
}

export function fetchPermissions(): Promise<PermissionItem[]> {
  return requestJson<PermissionItem[]>('/permissions');
}

export function updateRolePermissions(roleId: number, permission_codes: string[]): Promise<RoleItem> {
  return requestJson<RoleItem>(`/roles/${roleId}/permissions`, jsonInit('PUT', { permission_codes }));
}

// ---------------------------------------------------------------------------
// Clubs, Members, Students, ADE, Sponsors
// ---------------------------------------------------------------------------
export function fetchClubs(params?: {
  domaine?: string;
  etat?: string;
  q?: string;
  page?: number;
  limit?: number;
  sort?: string;
  order?: 'asc' | 'desc';
}): Promise<PageResponse<ClubItem>> {
  return requestJson<PageResponse<ClubItem>>(`/clubs${buildQuery({ limit: 100, sort: 'nom', order: 'asc', ...params })}`);
}

export function createClub(payload: Partial<ClubItem>): Promise<ClubItem> {
  return requestJson<ClubItem>('/clubs', jsonInit('POST', payload));
}

export function updateClub(clubId: number, payload: Partial<ClubItem>): Promise<ClubItem> {
  return requestJson<ClubItem>(`/clubs/${clubId}`, jsonInit('PATCH', payload));
}

export function fetchClubMembers(clubId: number, actifs = true): Promise<ClubMember[]> {
  return requestJson<ClubMember[]>(`/clubs/${clubId}/members${buildQuery({ actifs })}`);
}

export function addClubMember(clubId: number, payload: { id_etudiant: number; fonction?: string; date_debut?: string }): Promise<unknown> {
  return requestJson(`/clubs/${clubId}/members`, jsonInit('POST', payload));
}

export function removeClubMember(clubId: number, adhesionId: number): Promise<unknown> {
  return requestJson(`/clubs/${clubId}/members/${adhesionId}/leave`, jsonInit('PATCH', {}));
}

export function fetchStudents(params?: {
  q?: string;
  actif?: boolean;
  filiere?: string;
  annee_etude?: number;
  page?: number;
  limit?: number;
}): Promise<PageResponse<StudentItem>> {
  return requestJson<PageResponse<StudentItem>>(`/students${buildQuery({ limit: 100, sort: 'nom', order: 'asc', ...params })}`);
}

export function createStudent(payload: Partial<StudentItem>): Promise<StudentItem> {
  return requestJson<StudentItem>('/students', jsonInit('POST', payload));
}

export function updateStudent(studentId: number, payload: Partial<StudentItem>): Promise<StudentItem> {
  return requestJson<StudentItem>(`/students/${studentId}`, jsonInit('PATCH', payload));
}

export function deleteStudent(studentId: number): Promise<void> {
  return requestJson<void>(`/students/${studentId}`, { method: 'DELETE' });
}

export function reactivateStudent(studentId: number): Promise<StudentItem> {
  return requestJson<StudentItem>(`/students/${studentId}/reactivate`, { method: 'POST' });
}

export async function importStudentsCsv(file: File): Promise<ImportStudentsResult> {
  const form = new FormData();
  form.append('file', file);
  return requestJson<ImportStudentsResult>('/students/import', { method: 'POST', body: form });
}

export async function uploadStudentPhoto(studentId: number, file: File): Promise<StudentItem> {
  const form = new FormData();
  form.append('file', file);
  return requestJson<StudentItem>(`/students/${studentId}/photo`, { method: 'POST', body: form });
}

export function fetchAdes(): Promise<PageResponse<AdeItem>> {
  return requestJson<PageResponse<AdeItem>>('/ade?limit=100');
}

export function createAde(payload: { nom: string; annee_univ: string; date_debut: string; date_fin: string }): Promise<AdeItem> {
  return requestJson<AdeItem>('/ade', jsonInit('POST', payload));
}

export function fetchAdeMembers(adeId: number): Promise<AdeMember[]> {
  return requestJson<AdeMember[]>(`/ade/${adeId}/members`);
}

export function addAdeMember(adeId: number, payload: { id_etudiant: number; fonction: string; date_debut: string }): Promise<AdeMember> {
  return requestJson<AdeMember>(`/ade/${adeId}/members`, jsonInit('POST', payload));
}

export function removeAdeMember(adeId: number, studentId: number): Promise<void> {
  return requestJson<void>(`/ade/${adeId}/members/${studentId}`, { method: 'DELETE' });
}

export function fetchSponsors(q?: string): Promise<PageResponse<SponsorItem>> {
  return requestJson<PageResponse<SponsorItem>>(`/sponsors${buildQuery({ q, limit: 100 })}`);
}

export function createSponsor(payload: Partial<SponsorItem>): Promise<SponsorItem> {
  return requestJson<SponsorItem>('/sponsors', jsonInit('POST', payload));
}

export function fetchSponsorships(params?: { id_parrain?: number; id_club?: number; id_ade?: number }): Promise<SponsorshipItem[]> {
  return requestJson<SponsorshipItem[]>(`/sponsors/sponsorships${buildQuery(params || {})}`);
}

export function createSponsorship(payload: {
  id_parrain: number;
  id_club?: number | null;
  id_ade?: number | null;
  date_debut: string;
}): Promise<SponsorshipItem> {
  return requestJson<SponsorshipItem>('/sponsors/sponsorships', jsonInit('POST', payload));
}

// ---------------------------------------------------------------------------
// Mandates, History, Audit & Archive
// ---------------------------------------------------------------------------
export function fetchClubMandates(clubId: number): Promise<MandateItem[]> {
  return requestJson<MandateItem[]>(`/clubs/${clubId}/mandates`);
}

export function openClubMandate(clubId: number, payload: { date_debut: string; date_fin: string }): Promise<MandateItem> {
  return requestJson<MandateItem>(`/clubs/${clubId}/mandates`, jsonInit('POST', payload));
}

export function fetchMandateDetail(mandateId: number): Promise<MandateDetail> {
  return requestJson<MandateDetail>(`/mandates/${mandateId}`);
}

export function closeMandate(mandateId: number): Promise<MandateItem> {
  return requestJson<MandateItem>(`/mandates/${mandateId}/close`, { method: 'POST' });
}

export function assignMandateMember(mandateId: number, payload: { id_poste: number; id_etudiant: number }): Promise<unknown> {
  return requestJson(`/mandates/${mandateId}/members`, jsonInit('POST', payload));
}

export function removeMandateMember(mandateId: number, posteId: number): Promise<unknown> {
  return requestJson(`/mandates/${mandateId}/members/${posteId}`, { method: 'DELETE' });
}

export function fetchHistoryActivities(params?: { club?: number; annee?: number; type?: string }): Promise<ActivityHistoryRow[]> {
  return requestJson<ActivityHistoryRow[]>(`/history/activities${buildQuery(params || {})}`);
}

export function fetchHistoryBureaux(club?: number): Promise<BureauHistoryRow[]> {
  return requestJson<BureauHistoryRow[]>(`/history/bureaux${buildQuery({ club })}`);
}

export function fetchAuditLogs(params?: { table?: string; page?: number; limit?: number }): Promise<PageResponse<AuditLogRow>> {
  return requestJson<PageResponse<AuditLogRow>>(`/audit${buildQuery({ limit: 50, ...params })}`);
}

export function runArchive(annee: number): Promise<{ annee: number; archives_avant: number; archives_apres: number; nouvelles_archives: number }> {
  return requestJson(`/archive/run${buildQuery({ annee })}`, { method: 'POST' });
}

// ---------------------------------------------------------------------------
// Activities, Calendar, Bilans, Attendance & Files
// ---------------------------------------------------------------------------
export function fetchActivityTypes(): Promise<ActivityType[]> {
  return requestJson<ActivityType[]>('/activities/types');
}

export function fetchActivities(params?: {
  club?: number;
  etat?: string;
  type?: number;
  page?: number;
  limit?: number;
}): Promise<PageResponse<ActivityItem>> {
  return requestJson<PageResponse<ActivityItem>>(`/activities${buildQuery({ limit: 200, ...params })}`);
}

export function fetchActivityDetail(activityId: number): Promise<ActivityDetail> {
  return requestJson<ActivityDetail>(`/activities/${activityId}`);
}

export function createActivity(payload: {
  id_club: number;
  id_type: number;
  titre: string;
  description?: string;
  objectifs?: string;
  date_debut: string;
  date_fin: string;
  nb_participants_prevus: number;
  budget_prevu: number;
}): Promise<ActivityItem> {
  return requestJson<ActivityItem>('/activities', jsonInit('POST', payload));
}

export function submitActivity(activityId: number): Promise<ActivityItem> {
  return requestJson<ActivityItem>(`/activities/${activityId}/submit`, { method: 'POST' });
}

export function cancelActivity(activityId: number): Promise<ActivityItem> {
  return requestJson<ActivityItem>(`/activities/${activityId}/cancel`, { method: 'POST' });
}

export function realizeActivity(activityId: number): Promise<ActivityItem> {
  return requestJson<ActivityItem>(`/activities/${activityId}/realize`, { method: 'POST' });
}

export function closeActivity(activityId: number): Promise<ActivityItem> {
  return requestJson<ActivityItem>(`/activities/${activityId}/close`, { method: 'POST' });
}

export function addActivitySpeaker(activityId: number, payload: { nom: string; qualite?: string; organisme?: string; contact?: string }): Promise<SpeakerItem> {
  return requestJson<SpeakerItem>(`/activities/${activityId}/speakers`, jsonInit('POST', payload));
}

export function removeActivitySpeaker(activityId: number, speakerId: number): Promise<void> {
  return requestJson<void>(`/activities/${activityId}/speakers/${speakerId}`, { method: 'DELETE' });
}

export function upsertActivityReport(activityId: number, payload: Partial<BilanItem>): Promise<BilanItem> {
  return requestJson<BilanItem>(`/activities/${activityId}/report`, jsonInit('PUT', payload));
}

export function fetchActivityAttendance(activityId: number): Promise<AttendanceRow[]> {
  return requestJson<AttendanceRow[]>(`/activities/${activityId}/attendance`);
}

export function saveActivityAttendance(activityId: number, entries: Array<{ id_etudiant: number; present: boolean }>): Promise<{ id_activite: number; enregistres: number }> {
  return requestJson(`/activities/${activityId}/attendance`, jsonInit('POST', { entries }));
}

export function fetchActivityFiles(activityId: number): Promise<ActivityFileItem[]> {
  return requestJson<ActivityFileItem[]>(`/activities/${activityId}/files`);
}

export async function uploadActivityFile(activityId: number, typeFichier: 'PHOTO' | 'FICHE' | 'AUTRE', file: File): Promise<ActivityFileItem> {
  const form = new FormData();
  form.append('type_fichier', typeFichier);
  form.append('file', file);
  return requestJson<ActivityFileItem>(`/activities/${activityId}/files`, { method: 'POST', body: form });
}

export function fetchCalendarEvents(params?: { from?: string; to?: string; club?: number; etat?: string }): Promise<CalendarEvent[]> {
  return requestJson<CalendarEvent[]>(`/calendar${buildQuery(params || {})}`);
}

// ---------------------------------------------------------------------------
// Rooms, Reservations, Validation & Notifications
// ---------------------------------------------------------------------------
export function fetchBuildings(): Promise<BuildingItem[]> {
  return requestJson<BuildingItem[]>('/rooms/buildings');
}

export function createBuilding(payload: { nom: string; code?: string }): Promise<BuildingItem> {
  return requestJson<BuildingItem>('/rooms/buildings', jsonInit('POST', payload));
}

export function fetchRooms(params?: { id_batiment?: number; etat?: string; capacite_min?: number; q?: string; mois?: string }): Promise<PageResponse<RoomItem>> {
  return requestJson<PageResponse<RoomItem>>(`/rooms${buildQuery({ limit: 100, ...params })}`);
}

export function createRoom(payload: { nom: string; id_batiment: number; capacite: number; equipements: string[]; etat: 'DISPONIBLE' | 'MAINTENANCE' }): Promise<RoomItem> {
  return requestJson<RoomItem>('/rooms', jsonInit('POST', payload));
}

export function updateRoom(roomId: number, payload: { etat?: 'DISPONIBLE' | 'MAINTENANCE'; capacite?: number; nom?: string }): Promise<RoomItem> {
  return requestJson<RoomItem>(`/rooms/${roomId}`, jsonInit('PATCH', payload));
}

export function fetchRoomUnavailabilities(roomId: number): Promise<RoomUnavailability[]> {
  return requestJson<RoomUnavailability[]>(`/rooms/${roomId}/unavailabilities`);
}

export function createRoomUnavailability(roomId: number, payload: { debut: string; fin: string; motif: string }): Promise<RoomUnavailability> {
  return requestJson<RoomUnavailability>(`/rooms/${roomId}/unavailabilities`, jsonInit('POST', payload));
}

export function deleteRoomUnavailability(unavailId: number): Promise<void> {
  return requestJson<void>(`/rooms/unavailabilities/${unavailId}`, { method: 'DELETE' });
}

export function fetchAvailableRooms(from: string, to: string, capacity: number): Promise<AvailableRoom[]> {
  return requestJson<AvailableRoom[]>(`/rooms/available${buildQuery({ from, to, capacity })}`);
}

export function fetchRoomPlanning(params?: { from?: string; to?: string; id_salle?: number }): Promise<PlanningEntry[]> {
  return requestJson<PlanningEntry[]>(`/rooms/planning${buildQuery(params || {})}`);
}

export function fetchEligibleReservationActivities(): Promise<Array<{
  id_activite: number;
  titre: string;
  etat: string;
  date_debut: string;
  date_fin: string;
  nb_participants_prevus: number;
  club_nom: string;
}>> {
  return requestJson('/reservations/activities');
}

export function fetchReservations(params?: { statut?: string; id_salle?: number; limit?: number }): Promise<PageResponse<ReservationItem>> {
  return requestJson<PageResponse<ReservationItem>>(`/reservations${buildQuery({ limit: 100, ...params })}`);
}

export function createReservation(payload: { id_activite: number; id_salle: number; debut: string; fin: string }): Promise<ReservationItem> {
  return requestJson<ReservationItem>('/reservations', jsonInit('POST', payload));
}

export function acceptReservation(reservationId: number): Promise<ReservationItem> {
  return requestJson<ReservationItem>(`/reservations/${reservationId}/accept`, jsonInit('PATCH', {}));
}

export function rejectReservation(reservationId: number, motif?: string): Promise<ReservationItem> {
  return requestJson<ReservationItem>(`/reservations/${reservationId}/reject`, jsonInit('PATCH', { motif }));
}

export function cancelReservation(reservationId: number, motif?: string): Promise<ReservationItem> {
  return requestJson<ReservationItem>(`/reservations/${reservationId}/cancel`, jsonInit('PATCH', { motif }));
}

export function fetchValidationQueue(params?: { id_club?: number; etat?: string }): Promise<ValidationQueueRow[]> {
  return requestJson<ValidationQueueRow[]>(`/validation/queue${buildQuery(params || {})}`);
}

export function fetchValidationHistory(): Promise<ValidationHistoryRow[]> {
  return requestJson<ValidationHistoryRow[]>('/validation/history?limit=100');
}

export function examineActivity(activityId: number): Promise<unknown> {
  return requestJson(`/validation/${activityId}/examine`, jsonInit('POST', {}));
}

export function decideActivity(activityId: number, payload: { decision: 'VALIDEE' | 'REFUSEE' | 'MODIFICATION'; commentaire?: string }): Promise<unknown> {
  return requestJson(`/validation/${activityId}/decision`, jsonInit('POST', payload));
}

export function fetchNotifications(non_lues = false): Promise<NotificationsResponse> {
  return requestJson<NotificationsResponse>(`/notifications${buildQuery({ non_lues, limit: 30 })}`);
}

export function markNotificationRead(notificationId: number): Promise<unknown> {
  return requestJson(`/notifications/${notificationId}/read`, { method: 'PATCH' });
}

export function markAllNotificationsRead(userId: number): Promise<{ updated: number }> {
  return requestJson('/notifications/read-all', jsonInit('PATCH', { id_utilisateur: userId }));
}

// ---------------------------------------------------------------------------
// Dashboard & Documents
// ---------------------------------------------------------------------------
export function fetchDashboardKpi(annee?: string): Promise<DashboardKpi> {
  return requestJson<DashboardKpi>(`/dashboard/kpi${buildQuery({ annee })}`);
}

export function fetchDashboardByClub(annee?: string): Promise<ClubStatRow[]> {
  return requestJson<ClubStatRow[]>(`/dashboard/by-club${buildQuery({ annee })}`);
}

export function fetchDashboardMonthly(annee?: string): Promise<MonthlyStatRow[]> {
  return requestJson<MonthlyStatRow[]>(`/dashboard/monthly${buildQuery({ annee })}`);
}

export function fetchDashboardBudget(annee?: string): Promise<BudgetRow[]> {
  return requestJson<BudgetRow[]>(`/dashboard/budget${buildQuery({ annee })}`);
}

export function fetchDashboardRooms(mois?: string): Promise<RoomOccupancyRow[]> {
  return requestJson<RoomOccupancyRow[]>(`/dashboard/rooms${buildQuery({ mois })}`);
}

export function refreshDashboardStats(): Promise<{ status: string }> {
  return requestJson<{ status: string }>('/dashboard/refresh', { method: 'POST' });
}

export async function downloadDashboardCsv(annee?: string): Promise<void> {
  const res = await authorizedFetch(`/dashboard/export.csv${buildQuery({ annee })}`);
  const blob = await res.blob();
  const filename = extractFilename(
    res.headers.get('Content-Disposition'),
    annee ? `statistiques_clubs_${annee}.csv` : 'statistiques_clubs.csv',
  );
  triggerBlobDownload(blob, filename);
}

export function fetchGeneratedDocuments(filters: {
  type?: string;
  id_activite?: number;
  id_club?: number;
  limit?: number;
}): Promise<GeneratedDocument[]> {
  return requestJson<GeneratedDocument[]>(`/documents${buildQuery(filters)}`);
}

export async function fetchPdfDocument(path: string, fallbackFilename: string): Promise<PdfPayload> {
  const res = await authorizedFetch(path);
  const blob = await res.blob();
  const reference = res.headers.get('X-Document-Reference') || 'PDF';
  const filename = extractFilename(res.headers.get('Content-Disposition'), fallbackFilename);
  const url = URL.createObjectURL(blob);
  return { blob, url, filename, reference };
}

export function triggerBlobDownload(blob: Blob, filename: string): void {
  const url = URL.createObjectURL(blob);
  const anchor = document.createElement('a');
  anchor.href = url;
  anchor.download = filename;
  document.body.appendChild(anchor);
  anchor.click();
  anchor.remove();
  setTimeout(() => URL.revokeObjectURL(url), 1000);
}

export function printPdfBlobUrl(blobUrl: string): void {
  const iframe = document.createElement('iframe');
  iframe.style.position = 'fixed';
  iframe.style.right = '0';
  iframe.style.bottom = '0';
  iframe.style.width = '0';
  iframe.style.height = '0';
  iframe.style.border = '0';
  iframe.src = blobUrl;
  iframe.onload = () => {
    try {
      iframe.contentWindow?.focus();
      iframe.contentWindow?.print();
    } catch {
      window.open(blobUrl, '_blank', 'noopener');
    }
    setTimeout(() => iframe.remove(), 60_000);
  };
  document.body.appendChild(iframe);
}
