import { useCallback, useEffect, useState, type FormEvent } from 'react';
import { AlertCircle, AlertTriangle, CheckCircle2, Eye, MessageSquareWarning, XCircle } from 'lucide-react';
import { Modal } from '../../components/Modal';
import { StatusBadge } from '../../components/StatusBadge';
import {
  ApiError,
  decideActivity,
  examineActivity,
  fetchValidationHistory,
  fetchValidationQueue,
} from '../../lib/api';
import { formatDateTime, formatMad } from '../../lib/format';
import type { ValidationHistoryRow, ValidationQueueRow } from '../../types/api';

interface ValidationViewProps {
  onOpenActivity: (activityId: number) => void;
}

export function ValidationView({ onOpenActivity }: ValidationViewProps) {
  const [tab, setTab] = useState<'queue' | 'history'>('queue');
  const [queue, setQueue] = useState<ValidationQueueRow[]>([]);
  const [history, setHistory] = useState<ValidationHistoryRow[]>([]);
  const [loading, setLoading] = useState(true);
  const [error, setError] = useState<string | null>(null);
  const [notice, setNotice] = useState<string | null>(null);

  const [decisionTarget, setDecisionTarget] = useState<ValidationQueueRow | null>(null);
  const [decisionType, setDecisionType] = useState<'VALIDEE' | 'REFUSEE' | 'MODIFICATION'>('VALIDEE');
  const [comment, setComment] = useState('');
  const [saving, setSaving] = useState(false);

  const load = useCallback(async () => {
    setLoading(true);
    setError(null);
    try {
      const [qRes, hRes] = await Promise.all([
        fetchValidationQueue(),
        fetchValidationHistory(),
      ]);
      setQueue(qRes);
      setHistory(hRes);
    } catch (err) {
      setError(err instanceof ApiError ? err.message : 'Erreur lors du chargement de la file.');
    } finally {
      setLoading(false);
    }
  }, []);

  useEffect(() => {
    void load();
  }, [load]);

  async function handleExamine(activityId: number) {
    setError(null);
    setNotice(null);
    try {
      await examineActivity(activityId);
      setNotice('Activité passée en examen');
      await load();
    } catch (err) {
      setError(err instanceof ApiError ? err.message : 'Action impossible.');
    }
  }

  function openDecision(row: ValidationQueueRow, decision: 'VALIDEE' | 'REFUSEE' | 'MODIFICATION') {
    setDecisionTarget(row);
    setDecisionType(decision);
    setComment('');
  }

  async function handleSubmitDecision(e: FormEvent) {
    e.preventDefault();
    if (!decisionTarget) return;
    if (decisionType === 'REFUSEE' && !comment.trim()) {
      setError('Un commentaire justificatif est requis pour refuser une demande.');
      return;
    }
    setSaving(true);
    setError(null);
    setNotice(null);
    try {
      await decideActivity(decisionTarget.id_activite, {
        decision: decisionType,
        commentaire: comment.trim() || undefined,
      });
      setDecisionTarget(null);
      setNotice('Décision enregistrée et notification envoyée au club');
      await load();
    } catch (err) {
      setError(err instanceof ApiError ? err.message : 'Impossible d’enregistrer la décision.');
    } finally {
      setSaving(false);
    }
  }

  return (
    <div className="space-y-6 view-enter">
      <div className="inline-flex rounded-lg border border-[#111827]/10 bg-white p-1 gap-1">
        <button
          type="button"
          onClick={() => setTab('queue')}
          className={[
            'h-8 px-3.5 rounded-md text-[13px] cursor-pointer transition-colors duration-150',
            tab === 'queue' ? 'bg-[#edf1f6] text-[#111827] font-medium' : 'text-[#6b7487] hover:text-[#111827]',
          ].join(' ')}
        >
          À traiter ({queue.length})
        </button>
        <button
          type="button"
          onClick={() => setTab('history')}
          className={[
            'h-8 px-3.5 rounded-md text-[13px] cursor-pointer transition-colors duration-150',
            tab === 'history' ? 'bg-[#edf1f6] text-[#111827] font-medium' : 'text-[#6b7487] hover:text-[#111827]',
          ].join(' ')}
        >
          Décisions récentes ({history.length})
        </button>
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

      {tab === 'queue' ? (
        loading ? (
          <div className="surface-card p-10 text-center text-[13px] text-[#6b7487]">Chargement</div>
        ) : queue.length === 0 ? (
          <div className="surface-card p-10 text-center text-[13px] text-[#6b7487]">
            Aucune demande en attente de validation
          </div>
        ) : (
          <div className="space-y-4">
            {queue.map((row) => (
              <article key={row.id_activite} className="surface-card p-5 space-y-4">
                <div className="flex flex-wrap items-start justify-between gap-4">
                  <div className="space-y-1">
                    <div className="flex flex-wrap items-center gap-2.5">
                      <h2 className="text-[16px] font-medium text-[#111827]">{row.titre}</h2>
                      <StatusBadge status={row.etat} />
                    </div>
                    <p className="text-[13px] text-[#4b5565]">
                      {row.club_nom} · {row.type_activite} · {formatDateTime(row.date_debut)} → {formatDateTime(row.date_fin)}
                    </p>
                    <p className="text-[12px] text-[#6b7487] font-mono-tabular">
                      {row.nb_participants_prevus} participants prévus · Budget {formatMad(row.budget_prevu)}
                      {row.salle_nom ? ` · Salle : ${row.salle_nom}` : ''}
                    </p>
                    {row.conflit_salle && (
                      <p className="inline-flex items-center gap-1.5 text-[12px] text-[#dc2626] pt-1">
                        <AlertTriangle size={14} strokeWidth={1.5} />
                        <span>Conflit détecté sur la réservation de salle</span>
                      </p>
                    )}
                  </div>

                  <button type="button" onClick={() => onOpenActivity(row.id_activite)} className="btn-compact">
                    <Eye size={14} strokeWidth={1.5} />
                    <span>Voir la fiche</span>
                  </button>
                </div>

                <div className="pt-3 border-t border-[#111827]/8 flex flex-wrap items-center gap-2">
                  {row.etat === 'SOUMISE' && (
                    <button type="button" onClick={() => void handleExamine(row.id_activite)} className="btn-secondary">
                      Passer en examen
                    </button>
                  )}
                  <button type="button" onClick={() => openDecision(row, 'VALIDEE')} className="btn-primary">
                    <CheckCircle2 size={15} strokeWidth={1.5} />
                    <span>Valider</span>
                  </button>
                  <button type="button" onClick={() => openDecision(row, 'MODIFICATION')} className="btn-secondary">
                    <MessageSquareWarning size={15} strokeWidth={1.5} />
                    <span>Demander modification</span>
                  </button>
                  <button type="button" onClick={() => openDecision(row, 'REFUSEE')} className="btn-danger">
                    <XCircle size={15} strokeWidth={1.5} />
                    <span>Refuser</span>
                  </button>
                </div>
              </article>
            ))}
          </div>
        )
      ) : (
        <section className="surface-card overflow-hidden">
          {history.length === 0 ? (
            <div className="py-10 text-center text-[13px] text-[#6b7487]">Aucune décision enregistrée</div>
          ) : (
            <div className="overflow-x-auto">
              <table className="w-full border-collapse text-left">
                <thead>
                  <tr className="border-b border-[#111827]/8 text-[12px] text-[#6b7487]">
                    <th className="py-2.5 pl-4 pr-3 font-medium">Activité</th>
                    <th className="py-2.5 px-3 font-medium">Club</th>
                    <th className="py-2.5 px-3 font-medium">Décision</th>
                    <th className="py-2.5 px-3 font-medium">Commentaire</th>
                    <th className="py-2.5 px-3 font-medium">Responsable</th>
                    <th className="py-2.5 pl-3 pr-4 font-medium">Date</th>
                  </tr>
                </thead>
                <tbody className="divide-y divide-[#111827]/6 text-[13px]">
                  {history.map((h) => (
                    <tr key={h.id_validation} className="hover:bg-[#f5f7fa]">
                      <td className="py-2.5 pl-4 pr-3 font-medium text-[#111827]">{h.activite_titre}</td>
                      <td className="py-2.5 px-3 text-[#4b5565]">{h.club_nom}</td>
                      <td className="py-2.5 px-3"><StatusBadge status={h.decision} /></td>
                      <td className="py-2.5 px-3 text-[#4b5565] max-w-[260px] truncate">{h.commentaire || '—'}</td>
                      <td className="py-2.5 px-3 font-mono-tabular text-[12px] text-[#4b5565]">{h.validateur_login}</td>
                      <td className="py-2.5 pl-3 pr-4 font-mono-tabular text-[12px] text-[#6b7487] whitespace-nowrap">
                        {formatDateTime(h.date_decision)}
                      </td>
                    </tr>
                  ))}
                </tbody>
              </table>
            </div>
          )}
        </section>
      )}

      <Modal
        open={decisionTarget !== null}
        title={
          decisionType === 'VALIDEE'
            ? 'Valider l’activité'
            : decisionType === 'MODIFICATION'
              ? 'Demander une modification'
              : 'Refuser l’activité'
        }
        subtitle={decisionTarget ? `${decisionTarget.titre} — ${decisionTarget.club_nom}` : undefined}
        onClose={() => setDecisionTarget(null)}
      >
        <form onSubmit={handleSubmitDecision} className="space-y-4">
          <div className="space-y-1">
            <label className="block text-[13px] font-medium text-[#111827]">
              Commentaire {decisionType === 'REFUSEE' ? '(obligatoire)' : '(facultatif)'}
            </label>
            <textarea
              rows={4}
              required={decisionType === 'REFUSEE'}
              value={comment}
              onChange={(e) => setComment(e.target.value)}
              placeholder="Indiquez vos remarques ou consignes pour le club"
              className="control-textarea w-full"
            />
          </div>
          <div className="flex justify-end gap-2">
            <button type="button" onClick={() => setDecisionTarget(null)} className="btn-secondary">Annuler</button>
            <button
              type="submit"
              disabled={saving}
              className={decisionType === 'REFUSEE' ? 'btn-danger' : 'btn-primary'}
            >
              Confirmer
            </button>
          </div>
        </form>
      </Modal>
    </div>
  );
}
