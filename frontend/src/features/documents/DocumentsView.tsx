import { useCallback, useEffect, useMemo, useRef, useState } from 'react';
import {
  AlertCircle,
  Award,
  ClipboardList,
  Download,
  Eye,
  FileBadge,
  FileText,
  Image as ImageIcon,
  Printer,
  Search,
  Users,
} from 'lucide-react';
import {
  ApiError,
  fetchActivities,
  fetchAdes,
  fetchClubs,
  fetchGeneratedDocuments,
  fetchPdfDocument,
  fetchStudents,
  printPdfBlobUrl,
  triggerBlobDownload,
} from '../../lib/api';
import {
  DOC_TYPE_LABELS,
  formatDateTime,
  formatShortDate,
  STATUS_LABELS,
} from '../../lib/format';
import type {
  ActivityItem,
  AdeItem,
  ClubItem,
  GeneratedDocument,
  PdfPayload,
  StudentItem,
  UserProfile,
} from '../../types/api';

type GeneratorKind =
  | 'club_trombinoscope'
  | 'ade_trombinoscope'
  | 'poster'
  | 'authorization'
  | 'attendance'
  | 'certificate';

const ELIGIBLE_STATES = new Set(['VALIDEE', 'REALISEE', 'CLOTUREE', 'ARCHIVEE']);

interface DocumentsViewProps {
  user: UserProfile;
  initialClubTrombinoscopeId?: number | null;
  onConsumedInitialClub?: () => void;
}

