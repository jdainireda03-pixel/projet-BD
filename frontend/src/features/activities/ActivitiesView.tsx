import { useCallback, useEffect, useState, type ChangeEvent, type FormEvent } from 'react';
import {
  AlertCircle,
  ArrowLeft,
  Check,
  Paperclip,
  Plus,
  Send,
  Trash2,
  Upload,
  XCircle,
} from 'lucide-react';
import { Modal } from '../../components/Modal';
import { StatusBadge } from '../../components/StatusBadge';
import {
  addActivitySpeaker,
  ApiError,
  cancelActivity,
  closeActivity,
  createActivity,
  fetchActivities,
  fetchActivityAttendance,
  fetchActivityDetail,
  fetchActivityFiles,
  fetchActivityTypes,
  fetchClubMembers,
  fetchClubs,
  realizeActivity,
  removeActivitySpeaker,
  saveActivityAttendance,
  submitActivity,
  uploadActivityFile,
  upsertActivityReport,
} from '../../lib/api';
import {
  formatDateTime,
  formatMad,
  formatShortDate,
  resolveUploadUrl,
  STATUS_LABELS,
} from '../../lib/format';
import type {
  ActivityDetail,
  ActivityFileItem,
  ActivityItem,
  ActivityType,
  ClubItem,
  UserProfile,
} from '../../types/api';
import { ActivityDocumentActions } from '../documents/DocumentActionButtons';

type DetailTab = 'details' | 'bilan' | 'presences' | 'fichiers';

interface ActivitiesViewProps {
  user: UserProfile;
  initialActivityId?: number | null;
  onConsumedInitialActivity?: () => void;
}

const ALL_STATES = [
  'BROUILLON',
  'SOUMISE',
  'EN_EXAMEN',
  'VALIDEE',
  'REALISEE',
  'CLOTUREE',
  'REFUSEE',
  'ANNULEE',
  'ARCHIVEE',
];

