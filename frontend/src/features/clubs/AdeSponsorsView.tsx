import { useCallback, useEffect, useState, type FormEvent } from 'react';
import { AlertCircle, Download, Plus, Trash2, UserPlus } from 'lucide-react';
import { Modal } from '../../components/Modal';
import {
  addAdeMember,
  ApiError,
  createSponsor,
  createSponsorship,
  fetchAdeMembers,
  fetchAdes,
  fetchClubs,
  fetchPdfDocument,
  fetchSponsors,
  fetchSponsorships,
  fetchStudents,
  removeAdeMember,
  triggerBlobDownload,
} from '../../lib/api';
import { formatShortDate, resolveUploadUrl } from '../../lib/format';
import type {
  AdeItem,
  AdeMember,
  ClubItem,
  SponsorItem,
  SponsorshipItem,
  StudentItem,
  UserProfile,
} from '../../types/api';

interface AdeSponsorsViewProps {
  user: UserProfile;
}

export function AdeSponsorsView({ user }: AdeSponsorsViewProps) {
  const canManage =
    user.permissions.includes('CLUB_GERER') &&
    user.role_code !== 'PRESIDENT' &&
    user.role_code !== 'BUREAU';

  const [tab, setTab] = useState<'ade' | 'sponsors'>('ade');
  const [ades, setAdes] = useState<AdeItem[]>([]);
  const [selectedAdeId, setSelectedAdeId] = useState<number | null>(null);
  const [adeMembers, setAdeMembers] = useState<AdeMember[]>([]);

  const [sponsors, setSponsors] = useState<SponsorItem[]>([]);
  const [sponsorships, setSponsorships] = useState<SponsorshipItem[]>([]);
  const [clubs, setClubs] = useState<ClubItem[]>([]);
  const [students, setStudents] = useState<StudentItem[]>([]);

  const [error, setError] = useState<string | null>(null);
  const [saving, setSaving] = useState(false);

  const [adeMemberModal, setAdeMemberModal] = useState(false);
  const [adeMemberForm, setAdeMemberForm] = useState({
    id_etudiant: '' as number | '',
    fonction: 'Membre du bureau',
    date_debut: new Date().toISOString().slice(0, 10),
  });

  const [sponsorModal, setSponsorModal] = useState(false);
  const [sponsorForm, setSponsorForm] = useState({
    civilite: 'M.' as 'M.' | 'Mme',
    nom: '',
    prenom: '',
    fonction: 'Enseignant-chercheur',
    departement: 'Génie Informatique',
    email: '',
    telephone: '',
  });

  const [linkModal, setLinkModal] = useState(false);
  const [linkForm, setLinkForm] = useState({
    id_parrain: '' as number | '',
    targetType: 'club' as 'club' | 'ade',
    id_club: '' as number | '',
    id_ade: '' as number | '',
    date_debut: new Date().toISOString().slice(0, 10),
  });

  const loadAll = useCallback(async () => {
    setError(null);
    try {
      const [adeRes, sponsorRes, spRes, clubsRes] = await Promise.all([
        fetchAdes(),
        fetchSponsors(),
        fetchSponsorships(),
        fetchClubs({ limit: 100 }),
      ]);
      setAdes(adeRes.items);
      setSponsors(sponsorRes.items);
      setSponsorships(spRes);
      setClubs(clubsRes.items);

      const firstAde = adeRes.items[0]?.id_ade ?? null;
      setSelectedAdeId((prev) => prev ?? firstAde);
    } catch (err) {
      setError(err instanceof ApiError ? err.message : 'Erreur lors du chargement.');
    }
  }, []);

  useEffect(() => {
    void loadAll();
  }, [loadAll]);

  useEffect(() => {
    if (!selectedAdeId) return;
    fetchAdeMembers(selectedAdeId)
      .then(setAdeMembers)
      .catch(() => {});
  }, [selectedAdeId]);

  async function ensureStudents() {
    if (students.length) return;
    const res = await fetchStudents({ actif: true, limit: 100 });
    setStudents(res.items);
  }

  async function handleAddAdeMember(e: FormEvent) {
    e.preventDefault();
    if (!selectedAdeId || !adeMemberForm.id_etudiant) return;
    setSaving(true);
    setError(null);
    try {
      await addAdeMember(selectedAdeId, {
        id_etudiant: Number(adeMemberForm.id_etudiant),
        fonction: adeMemberForm.fonction,
        date_debut: adeMemberForm.date_debut,
      });
      setAdeMemberModal(false);
      setAdeMembers(await fetchAdeMembers(selectedAdeId));
    } catch (err) {
      setError(err instanceof ApiError ? err.message : 'Ajout impossible.');
    } finally {
      setSaving(false);
    }
  }

  async function handleRemoveAdeMember(studentId: number) {
    if (!selectedAdeId) return;
    try {
      await removeAdeMember(selectedAdeId, studentId);
      setAdeMembers(await fetchAdeMembers(selectedAdeId));
    } catch (err) {
      setError(err instanceof ApiError ? err.message : 'Suppression impossible.');
    }
  }

  async function handleAdePdf() {
    if (!selectedAdeId) return;
    try {
      const pdf = await fetchPdfDocument(
        `/documents/trombinoscope/ade?id_ade=${selectedAdeId}`,
        `trombinoscope_ade_${selectedAdeId}.pdf`,
      );
      triggerBlobDownload(pdf.blob, pdf.filename);
      setTimeout(() => URL.revokeObjectURL(pdf.url), 3000);
    } catch (err) {
      setError(err instanceof ApiError ? err.message : 'Erreur lors du téléchargement PDF.');
    }
  }

  async function handleCreateSponsor(e: FormEvent) {
    e.preventDefault();
    setSaving(true);
    setError(null);
    try {
      await createSponsor({
        ...sponsorForm,
        telephone: sponsorForm.telephone.trim() || null,
      });
      setSponsorModal(false);
      setSponsorForm({
        civilite: 'M.',
        nom: '',
        prenom: '',
        fonction: 'Enseignant-chercheur',
        departement: 'Génie Informatique',
        email: '',
        telephone: '',
      });
      await loadAll();
    } catch (err) {
      setError(err instanceof ApiError ? err.message : 'Création impossible.');
    } finally {
      setSaving(false);
    }
  }

  async function handleCreateSponsorship(e: FormEvent) {
    e.preventDefault();
    if (!linkForm.id_parrain) return;
    setSaving(true);
    setError(null);
    try {
      await createSponsorship({
        id_parrain: Number(linkForm.id_parrain),
        id_club: linkForm.targetType === 'club' ? Number(linkForm.id_club) : null,
        id_ade: linkForm.targetType === 'ade' ? Number(linkForm.id_ade) : null,
        date_debut: linkForm.date_debut,
      });
      setLinkModal(false);
      await loadAll();
    } catch (err) {
      setError(err instanceof ApiError ? err.message : 'Affectation impossible.');
    } finally {
      setSaving(false);
    }
  }

  const currentAde = ades.find((a) => a.id_ade === selectedAdeId) || null;

  return (
    <div className="space-y-6 view-enter">
      <div className="flex flex-wrap items-center justify-between gap-3">
        <div className="inline-flex rounded-lg border border-[#111827]/10 bg-white p-1 gap-1">
          <button
            type="button"
            onClick={() => setTab('ade')}
            className={[
              'h-8 px-3.5 rounded-md text-[13px] cursor-pointer transition-colors duration-150',
              tab === 'ade' ? 'bg-[#edf1f6] text-[#111827] font-medium' : 'text-[#6b7487] hover:text-[#111827]',
            ].join(' ')}
          >
            Bureau ADE
          </button>
          <button
            type="button"
            onClick={() => setTab('sponsors')}
            className={[
              'h-8 px-3.5 rounded-md text-[13px] cursor-pointer transition-colors duration-150',
              tab === 'sponsors' ? 'bg-[#edf1f6] text-[#111827] font-medium' : 'text-[#6b7487] hover:text-[#111827]',
            ].join(' ')}
          >
            Marraines et parrains ({sponsors.length})
          </button>
        </div>

        {tab === 'ade' ? (
          <div className="flex flex-wrap items-center gap-2">
            <select
              value={selectedAdeId ?? ''}
              onChange={(e) => setSelectedAdeId(Number(e.target.value))}
              className="control-input font-mono-tabular text-[13px]"
            >
              {ades.map((a) => (
                <option key={a.id_ade} value={a.id_ade}>
                  {a.nom} ({a.annee_univ})
                </option>
              ))}
            </select>
            <button type="button" onClick={() => void handleAdePdf()} className="btn-secondary">
              <Download size={15} strokeWidth={1.5} />
              <span>Trombinoscope PDF</span>
            </button>
            {canManage && (
              <button
                type="button"
                onClick={() => {
                  void ensureStudents();
                  setAdeMemberModal(true);
                }}
                className="btn-primary"
              >
                <UserPlus size={15} strokeWidth={1.5} />
                <span>Ajouter un membre</span>
              </button>
            )}
          </div>
        ) : (
          canManage && (
            <div className="flex flex-wrap items-center gap-2">
              <button
                type="button"
                onClick={() => {
                  setLinkForm({
                    id_parrain: sponsors[0]?.id_parrain ?? '',
                    targetType: 'club',
                    id_club: clubs[0]?.id_club ?? '',
                    id_ade: ades[0]?.id_ade ?? '',
                    date_debut: new Date().toISOString().slice(0, 10),
                  });
                  setLinkModal(true);
                }}
                className="btn-secondary"
              >
                Affecter un parrainage
              </button>
              <button type="button" onClick={() => setSponsorModal(true)} className="btn-primary">
                <Plus size={15} strokeWidth={1.5} />
                <span>Nouveau parrain</span>
              </button>
            </div>
          )
        )}
      </div>

      {error && (
        <div role="alert" className="rounded-xl border border-[#dc2626]/20 bg-[#dc2626]/5 px-4 py-3 flex items-start gap-2.5 text-[13px] text-[#dc2626]">
          <AlertCircle size={16} strokeWidth={1.5} className="shrink-0 mt-0.5" />
          <span>{error}</span>
        </div>
      )}

      {tab === 'ade' ? (
        <section className="surface-card p-6 space-y-5">
          {currentAde && (
            <div className="flex flex-wrap items-center justify-between gap-3 border-b border-[#111827]/8 pb-4">
              <div>
                <h2 className="text-[16px] font-medium text-[#111827]">{currentAde.nom}</h2>
                <p className="text-[13px] text-[#6b7487]">
                  Année universitaire {currentAde.annee_univ} · du {formatShortDate(currentAde.date_debut)} au {formatShortDate(currentAde.date_fin)}
                </p>
              </div>
              <span className="stamp-ref">{adeMembers.length} membres</span>
            </div>
          )}

          {adeMembers.length === 0 ? (
            <p className="py-10 text-center text-[13px] text-[#6b7487]">Aucun membre dans ce bureau ADE</p>
          ) : (
            <div className="grid grid-cols-2 sm:grid-cols-3 md:grid-cols-4 lg:grid-cols-5 gap-4">
              {adeMembers.map((m) => {
                const photoUrl = resolveUploadUrl(m.photo_path);
                const initials = `${m.prenom?.[0] || ''}${m.nom?.[0] || ''}`.toUpperCase();
                return (
                  <div
                    key={`${m.id_etudiant}-${m.date_debut}`}
                    className="rounded-xl border border-[#111827]/8 bg-[#f5f7fa] p-4 text-center flex flex-col justify-between gap-3"
                  >
                    <div className="space-y-2">
                      <div className="w-16 h-16 mx-auto rounded-lg bg-white border border-[#111827]/8 overflow-hidden flex items-center justify-center">
                        {photoUrl ? (
                          <img src={photoUrl} alt={`${m.prenom} ${m.nom}`} className="w-full h-full object-cover" />
                        ) : (
                          <span className="font-mono-tabular text-[15px] font-medium text-[#4b5565]">{initials}</span>
                        )}
                      </div>
                      <div>
                        <p className="text-[13px] font-medium text-[#111827]">{m.prenom} {m.nom}</p>
                        <p className="text-[12px] text-[#004b87]">{m.fonction}</p>
                        <p className="text-[11px] text-[#6b7487]">{m.filiere} · {m.annee_etude}A</p>
                      </div>
                    </div>
                    {canManage && (
                      <button
                        type="button"
                        onClick={() => void handleRemoveAdeMember(m.id_etudiant)}
                        className="btn-compact w-full text-[#dc2626]"
                      >
                        <Trash2 size={13} strokeWidth={1.5} />
                        <span>Retirer</span>
                      </button>
                    )}
                  </div>
                );
              })}
            </div>
          )}
        </section>
      ) : (
        <div className="grid grid-cols-1 lg:grid-cols-12 gap-6">
          <section className="lg:col-span-7 surface-card overflow-hidden">
            <div className="px-5 py-3.5 border-b border-[#111827]/8">
              <h2 className="text-[15px] font-medium text-[#111827]">Marraines et parrains encadrants</h2>
            </div>
            <div className="divide-y divide-[#111827]/6">
              {sponsors.map((sp) => (
                <div key={sp.id_parrain} className="px-5 py-3.5 flex flex-wrap items-center justify-between gap-3">
                  <div>
                    <p className="text-[14px] font-medium text-[#111827]">
                      {sp.civilite ? `${sp.civilite} ` : ''}{sp.prenom} {sp.nom}
                    </p>
                    <p className="text-[12px] text-[#6b7487]">
                      {[sp.fonction, sp.departement].filter(Boolean).join(' · ')}
                    </p>
                  </div>
                  <div className="text-right text-[12px] text-[#4b5565]">
                    <p>{sp.email}</p>
                    {sp.telephone && <p className="font-mono-tabular text-[#6b7487]">{sp.telephone}</p>}
                  </div>
                </div>
              ))}
            </div>
          </section>

          <section className="lg:col-span-5 surface-card overflow-hidden">
            <div className="px-5 py-3.5 border-b border-[#111827]/8">
              <h2 className="text-[15px] font-medium text-[#111827]">Parrainages en cours</h2>
            </div>
            <div className="divide-y divide-[#111827]/6">
              {sponsorships.length === 0 ? (
                <p className="py-8 text-center text-[13px] text-[#6b7487]">Aucun parrainage enregistré</p>
              ) : (
                sponsorships.map((item) => {
                  const sponsor = sponsors.find((s) => s.id_parrain === item.id_parrain);
                  return (
                    <div key={item.id_parrainage} className="px-5 py-3.5 flex items-center justify-between gap-3 text-[13px]">
                      <div className="min-w-0">
                        <p className="font-medium text-[#111827] truncate">
                          {item.club_nom || item.ade_nom || 'Structure'}
                        </p>
                        <p className="text-[12px] text-[#6b7487] truncate">
                          {sponsor ? `${sponsor.civilite ?? ''} ${sponsor.prenom} ${sponsor.nom}`.trim() : `Encadrant #${item.id_parrain}`}
                        </p>
                      </div>
                      <span className="font-mono-tabular text-[12px] text-[#6b7487] shrink-0">
                        {formatShortDate(item.date_debut)}
                      </span>
                    </div>
                  );
                })
              )}
            </div>
          </section>
        </div>
      )}

      <Modal open={adeMemberModal} title="Ajouter un membre au bureau ADE" onClose={() => setAdeMemberModal(false)}>
        <form onSubmit={handleAddAdeMember} className="space-y-4">
          <div className="space-y-1">
            <label className="block text-[13px] font-medium text-[#111827]">Étudiant</label>
            <select
              required
              value={adeMemberForm.id_etudiant}
              onChange={(e) => setAdeMemberForm({ ...adeMemberForm, id_etudiant: Number(e.target.value) })}
              className="control-input w-full"
            >
              <option value="">Sélectionner un étudiant</option>
              {students.map((s) => (
                <option key={s.id_etudiant} value={s.id_etudiant}>
                  {s.nom} {s.prenom} — {s.cne_massar}
                </option>
              ))}
            </select>
          </div>
          <div className="space-y-1">
            <label className="block text-[13px] font-medium text-[#111827]">Fonction</label>
            <input
              required
              value={adeMemberForm.fonction}
              onChange={(e) => setAdeMemberForm({ ...adeMemberForm, fonction: e.target.value })}
              className="control-input w-full"
            />
          </div>
          <div className="space-y-1">
            <label className="block text-[13px] font-medium text-[#111827]">Date de début</label>
            <input
              type="date"
              required
              value={adeMemberForm.date_debut}
              onChange={(e) => setAdeMemberForm({ ...adeMemberForm, date_debut: e.target.value })}
              className="control-input w-full font-mono-tabular"
            />
          </div>
          <div className="flex justify-end gap-2 pt-2">
            <button type="button" onClick={() => setAdeMemberModal(false)} className="btn-secondary">Annuler</button>
            <button type="submit" disabled={saving} className="btn-primary">Ajouter</button>
          </div>
        </form>
      </Modal>

      <Modal open={sponsorModal} title="Nouvelle marraine / nouveau parrain" onClose={() => setSponsorModal(false)}>
        <form onSubmit={handleCreateSponsor} className="space-y-4">
          <div className="grid grid-cols-1 sm:grid-cols-3 gap-3">
            <div className="space-y-1">
              <label className="block text-[13px] font-medium text-[#111827]">Civilité</label>
              <select
                value={sponsorForm.civilite}
                onChange={(e) => setSponsorForm({ ...sponsorForm, civilite: e.target.value as 'M.' | 'Mme' })}
                className="control-input w-full"
              >
                <option value="M.">M.</option>
                <option value="Mme">Mme</option>
              </select>
            </div>
            <div className="space-y-1">
              <label className="block text-[13px] font-medium text-[#111827]">Nom</label>
              <input required value={sponsorForm.nom} onChange={(e) => setSponsorForm({ ...sponsorForm, nom: e.target.value })} className="control-input w-full" />
            </div>
            <div className="space-y-1">
              <label className="block text-[13px] font-medium text-[#111827]">Prénom</label>
              <input required value={sponsorForm.prenom} onChange={(e) => setSponsorForm({ ...sponsorForm, prenom: e.target.value })} className="control-input w-full" />
            </div>
          </div>
          <div className="grid grid-cols-1 sm:grid-cols-2 gap-3">
            <div className="space-y-1">
              <label className="block text-[13px] font-medium text-[#111827]">Fonction</label>
              <input value={sponsorForm.fonction} onChange={(e) => setSponsorForm({ ...sponsorForm, fonction: e.target.value })} className="control-input w-full" />
            </div>
            <div className="space-y-1">
              <label className="block text-[13px] font-medium text-[#111827]">Département</label>
              <input value={sponsorForm.departement} onChange={(e) => setSponsorForm({ ...sponsorForm, departement: e.target.value })} className="control-input w-full" />
            </div>
          </div>
          <div className="grid grid-cols-1 sm:grid-cols-2 gap-3">
            <div className="space-y-1">
              <label className="block text-[13px] font-medium text-[#111827]">E-mail</label>
              <input type="email" required value={sponsorForm.email} onChange={(e) => setSponsorForm({ ...sponsorForm, email: e.target.value })} className="control-input w-full" />
            </div>
            <div className="space-y-1">
              <label className="block text-[13px] font-medium text-[#111827]">Téléphone</label>
              <input value={sponsorForm.telephone} onChange={(e) => setSponsorForm({ ...sponsorForm, telephone: e.target.value })} className="control-input w-full font-mono-tabular" />
            </div>
          </div>
          <div className="flex justify-end gap-2 pt-2">
            <button type="button" onClick={() => setSponsorModal(false)} className="btn-secondary">Annuler</button>
            <button type="submit" disabled={saving} className="btn-primary">Enregistrer</button>
          </div>
        </form>
      </Modal>

      <Modal open={linkModal} title="Affecter un parrainage" onClose={() => setLinkModal(false)}>
        <form onSubmit={handleCreateSponsorship} className="space-y-4">
          <div className="space-y-1">
            <label className="block text-[13px] font-medium text-[#111827]">Marraine / Parrain</label>
            <select
              required
              value={linkForm.id_parrain}
              onChange={(e) => setLinkForm({ ...linkForm, id_parrain: Number(e.target.value) })}
              className="control-input w-full"
            >
              {sponsors.map((s) => (
                <option key={s.id_parrain} value={s.id_parrain}>
                  {s.civilite ? `${s.civilite} ` : ''}{s.prenom} {s.nom}
                </option>
              ))}
            </select>
          </div>
          <div className="space-y-1">
            <label className="block text-[13px] font-medium text-[#111827]">Structure parrainée</label>
            <div className="flex gap-2">
              <button
                type="button"
                onClick={() => setLinkForm({ ...linkForm, targetType: 'club' })}
                className={linkForm.targetType === 'club' ? 'btn-primary flex-1' : 'btn-secondary flex-1'}
              >
                Un club
              </button>
              <button
                type="button"
                onClick={() => setLinkForm({ ...linkForm, targetType: 'ade' })}
                className={linkForm.targetType === 'ade' ? 'btn-primary flex-1' : 'btn-secondary flex-1'}
              >
                Le bureau ADE
              </button>
            </div>
          </div>
          {linkForm.targetType === 'club' ? (
            <div className="space-y-1">
              <label className="block text-[13px] font-medium text-[#111827]">Club</label>
              <select
                required
                value={linkForm.id_club}
                onChange={(e) => setLinkForm({ ...linkForm, id_club: Number(e.target.value) })}
                className="control-input w-full"
              >
                {clubs.map((c) => (
                  <option key={c.id_club} value={c.id_club}>{c.nom}</option>
                ))}
              </select>
            </div>
          ) : (
            <div className="space-y-1">
              <label className="block text-[13px] font-medium text-[#111827]">Bureau ADE</label>
              <select
                required
                value={linkForm.id_ade}
                onChange={(e) => setLinkForm({ ...linkForm, id_ade: Number(e.target.value) })}
                className="control-input w-full"
              >
                {ades.map((a) => (
                  <option key={a.id_ade} value={a.id_ade}>{a.nom} ({a.annee_univ})</option>
                ))}
              </select>
            </div>
          )}
          <div className="space-y-1">
            <label className="block text-[13px] font-medium text-[#111827]">Date de début</label>
            <input
              type="date"
              required
              value={linkForm.date_debut}
              onChange={(e) => setLinkForm({ ...linkForm, date_debut: e.target.value })}
              className="control-input w-full font-mono-tabular"
            />
          </div>
          <div className="flex justify-end gap-2 pt-2">
            <button type="button" onClick={() => setLinkModal(false)} className="btn-secondary">Annuler</button>
            <button type="submit" disabled={saving} className="btn-primary">Affecter</button>
          </div>
        </form>
      </Modal>
    </div>
  );
}
