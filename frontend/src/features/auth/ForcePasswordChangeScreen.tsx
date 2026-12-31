import { useState, type FormEvent } from 'react';
import { Lock, LogOut, ShieldCheck } from 'lucide-react';
import { ApiError, changePassword } from '../../lib/api';
import type { UserProfile } from '../../types/api';

interface ForcePasswordChangeScreenProps {
  user: UserProfile;
  onComplete: () => Promise<void>;
  onLogout: () => void;
}

export function ForcePasswordChangeScreen({
  user,
  onComplete,
  onLogout,
}: ForcePasswordChangeScreenProps) {
  const [currentPw, setCurrentPw] = useState('');
  const [newPw, setNewPw] = useState('');
  const [confirmPw, setConfirmPw] = useState('');
  const [submitting, setSubmitting] = useState(false);
  const [error, setError] = useState<string | null>(null);

  const displayName =
    user.etudiant_prenom && user.etudiant_nom
      ? `${user.etudiant_prenom} ${user.etudiant_nom}`
      : user.login;

  async function handleSubmit(e: FormEvent) {
    e.preventDefault();
    setError(null);
    if (newPw.length < 8) {
      setError('Le nouveau mot de passe doit contenir au moins 8 caractères.');
      return;
    }
    if (newPw !== confirmPw) {
      setError('Les deux mots de passe ne correspondent pas.');
      return;
    }
    if (newPw === currentPw) {
      setError('Veuillez choisir un mot de passe différent de votre mot de passe provisoire.');
      return;
    }
    setSubmitting(true);
    try {
      await changePassword(currentPw, newPw);
      await onComplete();
    } catch (err) {
      setError(err instanceof ApiError ? err.message : 'Impossible de mettre à jour le mot de passe.');
    } finally {
      setSubmitting(false);
    }
  }

  return (
    <div className="min-h-screen bg-[#f5f7fa] flex flex-col justify-between px-6 py-8">
      <header className="max-w-[560px] w-full mx-auto flex items-center justify-between gap-4">
        <img
          src="/enset-logo.png"
          alt="ENSET Mohammedia"
          className="h-10 w-auto object-contain"
        />
        <button type="button" onClick={onLogout} className="btn-compact">
          <LogOut size={14} strokeWidth={1.5} />
          <span>Se déconnecter</span>
        </button>
      </header>

      <main className="max-w-[560px] w-full mx-auto my-10 view-enter">
        <section className="surface-card p-6 sm:p-8 space-y-5">
          <div className="flex items-start gap-3">
            <div className="w-10 h-10 rounded-lg bg-[#004b87]/10 text-[#004b87] flex items-center justify-center shrink-0">
              <ShieldCheck size={20} strokeWidth={1.5} />
            </div>
            <div>
              <h1 className="text-[18px] font-medium text-[#111827]">
                Définir votre mot de passe personnel
              </h1>
              <p className="text-[13px] text-[#4b5565] mt-1 leading-relaxed">
                Bienvenue {displayName}. Pour sécuriser votre compte avant votre première utilisation,
                veuillez remplacer votre mot de passe initial par un mot de passe personnel.
              </p>
            </div>
          </div>

          <form onSubmit={handleSubmit} className="space-y-4">
            <div className="space-y-1.5">
              <label htmlFor="first-pw-current" className="block text-[13px] font-medium text-[#111827]">
                Mot de passe initial
              </label>
              <div className="relative">
                <Lock size={16} strokeWidth={1.5} className="text-[#6b7487] absolute left-3 top-1/2 -translate-y-1/2 pointer-events-none" />
                <input
                  id="first-pw-current"
                  type="password"
                  required
                  autoComplete="current-password"
                  value={currentPw}
                  onChange={(e) => setCurrentPw(e.target.value)}
                  className="control-input w-full pl-9"
                />
              </div>
            </div>

            <div className="space-y-1.5">
              <label htmlFor="first-pw-new" className="block text-[13px] font-medium text-[#111827]">
                Nouveau mot de passe (8 caractères minimum)
              </label>
              <div className="relative">
                <Lock size={16} strokeWidth={1.5} className="text-[#6b7487] absolute left-3 top-1/2 -translate-y-1/2 pointer-events-none" />
                <input
                  id="first-pw-new"
                  type="password"
                  required
                  minLength={8}
                  autoComplete="new-password"
                  value={newPw}
                  onChange={(e) => setNewPw(e.target.value)}
                  className="control-input w-full pl-9"
                />
              </div>
            </div>

            <div className="space-y-1.5">
              <label htmlFor="first-pw-confirm" className="block text-[13px] font-medium text-[#111827]">
                Confirmer le nouveau mot de passe
              </label>
              <div className="relative">
                <Lock size={16} strokeWidth={1.5} className="text-[#6b7487] absolute left-3 top-1/2 -translate-y-1/2 pointer-events-none" />
                <input
                  id="first-pw-confirm"
                  type="password"
                  required
                  minLength={8}
                  autoComplete="new-password"
                  value={confirmPw}
                  onChange={(e) => setConfirmPw(e.target.value)}
                  className="control-input w-full pl-9"
                />
              </div>
            </div>

            {error && (
              <div role="alert" className="rounded-lg border border-[#dc2626]/20 bg-[#dc2626]/5 px-3 py-2 text-[13px] text-[#dc2626]">
                {error}
              </div>
            )}

            <button type="submit" disabled={submitting} className="btn-primary w-full">
              {submitting ? 'Enregistrement' : 'Valider et accéder au portail'}
            </button>
          </form>
        </section>
      </main>

      <footer className="max-w-[560px] w-full mx-auto text-center text-[12px] text-[#6b7487]">
        ENSET Mohammedia — Service de la Vie Étudiante
      </footer>
    </div>
  );
}
