import { useState } from 'react';
import { Download, FileBadge, FileText, Printer } from 'lucide-react';
import {
  ApiError,
  fetchPdfDocument,
  printPdfBlobUrl,
  triggerBlobDownload,
} from '../../lib/api';

interface ClubDocumentActionsProps {
  clubId: number;
  onError?: (message: string) => void;
}

export function ClubDocumentActions({ clubId, onError }: ClubDocumentActionsProps) {
  const [busy, setBusy] = useState(false);

  async function run(mode: 'download' | 'print') {
    setBusy(true);
    try {
      const pdf = await fetchPdfDocument(
        `/documents/trombinoscope/club/${clubId}`,
        `trombinoscope_club_${clubId}.pdf`,
      );
      if (mode === 'download') {
        triggerBlobDownload(pdf.blob, pdf.filename);
      } else {
        printPdfBlobUrl(pdf.url);
      }
      setTimeout(() => URL.revokeObjectURL(pdf.url), 60_000);
    } catch (err) {
      onError?.(err instanceof ApiError ? err.message : 'Erreur lors de la génération du PDF.');
    } finally {
      setBusy(false);
    }
  }

  return (
    <div className="inline-flex flex-wrap items-center gap-2">
      <button type="button" disabled={busy} onClick={() => void run('download')} className="btn-secondary">
        <Download size={16} strokeWidth={1.5} />
        <span>Trombinoscope PDF</span>
      </button>
      <button type="button" disabled={busy} onClick={() => void run('print')} className="btn-secondary">
        <Printer size={16} strokeWidth={1.5} />
        <span>Imprimer</span>
      </button>
    </div>
  );
}

interface ActivityDocumentActionsProps {
  activityId: number;
  activityState: string;
  studentId?: number | null;
  hideAdminDocs?: boolean;
  onError?: (message: string) => void;
}

const VALIDATED_STATES = new Set(['VALIDEE', 'REALISEE', 'CLOTUREE', 'ARCHIVEE']);

export function ActivityDocumentActions({
  activityId,
  activityState,
  studentId,
  hideAdminDocs = false,
  onError,
}: ActivityDocumentActionsProps) {
  const [busy, setBusy] = useState<string | null>(null);
  const canAuthorize = VALIDATED_STATES.has(activityState);

  async function run(key: string, endpoint: string, filename: string, mode: 'download' | 'print') {
    setBusy(key);
    try {
      const pdf = await fetchPdfDocument(endpoint, filename);
      if (mode === 'download') {
        triggerBlobDownload(pdf.blob, pdf.filename);
      } else {
        printPdfBlobUrl(pdf.url);
      }
      setTimeout(() => URL.revokeObjectURL(pdf.url), 60_000);
    } catch (err) {
      onError?.(err instanceof ApiError ? err.message : 'Erreur lors de la génération du document.');
    } finally {
      setBusy(null);
    }
  }

  return (
    <div className="inline-flex flex-wrap items-center gap-2">
      <button
        type="button"
        disabled={busy !== null}
        onClick={() => void run('poster', `/documents/poster/${activityId}`, `affiche_${activityId}.pdf`, 'download')}
        className="btn-secondary"
      >
        <FileText size={16} strokeWidth={1.5} />
        <span>Affiche PDF</span>
      </button>

      {!hideAdminDocs && canAuthorize && (
        <button
          type="button"
          disabled={busy !== null}
          onClick={() =>
            void run('auth', `/documents/authorization/${activityId}`, `autorisation_${activityId}.pdf`, 'download')
          }
          className="btn-secondary"
        >
          <FileBadge size={16} strokeWidth={1.5} />
          <span>Autorisation</span>
        </button>
      )}

      {!hideAdminDocs && (
        <button
          type="button"
          disabled={busy !== null}
          onClick={() =>
            void run('attendance', `/documents/attendance/${activityId}`, `presence_${activityId}.pdf`, 'print')
          }
          className="btn-secondary"
        >
          <Printer size={16} strokeWidth={1.5} />
          <span>Feuille de présence</span>
        </button>
      )}

      {canAuthorize && studentId && (
        <button
          type="button"
          disabled={busy !== null}
          onClick={() =>
            void run(
              'cert',
              `/documents/certificate/${activityId}/${studentId}`,
              `attestation_${activityId}_${studentId}.pdf`,
              'download',
            )
          }
          className="btn-primary"
        >
          <Download size={16} strokeWidth={1.5} />
          <span>Mon attestation</span>
        </button>
      )}
    </div>
  );
}
