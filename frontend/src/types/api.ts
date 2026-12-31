export interface UserProfile {
  id_utilisateur: number;
  login: string;
  email: string;
  role_code: string;
  role_libelle: string;
  id_etudiant: number | null;
  id_parrain: number | null;
  club_id: number | null;
  club_ids?: number[];
  actif: boolean;
  doit_changer_mdp?: boolean;
  derniere_connexion: string | null;
  verrouille_jusqua: string | null;
  etudiant_nom?: string | null;
  etudiant_prenom?: string | null;
  etudiant_cne?: string | null;
  etudiant_filiere?: string | null;
  etudiant_annee?: number | null;
  permissions: string[];
}

export interface TokenResponse {
  access_token: string;
  refresh_token: string;
  token_type: string;
  expires_in: number;
  user: UserProfile;
}

export interface RoleItem {
  id_role: number;
  code: string;
  libelle: string;
  permissions: string[];
}

export interface PermissionItem {
  id_permission: number;
  code: string;
  description: string | null;
}

export interface PageResponse<T> {
  items: T[];
  total: number;
  page: number;
  limit: number;
}

// Clubs, students, ADE, sponsors
export interface ClubItem {
  id_club: number;
  nom: string;
  sigle: string | null;
  logo_path: string | null;
  domaine: string;
  description: string | null;
  date_creation: string | null;
  etat: 'ACTIF' | 'SUSPENDU' | 'DISSOUS';
  email_contact: string | null;
  effectif: number;
}

export interface ClubMember {
  id_adhesion: number;
  id_etudiant: number;
  cne_massar: string;
  nom: string;
  prenom: string;
  filiere: string;
  annee_etude: number;
  email: string;
  photo_path: string | null;
  fonction: string;
  date_debut: string;
  date_fin: string | null;
  actif?: boolean | null;
}

export interface StudentItem {
  id_etudiant: number;
  cne_massar: string;
  nom: string;
  prenom: string;
  filiere: string;
  annee_etude: number;
  email: string;
  telephone: string | null;
  date_naissance: string | null;
  photo_path: string | null;
  actif: boolean;
  role_code?: string | null;
  compte_actif?: boolean | null;
  clubs_actifs?: string[];
}

export interface ImportStudentsResult {
  total: number;
  inseres: number;
  rejetes: number;
  lignes: Array<{
    id_ligne: number | null;
    cne_massar: string | null;
    email: string | null;
    statut: 'IMPORTEE' | 'REJETEE';
    motif: string | null;
  }>;
}

export interface AdeItem {
  id_ade: number;
  nom: string;
  annee_univ: string;
  date_debut: string;
  date_fin: string;
  nb_membres: number;
}

export interface AdeMember {
  id_ade: number;
  id_etudiant: number;
  cne_massar: string;
  nom: string;
  prenom: string;
  filiere: string;
  annee_etude: number;
  email: string;
  photo_path: string | null;
  fonction: string;
  date_debut: string;
  date_fin: string | null;
}

export interface SponsorItem {
  id_parrain: number;
  nom: string;
  prenom: string;
  civilite: 'Mme' | 'M.' | null;
  fonction: string | null;
  departement: string | null;
  email: string;
  telephone: string | null;
  photo_path: string | null;
}

export interface SponsorshipItem {
  id_parrainage: number;
  id_parrain: number;
  id_club: number | null;
  id_ade: number | null;
  club_nom: string | null;
  ade_nom: string | null;
  date_debut: string;
  date_fin: string | null;
}

// Mandates, history, audit
export interface MandateItem {
  id_mandat: number;
  id_club: number;
  annee_univ: string;
  date_debut: string;
  date_fin: string;
  etat: 'EN_COURS' | 'TERMINE' | 'ANNULE';
}

export interface PosteItem {
  id_poste: number;
  libelle: string;
  ordre: number;
  obligatoire: boolean;
}

export interface BureauHistoryRow {
  id_mandat: number;
  id_club: number;
  club_nom?: string;
  annee_univ: string;
  date_debut: string;
  date_fin: string;
  etat: string;
  id_poste: number;
  poste_libelle?: string;
  poste?: string;
  ordre: number;
  id_etudiant: number;
  nom: string;
  prenom: string;
  photo_path?: string | null;
  filiere?: string | null;
}

export interface MandateDetail extends MandateItem {
  membres: BureauHistoryRow[];
  postes: PosteItem[];
}

