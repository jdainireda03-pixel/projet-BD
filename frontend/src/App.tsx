import { useCallback, useEffect, useState } from 'react';
import { Download, RefreshCw } from 'lucide-react';
import { AppShell, type AppRoute } from './components/AppShell';
import { ActivitiesView } from './features/activities/ActivitiesView';
import { CalendarView } from './features/activities/CalendarView';
import { AdminView } from './features/admin/AdminView';
import { ForcePasswordChangeScreen } from './features/auth/ForcePasswordChangeScreen';
import { LoginScreen } from './features/auth/LoginScreen';
import { ProfileView } from './features/auth/ProfileView';
import { AdeSponsorsView } from './features/clubs/AdeSponsorsView';
import { ClubsView } from './features/clubs/ClubsView';
import { StudentsView } from './features/clubs/StudentsView';
import { DashboardView } from './features/dashboard/DashboardView';
import { DocumentsView } from './features/documents/DocumentsView';
import { HistoryAuditView } from './features/history/HistoryAuditView';
import { RoomsView } from './features/rooms/RoomsView';
import { ValidationView } from './features/rooms/ValidationView';
import {
  clearTokens,
  downloadDashboardCsv,
  fetchMe,
  getStoredTokens,
  logout,
  refreshDashboardStats,
} from './lib/api';
import type { UserProfile } from './types/api';

function defaultRouteFor(profile: UserProfile): AppRoute {
  if (profile.permissions.includes('DASHBOARD_LIRE')) return 'dashboard';
  return 'clubs';
}

const PAGE_META: Record<AppRoute, { title: string; subtitle: string }> = {
  dashboard: {
    title: 'Tableau de bord',
    subtitle: 'Indicateurs des clubs, activités et budgets',
  },
  validation: {
    title: 'Validation des activités',
    subtitle: 'Examen des demandes soumises par les clubs',
  },
  clubs: {
    title: 'Clubs et bureaux',
    subtitle: 'Fiches des clubs, adhésions, trombinoscopes et mandats',
  },
  students: {
    title: 'Étudiants',
    subtitle: 'Annuaire étudiant, photos et import de listes',
  },
  ade_sponsors: {
    title: 'ADE et parrains',
    subtitle: 'Bureau des étudiants et encadrants des clubs',
  },
  activities: {
    title: 'Activités',
    subtitle: 'Propositions, suivi, bilans et listes de présence',
  },
  calendar: {
    title: 'Calendrier',
    subtitle: 'Vue mensuelle des événements parauniversitaires',
  },
  rooms: {
    title: 'Salles et réservations',
    subtitle: 'Catalogue des locaux, créneaux libres et planning',
  },
  documents: {
    title: 'Documents',
    subtitle: 'Édition, aperçu et téléchargement des documents officiels',
  },
  history: {
    title: 'Historique et suivi',
    subtitle: 'Archives des activités, anciens bureaux et traçabilité',
  },
  admin: {
    title: 'Utilisateurs et droits',
    subtitle: 'Gestion des comptes et des autorisations par rôle',
  },
  profile: {
    title: 'Mon profil',
    subtitle: 'Informations personnelles et sécurité du compte',
  },
};

