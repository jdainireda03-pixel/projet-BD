const INT_FORMATTER = new Intl.NumberFormat('fr-FR', {
  maximumFractionDigits: 0,
});

const DEC_FORMATTER = new Intl.NumberFormat('fr-FR', {
  minimumFractionDigits: 1,
  maximumFractionDigits: 1,
});

const MAD_FORMATTER = new Intl.NumberFormat('fr-FR', {
  minimumFractionDigits: 0,
  maximumFractionDigits: 0,
});

export function toNumber(value: number | string | null | undefined): number {
  if (value === null || value === undefined || value === '') return 0;
  const parsed = typeof value === 'number' ? value : Number(value);
  return Number.isFinite(parsed) ? parsed : 0;
}

export function formatInt(value: number | string | null | undefined): string {
  return INT_FORMATTER.format(Math.round(toNumber(value)));
}

export function formatDecimal(value: number | string | null | undefined): string {
  return DEC_FORMATTER.format(toNumber(value));
}

export function formatMad(value: number | string | null | undefined, signed = false): string {
  const n = Math.round(toNumber(value));
  const prefix = signed && n > 0 ? '+' : '';
  return `${prefix}${MAD_FORMATTER.format(n)} MAD`;
}

export function formatPercent(value: number | string | null | undefined): string {
  if (value === null || value === undefined) return '—';
  return `${DEC_FORMATTER.format(toNumber(value))} %`;
}

const MONTH_SHORT_FR = [
  'janv.',
  'févr.',
  'mars',
  'avr.',
  'mai',
  'juin',
  'juil.',
  'août',
  'sept.',
  'oct.',
  'nov.',
  'déc.',
];

export function formatYearMonth(anneeMois: string): string {
  const parts = anneeMois.split('-');
  if (parts.length !== 2) return anneeMois;
  const year = parts[0].slice(2);
  const monthIdx = Number(parts[1]) - 1;
  if (monthIdx < 0 || monthIdx > 11) return anneeMois;
  return `${MONTH_SHORT_FR[monthIdx]} ${year}`;
}

export function formatDateTime(iso: string | null | undefined): string {
  if (!iso) return '—';
  const normalized = iso.includes('T') ? iso : iso.replace(' ', 'T');
  const date = new Date(normalized.endsWith('Z') ? normalized : `${normalized}Z`);
  if (Number.isNaN(date.getTime())) return iso;
  return new Intl.DateTimeFormat('fr-FR', {
    day: '2-digit',
    month: '2-digit',
    year: 'numeric',
    hour: '2-digit',
    minute: '2-digit',
  }).format(date);
}

export function formatShortDate(iso: string | null | undefined): string {
  if (!iso) return '—';
  const date = new Date(iso);
  if (Number.isNaN(date.getTime())) return iso;
  return new Intl.DateTimeFormat('fr-FR', {
    day: '2-digit',
    month: 'short',
    year: 'numeric',
  }).format(date);
}

export function toDateTimeLocalValue(iso: string | null | undefined): string {
  if (!iso) return '';
  return iso.slice(0, 16);
}

export function resolveUploadUrl(path: string | null | undefined): string | null {
  if (!path) return null;
  if (path.startsWith('http://') || path.startsWith('https://')) return path;
  const clean = path.replace(/^\/+/, '');
  return clean.startsWith('uploads/') ? `/${clean}` : `/uploads/${clean}`;
}

const EQUIPMENT_LABELS: Record<string, string> = {
  imprimante_3d: 'Imprimante 3D',
  fer_soudure: 'Fer à souder',
  projecteur: 'Projecteur',
  etablis: 'Établis',
  tableau_blanc: 'Tableau blanc',
  reseau_fibre: 'Réseau fibre',
  climatisation: 'Climatisation',
  sono: 'Sonorisation',
  micro_sans_fil: 'Micro sans fil',
  visio: 'Visioconférence',
  ecran_geant: 'Écran géant',
  ecran_tv: 'Écran TV',
  wifi: 'Wi-Fi',
};

export function formatEquipmentLabel(raw: string): string {
  const trimmed = raw.trim();
  const key = trimmed.toLowerCase();
  if (EQUIPMENT_LABELS[key]) return EQUIPMENT_LABELS[key];
  const pcMatch = key.match(/^pc_(\d+)$/);
  if (pcMatch) return `${pcMatch[1]} PC`;
  if (!trimmed.includes('_')) return trimmed;
  const spaced = trimmed.replace(/_/g, ' ');
  return spaced.charAt(0).toUpperCase() + spaced.slice(1);
}

export const DOC_TYPE_LABELS: Record<string, string> = {
  AFFICHE: 'Affiche',
  AUTORISATION: 'Autorisation',
  FICHE_ACTIVITE: 'Feuille de présence',
  ATTESTATION: 'Attestation',
  BILAN: 'Bilan',
  TROMBINOSCOPE: 'Trombinoscope',
};

export const STATUS_LABELS: Record<string, string> = {
  ACTIF: 'Actif',
  DESACTIVE: 'Désactivé',
  SUSPENDU: 'Suspendu',
  DISSOUS: 'Dissous',
  BROUILLON: 'Brouillon',
  SOUMISE: 'Soumise',
  EN_EXAMEN: 'En examen',
  VALIDEE: 'Validée',
  REFUSEE: 'Refusée',
  REALISEE: 'Réalisée',
  CLOTUREE: 'Clôturée',
  ANNULEE: 'Annulée',
  ARCHIVEE: 'Archivée',
  EN_COURS: 'En cours',
  TERMINE: 'Terminé',
  ANNULE: 'Annulé',
  DISPONIBLE: 'Disponible',
  MAINTENANCE: 'Maintenance',
  EN_ATTENTE: 'En attente',
  ACCEPTEE: 'Acceptée',
  MODIFICATION: 'Modification demandée',
  INSERT: 'Création',
  UPDATE: 'Modification',
  DELETE: 'Suppression',
};

export const ROLE_LABELS: Record<string, string> = {
  ADMIN: 'Administrateur',
  RVE: 'Responsable Vie Étudiante',
  ADMINISTRATION: 'Gestion des salles',
  PRESIDENT: 'Président de club',
  BUREAU: 'Membre de bureau',
  ETUDIANT: 'Étudiant',
  PARRAIN: 'Marraine / Parrain',
};

export const PERMISSION_LABELS: Record<string, string> = {
  USER_GERER: 'Gérer les utilisateurs',
  ROLE_GERER: 'Gérer les rôles et droits',
  CLUB_LIRE: 'Consulter les clubs et membres',
  CLUB_GERER: 'Créer et modifier les clubs',
  MEMBRE_GERER: 'Gérer les adhésions et étudiants',
  MANDAT_GERER: 'Gérer les bureaux et mandats',
  ACTIVITE_CREER: 'Proposer et modifier des activités',
  ACTIVITE_SOUMETTRE: 'Soumettre des activités',
  ACTIVITE_VALIDER: 'Valider ou refuser des activités',
  ACTIVITE_BILAN: 'Saisir les bilans et présences',
  SALLE_GERER: 'Gérer les bâtiments et salles',
  RESERVATION_DEMANDER: 'Demander une réservation de salle',
  RESERVATION_TRAITER: 'Traiter les réservations de salles',
  AUDIT_LIRE: 'Consulter le journal des actions',
  ARCHIVE_EXECUTER: 'Archiver les activités clôturées',
  DOCUMENT_GENERER: 'Générer et télécharger les PDF',
  DASHBOARD_LIRE: 'Consulter le tableau de bord',
};