export interface ActivityHistoryRow {
  id_activite: number;
  id_club: number;
  club_nom?: string;
  club?: string;
  titre: string;
  annee: number;
  type: string;
  etat: string;
  date_debut: string;
  date_fin: string;
  participants: number | null;
}

export interface AuditLogRow {
  id_audit: number;
  table_nom: string;
  operation: 'INSERT' | 'UPDATE' | 'DELETE';
  cle_ligne: string | null;
  ancienne_valeur: Record<string, unknown> | null;
  nouvelle_valeur: Record<string, unknown> | null;
  id_utilisateur: number | null;
  utilisateur_login: string | null;
  date_op: string;
  adresse_ip: string | null;
}

// Activities, calendar, bilans, attendance
export interface ActivityType {
  id_type: number;
  libelle: string;
}

export interface ActivityItem {
  id_activite: number;
  id_club: number;
  id_type: number;
  titre: string;
  description: string | null;
  objectifs: string | null;
  date_debut: string;
  date_fin: string;
  nb_participants_prevus: number;
  budget_prevu: number | string;
  etat: string;
  cree_par: number;
  cree_le?: string;
  soumise_le?: string | null;
  club_nom: string;
  club_sigle: string | null;
  type_activite: string;
}

export interface SpeakerItem {
  id_intervenant: number;
  nom: string;
  qualite: string | null;
  organisme: string | null;
  contact: string | null;
}

export interface BilanItem {
  id_activite: number;
  nb_participants_reels: number | null;
  budget_reel: number | string | null;
  synthese: string | null;
  points_forts: string | null;
  difficultes: string | null;
  prix_obtenus: string | null;
  note_satisfaction: number | string | null;
  saisi_par: number | null;
  saisi_le: string | null;
}

export interface AttendanceRow {
  id_activite: number;
  id_etudiant: number;
  present: boolean;
  cne_massar: string;
  nom: string;
  prenom: string;
  filiere: string;
  annee_etude: number;
}

export interface ActivityFileItem {
  id_fichier: number;
  id_activite: number;
  type: 'PHOTO' | 'FICHE' | 'AUTRE';
  chemin: string;
}

export interface ActivityDetail extends ActivityItem {
  cree_par_login?: string;
  intervenants: SpeakerItem[];
  reservations: Array<{
    id_reservation: number;
    id_salle: number;
    salle_nom: string;
    batiment_nom: string;
    debut: string;
    fin: string;
    statut: string;
    motif_refus: string | null;
  }>;
  validations: Array<{
    id_validation: number;
    decision: string;
    commentaire: string | null;
    date_decision: string;
    validateur_login: string;
  }>;
  bilan: BilanItem | null;
}

export interface CalendarEvent {
  id: string;
  title: string;
  start: string;
  end: string;
  color: string;
  extendedProps: {
    id_activite: number;
    id_club: number;
    club_nom: string;
    type_activite: string;
    etat: string;
    salle: string | null;
    batiment: string | null;
    nb_participants_prevus: number;
    budget_prevu: number;
  };
}

// Rooms, reservations, validation, notifications
export interface BuildingItem {
  id_batiment: number;
  nom: string;
  code: string | null;
  nb_salles: number;
}

export interface RoomItem {
  id_salle: number;
  nom: string;
  id_batiment: number;
  batiment_nom: string;
  batiment_code: string | null;
  capacite: number;
  equipements: string[];
  etat: 'DISPONIBLE' | 'MAINTENANCE';
  heures_reservees: number | string;
  taux_occupation_pct: number | string;
  nb_reservations_acceptees: number;
  nb_indisponibilites: number;
}

export interface RoomUnavailability {
  id_indisponibilite: number;
  id_salle: number;
  debut: string;
  fin: string;
  motif: string;
}

export interface AvailableRoom {
  id_salle: number;
  salle_nom?: string;
  nom?: string;
  batiment_nom: string;
  capacite: number;
  equipements?: string[];
}

export interface PlanningEntry {
  type_evenement: string;
  id_salle: number;
  salle_nom: string;
  batiment_nom: string;
  capacite: number;
  activite_titre: string | null;
  motif: string | null;
  club_nom: string | null;
  debut: string;
  fin: string;
  statut: string;
}

export interface ReservationItem {
  id_reservation: number;
  id_salle: number;
  salle_nom: string;
  batiment_nom: string;
  salle_capacite: number;
  salle_etat: string;
  id_activite: number;
  activite_titre: string;
  nb_participants_prevus: number;
  club_nom: string;
  debut: string;
  fin: string;
  statut: 'EN_ATTENTE' | 'ACCEPTEE' | 'REFUSEE' | 'ANNULEE';
  motif_refus: string | null;
  demande_par_login: string;
  traite_par_login: string | null;
  traite_le: string | null;
  capacite_insuffisante: boolean;
  en_conflit: boolean;
  has_indisponibilite: boolean;
}

