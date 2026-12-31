import { useState, type FormEvent } from 'react';
import { ArrowLeft, Lock, Mail, User } from 'lucide-react';
import { ApiError, forgotPassword, login } from '../../lib/api';
import type { UserProfile } from '../../types/api';

interface LoginScreenProps {
  onSuccess: (user: UserProfile) => void;
}

export function LoginScreen({ onSuccess }: LoginScreenProps) {
  const [mode, setMode] = useState<'login' | 'forgot'>('login');
  const [loginName, setLoginName] = useState('');
  const [password, setPassword] = useState('');
  const [resetEmail, setResetEmail] = useState('');
  const [submitting, setSubmitting] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const [notice, setNotice] = useState<string | null>(null);

  async function handleLogin(event: FormEvent) {
    event.preventDefault();
    setError(null);
    setSubmitting(true);
    try {
      const res = await login(loginName, password);
      onSuccess(res.user);
    } catch (err) {
      setError(
        err instanceof ApiError
          ? err.message
          : 'Impossible de joindre le serveur. Réessayez dans un instant.',
      );
    } finally {
      setSubmitting(false);
    }
  }

  async function handleForgot(event: FormEvent) {
    event.preventDefault();
    setError(null);
    setNotice(null);
    setSubmitting(true);
    try {
      const res = await forgotPassword(resetEmail);
      setNotice(res.message);
    } catch (err) {
      setError(err instanceof ApiError ? err.message : 'Erreur lors de la demande.');
    } finally {
      setSubmitting(false);
    }
  }

  return (
    <div className="min-h-screen bg-[#f5f7fa] flex flex-col justify-between px-6 py-8">
      <header className="max-w-[960px] w-full mx-auto flex items-center justify-between gap-4">
        <img
          src="/enset-logo.png"
          alt="ENSET Mohammedia — Université Hassan II de Casablanca"
          className="h-11 w-auto object-contain"
        />
        <span className="text-[13px] text-[#6b7487]">Portail de la vie étudiante</span>
      </header>

      <main className="max-w-[960px] w-full mx-auto my-12 grid grid-cols-1 lg:grid-cols-12 gap-10 items-center view-enter">
        <section className="lg:col-span-6 space-y-5">
          <div className="space-y-3">
            <p className="text-[13px] text-[#004b87] font-medium">
              ENSET Mohammedia
            </p>
            <h1 className="text-[32px] leading-[1.15] font-medium text-[#111827] tracking-[-0.015em]">
              Gestion des clubs et activités parauniversitaires
            </h1>
            <p className="text-[15px] leading-[22px] text-[#4b5565] max-w-[44ch]">
              Organisez la vie associative du campus : adhésions, mandats des bureaux, propositions d&apos;activités, réservations de salles, validations et documents officiels.
            </p>
          </div>

          <div className="border-t border-[#111827]/8 pt-5 grid grid-cols-3 gap-4">
            <div>
              <p className="text-[14px] font-medium text-[#111827]">Clubs et ADE</p>
              <p className="text-[12px] text-[#6b7487] mt-1">Membres, bureaux et parrains</p>
            </div>
            <div>
              <p className="text-[14px] font-medium text-[#111827]">Logistique</p>
              <p className="text-[12px] text-[#6b7487] mt-1">Calendrier et salles</p>
            </div>
            <div>
              <p className="text-[14px] font-medium text-[#111827]">Suivi officiel</p>
              <p className="text-[12px] text-[#6b7487] mt-1">Bilans, statistiques et PDF</p>
            </div>
          </div>
        </section>

        <section className="lg:col-span-6">
          <div className="surface-card p-6 space-y-5">
            {mode === 'login' ? (
              <>
                <div>
                  <h2 className="text-[18px] font-medium text-[#111827]">Connexion</h2>
                  <p className="text-[13px] text-[#6b7487] mt-1">
                    Accédez à votre espace avec vos identifiants institutionnels
                  </p>
                </div>

                <form onSubmit={handleLogin} className="space-y-4">
                  <div className="space-y-1.5">
                    <label htmlFor="login-input" className="block text-[13px] font-medium text-[#111827]">
                      Identifiant ou adresse e-mail
                    </label>
                    <div className="relative">
                      <User
                        size={16}
                        strokeWidth={1.5}
                        className="text-[#6b7487] absolute left-3 top-1/2 -translate-y-1/2 pointer-events-none"
                      />
                      <input
                        id="login-input"
                        type="text"
                        autoComplete="username"
                        value={loginName}
                        onChange={(e) => setLoginName(e.target.value)}
                        placeholder="Identifiant ou e-mail institutionnel"
                        required
                        className="control-input w-full pl-9"
                      />
                    </div>
                  </div>

                  <div className="space-y-1.5">
                    <div className="flex items-center justify-between">
                      <label htmlFor="password-input" className="block text-[13px] font-medium text-[#111827]">
                        Mot de passe
                      </label>
                      <button
                        type="button"
                        onClick={() => {
                          setMode('forgot');
                          setError(null);
                          setNotice(null);
                        }}
                        className="text-[12px] text-[#004b87] hover:underline cursor-pointer"
                      >
                        Mot de passe oublié
                      </button>
                    </div>
                    <div className="relative">
                      <Lock
                        size={16}
                        strokeWidth={1.5}
                        className="text-[#6b7487] absolute left-3 top-1/2 -translate-y-1/2 pointer-events-none"
                      />
                      <input
                        id="password-input"
                        type="password"
                        autoComplete="current-password"
                        value={password}
                        onChange={(e) => setPassword(e.target.value)}
                        placeholder="Votre mot de passe"
                        required
                        className="control-input w-full pl-9"
                      />
                    </div>
                  </div>

                  {error && (
                    <div
                      role="alert"
                      className="rounded-lg border border-[#dc2626]/20 bg-[#dc2626]/5 px-3 py-2 text-[13px] text-[#dc2626]"
                    >
                      {error}
                    </div>
                  )}

                  <button type="submit" disabled={submitting} className="btn-primary w-full">
                    {submitting ? 'Connexion en cours' : 'Se connecter'}
                  </button>
                </form>
              </>
            ) : (
              <>
                <div className="space-y-1">
                  <button
                    type="button"
                    onClick={() => {
                      setMode('login');
                      setError(null);
                      setNotice(null);
                    }}
                    className="inline-flex items-center gap-1.5 text-[12px] text-[#6b7487] hover:text-[#111827] cursor-pointer mb-1"
                  >
                    <ArrowLeft size={14} strokeWidth={1.5} />
                    <span>Retour à la connexion</span>
                  </button>
                  <h2 className="text-[18px] font-medium text-[#111827]">Réinitialisation du mot de passe</h2>
                  <p className="text-[13px] text-[#6b7487]">
                    Indiquez votre adresse e-mail institutionnelle pour recevoir un lien de réinitialisation
                  </p>
                </div>

                <form onSubmit={handleForgot} className="space-y-4">
                  <div className="space-y-1.5">
                    <label htmlFor="reset-email" className="block text-[13px] font-medium text-[#111827]">
                      Adresse e-mail
                    </label>
                    <div className="relative">
                      <Mail
                        size={16}
                        strokeWidth={1.5}
                        className="text-[#6b7487] absolute left-3 top-1/2 -translate-y-1/2 pointer-events-none"
                      />
                      <input
                        id="reset-email"
                        type="email"
                        value={resetEmail}
                        onChange={(e) => setResetEmail(e.target.value)}
                        placeholder="prenom.nom@enset-mohammedia.ma"
                        required
                        className="control-input w-full pl-9"
                      />
                    </div>
                  </div>

                  {error && (
                    <div role="alert" className="rounded-lg border border-[#dc2626]/20 bg-[#dc2626]/5 px-3 py-2 text-[13px] text-[#dc2626]">
                      {error}
                    </div>
                  )}

                  {notice && (
                    <div className="rounded-lg border border-[#16a34a]/25 bg-[#16a34a]/5 px-3 py-2 text-[13px] text-[#16a34a]">
                      {notice}
                    </div>
                  )}

                  <button type="submit" disabled={submitting} className="btn-primary w-full">
                    {submitting ? 'Envoi en cours' : 'Envoyer la demande'}
                  </button>
                </form>
              </>
            )}
          </div>
        </section>
      </main>

      <footer className="max-w-[960px] w-full mx-auto flex items-center justify-between text-[12px] text-[#6b7487] border-t border-[#111827]/8 pt-4">
        <span>ENSET Mohammedia — Université Hassan II de Casablanca</span>
        <span>Service de la Vie Étudiante</span>
      </footer>
    </div>
  );
}