export function DocumentsView({
  user,
  initialClubTrombinoscopeId,
  onConsumedInitialClub,
}: DocumentsViewProps) {
  const isStudent = user.role_code === 'ETUDIANT';
  const isRestrictedAdminDoc = user.role_code === 'ETUDIANT' || user.role_code === 'PARRAIN';

  const [kind, setKind] = useState<GeneratorKind>(isStudent ? 'certificate' : 'club_trombinoscope');
  const [clubs, setClubs] = useState<ClubItem[]>([]);
  const [ades, setAdes] = useState<AdeItem[]>([]);
  const [activities, setActivities] = useState<ActivityItem[]>([]);
  const [students, setStudents] = useState<StudentItem[]>([]);
  const [documents, setDocuments] = useState<GeneratedDocument[]>([]);

  const [selectedClubId, setSelectedClubId] = useState<number | ''>('');
  const [selectedAdeId, setSelectedAdeId] = useState<number | ''>('');
  const [selectedActivityId, setSelectedActivityId] = useState<number | ''>('');
  const [selectedStudentId, setSelectedStudentId] = useState<number | ''>(user.id_etudiant ?? '');

  const [filterType, setFilterType] = useState<string>('');
  const [searchQuery, setSearchQuery] = useState<string>('');

  const [preview, setPreview] = useState<PdfPayload | null>(null);
  const [busyAction, setBusyAction] = useState<string | null>(null);
  const [loadingData, setLoadingData] = useState(true);
  const [error, setError] = useState<string | null>(null);

  const previewUrlRef = useRef<string | null>(null);

  const replacePreview = useCallback((next: PdfPayload | null) => {
    if (previewUrlRef.current) {
      URL.revokeObjectURL(previewUrlRef.current);
    }
    previewUrlRef.current = next?.url ?? null;
    setPreview(next);
  }, []);

  useEffect(() => {
    return () => {
      if (previewUrlRef.current) {
        URL.revokeObjectURL(previewUrlRef.current);
      }
    };
  }, []);

  const loadDocumentsHistory = useCallback(async () => {
    const list = await fetchGeneratedDocuments({
      type: filterType || undefined,
      limit: 100,
    });
    setDocuments(list);
  }, [filterType]);

  useEffect(() => {
    let cancelled = false;
    async function bootstrap() {
      setLoadingData(true);
      setError(null);
      try {
        const [clubsRes, adesRes, actRes, studRes, docsRes] = await Promise.all([
          fetchClubs(),
          fetchAdes(),
          fetchActivities(),
          fetchStudents({ actif: true }),
          fetchGeneratedDocuments({ limit: 100 }),
        ]);
        if (cancelled) return;

        setClubs(clubsRes.items);
        setAdes(adesRes.items);
        setActivities(actRes.items);
        setStudents(studRes.items);
        setDocuments(docsRes);

        if (clubsRes.items.length) setSelectedClubId((prev) => prev || clubsRes.items[0].id_club);
        if (adesRes.items.length) setSelectedAdeId((prev) => prev || adesRes.items[0].id_ade);
        if (actRes.items.length) {
          const firstEligible = actRes.items.find((a) => ELIGIBLE_STATES.has(a.etat)) ?? actRes.items[0];
          setSelectedActivityId((prev) => prev || firstEligible.id_activite);
        }
        if (user.id_etudiant) {
          setSelectedStudentId(user.id_etudiant);
        } else if (studRes.items.length) {
          setSelectedStudentId((prev) => prev || studRes.items[0].id_etudiant);
        }
      } catch (err) {
        if (!cancelled) {
          setError(err instanceof ApiError ? err.message : 'Erreur lors du chargement des données.');
        }
      } finally {
        if (!cancelled) setLoadingData(false);
      }
    }
    void bootstrap();
    return () => {
      cancelled = true;
    };
  }, [user.id_etudiant]);

  useEffect(() => {
    if (!loadingData) {
      void loadDocumentsHistory().catch(() => {});
    }
  }, [filterType, loadingData, loadDocumentsHistory]);

  const executeGeneration = useCallback(
    async (
      targetKind: GeneratorKind,
      mode: 'preview' | 'download' | 'print',
      overrides?: { clubId?: number; adeId?: number; activityId?: number; studentId?: number },
    ) => {
      setError(null);
      const clubId = overrides?.clubId ?? selectedClubId;
      const adeId = overrides?.adeId ?? selectedAdeId;
      const activityId = overrides?.activityId ?? selectedActivityId;
      const studentId = isStudent ? user.id_etudiant : (overrides?.studentId ?? selectedStudentId);

      let endpoint = '';
      let fallbackName = 'document.pdf';

      if (targetKind === 'club_trombinoscope') {
        if (!clubId) return setError('Sélectionnez un club avant de générer le trombinoscope.');
        endpoint = `/documents/trombinoscope/club/${clubId}`;
        fallbackName = `trombinoscope_club_${clubId}.pdf`;
      } else if (targetKind === 'ade_trombinoscope') {
        endpoint = adeId ? `/documents/trombinoscope/ade?id_ade=${adeId}` : '/documents/trombinoscope/ade';
        fallbackName = `trombinoscope_ade_${adeId || 'courant'}.pdf`;
      } else if (targetKind === 'poster') {
        if (!activityId) return setError('Sélectionnez une activité pour générer l’affiche.');
        endpoint = `/documents/poster/${activityId}`;
        fallbackName = `affiche_activite_${activityId}.pdf`;
      } else if (targetKind === 'authorization') {
        if (!activityId) return setError('Sélectionnez une activité validée pour l’autorisation.');
        endpoint = `/documents/authorization/${activityId}`;
        fallbackName = `autorisation_activite_${activityId}.pdf`;
      } else if (targetKind === 'attendance') {
        if (!activityId) return setError('Sélectionnez une activité pour la feuille de présence.');
        endpoint = `/documents/attendance/${activityId}`;
        fallbackName = `presence_activite_${activityId}.pdf`;
      } else if (targetKind === 'certificate') {
        if (!activityId || !studentId) return setError('Sélectionnez une activité éligible et un étudiant.');
        endpoint = `/documents/certificate/${activityId}/${studentId}`;
        fallbackName = `attestation_${activityId}_${studentId}.pdf`;
      }

      setBusyAction(mode);
      try {
        const pdf = await fetchPdfDocument(endpoint, fallbackName);
        replacePreview(pdf);
        if (mode === 'download') {
          triggerBlobDownload(pdf.blob, pdf.filename);
        } else if (mode === 'print') {
          printPdfBlobUrl(pdf.url);
        }
        await loadDocumentsHistory();
      } catch (err) {
        setError(err instanceof ApiError ? err.message : 'Échec de la génération du document PDF.');
      } finally {
        setBusyAction(null);
      }
    },
    [
      isStudent,
      loadDocumentsHistory,
      replacePreview,
      selectedActivityId,
      selectedAdeId,
      selectedClubId,
      selectedStudentId,
      user.id_etudiant,
    ],
  );

  useEffect(() => {
    if (!initialClubTrombinoscopeId || loadingData) return;
    setKind('club_trombinoscope');
    setSelectedClubId(initialClubTrombinoscopeId);
    void executeGeneration('club_trombinoscope', 'preview', { clubId: initialClubTrombinoscopeId });
    onConsumedInitialClub?.();
  }, [initialClubTrombinoscopeId, loadingData, executeGeneration, onConsumedInitialClub]);

  async function handleExistingDoc(doc: GeneratedDocument, mode: 'preview' | 'download' | 'print') {
    setError(null);
    setBusyAction(`doc-${doc.id_document}-${mode}`);
    try {
      const pdf = await fetchPdfDocument(`/documents/${doc.id_document}/download`, `${doc.numero_reference}.pdf`);
      replacePreview(pdf);
      if (mode === 'download') {
        triggerBlobDownload(pdf.blob, pdf.filename);
      } else if (mode === 'print') {
        printPdfBlobUrl(pdf.url);
      }
    } catch (err) {
      setError(err instanceof ApiError ? err.message : 'Impossible de récupérer ce document.');
    } finally {
      setBusyAction(null);
    }
  }

  const eligibleActivities = useMemo(
    () => activities.filter((a) => ELIGIBLE_STATES.has(a.etat)),
    [activities],
  );

  const visibleActivities =
    kind === 'authorization' || kind === 'certificate' ? eligibleActivities : activities;

  useEffect(() => {
    if (!visibleActivities.length) return;
    const stillValid = visibleActivities.some((a) => a.id_activite === selectedActivityId);
    if (!stillValid) setSelectedActivityId(visibleActivities[0].id_activite);
  }, [visibleActivities, selectedActivityId]);

  const filteredDocuments = useMemo(() => {
    const q = searchQuery.trim().toLowerCase();
    if (!q) return documents;
    return documents.filter((doc) =>
      [
        doc.numero_reference,
        DOC_TYPE_LABELS[doc.type] || doc.type,
        doc.club_nom || '',
        doc.activite_titre || '',
        doc.genere_par_login || '',
      ]
        .join(' ')
        .toLowerCase()
        .includes(q),
    );
  }, [documents, searchQuery]);

  const generatorCatalog: Array<{
    id: GeneratorKind;
    label: string;
    detail: string;
    icon: typeof FileText;
    disabled?: boolean;
  }> = [
    { id: 'club_trombinoscope', label: 'Trombinoscope club', detail: 'Membres actifs en grille 12 photos par page', icon: Users },
    { id: 'ade_trombinoscope', label: 'Trombinoscope ADE', detail: 'Membres du bureau des étudiants', icon: Users },
    { id: 'poster', label: 'Affiche d’activité', detail: 'Affiche A4 avec date, salle et intervenants', icon: ImageIcon },
    { id: 'authorization', label: 'Autorisation d’activité', detail: 'Document officiel pour activité validée', icon: FileBadge, disabled: isRestrictedAdminDoc },
    { id: 'attendance', label: 'Feuille de présence', detail: 'Liste d’émargement imprimable', icon: ClipboardList, disabled: isRestrictedAdminDoc },
    { id: 'certificate', label: 'Attestation étudiant', detail: 'Certificat nominatif de participation', icon: Award },
  ];

  return (
    <div className="space-y-6 view-enter">
      {error && (
        <div role="alert" className="rounded-xl border border-[#dc2626]/20 bg-[#dc2626]/5 px-4 py-3 flex items-start gap-3 text-[13px] text-[#dc2626]">
          <AlertCircle size={16} strokeWidth={1.5} className="shrink-0 mt-0.5" />
          <span>{error}</span>
        </div>
      )}

      <div className="grid grid-cols-1 lg:grid-cols-12 gap-6 items-start">
        <section className="lg:col-span-7 surface-card p-6 space-y-5">
          <div>
            <h2 className="text-[16px] font-medium text-[#111827]">Générer un document PDF</h2>
            <p className="text-[13px] text-[#6b7487] mt-0.5">
              Choisissez un modèle, sélectionnez la cible puis prévisualisez ou téléchargez le document numéroté
            </p>
          </div>

          <div className="grid grid-cols-1 sm:grid-cols-2 gap-2.5" role="radiogroup" aria-label="Type de document">
            {generatorCatalog.map((item) => {
              const Icon = item.icon;
              const active = kind === item.id;
              return (
                <button
                  key={item.id}
                  type="button"
                  role="radio"
                  aria-checked={active}
                  disabled={item.disabled}
                  onClick={() => {
                    setKind(item.id);
                    setError(null);
                  }}
                  className={[
                    'p-3.5 rounded-lg border text-left transition-colors duration-150 flex items-start gap-3',
                    active
                      ? 'bg-[#f5f7fa] border-[#004b87] text-[#111827]'
                      : item.disabled
                        ? 'bg-[#f5f7fa]/60 border-[#111827]/6 text-[#9ca3af] cursor-not-allowed'
                        : 'bg-white border-[#111827]/8 hover:bg-[#f5f7fa] hover:border-[#111827]/15 cursor-pointer',
                  ].join(' ')}
                >
                  <span className="w-4 mt-0.5 shrink-0 flex items-center justify-center">
                    <Icon size={16} strokeWidth={1.5} className={active ? 'text-[#004b87]' : 'text-[#6b7487]'} />
                  </span>
                  <span className="min-w-0">
                    <span className="block text-[13px] font-medium leading-tight">{item.label}</span>
                    <span className="block text-[12px] text-[#6b7487] mt-1 leading-snug">
                      {item.disabled ? 'Réservé aux responsables et encadrants' : item.detail}
                    </span>
                  </span>
                </button>
              );
            })}
          </div>

          <div className="border-t border-[#111827]/8 pt-5 space-y-4">
            {kind === 'club_trombinoscope' && (
              <div className="space-y-1.5">
                <label htmlFor="doc-club" className="block text-[13px] font-medium text-[#111827]">Club</label>
                <select
                  id="doc-club"
                  value={selectedClubId}
                  onChange={(e) => setSelectedClubId(Number(e.target.value))}
                  className="control-input w-full"
                  disabled={loadingData || clubs.length === 0}
                >
                  {clubs.map((c) => (
                    <option key={c.id_club} value={c.id_club}>
                      {c.nom} {c.sigle ? `(${c.sigle})` : ''} — {c.effectif ?? 0} membres actifs
                    </option>
                  ))}
                </select>
              </div>
            )}

            {kind === 'ade_trombinoscope' && (
              <div className="space-y-1.5">
                <label htmlFor="doc-ade" className="block text-[13px] font-medium text-[#111827]">Bureau ADE</label>
                <select
                  id="doc-ade"
                  value={selectedAdeId}
                  onChange={(e) => setSelectedAdeId(Number(e.target.value))}
                  className="control-input w-full"
                  disabled={loadingData || ades.length === 0}
                >
                  {ades.map((a) => (
                    <option key={a.id_ade} value={a.id_ade}>
                      {a.nom} ({a.annee_univ}) — {a.nb_membres ?? 0} membres
                    </option>
                  ))}
                </select>
              </div>
            )}

            {(kind === 'poster' || kind === 'authorization' || kind === 'attendance' || kind === 'certificate') && (
              <div className="space-y-1.5">
                <label htmlFor="doc-activity" className="block text-[13px] font-medium text-[#111827]">
                  Activité{' '}
                  {(kind === 'authorization' || kind === 'certificate') && (
                    <span className="text-[12px] font-normal text-[#6b7487]">(validée, réalisée ou clôturée)</span>
                  )}
                </label>
                <select
                  id="doc-activity"
                  value={selectedActivityId}
                  onChange={(e) => setSelectedActivityId(Number(e.target.value))}
                  className="control-input w-full"
                  disabled={loadingData || visibleActivities.length === 0}
                >
                  {visibleActivities.map((act) => (
                    <option key={act.id_activite} value={act.id_activite}>
                      {act.titre} — {act.club_sigle || act.club_nom} ({STATUS_LABELS[act.etat] || act.etat}, {formatShortDate(act.date_debut)})
                    </option>
                  ))}
                </select>
              </div>
            )}

            {kind === 'certificate' && (
              <div className="space-y-1.5">
                <label htmlFor="doc-student" className="block text-[13px] font-medium text-[#111827]">Étudiant</label>
                {isStudent ? (
                  <div className="control-input w-full flex items-center bg-[#eceff4] text-[#4b5565] text-[13px]">
                    {user.id_etudiant ? `Compte personnel (${user.login})` : 'Aucun dossier étudiant rattaché'}
                  </div>
                ) : (
                  <select
                    id="doc-student"
                    value={selectedStudentId}
                    onChange={(e) => setSelectedStudentId(Number(e.target.value))}
                    className="control-input w-full"
                    disabled={loadingData || students.length === 0}
                  >
                    {students.map((st) => (
                      <option key={st.id_etudiant} value={st.id_etudiant}>
                        {st.nom} {st.prenom} — {st.cne_massar} ({st.filiere} {st.annee_etude}A)
                      </option>
                    ))}
                  </select>
                )}
              </div>
            )}

            <div className="flex flex-wrap items-center gap-2 pt-2">
              <button
                type="button"
                disabled={busyAction !== null || loadingData}
                onClick={() => void executeGeneration(kind, 'preview')}
                className="btn-primary"
              >
                <Eye size={16} strokeWidth={1.5} />
                <span>{busyAction === 'preview' ? 'Génération en cours' : 'Générer et prévisualiser'}</span>
              </button>
              <button
                type="button"
                disabled={busyAction !== null || loadingData}
                onClick={() => void executeGeneration(kind, 'download')}
                className="btn-secondary"
              >
                <Download size={16} strokeWidth={1.5} />
                <span>Télécharger</span>
              </button>
              <button
                type="button"
                disabled={busyAction !== null || loadingData}
                onClick={() => void executeGeneration(kind, 'print')}
                className="btn-secondary"
              >
                <Printer size={16} strokeWidth={1.5} />
                <span>Imprimer</span>
              </button>
            </div>
          </div>
        </section>

        <section className="lg:col-span-5 surface-card overflow-hidden flex flex-col">
          <div className="px-5 py-4 border-b border-[#111827]/8 flex flex-wrap items-center justify-between gap-2">
            <div className="min-w-0">
              <h2 className="text-[15px] font-medium text-[#111827]">Aperçu du document</h2>
              <p className="text-[12px] text-[#6b7487] truncate mt-0.5">
                {preview ? preview.filename : 'Sélectionnez ou générez un document'}
              </p>
            </div>
            {preview && <span className="stamp-ref">{preview.reference}</span>}
          </div>

          {preview ? (
            <>
              <div className="bg-[#edf1f6] h-[440px]">
                <iframe
                  title={`Aperçu ${preview.reference}`}
                  src={`${preview.url}#navpanes=0&view=FitH`}
                  className="w-full h-full border-0"
                />
              </div>
              <div className="px-5 py-3 border-t border-[#111827]/8 bg-white flex items-center justify-end gap-2">
                <button type="button" onClick={() => triggerBlobDownload(preview.blob, preview.filename)} className="btn-compact">
                  <Download size={14} strokeWidth={1.5} />
                  <span>Télécharger</span>
                </button>
                <button type="button" onClick={() => printPdfBlobUrl(preview.url)} className="btn-compact">
                  <Printer size={14} strokeWidth={1.5} />
                  <span>Imprimer</span>
                </button>
              </div>
            </>
          ) : (
            <div className="h-[488px] px-6 flex flex-col items-center justify-center text-center bg-[#f5f7fa]">
              <div className="w-11 h-11 rounded-lg border border-[#111827]/10 bg-white flex items-center justify-center text-[#6b7487] mb-3">
                <FileText size={20} strokeWidth={1.5} />
              </div>
              <p className="text-[14px] font-medium text-[#111827]">Aucun aperçu ouvert</p>
              <p className="text-[13px] text-[#6b7487] mt-1 max-w-[32ch]">
                Générez un document à gauche ou sélectionnez-en un dans la liste ci-dessous.
              </p>
            </div>
          )}
        </section>
      </div>

      <section className="surface-card overflow-hidden">
        <div className="px-5 py-4 border-b border-[#111827]/8 flex flex-wrap items-center justify-between gap-3">
          <div>
            <h2 className="text-[16px] font-medium text-[#111827]">Documents générés</h2>
            <p className="text-[12px] text-[#6b7487] mt-0.5 font-mono-tabular">
              {filteredDocuments.length} document{filteredDocuments.length > 1 ? 's' : ''}
            </p>
          </div>

          <div className="flex flex-wrap items-center gap-2">
            <div className="relative">
              <Search size={15} strokeWidth={1.5} className="text-[#6b7487] absolute left-3 top-1/2 -translate-y-1/2 pointer-events-none" />
              <input
                type="search"
                value={searchQuery}
                onChange={(e) => setSearchQuery(e.target.value)}
                placeholder="Rechercher référence, club, activité"
                className="control-input h-8 pl-8 text-[13px] w-[240px]"
              />
            </div>

            <select
              aria-label="Filtrer par type"
              value={filterType}
              onChange={(e) => setFilterType(e.target.value)}
              className="control-input h-8 text-[13px]"
            >
              <option value="">Tous les types</option>
              <option value="TROMBINOSCOPE">Trombinoscope</option>
              <option value="AFFICHE">Affiche</option>
              <option value="AUTORISATION">Autorisation</option>
              <option value="FICHE_ACTIVITE">Feuille de présence</option>
              <option value="ATTESTATION">Attestation</option>
              <option value="BILAN">Bilan</option>
            </select>
          </div>
        </div>

        {filteredDocuments.length === 0 ? (
          <div className="py-12 text-center text-[13px] text-[#6b7487]">
            Aucun document enregistré pour ces critères
          </div>
        ) : (
          <div className="overflow-x-auto">
            <table className="w-full border-collapse text-left">
              <thead>
                <tr className="border-b border-[#111827]/8 text-[12px] text-[#6b7487]">
                  <th className="py-2.5 pl-4 pr-2 font-medium">Référence</th>
                  <th className="py-2.5 px-2 font-medium">Type</th>
                  <th className="py-2.5 px-2 font-medium">Club / Activité</th>
                  <th className="py-2.5 px-2 font-medium">Auteur</th>
                  <th className="py-2.5 px-2 font-medium">Date</th>
                  <th className="py-2.5 pl-2 pr-4 font-medium text-right">Actions</th>
                </tr>
              </thead>
              <tbody className="divide-y divide-[#111827]/6 text-[13px]">
                {filteredDocuments.map((doc) => (
                  <tr key={doc.id_document} className="hover:bg-[#f5f7fa] transition-colors duration-150">
                    <td className="py-2.5 pl-4 pr-2 whitespace-nowrap">
                      <span className="stamp-ref">{doc.numero_reference}</span>
                    </td>
                    <td className="py-2.5 px-2 text-[#111827] whitespace-nowrap">
                      {DOC_TYPE_LABELS[doc.type] || doc.type}
                    </td>
                    <td className="py-2.5 px-2">
                      <div className="text-[#111827] font-medium truncate max-w-[260px]">
                        {doc.activite_titre || doc.club_nom || 'Bureau ADE'}
                      </div>
                      {doc.activite_titre && doc.club_nom && (
                        <div className="text-[12px] text-[#6b7487] truncate max-w-[260px]">{doc.club_nom}</div>
                      )}
                    </td>
                    <td className="py-2.5 px-2 font-mono-tabular text-[12px] text-[#4b5565] whitespace-nowrap">
                      {doc.genere_par_login}
                    </td>
                    <td className="py-2.5 px-2 font-mono-tabular text-[12px] text-[#4b5565] whitespace-nowrap">
                      {formatDateTime(doc.genere_le)}
                    </td>
                    <td className="py-2.5 pl-2 pr-4 text-right whitespace-nowrap">
                      <div className="inline-flex items-center gap-1.5">
                        <button
                          type="button"
                          disabled={busyAction !== null}
                          onClick={() => void handleExistingDoc(doc, 'preview')}
                          className="btn-compact"
                        >
                          <Eye size={14} strokeWidth={1.5} />
                          <span>Aperçu</span>
                        </button>
                        <button
                          type="button"
                          disabled={busyAction !== null}
                          onClick={() => void handleExistingDoc(doc, 'download')}
                          className="btn-compact"
                          title={`Télécharger ${doc.numero_reference}.pdf`}
                          aria-label={`Télécharger ${doc.numero_reference}`}
                        >
                          <Download size={14} strokeWidth={1.5} />
                        </button>
                        <button
                          type="button"
                          disabled={busyAction !== null}
                          onClick={() => void handleExistingDoc(doc, 'print')}
                          className="btn-compact"
                          title={`Imprimer ${doc.numero_reference}.pdf`}
                          aria-label={`Imprimer ${doc.numero_reference}`}
                        >
                          <Printer size={14} strokeWidth={1.5} />
                        </button>
                      </div>
                    </td>
                  </tr>
                ))}
              </tbody>
            </table>
          </div>
        )}
      </section>
    </div>
  );
}