export interface ValidationQueueRow {
  id_activite: number;
  titre: string;
  etat: string;
  id_club: number;
  club_nom: string;
  type_activite: string;
  date_debut: string;
  date_fin: string;
  nb_participants_prevus: number;
  budget_prevu: number | string;
  soumise_le: string | null;
  salle_nom?: string | null;
  statut_reservation?: string | null;
  conflit_salle?: boolean;
}

export interface ValidationHistoryRow {
  id_validation: number;
  id_activite: number;
  activite_titre: string;
  activite_etat: string;
  club_nom: string;
  validateur_login: string;
  decision: string;
  commentaire: string | null;
  date_decision: string;
}

export interface NotificationItem {
  id_notification: number;
  id_utilisateur: number;
  titre: string;
  message: string;
  lien: string | null;
  lu: boolean;
  cree_le: string;
}

export interface NotificationsResponse {
  items: NotificationItem[];
  total: number;
  unread_count: number;
  page: number;
  limit: number;
}

// Dashboard & documents
export interface TopClubItem {
  id_club: number;
  club_nom: string;
  club_sigle: string | null;
  nb_activites: number;
  participants_reels_total: number;
}

export interface DashboardKpi {
  annee_univ: string;
  nb_clubs_actifs: number;
  nb_etudiants_actifs: number;
  nb_activites_total: number;
  nb_brouillon: number;
  nb_soumises: number;
  nb_en_examen: number;
  nb_validees: number;
  nb_refusees: number;
  nb_realisees: number;
  nb_cloturees: number;
  nb_annulees: number;
  nb_archivees: number;
  participants_reels_total: number;
  participants_moyen: number | string;
  budget_prevu_total: number | string;
  budget_prevu_bilan_total: number | string;
  budget_reel_total: number | string;
  ecart_budget_total: number | string;
  nb_prix_obtenus: number;
  nb_bilans: number;
  taux_realisation_pct: number | string | null;
  top_5_clubs: TopClubItem[];
  annees_disponibles: string[];
}

export interface ClubStatRow {
  id_club: number;
  club_nom: string;
  club_sigle: string | null;
  domaine: string;
  annee_univ: string;
  classement: number;
  nb_activites: number;
  nb_validees: number;
  nb_realisees: number;
  nb_cloturees: number;
  nb_annulees: number;
  nb_archivees: number;
  nb_bilans: number;
  participants_prevus_total: number;
  participants_reels_total: number;
  participants_moyen: number | string;
  budget_prevu_total: number | string;
  budget_prevu_bilan_total: number | string;
  budget_reel_total: number | string;
  ecart_budget: number | string;
  nb_prix_obtenus: number;
  note_moyenne: number | string | null;
}

export interface MonthlyStatRow {
  annee_univ: string;
  mois: string;
  annee_mois: string;
  id_type: number;
  type_activite: string;
  nb_activites: number;
  nb_realisees_cloturees: number;
  participants_reels_total: number;
  budget_prevu_total: number | string;
  budget_reel_total: number | string;
}

export interface BudgetRow {
  annee_univ: string | null;
  club_nom: string | null;
  nb_activites: number;
  nb_bilans: number;
  budget_prevu_total: number | string;
  budget_prevu_bilan_total: number | string;
  budget_reel_total: number | string;
  ecart_budget: number | string;
  is_sous_total: boolean;
}

export interface RoomOccupancyRow {
  id_salle: number;
  salle_nom: string;
  batiment_nom: string;
  capacite: number;
  etat?: string;
  mois?: string;
  nb_reservations: number;
  heures_reservees: number | string;
  heures_ouvrables: number | string;
  taux_occupation_pct: number | string;
}

export interface GeneratedDocument {
  id_document: number;
  type: 'AFFICHE' | 'AUTORISATION' | 'FICHE_ACTIVITE' | 'ATTESTATION' | 'BILAN' | 'TROMBINOSCOPE';
  id_activite: number | null;
  id_club: number | null;
  chemin: string;
  hash_sha256: string;
  genere_par: number;
  genere_le: string;
  numero_reference: string;
  genere_par_login: string;
  club_nom: string | null;
  activite_titre: string | null;
}

export interface PdfPayload {
  blob: Blob;
  url: string;
  filename: string;
  reference: string;
}
