import { useState, type ReactNode } from 'react';
import {
  BarChart3,
  Building2,
  Calendar,
  CheckCircle2,
  ClipboardList,
  FileText,
  GraduationCap,
  History,
  LogOut,
  Menu,
  Shield,
  UserCircle2,
  Users,
  X,
} from 'lucide-react';
import type { UserProfile } from '../types/api';
import { NotificationBell } from './NotificationBell';

export type AppRoute =
  | 'dashboard'
  | 'validation'
  | 'clubs'
  | 'students'
  | 'ade_sponsors'
  | 'activities'
  | 'calendar'
  | 'rooms'
  | 'documents'
  | 'history'
  | 'admin'
  | 'profile';

interface NavEntry {
  id: AppRoute;
  label: string;
  icon: typeof BarChart3;
  visible: boolean;
}

interface NavGroup {
  label: string;
  items: NavEntry[];
}

interface AppShellProps {
  user: UserProfile;
  activeRoute: AppRoute;
  onSelectRoute: (route: AppRoute) => void;
  onLogout: () => void;
  pageTitle: string;
  pageSubtitle?: string;
  headerActions?: ReactNode;
  children: ReactNode;
}

export function AppShell({
  user,
  activeRoute,
  onSelectRoute,
  onLogout,
  pageTitle,
  pageSubtitle,
  headerActions,
  children,
}: AppShellProps) {
  const [mobileNavOpen, setMobileNavOpen] = useState(false);

  const perms = new Set(user.permissions);
  const canDashboard = perms.has('DASHBOARD_LIRE');
  const canValidate = perms.has('ACTIVITE_VALIDER');
  const canAdmin = perms.has('USER_GERER') || perms.has('ROLE_GERER');
  const canViewStudents = user.role_code !== 'ETUDIANT';
  const displayName =
    user.etudiant_prenom && user.etudiant_nom
      ? `${user.etudiant_prenom} ${user.etudiant_nom}`
      : user.login;

  const navGroups: NavGroup[] = [
    {
      label: 'Pilotage',
      items: [
        { id: 'dashboard', label: 'Tableau de bord', icon: BarChart3, visible: canDashboard },
        { id: 'validation', label: 'Validation', icon: CheckCircle2, visible: canValidate },
      ],
    },
    {
      label: 'Vie associative',
      items: [
        { id: 'clubs', label: 'Clubs et bureaux', icon: Users, visible: true },
        { id: 'students', label: 'Étudiants', icon: GraduationCap, visible: canViewStudents },
        { id: 'ade_sponsors', label: 'ADE et parrains', icon: UserCircle2, visible: true },
      ],
    },
    {
      label: 'Activités et logistique',
      items: [
        { id: 'activities', label: 'Activités', icon: ClipboardList, visible: true },
        { id: 'calendar', label: 'Calendrier', icon: Calendar, visible: true },
        { id: 'rooms', label: 'Salles et réservations', icon: Building2, visible: true },
      ],
    },
    {
      label: 'Documents et suivi',
      items: [
        { id: 'documents', label: 'Documents', icon: FileText, visible: true },
        { id: 'history', label: 'Historique et suivi', icon: History, visible: true },
      ],
    },
    {
      label: 'Administration',
      items: [
        { id: 'admin', label: 'Utilisateurs et droits', icon: Shield, visible: canAdmin },
      ],
    },
  ];

  const visibleGroups = navGroups
    .map((group) => ({ ...group, items: group.items.filter((i) => i.visible) }))
    .filter((group) => group.items.length > 0);

  const sidebarContent = (
    <div className="flex flex-col h-full">
      <div className="px-4 py-3.5 bg-white border-b border-[#111827]/8 flex items-center justify-between gap-2 shrink-0">
        <div className="min-w-0">
          <img
            src="/enset-logo.png"
            alt="ENSET Mohammedia"
            className="h-9 w-auto max-w-[196px] object-contain"
          />
          <p className="text-[12px] text-[#6b7487] mt-1.5 leading-none">
            Vie Étudiante
          </p>
        </div>
        <button
          type="button"
          onClick={() => setMobileNavOpen(false)}
          className="lg:hidden p-1.5 rounded-md text-[#4b5565] hover:bg-black/5 cursor-pointer shrink-0"
          aria-label="Fermer le menu"
        >
          <X size={16} strokeWidth={1.5} />
        </button>
      </div>

      <nav className="flex-1 px-3 py-4 overflow-y-auto" aria-label="Navigation principale">
        {visibleGroups.map((group, groupIdx) => (
          <div key={group.label} className={groupIdx > 0 ? 'mt-5' : ''}>
            <p className="px-2.5 text-[12px] text-[#6b7487] mb-1.5">{group.label}</p>
            <div className="space-y-0.5">
              {group.items.map((item) => {
                const Icon = item.icon;
                const active = activeRoute === item.id;
                return (
                  <button
                    key={item.id}
                    type="button"
                    onClick={() => {
                      onSelectRoute(item.id);
                      setMobileNavOpen(false);
                    }}
                    className={[
                      'w-full h-9 px-2.5 gap-2.5 rounded-lg flex items-center text-[14px] transition-colors duration-150 cursor-pointer',
                      active
                        ? 'bg-white text-[#111827] font-medium border border-[#004b87]/18 shadow-[0_1px_2px_rgba(17,24,39,0.05)]'
                        : 'text-[#4b5565] hover:bg-[#111827]/5 hover:text-[#111827] border border-transparent',
                    ].join(' ')}
                  >
                    <span className="w-4 flex items-center justify-center shrink-0">
                      <Icon
                        size={16}
                        strokeWidth={1.5}
                        className={active ? 'text-[#004b87]' : 'text-[#6b7487]'}
                      />
                    </span>
                    <span className="truncate">{item.label}</span>
                  </button>
                );
              })}
            </div>
          </div>
        ))}
      </nav>

      <div className="p-3 border-t border-[#111827]/8 shrink-0 space-y-2">
        <button
          type="button"
          onClick={() => {
            onSelectRoute('profile');
            setMobileNavOpen(false);
          }}
          className={[
            'w-full px-2.5 py-2 rounded-lg text-left transition-colors duration-150 cursor-pointer',
            activeRoute === 'profile'
              ? 'bg-white border border-[#004b87]/18'
              : 'hover:bg-[#111827]/5 border border-transparent',
          ].join(' ')}
        >
          <p className="text-[13px] font-medium text-[#111827] truncate">{displayName}</p>
          <p className="text-[12px] text-[#6b7487] truncate">{user.role_libelle}</p>
        </button>
        <button
          type="button"
          onClick={onLogout}
          className="btn-compact w-full justify-center"
        >
          <LogOut size={14} strokeWidth={1.5} />
          <span>Se déconnecter</span>
        </button>
      </div>
    </div>
  );

  return (
    <div className="min-h-screen bg-[#f5f7fa] flex">
      <aside className="hidden lg:block w-[260px] shrink-0 bg-[#edf1f6] border-r border-[#111827]/8 sticky top-0 h-screen">
        {sidebarContent}
      </aside>

      {mobileNavOpen && (
        <div className="fixed inset-0 z-50 lg:hidden flex">
          <div
            className="fixed inset-0 bg-[#111827]/25"
            onClick={() => setMobileNavOpen(false)}
            aria-hidden="true"
          />
          <aside className="relative z-10 w-[264px] max-w-[85vw] bg-[#edf1f6] h-full border-r border-[#111827]/8 shadow-[0_8px_24px_rgba(17,24,39,0.1)]">
            {sidebarContent}
          </aside>
        </div>
      )}

      <div className="flex-1 min-w-0 flex flex-col">
        <header className="min-h-14 bg-white border-b border-[#111827]/8 sticky top-0 z-30">
          <div className="max-w-[1480px] mx-auto px-6 py-3 flex flex-wrap items-center justify-between gap-3">
            <div className="flex items-center gap-3 min-w-0">
              <button
                type="button"
                onClick={() => setMobileNavOpen(true)}
                className="lg:hidden p-2 -ml-2 rounded-lg text-[#4b5565] hover:bg-[#eceff4] cursor-pointer"
                aria-label="Ouvrir la navigation"
              >
                <Menu size={18} strokeWidth={1.5} />
              </button>
              <div className="min-w-0">
                <h1 className="text-[18px] font-medium text-[#111827] leading-tight truncate">
                  {pageTitle}
                </h1>
                {pageSubtitle && (
                  <p className="text-[12px] text-[#6b7487] truncate">{pageSubtitle}</p>
                )}
              </div>
            </div>
            <div className="flex flex-wrap items-center gap-2">
              {headerActions}
              <NotificationBell userId={user.id_utilisateur} />
            </div>
          </div>
        </header>

        <main className="flex-1 max-w-[1480px] w-full mx-auto px-6 py-6 space-y-6">
          {children}
        </main>
      </div>
    </div>
  );
}
