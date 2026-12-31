import { useCallback, useEffect, useRef, useState, type ChangeEvent, type FormEvent } from 'react';
import {
  AlertCircle,
  Camera,
  CheckCircle2,
  Edit3,
  Plus,
  RotateCcw,
  Search,
  Upload,
  UserX,
} from 'lucide-react';
import { Modal } from '../../components/Modal';
import { StatusBadge } from '../../components/StatusBadge';
import {
  ApiError,
  createStudent,
  deleteStudent,
  fetchStudents,
  importStudentsCsv,
  reactivateStudent,
  updateStudent,
  uploadStudentPhoto,
} from '../../lib/api';
import { resolveUploadUrl, ROLE_LABELS } from '../../lib/format';
import type { ImportStudentsResult, StudentItem, UserProfile } from '../../types/api';

interface StudentsViewProps {
  user: UserProfile;
}

type StatusFilter = 'active' | 'inactive' | 'all';

const EMPTY_FORM = {
  cne_massar: '',
  nom: '',
  prenom: '',
  filiere: 'Génie Informatique',
  annee_etude: 1,
  email: '',
  telephone: '',
};

export function StudentsView({ user }: StudentsViewProps) {
  const canManage =
    user.permissions.includes('MEMBRE_GERER') &&
    user.role_code !== 'PRESIDENT' &&
    user.role_code !== 'BUREAU';

  const [students, setStudents] = useState<StudentItem[]>([]);
  const [total, setTotal] = useState(0);
  const [search, setSearch] = useState('');
  const [filterYear, setFilterYear] = useState<string>('');
  const [statusFilter, setStatusFilter] = useState<StatusFilter>('active');
  const [loading, setLoading] = useState(true);
  const [error, setError] = useState<string | null>(null);
  const [notice, setNotice] = useState<string | null>(null);

  const [formOpen, setFormOpen] = useState(false);
  const [editingStudent, setEditingStudent] = useState<StudentItem | null>(null);
  const [form, setForm] = useState(EMPTY_FORM);
  const [saving, setSaving] = useState(false);

  const [importOpen, setImportOpen] = useState(false);
  const [importReport, setImportReport] = useState<ImportStudentsResult | null>(null);
  const [importing, setImporting] = useState(false);

  const photoInputRef = useRef<HTMLInputElement>(null);
  const [photoTargetId, setPhotoTargetId] = useState<number | null>(null);

  const load = useCallback(async () => {
    setLoading(true);
    setError(null);
    try {
      const actifParam =
        statusFilter === 'active' ? true : statusFilter === 'inactive' ? false : undefined;
      const res = await fetchStudents({
        q: search || undefined,
        annee_etude: filterYear ? Number(filterYear) : undefined,
        actif: actifParam,
        limit: 100,
      });
      setStudents(res.items);
      setTotal(res.total);
    } catch (err) {
      setError(err instanceof ApiError ? err.message : 'Erreur lors du chargement des étudiants.');
    } finally {
      setLoading(false);
    }
  }, [search, filterYear, statusFilter]);

  useEffect(() => {
    void load();
  }, [load]);

  function openCreateModal() {
    setEditingStudent(null);
    setForm(EMPTY_FORM);
    setFormOpen(true);
  }

  function openEditModal(st: StudentItem) {
    setEditingStudent(st);
    setForm({
      cne_massar: st.cne_massar,
      nom: st.nom,
      prenom: st.prenom,
      filiere: st.filiere,
      annee_etude: st.annee_etude,
      email: st.email,
      telephone: st.telephone || '',
    });
    setFormOpen(true);
  }

  async function handleSaveStudent(e: FormEvent) {
    e.preventDefault();
    setSaving(true);
    setError(null);
    setNotice(null);
    try {
      const payload = {
        ...form,
        cne_massar: form.cne_massar.trim(),
        nom: form.nom.trim(),
        prenom: form.prenom.trim(),
        filiere: form.filiere.trim(),
        email: form.email.trim(),
        telephone: form.telephone.trim() || null,
      };
      if (editingStudent) {
        await updateStudent(editingStudent.id_etudiant, payload);
        setNotice(`Fiche de ${payload.prenom} ${payload.nom} mise à jour.`);
      } else {
        await createStudent(payload);
        setNotice(
          `Étudiant ajouté. Un compte a été créé automatiquement avec l’e-mail ${payload.email.toLowerCase()} (mot de passe initial : ENSET@${payload.cne_massar}, à modifier à la première connexion).`,
        );
      }
      setFormOpen(false);
      setEditingStudent(null);
      setForm(EMPTY_FORM);
      await load();
    } catch (err) {
      setError(err instanceof ApiError ? err.message : 'Enregistrement impossible.');
    } finally {
      setSaving(false);
    }
  }

  async function handleCsvChange(e: ChangeEvent<HTMLInputElement>) {
    const file = e.target.files?.[0];
    if (!file) return;
    setImporting(true);
    setError(null);
    setNotice(null);
    try {
      const report = await importStudentsCsv(file);
      setImportReport(report);
      if (report.inseres > 0) {
        setNotice(
          `${report.inseres} étudiant(s) importé(s) avec création automatique des comptes associés.`,
        );
      }
      await load();
    } catch (err) {
      setError(err instanceof ApiError ? err.message : 'Échec de l’import CSV.');
    } finally {
      setImporting(false);
      e.target.value = '';
    }
  }

  async function handlePhotoSelected(e: ChangeEvent<HTMLInputElement>) {
    const file = e.target.files?.[0];
    if (!file || !photoTargetId) return;
    setError(null);
    try {
      await uploadStudentPhoto(photoTargetId, file);
      await load();
    } catch (err) {
      setError(err instanceof ApiError ? err.message : 'Échec de l’envoi de la photo.');
    } finally {
      setPhotoTargetId(null);
      e.target.value = '';
    }
  }

  async function handleDeactivate(st: StudentItem) {
    setError(null);
    setNotice(null);
    try {
      await deleteStudent(st.id_etudiant);
      setNotice(
        `${st.prenom} ${st.nom} a été désactivé(e) (compte suspendu et adhésions clôturées). Vous pouvez le/la réactiver depuis le filtre « Désactivés ».`,
      );
      await load();
    } catch (err) {
      setError(err instanceof ApiError ? err.message : 'Désactivation impossible.');
    }
  }

  async function handleReactivate(st: StudentItem) {
    setError(null);
    setNotice(null);
    try {
      await reactivateStudent(st.id_etudiant);
      setNotice(`${st.prenom} ${st.nom} et son compte ont été réactivés.`);
      await load();
    } catch (err) {
      setError(err instanceof ApiError ? err.message : 'Réactivation impossible.');
    }
  }

  const countLabel =
    statusFilter === 'active'
      ? `${total} étudiants actifs`
      : statusFilter === 'inactive'
        ? `${total} étudiants désactivés`
        : `${total} étudiants au total`;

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
              placeholder="Nom, prénom, CNE ou e-mail"
              className="control-input pl-8 w-[260px]"
            />
          </div>
          <select
            aria-label="Filtrer par année d'étude"
            value={filterYear}
            onChange={(e) => setFilterYear(e.target.value)}
            className="control-input"
          >
            <option value="">Toutes les années</option>
            <option value="1">1re année</option>
            <option value="2">2e année</option>
            <option value="3">3e année</option>
            <option value="4">4e année</option>
            <option value="5">5e année</option>
          </select>
          <select
            aria-label="Filtrer par statut"
            value={statusFilter}
            onChange={(e) => setStatusFilter(e.target.value as StatusFilter)}
            className="control-input"
          >
            <option value="active">Actifs</option>
            <option value="inactive">Désactivés</option>
            <option value="all">Tous les statuts</option>
          </select>
        </div>

        {canManage && (
          <div className="flex flex-wrap items-center gap-2">
            <button
              type="button"
              onClick={() => {
                setImportReport(null);
                setImportOpen(true);
              }}
              className="btn-secondary"
            >
              <Upload size={15} strokeWidth={1.5} />
              <span>Importer CSV</span>
            </button>
            <button type="button" onClick={openCreateModal} className="btn-primary">
              <Plus size={16} strokeWidth={1.5} />
              <span>Nouvel étudiant</span>
            </button>
          </div>
        )}
      </div>

      {error && (
        <div role="alert" className="rounded-xl border border-[#dc2626]/20 bg-[#dc2626]/5 px-4 py-3 flex items-start gap-2.5 text-[13px] text-[#dc2626]">
          <AlertCircle size={16} strokeWidth={1.5} className="shrink-0 mt-0.5" />
          <span>{error}</span>
        </div>
      )}

      {notice && (
        <div className="rounded-xl border border-[#16a34a]/25 bg-[#16a34a]/5 px-4 py-3 flex items-start gap-2.5 text-[13px] text-[#16a34a]">
          <CheckCircle2 size={16} strokeWidth={1.5} className="shrink-0 mt-0.5" />
          <span>{notice}</span>
        </div>
      )}

      <input
        ref={photoInputRef}
        type="file"
        accept="image/jpeg,image/png"
        className="hidden"
        onChange={(e) => void handlePhotoSelected(e)}
      />

      <section className="surface-card overflow-hidden">
        <div className="px-5 py-3.5 border-b border-[#111827]/8 flex items-center justify-between">
          <p className="text-[14px] font-medium text-[#111827]">Annuaire étudiant</p>
          <p className="text-[12px] text-[#6b7487] font-mono-tabular">{countLabel}</p>
        </div>

        {loading ? (
          <div className="py-12 text-center text-[13px] text-[#6b7487]">Chargement</div>
        ) : students.length === 0 ? (
          <div className="py-12 text-center text-[13px] text-[#6b7487]">Aucun étudiant trouvé</div>
        ) : (
          <div className="overflow-x-auto">
            <table className="w-full border-collapse text-left">
              <thead>
                <tr className="border-b border-[#111827]/8 text-[12px] text-[#6b7487]">
                  <th className="py-2.5 pl-5 pr-3 font-medium">Étudiant</th>
                  <th className="py-2.5 px-3 font-medium">CNE / Massar</th>
                  <th className="py-2.5 px-3 font-medium">Filière</th>
                  <th className="py-2.5 px-3 font-medium">Rôle et clubs</th>
                  <th className="py-2.5 px-3 font-medium">Contact</th>
                  <th className="py-2.5 px-3 font-medium">Statut</th>
                  {canManage && <th className="py-2.5 pl-3 pr-5 font-medium text-right">Actions</th>}
                </tr>
              </thead>
              <tbody className="divide-y divide-[#111827]/6 text-[13px]">
                {students.map((st) => {
                  const photoUrl = resolveUploadUrl(st.photo_path);
                  const initials = `${st.prenom?.[0] || ''}${st.nom?.[0] || ''}`.toUpperCase();
                  const roleLabel = st.role_code ? (ROLE_LABELS[st.role_code] || st.role_code) : 'Étudiant';
                  const activeClubs = st.clubs_actifs || [];
                  return (
                    <tr key={st.id_etudiant} className="hover:bg-[#f5f7fa]">
                      <td className="py-2.5 pl-5 pr-3">
                        <div className="flex items-center gap-3">
                          <div className="w-8 h-8 rounded-lg bg-[#eceff4] overflow-hidden flex items-center justify-center shrink-0 border border-[#111827]/8">
                            {photoUrl ? (
                              <img src={photoUrl} alt={`${st.prenom} ${st.nom}`} className="w-full h-full object-cover" />
                            ) : (
                              <span className="font-mono-tabular text-[11px] text-[#4b5565]">{initials}</span>
                            )}
                          </div>
                          <span className="font-medium text-[#111827]">
                            {st.prenom} {st.nom}
                          </span>
                        </div>
                      </td>
                      <td className="py-2.5 px-3 font-mono-tabular text-[12px] text-[#4b5565]">{st.cne_massar}</td>
                      <td className="py-2.5 px-3 text-[#4b5565]">
                        {st.filiere} · {st.annee_etude}A
                      </td>
                      <td className="py-2.5 px-3">
                        <p className="text-[12px] font-medium text-[#111827]">{roleLabel}</p>
                        {activeClubs.length > 0 && (
                          <p className="text-[11px] text-[#6b7487] font-mono-tabular">
                            {activeClubs.join(', ')}
                          </p>
                        )}
                      </td>
                      <td className="py-2.5 px-3 text-[#4b5565]">
                        <p>{st.email}</p>
                        {st.telephone && <p className="text-[12px] text-[#6b7487] font-mono-tabular">{st.telephone}</p>}
                      </td>
                      <td className="py-2.5 px-3">
                        <StatusBadge status={st.actif ? 'ACTIF' : 'DESACTIVE'} />
                      </td>
                      {canManage && (
                        <td className="py-2.5 pl-3 pr-5 text-right whitespace-nowrap">
                          <div className="inline-flex items-center gap-1.5">
                            <button
                              type="button"
                              onClick={() => openEditModal(st)}
                              className="btn-compact"
                              title="Modifier les informations"
                            >
                              <Edit3 size={14} strokeWidth={1.5} />
                            </button>
                            <button
                              type="button"
                              onClick={() => {
                                setPhotoTargetId(st.id_etudiant);
                                photoInputRef.current?.click();
                              }}
                              className="btn-compact"
                              title="Ajouter ou remplacer la photo"
                            >
                              <Camera size={14} strokeWidth={1.5} />
                            </button>
                            {st.actif ? (
                              <button
                                type="button"
                                onClick={() => void handleDeactivate(st)}
                                className="btn-compact text-[#dc2626]"
                                title="Désactiver cet étudiant"
                              >
                                <UserX size={14} strokeWidth={1.5} />
                              </button>
                            ) : (
                              <button
                                type="button"
                                onClick={() => void handleReactivate(st)}
                                className="btn-compact text-[#004b87]"
                                title="Réactiver cet étudiant"
                              >
                                <RotateCcw size={14} strokeWidth={1.5} />
                                <span>Réactiver</span>
                              </button>
                            )}
                          </div>
                        </td>
                      )}
                    </tr>
                  );
                })}
              </tbody>
            </table>
          </div>
        )}
      </section>

      <Modal
        open={formOpen}
        title={editingStudent ? 'Modifier la fiche étudiant' : 'Ajouter un étudiant'}
        subtitle={
          editingStudent
            ? 'Toute modification de l’e-mail est synchronisée avec le compte associé'
            : 'Un compte étudiant sera créé automatiquement (rôle attribué ensuite selon les mandats de club)'
        }
        onClose={() => {
          setFormOpen(false);
          setEditingStudent(null);
        }}
      >
        <form onSubmit={handleSaveStudent} className="space-y-4">
          <div className="grid grid-cols-1 sm:grid-cols-2 gap-3">
            <div className="space-y-1">
              <label className="block text-[13px] font-medium text-[#111827]">Nom</label>
              <input required value={form.nom} onChange={(e) => setForm({ ...form, nom: e.target.value })} className="control-input w-full" />
            </div>
            <div className="space-y-1">
              <label className="block text-[13px] font-medium text-[#111827]">Prénom</label>
              <input required value={form.prenom} onChange={(e) => setForm({ ...form, prenom: e.target.value })} className="control-input w-full" />
            </div>
          </div>
          <div className="grid grid-cols-1 sm:grid-cols-2 gap-3">
            <div className="space-y-1">
              <label className="block text-[13px] font-medium text-[#111827]">Code CNE / Massar</label>
              <input required value={form.cne_massar} onChange={(e) => setForm({ ...form, cne_massar: e.target.value })} className="control-input w-full font-mono-tabular" />
            </div>
            <div className="space-y-1">
              <label className="block text-[13px] font-medium text-[#111827]">Année d&apos;étude</label>
              <select
                value={form.annee_etude}
                onChange={(e) => setForm({ ...form, annee_etude: Number(e.target.value) })}
                className="control-input w-full"
              >
                {[1, 2, 3, 4, 5].map((y) => (
                  <option key={y} value={y}>{y}e année</option>
                ))}
              </select>
            </div>
          </div>
          <div className="space-y-1">
            <label className="block text-[13px] font-medium text-[#111827]">Filière</label>
            <input required value={form.filiere} onChange={(e) => setForm({ ...form, filiere: e.target.value })} className="control-input w-full" />
          </div>
          <div className="grid grid-cols-1 sm:grid-cols-2 gap-3">
            <div className="space-y-1">
              <label className="block text-[13px] font-medium text-[#111827]">E-mail</label>
              <input type="email" required value={form.email} onChange={(e) => setForm({ ...form, email: e.target.value })} className="control-input w-full" />
            </div>
            <div className="space-y-1">
              <label className="block text-[13px] font-medium text-[#111827]">Téléphone</label>
              <input value={form.telephone} onChange={(e) => setForm({ ...form, telephone: e.target.value })} className="control-input w-full font-mono-tabular" />
            </div>
          </div>
          {!editingStudent && (
            <p className="text-[12px] text-[#4b5565] rounded-lg bg-[#f5f7fa] px-3 py-2 border border-[#111827]/8">
              Identifiant de connexion : adresse e-mail saisie · Mot de passe initial :{' '}
              <span className="font-mono-tabular font-medium text-[#111827]">
                ENSET@{form.cne_massar.trim() || 'CNE'}
              </span>{' '}
              (changement demandé à la première connexion).
            </p>
          )}
          <div className="flex justify-end gap-2 pt-2">
            <button type="button" onClick={() => setFormOpen(false)} className="btn-secondary">Annuler</button>
            <button type="submit" disabled={saving} className="btn-primary">Enregistrer</button>
          </div>
        </form>
      </Modal>

      <Modal open={importOpen} title="Importer des étudiants (CSV)" subtitle="Colonnes attendues : cne_massar, nom, prenom, filiere, annee_etude, email, telephone, date_naissance" onClose={() => setImportOpen(false)} wide>
        <div className="space-y-4">
          <div className="rounded-xl border border-dashed border-[#111827]/20 bg-[#f5f7fa] p-6 text-center space-y-2">
            <p className="text-[13px] text-[#4b5565]">
              Sélectionnez un fichier CSV encodé en UTF-8 (max 5 Mo). Les comptes sont provisionnés automatiquement et les doublons sont listés dans le rapport.
            </p>
            <label className="btn-primary inline-flex cursor-pointer">
              <Upload size={15} strokeWidth={1.5} />
              <span>{importing ? 'Import en cours' : 'Choisir un fichier CSV'}</span>
              <input type="file" accept=".csv,text/csv" className="hidden" disabled={importing} onChange={(e) => void handleCsvChange(e)} />
            </label>
          </div>

          {importReport && (
            <div className="space-y-3">
              <div className="grid grid-cols-3 gap-3 text-center">
                <div className="rounded-lg bg-[#f5f7fa] p-3">
                  <p className="text-[12px] text-[#6b7487]">Lignes traitées</p>
                  <p className="font-mono-tabular text-[18px] font-medium text-[#111827]">{importReport.total}</p>
                </div>
                <div className="rounded-lg bg-[#16a34a]/5 p-3">
                  <p className="text-[12px] text-[#16a34a]">Importées</p>
                  <p className="font-mono-tabular text-[18px] font-medium text-[#16a34a]">{importReport.inseres}</p>
                </div>
                <div className="rounded-lg bg-[#dc2626]/5 p-3">
                  <p className="text-[12px] text-[#dc2626]">Rejetées</p>
                  <p className="font-mono-tabular text-[18px] font-medium text-[#dc2626]">{importReport.rejetes}</p>
                </div>
              </div>

              {importReport.lignes.length > 0 && (
                <div className="max-h-[240px] overflow-y-auto border border-[#111827]/8 rounded-lg">
                  <table className="w-full text-left text-[12px]">
                    <thead>
                      <tr className="border-b border-[#111827]/8 bg-[#f5f7fa] text-[#6b7487]">
                        <th className="py-2 px-3">CNE</th>
                        <th className="py-2 px-3">E-mail</th>
                        <th className="py-2 px-3">Résultat</th>
                        <th className="py-2 px-3">Motif</th>
                      </tr>
                    </thead>
                    <tbody className="divide-y divide-[#111827]/6">
                      {importReport.lignes.map((line, i) => (
                        <tr key={i}>
                          <td className="py-2 px-3 font-mono-tabular">{line.cne_massar || '—'}</td>
                          <td className="py-2 px-3">{line.email || '—'}</td>
                          <td className="py-2 px-3 font-medium">
                            <span className={line.statut === 'IMPORTEE' ? 'text-[#16a34a]' : 'text-[#dc2626]'}>
                              {line.statut === 'IMPORTEE' ? 'Importée' : 'Rejetée'}
                            </span>
                          </td>
                          <td className="py-2 px-3 text-[#4b5565]">{line.motif || '—'}</td>
                        </tr>
                      ))}
                    </tbody>
                  </table>
                </div>
              )}
            </div>
          )}
        </div>
      </Modal>
    </div>
  );
}
