import { useCallback, useEffect, useState } from 'react';
import { AlertCircle, Archive, Download } from 'lucide-react';
import { Modal } from '../../components/Modal';
import { StatusBadge } from '../../components/StatusBadge';
import {
  ApiError,
  fetchAuditLogs,
  fetchClubs,
  fetchHistoryActivities,
  fetchHistoryBureaux,
  runArchive,
  triggerBlobDownload,
} from '../../lib/api';
import { formatDateTime, formatShortDate } from '../../lib/format';
import type {
  ActivityHistoryRow,
  AuditLogRow,
  BureauHistoryRow,
  ClubItem,
  UserProfile,
} from '../../types/api';

interface HistoryAuditViewProps {
  user: UserProfile;
}

export function HistoryAuditView({ user }: HistoryAuditViewProps) {
  const canAudit = user.permissions.includes('AUDIT_LIRE');
  const canArchive = user.permissions.includes('ARCHIVE_EXECUTER');

  const [tab, setTab] = useState<'activities' | 'bureaux' | 'audit'>('activities');
  const [clubs, setClubs] = useState<ClubItem[]>([]);
  const [filterClub, setFilterClub] = useState('');
  const [filterYear, setFilterYear] = useState('');
  const [auditTable, setAuditTable] = useState('');

  const [actRows, setActRows] = useState<ActivityHistoryRow[]>([]);
  const [bureauRows, setBureauRows] = useState<BureauHistoryRow[]>([]);
  const [auditRows, setAuditRows] = useState<AuditLogRow[]>([]);
  const [selectedAudit, setSelectedAudit] = useState<AuditLogRow | null>(null);

  const [archiveYear, setArchiveYear] = useState(new Date().getFullYear());
  const [archiveOpen, setArchiveOpen] = useState(false);
  const [archiving, setArchiving] = useState(false);
  const [notice, setNotice] = useState<string | null>(null);
  const [error, setError] = useState<string | null>(null);

  const load = useCallback(async () => {
    setError(null);
    try {
      const [clubsRes, actRes, burRes] = await Promise.all([
        fetchClubs({ limit: 100 }),
        fetchHistoryActivities({
          club: filterClub ? Number(filterClub) : undefined,
          annee: filterYear ? Number(filterYear) : undefined,
        }),
        fetchHistoryBureaux(filterClub ? Number(filterClub) : undefined),
      ]);
      setClubs(clubsRes.items);
      setActRows(actRes);
      setBureauRows(burRes);

      if (canAudit) {
        const audRes = await fetchAuditLogs({ table: auditTable || undefined, limit: 80 });
        setAuditRows(audRes.items);
      }
    } catch (err) {
      setError(err instanceof ApiError ? err.message : 'Erreur lors du chargement de l’historique.');
    }
  }, [filterClub, filterYear, auditTable, canAudit]);

  useEffect(() => {
    void load();
  }, [load]);

  function exportHistoryCsv() {
    const header = ['Club', 'Titre', 'Type', 'Année', 'Début', 'Statut', 'Participants'];
    const lines = [
      header.join(';'),
      ...actRows.map((r) =>
        [
          r.club_nom || r.club || '',
          `"${(r.titre || '').replace(/"/g, '""')}"`,
          r.type || '',
          r.annee ?? '',
          r.date_debut || '',
          r.etat || '',
          r.participants ?? 0,
        ].join(';'),
      ),
    ];
    const blob = new Blob([lines.join('\n')], { type: 'text/csv;charset=utf-8' });
    triggerBlobDownload(blob, 'historique_activites.csv');
  }

  async function handleArchive() {
    setArchiving(true);
    setError(null);
    setNotice(null);
    try {
      const res = await runArchive(archiveYear);
      setArchiveOpen(false);
      setNotice(`${res.nouvelles_archives} activité(s) clôturée(s) archivée(s) pour ${res.annee}`);
      await load();
    } catch (err) {
      setError(err instanceof ApiError ? err.message : 'Archivage impossible.');
    } finally {
      setArchiving(false);
    }
  }

  return (
    <div className="space-y-6 view-enter">
      <div className="flex flex-wrap items-center justify-between gap-3">
        <div className="inline-flex rounded-lg border border-[#111827]/10 bg-white p-1 gap-1">
          <button
            type="button"
            onClick={() => setTab('activities')}
            className={[
              'h-8 px-3.5 rounded-md text-[13px] cursor-pointer',
              tab === 'activities' ? 'bg-[#edf1f6] text-[#111827] font-medium' : 'text-[#6b7487] hover:text-[#111827]',
            ].join(' ')}
          >
            Activités ({actRows.length})
          </button>
          <button
            type="button"
            onClick={() => setTab('bureaux')}
            className={[
              'h-8 px-3.5 rounded-md text-[13px] cursor-pointer',
              tab === 'bureaux' ? 'bg-[#edf1f6] text-[#111827] font-medium' : 'text-[#6b7487] hover:text-[#111827]',
            ].join(' ')}
          >
            Bureaux ({bureauRows.length})
          </button>
          {canAudit && (
            <button
              type="button"
              onClick={() => setTab('audit')}
              className={[
                'h-8 px-3.5 rounded-md text-[13px] cursor-pointer',
                tab === 'audit' ? 'bg-[#edf1f6] text-[#111827] font-medium' : 'text-[#6b7487] hover:text-[#111827]',
              ].join(' ')}
            >
              Journal des actions
            </button>
          )}
        </div>

        <div className="flex flex-wrap items-center gap-2">
          {tab !== 'audit' ? (
            <>
              <select value={filterClub} onChange={(e) => setFilterClub(e.target.value)} className="control-input">
                <option value="">Tous les clubs</option>
                {clubs.map((c) => (
                  <option key={c.id_club} value={c.id_club}>{c.nom}</option>
                ))}
              </select>
              {tab === 'activities' && (
                <>
                  <input
                    type="number"
                    placeholder="Année"
                    value={filterYear}
                    onChange={(e) => setFilterYear(e.target.value)}
                    className="control-input w-[110px] font-mono-tabular"
                  />
                  <button type="button" onClick={exportHistoryCsv} className="btn-secondary">
                    <Download size={15} strokeWidth={1.5} />
                    <span>Exporter CSV</span>
                  </button>
                  {canArchive && (
                    <button type="button" onClick={() => setArchiveOpen(true)} className="btn-primary">
                      <Archive size={15} strokeWidth={1.5} />
                      <span>Archiver</span>
                    </button>
                  )}
                </>
              )}
            </>
          ) : (
            <select value={auditTable} onChange={(e) => setAuditTable(e.target.value)} className="control-input">
              <option value="">Toutes les sections</option>
              <option value="activite">Activités</option>
              <option value="club">Clubs</option>
              <option value="adhesion">Adhésions</option>
              <option value="mandat">Mandats</option>
              <option value="reservation">Réservations</option>
              <option value="validation">Validations</option>
              <option value="utilisateur">Utilisateurs</option>
            </select>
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

      {tab === 'activities' && (
        <section className="surface-card overflow-hidden">
          <div className="overflow-x-auto">
            <table className="w-full border-collapse text-left">
              <thead>
                <tr className="border-b border-[#111827]/8 text-[12px] text-[#6b7487]">
                  <th className="py-2.5 pl-4 pr-3 font-medium">Activité</th>
                  <th className="py-2.5 px-3 font-medium">Club</th>
                  <th className="py-2.5 px-3 font-medium">Type</th>
                  <th className="py-2.5 px-3 font-medium">Date</th>
                  <th className="py-2.5 px-3 font-medium">Statut</th>
                  <th className="py-2.5 pl-3 pr-4 font-medium text-right">Participants</th>
                </tr>
              </thead>
              <tbody className="divide-y divide-[#111827]/6 text-[13px]">
                {actRows.map((row) => (
                  <tr key={row.id_activite} className="hover:bg-[#f5f7fa]">
                    <td className="py-2.5 pl-4 pr-3 font-medium text-[#111827]">{row.titre}</td>
                    <td className="py-2.5 px-3 text-[#4b5565]">{row.club_nom || row.club}</td>
                    <td className="py-2.5 px-3 text-[#4b5565]">{row.type}</td>
                    <td className="py-2.5 px-3 font-mono-tabular text-[12px] text-[#4b5565] whitespace-nowrap">
                      {formatShortDate(row.date_debut)}
                    </td>
                    <td className="py-2.5 px-3"><StatusBadge status={row.etat} /></td>
                    <td className="py-2.5 pl-3 pr-4 font-mono-tabular text-right text-[#111827]">
                      {row.participants ?? '—'}
                    </td>
                  </tr>
                ))}
              </tbody>
            </table>
          </div>
        </section>
      )}

      {tab === 'bureaux' && (
        <section className="surface-card overflow-hidden">
          <div className="overflow-x-auto">
            <table className="w-full border-collapse text-left">
              <thead>
                <tr className="border-b border-[#111827]/8 text-[12px] text-[#6b7487]">
                  <th className="py-2.5 pl-4 pr-3 font-medium">Mandat</th>
                  <th className="py-2.5 px-3 font-medium">Club</th>
                  <th className="py-2.5 px-3 font-medium">Poste</th>
                  <th className="py-2.5 px-3 font-medium">Titulaire</th>
                  <th className="py-2.5 pl-3 pr-4 font-medium">Statut</th>
                </tr>
              </thead>
              <tbody className="divide-y divide-[#111827]/6 text-[13px]">
                {bureauRows.map((row, idx) => (
                  <tr key={`${row.id_mandat}-${row.id_poste}-${idx}`} className="hover:bg-[#f5f7fa]">
                    <td className="py-2.5 pl-4 pr-3 font-mono-tabular text-[12px] text-[#4b5565]">{row.annee_univ}</td>
                    <td className="py-2.5 px-3 font-medium text-[#111827]">{row.club_nom || `Club #${row.id_club}`}</td>
                    <td className="py-2.5 px-3 text-[#4b5565]">{row.poste_libelle || row.poste}</td>
                    <td className="py-2.5 px-3 text-[#111827]">{row.prenom} {row.nom}</td>
                    <td className="py-2.5 pl-3 pr-4"><StatusBadge status={row.etat} /></td>
                  </tr>
                ))}
              </tbody>
            </table>
          </div>
        </section>
      )}

      {tab === 'audit' && canAudit && (
        <section className="surface-card overflow-hidden">
          <div className="overflow-x-auto">
            <table className="w-full border-collapse text-left">
              <thead>
                <tr className="border-b border-[#111827]/8 text-[12px] text-[#6b7487]">
                  <th className="py-2.5 pl-4 pr-3 font-medium">Date</th>
                  <th className="py-2.5 px-3 font-medium">Section</th>
                  <th className="py-2.5 px-3 font-medium">Action</th>
                  <th className="py-2.5 px-3 font-medium">Utilisateur</th>
                  <th className="py-2.5 px-3 font-medium">Élément</th>
                  <th className="py-2.5 pl-3 pr-4 font-medium text-right">Détail</th>
                </tr>
              </thead>
              <tbody className="divide-y divide-[#111827]/6 text-[13px]">
                {auditRows.map((row) => (
                  <tr key={row.id_audit} className="hover:bg-[#f5f7fa]">
                    <td className="py-2.5 pl-4 pr-3 font-mono-tabular text-[12px] text-[#4b5565] whitespace-nowrap">
                      {formatDateTime(row.date_op)}
                    </td>
                    <td className="py-2.5 px-3 text-[#111827] capitalize">{row.table_nom}</td>
                    <td className="py-2.5 px-3"><StatusBadge status={row.operation} /></td>
                    <td className="py-2.5 px-3 font-mono-tabular text-[12px] text-[#4b5565]">
                      {row.utilisateur_login || 'Système'}
                    </td>
                    <td className="py-2.5 px-3 font-mono-tabular text-[12px] text-[#6b7487]">{row.cle_ligne || '—'}</td>
                    <td className="py-2.5 pl-3 pr-4 text-right">
                      <button type="button" onClick={() => setSelectedAudit(row)} className="btn-compact">
                        Comparer
                      </button>
                    </td>
                  </tr>
                ))}
              </tbody>
            </table>
          </div>
        </section>
      )}

      <Modal open={archiveOpen} title="Archiver les activités clôturées" subtitle="Les activités clôturées de l'année sélectionnée seront figées en archive" onClose={() => setArchiveOpen(false)}>
        <div className="space-y-4">
          <div className="space-y-1">
            <label className="block text-[13px] font-medium text-[#111827]">Année civile</label>
            <input
              type="number"
              min={2020}
              max={2035}
              value={archiveYear}
              onChange={(e) => setArchiveYear(Number(e.target.value))}
              className="control-input w-full font-mono-tabular"
            />
          </div>
          <div className="flex justify-end gap-2">
            <button type="button" onClick={() => setArchiveOpen(false)} className="btn-secondary">Annuler</button>
            <button type="button" disabled={archiving} onClick={() => void handleArchive()} className="btn-primary">
              {archiving ? 'Archivage en cours' : 'Lancer l’archivage'}
            </button>
          </div>
        </div>
      </Modal>

      <Modal
        open={selectedAudit !== null}
        title="Détail de la modification"
        subtitle={selectedAudit ? `${selectedAudit.table_nom} · ${formatDateTime(selectedAudit.date_op)}` : undefined}
        onClose={() => setSelectedAudit(null)}
        wide
      >
        {selectedAudit && (
          <div className="grid grid-cols-1 md:grid-cols-2 gap-4 text-[12px]">
            <div className="space-y-1.5">
              <p className="font-medium text-[#4b5565]">Avant</p>
              <pre className="p-3 rounded-lg bg-[#f5f7fa] border border-[#111827]/8 overflow-x-auto font-mono-tabular text-[#111827] max-h-[340px]">
                {selectedAudit.ancienne_valeur ? JSON.stringify(selectedAudit.ancienne_valeur, null, 2) : 'Aucune valeur'}
              </pre>
            </div>
            <div className="space-y-1.5">
              <p className="font-medium text-[#4b5565]">Après</p>
              <pre className="p-3 rounded-lg bg-[#f5f7fa] border border-[#111827]/8 overflow-x-auto font-mono-tabular text-[#111827] max-h-[340px]">
                {selectedAudit.nouvelle_valeur ? JSON.stringify(selectedAudit.nouvelle_valeur, null, 2) : 'Aucune valeur'}
              </pre>
            </div>
          </div>
        )}
      </Modal>
    </div>
  );
}
