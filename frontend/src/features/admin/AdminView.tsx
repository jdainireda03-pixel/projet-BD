import { useCallback, useEffect, useState, type FormEvent } from 'react';
import { AlertCircle, KeyRound, LockOpen, Plus, Save, Search } from 'lucide-react';
import { Modal } from '../../components/Modal';
import { StatusBadge } from '../../components/StatusBadge';
import {
  ApiError,
  createUser,
  fetchPermissions,
  fetchRoles,
  fetchUsers,
  resetUserInitialPassword,
  updateRolePermissions,
  updateUser,
} from '../../lib/api';
import { formatDateTime, PERMISSION_LABELS, ROLE_LABELS } from '../../lib/format';
import type { PermissionItem, RoleItem, UserProfile } from '../../types/api';

const STAFF_AND_ALL_ROLE_CODES = ['ADMIN', 'RVE', 'ADMINISTRATION', 'PRESIDENT', 'BUREAU', 'ETUDIANT', 'PARRAIN'];

interface AdminViewProps {
  currentUser: UserProfile;
}

export function AdminView({ currentUser }: AdminViewProps) {
  const [tab, setTab] = useState<'users' | 'matrix'>('users');
  const [users, setUsers] = useState<UserProfile[]>([]);
  const [roles, setRoles] = useState<RoleItem[]>([]);
  const [permissions, setPermissions] = useState<PermissionItem[]>([]);
  const [roleDrafts, setRoleDrafts] = useState<Record<number, Set<string>>>({});
  const [error, setError] = useState<string | null>(null);
  const [notice, setNotice] = useState<string | null>(null);
  const [saving, setSaving] = useState(false);

  // User filters
  const [userSearch, setUserSearch] = useState('');
  const [filterRole, setFilterRole] = useState('');
  const [filterStatus, setFilterStatus] = useState<'' | 'active' | 'inactive'>('');

  const [createOpen, setCreateOpen] = useState(false);
  const [form, setForm] = useState({
    login: '',
    email: '',
    password: '',
    role_code: 'RVE',
  });

  const loadUsers = useCallback(async () => {
    const actifParam =
      filterStatus === 'active' ? true : filterStatus === 'inactive' ? false : undefined;
    const uRes = await fetchUsers({
      q: userSearch.trim() || undefined,
      role: filterRole || undefined,
      actif: actifParam,
    });
    setUsers(uRes);
  }, [userSearch, filterRole, filterStatus]);

  const loadMeta = useCallback(async () => {
    const [rRes, pRes] = await Promise.all([fetchRoles(), fetchPermissions()]);
    setRoles(rRes);
    setPermissions(pRes);
    const drafts: Record<number, Set<string>> = {};
    for (const r of rRes) {
      drafts[r.id_role] = new Set(r.permissions);
    }
    setRoleDrafts(drafts);
  }, []);

  useEffect(() => {
    void loadMeta().catch((err) => {
      setError(err instanceof ApiError ? err.message : 'Erreur lors du chargement des rôles.');
    });
  }, [loadMeta]);

  useEffect(() => {
    setError(null);
    void loadUsers().catch((err) => {
      setError(err instanceof ApiError ? err.message : 'Erreur lors du chargement des utilisateurs.');
    });
  }, [loadUsers]);

  async function handleCreateUser(e: FormEvent) {
    e.preventDefault();
    setSaving(true);
    setError(null);
    setNotice(null);
    try {
      await createUser({
        login: form.login.trim(),
        email: form.email.trim(),
        password: form.password,
        role_code: form.role_code,
      });
      setCreateOpen(false);
      setForm({ login: '', email: '', password: '', role_code: 'RVE' });
      setNotice('Compte utilisateur créé');
      await loadUsers();
    } catch (err) {
      setError(err instanceof ApiError ? err.message : 'Création du compte impossible.');
    } finally {
      setSaving(false);
    }
  }

  async function handleToggleActive(u: UserProfile) {
    setError(null);
    setNotice(null);
    try {
      await updateUser(u.id_utilisateur, { actif: !u.actif });
      setNotice(u.actif ? `Compte ${u.login} désactivé` : `Compte ${u.login} réactivé`);
      await loadUsers();
    } catch (err) {
      setError(err instanceof ApiError ? err.message : 'Modification impossible.');
    }
  }

  async function handleUnlock(u: UserProfile) {
    setError(null);
    setNotice(null);
    try {
      await updateUser(u.id_utilisateur, { unlock: true });
      setNotice(`Compte ${u.login} déverrouillé`);
      await loadUsers();
    } catch (err) {
      setError(err instanceof ApiError ? err.message : 'Déverrouillage impossible.');
    }
  }

  async function handleResetInitialPassword(u: UserProfile) {
    setError(null);
    setNotice(null);
    try {
      const res = await resetUserInitialPassword(u.id_utilisateur);
      setNotice(`${u.login} : ${res.message}`);
      await loadUsers();
    } catch (err) {
      setError(err instanceof ApiError ? err.message : 'Réinitialisation impossible.');
    }
  }

  function togglePerm(roleId: number, code: string) {
    setRoleDrafts((prev) => {
      const next = new Set(prev[roleId] || []);
      if (next.has(code)) next.delete(code);
      else next.add(code);
      return { ...prev, [roleId]: next };
    });
  }

  async function saveRole(role: RoleItem) {
    setSaving(true);
    setError(null);
    setNotice(null);
    try {
      const codes = Array.from(roleDrafts[role.id_role] || []);
      await updateRolePermissions(role.id_role, codes);
      setNotice(`Droits enregistrés pour ${role.libelle}`);
      await loadMeta();
    } catch (err) {
      setError(err instanceof ApiError ? err.message : 'Sauvegarde impossible.');
    } finally {
      setSaving(false);
    }
  }

  return (
    <div className="space-y-6 view-enter">
      <div className="flex flex-wrap items-center justify-between gap-3">
        <div className="inline-flex rounded-lg border border-[#111827]/10 bg-white p-1 gap-1">
          <button
            type="button"
            onClick={() => setTab('users')}
            className={[
              'h-8 px-3.5 rounded-md text-[13px] cursor-pointer',
              tab === 'users' ? 'bg-[#edf1f6] text-[#111827] font-medium' : 'text-[#6b7487] hover:text-[#111827]',
            ].join(' ')}
          >
            Utilisateurs ({users.length})
          </button>
          <button
            type="button"
            onClick={() => setTab('matrix')}
            className={[
              'h-8 px-3.5 rounded-md text-[13px] cursor-pointer',
              tab === 'matrix' ? 'bg-[#edf1f6] text-[#111827] font-medium' : 'text-[#6b7487] hover:text-[#111827]',
            ].join(' ')}
          >
            Rôles et permissions
          </button>
        </div>

        {tab === 'users' && (
          <button type="button" onClick={() => setCreateOpen(true)} className="btn-primary">
            <Plus size={15} strokeWidth={1.5} />
            <span>Nouvel utilisateur</span>
          </button>
        )}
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

      {tab === 'users' ? (
        <div className="space-y-4">
          <div className="flex flex-wrap items-center gap-2">
            <div className="relative">
              <Search size={15} strokeWidth={1.5} className="text-[#6b7487] absolute left-3 top-1/2 -translate-y-1/2 pointer-events-none" />
              <input
                type="search"
                value={userSearch}
                onChange={(e) => setUserSearch(e.target.value)}
                placeholder="Identifiant, e-mail, nom ou CNE"
                className="control-input pl-8 w-[260px]"
              />
            </div>
            <select
              aria-label="Filtrer par rôle"
              value={filterRole}
              onChange={(e) => setFilterRole(e.target.value)}
              className="control-input"
            >
              <option value="">Tous les rôles</option>
              {STAFF_AND_ALL_ROLE_CODES.map((code) => (
                <option key={code} value={code}>{ROLE_LABELS[code] || code}</option>
              ))}
            </select>
            <select
              aria-label="Filtrer par statut"
              value={filterStatus}
              onChange={(e) => setFilterStatus(e.target.value as '' | 'active' | 'inactive')}
              className="control-input"
            >
              <option value="">Tous les statuts</option>
              <option value="active">Actifs</option>
              <option value="inactive">Désactivés</option>
            </select>
          </div>

          <section className="surface-card overflow-hidden">
            <div className="overflow-x-auto">
              <table className="w-full border-collapse text-left">
                <thead>
                  <tr className="border-b border-[#111827]/8 text-[12px] text-[#6b7487]">
                    <th className="py-2.5 pl-4 pr-3 font-medium">Compte</th>
                    <th className="py-2.5 px-3 font-medium">Rôle</th>
                    <th className="py-2.5 px-3 font-medium">Dernière connexion</th>
                    <th className="py-2.5 px-3 font-medium">Statut</th>
                    <th className="py-2.5 pl-3 pr-4 font-medium text-right">Actions</th>
                  </tr>
                </thead>
                <tbody className="divide-y divide-[#111827]/6 text-[13px]">
                  {users.map((u) => {
                    const isSelf = u.id_utilisateur === currentUser.id_utilisateur;
                    const canResetInitial = u.id_etudiant !== null || u.id_parrain !== null;
                    return (
                      <tr key={u.id_utilisateur} className="hover:bg-[#f5f7fa]">
                        <td className="py-2.5 pl-4 pr-3">
                          <p className="font-mono-tabular font-medium text-[#111827]">{u.login}</p>
                          <p className="text-[12px] text-[#6b7487]">
                            {u.etudiant_nom
                              ? `${u.etudiant_prenom || ''} ${u.etudiant_nom} · ${u.etudiant_cne || ''}`
                              : u.email}
                          </p>
                        </td>
                        <td className="py-2.5 px-3">
                          <p className="text-[#111827]">{u.role_libelle}</p>
                          {u.id_etudiant !== null && (
                            <p className="text-[11px] text-[#6b7487]">Synchronisé via les mandats</p>
                          )}
                        </td>
                        <td className="py-2.5 px-3 font-mono-tabular text-[12px] text-[#6b7487]">
                          {formatDateTime(u.derniere_connexion)}
                        </td>
                        <td className="py-2.5 px-3">
                          <StatusBadge status={u.actif ? 'ACTIF' : 'DESACTIVE'} />
                        </td>
                        <td className="py-2.5 pl-3 pr-4 text-right whitespace-nowrap">
                          <div className="inline-flex items-center gap-1.5">
                            {u.verrouille_jusqua && (
                              <button type="button" onClick={() => void handleUnlock(u)} className="btn-compact">
                                <LockOpen size={14} strokeWidth={1.5} />
                                <span>Déverrouiller</span>
                              </button>
                            )}
                            {canResetInitial && (
                              <button
                                type="button"
                                onClick={() => void handleResetInitialPassword(u)}
                                className="btn-compact"
                                title="Réinitialiser le mot de passe initial"
                              >
                                <KeyRound size={14} strokeWidth={1.5} />
                                <span>Réinitialiser</span>
                              </button>
                            )}
                            {!isSelf && (
                              <button type="button" onClick={() => void handleToggleActive(u)} className="btn-compact">
                                {u.actif ? 'Désactiver' : 'Réactiver'}
                              </button>
                            )}
                          </div>
                        </td>
                      </tr>
                    );
                  })}
                </tbody>
              </table>
            </div>
          </section>
        </div>
      ) : (
        <section className="surface-card overflow-hidden">
          <div className="overflow-x-auto">
            <table className="w-full border-collapse text-left text-[12px]">
              <thead>
                <tr className="border-b border-[#111827]/8 text-[#6b7487]">
                  <th className="py-3 pl-4 pr-3 font-medium">Permission</th>
                  {roles.map((r) => (
                    <th key={r.id_role} className="py-3 px-2 font-medium text-center">
                      <div className="text-[#111827]">{r.libelle}</div>
                      <button
                        type="button"
                        disabled={saving}
                        onClick={() => void saveRole(r)}
                        className="btn-compact mt-1.5 mx-auto"
                      >
                        <Save size={12} strokeWidth={1.5} />
                        <span>Enregistrer</span>
                      </button>
                    </th>
                  ))}
                </tr>
              </thead>
              <tbody className="divide-y divide-[#111827]/6">
                {permissions.map((p) => (
                  <tr key={p.id_permission} className="hover:bg-[#f5f7fa]">
                    <td className="py-2.5 pl-4 pr-3">
                      <p className="font-medium text-[#111827]">{PERMISSION_LABELS[p.code] || p.code}</p>
                      {p.description && <p className="text-[11px] text-[#6b7487]">{p.description}</p>}
                    </td>
                    {roles.map((r) => {
                      const checked = roleDrafts[r.id_role]?.has(p.code) ?? false;
                      return (
                        <td key={r.id_role} className="py-2.5 px-2 text-center">
                          <input
                            type="checkbox"
                            checked={checked}
                            onChange={() => togglePerm(r.id_role, p.code)}
                            aria-label={`${r.libelle} — ${PERMISSION_LABELS[p.code] || p.code}`}
                            className="w-4 h-4 accent-[#004b87] cursor-pointer"
                          />
                        </td>
                      );
                    })}
                  </tr>
                ))}
              </tbody>
            </table>
          </div>
        </section>
      )}

      <Modal
        open={createOpen}
        title="Créer un compte utilisateur"
        subtitle="Les comptes étudiants et parrains sont créés automatiquement lors de leur ajout dans l'annuaire"
        onClose={() => setCreateOpen(false)}
      >
        <form onSubmit={handleCreateUser} className="space-y-4">
          <div className="space-y-1">
            <label className="block text-[13px] font-medium text-[#111827]">Identifiant</label>
            <input required minLength={3} value={form.login} onChange={(e) => setForm({ ...form, login: e.target.value })} className="control-input w-full" />
          </div>
          <div className="space-y-1">
            <label className="block text-[13px] font-medium text-[#111827]">E-mail</label>
            <input type="email" required value={form.email} onChange={(e) => setForm({ ...form, email: e.target.value })} className="control-input w-full" />
          </div>
          <div className="space-y-1">
            <label className="block text-[13px] font-medium text-[#111827]">Mot de passe initial</label>
            <input type="password" required minLength={8} value={form.password} onChange={(e) => setForm({ ...form, password: e.target.value })} className="control-input w-full" />
          </div>
          <div className="space-y-1">
            <label className="block text-[13px] font-medium text-[#111827]">Rôle</label>
            <select value={form.role_code} onChange={(e) => setForm({ ...form, role_code: e.target.value })} className="control-input w-full">
              {STAFF_AND_ALL_ROLE_CODES.map((code) => (
                <option key={code} value={code}>{ROLE_LABELS[code] || code}</option>
              ))}
            </select>
          </div>
          <div className="flex justify-end gap-2 pt-2">
            <button type="button" onClick={() => setCreateOpen(false)} className="btn-secondary">Annuler</button>
            <button type="submit" disabled={saving} className="btn-primary">Créer le compte</button>
          </div>
        </form>
      </Modal>
    </div>
  );
}
