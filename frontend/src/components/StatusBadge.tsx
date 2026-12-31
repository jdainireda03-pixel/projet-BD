import { STATUS_LABELS } from '../lib/format';

export const STATUS_DOT_COLORS: Record<string, string> = {
  ACTIF: '#16a34a',
  DESACTIVE: '#94a3b8',
  VALIDEE: '#004b87',
  REALISEE: '#16a34a',
  ACCEPTEE: '#16a34a',
  DISPONIBLE: '#16a34a',
  EN_COURS: '#004b87',
  SOUMISE: '#b45309',
  EN_ATTENTE: '#b45309',
  EN_EXAMEN: '#475569',
  MODIFICATION: '#b45309',
  SUSPENDU: '#b45309',
  MAINTENANCE: '#b45309',
  REFUSEE: '#dc2626',
  DISSOUS: '#dc2626',
  ANNULEE: '#6b7487',
  ANNULE: '#6b7487',
  CLOTUREE: '#111827',
  TERMINE: '#4b5565',
  BROUILLON: '#94a3b8',
  ARCHIVEE: '#94a3b8',
  INSERT: '#16a34a',
  UPDATE: '#004b87',
  DELETE: '#dc2626',
};

interface StatusBadgeProps {
  status: string;
}

export function StatusBadge({ status }: StatusBadgeProps) {
  const dot = STATUS_DOT_COLORS[status] || '#6b7487';
  const label = STATUS_LABELS[status] || status;

  return (
    <span className="inline-flex items-center gap-1.5 text-[12px] text-[#4b5565] whitespace-nowrap">
      <span
        className="w-2 h-2 rounded-full shrink-0"
        style={{ backgroundColor: dot }}
        aria-hidden="true"
      />
      <span>{label}</span>
    </span>
  );
}
