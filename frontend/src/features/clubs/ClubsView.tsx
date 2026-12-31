import { useCallback, useEffect, useMemo, useState, type FormEvent } from 'react';
import {
  AlertCircle,
  ArrowLeft,
  Calendar,
  Edit3,
  Plus,
  Search,
  UserMinus,
  UserPlus,
  Users,
} from 'lucide-react';
import { Modal } from '../../components/Modal';
import { StatusBadge } from '../../components/StatusBadge';
import {
  addClubMember,
  ApiError,
  assignMandateMember,
  closeMandate,
  createClub,
  fetchActivities,
  fetchClubMandates,
  fetchClubMembers,
  fetchClubs,
  fetchMandateDetail,
  fetchStudents,
  openClubMandate,
  removeClubMember,
  removeMandateMember,
  updateClub,
} from '../../lib/api';
import { formatMad, formatShortDate, resolveUploadUrl } from '../../lib/format';
import type {
  ActivityItem,
  ClubItem,
  ClubMember,
  MandateDetail,
  MandateItem,
  StudentItem,
  UserProfile,
} from '../../types/api';
import { ClubDocumentActions } from '../documents/DocumentActionButtons';

type ClubTab = 'presentation' | 'membres' | 'trombinoscope' | 'bureau' | 'activites';

interface ClubsViewProps {
  user: UserProfile;
  onOpenActivity?: (activityId: number) => void;
  onRolePotentiallyChanged?: () => Promise<void> | void;
}

const CLUB_DOMAINS = [
  'Technique',
  'Informatique',
  'Culturel',
  'Sportif',
  'Humanitaire',
  'Environnement',
  'Entrepreneuriat',
  'Média',
  'Autre',
];

