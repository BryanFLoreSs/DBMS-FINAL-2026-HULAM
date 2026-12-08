import React, { Suspense, lazy, useCallback, useEffect, useState } from 'react';
import { createRoot } from 'react-dom/client';
import { createHulamClient } from './lib/supabase.js';
import { resolvePortalRoute } from './lib/admin_helpers.js';
import { initWebTelemetry } from './lib/telemetry.js';
import { BrandMark, StatusAlert } from './components/SharedUi.jsx';
import { LoginForm, ResetRequestForm, UpdatePasswordForm } from './auth/AuthScreens.jsx';
import './style.css';

const AdminLayout = lazy(() => import('./portals/admin/AdminLayout.jsx'));
const ModeratorLayout = lazy(() => import('./portals/moderator/ModeratorLayout.jsx'));

const client = createHulamClient();

function isRecoveryUrl() {
  if (typeof window === 'undefined') return false;
  const hash = window.location.hash || '';
  const search = window.location.search || '';
  return hash.includes('type=recovery') || search.includes('type=recovery');
}

function App() {
  const [session, setSession] = useState(undefined);
  const [administrator, setAdministrator] = useState(undefined);
  const [pathname, setPathname] = useState(() =>
    typeof window !== 'undefined' ? window.location.pathname : '/',
  );
  const [authView, setAuthView] = useState(() => (isRecoveryUrl() ? 'update-password' : 'login'));
  const [busy, setBusy] = useState(false);
  const [notice, setNotice] = useState('');
  const [error, setError] = useState('');

  const navigate = useCallback(nextPath => {
    if (typeof window === 'undefined') return;
    if (window.location.pathname !== nextPath) {
      window.history.pushState(null, '', nextPath);
    }
    setPathname(nextPath);
  }, []);

  useEffect(() => {
    if (typeof window === 'undefined') return undefined;
    function onPopState() {
      setPathname(window.location.pathname);
    }
    window.addEventListener('popstate', onPopState);
    return () => window.removeEventListener('popstate', onPopState);
  }, []);

  useEffect(() => {
    if (!client) return undefined;
    client.auth.getSession().then(({ data }) => setSession(data.session));
    const { data } = client.auth.onAuthStateChange((event, next) => {
      if (event === 'PASSWORD_RECOVERY') {
        setAuthView('update-password');
        setNotice('');
        setError('');
      }
      setSession(next);
    });
    return () => data.subscription.unsubscribe();
  }, []);

  const sessionUserId = session?.user?.id || null;

  useEffect(() => {
    if (!client || !sessionUserId) {
      setAdministrator(null);
      return undefined;
    }
    let active = true;
    setAdministrator(undefined);
    client
      .from('user_accounts')
      .select('user_id, full_name, account_role, account_status')
      .eq('auth_user_id', sessionUserId)
      .in('account_role', ['administrator', 'web_admin'])
      .eq('account_status', 'active')
      .maybeSingle()
      .then(({ data }) => {
        if (active) setAdministrator(data || null);
      });
    return () => { active = false; };
  }, [sessionUserId]);

  const route = administrator
    ? resolvePortalRoute(administrator.account_role, pathname)
    : null;
  const routePortal = route?.portal || null;
  const routeCanonical = route?.canonicalPath || null;

  useEffect(() => {
    if (!routePortal || routePortal === 'denied' || !routeCanonical) return;
    if (typeof window !== 'undefined' && window.location.pathname !== routeCanonical) {
      window.history.replaceState(null, '', routeCanonical);
      setPathname(routeCanonical);
    }
  }, [routePortal, routeCanonical]);

  useEffect(() => {
    if (!client || !routePortal || routePortal === 'denied') return undefined;
    const source = routePortal === 'admin' ? 'web_admin' : 'web_moderator';
    return initWebTelemetry(client, source);
  }, [routePortal]);

  async function sendReset(email) {
    setBusy(true);
    setError('');
    setNotice('');
    try {
      const { error: resetErr } = await client.auth.resetPasswordForEmail(email, {
        redirectTo: window.location.origin,
      });
      if (resetErr) throw resetErr;
      setNotice('Verification code sent. Check your inbox.');
      return true;
    } catch (problem) {
      setError(problem?.message || 'Could not send reset code.');
      return false;
    } finally {
      setBusy(false);
    }
  }

  async function verifyResetCode(email, token) {
    setBusy(true);
    setError('');
    setNotice('');
    try {
      const { error: verifyErr } = await client.auth.verifyOtp({ email, token, type: 'recovery' });
      if (verifyErr) throw verifyErr;
      setAuthView('update-password');
      setNotice('Code verified. Set your new password.');
    } catch (problem) {
      setError(problem?.message || 'Invalid or expired verification code.');
    } finally {
      setBusy(false);
    }
  }

  async function savePassword(password) {
    setBusy(true);
    setError('');
    setNotice('');
    try {
      const { error: updateErr } = await client.auth.updateUser({ password });
      if (updateErr) throw updateErr;
      if (window.location.hash) {
        window.history.replaceState(null, '', window.location.pathname);
      }
      setAuthView('login');
      setNotice('Password updated.');
    } catch (problem) {
      setError(problem?.message || 'Could not update password.');
    } finally {
      setBusy(false);
    }
  }

  async function handleSignOut() {
    if (!client) return;
    await client.auth.signOut();
    if (window.location.pathname !== '/') {
      window.history.replaceState(null, '', '/');
      setPathname('/');
    }
  }

  const messages = (notice || error) ? (
    <div className="toast-stack" aria-live="polite">
      {notice && <StatusAlert kind="notice" onDismiss={() => setNotice('')}>{notice}</StatusAlert>}
      {error && <StatusAlert kind="error" onDismiss={() => setError('')}>{error}</StatusAlert>}
    </div>
  ) : null;

  if (!client) {
    return (
      <main className="narrow">
        <div className="card">
          <h1>Configuration required</h1>
          <p className="muted">Set <code>VITE_SUPABASE_URL</code> and <code>VITE_SUPABASE_PUBLISHABLE_KEY</code> in <code>admin-web/.env.local</code>.</p>
        </div>
      </main>
    );
  }

  if (session === undefined || (session && administrator === undefined)) {
    return (
      <main className="narrow">
        <div className="card"><span className="spinner" aria-hidden="true" /> Loading HULAM…</div>
      </main>
    );
  }

  if (authView === 'update-password') {
    return (
      <main className="narrow">
        <div className="auth-brand"><BrandMark size={52} /><h1>Set New Password</h1></div>
        <UpdatePasswordForm busy={busy} onSubmit={savePassword} messages={messages} />
      </main>
    );
  }

  if (!session) {
    return (
      <main className="narrow">
        <div className="auth-brand">
          <BrandMark size={52} />
          <div>
            <h1>HULAM Staff Portal</h1>
            <p className="muted">Sign in to access the Admin Portal or Moderator Workspace.</p>
          </div>
        </div>
        {authView === 'reset' ? (
          <ResetRequestForm
            busy={busy}
            onSendCode={sendReset}
            onVerifyCode={verifyResetCode}
            onBack={() => { setAuthView('login'); setNotice(''); setError(''); }}
            messages={messages}
          />
        ) : (
          <LoginForm client={client} onForgot={() => { setAuthView('reset'); setNotice(''); setError(''); }} />
        )}
      </main>
    );
  }

  if (!administrator || !route || route.portal === 'denied') {
    return (
      <main className="narrow">
        <div className="card">
          <h1>Administrator access required</h1>
          <p className="muted">This portal is restricted to active HULAM System Administrators and Moderators.</p>
          <button type="button" onClick={handleSignOut}>Sign out</button>
        </div>
      </main>
    );
  }

  return (
    <Suspense
      fallback={
        <main className="narrow">
          <div className="card"><span className="spinner" aria-hidden="true" /> Loading workspace…</div>
        </main>
      }
    >
      {route.portal === 'admin' ? (
        <AdminLayout
          client={client}
          administrator={administrator}
          section={route.section}
          onNavigate={navigate}
          onSignOut={handleSignOut}
        />
      ) : (
        <ModeratorLayout
          client={client}
          administrator={administrator}
          section={route.section}
          onNavigate={navigate}
          onSignOut={handleSignOut}
        />
      )}
    </Suspense>
  );
}

createRoot(document.getElementById('root')).render(<App />);
