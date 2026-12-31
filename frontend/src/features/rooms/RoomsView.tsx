import { useCallback, useEffect, useState, type FormEvent } from 'react';
import { AlertCircle, AlertTriangle, Check, Plus, Trash2, X } from 'lucide-react';
import { Modal } from '../../components/Modal';
import { StatusBadge } from '../../components/StatusBadge';
import {
  acceptReservation,
  ApiError,
  cancelReservation,
  createBuilding,
  createReservation,
  createRoom,
  createRoomUnavailability,
  deleteRoomUnavailability,
  fetchAvailableRooms,
  fetchBuildings,
  fetchEligibleReservationActivities,
  fetchReservations,
  fetchRoomPlanning,
  fetchRooms,
  fetchRoomUnavailabilities,
  rejectReservation,
  updateRoom,
} from '../../lib/api';
import { formatDateTime, formatEquipmentLabel, formatPercent } from '../../lib/format';
import type {
  AvailableRoom,
  BuildingItem,
  PlanningEntry,
  ReservationItem,
  RoomItem,
  RoomUnavailability,
  UserProfile,
} from '../../types/api';

type RoomsTab = 'catalogue' | 'reservations' | 'planning';

interface RoomsViewProps {
  user: UserProfile;
}

export function RoomsView({ user }: RoomsViewProps) {
  const perms = new Set(user.permissions);
  const canManageRooms = perms.has('SALLE_GERER');
  const canRequestReservation = perms.has('RESERVATION_DEMANDER');
  const canTreatReservation = perms.has('RESERVATION_TRAITER');

  const [tab, setTab] = useState<RoomsTab>('catalogue');
  const [rooms, setRooms] = useState<RoomItem[]>([]);
  const [buildings, setBuildings] = useState<BuildingItem[]>([]);
  const [reservations, setReservations] = useState<ReservationItem[]>([]);
  const [planning, setPlanning] = useState<PlanningEntry[]>([]);
  const [eligibleActs, setEligibleActs] = useState<
    Array<{ id_activite: number; titre: string; date_debut: string; date_fin: string; nb_participants_prevus: number; club_nom: string }>
  >([]);

  const [filterBuilding, setFilterBuilding] = useState('');
  const [filterResStatus, setFilterResStatus] = useState('');
  const [planningRoomId, setPlanningRoomId] = useState('');

  const [error, setError] = useState<string | null>(null);
  const [notice, setNotice] = useState<string | null>(null);
  const [saving, setSaving] = useState(false);

  // Modals
  const [roomModal, setRoomModal] = useState(false);
  const [roomForm, setRoomForm] = useState({
    nom: '',
    id_batiment: '' as number | '',
    capacite: 40,
    equipements: 'Vidéoprojecteur, Tableau',
    etat: 'DISPONIBLE' as 'DISPONIBLE' | 'MAINTENANCE',
  });

  const [buildingModal, setBuildingModal] = useState(false);
  const [buildingForm, setBuildingForm] = useState({ nom: '', code: '' });

  const [unavailRoom, setUnavailRoom] = useState<RoomItem | null>(null);
  const [unavails, setUnavails] = useState<RoomUnavailability[]>([]);
  const [unavailForm, setUnavailForm] = useState({
    debut: '2026-06-01T08:00',
    fin: '2026-06-01T18:00',
    motif: '',
  });

  const [resModal, setResModal] = useState(false);
  const [resForm, setResForm] = useState({
    id_activite: '' as number | '',
    id_salle: '' as number | '',
    debut: '2026-05-20T14:00',
    fin: '2026-05-20T17:00',
  });
  const [availableSuggestions, setAvailableSuggestions] = useState<AvailableRoom[]>([]);

  const [rejectTarget, setRejectTarget] = useState<ReservationItem | null>(null);
  const [rejectReason, setRejectReason] = useState('');

  const loadAll = useCallback(async () => {
    setError(null);
    try {
      const [roomsRes, bldRes, resList, planRes, actsRes] = await Promise.all([
        fetchRooms({ id_batiment: filterBuilding ? Number(filterBuilding) : undefined }),
        fetchBuildings(),
        fetchReservations({ statut: filterResStatus || undefined, limit: 100 }),
        fetchRoomPlanning({ id_salle: planningRoomId ? Number(planningRoomId) : undefined }),
        fetchEligibleReservationActivities(),
      ]);
      setRooms(roomsRes.items);
      setBuildings(bldRes);
      setReservations(resList.items);
      setPlanning(planRes);
      setEligibleActs(actsRes);
      if (bldRes.length && !roomForm.id_batiment) {
        setRoomForm((prev) => ({ ...prev, id_batiment: bldRes[0].id_batiment }));
      }
    } catch (err) {
      setError(err instanceof ApiError ? err.message : 'Erreur lors du chargement des salles.');
    }
  }, [filterBuilding, filterResStatus, planningRoomId]);

  useEffect(() => {
    void loadAll();
  }, [loadAll]);

  async function handleCreateRoom(e: FormEvent) {
    e.preventDefault();
    if (!roomForm.id_batiment) return;
    setSaving(true);
    setError(null);
    try {
      await createRoom({
        nom: roomForm.nom.trim(),
        id_batiment: Number(roomForm.id_batiment),
        capacite: Number(roomForm.capacite),
        equipements: roomForm.equipements
          .split(',')
          .map((s) => s.trim())
          .filter(Boolean),
        etat: roomForm.etat,
      });
      setRoomModal(false);
      setRoomForm({ ...roomForm, nom: '' });
      await loadAll();
    } catch (err) {
      setError(err instanceof ApiError ? err.message : 'Création de salle impossible.');
    } finally {
      setSaving(false);
    }
  }

  async function handleToggleRoomState(room: RoomItem) {
    setError(null);
    try {
      await updateRoom(room.id_salle, {
        etat: room.etat === 'DISPONIBLE' ? 'MAINTENANCE' : 'DISPONIBLE',
      });
      await loadAll();
    } catch (err) {
      setError(err instanceof ApiError ? err.message : 'Changement d’état refusé.');
    }
  }

  async function handleCreateBuilding(e: FormEvent) {
    e.preventDefault();
    setSaving(true);
    setError(null);
    try {
      await createBuilding({
        nom: buildingForm.nom.trim(),
        code: buildingForm.code.trim() || undefined,
      });
      setBuildingModal(false);
      setBuildingForm({ nom: '', code: '' });
      await loadAll();
    } catch (err) {
      setError(err instanceof ApiError ? err.message : 'Création du bâtiment impossible.');
    } finally {
      setSaving(false);
    }
  }

  async function openUnavailabilities(room: RoomItem) {
    setUnavailRoom(room);
    try {
      setUnavails(await fetchRoomUnavailabilities(room.id_salle));
    } catch {
      setUnavails([]);
    }
  }

  async function handleCreateUnavailability(e: FormEvent) {
    e.preventDefault();
    if (!unavailRoom) return;
    setSaving(true);
    setError(null);
    try {
      await createRoomUnavailability(unavailRoom.id_salle, unavailForm);
      setUnavailForm({ ...unavailForm, motif: '' });
      setUnavails(await fetchRoomUnavailabilities(unavailRoom.id_salle));
      await loadAll();
    } catch (err) {
      setError(err instanceof ApiError ? err.message : 'Enregistrement refusé.');
    } finally {
      setSaving(false);
    }
  }

  async function handleDeleteUnavailability(id: number) {
    if (!unavailRoom) return;
    try {
      await deleteRoomUnavailability(id);
      setUnavails(await fetchRoomUnavailabilities(unavailRoom.id_salle));
      await loadAll();
    } catch (err) {
      setError(err instanceof ApiError ? err.message : 'Suppression impossible.');
    }
  }

  async function checkAvailability() {
    const act = eligibleActs.find((a) => a.id_activite === Number(resForm.id_activite));
    const minCap = act?.nb_participants_prevus ?? 1;
    try {
      const free = await fetchAvailableRooms(resForm.debut, resForm.fin, minCap);
      setAvailableSuggestions(free);
      if (free.length && !resForm.id_salle) {
        setResForm((prev) => ({ ...prev, id_salle: free[0].id_salle }));
      }
    } catch (err) {
      setError(err instanceof ApiError ? err.message : 'Vérification impossible.');
    }
  }

  async function handleCreateReservation(e: FormEvent) {
    e.preventDefault();
    if (!resForm.id_activite || !resForm.id_salle) return;
    setSaving(true);
    setError(null);
    setNotice(null);
    try {
      await createReservation({
        id_activite: Number(resForm.id_activite),
        id_salle: Number(resForm.id_salle),
        debut: resForm.debut,
        fin: resForm.fin,
      });
      setResModal(false);
      setNotice('Demande de réservation enregistrée');
      await loadAll();
    } catch (err) {
      setError(err instanceof ApiError ? err.message : 'Demande de réservation refusée.');
    } finally {
      setSaving(false);
    }
  }

  async function handleAccept(resId: number) {
    setError(null);
    setNotice(null);
    try {
      await acceptReservation(resId);
      setNotice('Réservation acceptée');
      await loadAll();
    } catch (err) {
      setError(err instanceof ApiError ? err.message : 'Acceptation impossible (conflit détecté).');
    }
  }

  async function handleRejectSubmit(e: FormEvent) {
    e.preventDefault();
    if (!rejectTarget) return;
    setSaving(true);
    setError(null);
    try {
      await rejectReservation(rejectTarget.id_reservation, rejectReason.trim() || undefined);
      setRejectTarget(null);
      setRejectReason('');
      setNotice('Réservation refusée');
      await loadAll();
    } catch (err) {
      setError(err instanceof ApiError ? err.message : 'Refus impossible.');
    } finally {
      setSaving(false);
    }
  }

  async function handleCancel(resId: number) {
    setError(null);
    try {
      await cancelReservation(resId);
      setNotice('Réservation annulée et salle libérée');
      await loadAll();
    } catch (err) {
      setError(err instanceof ApiError ? err.message : 'Annulation impossible.');
    }
  }

  return (
    <div className="space-y-6 view-enter">
      <div className="flex flex-wrap items-center justify-between gap-3">
        <div className="inline-flex rounded-lg border border-[#111827]/10 bg-white p-1 gap-1">
          {(
            [
              { id: 'catalogue', label: `Salles (${rooms.length})` },
              { id: 'reservations', label: `Réservations (${reservations.length})` },
              { id: 'planning', label: 'Planning' },
            ] as Array<{ id: RoomsTab; label: string }>
          ).map((item) => (
            <button
              key={item.id}
              type="button"
              onClick={() => setTab(item.id)}
              className={[
                'h-8 px-3.5 rounded-md text-[13px] cursor-pointer transition-colors duration-150',
                tab === item.id ? 'bg-[#edf1f6] text-[#111827] font-medium' : 'text-[#6b7487] hover:text-[#111827]',
              ].join(' ')}
            >
              {item.label}
            </button>
          ))}
        </div>

        <div className="flex flex-wrap items-center gap-2">
          {canManageRooms && (
            <>
              <button type="button" onClick={() => setBuildingModal(true)} className="btn-secondary">
                Nouveau bâtiment
              </button>
              <button type="button" onClick={() => setRoomModal(true)} className="btn-secondary">
                <Plus size={15} strokeWidth={1.5} />
                <span>Nouvelle salle</span>
              </button>
            </>
          )}
          {canRequestReservation && (
            <button
              type="button"
              onClick={() => {
                const firstAct = eligibleActs[0];
                setResForm({
                  id_activite: firstAct?.id_activite ?? '',
                  id_salle: rooms[0]?.id_salle ?? '',
                  debut: firstAct ? firstAct.date_debut.slice(0, 16) : '2026-05-20T14:00',
                  fin: firstAct ? firstAct.date_fin.slice(0, 16) : '2026-05-20T17:00',
                });
                setAvailableSuggestions([]);
                setResModal(true);
              }}
              className="btn-primary"
            >
              <Plus size={15} strokeWidth={1.5} />
              <span>Demander une salle</span>
            </button>
          )}
        </div>
      </div>

      {error && (
        <div role="alert" className="rounded-xl border border-[#dc2626]/20 bg-[#dc2626]/5 px-4 py-3 flex items-start gap-2.5 text-[13px] text-[#dc2626]">
          <AlertCircle size={16} strokeWidth={1.5} className="shrink-0 mt-0.5" />
          <span>{error}</span>
        </div>
      )}
      {notice && (
        <div className="rounded-xl border border-[#16a34a]/25 bg-[#16a34a]/5 px-4 py-3 text-[13px] text-[#16a34a]">
          {notice}
        </div>
      )}

      {tab === 'catalogue' && (
        <div className="space-y-4">
          <div className="flex flex-wrap items-center gap-2">
            <select value={filterBuilding} onChange={(e) => setFilterBuilding(e.target.value)} className="control-input">
              <option value="">Tous les bâtiments</option>
              {buildings.map((b) => (
                <option key={b.id_batiment} value={b.id_batiment}>
                  {b.nom} ({b.nb_salles})
                </option>
              ))}
            </select>
          </div>

          <div className="grid grid-cols-1 md:grid-cols-2 xl:grid-cols-3 gap-4">
            {rooms.map((room) => (
              <div key={room.id_salle} className="surface-card p-5 flex flex-col justify-between gap-4">
                <div className="space-y-2">
                  <div className="flex items-start justify-between gap-3">
                    <div>
                      <h2 className="text-[15px] font-medium text-[#111827]">{room.nom}</h2>
                      <p className="text-[12px] text-[#6b7487]">{room.batiment_nom}</p>
                    </div>
                    <StatusBadge status={room.etat} />
                  </div>
                  <div className="flex flex-wrap items-center gap-x-2 gap-y-0.5 text-[12px] text-[#4b5565] font-mono-tabular">
                    <span>{room.capacite} places</span>
                    <span className="text-[#6b7487]" aria-hidden="true">·</span>
                    <span>Occupation : {formatPercent(room.taux_occupation_pct)}</span>
                  </div>
                  {Array.isArray(room.equipements) && room.equipements.length > 0 && (
                    <div className="flex flex-wrap gap-1 pt-1">
                      {room.equipements.map((eq, i) => (
                        <span key={i} className="px-2 py-0.5 rounded bg-[#eceff4] text-[11px] text-[#4b5565]">
                          {formatEquipmentLabel(eq)}
                        </span>
                      ))}
                    </div>
                  )}
                </div>

                {canManageRooms && (
                  <div className="pt-3 border-t border-[#111827]/6 flex flex-wrap items-center justify-between gap-2">
                    <button type="button" onClick={() => void openUnavailabilities(room)} className="btn-compact whitespace-nowrap">
                      Indisponibilités ({room.nb_indisponibilites})
                    </button>
                    <button
                      type="button"
                      onClick={() => void handleToggleRoomState(room)}
                      className="btn-compact whitespace-nowrap"
                      title={room.etat === 'DISPONIBLE' ? 'Mettre en maintenance' : 'Rendre disponible'}
                    >
                      {room.etat === 'DISPONIBLE' ? 'Maintenance' : 'Rendre disponible'}
                    </button>
                  </div>
                )}
              </div>
            ))}
          </div>
        </div>
      )}

      {tab === 'reservations' && (
        <section className="surface-card overflow-hidden">
          <div className="px-4 py-3 border-b border-[#111827]/8 flex flex-wrap items-center justify-between gap-2">
            <h2 className="text-[15px] font-medium text-[#111827]">Demandes et réservations</h2>
            <select
              value={filterResStatus}
              onChange={(e) => setFilterResStatus(e.target.value)}
              className="control-input h-8 text-[13px]"
            >
              <option value="">Tous les statuts</option>
              <option value="EN_ATTENTE">En attente</option>
              <option value="ACCEPTEE">Acceptées</option>
              <option value="REFUSEE">Refusées</option>
              <option value="ANNULEE">Annulées</option>
            </select>
          </div>

          {reservations.length === 0 ? (
            <div className="py-10 text-center text-[13px] text-[#6b7487]">Aucune réservation trouvée</div>
          ) : (
            <div className="overflow-x-auto">
              <table className="w-full border-collapse text-left">
                <thead>
                  <tr className="border-b border-[#111827]/8 text-[12px] text-[#6b7487]">
                    <th className="py-2.5 pl-4 pr-3 font-medium">Activité</th>
                    <th className="py-2.5 px-3 font-medium">Salle</th>
                    <th className="py-2.5 px-3 font-medium">Créneau</th>
                    <th className="py-2.5 px-3 font-medium">Statut</th>
                    <th className="py-2.5 pl-3 pr-4 font-medium text-right">Actions</th>
                  </tr>
                </thead>
                <tbody className="divide-y divide-[#111827]/6 text-[13px]">
                  {reservations.map((r) => (
                    <tr key={r.id_reservation} className="hover:bg-[#f5f7fa]">
                      <td className="py-2.5 pl-4 pr-3">
                        <p className="font-medium text-[#111827]">{r.activite_titre}</p>
                        <p className="text-[12px] text-[#6b7487]">
                          {r.club_nom} · {r.nb_participants_prevus} pers.
                        </p>
                        {(r.en_conflit || r.capacite_insuffisante || r.has_indisponibilite) && (
                          <div className="flex flex-wrap gap-2 mt-1 text-[11px] text-[#dc2626]">
                            {r.en_conflit && (
                              <span className="inline-flex items-center gap-1">
                                <AlertTriangle size={12} strokeWidth={1.5} /> Conflit de créneau
                              </span>
                            )}
                            {r.capacite_insuffisante && <span>Capacité insuffisante</span>}
                            {r.has_indisponibilite && <span>Salle indisponible</span>}
                          </div>
                        )}
                      </td>
                      <td className="py-2.5 px-3">
                        <p className="text-[#111827]">{r.salle_nom}</p>
                        <p className="text-[12px] text-[#6b7487]">{r.batiment_nom} ({r.salle_capacite} pl.)</p>
                      </td>
                      <td className="py-2.5 px-3 font-mono-tabular text-[12px] text-[#4b5565] whitespace-nowrap">
                        <p>{formatDateTime(r.debut)}</p>
                        <p className="text-[#6b7487]">→ {formatDateTime(r.fin)}</p>
                      </td>
                      <td className="py-2.5 px-3">
                        <StatusBadge status={r.statut} />
                        {r.motif_refus && <p className="text-[11px] text-[#6b7487] mt-0.5 max-w-[200px] truncate">{r.motif_refus}</p>}
                      </td>
                      <td className="py-2.5 pl-3 pr-4 text-right whitespace-nowrap">
                        <div className="inline-flex items-center gap-1.5">
                          {canTreatReservation && r.statut === 'EN_ATTENTE' && (
                            <>
                              <button type="button" onClick={() => void handleAccept(r.id_reservation)} className="btn-compact text-[#16a34a]">
                                <Check size={14} strokeWidth={1.5} />
                                <span>Accepter</span>
                              </button>
                              <button type="button" onClick={() => setRejectTarget(r)} className="btn-compact text-[#dc2626]">
                                <X size={14} strokeWidth={1.5} />
                                <span>Refuser</span>
                              </button>
                            </>
                          )}
                          {(canTreatReservation || canRequestReservation) &&
                            (r.statut === 'EN_ATTENTE' || r.statut === 'ACCEPTEE') && (
                              <button type="button" onClick={() => void handleCancel(r.id_reservation)} className="btn-compact">
                                Annuler
                              </button>
                            )}
                        </div>
                      </td>
                    </tr>
                  ))}
                </tbody>
              </table>
            </div>
          )}
        </section>
      )}

      {tab === 'planning' && (
        <section className="surface-card overflow-hidden">
          <div className="px-4 py-3 border-b border-[#111827]/8 flex flex-wrap items-center justify-between gap-2">
            <h2 className="text-[15px] font-medium text-[#111827]">Planning d&apos;occupation</h2>
            <select value={planningRoomId} onChange={(e) => setPlanningRoomId(e.target.value)} className="control-input h-8 text-[13px]">
              <option value="">Toutes les salles</option>
              {rooms.map((r) => (
                <option key={r.id_salle} value={r.id_salle}>{r.nom}</option>
              ))}
            </select>
          </div>
          {planning.length === 0 ? (
            <div className="py-10 text-center text-[13px] text-[#6b7487]">Aucun créneau occupé</div>
          ) : (
            <div className="divide-y divide-[#111827]/6">
              {planning.slice(0, 80).map((item, idx) => (
                <div key={idx} className="px-5 py-3 flex flex-wrap items-center justify-between gap-3 text-[13px]">
                  <div>
                    <p className="font-medium text-[#111827]">
                      {item.activite_titre || item.motif || 'Créneau bloqué'}
                    </p>
                    <p className="text-[12px] text-[#6b7487]">
                      {item.salle_nom} ({item.batiment_nom}){item.club_nom ? ` · ${item.club_nom}` : ''}
                    </p>
                  </div>
                  <div className="flex items-center gap-3">
                    <span className="font-mono-tabular text-[12px] text-[#4b5565]">
                      {formatDateTime(item.debut)} → {formatDateTime(item.fin)}
                    </span>
                    <StatusBadge status={item.statut} />
                  </div>
                </div>
              ))}
            </div>
          )}
        </section>
      )}

      {/* Modals */}
      <Modal open={roomModal} title="Ajouter une salle" onClose={() => setRoomModal(false)}>
        <form onSubmit={handleCreateRoom} className="space-y-4">
          <div className="space-y-1">
            <label className="block text-[13px] font-medium text-[#111827]">Nom de la salle</label>
            <input required value={roomForm.nom} onChange={(e) => setRoomForm({ ...roomForm, nom: e.target.value })} className="control-input w-full" />
          </div>
          <div className="grid grid-cols-2 gap-3">
            <div className="space-y-1">
              <label className="block text-[13px] font-medium text-[#111827]">Bâtiment</label>
              <select required value={roomForm.id_batiment} onChange={(e) => setRoomForm({ ...roomForm, id_batiment: Number(e.target.value) })} className="control-input w-full">
                {buildings.map((b) => (
                  <option key={b.id_batiment} value={b.id_batiment}>{b.nom}</option>
                ))}
              </select>
            </div>
            <div className="space-y-1">
              <label className="block text-[13px] font-medium text-[#111827]">Capacité</label>
              <input type="number" min={1} required value={roomForm.capacite} onChange={(e) => setRoomForm({ ...roomForm, capacite: Number(e.target.value) })} className="control-input w-full font-mono-tabular" />
            </div>
          </div>
          <div className="space-y-1">
            <label className="block text-[13px] font-medium text-[#111827]">Équipements (séparés par des virgules)</label>
            <input value={roomForm.equipements} onChange={(e) => setRoomForm({ ...roomForm, equipements: e.target.value })} className="control-input w-full" />
          </div>
          <div className="flex justify-end gap-2 pt-2">
            <button type="button" onClick={() => setRoomModal(false)} className="btn-secondary">Annuler</button>
            <button type="submit" disabled={saving} className="btn-primary">Créer</button>
          </div>
        </form>
      </Modal>

      <Modal open={buildingModal} title="Ajouter un bâtiment" onClose={() => setBuildingModal(false)}>
        <form onSubmit={handleCreateBuilding} className="space-y-4">
          <div className="space-y-1">
            <label className="block text-[13px] font-medium text-[#111827]">Nom</label>
            <input required value={buildingForm.nom} onChange={(e) => setBuildingForm({ ...buildingForm, nom: e.target.value })} className="control-input w-full" />
          </div>
          <div className="space-y-1">
            <label className="block text-[13px] font-medium text-[#111827]">Code</label>
            <input value={buildingForm.code} onChange={(e) => setBuildingForm({ ...buildingForm, code: e.target.value })} className="control-input w-full font-mono-tabular" />
          </div>
          <div className="flex justify-end gap-2 pt-2">
            <button type="button" onClick={() => setBuildingModal(false)} className="btn-secondary">Annuler</button>
            <button type="submit" disabled={saving} className="btn-primary">Créer</button>
          </div>
        </form>
      </Modal>

      <Modal open={unavailRoom !== null} title={`Indisponibilités — ${unavailRoom?.nom || ''}`} onClose={() => setUnavailRoom(null)} wide>
        <div className="space-y-4">
          <form onSubmit={handleCreateUnavailability} className="grid grid-cols-1 sm:grid-cols-3 gap-2">
            <input type="datetime-local" required value={unavailForm.debut} onChange={(e) => setUnavailForm({ ...unavailForm, debut: e.target.value })} className="control-input font-mono-tabular text-[12px]" />
            <input type="datetime-local" required value={unavailForm.fin} onChange={(e) => setUnavailForm({ ...unavailForm, fin: e.target.value })} className="control-input font-mono-tabular text-[12px]" />
            <input required placeholder="Motif (travaux, examens...)" value={unavailForm.motif} onChange={(e) => setUnavailForm({ ...unavailForm, motif: e.target.value })} className="control-input" />
            <div className="sm:col-span-3 flex justify-end">
              <button type="submit" disabled={saving} className="btn-primary">Ajouter l&apos;indisponibilité</button>
            </div>
          </form>

          {unavails.length === 0 ? (
            <p className="text-[13px] text-[#6b7487] text-center py-4">Aucune indisponibilité déclarée</p>
          ) : (
            <ul className="divide-y divide-[#111827]/6 border border-[#111827]/8 rounded-xl">
              {unavails.map((u) => (
                <li key={u.id_indisponibilite} className="px-4 py-2.5 flex items-center justify-between gap-2 text-[13px]">
                  <div>
                    <p className="font-medium text-[#111827]">{u.motif}</p>
                    <p className="text-[12px] text-[#6b7487] font-mono-tabular">
                      {formatDateTime(u.debut)} → {formatDateTime(u.fin)}
                    </p>
                  </div>
                  <button type="button" onClick={() => void handleDeleteUnavailability(u.id_indisponibilite)} className="btn-compact text-[#dc2626]">
                    <Trash2 size={14} strokeWidth={1.5} />
                  </button>
                </li>
              ))}
            </ul>
          )}
        </div>
      </Modal>

      <Modal open={resModal} title="Demander une réservation de salle" onClose={() => setResModal(false)} wide>
        <form onSubmit={handleCreateReservation} className="space-y-4">
          <div className="space-y-1">
            <label className="block text-[13px] font-medium text-[#111827]">Activité</label>
            <select
              required
              value={resForm.id_activite}
              onChange={(e) => {
                const id = Number(e.target.value);
                const act = eligibleActs.find((a) => a.id_activite === id);
                setResForm({
                  ...resForm,
                  id_activite: id,
                  debut: act ? act.date_debut.slice(0, 16) : resForm.debut,
                  fin: act ? act.date_fin.slice(0, 16) : resForm.fin,
                });
              }}
              className="control-input w-full"
            >
              {eligibleActs.map((a) => (
                <option key={a.id_activite} value={a.id_activite}>
                  {a.titre} — {a.club_nom} ({a.nb_participants_prevus} pers.)
                </option>
              ))}
            </select>
          </div>
          <div className="grid grid-cols-1 sm:grid-cols-2 gap-3">
            <div className="space-y-1">
              <label className="block text-[13px] font-medium text-[#111827]">Début</label>
              <input type="datetime-local" required value={resForm.debut} onChange={(e) => setResForm({ ...resForm, debut: e.target.value })} className="control-input w-full font-mono-tabular" />
            </div>
            <div className="space-y-1">
              <label className="block text-[13px] font-medium text-[#111827]">Fin</label>
              <input type="datetime-local" required value={resForm.fin} onChange={(e) => setResForm({ ...resForm, fin: e.target.value })} className="control-input w-full font-mono-tabular" />
            </div>
          </div>

          <div className="flex items-center justify-between gap-2">
            <span className="text-[12px] text-[#6b7487]">
              {availableSuggestions.length > 0
                ? `${availableSuggestions.length} salle(s) libre(s) trouvée(s) pour ce créneau`
                : 'Vérifiez les salles disponibles avant de soumettre'}
            </span>
            <button type="button" onClick={() => void checkAvailability()} className="btn-secondary">
              Suggérer les salles libres
            </button>
          </div>

          <div className="space-y-1">
            <label className="block text-[13px] font-medium text-[#111827]">Salle</label>
            <select required value={resForm.id_salle} onChange={(e) => setResForm({ ...resForm, id_salle: Number(e.target.value) })} className="control-input w-full">
              {(availableSuggestions.length > 0 ? availableSuggestions : rooms).map((s) => (
                <option key={s.id_salle} value={s.id_salle}>
                  {'salle_nom' in s && s.salle_nom ? s.salle_nom : s.nom} — {s.batiment_nom} ({s.capacite} places)
                </option>
              ))}
            </select>
          </div>

          <div className="flex justify-end gap-2 pt-2">
            <button type="button" onClick={() => setResModal(false)} className="btn-secondary">Annuler</button>
            <button type="submit" disabled={saving} className="btn-primary">Envoyer la demande</button>
          </div>
        </form>
      </Modal>

      <Modal open={rejectTarget !== null} title="Refuser la réservation" onClose={() => setRejectTarget(null)}>
        <form onSubmit={handleRejectSubmit} className="space-y-4">
          <p className="text-[13px] text-[#4b5565]">
            {rejectTarget?.activite_titre} — {rejectTarget?.salle_nom}
          </p>
          <div className="space-y-1">
            <label className="block text-[13px] font-medium text-[#111827]">Motif du refus</label>
            <textarea rows={3} value={rejectReason} onChange={(e) => setRejectReason(e.target.value)} className="control-textarea w-full" placeholder="Précisez la raison du refus" />
          </div>
          <div className="flex justify-end gap-2">
            <button type="button" onClick={() => setRejectTarget(null)} className="btn-secondary">Annuler</button>
            <button type="submit" disabled={saving} className="btn-danger">Confirmer le refus</button>
          </div>
        </form>
      </Modal>
    </div>
  );
}