export function ActivitiesView({
  user,
  initialActivityId,
  onConsumedInitialActivity,
}: ActivitiesViewProps) {
  const perms = new Set(user.permissions);
  const canCreate = perms.has('ACTIVITE_CREER');
  const canSubmit = perms.has('ACTIVITE_SOUMETTRE');
  const canBilan = perms.has('ACTIVITE_BILAN');
  const canValidate = perms.has('ACTIVITE_VALIDER');
  const isStudent = user.role_code === 'ETUDIANT';

  const [activities, setActivities] = useState<ActivityItem[]>([]);
  const [clubs, setClubs] = useState<ClubItem[]>([]);
  const [types, setTypes] = useState<ActivityType[]>([]);
  const [filterClub, setFilterClub] = useState<string>('');
  const [filterState, setFilterState] = useState<string>('');
  const [loading, setLoading] = useState(true);
  const [error, setError] = useState<string | null>(null);
  const [notice, setNotice] = useState<string | null>(null);

  const [detail, setDetail] = useState<ActivityDetail | null>(null);
  const [detailTab, setDetailTab] = useState<DetailTab>('details');
  const [files, setFiles] = useState<ActivityFileItem[]>([]);
  const [attendanceMap, setAttendanceMap] = useState<
    Array<{ id_etudiant: number; nom: string; prenom: string; cne_massar: string; filiere: string; present: boolean }>
  >([]);

  const [createOpen, setCreateOpen] = useState(false);
  const [createForm, setCreateForm] = useState({
    id_club: '' as number | '',
    id_type: '' as number | '',
    titre: '',
    description: '',
    objectifs: '',
    date_debut: '2026-05-15T14:00',
    date_fin: '2026-05-15T17:00',
    nb_participants_prevus: 40,
    budget_prevu: 1000,
  });

  const [speakerForm, setSpeakerForm] = useState({
    nom: '',
    qualite: '',
    organisme: '',
    contact: '',
  });

  const [bilanForm, setBilanForm] = useState({
    nb_participants_reels: '',
    budget_reel: '',
    note_satisfaction: '',
    synthese: '',
    points_forts: '',
    difficultes: '',
    prix_obtenus: '',
  });

  const [fileType, setFileType] = useState<'PHOTO' | 'FICHE' | 'AUTRE'>('FICHE');
  const [saving, setSaving] = useState(false);

  const loadList = useCallback(async () => {
    setLoading(true);
    setError(null);
    try {
      const [actRes, clubsRes, typesRes] = await Promise.all([
        fetchActivities({
          club: filterClub ? Number(filterClub) : undefined,
          etat: filterState || undefined,
          limit: 200,
        }),
        fetchClubs({ limit: 100 }),
        fetchActivityTypes(),
      ]);
      setActivities(actRes.items);
      setClubs(clubsRes.items);
      setTypes(typesRes);
      if (clubsRes.items.length && !createForm.id_club) {
        setCreateForm((prev) => ({
          ...prev,
          id_club: user.club_id ?? clubsRes.items[0].id_club,
          id_type: prev.id_type || typesRes[0]?.id_type || '',
        }));
      }
    } catch (err) {
      setError(err instanceof ApiError ? err.message : 'Erreur lors du chargement des activités.');
    } finally {
      setLoading(false);
    }
  }, [filterClub, filterState, user.club_id]);

  useEffect(() => {
    void loadList();
  }, [loadList]);

  const openDetail = useCallback(async (activityId: number) => {
    setError(null);
    setNotice(null);
    try {
      const [actDetail, actFiles, actAttendance] = await Promise.all([
        fetchActivityDetail(activityId),
        fetchActivityFiles(activityId),
        fetchActivityAttendance(activityId),
      ]);
      setDetail(actDetail);
      setFiles(actFiles);

      if (actDetail.bilan) {
        setBilanForm({
          nb_participants_reels: actDetail.bilan.nb_participants_reels?.toString() ?? '',
          budget_reel: actDetail.bilan.budget_reel?.toString() ?? '',
          note_satisfaction: actDetail.bilan.note_satisfaction?.toString() ?? '',
          synthese: actDetail.bilan.synthese ?? '',
          points_forts: actDetail.bilan.points_forts ?? '',
          difficultes: actDetail.bilan.difficultes ?? '',
          prix_obtenus: actDetail.bilan.prix_obtenus ?? '',
        });
      } else {
        setBilanForm({
          nb_participants_reels: '',
          budget_reel: '',
          note_satisfaction: '',
          synthese: '',
          points_forts: '',
          difficultes: '',
          prix_obtenus: '',
        });
      }

      if (actAttendance.length > 0) {
        setAttendanceMap(
          actAttendance.map((r) => ({
            id_etudiant: r.id_etudiant,
            nom: r.nom,
            prenom: r.prenom,
            cne_massar: r.cne_massar,
            filiere: r.filiere,
            present: r.present,
          })),
        );
      } else {
        const clubMembers = await fetchClubMembers(actDetail.id_club, true).catch(() => []);
        setAttendanceMap(
          clubMembers.map((m) => ({
            id_etudiant: m.id_etudiant,
            nom: m.nom,
            prenom: m.prenom,
            cne_massar: m.cne_massar,
            filiere: m.filiere,
            present: false,
          })),
        );
      }
    } catch (err) {
      setError(err instanceof ApiError ? err.message : 'Activité introuvable.');
    }
  }, []);

  useEffect(() => {
    if (!initialActivityId) return;
    void openDetail(initialActivityId);
    onConsumedInitialActivity?.();
  }, [initialActivityId, openDetail, onConsumedInitialActivity]);

  async function handleCreateActivity(e: FormEvent) {
    e.preventDefault();
    if (!createForm.id_club || !createForm.id_type) return;
    setSaving(true);
    setError(null);
    try {
      const created = await createActivity({
        id_club: Number(createForm.id_club),
        id_type: Number(createForm.id_type),
        titre: createForm.titre.trim(),
        description: createForm.description.trim() || undefined,
        objectifs: createForm.objectifs.trim() || undefined,
        date_debut: createForm.date_debut,
        date_fin: createForm.date_fin,
        nb_participants_prevus: Number(createForm.nb_participants_prevus),
        budget_prevu: Number(createForm.budget_prevu),
      });
      setCreateOpen(false);
      await loadList();
      await openDetail(created.id_activite);
    } catch (err) {
      setError(err instanceof ApiError ? err.message : 'Impossible de créer l’activité.');
    } finally {
      setSaving(false);
    }
  }

  async function runTransition(fn: (id: number) => Promise<unknown>, successMsg: string) {
    if (!detail) return;
    setSaving(true);
    setError(null);
    setNotice(null);
    try {
      await fn(detail.id_activite);
      setNotice(successMsg);
      await openDetail(detail.id_activite);
      await loadList();
    } catch (err) {
      setError(err instanceof ApiError ? err.message : 'Action refusée.');
    } finally {
      setSaving(false);
    }
  }

  async function handleAddSpeaker(e: FormEvent) {
    e.preventDefault();
    if (!detail || !speakerForm.nom.trim()) return;
    setSaving(true);
    setError(null);
    try {
      await addActivitySpeaker(detail.id_activite, {
        nom: speakerForm.nom.trim(),
        qualite: speakerForm.qualite.trim() || undefined,
        organisme: speakerForm.organisme.trim() || undefined,
        contact: speakerForm.contact.trim() || undefined,
      });
      setSpeakerForm({ nom: '', qualite: '', organisme: '', contact: '' });
      await openDetail(detail.id_activite);
    } catch (err) {
      setError(err instanceof ApiError ? err.message : 'Ajout de l’intervenant impossible.');
    } finally {
      setSaving(false);
    }
  }

  async function handleRemoveSpeaker(speakerId: number) {
    if (!detail) return;
    try {
      await removeActivitySpeaker(detail.id_activite, speakerId);
      await openDetail(detail.id_activite);
    } catch (err) {
      setError(err instanceof ApiError ? err.message : 'Suppression impossible.');
    }
  }

  async function handleSaveBilan(e: FormEvent) {
    e.preventDefault();
    if (!detail) return;
    setSaving(true);
    setError(null);
    setNotice(null);
    try {
      await upsertActivityReport(detail.id_activite, {
        nb_participants_reels: bilanForm.nb_participants_reels ? Number(bilanForm.nb_participants_reels) : null,
        budget_reel: bilanForm.budget_reel ? Number(bilanForm.budget_reel) : null,
        note_satisfaction: bilanForm.note_satisfaction ? Number(bilanForm.note_satisfaction) : null,
        synthese: bilanForm.synthese.trim() || null,
        points_forts: bilanForm.points_forts.trim() || null,
        difficultes: bilanForm.difficultes.trim() || null,
        prix_obtenus: bilanForm.prix_obtenus.trim() || null,
      });
      setNotice('Bilan enregistré');
      await openDetail(detail.id_activite);
    } catch (err) {
      setError(err instanceof ApiError ? err.message : 'Enregistrement du bilan refusé.');
    } finally {
      setSaving(false);
    }
  }

  async function handleSaveAttendance() {
    if (!detail || attendanceMap.length === 0) return;
    setSaving(true);
    setError(null);
    setNotice(null);
    try {
      await saveActivityAttendance(
        detail.id_activite,
        attendanceMap.map((r) => ({ id_etudiant: r.id_etudiant, present: r.present })),
      );
      setNotice('Liste de présence enregistrée');
      await openDetail(detail.id_activite);
    } catch (err) {
      setError(err instanceof ApiError ? err.message : 'Enregistrement des présences impossible.');
    } finally {
      setSaving(false);
    }
  }

  async function handleUploadFile(e: ChangeEvent<HTMLInputElement>) {
    const file = e.target.files?.[0];
    if (!file || !detail) return;
    setSaving(true);
    setError(null);
    try {
      await uploadActivityFile(detail.id_activite, fileType, file);
      setFiles(await fetchActivityFiles(detail.id_activite));
    } catch (err) {
      setError(err instanceof ApiError ? err.message : 'Envoi du fichier impossible.');
    } finally {
      setSaving(false);
      e.target.value = '';
    }
  }

  // Detail View
  if (detail) {
    const canEditReport = canBilan && detail.etat === 'REALISEE';

    return (
      <div className="space-y-6 view-enter">
        <div className="flex flex-wrap items-center justify-between gap-3">
          <button
            type="button"
            onClick={() => {
              setDetail(null);
              setDetailTab('details');
            }}
            className="btn-secondary"
          >
            <ArrowLeft size={16} strokeWidth={1.5} />
            <span>Toutes les activités</span>
          </button>

          <ActivityDocumentActions
            activityId={detail.id_activite}
            activityState={detail.etat}
            studentId={isStudent ? user.id_etudiant : null}
            hideAdminDocs={isStudent}
            onError={setError}
          />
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

        <section className="surface-card p-6 space-y-5">
          <div className="flex flex-wrap items-start justify-between gap-4">
            <div className="space-y-1">
              <div className="flex flex-wrap items-center gap-2.5">
                <h2 className="text-[20px] font-medium text-[#111827]">{detail.titre}</h2>
                <StatusBadge status={detail.etat} />
              </div>
              <p className="text-[13px] text-[#6b7487]">
                {detail.club_nom} · {detail.type_activite} · {formatDateTime(detail.date_debut)} → {formatDateTime(detail.date_fin)}
              </p>
            </div>

            <div className="flex flex-wrap items-center gap-2">
              {canSubmit && (detail.etat === 'BROUILLON' || detail.etat === 'REFUSEE') && (
                <button
                  type="button"
                  disabled={saving}
                  onClick={() => void runTransition(submitActivity, 'Activité soumise à validation')}
                  className="btn-primary"
                >
                  <Send size={15} strokeWidth={1.5} />
                  <span>Soumettre</span>
                </button>
              )}
              {(canBilan || canValidate) && detail.etat === 'VALIDEE' && (
                <button
                  type="button"
                  disabled={saving}
                  onClick={() => void runTransition(realizeActivity, 'Activité marquée comme réalisée')}
                  className="btn-primary"
                >
                  <Check size={15} strokeWidth={1.5} />
                  <span>Marquer réalisée</span>
                </button>
              )}
              {canValidate && detail.etat === 'REALISEE' && (
                <button
                  type="button"
                  disabled={saving}
                  onClick={() => void runTransition(closeActivity, 'Activité clôturée')}
                  className="btn-primary"
                >
                  <span>Clôturer</span>
                </button>
              )}
              {(canCreate || canSubmit || canValidate) &&
                !['CLOTUREE', 'ANNULEE', 'ARCHIVEE'].includes(detail.etat) && (
                  <button
                    type="button"
                    disabled={saving}
                    onClick={() => void runTransition(cancelActivity, 'Activité annulée')}
                    className="btn-danger"
                  >
                    <XCircle size={15} strokeWidth={1.5} />
                    <span>Annuler</span>
                  </button>
                )}
            </div>
          </div>

          <div className="border-b border-[#111827]/8 flex flex-wrap gap-1" role="tablist">
            {(
              [
                { id: 'details', label: 'Détails et intervenants' },
                { id: 'bilan', label: 'Bilan' },
                { id: 'presences', label: 'Présences', count: attendanceMap.length },
                { id: 'fichiers', label: 'Pièces jointes', count: files.length },
              ] as Array<{ id: DetailTab; label: string; count?: number }>
            ).map((t) => {
              const active = detailTab === t.id;
              return (
                <button
                  key={t.id}
                  type="button"
                  role="tab"
                  aria-selected={active}
                  onClick={() => setDetailTab(t.id)}
                  className={[
                    'px-3.5 py-2.5 text-[13px] border-b-2 -mb-px cursor-pointer inline-flex items-center gap-2 transition-colors duration-150',
                    active ? 'border-[#004b87] text-[#111827] font-medium' : 'border-transparent text-[#6b7487] hover:text-[#111827]',
                  ].join(' ')}
                >
                  <span>{t.label}</span>
                  {t.count !== undefined && <span className="font-mono-tabular text-[11px] text-[#6b7487]">{t.count}</span>}
                </button>
              );
            })}
          </div>

          {detailTab === 'details' && (
            <div className="grid grid-cols-1 lg:grid-cols-12 gap-6">
              <div className="lg:col-span-7 space-y-5">
                <div className="space-y-1.5">
                  <h3 className="text-[14px] font-medium text-[#111827]">Description</h3>
                  <p className="text-[14px] text-[#4b5565] leading-relaxed">
                    {detail.description || 'Aucune description fournie.'}
                  </p>
                </div>

                {detail.objectifs && (
                  <div className="space-y-1.5">
                    <h3 className="text-[14px] font-medium text-[#111827]">Objectifs</h3>
                    <p className="text-[14px] text-[#4b5565] leading-relaxed">{detail.objectifs}</p>
                  </div>
                )}

                <div className="space-y-3 pt-2 border-t border-[#111827]/8">
                  <h3 className="text-[14px] font-medium text-[#111827]">Intervenants ({detail.intervenants.length})</h3>
                  {detail.intervenants.length > 0 && (
                    <ul className="divide-y divide-[#111827]/6 border border-[#111827]/8 rounded-lg">
                      {detail.intervenants.map((sp) => (
                        <li key={sp.id_intervenant} className="px-3.5 py-2.5 flex items-center justify-between gap-2 text-[13px]">
                          <div>
                            <p className="font-medium text-[#111827]">{sp.nom}</p>
                            <p className="text-[12px] text-[#6b7487]">
                              {[sp.qualite, sp.organisme, sp.contact].filter(Boolean).join(' · ') || '—'}
                            </p>
                          </div>
                          {canCreate && (
                            <button
                              type="button"
                              onClick={() => void handleRemoveSpeaker(sp.id_intervenant)}
                              className="btn-compact text-[#dc2626]"
                            >
                              <Trash2 size={13} strokeWidth={1.5} />
                            </button>
                          )}
                        </li>
                      ))}
                    </ul>
                  )}

                  {canCreate && (
                    <form onSubmit={handleAddSpeaker} className="grid grid-cols-1 sm:grid-cols-2 gap-2">
                      <input
                        placeholder="Nom de l'intervenant"
                        value={speakerForm.nom}
                        onChange={(e) => setSpeakerForm({ ...speakerForm, nom: e.target.value })}
                        required
                        className="control-input"
                      />
                      <input
                        placeholder="Qualité / titre"
                        value={speakerForm.qualite}
                        onChange={(e) => setSpeakerForm({ ...speakerForm, qualite: e.target.value })}
                        className="control-input"
                      />
                      <input
                        placeholder="Organisme"
                        value={speakerForm.organisme}
                        onChange={(e) => setSpeakerForm({ ...speakerForm, organisme: e.target.value })}
                        className="control-input"
                      />
                      <button type="submit" disabled={saving} className="btn-secondary">
                        <Plus size={15} strokeWidth={1.5} />
                        <span>Ajouter l&apos;intervenant</span>
                      </button>
                    </form>
                  )}
                </div>
              </div>

              <div className="lg:col-span-5 space-y-4">
                <dl className="rounded-xl border border-[#111827]/8 bg-[#f5f7fa] p-4 space-y-2.5 text-[13px]">
                  <div className="flex justify-between gap-3">
                    <dt className="text-[#6b7487]">Public prévu</dt>
                    <dd className="font-mono-tabular text-[#111827]">{detail.nb_participants_prevus} personnes</dd>
                  </div>
                  <div className="flex justify-between gap-3">
                    <dt className="text-[#6b7487]">Budget prévisionnel</dt>
                    <dd className="font-mono-tabular text-[#111827]">{formatMad(detail.budget_prevu)}</dd>
                  </div>
                  <div className="flex justify-between gap-3">
                    <dt className="text-[#6b7487]">Créée par</dt>
                    <dd className="font-mono-tabular text-[#4b5565]">{detail.cree_par_login || '—'}</dd>
                  </div>
                </dl>

                <div className="rounded-xl border border-[#111827]/8 p-4 space-y-2.5">
                  <h3 className="text-[13px] font-medium text-[#111827]">Réservations de salle</h3>
                  {detail.reservations.length === 0 ? (
                    <p className="text-[12px] text-[#6b7487]">Aucune salle réservée</p>
                  ) : (
                    <ul className="space-y-2 text-[12px]">
                      {detail.reservations.map((r) => (
                        <li key={r.id_reservation} className="flex items-center justify-between gap-2">
                          <div>
                            <p className="font-medium text-[#111827]">{r.salle_nom}</p>
                            <p className="text-[#6b7487]">{r.batiment_nom}</p>
                          </div>
                          <StatusBadge status={r.statut} />
                        </li>
                      ))}
                    </ul>
                  )}
                </div>

                {detail.validations.length > 0 && (
                  <div className="rounded-xl border border-[#111827]/8 p-4 space-y-2.5">
                    <h3 className="text-[13px] font-medium text-[#111827]">Décisions de validation</h3>
                    <ul className="space-y-2.5 text-[12px]">
                      {detail.validations.map((v) => (
                        <li key={v.id_validation} className="border-b border-[#111827]/6 pb-2 last:border-0 last:pb-0">
                          <div className="flex items-center justify-between gap-2">
                            <StatusBadge status={v.decision} />
                            <span className="font-mono-tabular text-[#6b7487]">{formatDateTime(v.date_decision)}</span>
                          </div>
                          {v.commentaire && <p className="text-[#4b5565] mt-1">{v.commentaire}</p>}
                        </li>
                      ))}
                    </ul>
                  </div>
                )}
              </div>
            </div>
          )}

          {detailTab === 'bilan' && (
            <form onSubmit={handleSaveBilan} className="space-y-4 max-w-[760px]">
              {!canEditReport && (
                <p className="text-[13px] text-[#6b7487]">
                  La saisie ou modification du bilan est ouverte lorsque l&apos;activité est à l&apos;état Réalisée.
                </p>
              )}
              <div className="grid grid-cols-1 sm:grid-cols-3 gap-3">
                <div className="space-y-1">
                  <label className="block text-[13px] font-medium text-[#111827]">Participants réels</label>
                  <input
                    type="number"
                    min={0}
                    disabled={!canEditReport}
                    value={bilanForm.nb_participants_reels}
                    onChange={(e) => setBilanForm({ ...bilanForm, nb_participants_reels: e.target.value })}
                    className="control-input w-full font-mono-tabular"
                  />
                </div>
                <div className="space-y-1">
                  <label className="block text-[13px] font-medium text-[#111827]">Budget réel (MAD)</label>
                  <input
                    type="number"
                    min={0}
                    step="0.01"
                    disabled={!canEditReport}
                    value={bilanForm.budget_reel}
                    onChange={(e) => setBilanForm({ ...bilanForm, budget_reel: e.target.value })}
                    className="control-input w-full font-mono-tabular"
                  />
                </div>
                <div className="space-y-1">
                  <label className="block text-[13px] font-medium text-[#111827]">Note de satisfaction (/10)</label>
                  <input
                    type="number"
                    min={0}
                    max={10}
                    step="0.1"
                    disabled={!canEditReport}
                    value={bilanForm.note_satisfaction}
                    onChange={(e) => setBilanForm({ ...bilanForm, note_satisfaction: e.target.value })}
                    className="control-input w-full font-mono-tabular"
                  />
                </div>
              </div>
              <div className="space-y-1">
                <label className="block text-[13px] font-medium text-[#111827]">Synthèse</label>
                <textarea
                  rows={3}
                  disabled={!canEditReport}
                  value={bilanForm.synthese}
                  onChange={(e) => setBilanForm({ ...bilanForm, synthese: e.target.value })}
                  className="control-textarea w-full"
                />
              </div>
              <div className="grid grid-cols-1 sm:grid-cols-2 gap-3">
                <div className="space-y-1">
                  <label className="block text-[13px] font-medium text-[#111827]">Points forts</label>
                  <textarea
                    rows={2}
                    disabled={!canEditReport}
                    value={bilanForm.points_forts}
                    onChange={(e) => setBilanForm({ ...bilanForm, points_forts: e.target.value })}
                    className="control-textarea w-full"
                  />
                </div>
                <div className="space-y-1">
                  <label className="block text-[13px] font-medium text-[#111827]">Difficultés rencontrées</label>
                  <textarea
                    rows={2}
                    disabled={!canEditReport}
                    value={bilanForm.difficultes}
                    onChange={(e) => setBilanForm({ ...bilanForm, difficultes: e.target.value })}
                    className="control-textarea w-full"
                  />
                </div>
              </div>
              <div className="space-y-1">
                <label className="block text-[13px] font-medium text-[#111827]">Prix ou distinctions obtenus</label>
                <input
                  disabled={!canEditReport}
                  value={bilanForm.prix_obtenus}
                  onChange={(e) => setBilanForm({ ...bilanForm, prix_obtenus: e.target.value })}
                  className="control-input w-full"
                />
              </div>
              {canEditReport && (
                <button type="submit" disabled={saving} className="btn-primary">
                  Enregistrer le bilan
                </button>
              )}
            </form>
          )}

          {detailTab === 'presences' && (
            <div className="space-y-4">
              {attendanceMap.length === 0 ? (
                <p className="py-8 text-center text-[13px] text-[#6b7487]">Aucun participant à pointer</p>
              ) : (
                <>
                  <div className="overflow-x-auto border border-[#111827]/8 rounded-xl">
                    <table className="w-full text-left text-[13px]">
                      <thead>
                        <tr className="border-b border-[#111827]/8 bg-[#f5f7fa] text-[12px] text-[#6b7487]">
                          <th className="py-2.5 pl-4 pr-3 font-medium">CNE</th>
                          <th className="py-2.5 px-3 font-medium">Étudiant</th>
                          <th className="py-2.5 px-3 font-medium">Filière</th>
                          <th className="py-2.5 pl-3 pr-4 font-medium text-right">Présent</th>
                        </tr>
                      </thead>
                      <tbody className="divide-y divide-[#111827]/6">
                        {attendanceMap.map((row, idx) => (
                          <tr key={row.id_etudiant} className="hover:bg-[#f5f7fa]">
                            <td className="py-2.5 pl-4 pr-3 font-mono-tabular text-[12px] text-[#4b5565]">{row.cne_massar}</td>
                            <td className="py-2.5 px-3 font-medium text-[#111827]">
                              {row.nom} {row.prenom}
                            </td>
                            <td className="py-2.5 px-3 text-[#4b5565]">{row.filiere}</td>
                            <td className="py-2.5 pl-3 pr-4 text-right">
                              <input
                                type="checkbox"
                                disabled={!canBilan}
                                checked={row.present}
                                onChange={(e) => {
                                  const next = [...attendanceMap];
                                  next[idx] = { ...row, present: e.target.checked };
                                  setAttendanceMap(next);
                                }}
                                className="w-4 h-4 accent-[#004b87]"
                              />
                            </td>
                          </tr>
                        ))}
                      </tbody>
                    </table>
                  </div>
                  {canBilan && (
                    <button type="button" disabled={saving} onClick={() => void handleSaveAttendance()} className="btn-primary">
                      Enregistrer les présences
                    </button>
                  )}
                </>
              )}
            </div>
          )}

          {detailTab === 'fichiers' && (
            <div className="space-y-4">
              {(canCreate || canBilan) && (
                <div className="flex flex-wrap items-center gap-2">
                  <select
                    value={fileType}
                    onChange={(e) => setFileType(e.target.value as 'PHOTO' | 'FICHE' | 'AUTRE')}
                    className="control-input"
                  >
                    <option value="FICHE">Fiche</option>
                    <option value="PHOTO">Photo</option>
                    <option value="AUTRE">Autre pièce</option>
                  </select>
                  <label className="btn-secondary cursor-pointer">
                    <Upload size={15} strokeWidth={1.5} />
                    <span>Joindre un fichier</span>
                    <input type="file" className="hidden" disabled={saving} onChange={(e) => void handleUploadFile(e)} />
                  </label>
                </div>
              )}

              {files.length === 0 ? (
                <p className="py-8 text-center text-[13px] text-[#6b7487]">Aucune pièce jointe</p>
              ) : (
                <ul className="divide-y divide-[#111827]/6 border border-[#111827]/8 rounded-xl">
                  {files.map((f) => {
                    const url = resolveUploadUrl(f.chemin);
                    return (
                      <li key={f.id_fichier} className="px-4 py-3 flex items-center justify-between gap-3 text-[13px]">
                        <span className="inline-flex items-center gap-2 text-[#111827]">
                          <Paperclip size={15} strokeWidth={1.5} className="text-[#6b7487]" />
                          <span className="font-medium">{f.type}</span>
                          <span className="text-[#6b7487] font-mono-tabular text-[12px] truncate max-w-[300px]">
                            {f.chemin.split('/').pop()}
                          </span>
                        </span>
                        {url && (
                          <a href={url} target="_blank" rel="noreferrer" className="btn-compact">
                            Ouvrir
                          </a>
                        )}
                      </li>
                    );
                  })}
                </ul>
              )}
            </div>
          )}
        </section>
      </div>
    );
  }

  // List View
  return (
    <div className="space-y-6 view-enter">
      <div className="flex flex-wrap items-center justify-between gap-3">
        <div className="flex flex-wrap items-center gap-2">
          <select
            aria-label="Filtrer par club"
            value={filterClub}
            onChange={(e) => setFilterClub(e.target.value)}
            className="control-input"
          >
            <option value="">Tous les clubs</option>
            {clubs.map((c) => (
              <option key={c.id_club} value={c.id_club}>{c.nom}</option>
            ))}
          </select>

          <select
            aria-label="Filtrer par état"
            value={filterState}
            onChange={(e) => setFilterState(e.target.value)}
            className="control-input"
          >
            <option value="">Tous les états</option>
            {ALL_STATES.map((st) => (
              <option key={st} value={st}>{STATUS_LABELS[st] || st}</option>
            ))}
          </select>
        </div>

        {canCreate && (
          <button type="button" onClick={() => setCreateOpen(true)} className="btn-primary">
            <Plus size={16} strokeWidth={1.5} />
            <span>Proposer une activité</span>
          </button>
        )}
      </div>

      {error && (
        <div role="alert" className="rounded-xl border border-[#dc2626]/20 bg-[#dc2626]/5 px-4 py-3 text-[13px] text-[#dc2626]">
          {error}
        </div>
      )}

      <section className="surface-card overflow-hidden">
        {loading ? (
          <div className="py-12 text-center text-[13px] text-[#6b7487]">Chargement</div>
        ) : activities.length === 0 ? (
          <div className="py-12 text-center text-[13px] text-[#6b7487]">Aucune activité trouvée</div>
        ) : (
          <div className="overflow-x-auto">
            <table className="w-full border-collapse text-left">
              <thead>
                <tr className="border-b border-[#111827]/8 text-[12px] text-[#6b7487]">
                  <th className="py-2.5 pl-4 pr-3 font-medium">Activité</th>
                  <th className="py-2.5 px-3 font-medium">Club</th>
                  <th className="py-2.5 px-3 font-medium">Type</th>
                  <th className="py-2.5 px-3 font-medium">Date</th>
                  <th className="py-2.5 px-3 font-medium text-right">Budget prévu</th>
                  <th className="py-2.5 px-3 font-medium">Statut</th>
                  <th className="py-2.5 pl-3 pr-4 font-medium text-right">Fiche</th>
                </tr>
              </thead>
              <tbody className="divide-y divide-[#111827]/6 text-[13px]">
                {activities.map((act) => (
                  <tr key={act.id_activite} className="hover:bg-[#f5f7fa]">
                    <td className="py-2.5 pl-4 pr-3 font-medium text-[#111827] max-w-[260px] truncate">
                      {act.titre}
                    </td>
                    <td className="py-2.5 px-3 text-[#4b5565] whitespace-nowrap">
                      {act.club_sigle || act.club_nom}
                    </td>
                    <td className="py-2.5 px-3 text-[#4b5565] whitespace-nowrap">{act.type_activite}</td>
                    <td className="py-2.5 px-3 font-mono-tabular text-[12px] text-[#4b5565] whitespace-nowrap">
                      {formatShortDate(act.date_debut)}
                    </td>
                    <td className="py-2.5 px-3 font-mono-tabular text-right text-[#111827] whitespace-nowrap">
                      {formatMad(act.budget_prevu)}
                    </td>
                    <td className="py-2.5 px-3">
                      <StatusBadge status={act.etat} />
                    </td>
                    <td className="py-2.5 pl-3 pr-4 text-right whitespace-nowrap">
                      <button type="button" onClick={() => void openDetail(act.id_activite)} className="btn-compact">
                        Ouvrir
                      </button>
                    </td>
                  </tr>
                ))}
              </tbody>
            </table>
          </div>
        )}
      </section>

      <Modal open={createOpen} title="Proposer une activité" subtitle="L'activité est d'abord enregistrée en brouillon" onClose={() => setCreateOpen(false)} wide>
        <form onSubmit={handleCreateActivity} className="space-y-4">
          <div className="grid grid-cols-1 sm:grid-cols-2 gap-3">
            <div className="space-y-1">
              <label className="block text-[13px] font-medium text-[#111827]">Club organisateur</label>
              <select
                required
                value={createForm.id_club}
                onChange={(e) => setCreateForm({ ...createForm, id_club: Number(e.target.value) })}
                className="control-input w-full"
              >
                {clubs.map((c) => (
                  <option key={c.id_club} value={c.id_club}>{c.nom}</option>
                ))}
              </select>
            </div>
            <div className="space-y-1">
              <label className="block text-[13px] font-medium text-[#111827]">Type d&apos;activité</label>
              <select
                required
                value={createForm.id_type}
                onChange={(e) => setCreateForm({ ...createForm, id_type: Number(e.target.value) })}
                className="control-input w-full"
              >
                {types.map((t) => (
                  <option key={t.id_type} value={t.id_type}>{t.libelle}</option>
                ))}
              </select>
            </div>
          </div>

          <div className="space-y-1">
            <label className="block text-[13px] font-medium text-[#111827]">Titre</label>
            <input
              required
              minLength={2}
              value={createForm.titre}
              onChange={(e) => setCreateForm({ ...createForm, titre: e.target.value })}
              className="control-input w-full"
            />
          </div>

          <div className="grid grid-cols-1 sm:grid-cols-2 gap-3">
            <div className="space-y-1">
              <label className="block text-[13px] font-medium text-[#111827]">Début</label>
              <input
                type="datetime-local"
                required
                value={createForm.date_debut}
                onChange={(e) => setCreateForm({ ...createForm, date_debut: e.target.value })}
                className="control-input w-full font-mono-tabular"
              />
            </div>
            <div className="space-y-1">
              <label className="block text-[13px] font-medium text-[#111827]">Fin</label>
              <input
                type="datetime-local"
                required
                value={createForm.date_fin}
                onChange={(e) => setCreateForm({ ...createForm, date_fin: e.target.value })}
                className="control-input w-full font-mono-tabular"
              />
            </div>
          </div>

          <div className="grid grid-cols-1 sm:grid-cols-2 gap-3">
            <div className="space-y-1">
              <label className="block text-[13px] font-medium text-[#111827]">Participants prévus</label>
              <input
                type="number"
                min={1}
                required
                value={createForm.nb_participants_prevus}
                onChange={(e) => setCreateForm({ ...createForm, nb_participants_prevus: Number(e.target.value) })}
                className="control-input w-full font-mono-tabular"
              />
            </div>
            <div className="space-y-1">
              <label className="block text-[13px] font-medium text-[#111827]">Budget prévisionnel (MAD)</label>
              <input
                type="number"
                min={0}
                step="0.01"
                required
                value={createForm.budget_prevu}
                onChange={(e) => setCreateForm({ ...createForm, budget_prevu: Number(e.target.value) })}
                className="control-input w-full font-mono-tabular"
              />
            </div>
          </div>

          <div className="space-y-1">
            <label className="block text-[13px] font-medium text-[#111827]">Description</label>
            <textarea
              rows={2}
              value={createForm.description}
              onChange={(e) => setCreateForm({ ...createForm, description: e.target.value })}
              className="control-textarea w-full"
            />
          </div>

          <div className="space-y-1">
            <label className="block text-[13px] font-medium text-[#111827]">Objectifs</label>
            <textarea
              rows={2}
              value={createForm.objectifs}
              onChange={(e) => setCreateForm({ ...createForm, objectifs: e.target.value })}
              className="control-textarea w-full"
            />
          </div>

          <div className="flex justify-end gap-2 pt-2">
            <button type="button" onClick={() => setCreateOpen(false)} className="btn-secondary">Annuler</button>
            <button type="submit" disabled={saving} className="btn-primary">Enregistrer en brouillon</button>
          </div>
        </form>
      </Modal>
    </div>
  );
}