export function App() {
  const [user, setUser] = useState<UserProfile | null>(null);
  const [bootstrapping, setBootstrapping] = useState(true);
  const [route, setRoute] = useState<AppRoute>('dashboard');

  // Dashboard controls
  const [selectedYear, setSelectedYear] = useState('');
  const [availableYears, setAvailableYears] = useState<string[]>([]);
  const [refreshSignal, setRefreshSignal] = useState(0);
  const [refreshingStats, setRefreshingStats] = useState(false);
  const [exportingCsv, setExportingCsv] = useState(false);
  const [statusNotice, setStatusNotice] = useState<string | null>(null);

  // Cross-view deep links
  const [pendingClubDocId, setPendingClubDocId] = useState<number | null>(null);
  const [pendingActivityId, setPendingActivityId] = useState<number | null>(null);

  useEffect(() => {
    const { accessToken } = getStoredTokens();
    if (!accessToken) {
      setBootstrapping(false);
      return;
    }
    fetchMe()
      .then((profile) => {
        setUser(profile);
        setRoute(defaultRouteFor(profile));
      })
      .catch(() => {
        clearTokens();
      })
      .finally(() => {
        setBootstrapping(false);
      });
  }, []);

  const handleLoginSuccess = useCallback((profile: UserProfile) => {
    setUser(profile);
    setRoute(defaultRouteFor(profile));
  }, []);

  const handleRefreshProfile = useCallback(async () => {
    try {
      const fresh = await fetchMe();
      setUser(fresh);
      setRoute((current) => {
        if (current === 'dashboard' && !fresh.permissions.includes('DASHBOARD_LIRE')) return defaultRouteFor(fresh);
        if (current === 'validation' && !fresh.permissions.includes('ACTIVITE_VALIDER')) return defaultRouteFor(fresh);
        if (current === 'admin' && !fresh.permissions.includes('USER_GERER') && !fresh.permissions.includes('ROLE_GERER')) return defaultRouteFor(fresh);
        if (current === 'students' && fresh.role_code === 'ETUDIANT') return defaultRouteFor(fresh);
        return current;
      });
    } catch {
      clearTokens();
      setUser(null);
    }
  }, []);

  const handleLogout = useCallback(async () => {
    await logout();
    setUser(null);
    setSelectedYear('');
    setPendingClubDocId(null);
    setPendingActivityId(null);
  }, []);

  const handleRefreshStats = useCallback(async () => {
    setRefreshingStats(true);
    setStatusNotice(null);
    try {
      await refreshDashboardStats();
      setRefreshSignal((n) => n + 1);
      setStatusNotice('Données actualisées');
      setTimeout(() => setStatusNotice(null), 2500);
    } finally {
      setRefreshingStats(false);
    }
  }, []);

  const handleExportCsv = useCallback(async () => {
    setExportingCsv(true);
    try {
      await downloadDashboardCsv(selectedYear || undefined);
    } finally {
      setExportingCsv(false);
    }
  }, [selectedYear]);

  const handleOpenClubTrombinoscope = useCallback((clubId: number) => {
    setPendingClubDocId(clubId);
    setRoute('documents');
  }, []);

  const handleOpenActivity = useCallback((activityId: number) => {
    setPendingActivityId(activityId);
    setRoute('activities');
  }, []);

  if (bootstrapping) {
    return (
      <div className="min-h-screen bg-[#f5f7fa] flex items-center justify-center text-[13px] text-[#6b7487]">
        Chargement de votre espace
      </div>
    );
  }

  if (!user) {
    return <LoginScreen onSuccess={handleLoginSuccess} />;
  }

  if (user.doit_changer_mdp) {
    return (
      <ForcePasswordChangeScreen
        user={user}
        onComplete={handleRefreshProfile}
        onLogout={() => void handleLogout()}
      />
    );
  }

  const perms = new Set(user.permissions);
  const canDashboard = perms.has('DASHBOARD_LIRE');
  const canValidate = perms.has('ACTIVITE_VALIDER');
  const canAdmin = perms.has('USER_GERER') || perms.has('ROLE_GERER');

  const meta = PAGE_META[route];
  const subtitle =
    route === 'dashboard'
      ? selectedYear
        ? `Année universitaire ${selectedYear}`
        : 'Vue consolidée de toutes les années universitaires'
      : meta.subtitle;

  const dashboardActions =
    route === 'dashboard' && canDashboard ? (
      <>
        {statusNotice && (
          <span className="text-[12px] text-[#004b87] font-medium mr-1">{statusNotice}</span>
        )}
        <select
          aria-label="Filtrer par année universitaire"
          value={selectedYear}
          onChange={(e) => setSelectedYear(e.target.value)}
          className="control-input font-mono-tabular text-[13px]"
        >
          <option value="">Toutes les années</option>
          {availableYears.map((yr) => (
            <option key={yr} value={yr}>{yr}</option>
          ))}
        </select>

        <button
          type="button"
          disabled={refreshingStats}
          onClick={() => void handleRefreshStats()}
          className="btn-secondary"
        >
          <RefreshCw size={15} strokeWidth={1.5} className={refreshingStats ? 'animate-spin' : ''} />
          <span>{refreshingStats ? 'Actualisation' : 'Actualiser'}</span>
        </button>

        <button
          type="button"
          disabled={exportingCsv}
          onClick={() => void handleExportCsv()}
          className="btn-primary"
        >
          <Download size={15} strokeWidth={1.5} />
          <span>{exportingCsv ? 'Export' : 'Exporter CSV'}</span>
        </button>
      </>
    ) : undefined;

  return (
    <AppShell
      user={user}
      activeRoute={route}
      onSelectRoute={setRoute}
      onLogout={() => void handleLogout()}
      pageTitle={meta.title}
      pageSubtitle={subtitle}
      headerActions={dashboardActions}
    >
      {route === 'dashboard' && canDashboard && (
        <DashboardView
          selectedYear={selectedYear}
          refreshSignal={refreshSignal}
          onYearsLoaded={setAvailableYears}
          onOpenClubTrombinoscope={handleOpenClubTrombinoscope}
        />
      )}
      {route === 'validation' && canValidate && (
        <ValidationView onOpenActivity={handleOpenActivity} />
      )}
      {route === 'clubs' && (
        <ClubsView
          user={user}
          onOpenActivity={handleOpenActivity}
          onRolePotentiallyChanged={handleRefreshProfile}
        />
      )}
      {route === 'students' && user.role_code !== 'ETUDIANT' && <StudentsView user={user} />}
      {route === 'ade_sponsors' && <AdeSponsorsView user={user} />}
      {route === 'activities' && (
        <ActivitiesView
          user={user}
          initialActivityId={pendingActivityId}
          onConsumedInitialActivity={() => setPendingActivityId(null)}
        />
      )}
      {route === 'calendar' && <CalendarView onOpenActivity={handleOpenActivity} />}
      {route === 'rooms' && <RoomsView user={user} />}
      {route === 'documents' && (
        <DocumentsView
          user={user}
          initialClubTrombinoscopeId={pendingClubDocId}
          onConsumedInitialClub={() => setPendingClubDocId(null)}
        />
      )}
      {route === 'history' && <HistoryAuditView user={user} />}
      {route === 'admin' && canAdmin && <AdminView currentUser={user} />}
      {route === 'profile' && <ProfileView user={user} />}
    </AppShell>
  );
}