export function ClubsView({ user, onOpenActivity, onRolePotentiallyChanged }: ClubsViewProps) {
  const perms = new Set(user.permissions);
  const canManageClub = perms.has('CLUB_GERER');
  const canCreateClub = canManageClub && user.role_code !== 'PRESIDENT' && user.role_code !== 'BUREAU';
  const canChangeClubStatus = canCreateClub;
  const canManageMembers = perms.has('MEMBRE_GERER');
  const canManageMandates = perms.has('MANDAT_GERER');

  const [clubs, setClubs] = useState<ClubItem[]>([]);
  const [search, setSearch] = useState('');
  const [filterState, setFilterState] = useState('');
  const [loading, setLoading] = useState(true);
  const [error, setError] = useState<string | null>(null);

  const [selectedClub, setSelectedClub] = useState<ClubItem | null>(null);
  const [clubTab, setClubTab] = useState<ClubTab>('presentation');

  // Detail state
  const [members, setMembers] = useState<ClubMember[]>([]);
  const [onlyActiveMembers, setOnlyActiveMembers] = useState(true);
  const [mandates, setMandates] = useState<MandateItem[]>([]);
  const [selectedMandateId, setSelectedMandateId] = useState<number | null>(null);
  const [mandateDetail, setMandateDetail] = useState<MandateDetail | null>(null);
  const [clubActivities, setClubActivities] = useState<ActivityItem[]>([]);
  const [allStudents, setAllStudents] = useState<StudentItem[]>([]);

  // Modals & forms
  const [clubModalOpen, setClubModalOpen] = useState(false);
  const [editingClub, setEditingClub] = useState<ClubItem | null>(null);
  const [clubForm, setClubForm] = useState({
    nom: '',
    sigle: '',
    domaine: 'Technique',
    description: '',
    email_contact: '',
    etat: 'ACTIF' as ClubItem['etat'],
  });

  const [addMemberOpen, setAddMemberOpen] = useState(false);
  const [memberStudentId, setMemberStudentId] = useState<number | ''>('');
  const [memberRole, setMemberRole] = useState('Membre');

  const [mandateModalOpen, setMandateModalOpen] = useState(false);
  const [mandateStart, setMandateStart] = useState('2026-09-01');
  const [mandateEnd, setMandateEnd] = useState('2027-06-30');
  const [assignPosteId, setAssignPosteId] = useState<number | null>(null);
  const [assignStudentId, setAssignStudentId] = useState<number | ''>('');

  const [saving, setSaving] = useState(false);

  const loadClubs = useCallback(async () => {
    setLoading(true);
    setError(null);
    try {
      const res = await fetchClubs({
        q: search || undefined,
        etat: filterState || undefined,
        limit: 100,
      });
      setClubs(res.items);
      if (selectedClub) {
        const updated = res.items.find((c) => c.id_club === selectedClub.id_club);
        if (updated) setSelectedClub(updated);
      }
    } catch (err) {
      setError(err instanceof ApiError ? err.message : 'Erreur lors du chargement des clubs.');
    } finally {
      setLoading(false);
    }
  }, [search, filterState, selectedClub?.id_club]);

  useEffect(() => {
    void loadClubs();
  }, [loadClubs]);

  const loadSelectedClubData = useCallback(
    async (clubId: number) => {
      setError(null);
      try {
        const [membersRes, mandatesRes, activitiesRes] = await Promise.all([
          fetchClubMembers(clubId, onlyActiveMembers),
          fetchClubMandates(clubId),
          fetchActivities({ club: clubId, limit: 100 }),
        ]);
        setMembers(membersRes);
        setMandates(mandatesRes);
        setClubActivities(activitiesRes.items);

        const activeMandate =
          mandatesRes.find((m) => m.etat === 'EN_COURS') ?? mandatesRes[0] ?? null;
        if (activeMandate) {
          setSelectedMandateId(activeMandate.id_mandat);
          const detail = await fetchMandateDetail(activeMandate.id_mandat);
          setMandateDetail(detail);
        } else {
          setSelectedMandateId(null);
          setMandateDetail(null);
        }
      } catch (err) {
        setError(err instanceof ApiError ? err.message : 'Erreur lors du chargement de la fiche club.');
      }
    },
    [onlyActiveMembers],
  );

  useEffect(() => {
    if (selectedClub) {
      void loadSelectedClubData(selectedClub.id_club);
    }
  }, [selectedClub?.id_club, loadSelectedClubData]);

  useEffect(() => {
    if (!selectedMandateId) return;
    fetchMandateDetail(selectedMandateId)
      .then(setMandateDetail)
      .catch(() => {});
  }, [selectedMandateId]);

  async function ensureStudentsLoaded() {
    if (allStudents.length > 0) return;
    const res = await fetchStudents({ actif: true, limit: 100 });
    setAllStudents(res.items);
    if (res.items.length && !memberStudentId) {
      setMemberStudentId(res.items[0].id_etudiant);
    }
  }

  function openCreateClub() {
    setEditingClub(null);
    setClubForm({
      nom: '',
      sigle: '',
      domaine: 'Technique',
      description: '',
      email_contact: '',
      etat: 'ACTIF',
    });
    setClubModalOpen(true);
  }

  function openEditClub(club: ClubItem) {
    setEditingClub(club);
    setClubForm({
      nom: club.nom,
      sigle: club.sigle || '',
      domaine: club.domaine,
      description: club.description || '',
      email_contact: club.email_contact || '',
      etat: club.etat,
    });
    setClubModalOpen(true);
  }

  async function handleSaveClub(e: FormEvent) {
    e.preventDefault();
    setSaving(true);
    setError(null);
    try {
      const payload: Partial<ClubItem> = {
        nom: clubForm.nom.trim(),
        sigle: clubForm.sigle.trim() || null,
        domaine: clubForm.domaine,
        description: clubForm.description.trim() || null,
        email_contact: clubForm.email_contact.trim() || null,
      };
      if (canChangeClubStatus) {
        payload.etat = clubForm.etat;
      }
      if (editingClub) {
        const updated = await updateClub(editingClub.id_club, payload);
        setSelectedClub(updated);
      } else {
        const created = await createClub(payload);
        setSelectedClub(created);
      }
      setClubModalOpen(false);
      await loadClubs();
    } catch (err) {
      setError(err instanceof ApiError ? err.message : 'Enregistrement impossible.');
    } finally {
      setSaving(false);
    }
  }

  async function handleAddMember(e: FormEvent) {
    e.preventDefault();
    if (!selectedClub || !memberStudentId) return;
    setSaving(true);
    setError(null);
    try {
      await addClubMember(selectedClub.id_club, {
        id_etudiant: Number(memberStudentId),
        fonction: memberRole.trim() || 'Membre',
      });
      setAddMemberOpen(false);
      setMemberRole('Membre');
      await loadSelectedClubData(selectedClub.id_club);
      await loadClubs();
    } catch (err) {
      setError(err instanceof ApiError ? err.message : 'Impossible d’ajouter ce membre.');
    } finally {
      setSaving(false);
    }
  }

  async function handleRemoveMember(adhesionId: number) {
    if (!selectedClub) return;
    setError(null);
    try {
      await removeClubMember(selectedClub.id_club, adhesionId);
      await loadSelectedClubData(selectedClub.id_club);
      await loadClubs();
      await onRolePotentiallyChanged?.();
    } catch (err) {
      setError(err instanceof ApiError ? err.message : 'Impossible de clôturer cette adhésion.');
    }
  }

  async function handleOpenMandate(e: FormEvent) {
    e.preventDefault();
    if (!selectedClub) return;
    setSaving(true);
    setError(null);
    try {
      const created = await openClubMandate(selectedClub.id_club, {
        date_debut: mandateStart,
        date_fin: mandateEnd,
      });
      setMandateModalOpen(false);
      await loadSelectedClubData(selectedClub.id_club);
      setSelectedMandateId(created.id_mandat);
      await onRolePotentiallyChanged?.();
    } catch (err) {
      setError(err instanceof ApiError ? err.message : 'Impossible d’ouvrir un nouveau mandat.');
    } finally {
      setSaving(false);
    }
  }

  async function handleCloseMandate() {
    if (!selectedClub || !mandateDetail) return;
    setError(null);
    try {
      await closeMandate(mandateDetail.id_mandat);
      await loadSelectedClubData(selectedClub.id_club);
      await onRolePotentiallyChanged?.();
    } catch (err) {
      setError(err instanceof ApiError ? err.message : 'Impossible de clôturer le mandat.');
    }
  }

  async function handleAssignOfficer(e: FormEvent) {
    e.preventDefault();
    if (!mandateDetail || !assignPosteId || !assignStudentId) return;
    setSaving(true);
    setError(null);
    try {
      await assignMandateMember(mandateDetail.id_mandat, {
        id_poste: assignPosteId,
        id_etudiant: Number(assignStudentId),
      });
      setAssignPosteId(null);
      setAssignStudentId('');
      const detail = await fetchMandateDetail(mandateDetail.id_mandat);
      setMandateDetail(detail);
      if (selectedClub) await loadSelectedClubData(selectedClub.id_club);
      await onRolePotentiallyChanged?.();
    } catch (err) {
      setError(err instanceof ApiError ? err.message : 'Affectation refusée.');
    } finally {
      setSaving(false);
    }
  }

  async function handleRemoveOfficer(posteId: number) {
    if (!mandateDetail) return;
    setError(null);
    try {
      await removeMandateMember(mandateDetail.id_mandat, posteId);
      const detail = await fetchMandateDetail(mandateDetail.id_mandat);
      setMandateDetail(detail);
      if (selectedClub) await loadSelectedClubData(selectedClub.id_club);
      await onRolePotentiallyChanged?.();
    } catch (err) {
      setError(err instanceof ApiError ? err.message : 'Impossible de retirer ce titulaire.');
    }
  }

  const activeClubMembers = useMemo(
    () => members.filter((m) => !m.date_fin),
    [members],
  );

  // Detail View
  if (selectedClub) {
    const clubTabs: Array<{ id: ClubTab; label: string; count?: number }> = [
      { id: 'presentation', label: 'Présentation' },
      { id: 'membres', label: 'Membres', count: selectedClub.effectif },
      { id: 'trombinoscope', label: 'Trombinoscope' },
      { id: 'bureau', label: 'Bureau et mandats', count: mandates.length },
      { id: 'activites', label: 'Activités', count: clubActivities.length },
    ];

    const holdersByPoste = new Map(
      (mandateDetail?.membres || []).map((row) => [row.id_poste, row]),
    );

    return (
      <div className="space-y-6 view-enter">
        <div className="flex flex-wrap items-center justify-between gap-3">
          <button
            type="button"
            onClick={() => {
              setSelectedClub(null);
              setClubTab('presentation');
            }}
            className="btn-secondary"
          >
            <ArrowLeft size={16} strokeWidth={1.5} />
            <span>Tous les clubs</span>
          </button>

          <div className="flex flex-wrap items-center gap-2">
            <ClubDocumentActions clubId={selectedClub.id_club} onError={setError} />
            {canManageClub && (
              <button
                type="button"
                onClick={() => openEditClub(selectedClub)}
                className="btn-primary"
              >
                <Edit3 size={15} strokeWidth={1.5} />
                <span>Modifier la fiche</span>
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

        <section className="surface-card p-6 space-y-5">
          <div className="flex flex-wrap items-start justify-between gap-4">
            <div className="space-y-1">
              <div className="flex flex-wrap items-center gap-2.5">
                <h2 className="text-[22px] font-medium text-[#111827]">{selectedClub.nom}</h2>
                {selectedClub.sigle && <span className="stamp-ref">{selectedClub.sigle}</span>}
                <StatusBadge status={selectedClub.etat} />
              </div>
              <p className="text-[13px] text-[#6b7487]">
                {selectedClub.domaine} · {selectedClub.effectif} membre{selectedClub.effectif > 1 ? 's' : ''} actif{selectedClub.effectif > 1 ? 's' : ''}
              </p>
            </div>
          </div>

          <div className="border-b border-[#111827]/8 flex flex-wrap gap-1" role="tablist">
            {clubTabs.map((t) => {
              const active = clubTab === t.id;
              return (
                <button
                  key={t.id}
                  type="button"
                  role="tab"
                  aria-selected={active}
                  onClick={() => setClubTab(t.id)}
                  className={[
                    'px-3.5 py-2.5 text-[13px] border-b-2 -mb-px cursor-pointer inline-flex items-center gap-2 transition-colors duration-150',
                    active
                      ? 'border-[#004b87] text-[#111827] font-medium'
                      : 'border-transparent text-[#6b7487] hover:text-[#111827]',
                  ].join(' ')}
                >
                  <span>{t.label}</span>
                  {t.count !== undefined && (
                    <span className="font-mono-tabular text-[11px] text-[#6b7487]">{t.count}</span>
                  )}
                </button>
              );
            })}
          </div>

          {/* Tab 1: Présentation */}
          {clubTab === 'presentation' && (
            <div className="grid grid-cols-1 lg:grid-cols-12 gap-6">
              <div className="lg:col-span-8 space-y-2">
                <h3 className="text-[14px] font-medium text-[#111827]">À propos du club</h3>
                <p className="text-[14px] text-[#4b5565] leading-relaxed">
                  {selectedClub.description || 'Aucune présentation renseignée pour ce club.'}
                </p>
              </div>
              <dl className="lg:col-span-4 rounded-xl border border-[#111827]/8 bg-[#f5f7fa] p-4 space-y-3 text-[13px]">
                <div className="flex justify-between gap-3">
                  <dt className="text-[#6b7487]">Domaine</dt>
                  <dd className="text-[#111827] font-medium">{selectedClub.domaine}</dd>
                </div>
                <div className="flex justify-between gap-3">
                  <dt className="text-[#6b7487]">Date de création</dt>
                  <dd className="font-mono-tabular text-[#111827]">{formatShortDate(selectedClub.date_creation)}</dd>
                </div>
                <div className="flex justify-between gap-3">
                  <dt className="text-[#6b7487]">Contact</dt>
                  <dd className="text-[#111827] truncate">{selectedClub.email_contact || '—'}</dd>
                </div>
                <div className="flex justify-between gap-3">
                  <dt className="text-[#6b7487]">Effectif actif</dt>
                  <dd className="font-mono-tabular text-[#111827] font-medium">{selectedClub.effectif}</dd>
                </div>
              </dl>
            </div>
          )}

          {/* Tab 2: Membres */}
          {clubTab === 'membres' && (
            <div className="space-y-4">
              <div className="flex flex-wrap items-center justify-between gap-3">
                <label className="inline-flex items-center gap-2 text-[13px] text-[#4b5565] cursor-pointer">
                  <input
                    type="checkbox"
                    checked={onlyActiveMembers}
                    onChange={(e) => setOnlyActiveMembers(e.target.checked)}
                    className="rounded border-[#111827]/20"
                  />
                  <span>Afficher uniquement les membres actifs</span>
                </label>

                {canManageMembers && selectedClub.etat === 'ACTIF' && (
                  <button
                    type="button"
                    onClick={() => {
                      void ensureStudentsLoaded();
                      setAddMemberOpen(true);
                    }}
                    className="btn-primary"
                  >
                    <UserPlus size={15} strokeWidth={1.5} />
                    <span>Ajouter un membre</span>
                  </button>
                )}
              </div>

              {members.length === 0 ? (
                <p className="py-8 text-center text-[13px] text-[#6b7487]">Aucun membre enregistré</p>
              ) : (
                <div className="overflow-x-auto">
                  <table className="w-full border-collapse text-left">
                    <thead>
                      <tr className="border-b border-[#111827]/8 text-[12px] text-[#6b7487]">
                        <th className="py-2 pr-3 font-medium">Étudiant</th>
                        <th className="py-2 px-3 font-medium">CNE / Massar</th>
                        <th className="py-2 px-3 font-medium">Filière</th>
                        <th className="py-2 px-3 font-medium">Fonction</th>
                        <th className="py-2 px-3 font-medium">Depuis</th>
                        {canManageMembers && <th className="py-2 pl-3 font-medium text-right">Action</th>}
                      </tr>
                    </thead>
                    <tbody className="divide-y divide-[#111827]/6 text-[13px]">
                      {members.map((m) => (
                        <tr key={m.id_adhesion} className="hover:bg-[#f5f7fa]">
                          <td className="py-2.5 pr-3 font-medium text-[#111827]">
                            {m.prenom} {m.nom}
                          </td>
                          <td className="py-2.5 px-3 font-mono-tabular text-[12px] text-[#4b5565]">{m.cne_massar}</td>
                          <td className="py-2.5 px-3 text-[#4b5565]">
                            {m.filiere} ({m.annee_etude}A)
                          </td>
                          <td className="py-2.5 px-3 text-[#111827]">{m.fonction}</td>
                          <td className="py-2.5 px-3 font-mono-tabular text-[12px] text-[#6b7487]">
                            {formatShortDate(m.date_debut)}
                            {m.date_fin ? ` → ${formatShortDate(m.date_fin)}` : ''}
                          </td>
                          {canManageMembers && (
                            <td className="py-2.5 pl-3 text-right">
                              {!m.date_fin && (
                                <button
                                  type="button"
                                  onClick={() => void handleRemoveMember(m.id_adhesion)}
                                  className="btn-compact"
                                >
                                  <UserMinus size={14} strokeWidth={1.5} />
                                  <span>Sortir</span>
                                </button>
                              )}
                            </td>
                          )}
                        </tr>
                      ))}
                    </tbody>
                  </table>
                </div>
              )}
            </div>
          )}

          {/* Tab 3: Trombinoscope écran */}
          {clubTab === 'trombinoscope' && (
            <div className="space-y-4">
              {activeClubMembers.length === 0 ? (
                <p className="py-8 text-center text-[13px] text-[#6b7487]">
                  Aucun membre actif dans ce club
                </p>
              ) : (
                <div className="grid grid-cols-2 sm:grid-cols-3 md:grid-cols-4 lg:grid-cols-6 gap-4">
                  {activeClubMembers.map((m) => {
                    const photoUrl = resolveUploadUrl(m.photo_path);
                    const initials = `${m.prenom?.[0] || ''}${m.nom?.[0] || ''}`.toUpperCase();
                    return (
                      <div
                        key={m.id_adhesion}
                        className="rounded-xl border border-[#111827]/8 bg-[#f5f7fa] p-3 text-center space-y-2"
                      >
                        <div className="w-16 h-16 mx-auto rounded-lg overflow-hidden bg-white border border-[#111827]/8 flex items-center justify-center">
                          {photoUrl ? (
                            <img src={photoUrl} alt={`${m.prenom} ${m.nom}`} className="w-full h-full object-cover" />
                          ) : (
                            <span className="font-mono-tabular text-[15px] font-medium text-[#4b5565]">
                              {initials}
                            </span>
                          )}
                        </div>
                        <div className="min-w-0">
                          <p className="text-[13px] font-medium text-[#111827] truncate">
                            {m.prenom} {m.nom}
                          </p>
                          <p className="text-[12px] text-[#004b87] truncate">{m.fonction}</p>
                          <p className="text-[11px] text-[#6b7487] truncate">
                            {m.filiere} · {m.annee_etude}A
                          </p>
                        </div>
                      </div>
                    );
                  })}
                </div>
              )}
            </div>
          )}

          {/* Tab 4: Bureau et mandats */}
          {clubTab === 'bureau' && (
            <div className="space-y-5">
              <div className="flex flex-wrap items-center justify-between gap-3">
                <div className="flex flex-wrap items-center gap-2">
                  <label htmlFor="mandate-select" className="text-[13px] text-[#4b5565]">Mandat</label>
                  <select
                    id="mandate-select"
                    value={selectedMandateId ?? ''}
                    onChange={(e) => setSelectedMandateId(Number(e.target.value))}
                    className="control-input text-[13px] font-mono-tabular"
                    disabled={mandates.length === 0}
                  >
                    {mandates.map((m) => (
                      <option key={m.id_mandat} value={m.id_mandat}>
                        {m.annee_univ} ({formatShortDate(m.date_debut)} – {formatShortDate(m.date_fin)})
                      </option>
                    ))}
                  </select>
                  {mandateDetail && <StatusBadge status={mandateDetail.etat} />}
                </div>

                {canManageMandates && (
                  <div className="flex flex-wrap items-center gap-2">
                    {mandateDetail?.etat === 'EN_COURS' && (
                      <button type="button" onClick={() => void handleCloseMandate()} className="btn-secondary">
                        Clôturer le mandat
                      </button>
                    )}
                    <button type="button" onClick={() => setMandateModalOpen(true)} className="btn-primary">
                      <Plus size={15} strokeWidth={1.5} />
                      <span>Nouveau mandat</span>
                    </button>
                  </div>
                )}
              </div>

              {!mandateDetail ? (
                <p className="py-8 text-center text-[13px] text-[#6b7487]">
                  Aucun mandat enregistré pour ce club
                </p>
              ) : (
                <div className="grid grid-cols-1 sm:grid-cols-2 lg:grid-cols-3 gap-4">
                  {mandateDetail.postes.map((poste) => {
                    const holder = holdersByPoste.get(poste.id_poste);
                    const isOpen = mandateDetail.etat === 'EN_COURS';
                    const isMissingRequired = Boolean(poste.obligatoire && !holder && isOpen);
                    return (
                      <div
                        key={poste.id_poste}
                        className={[
                          'rounded-xl border p-4 flex flex-col justify-between gap-3',
                          isMissingRequired
                            ? 'border-[#b45309]/35 bg-[#b45309]/5'
                            : 'border-[#111827]/8 bg-[#f5f7fa]',
                        ].join(' ')}
                      >
                        <div>
                          <div className="flex items-center justify-between gap-2">
                            <p className="text-[13px] font-medium text-[#111827]">{poste.libelle}</p>
                            {poste.obligatoire && (
                              <span className={isMissingRequired ? 'text-[11px] font-medium text-[#b45309]' : 'text-[11px] text-[#6b7487]'}>
                                {isMissingRequired ? 'À pourvoir' : 'Obligatoire'}
                              </span>
                            )}
                          </div>
                          {holder ? (
                            <div className="mt-2">
                              <p className="text-[14px] font-medium text-[#004b87]">
                                {holder.prenom} {holder.nom}
                              </p>
                              {holder.filiere && (
                                <p className="text-[12px] text-[#6b7487]">{holder.filiere}</p>
                              )}
                            </div>
                          ) : (
                            <p className={isMissingRequired ? 'mt-2 text-[13px] text-[#b45309]' : 'mt-2 text-[13px] text-[#6b7487]'}>
                              Poste vacant
                            </p>
                          )}
                        </div>

                        {canManageMandates && isOpen && (
                          <div className="flex items-center gap-2 pt-2 border-t border-[#111827]/6">
                            <button
                              type="button"
                              onClick={() => {
                                setAssignPosteId(poste.id_poste);
                                setAssignStudentId(activeClubMembers[0]?.id_etudiant ?? '');
                              }}
                              className="btn-compact"
                            >
                              {holder ? 'Changer' : 'Affecter'}
                            </button>
                            {holder && (
                              <button
                                type="button"
                                onClick={() => void handleRemoveOfficer(poste.id_poste)}
                                className="btn-compact text-[#dc2626]"
                              >
                                Retirer
                              </button>
                            )}
                          </div>
                        )}
                      </div>
                    );
                  })}
                </div>
              )}
            </div>
          )}

          {/* Tab 5: Activités du club */}
          {clubTab === 'activites' && (
            <div>
              {clubActivities.length === 0 ? (
                <p className="py-8 text-center text-[13px] text-[#6b7487]">
                  Aucune activité enregistrée pour ce club
                </p>
              ) : (
                <div className="divide-y divide-[#111827]/6">
                  {clubActivities.map((act) => (
                    <div
                      key={act.id_activite}
                      className="py-3 flex flex-wrap items-center justify-between gap-3"
                    >
                      <div className="min-w-0">
                        <p className="text-[14px] font-medium text-[#111827]">{act.titre}</p>
                        <p className="text-[12px] text-[#6b7487] mt-0.5">
                          {act.type_activite} · {formatShortDate(act.date_debut)} · {act.nb_participants_prevus} prévus · {formatMad(act.budget_prevu)}
                        </p>
                      </div>
                      <div className="flex items-center gap-3">
                        <StatusBadge status={act.etat} />
                        {onOpenActivity && (
                          <button
                            type="button"
                            onClick={() => onOpenActivity(act.id_activite)}
                            className="btn-compact"
                          >
                            Ouvrir
                          </button>
                        )}
                      </div>
                    </div>
                  ))}
                </div>
              )}
            </div>
          )}
        </section>

        {/* Modals inside detail view */}
        <Modal open={clubModalOpen} title="Modifier le club" onClose={() => setClubModalOpen(false)}>
          <form onSubmit={handleSaveClub} className="space-y-4">
            <div className="grid grid-cols-1 sm:grid-cols-3 gap-3">
              <div className="sm:col-span-2 space-y-1">
                <label className="block text-[13px] font-medium text-[#111827]">Nom</label>
                <input
                  required
                  value={clubForm.nom}
                  onChange={(e) => setClubForm({ ...clubForm, nom: e.target.value })}
                  className="control-input w-full"
                />
              </div>
              <div className="space-y-1">
                <label className="block text-[13px] font-medium text-[#111827]">Sigle</label>
                <input
                  value={clubForm.sigle}
                  onChange={(e) => setClubForm({ ...clubForm, sigle: e.target.value })}
                  className="control-input w-full font-mono-tabular"
                />
              </div>
            </div>
            <div className={`grid grid-cols-1 ${canChangeClubStatus ? 'sm:grid-cols-2' : ''} gap-3`}>
              <div className="space-y-1">
                <label className="block text-[13px] font-medium text-[#111827]">Domaine</label>
                <select
                  value={clubForm.domaine}
                  onChange={(e) => setClubForm({ ...clubForm, domaine: e.target.value })}
                  className="control-input w-full"
                >
                  {CLUB_DOMAINS.map((d) => (
                    <option key={d} value={d}>{d}</option>
                  ))}
                </select>
              </div>
              {canChangeClubStatus && (
                <div className="space-y-1">
                  <label className="block text-[13px] font-medium text-[#111827]">Statut</label>
                  <select
                    value={clubForm.etat}
                    onChange={(e) => setClubForm({ ...clubForm, etat: e.target.value as ClubItem['etat'] })}
                    className="control-input w-full"
                  >
                    <option value="ACTIF">Actif</option>
                    <option value="SUSPENDU">Suspendu</option>
                    <option value="DISSOUS">Dissous</option>
                  </select>
                </div>
              )}
            </div>
            <div className="space-y-1">
              <label className="block text-[13px] font-medium text-[#111827]">E-mail de contact</label>
              <input
                type="email"
                value={clubForm.email_contact}
                onChange={(e) => setClubForm({ ...clubForm, email_contact: e.target.value })}
                className="control-input w-full"
              />
            </div>
            <div className="space-y-1">
              <label className="block text-[13px] font-medium text-[#111827]">Présentation</label>
              <textarea
                rows={3}
                value={clubForm.description}
                onChange={(e) => setClubForm({ ...clubForm, description: e.target.value })}
                className="control-textarea w-full"
              />
            </div>
            <div className="flex justify-end gap-2 pt-2">
              <button type="button" onClick={() => setClubModalOpen(false)} className="btn-secondary">Annuler</button>
              <button type="submit" disabled={saving} className="btn-primary">Enregistrer</button>
            </div>
          </form>
        </Modal>

        <Modal open={addMemberOpen} title="Ajouter un membre au club" onClose={() => setAddMemberOpen(false)}>
          <form onSubmit={handleAddMember} className="space-y-4">
            <div className="space-y-1">
              <label className="block text-[13px] font-medium text-[#111827]">Étudiant</label>
              <select
                required
                value={memberStudentId}
                onChange={(e) => setMemberStudentId(Number(e.target.value))}
                className="control-input w-full"
              >
                <option value="">Sélectionner un étudiant</option>
                {allStudents.map((st) => (
                  <option key={st.id_etudiant} value={st.id_etudiant}>
                    {st.nom} {st.prenom} — {st.cne_massar} ({st.filiere} {st.annee_etude}A)
                  </option>
                ))}
              </select>
            </div>
            <div className="space-y-1">
              <label className="block text-[13px] font-medium text-[#111827]">Fonction dans le club</label>
              <input
                value={memberRole}
                onChange={(e) => setMemberRole(e.target.value)}
                placeholder="Membre, Responsable communication..."
                className="control-input w-full"
              />
            </div>
            <div className="flex justify-end gap-2 pt-2">
              <button type="button" onClick={() => setAddMemberOpen(false)} className="btn-secondary">Annuler</button>
              <button type="submit" disabled={saving} className="btn-primary">Inscrire</button>
            </div>
          </form>
        </Modal>

        <Modal open={mandateModalOpen} title="Ouvrir un nouveau mandat" subtitle="Ferme automatiquement l'éventuel mandat en cours" onClose={() => setMandateModalOpen(false)}>
          <form onSubmit={handleOpenMandate} className="space-y-4">
            <div className="grid grid-cols-2 gap-3">
              <div className="space-y-1">
                <label className="block text-[13px] font-medium text-[#111827]">Date de début</label>
                <input
                  type="date"
                  required
                  value={mandateStart}
                  onChange={(e) => setMandateStart(e.target.value)}
                  className="control-input w-full font-mono-tabular"
                />
              </div>
              <div className="space-y-1">
                <label className="block text-[13px] font-medium text-[#111827]">Date de fin</label>
                <input
                  type="date"
                  required
                  value={mandateEnd}
                  onChange={(e) => setMandateEnd(e.target.value)}
                  className="control-input w-full font-mono-tabular"
                />
              </div>
            </div>
            <div className="flex justify-end gap-2 pt-2">
              <button type="button" onClick={() => setMandateModalOpen(false)} className="btn-secondary">Annuler</button>
              <button type="submit" disabled={saving} className="btn-primary">Ouvrir le mandat</button>
            </div>
          </form>
        </Modal>

        <Modal open={assignPosteId !== null} title="Affecter un titulaire au bureau" subtitle="Seuls les membres actifs du club peuvent être désignés" onClose={() => setAssignPosteId(null)}>
          <form onSubmit={handleAssignOfficer} className="space-y-4">
            <div className="space-y-1">
              <label className="block text-[13px] font-medium text-[#111827]">Membre actif</label>
              <select
                required
                value={assignStudentId}
                onChange={(e) => setAssignStudentId(Number(e.target.value))}
                className="control-input w-full"
              >
                <option value="">Sélectionner un membre actif</option>
                {activeClubMembers.map((m) => (
                  <option key={m.id_etudiant} value={m.id_etudiant}>
                    {m.prenom} {m.nom} — {m.fonction} ({m.filiere} {m.annee_etude}A)
                  </option>
                ))}
              </select>
            </div>
            <div className="flex justify-end gap-2 pt-2">
              <button type="button" onClick={() => setAssignPosteId(null)} className="btn-secondary">Annuler</button>
              <button type="submit" disabled={saving} className="btn-primary">Valider</button>
            </div>
          </form>
        </Modal>
      </div>
    );
  }

  // List View (Cards)
  return (
    <div className="space-y-6 view-enter">
      <div className="flex flex-wrap items-center justify-between gap-3">
        <div className="flex flex-wrap items-center gap-2">
          <div className="relative">
            <Search size={15} strokeWidth={1.5} className="text-[#6b7487] absolute left-3 top-1/2 -translate-y-1/2 pointer-events-none" />
            <input
              type="search"
              value={search}
              onChange={(e) => setSearch(e.target.value)}
              placeholder="Rechercher un club"
              className="control-input pl-8 w-[240px]"
            />
          </div>

          <select
            aria-label="Filtrer par statut"
            value={filterState}
            onChange={(e) => setFilterState(e.target.value)}
            className="control-input"
          >
            <option value="">Tous les statuts</option>
            <option value="ACTIF">Actifs</option>
            <option value="SUSPENDU">Suspendus</option>
            <option value="DISSOUS">Dissous</option>
          </select>
        </div>

        {canCreateClub && (
          <button type="button" onClick={openCreateClub} className="btn-primary">
            <Plus size={16} strokeWidth={1.5} />
            <span>Nouveau club</span>
          </button>
        )}
      </div>

      {error && (
        <div role="alert" className="rounded-xl border border-[#dc2626]/20 bg-[#dc2626]/5 px-4 py-3 text-[13px] text-[#dc2626]">
          {error}
        </div>
      )}

      {loading ? (
        <div className="grid grid-cols-1 md:grid-cols-2 xl:grid-cols-3 gap-4">
          {[0, 1, 2, 3, 4, 5].map((i) => (
            <div key={i} className="surface-card p-5 h-[168px]" />
          ))}
        </div>
      ) : clubs.length === 0 ? (
        <div className="surface-card p-10 text-center text-[13px] text-[#6b7487]">
          Aucun club ne correspond à cette recherche
        </div>
      ) : (
        <div className="grid grid-cols-1 md:grid-cols-2 xl:grid-cols-3 gap-4">
          {[...clubs]
            .sort((a, b) => a.nom.localeCompare(b.nom, 'fr', { sensitivity: 'base' }))
            .map((club) => (
            <button
              key={club.id_club}
              type="button"
              onClick={() => setSelectedClub(club)}
              className="surface-card p-5 text-left hover:border-[#004b87]/35 transition-colors duration-150 cursor-pointer flex flex-col justify-between gap-4"
            >
              <div className="space-y-2">
                <div className="flex items-start justify-between gap-3">
                  <div className="min-w-0">
                    <h2 className="text-[15px] font-medium text-[#111827] leading-snug">
                      {club.nom}
                    </h2>
                    <p className="text-[12px] text-[#6b7487] mt-0.5">{club.domaine}</p>
                  </div>
                  {club.sigle && <span className="stamp-ref shrink-0">{club.sigle}</span>}
                </div>
                <p className="text-[13px] text-[#4b5565] line-clamp-2">
                  {club.description || 'Aucune description renseignée.'}
                </p>
              </div>

              <div className="pt-3 border-t border-[#111827]/6 flex items-center justify-between text-[12px]">
                <StatusBadge status={club.etat} />
                <span className="inline-flex items-center gap-1.5 font-mono-tabular text-[#4b5565]">
                  <Users size={14} strokeWidth={1.5} className="text-[#6b7487]" />
                  <span>{club.effectif} membres</span>
                </span>
              </div>
            </button>
          ))}
        </div>
      )}

      <Modal open={clubModalOpen} title="Créer un club" onClose={() => setClubModalOpen(false)}>
        <form onSubmit={handleSaveClub} className="space-y-4">
          <div className="grid grid-cols-1 sm:grid-cols-3 gap-3">
            <div className="sm:col-span-2 space-y-1">
              <label className="block text-[13px] font-medium text-[#111827]">Nom du club</label>
              <input
                required
                value={clubForm.nom}
                onChange={(e) => setClubForm({ ...clubForm, nom: e.target.value })}
                className="control-input w-full"
              />
            </div>
            <div className="space-y-1">
              <label className="block text-[13px] font-medium text-[#111827]">Sigle</label>
              <input
                value={clubForm.sigle}
                onChange={(e) => setClubForm({ ...clubForm, sigle: e.target.value })}
                className="control-input w-full font-mono-tabular"
              />
            </div>
          </div>
          <div className="grid grid-cols-1 sm:grid-cols-2 gap-3">
            <div className="space-y-1">
              <label className="block text-[13px] font-medium text-[#111827]">Domaine</label>
              <select
                value={clubForm.domaine}
                onChange={(e) => setClubForm({ ...clubForm, domaine: e.target.value })}
                className="control-input w-full"
              >
                {CLUB_DOMAINS.map((d) => (
                  <option key={d} value={d}>{d}</option>
                ))}
              </select>
            </div>
            <div className="space-y-1">
              <label className="block text-[13px] font-medium text-[#111827]">E-mail de contact</label>
              <input
                type="email"
                value={clubForm.email_contact}
                onChange={(e) => setClubForm({ ...clubForm, email_contact: e.target.value })}
                className="control-input w-full"
              />
            </div>
          </div>
          <div className="space-y-1">
            <label className="block text-[13px] font-medium text-[#111827]">Présentation</label>
            <textarea
              rows={3}
              value={clubForm.description}
              onChange={(e) => setClubForm({ ...clubForm, description: e.target.value })}
              className="control-textarea w-full"
            />
          </div>
          <div className="flex justify-end gap-2 pt-2">
            <button type="button" onClick={() => setClubModalOpen(false)} className="btn-secondary">Annuler</button>
            <button type="submit" disabled={saving} className="btn-primary">Créer</button>
          </div>
        </form>
      </Modal>

      <div className="hidden" aria-hidden="true">
        <Calendar size={14} />
      </div>
    </div>
  );
}
