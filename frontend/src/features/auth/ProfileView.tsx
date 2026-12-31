import { useState, type FormEvent } from 'react';
import { ApiError, changePassword } from '../../lib/api';
import { formatDateTime, PERMISSION_LABELS } from '../../lib/format';
import type { UserProfile } from '../../types/api';

interface ProfileViewProps {
  user: UserProfile;
}

export function ProfileView({ user }: ProfileViewProps) {
  const [currentPw, setCurrentPw] = useState('');
  const [newPw, setNewPw] = useState('');
  const [confirmPw, setConfirmPw] = useState('');
  const [submitting, setSubmitting] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const [success, setSuccess] = useState<string | null>(null);

  async function handleSubmit(e: FormEvent) {
    e.preventDefault();
    setError(null);
    setSuccess(null);
    if (newPw !== confirmPw) {
      setError('Les deux mots de passe ne correspondent pas.');
      return;
    }
    setSubmitting(true);
    try {
      const res = await changePassword(currentPw, newPw);
      setSuccess(res.message);
      setCurrentPw('');
      setNewPw('');
      setConfirmPw('');
    } catch (err) {
      setError(err instanceof ApiError ? err.message : 'Erreur lors du changement de mot de passe.');
    } finally {
      setSubmitting(false);
    }
  }

  return (
    <div className="grid grid-cols-1 lg:grid-cols-12 gap-6 view-enter">
      <section className="lg:col-span-6 surface-card p-6 space-y-5">
        <div>
          <h2 className="text-[16px] font-medium text-[#111827]">Informations du compte</h2>
          <p className="text-[13px] text-[#6b7487] mt-0.5">
            Profil rattaché à votre rôle sur le portail
          </p>
        </div>

        <dl className="divide-y divide-[#111827]/6 text-[13px]">
          {user.etudiant_nom && (
            <div className="py-3 flex justify-between gap-4">
              <dt className="text-[#6b7487]">Étudiant</dt>
              <dd className="text-[#111827] font-medium">
                {user.etudiant_prenom} {user.etudiant_nom}
              </dd>
            </div>
          )}
          {user.etudiant_cne && (
            <div className="py-3 flex justify-between gap-4">
              <dt className="text-[#6b7487]">CNE / Massar</dt>
              <dd className="font-mono-tabular text-[#111827]">{user.etudiant_cne}</dd>
            </div>
          )}
          {user.etudiant_filiere && (
            <div className="py-3 flex justify-between gap-4">
              <dt className="text-[#6b7487]">Filière</dt>
              <dd className="text-[#4b5565]">
                {user.etudiant_filiere}
                {user.etudiant_annee ? ` · ${user.etudiant_annee}A` : ''}
              </dd>
            </div>
          )}
          <div className="py-3 flex justify-between gap-4">
            <dt className="text-[#6b7487]">Identifiant</dt>
            <dd className="font-mono-tabular text-[#111827] font-medium">{user.login}</dd>
          </div>
          <div className="py-3 flex justify-between gap-4">
            <dt className="text-[#6b7487]">Adresse e-mail</dt>
            <dd className="text-[#111827]">{user.email}</dd>
          </div>
          <div className="py-3 flex justify-between gap-4">
            <dt className="text-[#6b7487]">Fonction</dt>
            <dd className="text-[#111827] font-medium">{user.role_libelle}</dd>
          </div>
          <div className="py-3 flex justify-between gap-4">
            <dt className="text-[#6b7487]">Dernière connexion</dt>
            <dd className="font-mono-tabular text-[#4b5565]">{formatDateTime(user.derniere_connexion)}</dd>
          </div>
        </dl>

        <div className="pt-2 border-t border-[#111827]/8">
          <p className="text-[12px] text-[#6b7487] mb-2">Autorisations actives</p>
          <div className="flex flex-wrap gap-1.5">
            {user.permissions.map((code) => (
              <span
                key={code}
                className="px-2.5 py-1 rounded-md bg-[#eceff4] text-[12px] text-[#4b5565]"
              >
                {PERMISSION_LABELS[code] || code}
              </span>
            ))}
          </div>
        </div>
      </section>

      <section className="lg:col-span-6 surface-card p-6 space-y-5">
        <div>
          <h2 className="text-[16px] font-medium text-[#111827]">Sécurité</h2>
          <p className="text-[13px] text-[#6b7487] mt-0.5">
            Modifier votre mot de passe d&apos;accès
          </p>
        </div>

        <form onSubmit={handleSubmit} className="space-y-4">
          <div className="space-y-1.5">
            <label htmlFor="pw-current" className="block text-[13px] font-medium text-[#111827]">
              Mot de passe actuel
            </label>
            <input
              id="pw-current"
              type="password"
              required
              value={currentPw}
              onChange={(e) => setCurrentPw(e.target.value)}
              className="control-input w-full"
            />
          </div>

          <div className="space-y-1.5">
            <label htmlFor="pw-new" className="block text-[13px] font-medium text-[#111827]">
              Nouveau mot de passe (8 caractères minimum)
            </label>
            <input
              id="pw-new"
              type="password"
              required
              minLength={8}
              value={newPw}
              onChange={(e) => setNewPw(e.target.value)}
              className="control-input w-full"
            />
          </div>

          <div className="space-y-1.5">
            <label htmlFor="pw-confirm" className="block text-[13px] font-medium text-[#111827]">
              Confirmer le nouveau mot de passe
            </label>
            <input
              id="pw-confirm"
              type="password"
              required
              minLength={8}
              value={confirmPw}
              onChange={(e) => setConfirmPw(e.target.value)}
              className="control-input w-full"
            />
          </div>

          {error && (
            <div role="alert" className="rounded-lg border border-[#dc2626]/20 bg-[#dc2626]/5 px-3 py-2 text-[13px] text-[#dc2626]">
              {error}
            </div>
          )}
          {success && (
            <div className="rounded-lg border border-[#16a34a]/25 bg-[#16a34a]/5 px-3 py-2 text-[13px] text-[#16a34a]">
              {success}
            </div>
          )}

          <button type="submit" disabled={submitting} className="btn-primary">
            {submitting ? 'Mise à jour' : 'Enregistrer le mot de passe'}
          </button>
        </form>
      </section>
    </div>
  );
}
